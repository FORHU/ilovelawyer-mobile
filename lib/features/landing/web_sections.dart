import '../../design_system/theme.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import 'client_handoff.dart';
import 'web_content.dart';

const webPaper = paper;
const webInk = ink;
const webMuted = muted;
TextStyle webSerif(double size, [Color color = webInk]) => TextStyle(
  fontFamily: 'LibreCaslonText',
  fontFamilyFallback: const ['Pretendard'],
  fontSize: size,
  letterSpacing: -size * .04,
  height: 1.05,
  color: color,
);

class WebGuideSection extends StatelessWidget {
  const WebGuideSection(this.guide, {super.key, required this.foreground});
  final WebGuide guide;
  final Color foreground;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(guide.heading, style: webSerif(31, foreground)),
      const SizedBox(height: 30),
      for (final item in guide.items) ...[
        Divider(color: foreground.withValues(alpha: .16)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            item.$1,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 17,
              color: foreground,
            ),
          ),
        ),
        Text(
          item.$2,
          style: TextStyle(
            color: foreground.withValues(alpha: .8),
            fontSize: 15,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 20),
      ],
    ],
  );
}

class WebStartPage extends StatelessWidget {
  const WebStartPage({
    super.key,
    required this.market,
    required this.signUp,
    required this.signIn,
  });
  final Market market;
  final VoidCallback signUp, signIn;
  @override
  Widget build(BuildContext context) {
    final ko = market == Market.kr;
    final rows = ko
        ? [
            ('말하기', '말하거나 쓰고, 몇 가지 질문에 답해 주세요'),
            ('증거 더하기', '사진, 파일, 음성 메모, 이메일'),
            ('변호사 찾기', '사건이 검토할 준비가 된 상태로 전달됩니다'),
          ]
        : [
            ('Tell us', 'Talk or type, then answer a few questions'),
            ('Add proof', 'Photos, files, voice memos and emails'),
            // Lawyer requests aren't open on the PH site yet: a brief to take to one instead.
            market == Market.ph
                ? (
                    'Prepare your brief',
                    'Download the facts you want to discuss with a lawyer',
                  )
                : ('Get a lawyer', 'Your case arrives ready to review'),
          ];
    final b = Brand.of(context);
    return Scaffold(
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: b.canvas,
          border: Border(top: BorderSide(color: b.line)),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      key: const Key('web-register'),
                      style: FilledButton.styleFrom(
                        backgroundColor: b.inverse,
                        foregroundColor: b.onInverse,
                        minimumSize: const Size(0, 54),
                      ),
                      onPressed: signUp,
                      child: Text(ko ? '시작하기' : 'Get started'),
                    ),
                    TextButton(
                      onPressed: signIn,
                      style: TextButton.styleFrom(foregroundColor: b.text),
                      child: Text(
                        ko ? '이미 계정이 있어요' : 'I already have an account',
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ko
                          ? 'AI 안내이며 법률 자문이 아닙니다.'
                          : 'AI guidance, not legal advice.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: b.faint),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 36),
              children: [
                Row(
                  children: [
                    RoundBack(
                      onPressed: () => Navigator.maybePop(context),
                      tooltip: ko ? '뒤로' : 'Back',
                    ),
                    const SizedBox(width: 12),
                    const Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: BrandLockup(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                FolderCover(
                  ko
                      ? '있었던 일을 말씀해 주세요.\n서류 작업은 저희가 할게요.'
                      : 'Tell us what happened.\nWe’ll do the paperwork.',
                  contextLabel: ko ? '쉬워진 법률 도움' : 'Legal help, made simple',
                ),
                const SizedBox(height: 10),
                Text(
                  ko
                      ? '양식도, 어려운 법률 용어도 없어요. 말하거나 쓰고, 갖고 계신 증거를 보여 주세요.'
                      : 'No forms and no legal words. Talk or type, and show us any proof you have.',
                  style: TextStyle(fontSize: 15, height: 1.55, color: b.muted),
                ),
                const SizedBox(height: 26),
                for (final (i, row) in rows.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 21,
                          backgroundColor: b.accent.withValues(alpha: .14),
                          child: Icon(
                            [
                              Icons.mic_none,
                              Icons.camera_alt_outlined,
                              Icons.verified_user_outlined,
                            ][i],
                            color: b.accent,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.$1,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                row.$2,
                                style: TextStyle(fontSize: 14, color: b.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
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
