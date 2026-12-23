import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../../design_system/auth_frame.dart';
import '../../design_system/google_button.dart';
import '../../design_system/private_pill.dart';
import '../../design_system/theme.dart';
import '../landing/client_handoff.dart';
import 'onboarding_previews.dart';
import 'onboarding_words.dart';
import 'region_detection.dart';

/// The app's signed-out first run: pick a region, see Intake and the Case Map, then create an
/// account or sign in. The regions are listed in this order.
const onboardingMarkets = [Market.ph, Market.uk, Market.kr];

class MobileOnboarding extends StatefulWidget {
  const MobileOnboarding({
    super.key,
    required this.onCreateAccount,
    required this.onSignIn,
    this.onGoogle,
    this.onTerms,
    this.onPrivacy,
    this.onMarket,
    this.initialMarket,
    this.detect = detectMarket,
  });

  /// The region remembered from last time, if any. Without one, [detect] says where the phone
  /// is (KR, PH or UK; UK anywhere else).
  final Market? initialMarket;
  final Future<Market> Function() detect;

  /// The region the client settled on, as they go on (Continue, sign in, create an account).
  final ValueChanged<Market>? onMarket;
  final ValueChanged<Market> onCreateAccount, onSignIn;

  /// "Continue with Google" on the last page; without it the button opens sign-up.
  final ValueChanged<Market>? onGoogle;

  /// The Terms and the privacy notice named in the line under the buttons.
  final ValueChanged<Market>? onTerms, onPrivacy;
  @override
  State<MobileOnboarding> createState() => _MobileOnboardingState();
}

class _MobileOnboardingState extends State<MobileOnboarding> {
  final pages = PageController();
  // Until the phone answers, its region setting is the best guess.
  late Market market =
      widget.initialMarket ??
      marketFromSignals(locale: PlatformDispatcher.instance.locale);
  bool touched = false;
  int page = 0;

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
  void didUpdateWidget(MobileOnboarding old) {
    super.didUpdateWidget(old);
    // The remembered region can arrive after the first frame; it applies until the client taps.
    final remembered = widget.initialMarket;
    if (!touched && remembered != null && remembered != old.initialMarket) {
      market = remembered;
    }
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void pick(Market value) => setState(() {
    market = value;
    touched = true;
  });

  void goTo(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(index);
    } else {
      pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Market? settled;

  /// Tells the app the region once each time it changes, as the client goes on with it.
  void settle() {
    if (settled == market) return;
    settled = market;
    widget.onMarket?.call(market);
  }

  void signIn() {
    settle();
    widget.onSignIn(market);
  }

  void createAccount() {
    settle();
    widget.onCreateAccount(market);
  }

  void google() {
    settle();
    (widget.onGoogle ?? widget.onCreateAccount)(market);
  }

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    locale: Locale(market == Market.kr ? 'ko' : 'en'),
    child: Builder(builder: buildPages),
  );

  Widget buildPages(BuildContext context) {
    final w = OnboardingWords(market);
    return PopScope(
      canPop: page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && page > 0) goTo(page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: PageView(
            controller: pages,
            onPageChanged: (i) {
              if (i > 0 && page == 0) settle();
              setState(() => page = i);
            },
            children: [
              _RegionPage(
                words: w,
                market: market,
                onPick: pick,
                // Leaving this page, by Continue or a swipe, settles the region (onPageChanged).
                onContinue: () => goTo(1),
                onSignIn: signIn,
              ),
              _ExplainerPage(
                words: w,
                step: 1,
                active: page == 1,
                eyebrow: w.t('Intake', '사건 접수'),
                headline: _Headline(
                  w,
                  en: ('Tell it in ', 'your own words', ''),
                  ko: ('', '내 말로', ' 편하게 이야기하세요'),
                ),
                body: w.t(
                  'Talk or type. We write it down, ask a few questions and put it in order.',
                  '말하거나 적어 주세요. 저희가 받아 적고, 몇 가지를 여쭤본 뒤 순서대로 정리해 드려요.',
                ),
                preview: (active) => IntakePreview(words: w, active: active),
                onSkip: () => goTo(3),
                onNext: () => goTo(2),
              ),
              _ExplainerPage(
                words: w,
                step: 2,
                active: page == 2,
                eyebrow: w.t('Case Map', '사건 지도'),
                headline: _Headline(
                  w,
                  en: ('See it all on ', 'one map', ''),
                  ko: ('', '한 장의 지도', '로 한눈에 보세요'),
                ),
                body: w.t(
                  'Every record becomes a dot on the day it happened. Zoom in to see what needs you today.',
                  '모든 기록이 그 일이 있었던 날의 점이 돼요. 확대하면 오늘 챙길 일이 보여요.',
                ),
                preview: (active) => CaseMapPreview(words: w, active: active),
                onSkip: () => goTo(3),
                onNext: () => goTo(3),
              ),
              _ReadyPage(
                words: w,
                onCreateAccount: createAccount,
                onSignIn: signIn,
                onGoogle: google,
                onTerms: widget.onTerms == null
                    ? null
                    : () => widget.onTerms!(market),
                onPrivacy: widget.onPrivacy == null
                    ? null
                    : () => widget.onPrivacy!(market),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page's frame: [top] above, [body] scrolling when it doesn't fit, [bottom] held at the foot.
class _Frame extends StatelessWidget {
  const _Frame({this.top, required this.body, required this.bottom});
  final Widget? top;
  final List<Widget> body;
  final Widget bottom;
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?top,
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: body,
                ),
              ),
            ),
            const SizedBox(height: 16),
            bottom,
          ],
        ),
      ),
    ),
  );
}

ButtonStyle _primary(Brand b, {bool wide = true}) => FilledButton.styleFrom(
  backgroundColor: b.accent,
  foregroundColor: b.onAccent,
  minimumSize: wide ? const Size.fromHeight(54) : const Size(112, 52),
  padding: const EdgeInsets.symmetric(horizontal: 28),
  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
);

Color _tint(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Brand.dark.raised
    : const Color(0xfff1ece1);

/// A region's name and what it's in, as the picker shows them.
(String, String) _regionText(Market market) => switch (market) {
  Market.ph => ('Philippines', 'English · Filipino'),
  Market.uk => (
    'United Kingdom',
    'English · England, Wales, Scotland, N. Ireland',
  ),
  Market.kr => ('대한민국 · Korea', '한국어'),
};

class _RegionPage extends StatefulWidget {
  const _RegionPage({
    required this.words,
    required this.market,
    required this.onPick,
    required this.onContinue,
    required this.onSignIn,
  });
  final OnboardingWords words;
  final Market market;
  final ValueChanged<Market> onPick;
  final VoidCallback onContinue, onSignIn;
  @override
  State<_RegionPage> createState() => _RegionPageState();
}

class _RegionPageState extends State<_RegionPage> {
  bool open = false;

  void toggle() => setState(() => open = !open);

  void choose(Market market) {
    widget.onPick(market);
    setState(() => open = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final w = widget.words;
    final quick = MediaQuery.disableAnimationsOf(context);
    return PopScope(
      // Back closes the open list before it leaves the page.
      canPop: !open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && open) setState(() => open = false);
      },
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: BrandLockup(size: 17),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 24),
                            Semantics(
                              header: true,
                              child: Text(
                                w.t('Where do you live?', '어디에 살고 계신가요?'),
                                textAlign: TextAlign.center,
                                style: display(32).copyWith(color: b.text),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              w.t(
                                'We use this to set your language and the rules we explain.',
                                '선택하신 지역에 맞춰 언어와 안내해 드릴 법을 정해요.',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: b.muted,
                              ),
                            ),
                            const SizedBox(height: 24),
                            _RegionField(
                              words: w,
                              market: widget.market,
                              open: open,
                              onTap: toggle,
                            ),
                            _grow(
                              quick,
                              open
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: _RegionList(
                                        market: widget.market,
                                        onPick: choose,
                                      ),
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.only(top: 18),
                                      child: Text(
                                        w.t(
                                          'You can switch regions when you sign in.',
                                          '로그인할 때 지역을 바꿀 수 있어요.',
                                        ),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.5,
                                          color: b.muted,
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('onboarding-continue'),
                  onPressed: widget.onContinue,
                  style: FilledButton.styleFrom(
                    backgroundColor: b.accent,
                    foregroundColor: b.onAccent,
                    minimumSize: const Size.fromHeight(52),
                    textStyle: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(w.t('Continue', '계속')),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const Key('onboarding-sign-in'),
                  onPressed: widget.onSignIn,
                  style: TextButton.styleFrom(
                    foregroundColor: b.muted,
                    minimumSize: const Size.fromHeight(44),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(w.t('I already have an account', '이미 계정이 있어요')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The list opening under the field: it grows into place, or just appears with reduced motion.
Widget _grow(bool quick, Widget child) => quick
    ? child
    : AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: child,
      );

Widget _regionBadge(BuildContext context, Market market, double size) =>
    Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _tint(context),
        borderRadius: BorderRadius.circular(size * .28),
      ),
      child: Text(
        market.code,
        style: TextStyle(
          fontSize: size * .34,
          fontWeight: FontWeight.w700,
          color: Brand.of(context).accent,
        ),
      ),
    );

/// The chosen region, as one field that opens the list of the others.
class _RegionField extends StatelessWidget {
  const _RegionField({
    required this.words,
    required this.market,
    required this.open,
    required this.onTap,
  });
  final OnboardingWords words;
  final Market market;
  final bool open;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final (name, detail) = _regionText(market);
    final label = words.t('Country or region', '국가 또는 지역');
    return Semantics(
      button: true,
      expanded: open,
      label: '$label, $name, $detail',
      onTap: onTap,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: b.accent.withValues(alpha: .1),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: b.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: b.accent),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('onboarding-region-field'),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 76),
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              child: Row(
                children: [
                  _regionBadge(context, market, 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(fontSize: 12, color: b.muted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: b.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          style: TextStyle(fontSize: 12, color: b.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more, color: b.accent, size: 22),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every region, the chosen one marked, under the field while it's open.
class _RegionList extends StatelessWidget {
  const _RegionList({required this.market, required this.onPick});
  final Market market;
  final ValueChanged<Market> onPick;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: b.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in onboardingMarkets)
            _RegionOption(
              market: m,
              selected: m == market,
              onTap: () => onPick(m),
            ),
        ],
      ),
    );
  }
}

class _RegionOption extends StatelessWidget {
  const _RegionOption({
    required this.market,
    required this.selected,
    required this.onTap,
  });
  final Market market;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final (name, detail) = _regionText(market);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: '$name, $detail',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? _tint(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('onboarding-region-${market.code}'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                children: [
                  _regionBadge(context, market, 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: b.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detail,
                          style: TextStyle(fontSize: 12, color: b.muted),
                        ),
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 10),
                    Icon(Icons.check, size: 20, color: b.accent),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A heading with one phrase set apart: in italics in English, in the accent colour in Korean.
class _Headline extends StatelessWidget {
  const _Headline(this.words, {required this.en, required this.ko});
  final OnboardingWords words;
  final (String, String, String) en, ko;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final (lead, em, tail) = words.korean ? ko : en;
    final size = MediaQuery.sizeOf(context).width < 360 ? 26.0 : 30.0;
    return Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: lead),
            TextSpan(
              text: em,
              style: words.korean
                  ? TextStyle(color: b.accent)
                  : const TextStyle(fontStyle: FontStyle.italic),
            ),
            TextSpan(text: tail),
          ],
        ),
        style: display(size).copyWith(color: b.text, height: 1.12),
      ),
    );
  }
}

/// "Step 2 of 3", as three dots with the current one drawn long.
class _Dots extends StatelessWidget {
  const _Dots(this.words, this.step);
  final OnboardingWords words;
  final int step;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      label: words.t('Step $step of 3', '3단계 중 $step단계'),
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 3; i++) ...[
              if (i > 1) const SizedBox(width: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == step ? 22 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == step ? b.accent : b.text.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExplainerPage extends StatelessWidget {
  const _ExplainerPage({
    required this.words,
    required this.step,
    required this.active,
    required this.eyebrow,
    required this.headline,
    required this.body,
    required this.preview,
    required this.onSkip,
    required this.onNext,
  });
  final OnboardingWords words;
  final int step;
  final bool active;
  final String eyebrow, body;
  final Widget headline;
  final Widget Function(bool active) preview;
  final VoidCallback onSkip, onNext;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final w = words;
    // The picture takes up to half the screen, smaller on a short phone, never past 420.
    final height = (MediaQuery.sizeOf(context).height * .5).clamp(220.0, 420.0);
    return _Frame(
      top: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: Key('onboarding-skip-$step'),
          onPressed: onSkip,
          style: TextButton.styleFrom(
            foregroundColor: b.muted,
            minimumSize: const Size(44, 44),
          ),
          child: Text(
            w.t('Skip', '건너뛰기'),
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ),
      body: [
        PreviewPanel(height: height, phone: preview(active)),
        const SizedBox(height: 26),
        Text(
          w.korean ? eyebrow : eyebrow.toUpperCase(),
          style: eyebrowStyle(context).copyWith(fontSize: 13),
        ),
        const SizedBox(height: 8),
        headline,
        const SizedBox(height: 10),
        Text(body, style: TextStyle(fontSize: 15, height: 1.5, color: b.muted)),
      ],
      bottom: Row(
        children: [
          _Dots(w, step),
          const Spacer(),
          FilledButton(
            key: Key('onboarding-next-$step'),
            onPressed: onNext,
            style: _primary(b, wide: false),
            child: Text(w.t('Next', '다음')),
          ),
        ],
      ),
    );
  }
}

class _ReadyPage extends StatelessWidget {
  const _ReadyPage({
    required this.words,
    required this.onCreateAccount,
    required this.onSignIn,
    required this.onGoogle,
    this.onTerms,
    this.onPrivacy,
  });
  final OnboardingWords words;
  final VoidCallback onCreateAccount, onSignIn, onGoogle;
  final VoidCallback? onTerms, onPrivacy;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final w = words;
    final small = TextStyle(fontSize: 12, height: 1.5, color: b.muted);
    Widget link(String text, VoidCallback? tap) => InkWell(
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          text,
          style: small.copyWith(
            color: b.text,
            decoration: TextDecoration.underline,
            decorationColor: b.muted,
          ),
        ),
      ),
    );
    return _Frame(
      body: [
        const SizedBox(height: 28),
        Align(alignment: Alignment.centerLeft, child: _Dots(w, 3)),
        const SizedBox(height: 40),
        _Headline(
          w,
          en: ('Your records. ', 'Your call.', ''),
          ko: ('내 기록은 ', '내가 결정해요', '.'),
        ),
        const SizedBox(height: 12),
        Text(
          w.t(
            'Start keeping things in order before anything goes wrong.',
            '문제가 커지기 전에 미리 차근차근 정리해 두세요.',
          ),
          style: TextStyle(fontSize: 15, height: 1.5, color: b.muted),
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: b.panel,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: b.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GoogleButton(onPressed: onGoogle, ko: w.korean),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('onboarding-create-account'),
                onPressed: onCreateAccount,
                style: _primary(b),
                child: Text(w.t('Create account', '계정 만들기')),
              ),
              const SizedBox(height: 6),
              Center(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      w.t('Already have an account?', '이미 계정이 있나요?'),
                      style: TextStyle(fontSize: 13.5, color: b.muted),
                    ),
                    TextButton(
                      key: const Key('onboarding-ready-sign-in'),
                      onPressed: onSignIn,
                      style: TextButton.styleFrom(
                        foregroundColor: b.accent,
                        minimumSize: const Size(44, 44),
                      ),
                      child: Text(
                        w.t('Log in', '로그인'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    w.t('By continuing you agree to the ', '계속하면 '),
                    style: small,
                  ),
                  link(w.t('Terms', '이용약관'), onTerms),
                  Text(w.t(' and ', ' 및 '), style: small),
                  link(w.t('Privacy notice', '개인정보 안내'), onPrivacy),
                  Text(w.t('.', '에 동의하게 됩니다.'), style: small),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        PrivatePill(ko: w.korean, onLearnMore: onPrivacy),
        const SizedBox(height: 16),
        // Kept from the earlier last page: what the app is and is not.
        Text(
          w.t(
            "We organise and explain in plain words, with sources. It isn't legal advice.",
            '쉬운 말로 정리하고 출처와 함께 설명해 드려요. AI 안내이며 법률 자문이 아닙니다.',
            "We organize and explain in plain words, with sources. It isn't legal advice.",
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.5, color: b.muted),
        ),
      ],
      bottom: const SizedBox.shrink(),
    );
  }
}
