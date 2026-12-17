import 'package:flutter/painting.dart';

// The graph's group colours, the web client's "classic" set (lib/documents/graph-colors.ts), so a
// group has the same colour on the phone as on the web. A group takes the colour at its place; the
// eleventh group starts the set again. No group draws grey.

const graphPalette = [
  Color(0xff4e79a7),
  Color(0xffe8853b),
  Color(0xff59a14f),
  Color(0xffd65a5c),
  Color(0xff5fa8a3),
  Color(0xffa173a0),
  Color(0xffc9a227),
  Color(0xff9c755f),
  Color(0xffd37295),
  Color(0xff7f8fa6),
];

/// A group's colour by its place; null for no group, which the canvas draws in [neutral].
Color? groupColor(int index, [List<Color> palette = graphPalette]) =>
    index < 0 || palette.isEmpty ? null : palette[index % palette.length];
