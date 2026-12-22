import 'dart:math' as math;

import 'package:flutter/material.dart';

/// On tablets and wide windows, keeps a reading screen to a comfortable column
/// in the middle instead of stretching edge to edge (Talk & Snap design screens 58-61).
/// On phones the screen keeps its full width, as before.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child, this.maxWidth = 680});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        key: const Key('readable-width'),
        width: box.hasBoundedWidth
            ? math.min(maxWidth, box.maxWidth)
            : maxWidth,
        child: child,
      ),
    ),
  );
}
