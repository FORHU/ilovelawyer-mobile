import '../../design_system/readable_width.dart';
import '../tour/client_tour.dart';
import '../documents/add_proof_sheet.dart';
import 'dart:math' as math;

import '../documents/original_preview.dart';
import 'case_summary_download.dart';
import '../session/session_controller.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'story_attachments.dart';
import '../../design_system/theme.dart';
import '../notices/answer_alerts.dart';
import '../../design_system/load_states.dart';
import 'client_shell.dart';
import '../lawyers/chosen_lawyer.dart';
import '../lawyers/consultation_request.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../documents/case_documents.dart';
import '../graph/case_graph_page.dart';
import 'case_drafts.dart';
import 'case_details_card.dart';
import 'case_edit.dart';
import 'case_interview.dart';
import 'unsent_text.dart';
import 'voice_consent.dart';
import 'case_removal.dart';
import 'case_timeline.dart';
import 'intake_overview.dart';
import 'lawyer_invite.dart';
import 'timeline_events.dart';
import 'case_repository.dart';

/// A case's date as the design writes it: "5 Dec 2026", or "2026년 12월 5일" in Korean.
String caseDate(BuildContext context, DateTime at) {
  final locale = Localizations.localeOf(context).languageCode;
  return (locale == 'ko' ? DateFormat.yMMMd(locale) : DateFormat('d MMM y'))
      .format(at.toLocal());
}

class CaseLoad<T> extends StatefulWidget {
  const CaseLoad({
    super.key,
    required this.load,
    required this.render,
    this.refreshOn,
    this.keepWhileReloading = false,
  });
  final Listenable? refreshOn;

  /// Keeps showing what was loaded while it loads again (or if loading again fails), in place of
  /// the spinner: for a page that refreshes under the client, such as the case page.
  final bool keepWhileReloading;
  final Future<T> Function() load;
  final Widget Function(T) render;
  @override
  State<CaseLoad<T>> createState() => _CaseLoadState<T>();
}

class _CaseLoadState<T> extends State<CaseLoad<T>> {
  Future<T>? result;
  (T,)? last;
  void reload() {
    setState(() {
      result = null;
    });
  }

  @override
  void initState() {
    super.initState();
    widget.refreshOn?.addListener(reload);
  }

  @override
  void didUpdateWidget(CaseLoad<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshOn != widget.refreshOn) {
      oldWidget.refreshOn?.removeListener(reload);
      widget.refreshOn?.addListener(reload);
    }
  }

  @override
  void dispose() {
    widget.refreshOn?.removeListener(reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: result ??= widget.load(),
    builder: (context, s) {
      if (s.connectionState == ConnectionState.done && s.hasData) {
        last = (s.requireData,);
      }
      if (widget.keepWhileReloading &&
          last != null &&
          (s.connectionState != ConnectionState.done || s.hasError)) {
        return widget.render(last!.$1);
      }
      if (s.connectionState != ConnectionState.done) {
        return LoadingNote(message: label(context, 'Loading…', '불러오는 중…'));
      }
      if (s.hasError) {
        return LoadError(
          title: AppLocalizations.of(context)!.loadFailed,
          hint: label(
            context,
            'Check your connection, then try again. Nothing you added is lost.',
            '인터넷 연결을 확인한 뒤 다시 시도해 주세요. 추가한 내용은 그대로 있습니다.',
          ),
          retryLabel: AppLocalizations.of(context)!.retry,
          onRetry: reload,
        );
      }
      return widget.render(s.requireData);
    },
  );
}

/// One case on the list: a folder with its area, title and last update.
/// The Active tab with no cases yet: a folder that draws itself inside a pulsing gold ring.
/// Holds still when the phone asks for reduced motion.
class _EmptyCases extends StatefulWidget {
  const _EmptyCases(this.message);
  final String message;
  @override
  State<_EmptyCases> createState() => _EmptyCasesState();
}

class _EmptyCasesState extends State<_EmptyCases>
    with TickerProviderStateMixin {
  late final draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  late final halo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final drift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );
  bool still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      draw.value = 1;
      halo.stop();
      drift.stop();
    } else if (!draw.isAnimating && draw.value == 0) {
      draw.forward();
      halo.repeat();
      drift.repeat();
    }
  }

  @override
  void dispose() {
    draw.dispose();
    halo.dispose();
    drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 0),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([draw, halo, drift]),
            builder: (context, _) {
              final pulse = Curves.easeOut.transform(halo.value);
              final lift = still
                  ? 0.0
                  : -8 * (0.5 - 0.5 * math.cos(drift.value * 2 * math.pi));
              return Transform.translate(
                offset: Offset(0, lift),
                child: SizedBox.square(
                  dimension: 104,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (!still)
                        Transform.scale(
                          scale: 0.85 + 0.85 * pulse,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: b.accent.withValues(
                                  alpha: 0.6 * (1 - pulse),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: b.accent.withValues(alpha: 0.08),
                        ),
                      ),
                      CustomPaint(
                        size: const Size.square(46),
                        painter: _FolderPainter(b.accent, draw.value),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          Text(
            widget.message,
            textAlign: TextAlign.center,
            style: display(21).copyWith(color: b.text, height: 1.3),
          ),
        ],
      ),
    );
  }
}

/// The design's folder outline (24-unit box), stroked up to [t]: body first, then the lid line.
class _FolderPainter extends CustomPainter {
  _FolderPainter(this.color, this.t);
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      ..moveTo(3, 7)
      ..arcToPoint(const Offset(5, 5), radius: const Radius.circular(2))
      ..lineTo(9, 5)
      ..lineTo(11, 7)
      ..lineTo(19, 7)
      ..arcToPoint(const Offset(21, 9), radius: const Radius.circular(2))
      ..lineTo(21, 18)
      ..arcToPoint(const Offset(19, 20), radius: const Radius.circular(2))
      ..lineTo(5, 20)
      ..arcToPoint(const Offset(3, 18), radius: const Radius.circular(2))
      ..close();
    final lid = Path()
      ..moveTo(3, 10.5)
      ..lineTo(21, 10.5);
    // Body draws over the first ~80% of the animation, the lid over the rest.
    final bodyT = Curves.easeInOutCubic.transform((t / 0.8).clamp(0.0, 1.0));
    final lidT = Curves.easeInOutCubic.transform(
      ((t - 0.65) / 0.35).clamp(0.0, 1.0),
    );
    for (final (path, part) in [(body, bodyT), (lid, lidT)]) {
      if (part <= 0) continue;
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * part), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.t != t || old.color != color;
}

class _CaseFolder extends StatelessWidget {
  const _CaseFolder(
    this.item, {
    this.archived = false,
    this.addProof,
    this.menu,
    this.onTap,
  });
  final VoidCallback? addProof;
  final ClientCase item;
  final bool archived;

  /// The case's ⋯ menu (archive, restore, delete).
  final Widget? menu;

  /// In place of opening the case: an archived case can't be opened until it's restored.
  final VoidCallback? onTap;

  static String _plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  /// "Next: …" for the case card, in the app's language.
  static String _next(BuildContext context, CaseProgress p) {
    final evidence = p.nextEvidence;
    if (evidence != null) {
      return label(context, 'Next: add $evidence', '다음: $evidence 추가');
    }
    return switch (p.nextStep) {
      'story' => label(
        context,
        'Next: tell us what happened',
        '다음: 무슨 일이 있었는지 알려 주세요',
      ),
      'area' => label(
        context,
        'Next: choose the type of issue',
        '다음: 문제 유형을 선택하세요',
      ),
      'place' => label(
        context,
        'Next: say where it happened',
        '다음: 어디에서 일어났는지 알려 주세요',
      ),
      'proof' => label(
        context,
        'Next: add your first document',
        '다음: 첫 서류를 추가하세요',
      ),
      'questions' => label(
        context,
        'Next: answer the follow-up questions',
        '다음: 추가 질문에 답하세요',
      ),
      _ => label(context, 'All preparation steps done', '모든 준비 단계 완료'),
    };
  }

  static String _counts(BuildContext context, CaseProgress p) => [
    label(context, _plural(p.events, 'event', 'events'), '사건 기록 ${p.events}개'),
    label(
      context,
      _plural(p.documents, 'document', 'documents'),
      '서류 ${p.documents}개',
    ),
    if (p.questionsLeft > 0)
      label(
        context,
        '${_plural(p.questionsLeft, 'question', 'questions')} to answer',
        '답할 질문 ${p.questionsLeft}개',
      ),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final progress = item.progress;
    final place = item.placeLabel(korean: korean(context));
    final updated = item.updatedAt == null
        ? null
        : caseDate(context, item.updatedAt!);
    final status = [
      archived
          ? label(context, 'Archived case', '보관된 사건')
          : label(context, 'Active case', '진행 중인 사건'),
      if (updated != null) label(context, 'Updated $updated', '수정 $updated'),
      // An older API sends no progress: keep the counts it does send on this line.
      if (progress == null && item.documentCount != null)
        '${item.documentCount} ${label(context, 'documents', '서류')}',
    ].join(' · ');
    final arrow = Icon(Icons.arrow_forward, size: 18, color: b.accent);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap:
            onTap ??
            () => context.push('/cases/${Uri.encodeComponent(item.id)}'),
        child: FolderCover(
          item.title,
          menu: menu,
          contextLabel: [
            ...item.areas,
            if (place.isNotEmpty) place,
          ].join(' · '),
          detail: status,
          status: archived ? b.muted : b.success,
          trailing: progress == null ? arrow : null,
          footer: progress == null
              ? null
              : Row(
                  children: [
                    ProgressRing(
                      value: progress.total == 0
                          ? 0
                          : progress.done / progress.total,
                      size: 36,
                      stroke: 3.5,
                      track: b.onRaised.withValues(alpha: .14),
                      semanticLabel: label(
                        context,
                        '${progress.done} of ${progress.total} preparation steps done',
                        '준비 단계 ${progress.total}개 중 ${progress.done}개 완료',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap:
                                !archived &&
                                    (progress.nextEvidence != null ||
                                        progress.nextStep == 'proof')
                                ? addProof
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(
                                _next(context, progress),
                                style: TextStyle(
                                  color: b.onRaised,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _counts(context, progress),
                            style: TextStyle(
                              color: b.onRaisedMuted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    arrow,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Active / Archived: a cream pill that slides along a dark track.
class _StatusToggle extends StatelessWidget {
  const _StatusToggle({required this.archived, required this.onChanged});
  final bool archived;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    Widget tab(bool value, String text) {
      final selected = value == archived;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onChanged(value),
            child: SizedBox(
              height: 44,
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? b.onInverse : b.muted,
                  ),
                  child: Text(text),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: b.line),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 450),
              curve: const Cubic(.65, 0, .35, 1),
              alignment: archived
                  ? AlignmentDirectional.centerEnd.resolve(
                      Directionality.of(context),
                    )
                  : AlignmentDirectional.centerStart.resolve(
                      Directionality.of(context),
                    ),
              child: FractionallySizedBox(
                widthFactor: .5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: b.inverse,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              tab(false, label(context, 'Active', '진행 중')),
              tab(true, label(context, 'Archived', '보관함')),
            ],
          ),
        ],
      ),
    );
  }
}

/// First word of a name, for the cases greeting; blank, none.
String? welcomeName(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  return parts.isEmpty ? null : parts.first;
}

class MyCases extends StatefulWidget {
  const MyCases({
    super.key,
    required this.repo,
    required this.signOut,
    this.documents,
    required this.tenant,
    required this.openClient,
    this.drafts,
    this.loadName,
  });
  final DocumentsRepository? documents;
  final String tenant;

  /// The signed-in client's name, for "Welcome back, Joel"; none, no line.
  final Future<String?> Function()? loadName;
  final Future<bool> Function(Uri) openClient;
  final CaseRepository repo;
  final Future<void> Function() signOut;

  /// New cases left unfinished on this phone; none, no Drafts.
  final CaseDrafts? drafts;
  @override
  State<MyCases> createState() => _MyCasesState();
}

class _MyCasesState extends State<MyCases> {
  int revision = 0;
  bool archived = false, newest = true;
  String query = '';
  Future<String?>? name;
  void refresh() => setState(() => revision++);
  @override
  void initState() {
    super.initState();
    widget.repo.addListener(refresh);
    name = widget.loadName?.call().catchError((_) => null);
  }

  @override
  void dispose() {
    widget.repo.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final b = Brand.of(context);
    return Scaffold(
      appBar: ClientHeader(
        actions: [
          IconButton(
            tooltip: strings.refreshCases,
            icon: const Icon(Icons.refresh),
            onPressed: refresh,
          ),
          IconButton(
            tooltip: strings.signOut,
            icon: const Icon(Icons.logout),
            onPressed: widget.signOut,
          ),
        ],
      ),
      floatingActionButton: const NewCaseButton(),
      bottomNavigationBar: ClientTabs(
        tenant: widget.tenant,
        current: ClientTab.cases,
        openClient: widget.openClient,
      ),
      body: ReadableWidth(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
            children: [
              FutureBuilder<String?>(
                future: name,
                builder: (context, snap) {
                  final first = welcomeName(snap.data);
                  if (first == null) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      label(
                        context,
                        'Welcome back, $first',
                        '$first님, 다시 오셨네요',
                      ),
                      key: const Key('cases-welcome'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: b.accent,
                      ),
                    ),
                  );
                },
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        label(context, 'Your cases', '내 사건'),
                        style: display(40).copyWith(color: b.text),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => context.push('/cases/new'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(strings.newCase),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  label(
                    context,
                    'Pick up where you left off, or start something new. Each case is free.',
                    '하던 일을 이어서 하거나 새로 시작하세요. 사건은 무료입니다.',
                  ),
                  key: const Key('cases-subtitle'),
                  style: TextStyle(fontSize: 13, color: b.muted),
                ),
              ),
              if (widget.drafts case final drafts?)
                CaseDraftsSection(
                  drafts: drafts,
                  onContinue: (d) => context.push(
                    Uri(
                      path: '/cases/new',
                      queryParameters: {'mode': d.mode, 'draft': d.id},
                    ).toString(),
                  ),
                ),
              const SizedBox(height: 18),
              TextField(
                decoration: InputDecoration(
                  hintText: label(context, 'Search your cases', '사건 검색'),
                  prefixIcon: Icon(Icons.search, color: b.muted),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: b.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: b.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide(color: b.accent, width: 1.6),
                  ),
                ),
                onChanged: (v) =>
                    setState(() => query = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 12),
              _StatusToggle(
                archived: archived,
                onChanged: (v) => setState(() => archived = v),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => setState(() => newest = !newest),
                  icon: const Icon(Icons.swap_vert, size: 16),
                  label: Text(
                    newest
                        ? label(context, 'Updated · Newest', '수정일 · 최신순')
                        : label(context, 'Updated · Oldest', '수정일 · 오래된순'),
                  ),
                ),
              ),
              CaseLoad<List<ClientCase>>(
                key: ValueKey((revision, archived)),
                load: () => widget.repo.list(archived: archived),
                render: (cases) {
                  final matches = cases
                      .where(
                        (c) => [
                          c.title,
                          c.notes,
                          ...c.areas,
                        ].any((value) => value.toLowerCase().contains(query)),
                      )
                      .toList();
                  matches.sort((a, b) {
                    final order = (b.updatedAt?.millisecondsSinceEpoch ?? 0)
                        .compareTo(a.updatedAt?.millisecondsSinceEpoch ?? 0);
                    return newest ? order : -order;
                  });
                  if (matches.isEmpty) {
                    if (query.isEmpty && !archived) {
                      return _EmptyCases(strings.emptyCases);
                    }
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
                      child: Column(
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: 44,
                            color: b.accent,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            query.isNotEmpty
                                ? label(
                                    context,
                                    'No matching cases',
                                    '검색 결과 없음',
                                  )
                                : label(
                                    context,
                                    'No archived cases',
                                    '보관된 사건이 없습니다',
                                  ),
                            textAlign: TextAlign.center,
                            style: display(19).copyWith(color: b.text),
                          ),
                          if (query.isEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              label(
                                context,
                                'Cases you archive move here. Restore one to open it again.',
                                '보관한 사건은 여기로 옮겨집니다. 다시 열려면 복원하세요.',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.5,
                                color: b.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      for (final c in matches)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: _CaseFolder(
                            c,
                            archived: archived,
                            menu: CaseActionsMenu(
                              repo: widget.repo,
                              tenant: widget.tenant,
                              caseId: c.id,
                              title: c.title,
                              archived: archived,
                              onOpenLawyerTab: () => context.go(
                                '/cases/${Uri.encodeComponent(c.id)}?tab=lawyer',
                              ),
                              onEdit: archived
                                  ? null
                                  : () => editCaseDetails(
                                      context,
                                      repo: widget.repo,
                                      tenant: widget.tenant,
                                      item: c,
                                    ),
                            ),
                            onTap: archived
                                ? () => showCaseActionsSheet(
                                    context,
                                    repo: widget.repo,
                                    tenant: widget.tenant,
                                    caseId: c.id,
                                    title: c.title,
                                    archived: true,
                                  )
                                : null,
                            addProof: widget.documents == null
                                ? null
                                : () async {
                                    final saved = await showAddProofSheet(
                                      context,
                                      documents: widget.documents!,
                                      caseId: c.id,
                                      tenant: widget.tenant,
                                      suggestionId: c.progress?.nextEvidenceId,
                                    );
                                    if (saved && mounted) widget.repo.refresh();
                                  },
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (!archived)
                PendingDeletion(
                  key: ValueKey(('pending', revision)),
                  repo: widget.repo,
                  tenant: widget.tenant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class CaseDetails extends StatelessWidget {
  const CaseDetails({
    super.key,
    required this.repo,
    required this.docs,
    required this.tenant,
    required this.openClient,
    required this.id,
    this.session,
    this.tab = 'overview',
    this.attachments,
    this.tour,
    this.interview,
    this.documentsTab,
    this.graphTabs,
    this.unsent,
  });
  final CaseRepository repo;
  final DocumentsRepository docs;

  /// The tab showing, as the web's case page names them: chat (the Interview), overview, docs,
  /// graph or lawyer. The app opens a case on chat, as the web does.
  final String tab;

  /// What the Interview and Documents tabs hold, in place of the case's own: the Interview (the
  /// case chat, as the web's) and its documents.
  final Widget Function()? interview, documentsTab;

  /// Which cases show the Graph tab; no Graph tab when null. The tab opens the graph's own screen.
  final GraphAvailability? graphTabs;

  /// Where the Interview's unsent text waits while the tab isn't open.
  final UnsentText? unsent;

  /// Where the client is in the guided tour; none, no tour.
  final TourProgress? tour;
  final String tenant;
  final Future<bool> Function(Uri) openClient;
  final String id;
  final SessionController? session;
  bool get showLawyer => tab == 'lawyer';
  final StoryAttachments? attachments;
  @override
  Widget build(BuildContext context) => CaseTourHost(
    progress: tour,
    child: Scaffold(
      body: SafeArea(
        child: CaseLoad<ClientCase>(
          refreshOn: repo,
          keepWhileReloading: true,
          load: () => repo.get(id),
          render: (c) {
            final ko = korean(context);
            final place = c.placeLabel(korean: ko);
            final b = Brand.of(context);
            final path = '/cases/${Uri.encodeComponent(id)}';
            // The intake overview is the AI's work: not where the AI isn't open (PH today).
            final aiOpen = tenant != 'PH';
            final host = CaseTourHost.maybeOf(context);
            List<TourStep> tourSteps() =>
                caseTourSteps(ko: ko, ai: aiOpen, lawyers: tenant != 'PH');
            // Interview and Documents hold their own screens here.
            final embedded = switch (tab) {
              // The web's Interview: the case's own chat (/client/cases/:id/messages).
              'chat' =>
                interview?.call() ??
                    CaseInterview(
                      key: ValueKey('interview-$id'),
                      id: id,
                      repo: repo,
                      tenant: tenant,
                      documents: docs,
                      placeKnown: tenant == 'UK'
                          ? c.ukJurisdiction != null
                          : c.location.trim().isNotEmpty,
                      onReviewConsent: session == null
                          ? null
                          : (ctx) => reviewVoiceConsent(ctx, session!),
                      unsent: unsent,
                    ),
              'docs' =>
                documentsTab?.call() ??
                    CaseDocuments(
                      caseId: id,
                      embedded: true,
                      tenant: tenant,
                      repository: docs,
                    ),
              _ => null,
            };
            // Not while another of the case's screens is open on top of it: the tour
            // starts when the case page itself is on screen.
            if (!showLawyer && (ModalRoute.of(context)?.isCurrent ?? true)) {
              host?.firstVisit(
                steps: tourSteps,
                countCases: () async => (await repo.list()).length,
                ko: ko,
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        key: const Key('case-back'),
                        onPressed: () => context.go('/cases'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 44),
                          padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                          side: BorderSide(color: b.line),
                        ),
                        icon: const Icon(Icons.chevron_left, size: 20),
                        label: Text(ko ? '사건' : 'Cases'),
                      ),
                      const Spacer(),
                      PopupMenuButton<String>(
                        key: host?.keyFor('case-menu'),
                        tooltip: ko ? '사건 메뉴' : 'Case options',
                        icon: const Icon(Icons.more_horiz),
                        color: b.panel,
                        onSelected: (action) {
                          if (action == 'lawyer') {
                            context.go('$path?tab=lawyer');
                          } else if (action == 'guide') {
                            showCaseGuide(
                              context,
                              ko: ko,
                              steps: tourSteps(),
                              onTour: () => host?.run(tourSteps(), ko: ko),
                              onQuestion: (step) =>
                                  host?.run([step], ko: ko, save: false),
                              onSupport: () =>
                                  context.push('/support?from=$path'),
                            );
                          } else if (action == 'edit') {
                            editCaseDetails(
                              context,
                              repo: repo,
                              tenant: tenant,
                              item: c,
                            );
                          } else if (const {
                            'archive',
                            'delete',
                          }.contains(action)) {
                            runCaseAction(
                              context,
                              action,
                              repo: repo,
                              tenant: tenant,
                              caseId: id,
                              title: c.title,
                              // The case page shows an active case; it's gone from here now.
                              onRemoved: () => context.go('/cases'),
                              onOpenLawyerTab: () =>
                                  context.go('$path?tab=lawyer'),
                            );
                          } else {
                            context.push('$path/$action');
                          }
                        },
                        itemBuilder: (_) => [
                          // The graph has no tab on the case page: Home shows the latest
                          // case's, and this opens any case's.
                          PopupMenuItem(
                            key: const ValueKey('case-menu-graph'),
                            value: 'graph',
                            child: Text(ko ? '관계도' : 'Graph'),
                          ),
                          PopupMenuItem(
                            value: 'evidence',
                            child: Text(ko ? '증거 추가' : 'Add proof'),
                          ),
                          if (tenant != 'PH')
                            PopupMenuItem(
                              value: 'lawyer',
                              child: Text(
                                ko ? '상담 요청' : 'Consultation request',
                              ),
                            ),
                          PopupMenuItem(
                            key: const ValueKey('case-guide'),
                            value: 'guide',
                            child: Text(ko ? '안내' : 'Guide'),
                          ),
                          const PopupMenuDivider(),
                          ...caseActionItems(
                            context,
                            tenant: tenant,
                            archived: false,
                            edit: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: FolderCover(
                    c.title,
                    contextLabel: [
                      ...c.areas,
                      if (place.isNotEmpty) place,
                    ].join(' · '),
                    status: c.updatedAt == null ? null : b.success,
                    detail: c.updatedAt == null
                        ? null
                        : (ko ? '진행 중인 사건 · 수정 ' : 'Active case · Updated ') +
                              caseDate(context, c.updatedAt!),
                  ),
                ),
                const SizedBox(height: 8),
                // The case tabs: Interview, Overview, Documents (with a count), and Lawyer once the
                // case has a lawyer request. The graph is Home's, not a tab.
                ListenableBuilder(
                  listenable: graphTabs ?? const _NoGraphTabs(),
                  builder: (context, _) => _LawyerTabGate(
                    request: tenant == 'PH' ? null : repo.request,
                    caseId: id,
                    builder: (hasRequest) => _CaseTabs(
                      dots: {
                        if (tab != 'chat' &&
                            (AnswerAlertsScope.maybeOf(context)?.unread(id) ??
                                false))
                          0,
                      },
                      keys: [
                        host?.keyFor('tab-chat'),
                        host?.keyFor('tab-overview'),
                        host?.keyFor('tab-docs'),
                      ],
                      items: [
                        (ko ? '인터뷰' : 'Interview', tab == 'chat', path),
                        (
                          ko ? '개요' : 'Overview',
                          tab == 'overview',
                          '$path?tab=overview',
                        ),
                        (
                          c.documentCount == null
                              ? AppLocalizations.of(context)!.documents
                              : '${AppLocalizations.of(context)!.documents} ${c.documentCount}',
                          tab == 'docs',
                          '$path?tab=docs',
                        ),
                        if (showLawyer || hasRequest)
                          (
                            ko ? '변호사' : 'Lawyer',
                            showLawyer,
                            '$path?tab=lawyer',
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child:
                      embedded ??
                      (showLawyer
                          ? CaseLoad<Json>(
                              load: () async =>
                                  await repo.request(
                                        'GET',
                                        '/client/lawyer-requests?caseId=${Uri.encodeQueryComponent(id)}&limit=5',
                                      )
                                      as Json,
                              render: (page) => _LawyerRequests(
                                requests: (page['data'] as List)
                                    .whereType<Map>()
                                    .toList(),
                                repo: repo,
                                tenant: tenant,
                                caseId: id,
                                documents: docs,
                              ),
                            )
                          : _OverviewTab(
                              key: ValueKey('overview-$id'),
                              item: c,
                              repo: repo,
                              docs: docs,
                              tenant: tenant,
                              session: session,
                              attachments: attachments,
                            )),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// The Overview tab, as the web's phone Overview (overview.mobile.tsx): one column in the order a
/// client acts on it. Where the case stands and what the AI gathered first, then the case's own
/// details (collapsed under an overview, open without one), the lawyer the client already has, the
/// summary download and the shortcuts. Pull down to refresh. On a wide screen the column keeps a
/// readable width and sits in the middle.
class _OverviewTab extends StatefulWidget {
  const _OverviewTab({
    super.key,
    required this.item,
    required this.repo,
    required this.docs,
    required this.tenant,
    this.session,
    this.attachments,
  });
  final ClientCase item;
  final CaseRepository repo;
  final DocumentsRepository docs;
  final String tenant;
  final SessionController? session;
  final StoryAttachments? attachments;

  /// The widest the column grows, on a tablet or a phone on its side.
  static const maxWidth = 720.0;
  @override
  State<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<_OverviewTab> {
  final intake = GlobalKey<IntakeOverviewState>();

  Future<void> refresh() async {
    // The case reloads in place (its page keeps showing meanwhile); the overview is waited for.
    widget.repo.refresh();
    await intake.currentState?.load();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.item;
    final id = c.id;
    final docs = widget.docs;
    final repo = widget.repo;
    final tenant = widget.tenant;
    final ko = korean(context);
    final path = '/cases/${Uri.encodeComponent(id)}';
    // The intake overview is the AI's work: not where the AI isn't open (PH today).
    final aiOpen = tenant != 'PH';
    final session = widget.session;
    final details = CaseDetailsCard(
      item: c,
      tenant: tenant,
      initiallyOpen: !aiOpen,
      onEdit: () =>
          editCaseDetails(context, repo: repo, tenant: tenant, item: c),
    );
    final children = <Widget>[
      if (widget.attachments case final items?)
        StoryAttachmentStatus(
          attachments: items,
          korean: ko,
          onOpen: () => context.push('$path/evidence'),
        ),
      // What the AI understood from the intake, where the AI is open.
      if (aiOpen)
        IntakeOverview(
          key: intake,
          repo: repo,
          caseId: id,
          tenant: tenant,
          onOpenChat: () => context.go(path),
          onOpenDocument: (doc, name) =>
              _openOriginal(context, docs, id, doc, name),
          // The timeline the client keeps, with the intake's events to suggest.
          timeline: (generated) => CaseTimeline(
            api: TimelineApi(repo.request),
            caseId: id,
            docs: docs,
            generated: generated,
          ),
        ),
      details,
      if (!aiOpen)
        CaseLoad<CaseOverview>(
          load: () => repo.overview(id),
          render: (o) => _CaseChronology(
            overview: o,
            docs: docs,
            caseId: id,
            documentPath: '$path?tab=docs',
            // The timeline the client keeps: the AI's events are in it too.
            timeline: CaseTimeline(
              api: TimelineApi(repo.request),
              caseId: id,
              docs: docs,
              // No AI intake here, so nothing to suggest.
              generated: const [],
            ),
          ),
        ),
      // A lawyer chosen before the case existed (Find a lawyer first).
      if (ChosenLawyerScope.maybeOf(context)?.forCase(id) != null)
        ChosenLawyerCard(
          caseId: id,
          tenant: tenant,
          areas: c.areaCodes,
          ukJurisdiction: c.ukJurisdiction,
          onSend: (lawyer) => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ConsultationRequestPage(
                request: repo.request,
                tenant: tenant,
                lawyer: lawyer.asLawyer,
                caseId: id,
                documents: docs,
              ),
            ),
          ),
          onChooseAnother: () =>
              context.push('/lawyers?caseId=${Uri.encodeQueryComponent(id)}'),
        ),
      // A lawyer the client already has, invited by email or link.
      InviteOwnLawyerCard(request: repo.request, caseId: id, tenant: tenant),
      if (session != null &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS))
        CaseSummaryDownload(session: session, caseId: id, korean: ko),
      _CaseActions(
        addProof: () async {
          if (await showAddProofSheet(
            context,
            documents: docs,
            caseId: id,
            tenant: tenant,
          )) {
            repo.refresh();
          }
        },
        path: path,
        caseId: id,
      ),
      aiOpen
          ? overviewDisclaimer(context)
          : Text(
              label(
                context,
                'This is what you’ve told us about your case so far. It isn’t legal advice.',
                '지금까지 알려 주신 사건 내용입니다. 법률 자문이 아닙니다.',
              ),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: Brand.of(context).muted,
              ),
            ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.max(16.0, (box.maxWidth - _OverviewTab.maxWidth) / 2);
        return RefreshIndicator(
          onRefresh: refresh,
          child: ListView.separated(
            key: const ValueKey('case-overview'),
            // Pull to refresh works on a short overview too.
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              side,
              16,
              side,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(height: 16),
            itemBuilder: (_, i) => children[i],
          ),
        );
      },
    );
  }
}

Future<void> _openOriginal(
  BuildContext context,
  DocumentsRepository docs,
  String caseId,
  String documentId,
  String name,
) async {
  final strings = AppLocalizations.of(context)!;
  try {
    await showCaseOriginal(context, docs, caseId, documentId, name);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.openFailed)));
    }
  }
}

/// Whether the case has a lawyer request, asked once, for the Lawyer tab. No answer, no tab.
class _LawyerTabGate extends StatefulWidget {
  const _LawyerTabGate({
    required this.request,
    required this.caseId,
    required this.builder,
  });
  final CaseRequest? request;
  final String caseId;
  final Widget Function(bool hasRequest) builder;
  @override
  State<_LawyerTabGate> createState() => _LawyerTabGateState();
}

class _LawyerTabGateState extends State<_LawyerTabGate> {
  bool hasRequest = false;
  @override
  void initState() {
    super.initState();
    final request = widget.request;
    if (request == null) return;
    () async {
      try {
        final page = await request(
          'GET',
          '/client/lawyer-requests?caseId=${Uri.encodeQueryComponent(widget.caseId)}&limit=1',
        );
        final rows = page is Map ? page['data'] : null;
        if (mounted && rows is List && rows.isNotEmpty) {
          setState(() => hasRequest = true);
        }
      } catch (_) {
        // Couldn't tell: the tab stays hidden, and the case menu still opens it.
      }
    }();
  }

  @override
  Widget build(BuildContext context) => widget.builder(hasRequest);
}

/// Stands in for the Graph tab's availability when the screen has none: never changes.
class _NoGraphTabs implements Listenable {
  const _NoGraphTabs();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

/// Text tabs with a brass underline under the current one.
class _CaseTabs extends StatelessWidget {
  const _CaseTabs({
    required this.items,
    this.keys = const [],
    this.dots = const {},
  });
  final List<(String, bool, String)> items;

  /// The positions of tabs with a red dot (an answer that hasn't been read).
  final Set<int> dots;

  /// Each tab's key, by position, for the guided tour to find it.
  final List<Key?> keys;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: b.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, item) in items.indexed)
              Padding(
                key: i < keys.length ? keys[i] : null,
                padding: const EdgeInsetsDirectional.only(end: 22),
                child: Semantics(
                  selected: item.$2,
                  child: InkWell(
                    onTap: () => context.go(item.$3),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 46),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: item.$2 ? b.accent : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.$1,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: item.$2
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: item.$2 ? b.text : b.muted,
                            ),
                          ),
                          if (dots.contains(i))
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 5,
                              ),
                              child: Semantics(
                                label: korean(context) ? '새 답변' : 'New answer',
                                child: Container(
                                  key: Key('case-tab-dot-$i'),
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: b.danger,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shortcut tiles at the end of a case overview.
class _CaseActions extends StatelessWidget {
  const _CaseActions({
    required this.path,
    required this.caseId,
    required this.addProof,
  });
  final VoidCallback addProof;
  final String path, caseId;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final ko = korean(context);
    Widget tile(IconData icon, String title, String note, VoidCallback onTap) =>
        Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: b.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 104),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, size: 22, color: b.accent),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(note, style: TextStyle(fontSize: 12.5, color: b.faint)),
                ],
              ),
            ),
          ),
        );
    final tiles = [
      tile(
        Icons.chat_bubble_outline,
        ko ? '인터뷰' : 'Interview',
        ko ? '인터뷰 계속하기' : 'Continue the interview',
        () => context.go(path),
      ),
      tile(
        Icons.upload_outlined,
        ko ? '증거 추가' : 'Add proof',
        ko ? '사진, 파일, 이메일' : 'Photos, files, emails',
        addProof,
      ),
    ];
    // Side by side while each tile has room for its words; one above the other on a narrow
    // phone or with large text.
    return LayoutBuilder(
      builder: (context, box) {
        final room = MediaQuery.textScalerOf(context).scale(150);
        if (box.maxWidth < room * 2 + 10) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [tiles[0], const SizedBox(height: 10), tiles[1]],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[0]),
              const SizedBox(width: 10),
              Expanded(child: tiles[1]),
            ],
          ),
        );
      },
    );
  }
}

class _LawyerRequests extends StatelessWidget {
  const _LawyerRequests({
    required this.requests,
    required this.repo,
    required this.tenant,
    required this.caseId,
    required this.documents,
  });
  final List<Map> requests;
  final CaseRepository repo;
  final String tenant, caseId;
  final DocumentsRepository documents;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        Text(
          label(context, 'Consultation request', '상담 요청'),
          style: display(30).copyWith(color: b.text),
        ),
        const SizedBox(height: 16),
        if (requests.isEmpty)
          Text(
            label(context, 'No consultation requests yet.', '아직 상담 요청이 없습니다.'),
            style: TextStyle(color: b.muted),
          ),
        for (final r in requests)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: BrandPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.mail_outline),
                    title: Text(
                      r['lawyer'] is Map && r['lawyer']['name'] is String
                          ? r['lawyer']['name']
                          : label(context, 'Your lawyer', '담당 변호사'),
                      style: display(18).copyWith(color: b.text),
                    ),
                    subtitle: Text(
                      (r['status'] as String? ?? '').replaceAll('_', ' '),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ConsultationRequestPage(
                          request: repo.request,
                          tenant: tenant,
                          requestId: r['id'] as String,
                          documents: documents,
                        ),
                      ),
                    ),
                    child: Text(label(context, 'Manage request', '상담 요청 관리')),
                  ),
                ],
              ),
            ),
          ),
        if (requests.isEmpty && tenant != 'PH') ...[
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => context.push(
              '/lawyers?caseId=${Uri.encodeQueryComponent(caseId)}',
            ),
            child: Text(label(context, 'Find a lawyer', '변호사 찾기')),
          ),
        ],
      ],
    );
  }
}

class _CaseChronology extends StatelessWidget {
  const _CaseChronology({
    required this.overview,
    required this.docs,
    required this.caseId,
    required this.documentPath,
    this.timeline,
  });

  /// Shown in place of the overview's read-only timeline.
  final Widget? timeline;
  final CaseOverview overview;
  final DocumentsRepository docs;
  final String caseId, documentPath;

  Future<void> open(BuildContext context, EvidenceEvent event) async {
    final strings = AppLocalizations.of(context)!;
    try {
      await showCaseOriginal(
        context,
        docs,
        caseId,
        event.documentId!,
        event.documentName ?? 'document',
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(strings.openFailed)));
      }
    }
  }

  Widget source(BuildContext context, EvidenceEvent event) {
    final strings = AppLocalizations.of(context)!;
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: AlignmentDirectional.centerStart,
      ),
      icon: const Icon(Icons.north_east, size: 16),
      label: Text(event.documentName ?? strings.openOriginal),
      onPressed: () => open(context, event),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final b = Brand.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final sources = {
      for (final e in overview.timeline)
        if (e.documentId != null) e.documentId!: e,
    };
    final events = overview.timeline;
    final timeline = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (overview.summary?.isNotEmpty == true) ...[
          Eyebrow(strings.aiSummary),
          const SizedBox(height: 10),
          SelectableText(
            overview.summary!,
            style: TextStyle(fontSize: 15, height: 1.55, color: b.text),
          ),
          const SizedBox(height: 30),
        ],
        if (this.timeline case final editable?)
          editable
        else ...[
          Eyebrow(strings.eventTimeline),
          const SizedBox(height: 16),
          if (events.isEmpty)
            Text(strings.emptyTimeline, style: TextStyle(color: b.muted)),
          for (final (i, event) in events.indexed)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 22,
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        if (events.length > 1)
                          Positioned(
                            top: i == 0 ? 10 : 0,
                            bottom: i == events.length - 1 ? null : 0,
                            height: i == events.length - 1 ? 10 : null,
                            child: Container(width: 1, color: b.accent),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == events.length - 1
                                  ? b.accent
                                  : b.canvas,
                              border: Border.all(color: b.accent, width: 2),
                              boxShadow: [
                                BoxShadow(color: b.canvas, spreadRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (event.date != null)
                            SizedBox(
                              width: 70,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat.d(locale).format(event.date!),
                                    style: display(
                                      30,
                                    ).copyWith(color: b.text, height: 1),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat.yMMM(locale).format(event.date!),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: b.faint,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  event.label,
                                  style: display(18).copyWith(color: b.text),
                                ),
                                if (event.documentId != null)
                                  source(context, event),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
    if (sources.isEmpty) return timeline;
    final documents = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Eyebrow(label(context, 'Linked originals', '연결된 원본')),
        const SizedBox(height: 8),
        for (final e in sources.values)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => open(context, e),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Transform.rotate(
                      angle: -.07,
                      child: Container(
                        width: 40,
                        height: 50,
                        padding: const EdgeInsets.fromLTRB(7, 8, 7, 6),
                        decoration: BoxDecoration(
                          color: ivory,
                          borderRadius: BorderRadius.circular(5),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 18,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _PaperLine(.6, Color(0xff7a5a12), 3),
                            _PaperLine(1, Color(0xffcfc7b6), 2),
                            _PaperLine(1, Color(0xffcfc7b6), 2),
                            _PaperLine(.7, Color(0xffcfc7b6), 2),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      e.documentName ?? strings.openOriginal,
                      style: TextStyle(fontSize: 15, color: b.text),
                    ),
                  ),
                  Icon(Icons.arrow_forward, size: 18, color: b.accent),
                ],
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => context.go(documentPath),
            child: Text(label(context, 'View documents', '서류 보기')),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, size) => size.maxWidth >= 680
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: timeline),
                const SizedBox(width: 24),
                Expanded(flex: 2, child: documents),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [timeline, const SizedBox(height: 14), documents],
            ),
    );
  }
}

class _PaperLine extends StatelessWidget {
  const _PaperLine(this.width, this.color, this.height);
  final double width, height;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: FractionallySizedBox(
      widthFactor: width,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

class CaseLoadOptional extends StatefulWidget {
  const CaseLoadOptional({
    super.key,
    required this.request,
    required this.render,
  });
  final Future<dynamic> Function() request;
  final Widget Function(Json) render;
  @override
  State<CaseLoadOptional> createState() => _CaseLoadOptionalState();
}

class _CaseLoadOptionalState extends State<CaseLoadOptional> {
  late final Future<dynamic> future = widget.request();
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: future,
    builder: (_, snapshot) => snapshot.data is Json
        ? widget.render(snapshot.data as Json)
        : const SizedBox.shrink(),
  );
}
