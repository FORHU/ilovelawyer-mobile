import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'graph_labels.dart';

// What the marks mean, as the web client's graph-legend.tsx. On the case map it lists all the design's
// statuses, and "Nothing to do" when the map shows it; else only the statuses shown. On a phone it
// folds behind an info button.

/// The marks the legend explains, in order.
List<String> legendEntries(Set<String> statuses, {required bool onMap}) => onMap
    ? [
        'need',
        'new',
        'seen',
        'pack',
        'missing',
        if (statuses.contains('none')) 'none',
      ]
    : [
        for (final s in const ['need', 'new', 'seen', 'missing'])
          if (statuses.contains(s)) s,
      ];

String legendLabel(BuildContext context, String status) => switch (status) {
  'pack' => words(context, 'In reply pack', '답장 묶음에 담김', 'Nasa reply pack'),
  'missing' => words(
    context,
    'Suggested, still missing',
    '추천됨, 아직 없음',
    'Iminungkahi, kulang pa',
  ),
  'new' => words(context, 'New', '새 항목', 'Bago'),
  _ => statusLabel(context, status),
};

/// One mark as the canvas draws it.
class LegendMark extends StatelessWidget {
  const LegendMark(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(14),
    painter: _MarkPainter(status, Brand.of(context)),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.status, this.brand);
  final String status;
  final Brand brand;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fill = Paint();
    switch (status) {
      case 'need':
        canvas.drawCircle(
          c,
          6,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = needColor.withValues(alpha: 0.6),
        );
        canvas.drawCircle(c, 3, fill..color = needColor);
      case 'missing':
        drawDashedCircle(canvas, c, 5, brand.muted);
      default:
        canvas.drawCircle(
          c,
          4,
          fill
            ..color = switch (status) {
              'new' => brand.text,
              'seen' => seenColor,
              'pack' => packColor,
              _ => brand.faint,
            },
        );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.status != status || old.brand != brand;
}

/// A dashed ring, as a missing item is drawn.
void drawDashedCircle(Canvas canvas, Offset centre, double r, Color color) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = color;
  const dashes = 10;
  const sweep = math.pi * 2 / dashes;
  for (var i = 0; i < dashes; i++) {
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: r),
      i * sweep,
      sweep * 0.55,
      false,
      paint,
    );
  }
}

class GraphLegend extends StatelessWidget {
  const GraphLegend({
    super.key,
    required this.statuses,
    this.onMap = false,
    this.folded = true,
  });
  final Set<String> statuses;
  final bool onMap;

  /// Behind an info button (a phone); a row of entries when false.
  final bool folded;

  List<Widget> _entries(BuildContext context) {
    final b = Brand.of(context);
    final style = TextStyle(fontSize: 12, color: b.muted);
    return [
      for (final s in legendEntries(statuses, onMap: onMap))
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LegendMark(s),
            const SizedBox(width: 6),
            Flexible(child: Text(legendLabel(context, s), style: style)),
          ],
        ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.scatter_plot_outlined, size: 14, color: b.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              words(
                context,
                "Small dots are a document's pages",
                '작은 점은 문서의 페이지입니다',
                'Ang maliliit na tuldok ay mga pahina ng dokumento',
              ),
              style: style,
            ),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (!folded) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: b.panel.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Wrap(spacing: 14, runSpacing: 4, children: _entries(context)),
      );
    }
    final tip = words(
      context,
      'What the marks mean',
      '표시의 의미',
      'Ano ang ibig sabihin ng mga marka',
    );
    return IconButton.filledTonal(
      key: const Key('graph-legend'),
      tooltip: tip,
      icon: const Icon(Icons.info_outline, size: 18),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => GraphLanguage(
          filipino: GraphLanguage.filipinoOf(context),
          child: Builder(
            builder: (context) => SafeArea(
              child: Padding(
                key: const Key('graph-legend-sheet'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tip,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final e in _entries(context))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: e,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
