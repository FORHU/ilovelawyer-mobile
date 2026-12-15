import '../../design_system/auth_frame.dart';
import '../../design_system/theme.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app/client_site.dart';
import 'client_handoff.dart';
import 'ph_landing.dart';
import 'web_content.dart';
import 'web_sections.dart';
import 'web_story.dart';
import 'web_story_content.dart';

class WebLanding extends StatefulWidget {
  const WebLanding({
    super.key,
    this.initialMarket,
    required this.onMarket,
    required this.onSignIn,
    this.onStartSignIn,
    required this.openClient,
    required this.onSearch,
  });
  final Market? initialMarket;
  final ValueChanged<Market> onMarket, onSignIn;
  final ValueChanged<Market>? onStartSignIn;
  final ValueChanged<String> onSearch;
  final Future<bool> Function(Uri) openClient;
  @override
  State<WebLanding> createState() => _WebLandingState();
}

class _WebLandingState extends State<WebLanding> {
  late Market market;
  final search = TextEditingController();
  final focus = FocusNode();
  final howKey = GlobalKey(), guideKey = GlobalKey(), faqKey = GlobalKey();
  final scroll = ScrollController();
  bool paused = false, menu = false, scrolled = false;
  int selected = 0;
  Timer? timer;
  bool get ko => market == Market.kr;
  List<WebProblem> get problems => ko ? krProblems : ukProblems;
  @override
  void initState() {
    super.initState();
    final code =
        (Uri.base.queryParameters['market'] ??
                const String.fromEnvironment(
                  'CLIENT_MARKET',
                  defaultValue: 'KR',
                ))
            .toUpperCase();
    market =
        widget.initialMarket ??
        Market.values.where((m) => m.code == code).firstOrNull ??
        Market.kr;
    scroll.addListener(onScroll);
    schedule();
  }

  void onScroll() {
    final value = scroll.offset > 80;
    if (value != scrolled) setState(() => scrolled = value);
  }

  void schedule() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 14), (_) {
      if (mounted &&
          market != Market.ph &&
          !menu &&
          !scrolled &&
          !paused &&
          !focus.hasFocus &&
          search.text.isEmpty &&
          ModalRoute.of(context)?.isCurrent == true &&
          !MediaQuery.disableAnimationsOf(context)) {
        setState(() => selected = (selected + 1) % problems.length);
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    search.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void setMarket(Market value) {
    setState(() {
      market = value;
      selected = 0;
      menu = false;
      paused = false;
      scrolled = false;
      search.clear();
    });
    widget.onSearch('');
    widget.onMarket(value);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> chooseMarket() async {
    final value = await showModalBottomSheet<Market>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in Market.values)
              ListTile(
                title: Text(m.label),
                trailing: m == market ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, m),
              ),
          ],
        ),
      ),
    );
    if (mounted && value != null) setMarket(value);
  }

  Future<void> page(String path) => openOnClient(
    context,
    widget.openClient,
    Uri.parse(path).replace(
      queryParameters: {
        ...Uri.parse(path).queryParameters,
        'market': market.code,
      },
    ),
  );
  void contact() => openOnClient(
    context,
    widget.openClient,
    Uri(path: '/contact', queryParameters: {'market': market.code}),
  );
  void start() {
    focus.unfocus();
    widget.onSearch(search.text.trim());
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (c) => WebStartPage(
          market: market,
          signUp: () => page('/signup?flow=start'),
          signIn: () {
            Navigator.pop(c);
            (widget.onStartSignIn ?? widget.onSignIn)(market);
          },
        ),
      ),
    );
  }

  void jump(GlobalKey key) {
    setState(() => menu = false);
    final target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 300),
      );
    }
  }

  void match(String value) {
    widget.onSearch(value);
    final q = value.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() => selected = 0);
      return;
    }
    int best = -1, index = selected;
    for (final (i, p) in problems.indexed) {
      int score = 0;
      for (final w in p.words) {
        if (q.contains(w.toLowerCase())) score += w.length;
      }
      if (score > 0 && score > best) {
        best = score;
        index = i;
      }
    }
    if (index != selected) setState(() => selected = index);
  }

  @override
  Widget build(BuildContext context) {
    if (market == Market.ph) {
      return PhilippinesLanding(
        start: start,
        signIn: () => widget.onSignIn(market),
        changeMarket: chooseMarket,
        openPage: page,
        contact: contact,
      );
    }
    final guide = ko ? krGuide : ukGuide, how = ko ? krHow : ukHow;
    const b = Brand.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Theme(
      data: brandTheme(brightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: b.canvas,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final height = math.max(bounds.maxHeight, 640.0);
              final p = problems[selected];
              return Stack(
                children: [
                  SingleChildScrollView(
                    controller: scroll,
                    child: Column(
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(minHeight: height),
                          child: Stack(
                            children: [
                              const Positioned(
                                top: 0,
                                right: 0,
                                width: 260,
                                height: 260,
                                child: ExcludeSemantics(
                                  child: CustomPaint(
                                    painter: ArcsPainter(Color(0xffd8b66a)),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  22,
                                  96,
                                  22,
                                  72,
                                ),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 460,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Eyebrow(
                                          ko
                                              ? '나의 사건 폴더 · ${market.label}'
                                              : 'Your case folder · ${market.label}',
                                        ),
                                        const SizedBox(height: 18),
                                        Semantics(
                                          header: true,
                                          liveRegion: true,
                                          child: AnimatedSwitcher(
                                            duration: reduced
                                                ? Duration.zero
                                                : const Duration(
                                                    milliseconds: 450,
                                                  ),
                                            layoutBuilder:
                                                (current, previous) => Stack(
                                                  alignment: Alignment.topLeft,
                                                  children: [
                                                    ...previous,
                                                    ?current,
                                                  ],
                                                ),
                                            child: Text(
                                              p.headline,
                                              key: ValueKey(p.headline),
                                              style: display(40).copyWith(
                                                color: b.text,
                                                height: 1.08,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          ko
                                              ? '있었던 일을 편하게 말씀해 주세요. 저희가 정리하고, 증거를 모으고, 변호사에게 전달해 드립니다.'
                                              : 'Tell us what happened in your own words. We put it in order, gather your proof and get it in front of a lawyer.',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            height: 1.55,
                                            color: b.muted,
                                          ),
                                        ),
                                        const SizedBox(height: 28),
                                        Container(
                                          padding: const EdgeInsets.fromLTRB(
                                            18,
                                            5,
                                            5,
                                            5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: b.panel,
                                            borderRadius: BorderRadius.circular(
                                              32,
                                            ),
                                            border: Border.all(color: b.line),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.edit_outlined,
                                                color: b.faint,
                                                size: 18,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: TextField(
                                                  key: const Key('web-search'),
                                                  focusNode: focus,
                                                  controller: search,
                                                  onChanged: match,
                                                  onSubmitted: (_) => start(),
                                                  maxLength: 2000,
                                                  style: TextStyle(
                                                    color: b.text,
                                                    fontSize: 15.5,
                                                  ),
                                                  textInputAction:
                                                      TextInputAction.go,
                                                  decoration: InputDecoration(
                                                    filled: false,
                                                    focusedBorder:
                                                        InputBorder.none,
                                                    enabledBorder:
                                                        InputBorder.none,
                                                    hintText: p.hint,
                                                    semanticCounterText: '',
                                                    counterText: '',
                                                    hintStyle: TextStyle(
                                                      color: b.faint,
                                                    ),
                                                    border: InputBorder.none,
                                                    isDense: true,
                                                    contentPadding:
                                                        const EdgeInsets.symmetric(
                                                          vertical: 12,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                              IconButton.filled(
                                                key: const Key(
                                                  'web-search-submit',
                                                ),
                                                tooltip: ko
                                                    ? '이 내용으로 사건 시작하기'
                                                    : 'Start your case with this',
                                                onPressed: start,
                                                style: IconButton.styleFrom(
                                                  backgroundColor: b.accent,
                                                  foregroundColor: b.onAccent,
                                                  minimumSize: const Size(
                                                    44,
                                                    44,
                                                  ),
                                                ),
                                                icon: const Icon(
                                                  Icons.arrow_upward,
                                                  size: 20,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        FilledButton(
                                          key: const Key('web-start'),
                                          onPressed: start,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: b.inverse,
                                            foregroundColor: b.onInverse,
                                            minimumSize: const Size(0, 54),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  ko
                                                      ? '사건 시작하기'
                                                      : 'Start your case',
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              const Icon(
                                                Icons.arrow_forward,
                                                size: 18,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        Semantics(
                                          button: true,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            onTap: () => jump(guideKey),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 6,
                                                  ),
                                              child: Text.rich(
                                                TextSpan(
                                                  children: [
                                                    TextSpan(
                                                      text: ko
                                                          ? '변호사와의 첫 상담을 준비하세요. '
                                                          : 'Get ready for your first solicitor appointment. ',
                                                    ),
                                                    TextSpan(
                                                      text: guide.link,
                                                      style: TextStyle(
                                                        color: b.accent,
                                                        decoration:
                                                            TextDecoration
                                                                .underline,
                                                        decorationColor:
                                                            b.accent,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 14.5,
                                                  height: 1.5,
                                                  color: b.muted,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        Center(
                                          child: TextButton(
                                            onPressed: () =>
                                                widget.onSignIn(market),
                                            style: TextButton.styleFrom(
                                              foregroundColor: b.text,
                                            ),
                                            child: Text(
                                              ko
                                                  ? '이미 계정이 있나요? 로그인'
                                                  : 'Already have an account? Sign in',
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 1,
                                              ),
                                              child: Icon(
                                                Icons.info_outline,
                                                size: 16,
                                                color: b.faint,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                ko
                                                    ? '이 서비스는 생성형 AI를 사용합니다. AI 답변은 참고용 정보이며 오류가 있을 수 있고 법률 자문이 아닙니다. 법원 기일이나 기한은 AI 답변에 의존하지 마세요.'
                                                    : 'AI guidance, not legal advice. Advice comes from the solicitor you choose.',
                                                style: TextStyle(
                                                  color: b.faint,
                                                  fontSize: 12.5,
                                                  height: 1.45,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (!reduced)
                                Positioned(
                                  right: 18,
                                  bottom: 18,
                                  child: IconButton.outlined(
                                    tooltip: paused
                                        ? (ko ? '재생' : 'Play motion')
                                        : (ko ? '일시 정지' : 'Pause motion'),
                                    onPressed: () =>
                                        setState(() => paused = !paused),
                                    style: IconButton.styleFrom(
                                      foregroundColor: b.muted,
                                      side: BorderSide(color: b.line),
                                      minimumSize: const Size(44, 44),
                                    ),
                                    icon: Icon(
                                      paused ? Icons.play_arrow : Icons.pause,
                                      size: 19,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        WebStorySection(
                          key: howKey,
                          story: ko ? krStory : ukStory,
                          intro: how,
                          start: start,
                          scroll: scroll,
                        ),
                        ColoredBox(
                          color: b.panel,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 72, 16, 36),
                            child: WebGuideSection(
                              guide,
                              key: guideKey,
                              foreground: b.text,
                            ),
                          ),
                        ),
                        WebClosingSections(
                          story: ko ? krStory : ukStory,
                          faq: ko ? krFaq : ukFaq,
                          faqKey: faqKey,
                          korean: ko,
                          start: start,
                          how: () => jump(howKey),
                          questions: () => jump(faqKey),
                          open: page,
                          contact: contact,
                          changeMarket: chooseMarket,
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: ColoredBox(
                      color: scrolled
                          ? b.canvas.withValues(alpha: .96)
                          : Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: BrandLockup(),
                              ),
                            ),
                            IconButton.outlined(
                              key: const Key('web-menu'),
                              tooltip: ko ? '메뉴' : 'Menu',
                              onPressed: () => setState(() => menu = !menu),
                              style: IconButton.styleFrom(
                                minimumSize: const Size(44, 44),
                                foregroundColor: b.text,
                                side: BorderSide(color: b.line),
                              ),
                              icon: const Icon(Icons.menu, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (menu)
                    Positioned(
                      top: 64,
                      left: 12,
                      right: 12,
                      child: Material(
                        color: b.raised,
                        borderRadius: BorderRadius.circular(22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (label, action)
                                in <(String, VoidCallback)>[
                                  (
                                    ko ? '이용 방법' : 'How it works',
                                    () => jump(howKey),
                                  ),
                                  (ko ? '자주 묻는 질문' : 'FAQ', () => jump(faqKey)),
                                  (
                                    ko ? '로그인' : 'Sign in',
                                    () {
                                      setState(() => menu = false);
                                      widget.onSignIn(market);
                                    },
                                  ),
                                  (
                                    ko ? '국가 변경' : 'Change market',
                                    chooseMarket,
                                  ),
                                ])
                              ListTile(
                                textColor: b.onRaised,
                                title: Text(label),
                                onTap: action,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
