import 'dart:async';
import 'package:flutter/material.dart';
import '../../design_system/theme.dart';

/// A rolling input-level history. Only microphone samples advance the bars.
class VoiceLevelIndicator extends StatefulWidget {
  const VoiceLevelIndicator({
    super.key,
    required this.levels,
    required this.korean,
  });
  final Stream<double> levels;
  final bool korean;

  @override
  State<VoiceLevelIndicator> createState() => _VoiceLevelIndicatorState();
}

class _VoiceLevelIndicatorState extends State<VoiceLevelIndicator> {
  final history = List<double>.filled(21, 0);
  late final StreamSubscription<double> subscription;

  @override
  void initState() {
    super.initState();
    subscription = widget.levels.listen((level) {
      setState(() {
        history.setRange(0, history.length - 1, history, 1);
        history.last = level;
      });
    });
  }

  @override
  void dispose() {
    unawaited(subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A short peak hold keeps the status steady between syllables.
    final hasSound = history.skip(15).any((level) => level >= 0.20);
    final status = widget.korean
        ? (hasSound ? '소리 감지됨' : '소리 기다리는 중')
        : (hasSound ? 'Sound detected' : 'Listening for sound');
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final b = Brand.of(context);
    return Column(
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: 84,
            child: Center(
              child: Container(
                width: reducedMotion ? 74 : 70 + 14 * history.last,
                height: reducedMotion ? 74 : 70 + 14 * history.last,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: b.accent.withValues(alpha: .14),
                ),
                child: Container(
                  width: 60,
                  height: 60,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: b.accent,
                  ),
                  child: Icon(
                    Icons.mic_none_rounded,
                    size: 30,
                    color: b.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
        ExcludeSemantics(
          child: SizedBox(
            height: 32,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final level in history)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.25),
                    width: 3,
                    height: reducedMotion ? 3 : 3 + level * 26,
                    decoration: BoxDecoration(
                      color: b.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Text(
          status,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: b.muted,
          ),
        ),
      ],
    );
  }
}
