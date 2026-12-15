import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'client_shell.dart';

// "Edit case details", as the client web app's edit-case-modal.tsx: the case form's fields with
// its rules. Only what changed is sent (PATCH /client/cases/{id} takes any of the fields).
// No budget: the API's edit doesn't take one.

const _happenedLabel = 'What happened:';
const _wantsLabel = 'What I want:';

/// The two questions kept together in Case.notes, one labelled paragraph each (web's
/// lib/cases/notes.ts). Text that doesn't follow the shape is all "what happened".
({String happened, String wants}) parseNotes(String notes) {
  final text = notes.trim();
  if (text.isEmpty) return (happened: '', wants: '');
  final at = text.indexOf(_wantsLabel);
  final before = at == -1 ? text : text.substring(0, at);
  final wants = at == -1 ? '' : text.substring(at + _wantsLabel.length);
  return (
    happened: before.replaceFirst(_happenedLabel, '').trim(),
    wants: wants.trim(),
  );
}

String composeNotes({required String happened, required String wants}) => [
  if (happened.trim().isNotEmpty) '$_happenedLabel ${happened.trim()}',
  if (wants.trim().isNotEmpty) '$_wantsLabel ${wants.trim()}',
].join('\n\n');

/// Per notes field, in step with the API's 2,000 characters across both; KR's "what happened"
/// has room for an intake story inside its 12,000.
const notesFieldMax = 900;
const krHappenedMax =
    12000 - _happenedLabel.length - _wantsLabel.length - 4 - notesFieldMax;

const ukRegions = ['England and Wales', 'Scotland', 'Northern Ireland'];
const partyRoles = ['Opposing party', 'Witness', 'Other'];

/// Once a lawyer holds the request, their conflict check and quote rest on the type of issue,
/// the part of the UK and the people, so the API fixes those (409 CASE_LOCKED_BY_REQUEST).
const lawyerHolds = {'CLAIMED', 'QUOTED', 'CONFIRMED', 'ENGAGED'};

/// Opens the edit screen. Returns whether the details were saved.
Future<bool> editCaseDetails(
  BuildContext context, {
  required CaseRepository repo,
  required String tenant,
  required ClientCase item,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          EditCaseDetailsPage(repo: repo, tenant: tenant, item: item),
    ),
  );
  if (saved == true && context.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            label(context, 'Case details saved.', '사건 정보를 저장했습니다.'),
          ),
        ),
      );
  }
  return saved == true;
}

class _Party {
  _Party(String name, this.role) : name = TextEditingController(text: name);
  final TextEditingController name;
  String role;
}

class EditCaseDetailsPage extends StatefulWidget {
  const EditCaseDetailsPage({
    super.key,
    required this.repo,
    required this.tenant,
    required this.item,
  });
  final CaseRepository repo;
  final String tenant;
  final ClientCase item;
  @override
  State<EditCaseDetailsPage> createState() => _EditCaseDetailsPageState();
}

class _EditCaseDetailsPageState extends State<EditCaseDetailsPage> {
  late final ClientCase c = widget.item;
  late final notes = parseNotes(c.notes);
  late final title = TextEditingController(text: c.title);
  late final where = TextEditingController(text: c.location);
  late final happened = TextEditingController(text: notes.happened);
  late final wants = TextEditingController(text: notes.wants);
  late List<String> areas = [...c.areaCodes];
  late String? region = c.ukJurisdiction;
  late String? side = c.side;
  late final parties = [for (final p in c.others) _Party(p.name, p.role)];

  /// The site's types of issue, or null while they load or when they couldn't be loaded.
  List<CaseArea>? offered;
  bool areasFailed = false, locked = false, busy = false;
  bool titleErr = false, areasErr = false, regionErr = false;
  String? error;

  bool get uk => widget.tenant == 'UK';

  /// An older UK case marked outside the UK, which isn't offered any more: it must pick a part
  /// of the UK before it's saved.
  bool get markedOutsideUk => c.ukJurisdiction == null && c.outsideUk;

  @override
  void initState() {
    super.initState();
    widget.repo.areas().then(
      (list) {
        if (mounted) setState(() => offered = list);
      },
      onError: (_) {
        if (mounted) setState(() => areasFailed = true);
      },
    );
    widget.repo
        .openRequestStatus(c.id)
        .then<String?>((s) => s, onError: (_) => null)
        .then((status) {
          if (mounted && lawyerHolds.contains(status)) {
            setState(() => locked = true);
          }
        });
  }

  @override
  void dispose() {
    for (final controller in [title, where, happened, wants]) {
      controller.dispose();
    }
    for (final p in parties) {
      p.name.dispose();
    }
    super.dispose();
  }

  /// What changed, as PATCH takes it.
  Json changes() {
    final out = <String, Object?>{};
    if (title.text.trim() != c.title) out['title'] = title.text.trim();
    if (areas.toSet().difference(c.areaCodes.toSet()).isNotEmpty ||
        c.areaCodes.toSet().difference(areas.toSet()).isNotEmpty) {
      out['areas'] = areas;
    }
    if (uk && region != null && region != c.ukJurisdiction) {
      out['ukJurisdiction'] = region;
      out['outsideUk'] = false;
    }
    if (where.text.trim() != c.location.trim()) {
      out['where'] = where.text.trim();
    }
    if (side != c.side) out['side'] = side;
    final people = [
      for (final p in parties)
        if (p.name.text.trim().isNotEmpty)
          CaseParty(p.name.text.trim(), p.role),
    ];
    if (people.length != c.others.length ||
        [
          for (var i = 0; i < people.length; i++) people[i] != c.others[i],
        ].any((changed) => changed)) {
      out['others'] = [for (final p in people) p.toJson()];
    }
    if (happened.text.trim() != notes.happened ||
        wants.text.trim() != notes.wants) {
      out['notes'] = composeNotes(happened: happened.text, wants: wants.text);
    }
    return out;
  }

  Future<void> save() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final missingRegion = uk && markedOutsideUk && region == null;
    setState(() {
      titleErr = title.text.trim().isEmpty;
      areasErr = areas.isEmpty;
      regionErr = missingRegion;
      error = null;
    });
    if (titleErr || areasErr || regionErr) return;
    final body = changes();
    if (body.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    setState(() => busy = true);
    try {
      await widget.repo.update(c.id, body);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'CASE_LOCKED_BY_REQUEST') locked = true;
        error = e.code == 'CASE_LOCKED_BY_REQUEST'
            ? lockText(context)
            : label(
                context,
                'Couldn’t save your changes. Try again.',
                '변경 사항을 저장하지 못했습니다. 다시 시도하세요.',
              );
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = label(
            context,
            'Couldn’t save your changes. Try again.',
            '변경 사항을 저장하지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String lockText(BuildContext context) => label(
    context,
    'A lawyer is working on your request, so the type of issue, the part of the UK and the people involved can’t change now.',
    '변호사가 의뢰를 진행 중이므로 문제 유형과 관련된 사람은 지금 변경할 수 없습니다.',
  );

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    TextStyle heading() =>
        TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: b.text);
    Widget section(String text, {Widget? hint}) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: heading()),
          ?hint,
        ],
      ),
    );
    Widget note(String text, {bool danger = false}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.4,
          color: danger ? b.danger : b.muted,
        ),
      ),
    );

    // A type of issue the case has that's no longer offered stays, but can't be added back.
    final names = {
      for (final a in offered ?? const <CaseArea>[]) a.code: a.name,
    };
    for (var i = 0; i < c.areaCodes.length && i < c.areas.length; i++) {
      names.putIfAbsent(c.areaCodes[i], () => c.areas[i]);
    }
    final retired = {
      for (final code in c.areaCodes)
        if (offered != null && !offered!.any((a) => a.code == code)) code,
    };

    final sides = [
      (
        'CLAIMANT',
        t('I’m bringing the complaint', '제가 문제를 제기합니다'),
        t('I’m raising an issue or making a claim.', '문제를 제기하거나 청구를 하려고 합니다.'),
      ),
      (
        'RESPONDENT',
        t('I’m responding to one', '제기된 문제에 대응합니다'),
        t(
          'Someone raised an issue or claim against me.',
          '누군가 저에게 문제를 제기하거나 청구를 했습니다.',
        ),
      ),
      (
        null,
        t('Not sure yet', '아직 모르겠음'),
        t('You can set this later.', '나중에 정할 수 있습니다.'),
      ),
    ];
    String roleLabel(String role) => switch (role) {
      'Opposing party' => t('Opposing party', '상대방'),
      'Witness' => t('Witness', '증인'),
      _ => t('Other', '기타'),
    };

    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: t('Cancel', '취소'),
            icon: const Icon(Icons.close),
            onPressed: busy ? null : () => Navigator.pop(context, false),
          ),
          title: Text(t('Edit case details', '사건 정보 수정')),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Text(
                t(
                  'Changes apply to what the AI and any lawyer see from now on.',
                  '변경 사항은 앞으로 AI와 변호사가 보는 내용에 적용됩니다.',
                ),
                style: TextStyle(fontSize: 13.5, color: b.muted),
              ),
              if (locked)
                Container(
                  key: const ValueKey('edit-locked'),
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: b.line),
                  ),
                  child: Text(
                    lockText(context),
                    style: TextStyle(fontSize: 13, height: 1.45, color: b.text),
                  ),
                ),
              section(t('Case title *', '사건 제목 *')),
              TextField(
                key: const ValueKey('edit-title'),
                controller: title,
                enabled: !busy,
                maxLength: 150,
                onChanged: (_) {
                  if (titleErr) setState(() => titleErr = false);
                },
                decoration: InputDecoration(
                  counterText: '',
                  errorText: titleErr
                      ? t('Please give your case a title.', '사건 제목을 입력하세요.')
                      : null,
                ),
              ),
              section(t('Type of issue *', '문제 유형 *')),
              if (offered == null && !areasFailed)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                )
              else
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  children: [
                    for (final entry in names.entries)
                      if (!retired.contains(entry.key) ||
                          areas.contains(entry.key))
                        FilterChip(
                          label: Text(entry.value),
                          tooltip: retired.contains(entry.key)
                              ? t(
                                  'No longer offered. You can keep it or remove it, but not add it back.',
                                  '더 이상 제공되지 않는 유형입니다. 유지하거나 삭제할 수 있지만 다시 추가할 수는 없습니다.',
                                )
                              : null,
                          selected: areas.contains(entry.key),
                          onSelected: locked || busy
                              ? null
                              : (on) => setState(() {
                                  areasErr = false;
                                  areas = on
                                      ? [...areas, entry.key]
                                      : areas
                                            .where((a) => a != entry.key)
                                            .toList();
                                }),
                        ),
                  ],
                ),
              note(
                areasFailed
                    ? t(
                        'Couldn’t load the types of issue. Refresh to try again.',
                        '문제 유형을 불러오지 못했습니다. 새로고침해 다시 시도하세요.',
                      )
                    : areasErr
                    ? t(
                        'Please choose at least one type of issue.',
                        '문제 유형을 하나 이상 선택하세요.',
                      )
                    : t(
                        'Pick every one that fits. We’ll use them to find the right lawyer.',
                        '해당하는 유형을 모두 선택하세요. 알맞은 변호사를 찾는 데 사용합니다.',
                      ),
                danger: areasFailed || areasErr,
              ),
              if (uk) ...[
                section('Which part of the UK? *'),
                Wrap(
                  spacing: 7,
                  children: [
                    for (final r in ukRegions)
                      ChoiceChip(
                        label: Text(r),
                        selected: region == r,
                        onSelected: locked || busy
                            ? null
                            : (_) => setState(() {
                                region = r;
                                regionErr = false;
                              }),
                      ),
                  ],
                ),
                note(
                  regionErr
                      ? 'Please choose where this happened.'
                      : markedOutsideUk
                      ? 'This case was marked outside the UK, which we no longer offer. Pick the part of the UK it’s in.'
                      : 'The law is different in each, so this decides the rules we use and, later, the right lawyer.',
                  danger: regionErr,
                ),
              ],
              section(t('Town or city', '시/군/구')),
              TextField(
                key: const ValueKey('edit-where'),
                controller: where,
                enabled: !busy,
                maxLength: 120,
                decoration: InputDecoration(
                  counterText: '',
                  hintText: switch (widget.tenant) {
                    'UK' => t('e.g. Leeds', '예: 리즈'),
                    'PH' => t('e.g. Quezon City', '예: 케손시티'),
                    _ => t('e.g. Gangnam-gu, Seoul', '예: 서울특별시 강남구'),
                  },
                ),
              ),
              section(t('Which side are you on?', '어느 쪽이신가요?')),
              RadioGroup<String?>(
                groupValue: side,
                onChanged: (v) {
                  if (!busy) setState(() => side = v);
                },
                child: Column(
                  children: [
                    for (final (value, name, detail) in sides)
                      RadioListTile<String?>(
                        contentPadding: EdgeInsets.zero,
                        value: value,
                        title: Text(name),
                        subtitle: Text(detail),
                      ),
                  ],
                ),
              ),
              section(t('Other people or companies', '다른 사람 또는 회사')),
              for (final (i, p) in parties.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: ValueKey('edit-party-$i'),
                          controller: p.name,
                          enabled: !locked && !busy,
                          maxLength: 80,
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: t('Full name or company', '이름 또는 회사명'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: partyRoles.contains(p.role)
                              ? p.role
                              : 'Other',
                          isExpanded: true,
                          items: [
                            for (final r in partyRoles)
                              DropdownMenuItem(
                                value: r,
                                child: Text(roleLabel(r)),
                              ),
                          ],
                          onChanged: locked || busy
                              ? null
                              : (v) => setState(() => p.role = v ?? p.role),
                        ),
                      ),
                      IconButton(
                        tooltip: t('Remove', '삭제'),
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: locked || busy
                            ? null
                            : () => setState(() {
                                parties.removeAt(i).name.dispose();
                              }),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('edit-add-party'),
                  onPressed: locked || busy || parties.length >= 20
                      ? null
                      : () => setState(
                          () => parties.add(_Party('', 'Opposing party')),
                        ),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(t('Add person or company', '사람 또는 회사 추가')),
                ),
              ),
              section(t('What happened, and roughly when?', '무슨 일이 언제쯤 있었나요?')),
              TextField(
                key: const ValueKey('edit-happened'),
                controller: happened,
                enabled: !busy,
                minLines: 3,
                maxLines: 8,
                maxLength: widget.tenant == 'KR'
                    ? krHappenedMax
                    : notesFieldMax,
                decoration: InputDecoration(
                  hintText: t(
                    'e.g. My employer ended my contract by text on 3 October, with no notice.',
                    '예: 회사가 10월 3일 문자로 예고 없이 계약을 해지했습니다.',
                  ),
                ),
              ),
              section(
                t(
                  'What do you want to come of it? (optional)',
                  '어떤 결과를 원하시나요? (선택)',
                ),
              ),
              TextField(
                key: const ValueKey('edit-wants'),
                controller: wants,
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                maxLength: notesFieldMax,
                decoration: InputDecoration(
                  hintText: t(
                    'e.g. My job back, or compensation for the notice I should have had.',
                    '예: 복직, 또는 받았어야 할 예고 기간에 대한 보상.',
                  ),
                ),
              ),
              note(
                t(
                  'The more you say here, the less the AI has to ask you. You can add to this later.',
                  '여기에 자세히 쓸수록 AI가 물어볼 것이 줄어듭니다. 나중에 더 추가할 수 있습니다.',
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(error!, style: TextStyle(color: b.danger)),
                  ),
                ),
              const SizedBox(height: 22),
              FilledButton(
                key: const ValueKey('edit-save'),
                onPressed: busy ? null : save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: Text(
                  busy ? t('Saving…', '저장 중…') : t('Save changes', '변경 사항 저장'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
