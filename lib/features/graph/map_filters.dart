import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'case_map.dart';
import 'graph_canvas.dart';
import 'graph_labels.dart';

/// Zoom out, zoom in and the whole case, as the prototype's map bar: for a client who can't or
/// doesn't pinch. Each step is the prototype's 1.8 times.
class MapZoomBar extends StatelessWidget {
  const MapZoomBar({super.key, required this.viewport});
  final GraphViewport viewport;

  static const step = 1.8;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    Widget button(Key key, IconData icon, String tip, VoidCallback onTap) =>
        IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, size: 20, color: b.text),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          const Key('map-zoom-out'),
          Icons.remove,
          words(context, 'Zoom out', '축소', 'Mag-zoom out'),
          () => viewport.zoomStep(1 / step),
        ),
        button(
          const Key('map-zoom-in'),
          Icons.add,
          words(context, 'Zoom in', '확대', 'Mag-zoom in'),
          () => viewport.zoomStep(step),
        ),
        button(
          const Key('map-zoom-whole'),
          Icons.fit_screen_outlined,
          words(
            context,
            'Show the whole case',
            '사건 전체 보기',
            'Ipakita ang buong kaso',
          ),
          viewport.fitWhole,
        ),
      ],
    );
  }
}

// Needs you and Today, as the web client's map-filters.tsx: each sets back what it leaves out. Both on,
// an item stays only if it passes both.

class MapFilterToggles extends StatelessWidget {
  const MapFilterToggles({
    super.key,
    required this.filters,
    required this.onChanged,
  });
  final MapFilters filters;
  final ValueChanged<MapFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    FilterChip chip(
      Key key,
      String text,
      String tooltip,
      bool on,
      ValueChanged<bool> changed, {
      Widget? avatar,
    }) => FilterChip(
      key: key,
      label: Text(text),
      tooltip: tooltip,
      avatar: avatar,
      selected: on,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: b.text,
      labelStyle: TextStyle(color: on ? b.canvas : b.text, fontSize: 13),
      onSelected: changed,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip(
          const Key('map-filter-needs-you'),
          words(context, 'Needs you', '확인 필요', 'Kailangan ka'),
          words(
            context,
            'Show only what needs you',
            '확인이 필요한 항목만 보기',
            'Ipakita lang ang kailangan sa iyo',
          ),
          filters.needsYou,
          (on) => onChanged(filters.copyWith(needsYou: on)),
          avatar: const CircleAvatar(radius: 4, backgroundColor: needColor),
        ),
        const SizedBox(width: 6),
        chip(
          const Key('map-filter-today'),
          words(context, 'Today', '오늘', 'Ngayon'),
          words(
            context,
            "Show only what's dated this week",
            '이번 주 날짜의 항목만 보기',
            'Ipakita lang ang may petsa ngayong linggo',
          ),
          filters.today,
          (on) => onChanged(filters.copyWith(today: on)),
        ),
      ],
    );
  }
}
