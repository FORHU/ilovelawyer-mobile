import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/theme.dart';
import 'case_repository.dart' show Json;
import 'client_shell.dart';

/// A New case left before the case was made, kept on the phone so the client can continue it
/// from Cases, as on the web (lib/cases/drafts.ts). Nothing reaches the API until the case is
/// made, and the draft is deleted then. The account Conversation keeps its own chat on the server,
/// so drafts are the form and the story.
class SavedCaseDraft {
  const SavedCaseDraft({
    required this.id,
    required this.updatedAt,
    required this.mode,
    this.title = '',
    this.notes = '',
    this.where = '',
    this.outcome = '',
    this.amount = '',
    this.areas = const [],
    this.people = const [],
    this.region,
    this.side,
    this.fee,
    this.budget,
    this.files = const [],
  });

  final String id;
  final DateTime updatedAt;

  /// 'form' or 'story': which way in was showing, so Continue lands on it again.
  final String mode;
  final String title, notes, where, outcome, amount;
  final List<String> areas;

  /// The other people: name and role.
  final List<(String, String)> people;
  final String? region, side, fee, budget;

  /// The picked files, copied beside the draft: path and name.
  final List<(String, String)> files;

  bool get hasContent =>
      [title, notes, where, outcome].any((v) => v.trim().isNotEmpty) ||
      areas.isNotEmpty ||
      people.any((p) => p.$1.trim().isNotEmpty) ||
      files.isNotEmpty;

  List<XFile> get pickedFiles => [
    for (final f in files) XFile(f.$1, name: f.$2),
  ];

  Json toJson() => {
    'id': id,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'mode': mode,
    'title': title,
    'notes': notes,
    'where': where,
    'outcome': outcome,
    'amount': amount,
    'areas': areas,
    'people': [
      for (final p in people) {'name': p.$1, 'role': p.$2},
    ],
    'region': region,
    'side': side,
    'fee': fee,
    'budget': budget,
    'files': [
      for (final f in files) {'path': f.$1, 'name': f.$2},
    ],
  };

  static SavedCaseDraft? from(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], at = raw['updatedAt'], mode = raw['mode'];
    if (id is! String || at is! int || (mode != 'form' && mode != 'story')) {
      return null;
    }
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    String? maybe(String key) => raw[key] is String ? raw[key] as String : null;
    List<Map> rows(String key) =>
        raw[key] is List ? (raw[key] as List).whereType<Map>().toList() : [];
    return SavedCaseDraft(
      id: id,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
      mode: mode as String,
      title: text('title'),
      notes: text('notes'),
      where: text('where'),
      outcome: text('outcome'),
      amount: text('amount'),
      areas: raw['areas'] is List
          ? (raw['areas'] as List).whereType<String>().toList()
          : const [],
      people: [
        for (final p in rows('people'))
          if (p['name'] is String && p['role'] is String)
            (p['name'] as String, p['role'] as String),
      ],
      region: maybe('region'),
      side: maybe('side'),
      fee: maybe('fee'),
      budget: maybe('budget'),
      files: [
        for (final f in rows('files'))
          if (f['path'] is String && f['name'] is String)
            (f['path'] as String, f['name'] as String),
      ],
    );
  }

  SavedCaseDraft copyWith({List<(String, String)>? files, DateTime? at}) =>
      SavedCaseDraft(
        id: id,
        updatedAt: at ?? updatedAt,
        mode: mode,
        title: title,
        notes: notes,
        where: where,
        outcome: outcome,
        amount: amount,
        areas: areas,
        people: people,
        region: region,
        side: side,
        fee: fee,
        budget: budget,
        files: files ?? this.files,
      );
}

const _titleMax = 80;

/// What a draft is called in the list: its title, else the first thing the client wrote.
String draftTitle(SavedCaseDraft d, {bool korean = false}) {
  final name = (d.title.trim().isNotEmpty ? d.title : d.notes)
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (name.isEmpty) return korean ? '제목 없는 초안' : 'Untitled draft';
  if (name.runes.length <= _titleMax) return name;
  return '${String.fromCharCodes(name.runes.take(_titleMax - 1)).trimRight()}…';
}

/// "14:05" today, "5 Nov" before.
String draftWhen(DateTime at, {DateTime? now, String? locale}) {
  final today = now ?? DateTime.now();
  final same =
      at.year == today.year && at.month == today.month && at.day == today.day;
  return same
      ? DateFormat.Hm(locale).format(at)
      : DateFormat.MMMd(locale).format(at);
}

String newDraftId() =>
    'd${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
    '${math.Random().nextInt(1 << 30).toRadixString(36)}';

/// The signed-in account's drafts: a small index in shared_preferences and the files in the
/// app's own documents folder, because a picked file's path can go away. Another account never
/// sees them, and signing out deletes them all, files included.
class CaseDrafts extends ChangeNotifier {
  CaseDrafts({
    Future<SharedPreferences> Function()? store,
    Future<Directory> Function()? folder,
  }) : _store = store ?? SharedPreferences.getInstance,
       _folder = folder ?? getApplicationDocumentsDirectory;

  static const storageKey = 'ilovelawyer:case-drafts';
  final Future<SharedPreferences> Function() _store;
  final Future<Directory> Function() _folder;
  String? _account;
  final _drafts = <String, SavedCaseDraft>{};
  int _generation = 0;
  Future<void> _writes = Future.value();

  String? get account => _account;

  /// Newest first.
  List<SavedCaseDraft> get all =>
      _drafts.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  SavedCaseDraft? byId(String? id) => id == null ? null : _drafts[id];

  /// Every path here is joined with the platform's own separator: a folder's listing gives its
  /// entries that way, and a copy's name is read from the last part of its path (a backslash
  /// apart on Windows, a slash on a phone).
  static final _sep = Platform.pathSeparator;

  Future<Directory> _root() async =>
      Directory('${(await _folder()).path}${_sep}case_drafts');

  /// Follows the session: signing out, or another account, deletes the last account's drafts.
  Future<void> sync(String? account) async {
    if (account == _account) return;
    final generation = ++_generation;
    final had = _account != null;
    _account = account;
    _drafts.clear();
    notifyListeners();
    try {
      final store = await _store();
      final raw = store.getString(storageKey);
      final saved = raw == null ? null : jsonDecode(raw);
      final owner = saved is Map ? saved['owner'] : null;
      if (had || (account != null && raw != null && owner != account)) {
        await store.remove(storageKey);
        await _wipeFiles();
        return;
      }
      if (account == null || generation != _generation || saved is! Map) {
        return;
      }
      final list = saved['drafts'];
      if (list is List) {
        for (final row in list) {
          final draft = SavedCaseDraft.from(row);
          if (draft != null) _drafts[draft.id] = draft;
        }
      }
      notifyListeners();
      await _dropLeftovers();
    } catch (_) {
      /* Nothing kept: New case starts empty. */
    }
  }

  /// Files of drafts that became cases (or were never saved) from an earlier run.
  Future<void> _dropLeftovers() async {
    try {
      final root = await _root();
      if (!await root.exists()) return;
      await for (final entry in root.list()) {
        final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (entry is Directory && !_drafts.containsKey(name)) {
          await entry.delete(recursive: true);
        }
      }
    } catch (_) {
      /* Best effort. */
    }
  }

  Future<void> _wipeFiles() async {
    try {
      final root = await _root();
      if (await root.exists()) await root.delete(recursive: true);
    } catch (_) {
      /* Best effort. */
    }
  }

  /// Saves what New case holds, copying the picked files beside the draft. A draft with nothing
  /// in it is deleted instead.
  Future<void> save(SavedCaseDraft draft, List<XFile> picked) {
    final account = _account;
    if (account == null) return Future.value();
    final generation = _generation;
    final run = _writes.then((_) async {
      if (generation != _generation) return;
      try {
        final folder = Directory('${(await _root()).path}$_sep${draft.id}');
        await folder.create(recursive: true);
        final kept = <(String, String)>[];
        final used = <String>{};
        // Each copy sits in a numbered folder of its own, so its file name stays the one picked
        // (on a phone a file's name is read from its path).
        bool isCopy(XFile f) => File(f.path).parent.parent.path == folder.path;
        final taken = {
          for (final f in picked)
            if (isCopy(f)) File(f.path).parent.path,
        };
        var slotNo = 0;
        for (final file in picked) {
          var path = file.path;
          if (!isCopy(file)) {
            while (taken.contains('${folder.path}$_sep$slotNo')) {
              slotNo++;
            }
            final slot = Directory('${folder.path}$_sep$slotNo');
            taken.add(slot.path);
            await slot.create();
            final safe = file.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
            path = '${slot.path}$_sep${safe.isEmpty ? 'file' : safe}';
            final sink = File(path).openWrite();
            try {
              await sink.addStream(file.openRead());
            } finally {
              await sink.close();
            }
          }
          used.add(path);
          kept.add((path, file.name));
        }
        // Files the client took out of the draft go too.
        await for (final entry in folder.list()) {
          if (entry is Directory && !taken.contains(entry.path)) {
            await entry.delete(recursive: true);
          } else if (entry is File) {
            await entry.delete();
          }
        }
        for (final slot in taken) {
          await for (final entry in Directory(slot).list()) {
            if (!used.contains(entry.path)) {
              await entry.delete(recursive: true);
            }
          }
        }
        if (generation != _generation) return;
        final next = draft.copyWith(files: kept);
        if (!next.hasContent) {
          await _remove(draft.id);
          return;
        }
        _drafts[draft.id] = next;
        notifyListeners();
        await _persist(account);
      } catch (_) {
        /* The draft stays as it was. */
      }
    });
    _writes = run.catchError((_) {});
    return _writes;
  }

  /// The case was made: the draft leaves the list, but its files stay where they are while the
  /// new case uploads them; they go at the next start or on sign-out.
  Future<void> made(String id) {
    final run = _writes.then((_) async {
      if (_drafts.remove(id) == null) return;
      notifyListeners();
      final account = _account;
      if (account != null) await _persist(account);
    });
    _writes = run.catchError((_) {});
    return _writes;
  }

  /// Deleted by the client.
  Future<void> delete(String id) {
    final run = _writes.then((_) => _remove(id));
    _writes = run.catchError((_) {});
    return _writes;
  }

  Future<void> _remove(String id) async {
    final had = _drafts.remove(id) != null;
    if (had) notifyListeners();
    try {
      final folder = Directory('${(await _root()).path}$_sep$id');
      if (await folder.exists()) await folder.delete(recursive: true);
      final account = _account;
      if (had && account != null) await _persist(account);
    } catch (_) {
      /* Best effort. */
    }
  }

  Future<void> _persist(String account) async {
    final store = await _store();
    if (account != _account) return;
    if (_drafts.isEmpty) {
      await store.remove(storageKey);
      return;
    }
    await store.setString(
      storageKey,
      jsonEncode({
        'owner': account,
        'drafts': [for (final d in _drafts.values) d.toJson()],
      }),
    );
  }
}

/// On Cases, above the cases: each draft to continue or delete.
class CaseDraftsSection extends StatelessWidget {
  const CaseDraftsSection({
    super.key,
    required this.drafts,
    required this.onContinue,
  });
  final CaseDrafts drafts;
  final void Function(SavedCaseDraft draft) onContinue;

  Future<void> confirmDelete(BuildContext context, SavedCaseDraft d) async {
    String t(String en, String ko) => label(context, en, ko);
    final korean = Localizations.localeOf(context).languageCode == 'ko';
    final title = draftTitle(d, korean: korean);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Delete this draft?', '이 초안을 삭제할까요?')),
        content: Text(
          t(
            '“$title” and anything attached to it will be gone. This can’t be undone.',
            '“$title” 초안과 첨부한 파일이 모두 삭제되며 되돌릴 수 없습니다.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            key: const Key('draft-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Delete draft', '초안 삭제')),
          ),
        ],
      ),
    );
    if (ok == true) await drafts.delete(d.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drafts,
    builder: (context, _) {
      final list = drafts.all;
      if (list.isEmpty) return const SizedBox.shrink();
      final b = Brand.of(context);
      String t(String en, String ko) => label(context, en, ko);
      final locale = Localizations.localeOf(context);
      final korean = locale.languageCode == 'ko';
      return Padding(
        key: const Key('case-drafts'),
        padding: const EdgeInsets.only(top: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('Drafts · not created yet', '초안 · 아직 만들지 않음'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 1,
                color: b.muted,
              ),
            ),
            const SizedBox(height: 8),
            for (final d in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  key: ValueKey('draft-${d.id}'),
                  padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: b.line),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => onContinue(d),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                draftTitle(d, korean: korean),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: display(17).copyWith(color: b.text),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  t(
                                    'Draft · ${draftWhen(d.updatedAt, locale: locale.toLanguageTag())}',
                                    '초안 · ${draftWhen(d.updatedAt, locale: locale.toLanguageTag())}',
                                  ),
                                  if (d.files.isNotEmpty)
                                    d.files.length == 1
                                        ? t('1 file', '파일 1개')
                                        : t(
                                            '${d.files.length} files',
                                            '파일 ${d.files.length}개',
                                          ),
                                ].join(' · '),
                                style: TextStyle(fontSize: 12, color: b.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                      TextButton(
                        key: ValueKey('draft-continue-${d.id}'),
                        onPressed: () => onContinue(d),
                        child: Text(t('Continue', '계속')),
                      ),
                      IconButton(
                        key: ValueKey('draft-delete-${d.id}'),
                        tooltip: t('Delete draft', '초안 삭제'),
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => confirmDelete(context, d),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
