import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/theme.dart';
import '../cases/case_repository.dart' show Json;
import '../cases/client_shell.dart';

/// Find a lawyer first, as on the web (lib/lawyers/chosen-lawyer.ts): a client with no case
/// picks a lawyer, the lawyer is held while they tell us about the case on New case, then kept
/// against the case it became, so the case offers to send it to that lawyer by name.
class ChosenLawyer {
  const ChosenLawyer({
    required this.id,
    required this.name,
    this.caseAreas = const [],
    this.qualifiedJurisdictions = const [],
  });

  /// Only what names the lawyer and says whether they take a case.
  static ChosenLawyer? from(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], name = raw['name'];
    if (id is! String || id.isEmpty || name is! String) return null;
    List<String> texts(Object? v) =>
        v is List ? v.whereType<String>().toList() : const [];
    return ChosenLawyer(
      id: id,
      name: name,
      caseAreas: texts(raw['caseAreas']),
      qualifiedJurisdictions: texts(raw['qualifiedJurisdictions']),
    );
  }

  final String id, name;
  final List<String> caseAreas, qualifiedJurisdictions;

  Json toJson() => {
    'id': id,
    'name': name,
    'caseAreas': caseAreas,
    'qualifiedJurisdictions': qualifiedJurisdictions,
  };

  /// What ConsultationRequestPage takes as its lawyer.
  Json get asLawyer => toJson();
}

/// The first word of a name, as the web's firstName; KR names stay whole.
String chosenLawyerShortName(ChosenLawyer lawyer, String tenant) {
  if (tenant == 'KR') return lawyer.name;
  final parts = lawyer.name.trim().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  return parts.isEmpty ? lawyer.name : parts.first;
}

enum ChosenLawyerFit { unknown, fits, mismatch }

/// Whether the lawyer takes the case (the web's chosenLawyerFit and takesCase): unknown until
/// the case has its area and, on the UK, its part of the UK.
ChosenLawyerFit chosenLawyerFit(
  ChosenLawyer lawyer, {
  required List<String> areas,
  required String? ukJurisdiction,
  required String tenant,
}) {
  final uk = tenant == 'UK';
  if (areas.isEmpty || (uk && (ukJurisdiction ?? '').isEmpty)) {
    return ChosenLawyerFit.unknown;
  }
  // A lawyer read without their areas can't be checked here; the API checks on send.
  if (lawyer.caseAreas.isEmpty) return ChosenLawyerFit.unknown;
  final area = areas.any(lawyer.caseAreas.contains);
  final place = !uk || lawyer.qualifiedJurisdictions.contains(ukJurisdiction);
  return area && place ? ChosenLawyerFit.fits : ChosenLawyerFit.mismatch;
}

/// The chosen lawyers of the signed-in account, kept on the phone so a case can take a few
/// visits to get there. Another account never sees them, and signing out wipes them.
class ChosenLawyers extends ChangeNotifier {
  ChosenLawyers({Future<SharedPreferences> Function()? store})
    : _store = store ?? SharedPreferences.getInstance;

  static const storageKey = 'ilovelawyer:chosen-lawyer';
  final Future<SharedPreferences> Function() _store;
  String? _account;
  ChosenLawyer? _pending;
  final _byCase = <String, ChosenLawyer>{};
  int _generation = 0;

  /// The account these belong to: `tenant/userId`, or null when signed out.
  String? get account => _account;

  /// Chosen for the next new case.
  ChosenLawyer? get pending => _pending;

  /// Chosen for this case, if any.
  ChosenLawyer? forCase(String caseId) => _byCase[caseId];

  /// Follows the session: a change of account, or signing out, wipes what the last account
  /// chose; a new account reads only what it chose itself.
  Future<void> sync(String? account) async {
    if (account == _account) return;
    final generation = ++_generation;
    final had = _account != null;
    _account = account;
    _pending = null;
    _byCase.clear();
    notifyListeners();
    try {
      final store = await _store();
      if (had) await store.remove(storageKey);
      if (account == null || generation != _generation) return;
      final raw = store.getString(storageKey);
      if (raw == null) return;
      final saved = jsonDecode(raw);
      if (saved is! Map || saved['owner'] != account) {
        await store.remove(storageKey);
        return;
      }
      if (generation != _generation) return;
      _pending = ChosenLawyer.from(saved['pending']);
      final cases = saved['byCase'];
      if (cases is Map) {
        for (final entry in cases.entries) {
          final lawyer = ChosenLawyer.from(entry.value);
          if (entry.key is String && lawyer != null) {
            _byCase[entry.key as String] = lawyer;
          }
        }
      }
      notifyListeners();
    } catch (_) {
      /* Nothing kept: the client chooses again. */
    }
  }

  void choose(ChosenLawyer lawyer) {
    if (_account == null) return;
    _pending = lawyer;
    _changed();
  }

  void clearPending() {
    if (_pending == null) return;
    _pending = null;
    _changed();
  }

  /// The case is made: the pending lawyer goes with it.
  void attach(String caseId) {
    final lawyer = _pending;
    if (lawyer == null || _account == null) return;
    _pending = null;
    _byCase[caseId] = lawyer;
    _changed();
  }

  /// Sent, or the client went another way.
  void forget(String caseId) {
    if (_byCase.remove(caseId) == null) return;
    _changed();
  }

  void _changed() {
    notifyListeners();
    final account = _account;
    if (account == null) return;
    final generation = _generation;
    final value = jsonEncode({
      'owner': account,
      'pending': _pending?.toJson(),
      'byCase': {for (final e in _byCase.entries) e.key: e.value.toJson()},
    });
    unawaited(
      _store()
          .then((store) async {
            if (generation != _generation) return;
            if (_pending == null && _byCase.isEmpty) {
              await store.remove(storageKey);
            } else {
              await store.setString(storageKey, value);
            }
          })
          .catchError((_) {}),
    );
  }
}

/// Puts [ChosenLawyers] where New case, the lawyer request and the case can reach it.
class ChosenLawyerScope extends InheritedNotifier<ChosenLawyers> {
  const ChosenLawyerScope({
    super.key,
    required ChosenLawyers lawyers,
    required super.child,
  }) : super(notifier: lawyers);

  /// Rebuilds when the choice changes.
  static ChosenLawyers? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChosenLawyerScope>()?.notifier;

  /// For a press: no rebuild.
  static ChosenLawyers? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChosenLawyerScope>()?.notifier;
}

/// On New case, when the client chose a lawyer first: who this case is for, and a way to drop them.
class ChosenLawyerBanner extends StatelessWidget {
  const ChosenLawyerBanner({super.key, required this.tenant, this.padding});
  final String tenant;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final lawyers = ChosenLawyerScope.maybeOf(context);
    final lawyer = lawyers?.pending;
    if (lawyers == null || lawyer == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    final short = chosenLawyerShortName(lawyer, tenant);
    String t(String en, String ko) => label(context, en, ko);
    final banner = Container(
      key: const Key('chosen-lawyer-banner'),
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      decoration: BoxDecoration(
        border: Border.all(color: b.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.balance, size: 16, color: b.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: t('For ${lawyer.name}. ', '${lawyer.name} 변호사님께. '),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                    TextSpan(
                      text: t(
                        'Once your case has what a lawyer needs, we’ll offer to send it to $short.',
                        '사건에 변호사가 필요한 내용이 갖춰지면 $short 변호사님께 보내도록 안내해 드립니다.',
                      ),
                    ),
                  ],
                ),
                style: TextStyle(fontSize: 13, height: 1.5, color: b.muted),
              ),
            ),
          ),
          IconButton(
            key: const Key('chosen-lawyer-drop'),
            tooltip: t('Don’t send this case to $short', '$short 변호사님께 보내지 않기'),
            icon: const Icon(Icons.close, size: 18),
            onPressed: lawyers.clearPending,
          ),
        ],
      ),
    );
    return padding == null ? banner : Padding(padding: padding!, child: banner);
  }
}

/// On the case's Overview, for a lawyer chosen before the case existed: send the case to them
/// (the lawyer request checks that the case is ready), or why they don't take it.
class ChosenLawyerCard extends StatelessWidget {
  const ChosenLawyerCard({
    super.key,
    required this.caseId,
    required this.tenant,
    required this.areas,
    required this.ukJurisdiction,
    required this.onSend,
    required this.onChooseAnother,
  });
  final String caseId, tenant;
  final List<String> areas;
  final String? ukJurisdiction;

  /// Opens the lawyer request with this lawyer and case.
  final void Function(ChosenLawyer lawyer) onSend;

  /// Opens the lawyer list for this case.
  final VoidCallback onChooseAnother;

  @override
  Widget build(BuildContext context) {
    final lawyers = ChosenLawyerScope.maybeOf(context);
    final lawyer = lawyers?.forCase(caseId);
    if (lawyers == null || lawyer == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    final short = chosenLawyerShortName(lawyer, tenant);
    String t(String en, String ko) => label(context, en, ko);
    final fit = chosenLawyerFit(
      lawyer,
      areas: areas,
      ukJurisdiction: ukJurisdiction,
      tenant: tenant,
    );
    void another() {
      lawyers.forget(caseId);
      onChooseAnother();
    }

    final mismatch = fit == ChosenLawyerFit.mismatch;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: BrandPanel(
        key: const Key('chosen-lawyer-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              mismatch
                  ? t(
                      '$short doesn’t take this kind of case',
                      '$short 변호사님은 이 유형의 사건을 맡지 않습니다',
                    )
                  : t('Send your case to $short', '$short 변호사님께 사건 보내기'),
              style: display(19).copyWith(color: b.text),
            ),
            const SizedBox(height: 8),
            Text(
              mismatch
                  ? (tenant == 'UK'
                        ? t(
                            '${lawyer.name} doesn’t handle this type of issue in this part of the UK. Choose another lawyer for this case.',
                            '${lawyer.name} 변호사님은 이 지역의 이 유형 사건을 맡지 않습니다. 다른 변호사를 선택하세요.',
                          )
                        : t(
                            '${lawyer.name} doesn’t handle this type of issue. Choose another lawyer for this case.',
                            '${lawyer.name} 변호사님은 이 유형의 사건을 맡지 않습니다. 다른 변호사를 선택하세요.',
                          ))
                  : t(
                      'You chose ${lawyer.name} before you started this case. Once your case has what a lawyer needs, only $short will receive the request.',
                      '이 사건을 시작하기 전에 ${lawyer.name} 변호사님을 선택했습니다. 사건에 변호사가 필요한 내용이 갖춰지면 $short 변호사님만 요청을 받습니다.',
                    ),
              style: TextStyle(fontSize: 13.5, height: 1.5, color: b.muted),
            ),
            const SizedBox(height: 12),
            if (!mismatch)
              FilledButton(
                key: const Key('chosen-lawyer-send'),
                onPressed: () => onSend(lawyer),
                child: Text(t('Send to $short', '$short 변호사님께 보내기')),
              ),
            TextButton(
              key: const Key('chosen-lawyer-another'),
              onPressed: another,
              child: Text(t('Choose someone else', '다른 변호사 선택')),
            ),
          ],
        ),
      ),
    );
  }
}
