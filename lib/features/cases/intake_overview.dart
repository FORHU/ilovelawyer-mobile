import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'client_shell.dart';
import 'timeline_events.dart';

// What the AI understood from the intake, as the client web app's Overview (overview-sections.tsx,
// readiness-banner.tsx, overview.mobile.tsx): where the case stands, then what's still needed,
// the dates mentioned and what to double-check, then the summary, case draft, timeline, facts,
// people, goals and questions. One job writes the whole intake, so a section without content is
// a placeholder while it runs and otherwise folds into "Nothing here yet".

// ---------------------------------------------------------------------------------------------
// The intake (GET /client/cases/{id}/intake)

List<Json> _rows(Object? value) => value is List
    ? [for (final v in value.whereType<Map>()) v.cast<String, dynamic>()]
    : const [];
String _text(Object? value) => value is String ? value : '';

class IntakeSource {
  IntakeSource.from(Json json)
    : kind = _text(json['kind']),
      documentId = json['documentId'] as String?,
      documentName = json['documentName'] as String?,
      page = json['page'] is int ? json['page'] as int : null;

  /// CASE_DETAILS (the case form), CLIENT (the interview) or DOCUMENT.
  final String kind;
  final String? documentId, documentName;
  final int? page;
  bool get openable => kind == 'CLIENT' || documentId != null;
}

/// One thing the intake wrote down, and where it came from.
class IntakeItem {
  IntakeItem.from(Json json, {String field = 'text'})
    : id = _text(json['id']),
      text = _text(json[field]),
      sources = [for (final s in _rows(json['sources'])) IntakeSource.from(s)];
  final String id, text;
  final List<IntakeSource> sources;
}

class IntakePerson extends IntakeItem {
  IntakePerson.from(super.json)
    : name = _text(json['name']),
      role = _text(json['role']),
      super.from();
  final String name, role;
}

class IntakeDeadline extends IntakeItem {
  IntakeDeadline.from(super.json)
    : date = json['date'] as String?,
      super.from();
  final String? date;
}

class IntakeGap {
  IntakeGap.from(Json json)
    : question = _text(json['question']),
      why = _text(json['why']);
  final String question, why;
}

class Criterion {
  Criterion.from(Json json)
    : key = _text(json['key']),
      label = _text(json['label']),
      met = json['met'] == true;
  final String key, label;
  final bool met;
}

/// The intake's case draft: each named field, as a lawyer reads it.
class IntakeForm {
  IntakeForm.from(Json json)
    : typeOfAction = [
        ...(json['typeOfAction'] as List? ?? const []).whereType<String>(),
      ],
      venue = json['venue'] as String?,
      parties = [for (final p in _rows(json['parties'])) IntakePerson.from(p)],
      witnesses = [
        for (final p in _rows(json['witnesses'])) IntakePerson.from(p),
      ],
      relationship = _items(json['relationship']),
      roleAndTerms = _items(json['roleAndTerms']),
      reasonGiven = _items(json['reasonGiven']),
      currentStatus = _items(json['currentStatus']),
      clientGoals = _items(json['clientGoals']);
  final List<String> typeOfAction;
  final String? venue;
  final List<IntakePerson> parties, witnesses;
  final List<IntakeItem> relationship,
      roleAndTerms,
      reasonGiven,
      currentStatus,
      clientGoals;
}

List<IntakeItem> _items(Object? value) => [
  for (final i in _rows(value)) IntakeItem.from(i),
];

class CaseIntake {
  CaseIntake.from(Json json)
    : status = _text(json['status']),
      generatedAt = DateTime.tryParse(_text(json['generatedAt'])),
      updatesAllowed = json['updates'] is Map
          ? json['updates']['allowed'] == true
          : false,
      leftToday = json['updates'] is Map && json['updates']['leftToday'] is int
          ? json['updates']['leftToday'] as int
          : 0,
      summary = (json['summary'] as String?)?.trim(),
      people = [for (final p in _rows(json['people'])) IntakePerson.from(p)],
      timeline = [for (final e in _rows(json['timeline'])) IntakeEvent.from(e)],
      facts = _items(json['facts']),
      goals = _items(json['goals']),
      concerns = _items(json['concerns']),
      questions = _items(json['questionsForLawyer']),
      deadlines = [
        for (final d in _rows(json['deadlines'])) IntakeDeadline.from(d),
      ],
      missing = [for (final g in _rows(json['missing'])) IntakeGap.from(g)],
      conflicts = [
        for (final c in _rows(json['conflicts']))
          IntakeItem.from(c, field: 'description'),
      ],
      basics = [for (final c in _rows(json['basics'])) Criterion.from(c)],
      completeness = json['completeness'] is Map
          ? [
              for (final c in _rows(json['completeness']['criteria']))
                Criterion.from(c),
            ]
          : const [],
      ready = json['completeness'] is Map
          ? json['completeness']['ready'] == true
          : false,
      form = IntakeForm.from(
        json['formFields'] is Map
            ? (json['formFields'] as Map).cast<String, dynamic>()
            : const {},
      );

  /// EMPTY, RUNNING, READY, STALE or FAILED.
  final String status;
  final DateTime? generatedAt;
  final bool updatesAllowed;
  final int leftToday;
  final String? summary;
  final List<IntakePerson> people;
  final List<IntakeEvent> timeline;
  final List<IntakeItem> facts, goals, concerns, questions, conflicts;
  final List<IntakeDeadline> deadlines;
  final List<IntakeGap> missing;

  /// The five basics the API worked out from the case; [completeness] is Lawyer Readiness's own
  /// criteria, when that check has run.
  final List<Criterion> basics, completeness;

  /// Lawyer Readiness says the case has what a lawyer needs.
  final bool ready;
  final IntakeForm form;
  bool get running => status == 'RUNNING';
}

/// A stated date this close is flagged: a nudge to show a lawyer, never a calculation.
const urgentWithinDays = 14;

/// Whole days from today (UTC) to [date]; negative once it has passed.
int? daysUntil(String? date, DateTime now) {
  final at = DateTime.tryParse(date ?? '');
  if (at == null) return null;
  final today = DateTime.utc(now.year, now.month, now.day);
  final day = DateTime.utc(at.year, at.month, at.day);
  return day.difference(today).inDays;
}

/// The urgent dates first, soonest first; the rest after them in the order given.
List<T> urgentFirst<T extends IntakeDeadline>(List<T> items, DateTime now) {
  final urgent = [
    for (final i in items)
      if (daysUntil(i.date, now) case final d?
          when d >= 0 && d <= urgentWithinDays)
        i,
  ]..sort((a, b) => daysUntil(a.date, now)!.compareTo(daysUntil(b.date, now)!));
  return [...urgent, ...items.where((i) => !urgent.contains(i))];
}

// ---------------------------------------------------------------------------------------------
// The Overview

/// On a phone a long list shows this many, then "Show more".
const compactListLimit = 5;

/// The intake overview: the readiness banner, then each section. [timeline] stands in for the
/// intake's own read-only timeline; it's given the intake's events to suggest.
class IntakeOverview extends StatefulWidget {
  const IntakeOverview({
    super.key,
    required this.repo,
    required this.caseId,
    required this.tenant,
    required this.onOpenChat,
    required this.onOpenDocument,
    this.timeline,
    this.onAddProof,
    this.onGetLawyer,
    this.pollEvery = const Duration(seconds: 4),
  });
  final CaseRepository repo;
  final String caseId, tenant;
  final VoidCallback onOpenChat;

  /// Still needed's "Add it": the Add proof sheet. None, no button.
  final VoidCallback? onAddProof;

  /// The readiness card's Get a lawyer, once the case has what a lawyer needs. None (PH), none.
  final VoidCallback? onGetLawyer;
  final void Function(String documentId, String name) onOpenDocument;
  final Widget Function(List<IntakeEvent> generated)? timeline;
  final Duration pollEvery;
  @override
  State<IntakeOverview> createState() => IntakeOverviewState();
}

/// Public so the Overview's pull-to-refresh can wait for [load].
class IntakeOverviewState extends State<IntakeOverview> {
  CaseIntake? intake;
  bool failed = false, updating = false;
  String? updateError;
  Timer? poll;
  int run = 0;
  String get path => '/client/cases/${Uri.encodeComponent(widget.caseId)}';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  void show(Object? data) {
    if (data is! Map) return;
    final next = CaseIntake.from(data.cast<String, dynamic>());
    setState(() {
      intake = next;
      failed = false;
    });
    poll?.cancel();
    if (next.running) poll = Timer(widget.pollEvery, load);
  }

  Future<void> load() async {
    final current = ++run;
    try {
      final data = await widget.repo.request('GET', '$path/intake');
      if (mounted && current == run) show(data);
    } catch (_) {
      if (mounted && current == run) setState(() => failed = true);
    }
  }

  Future<void> update() async {
    setState(() {
      updating = true;
      updateError = null;
    });
    try {
      final data = await widget.repo.request('POST', '$path/intake/refresh');
      if (!mounted) return;
      ++run;
      show(data);
    } catch (e) {
      if (mounted) {
        setState(
          () => updateError = label(
            context,
            'Couldn’t update your overview. Try again.',
            '개요를 업데이트하지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final data = intake;
    if (data == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (failed)
            Row(
              children: [
                Expanded(
                  child: Text(
                    t('Couldn’t load your overview.', '개요를 불러오지 못했습니다.'),
                    style: TextStyle(color: b.muted),
                  ),
                ),
                TextButton(
                  key: const ValueKey('intake-retry'),
                  onPressed: load,
                  child: Text(t('Try again', '다시 시도')),
                ),
              ],
            )
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            ),
          if (widget.timeline case final timeline?) ...[
            const SizedBox(height: 22),
            timeline(const []),
          ],
        ],
      );
    }
    final sections = _Sections(
      intake: data,
      context: context,
      onOpenChat: widget.onOpenChat,
      onOpenDocument: widget.onOpenDocument,
      onAddProof: widget.onAddProof,
      editableTimeline: widget.timeline?.call(data.timeline),
    );
    final gap = const SizedBox(height: 16);
    return Column(
      key: const ValueKey('intake-overview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReadinessBanner(
          intake: data,
          tenant: widget.tenant,
          updating: updating,
          onUpdate: update,
          onContinue: widget.onOpenChat,
          onGetLawyer: widget.onGetLawyer,
        ),
        if (updateError != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(updateError!, style: TextStyle(color: b.danger)),
          ),
        for (final s in sections.ordered) ...[gap, s],
        if (sections.empties.isNotEmpty) ...[
          gap,
          NothingYet(sections: sections.empties),
        ],
      ],
    );
  }
}

/// The disclaimer under the Overview.
Widget overviewDisclaimer(BuildContext context) => Text(
  label(
    context,
    'This is what we’ve gathered from you so far, to help a lawyer get up to speed quickly. It isn’t legal advice.',
    '변호사가 사건을 빠르게 파악할 수 있도록 지금까지 알려 주신 내용을 정리했습니다. 법률 자문은 아닙니다.',
  ),
  style: TextStyle(fontSize: 12.5, height: 1.5, color: Brand.of(context).muted),
);

/// A section with nothing to show yet: its title, and what will appear there.
typedef EmptySection = ({String title, String empty});

/// Builds each section once, in the phone's order, and collects the empty ones.
class _Sections {
  _Sections({
    required this.intake,
    required this.context,
    required this.onOpenChat,
    required this.onOpenDocument,
    this.onAddProof,
    this.editableTimeline,
  }) {
    build();
  }
  final CaseIntake intake;
  final BuildContext context;
  final VoidCallback onOpenChat;
  final VoidCallback? onAddProof;
  final void Function(String, String) onOpenDocument;
  final Widget? editableTimeline;
  final ordered = <Widget>[];
  final empties = <EmptySection>[];

  String t(String en, String ko) => label(context, en, ko);
  Brand get b => Brand.of(context);

  void section(
    String key,
    String title,
    bool has,
    String empty,
    Widget Function() card,
  ) {
    if (has) {
      ordered.add(KeyedSubtree(key: ValueKey('intake-$key'), child: card()));
    } else if (intake.running) {
      ordered.add(_SectionPlaceholder(title: title));
    } else {
      empties.add((title: title, empty: empty));
    }
  }

  Widget sources(List<IntakeSource> list, {bool warn = false}) => SourceChip(
    sources: list,
    onOpenChat: onOpenChat,
    onOpenDocument: onOpenDocument,
    warn: warn,
  );

  void build() {
    final i = intake;
    final small = TextStyle(fontSize: 12.5, height: 1.4, color: b.muted);

    section(
      'still-needed',
      t('Still needed', '아직 필요한 정보'),
      i.missing.isNotEmpty,
      t('Nothing obvious is missing yet.', '아직 빠진 내용은 없어 보입니다.'),
      () => _Card(
        title: t('Still needed', '아직 필요한 정보'),
        children: [
          for (final (n, g) in i.missing.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: CircleAvatar(
                      radius: 11,
                      backgroundColor: b.line,
                      child: Text(
                        '${n + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: b.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.question, style: TextStyle(color: b.text)),
                        if (g.why.isNotEmpty) Text(g.why, style: small),
                        // Add it (a document or photo) or answer it in the interview.
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (onAddProof != null)
                              OutlinedButton.icon(
                                key: ValueKey('still-needed-add-$n'),
                                onPressed: onAddProof,
                                icon: const Icon(Icons.add, size: 16),
                                label: Text(t('Add it', '추가하기')),
                              ),
                            TextButton(
                              key: ValueKey('still-needed-answer-$n'),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: onOpenChat,
                              child: Text(
                                t('Answer in the interview →', '인터뷰에서 답하기 →'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    final now = DateTime.now();
    final locale = Localizations.localeOf(context).toLanguageTag();
    section(
      'deadlines',
      t('Deadlines you’ve mentioned', '언급한 기한'),
      i.deadlines.isNotEmpty,
      t(
        'A deadline, hearing date or time limit you or a document mentions will show up here — exactly as stated, never worked out for you.',
        '직접 또는 서류에서 언급된 기한, 심리 날짜, 시효가 여기에 표시됩니다. 말씀하신 그대로이며 따로 계산하지 않습니다.',
      ),
      () => _Card(
        title: t('Dates you’ve mentioned', '언급한 날짜'),
        children: [
          for (final d in urgentFirst(i.deadlines, now))
            _Deadline(
              deadline: d,
              now: now,
              locale: locale,
              sources: sources(d.sources),
            ),
          Text(
            t(
              'Shown exactly as stated — never worked out for you.',
              '말씀하신 그대로 표시하며, 따로 계산하지 않습니다.',
            ),
            style: small,
          ),
        ],
      ),
    );

    section(
      'double-check',
      t('Things to double-check', '다시 확인할 내용'),
      i.conflicts.isNotEmpty,
      t(
        'If something you’ve said doesn’t match a document — or two documents disagree — we’ll flag it here rather than guess which is right.',
        '말씀하신 내용이 서류와 다르거나 서류끼리 서로 다르면, 어느 쪽이 맞는지 추측하지 않고 여기에 표시합니다.',
      ),
      () => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: b.notice.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: b.notice.withValues(alpha: .5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: b.notice),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      t('Double-check', '다시 확인'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final c in i.conflicts)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.text, style: TextStyle(color: b.text)),
                    sources(c.sources, warn: true),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    section(
      'summary',
      t('Summary', '요약'),
      i.summary?.isNotEmpty == true,
      t(
        'Once you’ve told us a bit about your case, you’ll get a short AI summary of it here.',
        '사건에 대해 조금 알려 주시면 여기에 짧은 AI 요약이 표시됩니다.',
      ),
      () => _Card(
        title: t('Summary', '요약'),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                key: const ValueKey('summary-ai-chip'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: b.accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  t('✦ AI-written', '✦ AI 작성'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: b.accent,
                  ),
                ),
              ),
              Text(
                t('Check it against what you said', '말씀하신 내용과 비교해 확인하세요'),
                style: small,
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            i.summary ?? '',
            style: display(19).copyWith(color: b.text, height: 1.5),
          ),
        ],
      ),
    );

    // The case draft always has rows: "Not yet known" where nothing's been said.
    ordered.add(
      KeyedSubtree(
        key: const ValueKey('intake-case-draft'),
        child: _Card(
          title: t('Case draft', '사건 초안'),
          children: [for (final r in draftRows()) _DraftRow(r.$1, r.$2)],
        ),
      ),
    );

    if (editableTimeline case final timeline?) {
      ordered.add(timeline);
    } else {
      section(
        'timeline',
        t('Timeline', '사건 경과'),
        i.timeline.isNotEmpty,
        t(
          'As you tell us what happened and when, we’ll put together a timeline here.',
          '무슨 일이 언제 있었는지 알려 주시면 여기에 사건 경과를 정리합니다.',
        ),
        () => _Card(
          title: t('Timeline', '사건 경과'),
          children: [
            _ShowMore(
              what: t('events', '사건'),
              items: [
                for (final e in i.timeline)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (e.date != null &&
                            e.precision != DatePrecision.unknown)
                          Text(
                            formatEventDate(
                              e.precision.cut(e.date) ?? e.date!,
                              e.precision,
                              locale,
                            ),
                            style: small,
                          ),
                        Text(e.text, style: TextStyle(color: b.text)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    section(
      'facts',
      t('Key facts', '주요 사실'),
      i.facts.isNotEmpty,
      t(
        'Important facts you mention or that come up in your documents will be collected here.',
        '말씀하시거나 서류에 나온 중요한 사실이 여기에 모입니다.',
      ),
      () => _Card(
        title: t('Key facts', '주요 사실'),
        children: [
          _ShowMore(
            what: t('facts', '사실'),
            items: [
              for (final f in i.facts)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: b.line)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // What the client said themselves, tagged as the design has it.
                      if (f.sources.any((s) => s.kind == 'CLIENT'))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: YouSaidTag(
                            key: ValueKey('fact-you-said-${f.id}'),
                          ),
                        ),
                      Text(f.text, style: TextStyle(color: b.text)),
                      sources(f.sources),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    section(
      'people',
      t('People involved', '관련된 사람'),
      i.people.isNotEmpty,
      t(
        'Anyone else involved — an employer, a landlord, a witness — will show up here as you mention them.',
        '고용주, 집주인, 증인 등 관련된 사람을 언급하면 여기에 표시됩니다.',
      ),
      () => _Card(
        title: t('People involved', '관련된 사람'),
        children: [
          // Two to a row, as the design's grid; one on a narrow phone or with large text.
          LayoutBuilder(
            builder: (context, box) {
              final two =
                  box.maxWidth >= MediaQuery.textScalerOf(context).scale(300);
              final width = two ? (box.maxWidth - 8) / 2 : box.maxWidth;
              return Wrap(
                key: const ValueKey('people-grid'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in i.people)
                    Container(
                      width: width,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: b.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ExcludeSemantics(
                            child: CircleAvatar(
                              radius: 16,
                              backgroundColor: b.accent.withValues(alpha: .16),
                              child: Text(
                                initialsOf(p.name),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: b.accent,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            p.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: b.text,
                            ),
                          ),
                          if (p.role.isNotEmpty) Text(p.role, style: small),
                          sources(p.sources),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );

    Widget bullets(String title, List<IntakeItem> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow(title),
        const SizedBox(height: 8),
        for (final it in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('•  ', style: TextStyle(color: b.text)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(it.text, style: TextStyle(color: b.text)),
                      sources(it.sources),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    section(
      'goals',
      t('Your goals and concerns', '원하는 결과와 걱정'),
      i.goals.isNotEmpty || i.concerns.isNotEmpty,
      t(
        'Tell us what you’re hoping for and what’s worrying you, and we’ll list it here for your lawyer.',
        '원하는 결과와 걱정되는 점을 알려 주시면 변호사를 위해 여기에 정리합니다.',
      ),
      () => BrandPanel(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (i.goals.isNotEmpty)
              bullets(t('What you want', '원하는 결과'), i.goals),
            if (i.goals.isNotEmpty && i.concerns.isNotEmpty)
              const SizedBox(height: 12),
            if (i.concerns.isNotEmpty)
              bullets(t('What worries you', '걱정되는 점'), i.concerns),
          ],
        ),
      ),
    );

    section(
      'questions',
      t('Questions for your lawyer', '변호사에게 할 질문'),
      i.questions.isNotEmpty,
      t(
        'Ask the AI anything you’d like a lawyer’s view on — it can’t answer for them, but it will save the question here.',
        '변호사의 의견이 궁금한 점을 AI에게 물어보세요. AI가 대신 답할 수는 없지만 질문을 여기에 저장합니다.',
      ),
      () => _Card(
        title: t('Questions for your lawyer', '변호사에게 할 질문'),
        children: [
          for (final q in i.questions)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: b.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q.text, style: TextStyle(color: b.text)),
                  sources(q.sources),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The case draft's rows (web's caseDraftRows); an empty value reads "Not yet known".
  List<(String, String)> draftRows() {
    final f = intake.form;
    String joined(List<IntakeItem> items) =>
        items.map((i) => i.text).join(' · ');
    return [
      (t('Type of action', '사건 유형'), f.typeOfAction.join(', ')),
      (t('Venue', '관할 지역'), f.venue ?? ''),
      (
        t('Parties', '당사자'),
        f.parties
            .map((p) => p.role.isEmpty ? p.name : '${p.name} (${p.role})')
            .join(' · '),
      ),
      (t('Relationship', '관계'), joined(f.relationship)),
      (t('Role & terms', '역할 및 조건'), joined(f.roleAndTerms)),
      (t('Reason given', '상대방이 밝힌 이유'), joined(f.reasonGiven)),
      (t('Where things stand', '지금 상황'), joined(f.currentStatus)),
      (t('Witnesses', '목격자'), f.witnesses.map((p) => p.name).join(', ')),
      (t('Client wants', '의뢰인이 원하는 결과'), joined(f.clientGoals)),
    ];
  }
}

/// Up to two initials for a name's avatar: "Jane Smith" → "JS"; blank → "?".
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return '?';
  final letters = [
    words.first,
    if (words.length > 1) words.last,
  ].map((w) => w.characters.first.toUpperCase());
  return letters.join();
}

/// The design's "You said" tag on what the client told us themselves.
class YouSaidTag extends StatelessWidget {
  const YouSaidTag({super.key});
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: b.accent.withValues(alpha: .6)),
      ),
      child: Text(
        label(context, 'You said', '직접 말한 내용'),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: b.accent,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => BrandPanel(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [Eyebrow(title), const SizedBox(height: 10), ...children],
    ),
  );
}

class _SectionPlaceholder extends StatelessWidget {
  const _SectionPlaceholder({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => _Card(
    title: title,
    children: const [
      Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: LinearProgressIndicator(),
      ),
    ],
  );
}

class _DraftRow extends StatelessWidget {
  const _DraftRow(this.name, this.value);
  final String name, value;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: b.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              name.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .5,
                color: b.muted,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Text(
              value.isEmpty
                  ? label(context, 'Not yet known', '아직 확인되지 않음')
                  : value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                color: value.isEmpty ? b.muted : b.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Deadline extends StatelessWidget {
  const _Deadline({
    required this.deadline,
    required this.now,
    required this.locale,
    required this.sources,
  });
  final IntakeDeadline deadline;
  final DateTime now;
  final String locale;
  final Widget sources;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final days = daysUntil(deadline.date, now);
    final passed = days != null && days < 0;
    final urgent = days != null && days >= 0 && days <= urgentWithinDays;
    final at = DateTime.tryParse(deadline.date ?? '');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: urgent ? b.danger.withValues(alpha: .08) : null,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: urgent ? b.danger.withValues(alpha: .6) : b.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The date sits beside the deadline, and goes under it when they don't fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                deadline.text,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: passed ? b.muted : b.text,
                  decoration: passed ? TextDecoration.lineThrough : null,
                ),
              ),
              if (at != null)
                Text(
                  DateFormat.yMMMd(locale).format(at),
                  style: TextStyle(
                    fontSize: 12,
                    color: urgent ? b.danger : b.muted,
                  ),
                ),
            ],
          ),
          if (urgent)
            Text(
              '${days == 0
                  ? t('Today', '오늘')
                  : days == 1
                  ? t('Tomorrow', '내일')
                  : t('In $days days', '$days일 후')}${t(' — check this with a lawyer soon.', ' — 빨리 변호사와 확인하세요.')}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: b.danger,
              ),
            ),
          if (passed)
            Text(
              t(
                'This date has passed. Mention it to your lawyer.',
                '이 날짜는 지났습니다. 변호사에게 알려 주세요.',
              ),
              style: TextStyle(fontSize: 12, color: b.muted),
            ),
          sources,
        ],
      ),
    );
  }
}

/// The first few of a long list, and a button for the rest.
class _ShowMore extends StatefulWidget {
  const _ShowMore({required this.items, required this.what});
  final List<Widget> items;
  final String what;
  @override
  State<_ShowMore> createState() => _ShowMoreState();
}

class _ShowMoreState extends State<_ShowMore> {
  bool all = false;
  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final hidden = items.length - compactListLimit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...all ? items : items.take(compactListLimit),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              onPressed: () => setState(() => all = !all),
              child: Text(
                all
                    ? label(context, 'Show fewer', '접기')
                    : label(
                        context,
                        'Show $hidden more ${widget.what}',
                        '${widget.what} $hidden개 더 보기',
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

/// What one source reads as: the case form, the interview, or a document (web's sourceLabels).
String sourceLabel(BuildContext context, IntakeSource s) {
  String t(String en, String ko) => label(context, en, ko);
  if (s.kind == 'CASE_DETAILS') return t('You entered', '직접 입력한 내용');
  if (s.kind == 'CLIENT') return t('You said', '상담에서 말한 내용');
  final name = s.documentName;
  final page = s.page;
  if (name == null || name.isEmpty) {
    return page == null
        ? t('From a document', '서류에서 가져온 내용')
        : t('From a document, p.$page', '서류 $page쪽에서 가져온 내용');
  }
  return page == null
      ? t('From $name', '$name에서 가져온 내용')
      : t('From $name, p.$page', '$name $page쪽에서 가져온 내용');
}

/// Where an item came from, as one chip: one source opens straight away; several open a sheet.
/// A source that is only the case form has nowhere to go, so it stays plain text.
class SourceChip extends StatelessWidget {
  const SourceChip({
    super.key,
    required this.sources,
    required this.onOpenChat,
    required this.onOpenDocument,
    this.warn = false,
  });
  final List<IntakeSource> sources;
  final VoidCallback onOpenChat;
  final void Function(String documentId, String name) onOpenDocument;
  final bool warn;

  void open(IntakeSource s, String name) {
    if (s.kind == 'CLIENT') {
      onOpenChat();
    } else if (s.documentId != null) {
      onOpenDocument(s.documentId!, s.documentName ?? name);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    final b = Brand.of(context);
    final color = warn ? b.notice : b.muted;
    final first = sourceLabel(context, sources.first);
    final text = sources.length > 1
        ? '$first · ${label(context, '+${sources.length - 1} more', '+${sources.length - 1}개 더 보기')}'
        : first;
    final openable = sources.where((s) => s.openable).toList();
    if (openable.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(text, style: TextStyle(fontSize: 12.5, color: color)),
      );
    }
    return TextButton(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 44),
        alignment: AlignmentDirectional.centerStart,
        foregroundColor: b.accent,
      ),
      onPressed: () {
        if (sources.length == 1) {
          open(sources.single, first);
          return;
        }
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (sheet) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final s in sources)
                  s.openable
                      ? TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            alignment: AlignmentDirectional.centerStart,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                          ),
                          onPressed: () {
                            Navigator.pop(sheet);
                            open(s, sourceLabel(context, s));
                          },
                          child: Text(sourceLabel(context, s)),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          child: Text(
                            sourceLabel(context, s),
                            style: TextStyle(color: b.muted),
                          ),
                        ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          decoration: TextDecoration.underline,
        ),
      ),
    );
  }
}

/// The empty sections, folded under one line.
class NothingYet extends StatefulWidget {
  const NothingYet({super.key, required this.sections});
  final List<EmptySection> sections;
  @override
  State<NothingYet> createState() => _NothingYetState();
}

class _NothingYetState extends State<NothingYet> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final n = widget.sections.length;
    return Container(
      key: const ValueKey('intake-nothing-yet'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => setState(() => open = !open),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        n == 1
                            ? label(
                                context,
                                'Nothing here yet · 1 section',
                                '아직 내용이 없는 항목 1개',
                              )
                            : label(
                                context,
                                'Nothing here yet · $n sections',
                                '아직 내용이 없는 항목 $n개',
                              ),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: b.text,
                        ),
                      ),
                    ),
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      color: b.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in widget.sections)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.title,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: b.text,
                            ),
                          ),
                          Text(
                            s.empty,
                            style: TextStyle(fontSize: 13, color: b.muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// Readiness

/// The basics' labels in Korean (the API writes them in English).
const _basicsKo = {
  'The problem': '문제',
  'Where in the UK': '영국 내 지역',
  'Where': '장소',
  'The other side': '상대방',
  'What happened and when': '있었던 일과 시기',
  'What you want': '원하는 결과',
};

/// "5 min ago" ("5분 전"): how long since the overview was written.
String timeAgo(BuildContext context, DateTime at, {DateTime? now}) {
  final gap = (now ?? DateTime.now()).difference(at);
  String t(String en, String ko) => label(context, en, ko);
  if (gap.inMinutes < 1) return t('just now', '방금');
  if (gap.inHours < 1) {
    return t('${gap.inMinutes} min ago', '${gap.inMinutes}분 전');
  }
  if (gap.inDays < 1) return t('${gap.inHours} h ago', '${gap.inHours}시간 전');
  if (gap.inDays < 7) {
    return gap.inDays == 1
        ? t('yesterday', '어제')
        : t('${gap.inDays} days ago', '${gap.inDays}일 전');
  }
  return DateFormat.yMMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(at.toLocal());
}

/// Where the case stands: how many of the things a lawyer needs are in, whether the overview is
/// current (with Update), and the next step (web's readiness-banner.tsx).
class ReadinessBanner extends StatelessWidget {
  const ReadinessBanner({
    super.key,
    required this.intake,
    required this.tenant,
    required this.updating,
    required this.onUpdate,
    required this.onContinue,
    this.onGetLawyer,
  });
  final CaseIntake intake;
  final String tenant;
  final bool updating;
  final VoidCallback onUpdate, onContinue;

  /// Get a lawyer, the next step once nothing is left; none (PH), Continue stays.
  final VoidCallback? onGetLawyer;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final ko = korean(context);
    // An empty basics list from the API is as good as none: Lawyer Readiness's own then.
    final fromApi = intake.basics.isEmpty && intake.completeness.isNotEmpty;
    final criteria = fromApi ? intake.completeness : intake.basics;
    if (criteria.isEmpty) return const SizedBox.shrink();
    final lawyerReady = intake.ready;
    final met = criteria.where((c) => c.met).length;
    final total = criteria.length;
    final left = total - met;
    // KR has no daily limit on updates, so there's no count to show or run out of.
    final unlimited = tenant == 'KR';
    final canUpdate =
        intake.updatesAllowed && (unlimited || intake.leftToday > 0);
    String name(Criterion c) =>
        fromApi || !ko ? c.label : _basicsKo[c.label] ?? c.label;

    final next = left == 0
        ? lawyerReady
              ? t(
                  'You have what a lawyer needs to get started.',
                  '변호사가 검토를 시작하는 데 필요한 정보가 준비되었습니다.',
                )
              : t(
                  'The basics are covered. Keep going in the interview to add the detail.',
                  '기본 내용이 모두 작성되었습니다. 인터뷰를 계속해 세부 내용을 추가하세요.',
                )
        : fromApi
        ? left == 1
              ? t(
                  '1 thing left before we can suggest the right lawyer.',
                  '변호사를 추천하기까지 항목 1개가 남았습니다.',
                )
              : t(
                  '$left things left before we can suggest the right lawyer.',
                  '변호사를 추천하기까지 항목 $left개가 남았습니다.',
                )
        : left == 1
        ? t(
            '1 of the basics still to cover — the interview will ask about it.',
            '아직 기본 항목 1개가 남았습니다. 인터뷰에서 질문할 예정입니다.',
          )
        : t(
            '$left of the basics still to cover — the interview will ask about them.',
            '아직 기본 항목 $left개가 남았습니다. 인터뷰에서 질문할 예정입니다.',
          );

    return Semantics(
      container: true,
      label: t('Where your case stands', '사건 진행 상황'),
      child: Container(
        key: const ValueKey('intake-readiness'),
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
        decoration: BoxDecoration(
          color: b.panel,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: b.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lawyerReady
                  ? t('Ready for a lawyer', '변호사 상담 준비 완료')
                  : fromApi
                  ? t('Lawyer readiness', '변호사 상담 준비도')
                  : t('Your case so far', '지금까지의 사건 내용'),
              style: eyebrowStyle(context),
            ),
            const SizedBox(height: 4),
            Text(
              fromApi
                  ? t(
                      '$met of $total things a lawyer needs',
                      '변호사에게 필요한 정보 $total개 중 $met개 완료',
                    )
                  : t(
                      '$met of $total basics covered',
                      '기본 항목 $total개 중 $met개 완료',
                    ),
              style: display(22).copyWith(color: b.text),
            ),
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (final (i, c) in criteria.indexed) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: c.met ? b.accent : b.line,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in criteria)
                  Semantics(
                    label:
                        '${name(c)}${c.met ? t(' — done', ' — 완료') : t(' — still needed', ' — 필요')}',
                    excludeSemantics: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: c.met ? b.success.withValues(alpha: .14) : null,
                        borderRadius: BorderRadius.circular(99),
                        border: c.met ? null : Border.all(color: b.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (c.met) ...[
                            Icon(Icons.check, size: 12, color: b.success),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              name(c),
                              style: TextStyle(fontSize: 12, color: b.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _Freshness(
              intake: intake,
              canUpdate: canUpdate,
              unlimited: unlimited,
              updating: updating,
              onUpdate: onUpdate,
            ),
            const SizedBox(height: 10),
            // Nothing left: Get a lawyer leads, and the interview is still there.
            if (left == 0 && onGetLawyer != null) ...[
              FilledButton.icon(
                key: const ValueKey('intake-get-lawyer'),
                onPressed: onGetLawyer,
                icon: const Icon(Icons.gavel_outlined, size: 16),
                label: Text(t('Get a lawyer', '변호사 찾기')),
              ),
              TextButton(
                key: const ValueKey('intake-continue'),
                onPressed: onContinue,
                child: Text(t('Continue the interview', '인터뷰 계속하기')),
              ),
            ] else
              FilledButton.icon(
                key: const ValueKey('intake-continue'),
                onPressed: onContinue,
                icon: const Icon(Icons.arrow_forward, size: 16),
                label: Text(t('Continue the interview', '인터뷰 계속하기')),
              ),
            const SizedBox(height: 8),
            Text(next, style: TextStyle(fontSize: 12, color: b.muted)),
          ],
        ),
      ),
    );
  }
}

class _Freshness extends StatelessWidget {
  const _Freshness({
    required this.intake,
    required this.canUpdate,
    required this.unlimited,
    required this.updating,
    required this.onUpdate,
  });
  final CaseIntake intake;
  final bool canUpdate, unlimited, updating;
  final VoidCallback onUpdate;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    Widget dot(Color color) => Container(
      width: 7,
      height: 7,
      margin: const EdgeInsets.only(right: 6),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    TextStyle style(Color color) => TextStyle(fontSize: 12.5, color: color);
    switch (intake.status) {
      case 'RUNNING':
        return Semantics(
          liveRegion: true,
          child: Row(
            children: [
              dot(b.accent),
              Expanded(
                child: Text(
                  t(
                    'Updating your overview — usually a minute or two',
                    '사건 개요를 업데이트하고 있습니다. 보통 1~2분 정도 걸립니다.',
                  ),
                  style: style(b.muted),
                ),
              ),
            ],
          ),
        );
      case 'STALE':
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dot(b.notice),
                Flexible(
                  child: Text(
                    t(
                      'Your latest message isn’t included yet',
                      '최근 메시지는 아직 반영되지 않았습니다.',
                    ),
                    style: style(b.text),
                  ),
                ),
              ],
            ),
            OutlinedButton(
              key: const ValueKey('intake-update'),
              onPressed: updating || !canUpdate ? null : onUpdate,
              child: Text(
                updating
                    ? t('Updating…', '업데이트 중…')
                    : unlimited
                    ? t('Update', '업데이트')
                    : canUpdate
                    ? t(
                        'Update · ${intake.leftToday} left today',
                        '업데이트 · 오늘 ${intake.leftToday}회 남음',
                      )
                    : t('No updates left today', '오늘 이용 가능한 업데이트를 모두 사용했습니다.'),
              ),
            ),
          ],
        );
      case 'FAILED':
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              t(
                'We couldn’t put your overview together. Nothing was lost.',
                '개요를 작성하지 못했습니다. 입력한 내용은 그대로 보관되어 있습니다.',
              ),
              style: style(b.danger),
            ),
            OutlinedButton.icon(
              key: const ValueKey('intake-update'),
              onPressed: updating ? null : onUpdate,
              icon: const Icon(Icons.refresh, size: 14),
              label: Text(t('Try again', '다시 시도')),
            ),
          ],
        );
      case 'READY':
        final at = intake.generatedAt;
        if (at == null) return const SizedBox.shrink();
        return Row(
          children: [
            dot(b.success),
            Expanded(
              child: Text(
                t(
                  'Up to date · updated ${timeAgo(context, at)}',
                  '최신 상태 · ${timeAgo(context, at)} 업데이트됨',
                ),
                style: style(b.muted),
              ),
            ),
          ],
        );
    }
    return const SizedBox.shrink();
  }
}
