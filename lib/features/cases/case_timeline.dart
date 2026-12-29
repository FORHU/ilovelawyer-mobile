import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import '../documents/documents_repository.dart';
import '../documents/original_preview.dart';
import 'client_shell.dart';
import 'timeline_events.dart';

// The case timeline the client keeps, as the web app's case-timeline.tsx and
// timeline-editor.tsx: saved events with their dates (approximate or disputed where the client
// says so), people, explanation and linked evidence; the intake's suggested events to review
// and save; an editor for adding and changing them.

/// The saved timeline, with "Add event", each event's "Edit event", and the suggestions.
class CaseTimeline extends StatefulWidget {
  const CaseTimeline({
    super.key,
    required this.api,
    required this.caseId,
    this.docs,
    this.generated,
  });
  final TimelineApi api;
  final String caseId;

  /// The intake's events, when the page already has them; otherwise they're fetched here.
  final List<IntakeEvent>? generated;

  /// Opens a linked case file; without it a file shows as its name.
  final DocumentsRepository? docs;
  @override
  State<CaseTimeline> createState() => _CaseTimelineState();
}

class _CaseTimelineState extends State<CaseTimeline> {
  List<TimelineEvent>? saved;
  List<IntakeEvent> generated = const [];
  List<EvidenceChoice> choices = const [];
  bool failed = false;
  int run = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final current = ++run;
    setState(() => failed = false);
    final suggestions = widget.generated != null
        ? Future.value(const <IntakeEvent>[])
        : widget.api
              .suggestions(widget.caseId)
              .then<List<IntakeEvent>>(
                (v) => v,
                onError: (_) => const <IntakeEvent>[],
              );
    final evidence = widget.api
        .evidence(widget.caseId)
        .then<List<EvidenceChoice>>(
          (v) => v,
          onError: (_) => const <EvidenceChoice>[],
        );
    try {
      final events = await widget.api.events(widget.caseId);
      final results = (await suggestions, await evidence);
      if (!mounted || current != run) return;
      setState(() {
        saved = events;
        generated = results.$1;
        choices = results.$2;
      });
    } catch (_) {
      if (mounted && current == run) setState(() => failed = true);
    }
  }

  Future<void> edit(EventDraft draft) async {
    final row = await Navigator.of(context).push<TimelineEvent>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TimelineEventPage(
          api: widget.api,
          caseId: widget.caseId,
          draft: draft,
          choices: choices,
        ),
      ),
    );
    if (!mounted) return;
    if (row != null) {
      setState(() => saved = withSaved(saved ?? const [], row));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(label(context, 'Event saved.', '사건을 저장했습니다.')),
          ),
        );
    }
    // Another device may have changed it, or a conflict sent the client back here.
    load();
  }

  Future<void> open(EventLink link, String name) async {
    final docs = widget.docs;
    if (docs == null) return;
    final strings = AppLocalizations.of(context)!;
    try {
      await showCaseOriginal(context, docs, widget.caseId, link.itemId, name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(strings.openFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final strings = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String t(String en, String ko) => label(context, en, ko);
    final rows = saved;
    final byLink = {for (final c in choices) c.link: c};
    final suggestions = rows == null
        ? const <({IntakeEvent item, bool unique})>[]
        : intakeSuggestions(widget.generated ?? generated, rows);
    final documentIds = [
      for (final c in choices)
        if (c.link.kind == 'DOCUMENT') c.link.itemId,
    ];
    TextStyle small([Color? color]) =>
        TextStyle(fontSize: 13, height: 1.45, color: color ?? b.muted);

    String when(TimelineFields e) => [
      e.date == null
          ? t('Unknown date', '날짜 미상')
          : formatEventDate(e.date!, e.precision, locale),
      if (e.approximate) t('Approximate date', '대략적인 날짜'),
      if (e.disputed) t('Disputed date', '당사자 간에 의견이 다른 날짜'),
    ].join(' · ');

    Widget event(TimelineEvent e) => Padding(
      key: ValueKey('timeline-event-${e.id}'),
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7, right: 12),
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: b.accent,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.title, style: display(18).copyWith(color: b.text)),
                const SizedBox(height: 3),
                Text(when(e), style: small()),
                if (e.people.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${t('People involved', '관련된 사람')} · ${e.people.join(', ')}',
                      style: small(b.text),
                    ),
                  ),
                if (e.explanation?.isNotEmpty == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(e.explanation!, style: small(b.text)),
                  ),
                if (e.links.isNotEmpty)
                  Wrap(
                    spacing: 12,
                    children: [
                      for (final link in e.links)
                        if (byLink[link] case final choice?)
                          link.kind == 'DOCUMENT' && widget.docs != null
                              ? TextButton.icon(
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(Icons.north_east, size: 16),
                                  label: Text(choice.label),
                                  onPressed: () => open(link, choice.label),
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: Text(
                                    choice.label,
                                    style: small(b.text),
                                  ),
                                )
                        else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              t('Unavailable evidence', '이용할 수 없는 증거'),
                              style: small(),
                            ),
                          ),
                    ],
                  ),
                TextButton(
                  key: ValueKey('timeline-edit-${e.id}'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => edit(
                    EventDraft(
                      id: e.id,
                      revision: e.revision,
                      intakeItemId: e.intakeItemId,
                      fields: e,
                    ),
                  ),
                  child: Text(t('Edit event', '사건 수정')),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Column(
      key: const ValueKey('case-timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The title and Add event share a line, and Add event goes under it when they don't fit
        // (large text on a narrow phone).
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Eyebrow(t('Case timeline', '사건 연표')),
            if (rows != null)
              TextButton.icon(
                key: const ValueKey('timeline-add'),
                onPressed: () => edit(EventDraft(fields: initialFields())),
                icon: const Icon(Icons.add, size: 18),
                label: Text(t('Add a date', '날짜 추가')),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (failed)
          Row(
            children: [
              Expanded(
                child: Text(
                  t('Could not load saved events.', '저장된 사건을 불러오지 못했습니다.'),
                  style: small(b.danger),
                ),
              ),
              TextButton(
                key: const ValueKey('timeline-retry'),
                onPressed: load,
                child: Text(t('Try again', '다시 시도')),
              ),
            ],
          )
        else if (rows == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          )
        else if (rows.isEmpty)
          Text(strings.emptyTimeline, style: TextStyle(color: b.muted))
        else
          for (final e in rows) event(e),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            t('Suggested timeline events', '연표에 추가할 추천 사건'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: b.text,
            ),
          ),
          const SizedBox(height: 6),
          for (final (i, s) in suggestions.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: b.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.item.text, style: TextStyle(color: b.text)),
                  if (s.item.date != null &&
                      s.item.precision != DatePrecision.unknown)
                    Text(
                      formatEventDate(
                        s.item.precision.cut(s.item.date) ?? s.item.date!,
                        s.item.precision,
                        locale,
                      ),
                      style: small(),
                    ),
                  TextButton(
                    key: ValueKey('timeline-suggestion-$i'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => edit(
                      EventDraft(
                        fields: initialFields(s.item, documentIds),
                        intakeItemId: s.unique ? s.item.id : null,
                      ),
                    ),
                    child: Text(
                      s.unique
                          ? t('Review and save event', '검토 후 사건 저장')
                          : t('Create a separate event', '별도 사건 만들기'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// How many evidence choices show before "Show more evidence".
const _evidenceShown = 8;

/// Adds an event, or edits a saved one. Pops with the saved event.
class TimelineEventPage extends StatefulWidget {
  const TimelineEventPage({
    super.key,
    required this.api,
    required this.caseId,
    required this.draft,
    this.choices = const [],
  });
  final TimelineApi api;
  final String caseId;
  final EventDraft draft;
  final List<EvidenceChoice> choices;
  @override
  State<TimelineEventPage> createState() => _TimelineEventPageState();
}

class _TimelineEventPageState extends State<TimelineEventPage> {
  late EventDraft draft;
  final title = TextEditingController();
  final year = TextEditingController();
  final people = TextEditingController();
  final explanation = TextEditingController();
  final search = TextEditingController();
  DatePrecision precision = DatePrecision.unknown;
  int? month;
  String? day;
  bool approximate = false, disputed = false;
  List<EventLink> links = [];
  bool busy = false, conflict = false, showAll = false;
  bool titleErr = false, dateErr = false, peopleErr = false;
  String? error;

  /// Bumped by [reset], so the dropdowns take the reloaded values.
  int resets = 0;

  @override
  void initState() {
    super.initState();
    reset(widget.draft);
  }

  @override
  void dispose() {
    for (final c in [title, year, people, explanation, search]) {
      c.dispose();
    }
    super.dispose();
  }

  void reset(EventDraft next) {
    final f = next.fields;
    resets++;
    draft = next;
    title.text = f.title;
    people.text = f.people.join('\n');
    explanation.text = f.explanation ?? '';
    precision = f.precision;
    final date = f.date ?? '';
    year.text = date.length >= 4 ? date.substring(0, 4) : '';
    month = date.length >= 7 ? int.tryParse(date.substring(5, 7)) : null;
    day = date.length == 10 ? date : null;
    approximate = f.approximate;
    disputed = f.disputed;
    links = [...f.links];
    conflict = false;
    error = null;
    titleErr = dateErr = peopleErr = false;
  }

  String two(int n) => n.toString().padLeft(2, '0');

  /// The date as the API takes it for the chosen precision.
  String? get date => switch (precision) {
    DatePrecision.unknown => null,
    DatePrecision.year => year.text.trim(),
    DatePrecision.month =>
      month == null ? '' : '${year.text.trim()}-${two(month!)}',
    DatePrecision.day => day,
  };

  /// A year or month typed after a day was picked keeps the day only if it still fits.
  void keepDayInStep() {
    final prefix = month == null
        ? year.text.trim()
        : '${year.text.trim()}-${two(month!)}';
    if (day != null && !day!.startsWith(prefix)) day = null;
  }

  Future<void> pickDay() async {
    final y = int.tryParse(year.text.trim());
    final initial =
        DateTime.tryParse(day ?? '') ??
        (y != null && y >= 1900 && y <= 2100
            ? DateTime(y, month ?? 1)
            : DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(() {
      day = '${picked.year}-${two(picked.month)}-${two(picked.day)}';
      year.text = '${picked.year}';
      month = picked.month;
      dateErr = false;
    });
  }

  Future<void> reload() async {
    setState(() => busy = true);
    try {
      final rows = await widget.api.events(widget.caseId);
      if (!mounted) return;
      final fresh = rows.where((e) => e.id == draft.id).firstOrNull;
      if (fresh == null) {
        // A suggestion saved elsewhere, or an event that's gone: back to the list, reloaded.
        Navigator.pop(context);
        return;
      }
      setState(
        () => reset(
          EventDraft(
            id: fresh.id,
            revision: fresh.revision,
            intakeItemId: fresh.intakeItemId,
            fields: fresh,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = label(
            context,
            'Could not load saved events.',
            '저장된 사건을 불러오지 못했습니다.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final named = peopleFrom(people.text);
    final at = date;
    setState(() {
      titleErr = title.text.trim().isEmpty;
      dateErr = !validEventDate(at, precision);
      peopleErr = named.length > 100 || named.any((n) => n.length > 200);
      error = null;
    });
    if (titleErr || dateErr || peopleErr) return;
    final fields = TimelineFields(
      title: title.text.trim(),
      explanation: explanation.text.trim().isEmpty
          ? null
          : explanation.text.trim(),
      people: named,
      date: at,
      precision: precision,
      approximate: precision != DatePrecision.unknown && approximate,
      disputed: disputed,
      links: links,
    );
    setState(() => busy = true);
    try {
      final row = await widget.api.save(widget.caseId, draft, fields);
      if (mounted) Navigator.pop(context, row);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        conflict = e.statusCode == 409;
        error = conflict
            ? label(
                context,
                'This event changed. Reload the saved event before editing again.',
                '사건이 변경되었습니다. 다시 수정하려면 저장된 내용을 불러오세요.',
              )
            : e.statusCode == 404
            ? label(
                context,
                'This case or a linked item is no longer available.',
                '사건 또는 연결된 항목을 더 이상 이용할 수 없습니다.',
              )
            : label(context, 'Could not save this event.', '사건을 저장하지 못했습니다.');
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = label(
            context,
            'Could not save this event.',
            '사건을 저장하지 못했습니다.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    String t(String en, String ko) => label(context, en, ko);
    Widget section(String text) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: b.text,
        ),
      ),
    );
    Widget check(
      Key key,
      String text,
      bool value,
      ValueChanged<bool> onChanged,
    ) => InkWell(
      key: key,
      onTap: busy ? null : () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Checkbox(
                value: value,
                onChanged: busy ? null : (v) => onChanged(v ?? false),
              ),
            ),
            Expanded(
              child: Semantics(
                checked: value,
                child: Text(text, style: TextStyle(color: b.text)),
              ),
            ),
          ],
        ),
      ),
    );

    final query = search.text.trim().toLowerCase();
    final known = {for (final c in widget.choices) c.link};
    final matching = [
      for (final c in widget.choices)
        if (query.isEmpty ||
            c.search.contains(query) ||
            c.label.toLowerCase().contains(query))
          c,
    ];
    final shown = showAll || query.isNotEmpty
        ? matching
        : matching.take(_evidenceShown).toList();
    final missing = [
      for (final l in links)
        if (!known.contains(l)) l,
    ];
    void toggle(EventLink link, bool on) => setState(
      () => links = on
          ? [...links, link]
          : links.where((l) => l != link).toList(),
    );

    final months = [
      for (var m = 1; m <= 12; m++)
        DropdownMenuItem(
          value: m,
          child: Text(DateFormat.MMMM(locale).format(DateTime(2000, m))),
        ),
    ];
    final yearField = TextField(
      key: const ValueKey('event-year'),
      controller: year,
      enabled: !busy,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 4,
      onChanged: (_) => setState(() {
        dateErr = false;
        keepDayInStep();
      }),
      decoration: InputDecoration(
        counterText: '',
        labelText: t('Year', '연도'),
        hintText: 'YYYY',
      ),
    );
    final dateError = t(
      'Enter the date, or choose Unknown date.',
      '날짜를 입력하거나 날짜 미상을 선택하세요.',
    );

    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: t('Cancel', '취소'),
            icon: const Icon(Icons.close),
            onPressed: busy ? null : () => Navigator.pop(context),
          ),
          title: Text(
            draft.editing ? t('Edit event', '사건 수정') : t('Add event', '사건 추가'),
          ),
        ),
        body: SafeArea(
          child: ListView(
            key: ValueKey('event-form-$resets'),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              section(t('Event title *', '사건 제목 *')),
              TextField(
                key: const ValueKey('event-title'),
                controller: title,
                enabled: !busy,
                maxLength: 500,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) {
                  if (titleErr) setState(() => titleErr = false);
                },
                decoration: InputDecoration(
                  counterText: '',
                  errorText: titleErr
                      ? t('Please give the event a title.', '사건 제목을 입력하세요.')
                      : null,
                ),
              ),
              section(t('Date precision', '날짜 단위')),
              DropdownButtonFormField<DatePrecision>(
                key: const ValueKey('event-precision'),
                initialValue: precision,
                onChanged: busy
                    ? null
                    : (p) => setState(() {
                        precision = p ?? DatePrecision.unknown;
                        if (precision == DatePrecision.unknown) {
                          approximate = false;
                        }
                        dateErr = false;
                      }),
                items: [
                  DropdownMenuItem(
                    value: DatePrecision.unknown,
                    child: Text(t('Unknown date', '날짜 미상')),
                  ),
                  DropdownMenuItem(
                    value: DatePrecision.day,
                    child: Text(t('Day', '일')),
                  ),
                  DropdownMenuItem(
                    value: DatePrecision.month,
                    child: Text(t('Month', '월')),
                  ),
                  DropdownMenuItem(
                    value: DatePrecision.year,
                    child: Text(t('Year', '연도')),
                  ),
                ],
              ),
              if (precision != DatePrecision.unknown) ...[
                section(t('Event date', '사건 발생일')),
                switch (precision) {
                  DatePrecision.day => OutlinedButton.icon(
                    key: const ValueKey('event-day'),
                    onPressed: busy ? null : pickDay,
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(
                      day == null
                          ? t('Choose a date', '날짜 선택')
                          : formatEventDate(day!, DatePrecision.day, locale),
                    ),
                  ),
                  DatePrecision.month => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<int>(
                          key: const ValueKey('event-month'),
                          initialValue: month,
                          isExpanded: true,
                          hint: Text(t('Month', '월')),
                          onChanged: busy
                              ? null
                              : (m) => setState(() {
                                  month = m;
                                  dateErr = false;
                                  keepDayInStep();
                                }),
                          items: months,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(flex: 2, child: yearField),
                    ],
                  ),
                  _ => yearField,
                },
                if (dateErr)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      dateError,
                      style: TextStyle(fontSize: 12.5, color: b.danger),
                    ),
                  ),
                const SizedBox(height: 6),
                check(
                  const ValueKey('event-approximate'),
                  t('Approximate date', '대략적인 날짜'),
                  approximate,
                  (v) => setState(() => approximate = v),
                ),
              ] else if (dateErr)
                Text(dateError, style: TextStyle(color: b.danger)),
              check(
                const ValueKey('event-disputed'),
                t('Disputed date', '당사자 간에 의견이 다른 날짜'),
                disputed,
                (v) => setState(() => disputed = v),
              ),
              section(t('People involved', '관련된 사람')),
              TextField(
                key: const ValueKey('event-people'),
                controller: people,
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                onChanged: (_) {
                  if (peopleErr) setState(() => peopleErr = false);
                },
                decoration: InputDecoration(
                  hintText: t('One person per line', '한 줄에 한 명씩 입력하세요'),
                  errorText: peopleErr
                      ? t(
                          'Up to 100 people, 200 characters each.',
                          '최대 100명, 이름은 각각 200자까지 입력할 수 있습니다.',
                        )
                      : null,
                ),
              ),
              section(t('Your explanation', '내 설명')),
              TextField(
                key: const ValueKey('event-explanation'),
                controller: explanation,
                enabled: !busy,
                minLines: 3,
                maxLines: 8,
                maxLength: 5000,
                decoration: const InputDecoration(counterText: ''),
              ),
              if (widget.choices.isNotEmpty || missing.isNotEmpty) ...[
                section(t('Linked evidence', '연결된 증거')),
                if (widget.choices.length > _evidenceShown)
                  TextField(
                    key: const ValueKey('event-evidence-search'),
                    controller: search,
                    enabled: !busy,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: t('Search evidence', '증거 검색'),
                    ),
                  ),
                for (final c in shown)
                  check(
                    ValueKey('event-link-${c.link.kind}-${c.link.itemId}'),
                    c.label,
                    links.contains(c.link),
                    (on) => toggle(c.link, on),
                  ),
                for (final l in missing)
                  check(
                    ValueKey('event-link-${l.kind}-${l.itemId}'),
                    t('Unavailable evidence', '이용할 수 없는 증거'),
                    true,
                    (on) => toggle(l, on),
                  ),
                if (shown.length < matching.length)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const ValueKey('event-evidence-more'),
                      onPressed: () => setState(() => showAll = true),
                      child: Text(t('Show more evidence', '증거 더 보기')),
                    ),
                  ),
              ],
              if (error != null)
                Container(
                  key: const ValueKey('event-error'),
                  margin: const EdgeInsets.only(top: 18),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: b.danger),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error!,
                        style: TextStyle(fontSize: 13, color: b.text),
                      ),
                      if (conflict)
                        TextButton(
                          key: const ValueKey('event-reload'),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: busy ? null : reload,
                          child: Text(
                            t('Reload saved event', '저장된 사건 다시 불러오기'),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('event-save'),
                onPressed: busy || conflict ? null : save,
                child: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(t('Save event', '사건 저장')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
