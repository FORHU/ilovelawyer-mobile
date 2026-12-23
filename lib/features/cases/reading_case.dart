import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design_system/orb.dart';
import '../../design_system/theme.dart';
import '../documents/staged_proof.dart';

/// After a case's first upload: the large orb taking in the story, the answers and each kind of
/// proof (icons flying into it), a line counting what it reads, then [onDone] after about 4 s.
/// Skip goes on at once. Reduced motion shows it still and still moves on.
class ReadingCase extends StatefulWidget {
  const ReadingCase({
    super.key,
    required this.kinds,
    required this.items,
    required this.onDone,
    required this.korean,
  });

  /// The kinds of proof uploaded, each flying in once.
  final Set<ProofKind> kinds;

  /// How many items were uploaded, for the counting line.
  final int items;
  final VoidCallback onDone;
  final bool korean;

  static const length = Duration(milliseconds: 4200);

  @override
  State<ReadingCase> createState() => _ReadingCaseState();
}

class _ReadingCaseState extends State<ReadingCase>
    with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(
    vsync: this,
    duration: ReadingCase.length,
  );
  Timer? leave;
  bool done = false;

  String t(String en, String ko) => widget.korean ? ko : en;

  List<IconData> get icons => [
    Icons.record_voice_over_outlined,
    Icons.question_answer_outlined,
    for (final kind in ProofKind.values)
      if (widget.kinds.contains(kind))
        switch (kind) {
          ProofKind.photo => Icons.image_outlined,
          ProofKind.video => Icons.videocam_outlined,
          ProofKind.audio => Icons.graphic_eq,
          ProofKind.email => Icons.email_outlined,
          ProofKind.document => Icons.description_outlined,
        },
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (clock.isAnimating || leave != null) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      clock.value = 1;
    } else {
      clock.forward();
    }
    leave = Timer(ReadingCase.length, finish);
  }

  void finish() {
    if (done || !mounted) return;
    done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    leave?.cancel();
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Scaffold(
      key: const ValueKey('reading-case'),
      backgroundColor: b.paper,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const ValueKey('reading-skip'),
                onPressed: finish,
                child: Text(t('Skip', '건너뛰기')),
              ),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: clock,
                builder: (context, _) {
                  final v = clock.value;
                  final list = icons;
                  return LayoutBuilder(
                    builder: (context, box) {
                      final centre = Offset(
                        box.maxWidth / 2,
                        box.maxHeight / 2 - 30,
                      );
                      final reach = math.min(box.maxWidth, box.maxHeight) * .42;
                      return Stack(
                        children: [
                          Positioned(
                            left: centre.dx - 90,
                            top: centre.dy - 90,
                            child: const Orb(size: 180),
                          ),
                          for (final (i, icon) in list.indexed)
                            () {
                              // Each icon starts on a ring and flies into the orb in turn.
                              final start = i / (list.length + 1) * .7;
                              final p = ((v - start) / .3).clamp(0.0, 1.0);
                              final angle =
                                  -math.pi / 2 + i * 2 * math.pi / list.length;
                              final distance =
                                  reach * (1 - Curves.easeIn.transform(p));
                              final at =
                                  centre +
                                  Offset(math.cos(angle), math.sin(angle)) *
                                      distance;
                              return Positioned(
                                left: at.dx - 20,
                                top: at.dy - 20,
                                child: Opacity(
                                  opacity: v == 1 ? 0 : (1 - p * p),
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: b.canvas,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: b.line),
                                    ),
                                    child: Icon(
                                      icon,
                                      size: 20,
                                      color: b.accent,
                                    ),
                                  ),
                                ),
                              );
                            }(),
                          Positioned(
                            left: 24,
                            right: 24,
                            top: centre.dy + 120,
                            child: Column(
                              children: [
                                Text(
                                  t('Reading your case', '사건 자료를 읽는 중'),
                                  textAlign: TextAlign.center,
                                  style: display(24).copyWith(color: b.text),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  () {
                                    final n = (widget.items * v).ceil().clamp(
                                      widget.items == 0 ? 0 : 1,
                                      widget.items,
                                    );
                                    return t(
                                      'Your story, your answers and $n of ${widget.items} ${widget.items == 1 ? 'item' : 'items'}',
                                      '이야기, 답변, 자료 ${widget.items}개 중 $n개',
                                    );
                                  }(),
                                  key: const ValueKey('reading-count'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    color: b.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
