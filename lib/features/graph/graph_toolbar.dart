import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'document_graph.dart';
import 'graph_groups.dart';
import 'graph_labels.dart';
import 'graph_settings.dart';
import 'graph_view.dart';

// The controls over the graph, as the web's graph-toolbar.tsx and group-by.tsx: the Group by menu,
// and the settings sheet its gear opens (filters, names as dots, display and forces).

/// What the graph leaves out and which names it draws as dots. Kept for this visit only, as on the
/// web; the look and the forces are kept on the phone (GraphPrefs).
class GraphFilters {
  const GraphFilters({
    this.hideOrphans = false,
    this.hiddenKinds = const {},
    this.entityTypes = const {},
  });
  final bool hideOrphans;
  final Set<LinkKind> hiddenKinds;
  final Set<String> entityTypes;

  GraphFilters copyWith({
    bool? hideOrphans,
    Set<LinkKind>? hiddenKinds,
    Set<String>? entityTypes,
  }) => GraphFilters(
    hideOrphans: hideOrphans ?? this.hideOrphans,
    hiddenKinds: hiddenKinds ?? this.hiddenKinds,
    entityTypes: entityTypes ?? this.entityTypes,
  );

  GraphViewOptions options(DocumentGraph graph) => GraphViewOptions(
    kinds: {
      for (final k in kindsIn(graph))
        if (!hiddenKinds.contains(k)) k,
    },
    hideOrphans: hideOrphans,
    entityTypes: entityTypes,
  );
}

Set<T> _toggled<T>(Set<T> set, T item) =>
    set.contains(item) ? ({...set}..remove(item)) : {...set, item};

/// The Group by button and its menu. [withMap]: the case map is drawn, so status and source show.
class GroupByButton extends StatelessWidget {
  const GroupByButton({
    super.key,
    required this.mode,
    required this.onChanged,
    this.withMap = false,
  });
  final GroupMode mode;
  final ValueChanged<GroupMode> onChanged;
  final bool withMap;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    PopupMenuItem<GroupMode> item(GroupMode m) => CheckedPopupMenuItem(
      value: m,
      checked: m == mode,
      child: Text(groupModeLabel(context, m)),
    );
    return PopupMenuButton<GroupMode>(
      key: const Key('graph-group-by'),
      tooltip: words(context, 'Group by', '묶어 보기', 'Pangkatin ayon sa'),
      initialValue: mode,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final m in mainGroupModes)
          if (withMap || !mapGroupModes.contains(m)) item(m),
        const PopupMenuDivider(),
        PopupMenuItem<GroupMode>(
          enabled: false,
          height: 32,
          child: Text(
            words(context, 'More', '더 보기', 'Iba pa'),
            style: TextStyle(fontSize: 12, color: b.muted),
          ),
        ),
        for (final m in moreGroupModes) item(m),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.filter_list, size: 18, color: b.muted),
            const SizedBox(width: 4),
            Text(
              groupModeLabel(context, mode),
              style: TextStyle(fontSize: 13, color: b.text),
            ),
            Icon(Icons.arrow_drop_down, size: 18, color: b.muted),
          ],
        ),
      ),
    );
  }
}

/// Opens the graph settings over the page. Changes apply as they're made.
Future<void> showGraphSettings(
  BuildContext context, {
  required DocumentGraph graph,
  required ValueNotifier<GraphFilters> filters,
  required GraphPrefs prefs,
}) {
  final filipino = GraphLanguage.filipinoOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Brand.of(context).canvas,
    builder: (_) => GraphLanguage(
      filipino: filipino,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListenableBuilder(
          listenable: Listenable.merge([filters, prefs]),
          builder: (context, _) => GraphSettingsPanel(
            graph: graph,
            filters: filters.value,
            onFilters: (next) => filters.value = next,
            settings: prefs.settings,
            onSettings: (next) => prefs.settings = next,
            scroll: scroll,
          ),
        ),
      ),
    ),
  );
}

class GraphSettingsPanel extends StatelessWidget {
  const GraphSettingsPanel({
    super.key,
    required this.graph,
    required this.filters,
    required this.onFilters,
    required this.settings,
    required this.onSettings,
    this.scroll,
  });
  final DocumentGraph graph;
  final GraphFilters filters;
  final ValueChanged<GraphFilters> onFilters;
  final GraphSettings settings;
  final ValueChanged<GraphSettings> onSettings;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final kinds = kindsIn(graph);
    final types = entityTypesIn(graph);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: b.muted,
        ),
      ),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Text(text, style: TextStyle(fontSize: 12, color: b.muted)),
    );
    Widget check(String label, bool on, VoidCallback onTap) => CheckboxListTile(
      dense: true,
      value: on,
      title: Text(label, style: TextStyle(color: b.text)),
      controlAffinity: ListTileControlAffinity.leading,
      onChanged: (_) => onTap(),
    );
    Widget slider(String key, String name) => _SettingSlider(
      key: Key('graph-setting-$key'),
      name: name,
      value: settings.toJson()[key]!,
      range: GraphSettings.ranges[key]!,
      onChanged: (v) => onSettings(settings.withValue(key, v)),
    );
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            words(context, 'Graph settings', '관계도 설정', 'Mga setting ng graph'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: b.text,
            ),
          ),
        ),
        heading(words(context, 'Filters', '필터', 'Mga filter')),
        SwitchListTile(
          key: const Key('graph-setting-orphans'),
          dense: true,
          value: !filters.hideOrphans,
          title: Text(
            words(
              context,
              'Documents with no links',
              '연결이 없는 문서',
              'Mga dokumentong walang ugnayan',
            ),
            style: TextStyle(color: b.text),
          ),
          onChanged: (on) => onFilters(filters.copyWith(hideOrphans: !on)),
        ),
        if (kinds.isNotEmpty) ...[
          heading(
            words(context, 'Links to show', '표시할 연결', 'Mga ugnayang ipapakita'),
          ),
          for (final kind in kinds)
            check(
              linkKindLabel(context, kind),
              !filters.hiddenKinds.contains(kind),
              () => onFilters(
                filters.copyWith(
                  hiddenKinds: _toggled(filters.hiddenKinds, kind),
                ),
              ),
            ),
        ],
        heading(
          words(
            context,
            'Names as dots',
            '이름을 점으로 표시',
            'Mga pangalan bilang tuldok',
          ),
        ),
        if (types.isEmpty)
          note(
            words(
              context,
              'No names found in these documents yet.',
              '아직 이 문서들에서 찾은 이름이 없습니다.',
              'Wala pang nakitang pangalan sa mga dokumentong ito.',
            ),
          )
        else
          for (final type in types)
            check(
              entityTypeLabel(context, type),
              filters.entityTypes.contains(type),
              () => onFilters(
                filters.copyWith(
                  entityTypes: _toggled(filters.entityTypes, type),
                ),
              ),
            ),
        note(
          words(
            context,
            'Only names in two or more documents are drawn.',
            '두 개 이상의 문서에 나오는 이름만 표시됩니다.',
            'Ang mga pangalang nasa dalawa o higit pang dokumento lang ang ipinapakita.',
          ),
        ),
        heading(words(context, 'Display', '표시', 'Itsura')),
        slider(
          'nodeSize',
          words(context, 'Node size', '점 크기', 'Laki ng tuldok'),
        ),
        slider(
          'linkThickness',
          words(context, 'Link thickness', '연결선 두께', 'Kapal ng ugnayan'),
        ),
        slider(
          'textFade',
          words(
            context,
            'Names when zoomed out',
            '축소했을 때 이름 표시',
            'Mga pangalan kapag naka-zoom out',
          ),
        ),
        heading(words(context, 'Forces', '힘', 'Mga puwersa')),
        note(
          words(
            context,
            'These shape the graph under Connections.',
            '연결로 묶어 볼 때 관계도 모양을 정합니다.',
            'Hinuhubog nito ang graph kapag Mga ugnayan ang napili.',
          ),
        ),
        slider(
          'centerForce',
          words(context, 'Center force', '중심으로 당기는 힘', 'Hila sa gitna'),
        ),
        slider(
          'repelForce',
          words(context, 'Repel force', '밀어내는 힘', 'Tulak sa isa’t isa'),
        ),
        slider(
          'linkForce',
          words(context, 'Link force', '연결이 당기는 힘', 'Hila ng ugnayan'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: OutlinedButton(
            key: const Key('graph-settings-reset'),
            onPressed: settings == const GraphSettings()
                ? null
                : () => onSettings(const GraphSettings()),
            child: Text(
              words(
                context,
                'Reset to defaults',
                '기본값으로 되돌리기',
                'Ibalik sa default',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SettingSlider extends StatelessWidget {
  const _SettingSlider({
    super.key,
    required this.name,
    required this.value,
    required this.range,
    required this.onChanged,
  });
  final String name;
  final double value;
  final SettingRange range;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(name, style: TextStyle(fontSize: 14, color: b.text)),
          ),
          Expanded(
            flex: 3,
            child: Slider(
              value: value,
              min: range.min,
              max: range.max,
              divisions: range.divisions,
              label: value.toStringAsFixed(2),
              semanticFormatterCallback: (v) => '$name ${v.toStringAsFixed(2)}',
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
