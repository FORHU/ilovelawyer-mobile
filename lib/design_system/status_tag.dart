import 'package:flutter/material.dart';

import 'theme.dart';

/// How a [StatusTag] reads: done, needs attention, a problem, or plain.
enum TagTone { ok, warn, danger, neutral }

/// The design's small pill label, such as "Matched", "Needs a look" or "Draft".
class StatusTag extends StatelessWidget {
  const StatusTag(this.label, {super.key, this.tone = TagTone.neutral});
  final String label;
  final TagTone tone;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final (background, foreground) = switch (tone) {
      TagTone.ok => (b.successSoft, b.successInk),
      TagTone.warn => (b.noticeSoft, b.notice),
      TagTone.danger => (b.dangerSoft, b.danger),
      TagTone.neutral => (b.sunk, b.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          height: 1.3,
          letterSpacing: .2,
        ),
      ),
    );
  }
}
