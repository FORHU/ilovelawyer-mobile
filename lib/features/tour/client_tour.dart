import 'dart:async';

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';

// The client web app's guided tour (lib/tour/tours.ts, components/tour/*) for a case: a short
// walkthrough that spotlights the case page's controls one at a time, the first time a new client
// opens their first case, and the guide that replays it from the case menu. Where the client is in
// each tour is kept by ilovelawyer-api (GET and PUT /api/users/me/tour/{track}), the store the web
// app uses, so a tour seen on one doesn't come back on the other.

typedef TourRequest =
    Future<dynamic> Function(String method, String path, {Object? body});

/// The API's name for each of the client app's tours (web's TRACK, T0 to T5).
const clientTourTracks = [
  'client-welcome',
  'client-cases',
  'client-new-case',
  'client-case',
  'client-lawyer',
  'client-chat',
];
const caseTourTrack = 'client-case';
const lawyerTourTrack = 'client-lawyer';

/// The Lawyer tab's tour (web's T4), the first time a client opens a case's lawyer request.
List<TourStep> lawyerTourSteps({required bool ko}) {
  String t(String en, String kr) => ko ? kr : en;
  return [
    TourStep(
      'lawyer-stages',
      t('Where it is', '진행 상황'),
      t(
        'Your request goes from requested, to a lawyer reviewing it, to their reply, to them working on your case.',
        '요청은 요청됨, 변호사 검토, 답변, 사건 진행 순서로 나아갑니다.',
      ),
      target: 'lawyer-stages',
    ),
    TourStep(
      'lawyer-open',
      t('Talk to them', '변호사와 대화'),
      t(
        'Open the request to read their reply, answer them and choose what they can see.',
        '요청을 열어 답변을 읽고, 답하고, 무엇을 보여 줄지 고르세요.',
      ),
      target: 'lawyer-open',
    ),
    TourStep(
      'lawyer-cancel',
      t('Changed your mind?', '마음이 바뀌었나요?'),
      t(
        'Until you confirm a lawyer you can cancel the request. Your case stays as it is.',
        '변호사를 확정하기 전까지 요청을 취소할 수 있습니다. 사건은 그대로 남습니다.',
      ),
      target: 'lawyer-cancel',
      fallback: 'lawyer-open',
    ),
  ];
}

/// What the client has been through, read once per account and kept for this run of the app.
class TourProgress {
  TourProgress(this.request, this.account);
  final TourRequest request;

  /// The signed-in account, such as "UK/user-1": a change starts over.
  final String? Function() account;
  String? _for;
  Future<Set<String>>? _seen;
  final _decided = <String>{};

  void _check() {
    final now = account();
    if (now != _for) {
      _for = now;
      _seen = null;
    }
  }

  /// The tracks finished or skipped. A track that doesn't answer is left out; this fails only if
  /// none did.
  Future<Set<String>> seen() {
    _check();
    return _seen ??= () async {
      var answered = 0;
      final done = <String>{};
      await Future.wait([
        for (final track in clientTourTracks)
          request('GET', '/users/me/tour/$track').then((state) {
            answered++;
            final status = state is Map ? state['status'] : null;
            if (status == 'COMPLETED' || status == 'DISMISSED') done.add(track);
          }, onError: (_) {}),
      ]);
      if (answered == 0) {
        _seen = null;
        throw StateError('Tour progress is unavailable');
      }
      return done;
    }();
  }

  /// Saves one tour's outcome: COMPLETED (finished) or DISMISSED (skipped).
  Future<void> save(
    String track,
    String status, {
    List<String> doneSteps = const [],
  }) async {
    _check();
    final current = _seen;
    if (current != null) {
      _seen = current.then((s) => {...s, track}, onError: (_) => {track});
    }
    try {
      await request(
        'PUT',
        '/users/me/tour/$track',
        body: {
          'status': status,
          'archetype': null,
          'currentStep': null,
          'doneSteps': doneSteps,
        },
      );
    } catch (_) {
      // Kept for this run of the app; asked again next time.
    }
  }

  /// Whether the case tour should run now. A new client's first case shows it. An account that
  /// already had cases before any tour was seen isn't new, so every tour is put away for it, as the
  /// web app does.
  /// Whether a tour other than the case tour should run: it hasn't been finished or skipped.
  Future<bool> shouldShow(String track) async =>
      !(await seen()).contains(track);

  Future<bool> shouldShowCaseTour(Future<int> Function() countCases) async {
    final seen = await this.seen();
    if (seen.contains(caseTourTrack)) return false;
    final key = _for ?? '';
    final count = await countCases();
    if (count <= 1 || seen.isNotEmpty) return true;
    if (_decided.add(key)) {
      await Future.wait([
        for (final track in clientTourTracks)
          if (!seen.contains(track)) save(track, 'DISMISSED'),
      ]);
    }
    return false;
  }
}

class TourStep {
  const TourStep(this.id, this.title, this.body, {this.target, this.fallback});
  final String id, title, body;

  /// The control to spotlight; none, the card shows on its own.
  final String? target;

  /// Spotlighted instead when the target isn't on screen.
  final String? fallback;
}

/// The case tour's steps (web's T3). `ai`: the site's AI interview is open; `lawyers`: its lawyers
/// take requests.
List<TourStep> caseTourSteps({
  required bool ko,
  required bool ai,
  required bool lawyers,
}) {
  String t(String en, String kr) => ko ? kr : en;
  if (!ai) {
    return [
      TourStep(
        'tab-overview',
        t('Overview', '개요'),
        t(
          "Your case's details, and which of the basics are still to fill in.",
          '사건 정보와 아직 채워야 할 기본 항목을 보여 줍니다.',
        ),
        target: 'tab-overview',
      ),
      TourStep(
        'tab-docs',
        t('Documents', '서류'),
        t(
          'Add contracts, letters and screenshots, and keep them with your case.',
          '계약서, 편지, 스크린샷을 추가해 사건과 함께 보관하세요.',
        ),
        target: 'tab-docs',
      ),
    ];
  }
  return [
    TourStep(
      'composer',
      t('The interview', '인터뷰'),
      t(
        "The AI starts from what you told us and asks what's missing. Answer in your own words.",
        'AI가 알려 주신 내용에서 시작해 빠진 부분을 묻습니다. 편하게 답해 주세요.',
      ),
      target: 'composer',
      // The case page links to its conversation instead of holding the chat.
      fallback: 'tab-chat',
    ),
    TourStep(
      'tab-overview',
      t('Overview', '개요'),
      t(
        "Your answers, organised into a case summary. It shows what's ready and what still needs filling in.",
        '답변을 사건 요약으로 정리합니다. 준비된 내용과 아직 채워야 할 내용을 보여 줍니다.',
      ),
      target: 'tab-overview',
    ),
    TourStep(
      'tab-docs',
      t('Documents', '서류'),
      t(
        'Add contracts, letters and screenshots. The AI reads them and cites them in your overview.',
        '계약서, 편지, 스크린샷을 추가하세요. AI가 읽고 개요에 출처로 표시합니다.',
      ),
      target: 'tab-docs',
    ),
    if (lawyers)
      TourStep(
        'get-lawyer',
        t('Get a lawyer', '변호사 상담'),
        t(
          'When your overview is ready, send it to a solicitor for a quote. Nothing is shared until you choose to.',
          '개요가 준비되면 변호사에게 보내 견적을 받으세요. 직접 선택하기 전에는 아무것도 공유되지 않습니다.',
        ),
        target: 'get-lawyer',
        fallback: 'case-menu',
      ),
  ];
}

/// The GlobalKeys of the controls a tour can spotlight, by name.
class TourTargets {
  final _keys = <String, GlobalKey>{};
  GlobalKey keyFor(String name) =>
      _keys.putIfAbsent(name, () => GlobalKey(debugLabel: 'tour-$name'));

  /// Where the control is on screen, if it's there.
  Rect? rectOf(String? name) {
    if (name == null) return null;
    final box = _keys[name]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

enum TourEnd { finished, skipped }

typedef TourOutcome = ({TourEnd end, List<String> doneSteps});

/// Runs a tour over the current screen; null when it was closed some other way (the back button).
Future<TourOutcome?> runTour(
  BuildContext context, {
  required List<TourStep> steps,
  required TourTargets targets,
  required bool ko,
  String? kicker,
}) {
  if (steps.isEmpty) return Future.value(null);
  return showGeneralDialog<TourOutcome>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    barrierLabel: ko ? '둘러보기' : 'Tour',
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (_, _, _) =>
        _TourOverlay(steps: steps, targets: targets, ko: ko, kicker: kicker),
  );
}

class _TourOverlay extends StatefulWidget {
  const _TourOverlay({
    required this.steps,
    required this.targets,
    required this.ko,
    this.kicker,
  });
  final List<TourStep> steps;
  final TourTargets targets;
  final bool ko;
  final String? kicker;
  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay> {
  int index = 0;
  final done = <String>{};
  String t(String en, String kr) => widget.ko ? kr : en;

  void end(TourEnd how) => Navigator.of(context).pop<TourOutcome>((
    end: how,
    doneSteps: [
      for (final s in widget.steps)
        if (done.contains(s.id) || how == TourEnd.finished) s.id,
    ],
  ));

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final step = widget.steps[index];
    done.add(step.id);
    final last = index == widget.steps.length - 1;
    final hole =
        widget.targets.rectOf(step.target) ??
        widget.targets.rectOf(step.fallback);
    final size = MediaQuery.sizeOf(context);
    final below = hole == null || hole.center.dy < size.height / 2;
    final card = Material(
      key: const ValueKey('tour-card'),
      color: b.panel,
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (widget.kicker != null) widget.kicker!,
                '${index + 1} / ${widget.steps.length}',
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: b.muted, letterSpacing: .4),
            ),
            const SizedBox(height: 6),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                step.title,
                key: const ValueKey('tour-title'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: b.text,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              step.body,
              style: TextStyle(fontSize: 14.5, height: 1.45, color: b.text),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  key: const ValueKey('tour-skip'),
                  onPressed: () => end(TourEnd.skipped),
                  child: Text(t('Skip tour', '둘러보기 건너뛰기')),
                ),
                const Spacer(),
                if (index > 0)
                  IconButton(
                    key: const ValueKey('tour-back'),
                    tooltip: t('Previous step', '이전 단계'),
                    onPressed: () => setState(() => index--),
                    icon: const Icon(Icons.chevron_left),
                  ),
                FilledButton(
                  key: const ValueKey('tour-next'),
                  onPressed: last
                      ? () => end(TourEnd.finished)
                      : () => setState(() => index++),
                  child: Text(
                    last
                        ? (widget.steps.length == 1
                              ? t('Got it', '확인')
                              : t('Finish tour', '둘러보기 마치기'))
                        : t('Next step', '다음 단계'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) end(TourEnd.skipped);
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              key: const ValueKey('tour-spotlight'),
              painter: _Spotlight(
                hole?.inflate(6),
                Colors.black.withValues(alpha: .55),
                b.accent,
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: below ? null : 24 + MediaQuery.paddingOf(context).top,
            bottom: below ? 24 + MediaQuery.paddingOf(context).bottom : null,
            child: SafeArea(top: false, bottom: false, child: card),
          ),
        ],
      ),
    );
  }
}

class _Spotlight extends CustomPainter {
  _Spotlight(this.hole, this.shade, this.ring);
  final Rect? hole;
  final Color shade, ring;
  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(all, Paint()..color = shade);
      return;
    }
    final cut = RRect.fromRectAndRadius(h, const Radius.circular(12));
    canvas.drawPath(
      Path.combine(PathOperation.difference, all, Path()..addRRect(cut)),
      Paint()..color = shade,
    );
    canvas.drawRRect(
      cut,
      Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Spotlight old) =>
      old.hole != hole || old.shade != shade || old.ring != ring;
}

/// The guide, from the case menu: replay the tour, ask how one thing works, or reach support.
Future<void> showCaseGuide(
  BuildContext context, {
  required bool ko,
  required List<TourStep> steps,
  required VoidCallback onTour,
  required ValueChanged<TourStep> onQuestion,
  required VoidCallback onSupport,
}) {
  String t(String en, String kr) => ko ? kr : en;
  TourStep? stepFor(String id) {
    for (final s in steps) {
      if (s.id == id) return s;
    }
    return null;
  }

  final questions = [
    (t('Where do I add documents?', '서류는 어디에 추가하나요?'), stepFor('tab-docs')),
    (t('How do I get a lawyer?', '변호사는 어떻게 요청하나요?'), stepFor('get-lawyer')),
  ].where((q) => q.$2 != null).toList();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(t('Guide', '안내'), style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 8),
          ListTile(
            key: const ValueKey('guide-tour'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tour_outlined),
            title: Text(t('Tour this page', '이 페이지 둘러보기')),
            onTap: () {
              Navigator.pop(sheet);
              onTour();
            },
          ),
          if (questions.isNotEmpty) ...[
            const Divider(),
            Text(
              t('How do I…', '사용 방법'),
              style: Theme.of(sheet).textTheme.labelLarge,
            ),
            for (final (i, q) in questions.indexed)
              ListTile(
                key: ValueKey('guide-question-$i'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.help_outline),
                title: Text(q.$1),
                onTap: () {
                  Navigator.pop(sheet);
                  onQuestion(q.$2!);
                },
              ),
          ],
          const Divider(),
          ListTile(
            key: const ValueKey('guide-support'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.support_agent),
            title: Text(t('Contact support', '고객지원 문의')),
            onTap: () {
              Navigator.pop(sheet);
              onSupport();
            },
          ),
        ],
      ),
    ),
  );
}

/// Holds the case page's tour: its targets, the first-visit check, and replays from the guide.
class CaseTourHost extends StatefulWidget {
  const CaseTourHost({super.key, required this.child, this.progress});
  final Widget child;
  final TourProgress? progress;

  static CaseTourHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<CaseTourHostState>();

  @override
  State<CaseTourHost> createState() => CaseTourHostState();
}

class CaseTourHostState extends State<CaseTourHost> {
  final targets = TourTargets();
  bool checked = false, running = false;
  final _visited = <String>{};

  GlobalKey keyFor(String name) => targets.keyFor(name);

  /// The first time a new client's first case is open on its interview, the tour runs once.
  void firstVisit({
    required List<TourStep> Function() steps,
    required Future<int> Function() countCases,
    required bool ko,
  }) {
    final progress = widget.progress;
    if (checked || progress == null) return;
    checked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      bool show;
      try {
        show = await progress.shouldShowCaseTour(countCases);
      } catch (_) {
        show = false;
      }
      if (show && mounted) await run(steps(), ko: ko);
    });
  }

  /// The first time the client reaches another tour's screen (the Lawyer tab), that tour runs once.
  void firstVisitOf(
    String track, {
    required List<TourStep> Function() steps,
    required bool ko,
  }) {
    final progress = widget.progress;
    if (progress == null || !_visited.add(track)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      bool show;
      try {
        show = await progress.shouldShow(track);
      } catch (_) {
        show = false;
      }
      if (show && mounted) await run(steps(), ko: ko, track: track);
    });
  }

  /// Runs the tour (or one step of it, for a guide question) and saves how it ended.
  Future<void> run(
    List<TourStep> steps, {
    required bool ko,
    bool save = true,
    String track = caseTourTrack,
  }) async {
    if (running || steps.isEmpty) return;
    running = true;
    try {
      final outcome = await runTour(
        context,
        steps: steps,
        targets: targets,
        ko: ko,
        kicker: steps.length <= 1
            ? null
            : track == lawyerTourTrack
            ? (ko ? '변호사' : 'Your lawyer')
            : (ko ? '내 사건' : 'Your case'),
      );
      if (outcome == null || !save) return;
      unawaited(
        widget.progress?.save(
          track,
          outcome.end == TourEnd.finished ? 'COMPLETED' : 'DISMISSED',
          doneSteps: outcome.doneSteps,
        ),
      );
      if (outcome.end == TourEnd.finished && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            key: const ValueKey('tour-done'),
            duration: const Duration(milliseconds: 3500),
            content: Text(
              ko
                  ? '둘러보기를 마쳤습니다. 필요할 때 언제든 안내를 여세요.'
                  : "That's the tour. Open the guide whenever you need it.",
            ),
          ),
        );
      }
    } finally {
      running = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
