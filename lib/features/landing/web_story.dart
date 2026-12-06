import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../design_system/theme.dart';
import 'web_story_content.dart';
import 'web_sections.dart';

// Midnight Chambers ivory and night at the opacities the story uses.
const ivory24 = Color(0x3df3efe6);
const ivory60 = Color(0x99f3efe6);
const ivory70 = Color(0xb3f3efe6);
const night54 = Color(0x8a0b0c0b);
const night87 = Color(0xdd0b0c0b);

class WebStorySection extends StatefulWidget {
  const WebStorySection({
    super.key,
    required this.story,
    required this.intro,
    required this.start,
    required this.scroll,
  });
  final LandingStory story;
  final (String, String) intro;
  final VoidCallback start;
  final ScrollController scroll;
  @override
  State<WebStorySection> createState() => _WebStorySectionState();
}

class _WebStorySectionState extends State<WebStorySection> {
  final anchor = GlobalKey();
  double offset = 0;
  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(update);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(update);
    super.dispose();
  }

  void update() {
    if (!mounted || !widget.scroll.hasClients) return;
    final box = anchor.currentContext?.findRenderObject();
    if (box == null || !box.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final start = viewport.getOffsetToReveal(box, 0).offset;
    final next = (widget.scroll.offset - start).clamp(
      0.0,
      math.max(
        0.0,
        box.paintBounds.height - widget.scroll.position.viewportDimension,
      ),
    );
    if ((next - offset).abs() > .5) setState(() => offset = next.toDouble());
  }

  TextStyle get headline => const TextStyle(
    color: ivory,
    fontSize: 28,
    fontWeight: FontWeight.w300,
    height: 1.08,
    letterSpacing: -.9,
  );
  Widget action() => FilledButton(
    style: FilledButton.styleFrom(
      shape: const StadiumBorder(),
      backgroundColor: ivory,
      foregroundColor: night,
      minimumSize: const Size(0, 50),
    ),
    onPressed: widget.start,
    child: Text(widget.story.cta),
  );
  Widget caption((String, String) item) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        item.$1,
        textAlign: TextAlign.center,
        style: const TextStyle(color: brass, fontSize: 11, letterSpacing: 1.2),
      ),
      const SizedBox(height: 6),
      Text(
        item.$2,
        textAlign: TextAlign.center,
        style: const TextStyle(color: ivory, fontSize: 17, height: 1.45),
      ),
    ],
  );
  Widget photograph(String file, String alt, String label) => Expanded(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            file,
            semanticLabel: alt,
            cacheWidth: 480,
            fit: BoxFit.cover,
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: night54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(color: ivory, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final s = widget.story;
    final media = MediaQuery.of(context);
    final motion =
        !(media.disableAnimations ||
            media.accessibleNavigation ||
            media.textScaler.scale(16) > 21);
    if (!motion) {
      return ColoredBox(
        color: night,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 84),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.intro.$1, style: headline.copyWith(fontSize: 40)),
              const SizedBox(height: 16),
              Text(
                widget.intro.$2,
                style: const TextStyle(color: ivory, fontSize: 17, height: 1.5),
              ),
              const SizedBox(height: 20),
              action(),
              const SizedBox(height: 48),
              for (final h in s.headings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 30),
                  child: Text(h, style: headline),
                ),
              for (final c in s.captions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 22),
                  child: caption(c),
                ),
            ],
          ),
        ),
      );
    }
    final h = math.max(680.0, media.size.height - media.padding.vertical);
    final sections = s.headings.length + s.captions.length + 1;
    final position = offset.clamp(0.0, h * (sections - 1));
    final index = (position / h).floor();
    final heading = index > 0 && index <= s.headings.length
        ? s.headings[index - 1]
        : null;
    final pair = s.photos[(index - 1).clamp(0, s.photos.length - 1)];
    final terminal = index > s.headings.length;
    return SizedBox(
      key: anchor,
      height: h * sections,
      child: Stack(
        children: [
          Positioned(
            top: position,
            left: 0,
            right: 0,
            height: h,
            child: ColoredBox(
              color: night,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (terminal)
                    Image.asset(
                      s.terminal,
                      cacheWidth: 780,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      excludeFromSemantics: true,
                    ),
                  if (terminal)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, night87],
                          stops: [.4, 1],
                        ),
                      ),
                    ),
                  if (!terminal)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 80, 24, 24),
                      child: Column(
                        children: [
                          Text(
                            heading ?? widget.intro.$1,
                            style: headline.copyWith(
                              fontSize: index == 0 ? 34 : 28,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const Spacer(),
                          SizedBox(
                            height: h * .35,
                            child: Row(
                              children: [
                                photograph(pair.$1, pair.$2, s.client),
                                const SizedBox(width: 10),
                                photograph(pair.$3, pair.$4, s.lawyer),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (index == 0) ...[
                            Text(
                              widget.intro.$2,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: ivory70,
                                fontSize: 16,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 12),
                            action(),
                          ],
                        ],
                      ),
                    ),
                  if (terminal)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 52,
                      child: caption(s.captions[index - s.headings.length - 1]),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WebClosingSections extends StatelessWidget {
  const WebClosingSections({
    super.key,
    required this.story,
    required this.faq,
    required this.faqKey,
    required this.korean,
    required this.start,
    required this.how,
    required this.questions,
    required this.open,
    required this.contact,
    required this.changeMarket,
  });
  final LandingStory story;
  final List<(String, String)> faq;
  final GlobalKey faqKey;
  final bool korean;
  final VoidCallback start, how, questions, contact, changeMarket;
  final ValueChanged<String> open;
  @override
  Widget build(BuildContext context) {
    final white = ivory;
    Widget title(String s) => Text(
      s,
      style: const TextStyle(
        fontSize: 36,
        fontWeight: FontWeight.w300,
        height: 1.05,
        color: ivory,
        letterSpacing: -1.4,
      ),
    );
    Widget cards(
      String heading,
      List<(String, String)> items, {
      String? intro,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title(heading),
        if (intro != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              intro,
              style: const TextStyle(color: ivory70, fontSize: 17, height: 1.5),
            ),
          ),
        const SizedBox(height: 28),
        for (final (i, item) in items.indexed)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: ivory.withValues(alpha: .045),
              border: Border.all(color: ivory24),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (i + 1).toString().padLeft(2, '0'),
                  style: const TextStyle(color: brass, fontSize: 11),
                ),
                const SizedBox(height: 12),
                Text(
                  item.$1,
                  style: const TextStyle(color: ivory, fontSize: 24),
                ),
                const SizedBox(height: 10),
                Text(
                  item.$2,
                  style: const TextStyle(
                    color: ivory70,
                    fontSize: 16,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    Widget link(String label, VoidCallback action) => TextButton(
      style: TextButton.styleFrom(foregroundColor: white),
      onPressed: action,
      child: Text(label),
    );
    return ColoredBox(
      color: nightPanel,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 72, 16, 68),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  story.eyebrow.toUpperCase(),
                  style: const TextStyle(
                    color: ivory70,
                    fontSize: 11,
                    letterSpacing: 1.3,
                  ),
                ),
                const SizedBox(height: 12),
                cards(story.trustTitle, story.trust),
                if (story.fees.isNotEmpty) ...[
                  const SizedBox(height: 60),
                  cards(story.feesTitle, story.fees, intro: story.feesLead),
                ],
                const SizedBox(height: 56),
                KeyedSubtree(
                  key: faqKey,
                  child: title(korean ? '자주 묻는 질문' : 'Questions'),
                ),
                const SizedBox(height: 22),
                for (final (i, q) in faq.indexed)
                  ExpansionTile(
                    initiallyExpanded: i == 0,
                    textColor: white,
                    collapsedTextColor: white,
                    iconColor: white,
                    collapsedIconColor: white,
                    title: Text(q.$1),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          q.$2,
                          style: const TextStyle(
                            color: ivory70,
                            fontSize: 16,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Stack(
            alignment: Alignment.bottomCenter,
            children: [
              SizedBox(
                height: 620,
                width: double.infinity,
                child: Image.asset(
                  story.closingImage,
                  cacheWidth: 800,
                  fit: BoxFit.cover,
                  semanticLabel: story.closingAlt,
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.center,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, night87],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 65),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title(story.closingTitle),
                    const SizedBox(height: 14),
                    Text(
                      story.closingBody,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: ivory, fontSize: 17),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                        backgroundColor: white,
                        foregroundColor: night,
                      ),
                      onPressed: start,
                      child: Text(story.cta),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 64, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ilovelawyer', style: webSerif(24, white)),
                const SizedBox(height: 14),
                Text(story.disclaimer, style: const TextStyle(color: ivory70)),
                Wrap(
                  children: [
                    link(korean ? '이용 방법' : 'How it works', how),
                    link(korean ? '자주 묻는 질문' : 'FAQ', questions),
                    for (final (label, path) in [
                      (korean ? '이용약관' : 'Terms', '/terms'),
                      (korean ? '개인정보처리방침' : 'Privacy', '/privacy'),
                      (korean ? '환불' : 'Refunds', '/refunds'),
                    ])
                      link(label, () => open(path)),
                    link(supportEmail, contact),
                    link(korean ? '국가 변경' : 'Change market', changeMarket),
                  ],
                ),
                const Divider(),
                Text(
                  story.footerNote,
                  style: const TextStyle(
                    color: ivory60,
                    fontSize: 13,
                    height: 1.55,
                  ),
                ),
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '© ilovelawyer',
                    style: TextStyle(color: ivory70),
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
