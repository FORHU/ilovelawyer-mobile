import 'dart:async';
import 'package:flutter/material.dart';
import '../../design_system/theme.dart';
import 'client_shell.dart';

/// The chat's message box while recording: "Listening · Up to 3 min", a waveform that follows the
/// microphone, and a stop button. While the words are being worked out ([transcribing]) the stop
/// button gives way to a spinner. Holds still when the phone asks for reduced motion.
class ListeningBar extends StatefulWidget {
  const ListeningBar({
    super.key,
    required this.levels,
    required this.onStop,
    this.transcribing = false,
  });

  /// Input levels from 0 to 1, as VoiceRecorder.inputLevels gives them.
  final Stream<double> levels;
  final VoidCallback onStop;
  final bool transcribing;

  @override
  State<ListeningBar> createState() => _ListeningBarState();
}

class _ListeningBarState extends State<ListeningBar>
    with SingleTickerProviderStateMixin {
  /// The design's resting shape, so the bars read as a waveform even before any sound.
  static const shape = [
    10, 16, 26, 34, 22, 14, 10, 20, 30, 34, 28, 16, //
    12, 8, 14, 24, 32, 26, 16, 10, 12, 22, 14, 8,
  ];
  final history = List<double>.filled(shape.length, 0);
  late final StreamSubscription<double> subscription;
  late final ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    subscription = widget.levels.listen((level) {
      if (!mounted) return;
      setState(() {
        history.setRange(0, history.length - 1, history, 1);
        history.last = level.clamp(0, 1).toDouble();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      ring.stop();
    } else if (!ring.isAnimating) {
      ring.repeat();
    }
  }

  @override
  void dispose() {
    unawaited(subscription.cancel());
    ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: b.accent.withValues(alpha: .45)),
      ),
      child: Row(
        children: [
          Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.transcribing
                      ? label(context, 'Transcribing', '변환 중')
                      : label(context, 'Listening', '듣는 중'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: b.accent,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  widget.transcribing
                      ? label(context, 'Sends when ready', '준비되면 전송')
                      : label(context, 'Up to 3 min', '최대 3분'),
                  style: TextStyle(fontSize: 11, color: b.faint),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ExcludeSemantics(
              child: SizedBox(
                height: 34,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < shape.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: AnimatedContainer(
                          duration: still
                              ? Duration.zero
                              : const Duration(milliseconds: 120),
                          width: 3,
                          // Quiet: a low copy of the shape. Speaking: up to its full height.
                          height: widget.transcribing
                              ? shape[i] * .25
                              : shape[i] * (.25 + .75 * history[i]),
                          decoration: BoxDecoration(
                            color: b.accent.withValues(
                              alpha: widget.transcribing ? .45 : 1,
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: 44,
            child: widget.transcribing
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: b.accent,
                    ),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      if (!still)
                        AnimatedBuilder(
                          animation: ring,
                          builder: (context, _) => Transform.scale(
                            scale:
                                1 + .9 * Curves.easeOut.transform(ring.value),
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: b.accent.withValues(
                                    alpha: .55 * (1 - ring.value),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      IconButton.filled(
                        key: const Key('chat-mic-stop'),
                        onPressed: widget.onStop,
                        tooltip: label(context, 'Stop recording', '녹음 중지'),
                        style: IconButton.styleFrom(
                          backgroundColor: b.accent,
                          foregroundColor: b.onAccent,
                          minimumSize: const Size(44, 44),
                        ),
                        icon: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: b.onAccent,
                            borderRadius: BorderRadius.circular(3),
                          ),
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
