import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'thumb_cache.dart';

// A document's card on the canvas (the web's graph-glance.tsx): a preview of the file over a slim
// strip with its name and facts. Images show the picture, text and Word files their opening lines;
// anything else, or a file that won't load, shows its icon. Shown for every document from 150%
// zoom, and for the picked one at any zoom.

/// From this zoom (against the fitted scale) documents show as cards.
const cardZoom = 1.5;

/// A card's size on screen at [cardZoom]; it grows as the graph zooms in further.
const cardSize = Size(150, 160);

/// The preview's height within a card; the strip with the name takes the rest.
const cardPreviewHeight = 112.0;

/// Room between cards in a group, and between groups, on screen at [cardZoom].
const cardGap = 8.0, cardGroupGap = 28.0;

bool cardsShown(double zoom) => zoom >= cardZoom - 1e-9;

/// What a card says about its document.
class CardInfo {
  const CardInfo({
    required this.name,
    required this.facts,
    required this.links,
    required this.icon,
    this.mimeType,
  });
  final String name;

  /// Its type, pages and upload day, for example "PDF · 3 pages · Dec 1, 2026".
  final String facts;

  /// Its link count in words, for example "2 links".
  final String links;
  final IconData icon;
  final String? mimeType;
}

/// How a card stands against the dot being looked at.
enum CardLook { focused, linked, plain, dimmed }

/// Draws a card into [rect]: drawn at [cardSize] and scaled to fit, so it grows with the zoom.
void paintDocumentCard(
  Canvas canvas,
  Rect rect, {
  required CardInfo info,
  required CardThumb? thumb,
  required Color color,
  required Brand brand,
  required TextDirection textDirection,
  CardLook look = CardLook.plain,
}) {
  final scale = rect.width / cardSize.width;
  canvas.save();
  canvas.translate(rect.left, rect.top);
  canvas.scale(scale);
  if (look == CardLook.dimmed) {
    canvas.saveLayer(
      Offset.zero & cardSize,
      Paint()..color = const Color(0x73000000),
    );
  }
  final outline = RRect.fromRectAndRadius(
    Offset.zero & cardSize,
    const Radius.circular(12),
  );
  canvas.drawShadow(Path()..addRRect(outline), Colors.black, 6, false);
  canvas.drawRRect(outline, Paint()..color = brand.panel);
  canvas.save();
  canvas.clipRRect(outline);

  // The preview.
  final preview = Rect.fromLTWH(0, 0, cardSize.width, cardPreviewHeight);
  canvas.drawRect(preview, Paint()..color = Colors.white);
  switch (thumb) {
    case PictureThumb(:final image):
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        preview,
        Paint()..filterQuality = FilterQuality.medium,
      );
    case TextThumb(:final text):
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            fontSize: 6.5,
            height: 1.3,
            color: Color(0xFF262626),
          ),
        ),
        textDirection: textDirection,
        maxLines: 11,
        ellipsis: '…',
      )..layout(maxWidth: cardSize.width - 14);
      painter.paint(canvas, const Offset(7, 6));
    case NoThumb() || null:
      canvas.drawRect(preview, Paint()..color = brand.raised);
      final badge = RRect.fromRectAndRadius(
        Rect.fromCenter(center: preview.center, width: 44, height: 44),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        badge,
        Paint()..color = color.withValues(alpha: thumb == null ? 0.55 : 1),
      );
      _icon(canvas, info.icon, badge.center, 22, Colors.white, textDirection);
  }
  canvas.drawLine(
    const Offset(0, cardPreviewHeight),
    Offset(cardSize.width, cardPreviewHeight),
    Paint()..color = brand.line,
  );

  // The strip: icon, name, facts.
  final strip = Rect.fromLTWH(
    0,
    cardPreviewHeight,
    cardSize.width,
    cardSize.height - cardPreviewHeight,
  );
  final chip = RRect.fromRectAndRadius(
    Rect.fromLTWH(8, strip.center.dy - 12, 24, 24),
    const Radius.circular(7),
  );
  canvas.drawRRect(chip, Paint()..color = color);
  _icon(canvas, info.icon, chip.center, 13, Colors.white, textDirection);
  final textLeft = 38.0, textWidth = cardSize.width - textLeft - 8;
  final name = _line(
    info.name,
    TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: brand.text),
    textWidth,
    textDirection,
  );
  final facts = _line(
    [info.facts, info.links].where((s) => s.isNotEmpty).join(' · '),
    TextStyle(fontSize: 9, color: brand.muted),
    textWidth,
    textDirection,
  );
  final top = strip.center.dy - (name.height + facts.height + 2) / 2;
  name.paint(canvas, Offset(textLeft, top));
  facts.paint(canvas, Offset(textLeft, top + name.height + 2));
  canvas.restore();

  // The ring: gold round the card in focus, fainter round its neighbours.
  final ring = switch (look) {
    CardLook.focused => (needColor, 2.0),
    CardLook.linked => (needColor.withValues(alpha: 0.55), 1.5),
    _ => (brand.line, 1.0),
  };
  canvas.drawRRect(
    outline,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring.$2
      ..color = ring.$1,
  );
  if (look == CardLook.dimmed) canvas.restore();
  canvas.restore();
}

TextPainter _line(
  String text,
  TextStyle style,
  double width,
  TextDirection direction,
) => TextPainter(
  text: TextSpan(text: text, style: style),
  textDirection: direction,
  maxLines: 1,
  ellipsis: '…',
)..layout(maxWidth: width);

void _icon(
  Canvas canvas,
  IconData icon,
  Offset centre,
  double size,
  Color color,
  TextDirection direction,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
        height: 1,
      ),
    ),
    textDirection: direction,
  )..layout();
  painter.paint(canvas, centre - Offset(painter.width / 2, painter.height / 2));
}
