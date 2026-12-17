import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'force_layout.dart';
import 'graph_canvas.dart';
import 'graph_groups.dart';

// The graph's look, forces and grouping, kept on the phone and not per case, as the web keeps them
// in the browser (graph-settings.ts and group-by.tsx). Every value is a slider's position; the
// canvas and the layout turn them into sizes and forces.

class SettingRange {
  const SettingRange(this.min, this.max, this.step);
  final double min, max, step;

  /// [value] kept within the range.
  double clamp(double value) => math.min(max, math.max(min, value));

  /// How many steps the slider has.
  int get divisions => ((max - min) / step).round();
}

class GraphSettings {
  const GraphSettings({
    this.nodeSize = 1,
    this.linkThickness = 1,
    this.textFade = 0.5,
    this.centerForce = 0.3,
    this.repelForce = 0.5,
    this.linkForce = 0.5,
  });

  /// Multiplies every dot's size.
  final double nodeSize;

  /// Multiplies every link's width.
  final double linkThickness;

  /// How far the graph can be zoomed out before names fade: higher shows names sooner.
  final double textFade;

  /// The free layout's pull toward the middle, push between dots and pull along links.
  final double centerForce, repelForce, linkForce;

  static const ranges = {
    'nodeSize': SettingRange(0.4, 2.5, 0.1),
    'linkThickness': SettingRange(0.2, 3, 0.1),
    'textFade': SettingRange(0, 1, 0.05),
    'centerForce': SettingRange(0, 1, 0.05),
    'repelForce': SettingRange(0, 1, 0.05),
    'linkForce': SettingRange(0, 1, 0.05),
  };

  Map<String, double> toJson() => {
    'nodeSize': nodeSize,
    'linkThickness': linkThickness,
    'textFade': textFade,
    'centerForce': centerForce,
    'repelForce': repelForce,
    'linkForce': linkForce,
  };

  /// Stored settings, with anything missing, mistyped or out of range put back to its default.
  factory GraphSettings.parse(String? raw) {
    Map<String, dynamic> stored = const {};
    try {
      final parsed = raw == null ? null : jsonDecode(raw);
      if (parsed is Map<String, dynamic>) stored = parsed;
    } on FormatException {
      // A broken value is the same as none.
    }
    final values = const GraphSettings().toJson();
    for (final key in values.keys) {
      final value = stored[key];
      if (value is num && value.isFinite) {
        values[key] = ranges[key]!.clamp(value.toDouble());
      }
    }
    return GraphSettings.from(values);
  }

  factory GraphSettings.from(Map<String, double> values) => GraphSettings(
    nodeSize: values['nodeSize']!,
    linkThickness: values['linkThickness']!,
    textFade: values['textFade']!,
    centerForce: values['centerForce']!,
    repelForce: values['repelForce']!,
    linkForce: values['linkForce']!,
  );

  /// These settings with [key] set to [value], kept within its range.
  GraphSettings withValue(String key, double value) =>
      GraphSettings.from({...toJson(), key: ranges[key]!.clamp(value)});

  GraphLook get look => GraphLook(
    nodeSize: nodeSize,
    linkThickness: linkThickness,
    textFade: textFade,
  );

  LayoutForces get forces => LayoutForces(
    centerForce: centerForce,
    repelForce: repelForce,
    linkForce: linkForce,
  );

  @override
  bool operator ==(Object other) =>
      other is GraphSettings && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

const graphSettingsKey = 'ilovelawyer.graph-settings.v1';
const graphGroupByKey = 'ilovelawyer.graph-group-by.v2';

/// The graph opens grouped by date, as the web does.
const defaultGroupMode = GroupMode.date;

/// The graph's settings and grouping for every case on this phone. Where the phone's storage
/// can't be reached, they last until the app closes.
class GraphPrefs extends ChangeNotifier {
  GraphPrefs({this.stored = true});

  /// Whether to read and keep the choices in the phone's storage; tests keep them in memory.
  final bool stored;

  GraphSettings _settings = const GraphSettings();
  GroupMode _groupMode = defaultGroupMode;
  Future<void>? _restoring;

  GraphSettings get settings => _settings;
  GroupMode get groupMode => _groupMode;

  /// Reads what this phone kept, once.
  Future<void> restore() => _restoring ??= _restore();

  Future<void> _restore() async {
    if (!stored) return;
    try {
      final store = await SharedPreferences.getInstance();
      _settings = GraphSettings.parse(store.getString(graphSettingsKey));
      final mode = store.getString(graphGroupByKey);
      _groupMode = GroupMode.values.firstWhere(
        (m) => m.name == mode,
        orElse: () => defaultGroupMode,
      );
      notifyListeners();
    } catch (_) {
      // Storage unavailable: the defaults stand.
    }
  }

  set settings(GraphSettings value) {
    if (value == _settings) return;
    _settings = value;
    notifyListeners();
    _keep(
      (store) => store.setString(graphSettingsKey, jsonEncode(value.toJson())),
    );
  }

  set groupMode(GroupMode value) {
    if (value == _groupMode) return;
    _groupMode = value;
    notifyListeners();
    _keep((store) => store.setString(graphGroupByKey, value.name));
  }

  void _keep(Future<bool> Function(SharedPreferences store) write) {
    if (!stored) return;
    SharedPreferences.getInstance().then(write).ignore();
  }
}

/// The phone's graph choices, shared by every case's graph.
final graphPrefs = GraphPrefs();
