import 'package:flutter/material.dart';

import '../../design_system/theme.dart';

/// KR sign-up's agreement page, as Korean services ask: "agree to all" on top, then each
/// required item. The Terms tick only once read to the end; the Privacy Policy can be read and
/// then ticked; the 18+ line is ticked by the client. Pops true once every item is agreed.
///
/// The API stores only that the Terms were accepted and the client is an adult, so there is no
/// optional (marketing) item: nothing would keep the answer.
class KrTermsPage extends StatefulWidget {
  const KrTermsPage({
    super.key,
    required this.readTerms,
    required this.readPrivacy,
  });

  /// The Terms, to be read to the end; true when agreed there.
  final Future<bool> Function() readTerms;
  final Future<void> Function() readPrivacy;

  @override
  State<KrTermsPage> createState() => _KrTermsPageState();
}

class _KrTermsPageState extends State<KrTermsPage> {
  bool terms = false, privacy = false, adult = false, termsRead = false;

  bool get all => terms && privacy && adult;

  Future<void> readTerms() async {
    final agreed = await widget.readTerms();
    if (agreed && mounted) setState(() => termsRead = terms = true);
  }

  /// "Agree to all": the Terms still have to be read first, so it opens them when they aren't.
  Future<void> toggleAll() async {
    if (all) {
      setState(() => terms = privacy = adult = false);
      return;
    }
    if (!termsRead) await readTerms();
    if (!mounted || !termsRead) return;
    setState(() => terms = privacy = adult = true);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Scaffold(
      key: const Key('kr-terms-page'),
      backgroundColor: b.paper,
      appBar: AppBar(backgroundColor: b.paper, title: const Text('약관 동의')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: [
            Text(
              '서비스 이용을 위해 아래 약관에 동의해 주세요.',
              style: TextStyle(fontSize: 15, height: 1.5, color: b.muted),
            ),
            const SizedBox(height: 18),
            Material(
              color: b.canvas,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: const Key('kr-terms-all'),
                borderRadius: BorderRadius.circular(16),
                onTap: toggleAll,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: all ? b.successInk : b.line),
                  ),
                  child: Row(
                    children: [
                      _Tick(on: all, big: true),
                      const SizedBox(width: 12),
                      Text(
                        '전체 동의',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: b.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _Item(
              key: const Key('kr-terms-tos'),
              on: terms,
              label: '[필수] 이용약관 동의',
              hint: termsRead ? null : '끝까지 읽으면 동의할 수 있어요.',
              onTap: () =>
                  termsRead ? setState(() => terms = !terms) : readTerms(),
              onRead: readTerms,
            ),
            _Item(
              key: const Key('kr-terms-privacy'),
              on: privacy,
              label: '[필수] 개인정보 수집 및 이용 동의',
              onTap: () => setState(() => privacy = !privacy),
              onRead: widget.readPrivacy,
            ),
            _Item(
              key: const Key('kr-terms-adult'),
              on: adult,
              label: '[필수] 만 18세 이상입니다',
              onTap: () => setState(() => adult = !adult),
            ),
            const SizedBox(height: 10),
            Text(
              '사건 자료는 해외에서 저장될 수 있습니다.',
              style: TextStyle(fontSize: 13, color: b.muted),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            key: const Key('kr-terms-agree'),
            onPressed: all ? () => Navigator.of(context).pop(true) : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            child: const Text('동의하고 계속하기'),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.on,
    required this.label,
    required this.onTap,
    this.hint,
    this.onRead,
  });
  final bool on;
  final String label;
  final String? hint;
  final VoidCallback onTap;
  final Future<void> Function()? onRead;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Row(
          children: [
            _Tick(on: on),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 15, color: b.text)),
                  if (hint != null)
                    Text(
                      hint!,
                      style: TextStyle(fontSize: 12.5, color: b.muted),
                    ),
                ],
              ),
            ),
            if (onRead != null)
              TextButton(onPressed: onRead, child: const Text('보기')),
          ],
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.on, this.big = false});
  final bool on, big;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final size = big ? 26.0 : 22.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? b.successInk : Colors.transparent,
        border: Border.all(color: on ? b.successInk : b.inputLine, width: 1.5),
      ),
      child: Icon(
        Icons.check,
        size: size * .65,
        color: on ? Colors.white : b.inputLine,
      ),
    );
  }
}
