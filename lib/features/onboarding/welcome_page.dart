import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../../design_system/orb.dart';
import '../../design_system/theme.dart';
import '../landing/client_handoff.dart';
import 'get_started_sheet.dart';
import 'onboarding_words.dart';
import 'region_detection.dart';

/// The first run: one screen with the story loop (talk, gather, see it on a map), the region
/// chip, and Get started, which opens the sheet where an account is made or opened.
class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    required this.actions,
    this.initialMarket,
    this.onMarket,
    this.detect = detectMarket,
  });

  /// What the sheet's buttons do, for the region picked.
  final GetStartedActions actions;

  /// The region remembered from last time, if any. Without one, [detect] says where the phone
  /// is (KR, PH or UK; UK anywhere else).
  final Market? initialMarket;
  final Future<Market> Function() detect;

  /// The region the client picked or settled on.
  final ValueChanged<Market>? onMarket;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  /// Three scenes of 6 s each, on one clock.
  static const _loop = Duration(seconds: 18);
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: _loop,
  );

  late Market market =
      widget.initialMarket ??
      marketFromSignals(locale: PlatformDispatcher.instance.locale);
  bool touched = false, sheetOpen = false;

  bool get still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    if (widget.initialMarket == null) {
      widget.detect().then((found) {
        // The client's own pick, or one remembered meanwhile, wins over a guess.
        if (mounted && !touched && widget.initialMarket == null) {
          setState(() => market = found);
        }
      }, onError: (_) {});
    }
  }

  @override
  void didUpdateWidget(WelcomePage old) {
    super.didUpdateWidget(old);
    final remembered = widget.initialMarket;
    if (!touched && remembered != null && remembered != old.initialMarket) {
      market = remembered;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  /// Runs the loop unless the phone asks for less motion or the sheet is over it.
  void _sync() {
    if (still || sheetOpen) {
      _clock.stop();
      if (still) _clock.value = 0;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void pick(Market value) {
    setState(() {
      market = value;
      touched = true;
    });
    widget.onMarket?.call(value);
  }

  Future<void> getStarted() async {
    widget.onMarket?.call(market);
    setState(() => sheetOpen = true);
    _sync();
    await showGetStartedSheet(context, market: market, actions: widget.actions);
    if (!mounted) return;
    setState(() => sheetOpen = false);
    _sync();
  }

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    locale: Locale(market == Market.kr ? 'ko' : 'en'),
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final b = Brand.of(context);
    final w = OnboardingWords(market);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      key: const Key('welcome-page'),
      backgroundColor: b.paper,
      body: Stack(
        children: [
          // The sky, fading into the paper below it.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 360,
            child: ShaderMask(
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.transparent],
                stops: [.35, 1],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: Opacity(
                opacity: dark ? .35 : 1,
                child: Image.asset(
                  'assets/orbit/sky.jpg',
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: AnimatedBuilder(
                                    animation: _clock,
                                    builder: (context, _) => _Bars(
                                      value: still ? 0 : _clock.value,
                                      still: still,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _RegionChip(
                                  market: market,
                                  words: w,
                                  onPick: pick,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            AnimatedBuilder(
                              animation: _clock,
                              builder: (context, _) => _Stage(
                                seconds: _clock.value * _loop.inSeconds,
                                still: still,
                                words: w,
                              ),
                            ),
                            const SizedBox(height: 22),
                            Image.asset(
                              'assets/orbit/mark-gold.png',
                              width: 40,
                              height: 40,
                              semanticLabel: 'ilovelawyer',
                            ),
                            const SizedBox(height: 12),
                            Semantics(
                              header: true,
                              child: Text(
                                w.t('Keep it all in one place.', '모든 기록을 한곳에.'),
                                textAlign: TextAlign.center,
                                style: display(30).copyWith(color: b.text),
                              ),
                            ),
                            ShaderMask(
                              shaderCallback: (rect) => LinearGradient(
                                colors: [b.accent, const Color(0xffc97b8a)],
                              ).createShader(rect),
                              child: Text(
                                w.t('Before you need it.', '필요해지기 전에.'),
                                textAlign: TextAlign.center,
                                style: display(30).copyWith(
                                  color: Colors.white,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                key: const Key('welcome-get-started'),
                                onPressed: getStarted,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(54),
                                ),
                                child: Text(w.t('Get started', '시작하기')),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Three progress bars, one per scene, filling as the loop plays.
class _Bars extends StatelessWidget {
  const _Bars({required this.value, required this.still});
  final double value;
  final bool still;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  key: Key('welcome-bar-$i'),
                  minHeight: 3,
                  value: still
                      ? (i == 0 ? 1 : 0)
                      : (value * 3 - i).clamp(0, 1).toDouble(),
                  color: b.text,
                  backgroundColor: b.text.withValues(alpha: .18),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The top-right region chip: globe, PH/UK/KR and a chevron, opening the three regions.
class _RegionChip extends StatelessWidget {
  const _RegionChip({
    required this.market,
    required this.words,
    required this.onPick,
  });
  final Market market;
  final OnboardingWords words;
  final ValueChanged<Market> onPick;

  static String language(Market m) => switch (m) {
    Market.kr => '한국어',
    Market.uk => 'English',
    Market.ph => 'English',
  };

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return PopupMenuButton<Market>(
      key: const Key('welcome-region'),
      tooltip: words.t('Region: ${market.label}', '지역: 대한민국'),
      initialValue: market,
      onSelected: onPick,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => [
        for (final m in Market.values)
          PopupMenuItem(
            key: Key('welcome-region-${m.code}'),
            value: m,
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    m.code,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.label),
                      Text(
                        language(m),
                        style: TextStyle(fontSize: 12, color: b.muted),
                      ),
                    ],
                  ),
                ),
                if (m == market) Icon(Icons.check, size: 18, color: b.accent),
              ],
            ),
          ),
      ],
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: b.canvas.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: b.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.public, size: 16, color: b.text),
            const SizedBox(width: 6),
            Text(
              market.code,
              key: const Key('welcome-region-code'),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
                color: b.text,
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: b.muted),
          ],
        ),
      ),
    );
  }
}

/// The stage: three scenes of 6 s, crossfading, each with its caption pill.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.seconds,
    required this.still,
    required this.words,
  });
  final double seconds;
  final bool still;
  final OnboardingWords words;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final scene = still ? 0 : (seconds ~/ 6).clamp(0, 2);
    final inScene = still ? 6.0 : seconds - scene * 6;
    final captions = [
      words.t('Tell it in your own words', '내 말로 편하게 이야기해요'),
      words.t('Gather your proof as you go', '증거를 차곡차곡 모아요'),
      words.t('See it all on one map', '한 장의 지도로 한눈에 봐요'),
    ];
    final Widget picture = switch (scene) {
      0 => _TalkScene(seconds: inScene, still: still, words: words),
      1 => _OrbitScene(seconds: seconds),
      _ => _MapScene(seconds: inScene, words: words),
    };
    return Semantics(
      label: captions[scene],
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 3 / 3.4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: b.sunk),
                AnimatedSwitcher(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  child: KeyedSubtree(
                    key: ValueKey('scene-$scene'),
                    child: picture,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: Center(
                    child: Container(
                      key: Key('welcome-caption-$scene'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: .78),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        captions[scene],
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A photo of a hand holding a phone, with [screen] drawn on the phone's blank screen.
class _PhonePhoto extends StatelessWidget {
  const _PhonePhoto({
    required this.asset,
    required this.screenRect,
    required this.screen,
  });
  final String asset;

  /// Where the screen is in the photo, as fractions of its width and height.
  final Rect screenRect;
  final Widget screen;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.cover,
    clipBehavior: Clip.hardEdge,
    child: SizedBox(
      width: 750,
      height: 1000,
      child: Stack(
        children: [
          Positioned.fill(child: Image.asset(asset, fit: BoxFit.cover)),
          Positioned(
            left: screenRect.left * 750,
            top: screenRect.top * 1000,
            width: screenRect.width * 750,
            height: screenRect.height * 1000,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: ColoredBox(color: Colors.white, child: screen),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Scene 1: someone talks; the phone shows a mic, a wave and their words appearing.
class _TalkScene extends StatelessWidget {
  const _TalkScene({
    required this.seconds,
    required this.still,
    required this.words,
  });
  final double seconds;
  final bool still;
  final OnboardingWords words;

  @override
  Widget build(BuildContext context) {
    final said = words.t(
      'My landlord kept my deposit. I moved out in March and left the flat clean.',
      '집주인이 보증금을 돌려주지 않아요. 3월에 이사 나왔고 집은 깨끗했어요.',
      'My landlord kept my deposit. I moved out in March and left the unit clean.',
    );
    final shown = still
        ? said.length
        : (said.length * (seconds / 4.5)).clamp(0, said.length).toInt();
    return _PhonePhoto(
      asset: 'assets/orbit/hand-talk.jpg',
      screenRect: const Rect.fromLTWH(.33, .225, .34, .555),
      screen: Padding(
        padding: const EdgeInsets.fromLTRB(22, 40, 22, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              words.t('What happened?', '무슨 일이 있었나요?'),
              style: display(30).copyWith(color: ink),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Text(
                said.substring(0, shown),
                style: const TextStyle(fontSize: 22, height: 1.4, color: ink),
              ),
            ),
            SizedBox(
              height: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 16; i++)
                    Container(
                      width: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      height:
                          8 +
                          28 *
                              (still
                                  ? .4
                                  : (math.sin(seconds * 7 + i * .9) + 1) / 2),
                      decoration: BoxDecoration(
                        color: const Color(0xffd9a94c),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: Container(
                width: 78,
                height: 78,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xffd9a94c),
                ),
                child: const Icon(Icons.mic, size: 40, color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Scene 2: the orb inside two rings of evidence photos turning opposite ways.
class _OrbitScene extends StatelessWidget {
  const _OrbitScene({required this.seconds});
  final double seconds;

  static const inner = ['receipt', 'letter', 'phone-email'];
  static const outer = [
    'tenancy',
    'payslip',
    'calendar',
    'phone-bank',
    'envelope',
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = math.min(box.maxWidth, box.maxHeight);
      final centre = Offset(box.maxWidth / 2, box.maxHeight / 2 - 14);
      // 70 s and 110 s a turn, in opposite directions.
      final a = seconds / 70 * 2 * math.pi;
      final c = -seconds / 110 * 2 * math.pi;
      Widget photo(String name, double size) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset('assets/orbit/$name.jpg', fit: BoxFit.cover),
        ),
      );
      List<Widget> ring(
        List<String> names,
        double radius,
        double size,
        double turn,
      ) => [
        for (final (i, name) in names.indexed)
          Positioned(
            left:
                centre.dx +
                radius * math.cos(turn + i * 2 * math.pi / names.length) -
                size / 2,
            top:
                centre.dy +
                radius * math.sin(turn + i * 2 * math.pi / names.length) -
                size / 2,
            child: photo(name, size),
          ),
      ];
      return Stack(
        children: [
          ...ring(outer, side * .4, side * .17, c),
          ...ring(inner, side * .24, side * .2, a),
          Positioned(
            left: centre.dx - side * .14,
            top: centre.dy - side * .14,
            child: Orb(size: side * .28),
          ),
        ],
      );
    },
  );
}

/// Scene 3: the case on a map, on a phone held over the papers it came from.
class _MapScene extends StatelessWidget {
  const _MapScene({required this.seconds, required this.words});
  final double seconds;
  final OnboardingWords words;

  @override
  Widget build(BuildContext context) {
    // Dots appear one by one along the timeline.
    final shown = (seconds * 2).clamp(1, 6).toInt();
    final cards = [
      (words.t('Tenancy agreement', '임대차 계약서'), 'Jan'),
      (words.t('Move-out photos', '퇴거 사진'), 'Mar'),
      (words.t('Deposit request', '보증금 반환 요청'), 'Apr'),
    ];
    return _PhonePhoto(
      asset: 'assets/orbit/hand-map.jpg',
      screenRect: const Rect.fromLTWH(.327, .208, .346, .585),
      screen: ColoredBox(
        color: const Color(0xfff5f4ef),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 36, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                words.t('Your case', '내 사건'),
                style: display(28).copyWith(color: ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 70,
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _TimelinePainter(shown),
                ),
              ),
              const SizedBox(height: 14),
              for (final (i, card) in cards.indexed)
                AnimatedOpacity(
                  opacity: shown > i * 2 ? 1 : 0,
                  duration: const Duration(milliseconds: 300),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Color(0x14000000), blurRadius: 12),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == 2
                                ? const Color(0xffd9a94c)
                                : const Color(0xff2e8b57),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            card.$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                        ),
                        Text(
                          card.$2,
                          style: const TextStyle(fontSize: 17, color: muted),
                        ),
                      ],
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

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter(this.shown);
  final int shown;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..color = const Color(0xffd8d8d8)
        ..strokeWidth = 3,
    );
    for (var i = 0; i < shown; i++) {
      final x = size.width * (i + .5) / 6;
      canvas.drawCircle(
        Offset(x, y + (i.isEven ? -10 : 10)),
        i == shown - 1 ? 11 : 8,
        Paint()
          ..color = i == 4 ? const Color(0xffd9a94c) : const Color(0xff252525),
      );
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) => old.shown != shown;
}
