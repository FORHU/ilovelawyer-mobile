import 'package:flutter/material.dart';

import 'theme.dart';

/// A two-or-more way switch drawn as one rounded track, such as Email / Phone.
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: b.line),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                inMutuallyExclusiveGroup: true,
                child: InkWell(
                  key: ValueKey('segment-$i'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: enabled && i != selected ? () => onChanged(i) : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == selected ? b.inverse : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        labels[i],
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: i == selected ? b.onInverse : b.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
