import 'dart:async';
import 'package:flutter/material.dart';
import '../../design_system/orb.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';

// What the story step and the Questions step share, as the web client has them
// (ilovelawyer-client src/lib/cases/story.ts and questions.ts).

const storyMinLength = 20, storyMaxLength = 8000, storyFixMaxLength = 1500;

/// After this long, the client may carry on while the reading finishes in the background.
const readingPatience = Duration(seconds: 45);

/// How often to look while the story is being read.
const readingPoll = Duration(milliseconds: 1500);

/// The facts pop in one after another, this far apart; one takes [factPop] to pop in, and the
/// last stays [factLinger] before the screen moves on.
const factStep = 380, factPop = 300, factLinger = 700;

/// How many of [count] facts are showing [elapsed] ms after they arrived.
int factsShown(int count, int elapsed) =>
    count <= 0 || elapsed < 0 ? 0 : (elapsed ~/ factStep + 1).clamp(0, count);

/// How long after they arrive the facts are still popping in.
int factsRevealMs(int count) =>
    count > 0 ? (count - 1) * factStep + factPop + factLinger : 0;

/// A story line's text in pieces, the **marked** ones bold. A `**` left without its pair is kept
/// as written.
List<(String, bool)> storySegments(String text) {
  final parts = text.split('**');
  if (parts.length.isEven) return [(text, false)];
  return [
    for (final (i, part) in parts.indexed)
      if (part.isNotEmpty) (part, i.isOdd),
  ];
}

/// The API answers these while the questions can't be shown yet: worth waiting and asking again.
bool isStillPreparing(Object error) =>
    error is ApiException &&
    (error.code == 'INTAKE_RUNNING' || error.code == 'QUESTIONS_PREPARING');

/// Codes that mean the screen is behind the saved questions (another device, a double tap).
bool isBehind(Object error) =>
    error is ApiException &&
    const {
      'QUESTION_NOT_CURRENT',
      'QUESTIONS_DONE',
      'QUESTIONS_NOT_STARTED',
    }.contains(error.code);

/// Starts the questions (the API writes the list once) or picks them up where they were left.
/// "Not yet" (the story still being read, the list still being written) is asked again every two
/// seconds, up to 45 times; [onPreparing] hears which. Anything else is tried once more, unless the
/// API refused it.
Future<Json> startQuestions(
  CaseRequest request,
  String caseId, {
  void Function(String preparing)? onPreparing,
  bool Function()? alive,
}) async {
  final path = '/client/cases/${Uri.encodeComponent(caseId)}/questions';
  var waits = 0, retries = 0;
  while (true) {
    try {
      return await request('POST', path, body: {'mode': 'conversation'})
          as Json;
    } catch (e) {
      if (alive != null && !alive()) rethrow;
      if (isStillPreparing(e) && waits < 45) {
        waits++;
        onPreparing?.call(
          (e as ApiException).code == 'INTAKE_RUNNING' ? 'reading' : 'writing',
        );
        await Future<void>.delayed(const Duration(seconds: 2));
      } else if (!isStillPreparing(e) &&
          retries < 1 &&
          !(e is ApiException && e.statusCode < 500)) {
        retries++;
        await Future<void>.delayed(const Duration(seconds: 1));
      } else {
        rethrow;
      }
      if (alive != null && !alive()) rethrow;
    }
  }
}

/// "Your story" over a screen's title and what it says next, as the web's OnboardingHeading.
class StoryHeading extends StatelessWidget {
  const StoryHeading({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
  });
  final String eyebrow, title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Eyebrow(eyebrow),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: Text(title, style: display(30).copyWith(color: b.text)),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 14.5, height: 1.5, color: b.muted),
          ),
        ],
      ],
    );
  }
}

/// A spinner and what's being waited for: the sign that the AI is working.
class WorkingStatus extends StatelessWidget {
  const WorkingStatus(this.label, {super.key, this.orb = false});
  final String label;

  /// The 16 px orb in place of the spinner, where the AI is reading the client's words.
  final bool orb;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          if (orb)
            const ExcludeSemantics(child: Orb(size: 16))
          else
            SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: b.accent,
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14.5, color: b.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Three dots that rise in turn: the AI is writing its reply.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, required this.label});
  final String label;
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Semantics(
      liveRegion: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: controller,
          builder: (_, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Builder(
                  builder: (_) {
                    final phase = (controller.value - i * .18) % 1;
                    final double lift = phase < .4
                        ? (phase < .2 ? phase : .4 - phase)
                        : 0.0;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      width: 7,
                      height: 7,
                      transform: Matrix4.translationValues(0, -lift * 20, 0),
                      decoration: BoxDecoration(
                        color: b.muted.withValues(alpha: .45 + lift * 2),
                        shape: BoxShape.circle,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
