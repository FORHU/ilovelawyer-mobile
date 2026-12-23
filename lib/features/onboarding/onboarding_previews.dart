import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'onboarding_words.dart';

// The phone in these pictures shows the app in its light look, whatever the appearance.
const _ink = Color(0xff1f1e1b);
const _text = Color(0xff252525);
const _grey = Color(0xff6b6b6b);
const _label = Color(0xff8e8e8e);
const _amber = Color(0xffc48a00);
const _chip = Color(0xfff6efdf);
const _red = Color(0xffb3261e);
const _rule = Color(0xffe2e1dc);

/// The tinted panel that holds a picture of the app, its phone cut off at the bottom.
class PreviewPanel extends StatelessWidget {
  const PreviewPanel({super.key, required this.height, required this.phone});
  final double height;
  final Widget phone;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = dark ? Brand.dark.raised : const Color(0xfff1ece1);
    // A picture, not text to read: it keeps its drawing when the reader enlarges text.
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: FittedBox(
                  fit: BoxFit.fitHeight,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 300,
                    height: 420,
                    child: Stack(
                      children: [
                        Positioned(
                          top: 26,
                          left: 19,
                          width: 262,
                          height: 540,
                          child: phone,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 70,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [tint.withValues(alpha: 0), tint],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Phone extends StatelessWidget {
  const _Phone({required this.background, required this.child});
  final Color background;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(40),
      // The bezel: ink on the light panel, a shade lighter so it shows on the dark one.
      border: Border.all(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xff3a3d36)
            : _ink,
        width: 9,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2e1f1e1b),
          blurRadius: 40,
          offset: Offset(0, 20),
        ),
      ],
    ),
    child: DefaultTextStyle(
      style: const TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: ['Pretendard'],
        color: _text,
        fontSize: 11,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: Text(
                    '9:41',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 74,
                height: 20,
                decoration: BoxDecoration(
                  color: _ink,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Steps through [count] scenes, one every [every], while [active]. With reduced motion, or
/// while another page is showing, it holds [still] and nothing moves.
class _Scenes extends StatefulWidget {
  const _Scenes({
    required this.count,
    required this.every,
    required this.still,
    required this.active,
    required this.transition,
    required this.builder,
  });
  final int count, still;
  final Duration every;
  final bool active;
  final AnimatedSwitcherTransitionBuilder transition;
  final Widget Function(BuildContext context, int scene, bool moving) builder;
  @override
  State<_Scenes> createState() => _ScenesState();
}

class _ScenesState extends State<_Scenes> {
  int scene = 0;
  Timer? timer;
  bool moving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(_Scenes old) {
    super.didUpdateWidget(old);
    sync();
  }

  void sync() {
    final next = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (next == moving) return;
    moving = next;
    timer?.cancel();
    timer = null;
    if (moving) {
      // Each time its page comes into view, the story starts from the top.
      scene = 0;
      timer = Timer.periodic(widget.every, (_) {
        if (mounted) setState(() => scene = (scene + 1) % widget.count);
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = moving ? scene : widget.still;
    return AnimatedSwitcher(
      duration: moving ? const Duration(milliseconds: 450) : Duration.zero,
      switchInCurve: Curves.ease,
      switchOutCurve: Curves.ease,
      // The scene going out leaves at once, as on the web; only the one coming in moves.
      transitionBuilder: (child, a) => AnimatedBuilder(
        animation: a,
        builder: (_, shown) => Visibility(
          visible: a.status != AnimationStatus.reverse,
          maintainState: true,
          child: shown!,
        ),
        child: widget.transition(child, a),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey(shown),
        child: widget.builder(context, shown, moving),
      ),
    );
  }
}

/// One clock for a scene's entrances: [at] gives the part of it from [delay] for [length]
/// seconds. Without motion every entrance has already happened.
class _Stagger extends StatefulWidget {
  const _Stagger({
    required this.moving,
    required this.seconds,
    required this.builder,
  });
  final bool moving;
  final double seconds;
  final Widget Function(
    BuildContext context,
    Animation<double> Function(double delay, double length) at,
  )
  builder;
  @override
  State<_Stagger> createState() => _StaggerState();
}

class _StaggerState extends State<_Stagger>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.seconds * 1000).round()),
  );
  @override
  void initState() {
    super.initState();
    if (widget.moving) {
      clock.forward();
    } else {
      clock.value = 1;
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  Animation<double> at(double delay, double length) {
    final total = widget.seconds;
    return clock.drive(
      CurveTween(
        curve: Interval(
          (delay / total).clamp(0, 1),
          ((delay + length) / total).clamp(0, 1),
          curve: Curves.ease,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, at);
}

/// Fades in while rising 8 px, as the design's "rise".
Widget _rise(Animation<double> a, Widget child) => AnimatedBuilder(
  animation: a,
  builder: (_, child) => Opacity(
    opacity: a.value,
    child: Transform.translate(
      offset: Offset(0, 8 * (1 - a.value)),
      child: child,
    ),
  ),
  child: child,
);

/// A controller that loops every [period] while [moving] and stands at [rest] otherwise.
mixin _Loop<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  late final AnimationController loop = AnimationController(
    vsync: this,
    duration: period,
  );
  Duration get period;
  bool get moving;
  double get rest => 0;

  @override
  void initState() {
    super.initState();
    syncLoop();
  }

  void syncLoop() {
    if (moving) {
      if (!loop.isAnimating) loop.repeat();
    } else {
      loop
        ..stop()
        ..value = rest;
    }
  }

  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }
}

class _Ring extends StatefulWidget {
  const _Ring({required this.moving});
  final bool moving;
  @override
  State<_Ring> createState() => _RingState();
}

class _RingState extends State<_Ring>
    with SingleTickerProviderStateMixin, _Loop<_Ring> {
  @override
  Duration get period => const Duration(milliseconds: 2400);
  @override
  bool get moving => widget.moving;
  @override
  void didUpdateWidget(_Ring old) {
    super.didUpdateWidget(old);
    syncLoop();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: loop,
    builder: (_, _) {
      final v = widget.moving ? Curves.easeOut.transform(loop.value) : null;
      return Transform.scale(
        scale: v == null ? 1 : .8 + .55 * v,
        child: Opacity(
          opacity: v == null ? 1 : .9 * (1 - v),
          child: Container(
            width: 116,
            height: 116,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x1a8a6200),
            ),
          ),
        ),
      );
    },
  );
}

const _bars = [
  30,
  55,
  80,
  45,
  95,
  60,
  35,
  75,
  50,
  90,
  40,
  65,
  85,
  30,
  55,
  70,
  45,
  80,
];

/// The voice level: bars that rise and fall while listening, or stand still once recorded.
class _Wave extends StatefulWidget {
  const _Wave({
    required this.moving,
    required this.height,
    required this.color,
    this.center = true,
  });
  final bool moving, center;
  final double height;
  final Color color;
  @override
  State<_Wave> createState() => _WaveState();
}

class _WaveState extends State<_Wave>
    with SingleTickerProviderStateMixin, _Loop<_Wave> {
  @override
  Duration get period => const Duration(milliseconds: 1800);
  @override
  bool get moving => widget.moving;
  @override
  double get rest => .5;
  @override
  void didUpdateWidget(_Wave old) {
    super.didUpdateWidget(old);
    syncLoop();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: AnimatedBuilder(
      animation: loop,
      builder: (_, _) => Row(
        mainAxisAlignment: widget.center
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          for (final (i, h) in _bars.indexed) ...[
            if (i > 0) const SizedBox(width: 3),
            Container(
              width: 3,
              height: widget.height * h / 100 * level(i),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  /// Each bar swings between 35% and full height, a third of the way apart from its
  /// neighbours, as the design's alternating "wv" animation.
  double level(int i) {
    if (!widget.moving) return 1;
    final p = (loop.value * 1.8 + (i % 3) * .3) % 1.8;
    final up = p < .9 ? p / .9 : (1.8 - p) / .9;
    return .35 + .65 * Curves.easeInOut.transform(up);
  }
}

Widget _labels(String left, String right) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    for (final s in [left, right])
      Flexible(
        child: Text(
          s.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w600,
            letterSpacing: .85,
            color: _label,
          ),
        ),
      ),
  ],
);

Widget _orb(double size, {Widget? child}) => Container(
  width: size,
  height: size,
  alignment: Alignment.center,
  decoration: const BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      center: Alignment(-.3, -.4),
      colors: [Colors.white, Color(0xffe9c98a), Color(0xffc9a24e)],
      stops: [0, .6, 1],
    ),
  ),
  child: child,
);

Widget _slideIn(Widget child, Animation<double> a) => FadeTransition(
  opacity: a,
  child: AnimatedBuilder(
    animation: a,
    builder: (_, child) => Transform.translate(
      offset: Offset(22 * (1 - a.value), 0),
      child: child,
    ),
    child: child,
  ),
);

/// Intake, as the client sees it: telling the story by voice, the words written down with
/// the facts picked out, then a few questions.
class IntakePreview extends StatelessWidget {
  const IntakePreview({super.key, required this.words, required this.active});
  final OnboardingWords words;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final t = words.t;
    return _Phone(
      background: Colors.white,
      child: _Scenes(
        count: 3,
        still: 1,
        every: const Duration(milliseconds: 3800),
        active: active,
        transition: _slideIn,
        builder: (context, scene, moving) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: switch (scene) {
            0 => _listening(t, moving),
            1 => _recorded(t, moving),
            _ => _questions(t, moving),
          },
        ),
      ),
    );
  }

  Widget _listening(
    String Function(String, String, [String?]) t,
    bool moving,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _labels(t('Your story', '내 이야기'), t('New case', '새 사건')),
      const SizedBox(height: 12),
      Text(
        t('What happened? Just tell us.', '무슨 일이 있었나요? 편하게 말씀하세요.'),
        style: display(20).copyWith(color: _text, height: 1.2),
      ),
      const SizedBox(height: 6),
      Text(
        t(
          "Talk the way you'd tell a friend. We'll ask about anything we need.",
          '친구에게 말하듯 이야기하세요. 필요한 건 저희가 여쭤볼게요.',
        ),
        style: const TextStyle(fontSize: 11, height: 1.5, color: _grey),
      ),
      const SizedBox(height: 30),
      Center(
        child: SizedBox(
          width: 92,
          height: 92,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              _Ring(moving: moving),
              Container(
                width: 78,
                height: 78,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: gold,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x998a6200),
                      blurRadius: 20,
                      spreadRadius: -6,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(Icons.mic, color: Colors.white, size: 28),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      _Wave(moving: moving, height: 30, color: gold),
      const SizedBox(height: 6),
      Center(
        child: Text(
          t('● Listening · 0:42', '● 듣는 중 · 0:42'),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: _red,
          ),
        ),
      ),
    ],
  );

  Widget _recorded(String Function(String, String, [String?]) t, bool moving) {
    final said = [
      t(
        'On 28 February I moved out of my flat and gave the keys back to Kestrel Lettings. ',
        '2월 28일에 전셋집에서 이사 나오면서 집주인에게 열쇠를 돌려줬어요. ',
        'On 28 February I moved out of my apartment and gave the keys back to my landlord. ',
      ),
      t(
        "They still haven't returned my deposit. ",
        '아직 보증금을 돌려받지 못했어요. ',
        "He still hasn't returned my deposit. ",
      ),
      t(
        "Now they say they're keeping part of it for repairs, but I left it clean.",
        '이제 와서 수리비로 일부를 떼겠다고 하는데, 깨끗하게 비워 줬거든요.',
        "Now he says he's keeping part of it for repairs, but I left it clean.",
      ),
    ];
    final facts = [
      (t('Moved out', '이사'), t('28 Feb', '2월 28일')),
      (t('Deposit', '보증금'), t('Not returned', '못 돌려받음')),
      (
        t('Agent', '상대방', 'Landlord'),
        t('Kestrel Lettings', '집주인', 'Unit owner'),
      ),
    ];
    return _Stagger(
      moving: moving,
      seconds: 2.4,
      builder: (context, at) {
        final lines = [at(.3, .4), at(.9, .4), at(1.5, .4)];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _labels(t('Recorded', '녹음 완료'), '0:42'),
            const SizedBox(height: 12),
            Text(
              t('Tell us what happened', '있었던 일을 말씀해 주세요'),
              style: display(20).copyWith(color: _text, height: 1.2),
            ),
            const SizedBox(height: 8),
            _Wave(
              moving: false,
              height: 22,
              color: const Color(0xffc9b07a),
              center: false,
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
              decoration: BoxDecoration(
                color: const Color(0xfff7f7f7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: AnimatedBuilder(
                animation: Listenable.merge(lines),
                builder: (_, _) => Text.rich(
                  TextSpan(
                    children: [
                      for (final (i, line) in said.indexed)
                        TextSpan(
                          text: line,
                          style: TextStyle(
                            color: _text.withValues(alpha: lines[i].value),
                          ),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 11, height: 1.55),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _rise(
              at(2, .4),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final (name, value) in facts)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _chip,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$name ',
                              style: const TextStyle(
                                color: gold,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(text: value),
                          ],
                        ),
                        style: const TextStyle(fontSize: 9.5),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _questions(
    String Function(String, String, [String?]) t,
    bool moving,
  ) => _Stagger(
    moving: moving,
    seconds: 2.1,
    builder: (context, at) {
      Widget asked(String text) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _orb(18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, height: 1.45),
            ),
          ),
        ],
      );
      Widget choice(String text, {bool on = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: on ? _chip : null,
          border: Border.all(color: on ? gold : const Color(0xffd8d8d8)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 10.5, color: on ? gold : _text),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _labels(t('Questions', '질문'), t('1 of 4 details', '4개 중 1개')),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: const LinearProgressIndicator(
              value: .25,
              minHeight: 3,
              color: gold,
              backgroundColor: Color(0xffeeeeee),
            ),
          ),
          const SizedBox(height: 16),
          asked(
            t(
              'When did you get your keys back to the agent?',
              '집주인에게 열쇠를 언제 돌려주셨나요?',
              'When did you give the keys back to your landlord?',
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: _rise(
              at(.6, .4),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xfff2f1ec),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(14),
                    topRight: Radius.circular(14),
                    bottomLeft: Radius.circular(14),
                    bottomRight: Radius.circular(4),
                  ),
                ),
                child: Text(
                  t(
                    '28 February, at their office',
                    '2월 28일, 집에서 직접 드렸어요',
                    '28 February, at the building office',
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _rise(
            at(1.2, .4),
            asked(
              t(
                'Thanks. Do you have photos from moving-out day?',
                '감사합니다. 이사 나가던 날 찍은 사진이 있나요?',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: _rise(
              at(1.7, .4),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  choice(t('Yes, 12 photos', '네, 12장'), on: true),
                  choice(t('A few', '몇 장')),
                  choice(t('No', '없어요')),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The Case Map, as the client sees it: everything together as one ball of dots, then
/// zoomed in on what needs them today.
class CaseMapPreview extends StatelessWidget {
  const CaseMapPreview({super.key, required this.words, required this.active});
  final OnboardingWords words;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final t = words.t;
    return _Phone(
      background: const Color(0xfff1f0eb),
      child: _Scenes(
        count: 2,
        still: 1,
        every: const Duration(milliseconds: 3600),
        active: active,
        transition: (child, a) => child,
        builder: (context, scene, moving) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _toolbar(t, scene),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Row(
                children: [
                  _orb(
                    28,
                    child: Text(
                      t('A', '지', 'M'),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xff5a4100),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('Monday 7 December', '12월 7일 월요일'),
                          style: const TextStyle(fontSize: 8.5, color: _label),
                        ),
                        Text(
                          t(
                            'Good morning, Amira',
                            '지민님, 좋은 아침입니다',
                            'Good morning, Maria',
                          ),
                          style: display(17).copyWith(
                            color: const Color(0xff1d1d1b),
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: scene == 0
                  ? _ball(t, moving)
                  : _Zoom(moving: moving, child: _today(t, moving)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(String Function(String, String, [String?]) t, int scene) {
    final today = scene == 1;
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 10, 8, 0),
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0d000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600),
        child: Row(
          children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: _rule),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sort, size: 10, color: _text),
                    const SizedBox(width: 3),
                    Flexible(
                      child: Text(
                        scene == 0
                            ? t('All together', '모두 함께')
                            : t('By date', '날짜별'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 10, color: _text),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: _amber,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      t('Needs you', '확인 필요'),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: today ? _text : Colors.white,
                border: today ? null : Border.all(color: _rule),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(
                t('Today', '오늘'),
                style: TextStyle(color: today ? Colors.white : _text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ball(String Function(String, String, [String?]) t, bool moving) =>
      SizedBox(
        height: 300,
        child: Stack(
          children: [
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0f000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    t('Everything in your case · 47', '내 사건의 모든 기록 · 47'),
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 22,
              top: 50,
              width: 200,
              height: 200,
              child: _Ball(moving: moving),
            ),
          ],
        ),
      );

  Widget _today(
    String Function(String, String, [String?]) t,
    bool moving,
  ) => _Stagger(
    moving: moving,
    seconds: 1.3,
    builder: (context, at) {
      Widget card(Widget child, double delay, {bool pulse = false}) {
        final a = at(delay, .4);
        return AnimatedBuilder(
          animation: a,
          builder: (_, child) => Opacity(
            opacity: a.value,
            child: Transform.scale(scale: .4 + .6 * a.value, child: child),
          ),
          child: _Card(highlight: pulse, pulse: pulse && moving, child: child),
        );
      }

      Text title(String s, {Color color = _text, double size = 10}) => Text(
        s,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      );
      Widget note(String s) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(s, style: const TextStyle(fontSize: 8.5, color: _label)),
      );
      Widget pair(Widget a, Widget b) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: a),
            const SizedBox(width: 6),
            Expanded(child: b),
          ],
        ),
      );
      Widget stat(String n, String label) => Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: n,
              style: display(18).copyWith(color: _text),
            ),
            TextSpan(text: ' $label'),
          ],
        ),
        style: const TextStyle(fontSize: 9, color: Color(0xff5a5a5a)),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: t('Your deposit case: ', '보증금 사건: 이번 주 ')),
                  TextSpan(
                    text: t('8 things this week', '확인할 일 8건'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                  const TextSpan(text: '.'),
                ],
              ),
              style: const TextStyle(
                fontSize: 9,
                height: 1.45,
                color: Color(0xff5a5a5a),
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xff1d1d1b),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: _amber,
                  ),
                  child: const Icon(
                    Icons.play_arrow,
                    size: 11,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    t("Play today's briefing", '오늘의 브리핑 재생'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                pair(
                  card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title(
                          t('Deposit certificate', '전세 계약서', 'Lease contract'),
                        ),
                        note(t('DPS · Mar 2024', '2024년 3월', 'Mar 2024')),
                      ],
                    ),
                    .3,
                  ),
                  card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title(t('Check your photo dates', '사진 날짜를 확인하세요')),
                        note(t('9:12 today', '오늘 9:12')),
                      ],
                    ),
                    .45,
                    pulse: true,
                  ),
                ),
                const SizedBox(height: 6),
                pair(
                  card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title(t('Move-out photos', '이사 당일 사진')),
                        note(t('12 photos · 28 Feb', '사진 12장 · 2월 28일')),
                      ],
                    ),
                    .6,
                  ),
                  card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title(
                          t(
                            'Reply to the notice',
                            '내용증명에 답하기',
                            'Reply to the demand letter',
                          ),
                          color: _red,
                          size: 9,
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '6',
                                style: display(
                                  20,
                                ).copyWith(color: _text, height: 1),
                              ),
                              TextSpan(text: t(' days left', '일 남음')),
                            ],
                          ),
                          style: const TextStyle(
                            fontSize: 9,
                            color: Color(0xff5a5a5a),
                          ),
                        ),
                      ],
                    ),
                    .75,
                  ),
                ),
                const SizedBox(height: 6),
                card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title(t('At a glance', '한눈에 보기'), color: _grey, size: 9),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 14,
                        runSpacing: 2,
                        children: [
                          stat('3', t('new', '새 기록')),
                          stat('1', t('missing', '빠진 자료')),
                          stat('47', t('records', '전체 기록')),
                        ],
                      ),
                    ],
                  ),
                  .9,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// The zoom from the whole case to today: today's cards come in from 1.6× and settle.
class _Zoom extends StatefulWidget {
  const _Zoom({required this.moving, required this.child});
  final bool moving;
  final Widget child;
  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  @override
  void initState() {
    super.initState();
    if (widget.moving) {
      clock.forward();
    } else {
      clock.value = 1;
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (_, child) {
      final v = Curves.ease.transform(clock.value);
      return Opacity(
        opacity: v,
        child: Transform.scale(
          scale: 1.6 - .6 * v,
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}

class _Card extends StatefulWidget {
  const _Card({
    required this.child,
    this.highlight = false,
    this.pulse = false,
  });
  final Widget child;
  final bool highlight, pulse;
  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card>
    with SingleTickerProviderStateMixin, _Loop<_Card> {
  @override
  Duration get period => const Duration(seconds: 2);
  @override
  bool get moving => widget.pulse;
  @override
  void didUpdateWidget(_Card old) {
    super.didUpdateWidget(old);
    syncLoop();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: loop,
    builder: (_, child) => Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: widget.highlight ? Border.all(color: _amber, width: 1.5) : null,
        boxShadow: moving
            ? [
                BoxShadow(
                  color: const Color(0x2ec48a00),
                  spreadRadius: 7 * math.sin(math.pi * loop.value),
                ),
              ]
            : null,
      ),
      child: child,
    ),
    child: widget.child,
  );
}

/// "All together": every record as a dot, larger toward the middle, with the ones that
/// need the client in amber. It grows in, then breathes.
class _Ball extends StatefulWidget {
  const _Ball({required this.moving});
  final bool moving;
  @override
  State<_Ball> createState() => _BallState();
}

class _BallState extends State<_Ball>
    with SingleTickerProviderStateMixin, _Loop<_Ball> {
  @override
  Duration get period => const Duration(seconds: 5);
  @override
  bool get moving => widget.moving;
  @override
  void didUpdateWidget(_Ball old) {
    super.didUpdateWidget(old);
    syncLoop();
  }

  @override
  // Grows in over 0.7 s, then breathes: 3% larger and 2° round, and back.
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: widget.moving ? 0 : 1, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.ease,
    builder: (_, grown, child) => Opacity(
      opacity: grown,
      child: Transform.scale(scale: .6 + .4 * grown, child: child),
    ),
    child: AnimatedBuilder(
      animation: loop,
      builder: (_, child) {
        final breath = widget.moving
            ? (1 - math.cos(2 * math.pi * loop.value)) / 2
            : 0.0;
        return Transform.rotate(
          angle: breath * 2 * math.pi / 180,
          child: Transform.scale(scale: 1 + .03 * breath, child: child),
        );
      },
      child: const CustomPaint(painter: _BallPainter(), size: Size(200, 200)),
    ),
  );
}

class _BallPainter extends CustomPainter {
  const _BallPainter();
  @override
  void paint(Canvas canvas, Size size) {
    var seed = 11;
    double rnd() {
      seed = (seed * 9301 + 49297) % 233280;
      return seed / 233280;
    }

    for (var k = 0; k < 120; k++) {
      final a = k * 2.39996, r = math.sqrt((k + .5) / 120) * 92;
      final centre = Offset(100 + math.cos(a) * r, 100 + math.sin(a) * r);
      final near = 1 - r / 92;
      final radius = (3 + (near * 6 + rnd() * 2).round()) / 2;
      final p = rnd();
      if (k % 23 == 5) {
        canvas.drawCircle(
          centre,
          radius + 3,
          Paint()..color = const Color(0x40c48a00),
        );
        canvas.drawCircle(centre, radius, Paint()..color = _amber);
      } else if (k % 31 == 9) {
        canvas.drawCircle(
          centre,
          radius - .6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = const Color(0xff8c857a),
        );
      } else {
        canvas.drawCircle(
          centre,
          radius,
          Paint()
            ..color = p < .22
                ? _text
                : p < .3
                ? const Color(0xff2e8b57)
                : const Color(0xffbdb7aa),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BallPainter old) => false;
}
