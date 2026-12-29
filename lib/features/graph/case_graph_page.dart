import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/orb.dart';
import '../../design_system/theme.dart';
import '../cases/conversation_repository.dart';
import '../documents/add_proof_sheet.dart';
import '../documents/documents_repository.dart';
import '../documents/original_preview.dart';
import 'package:intl/intl.dart';

import 'briefing_player.dart';
import 'card_cluster.dart';
import 'case_map.dart';
import 'case_map_repository.dart';
import 'chat_items.dart';
import 'date_layout.dart';
import 'document_card.dart';
import 'document_graph.dart';
import 'graph_labels.dart';
import 'document_sheet.dart';
import 'force_layout.dart';
import 'graph_canvas.dart';
import 'graph_chat_bar.dart';
import 'graph_groups.dart';
import 'graph_legend.dart';
import 'graph_palette.dart';
import 'graph_list_view.dart';
import 'graph_progress.dart';
import 'graph_repository.dart';
import 'graph_settings.dart';
import 'graph_toolbar.dart';
import 'graph_view.dart';
import 'greeting_header.dart';
import 'map_filters.dart';
import 'map_item_sheet.dart';
import 'reply_pack.dart';
import 'thumb_cache.dart';

// The case's Graph tab, as the web client's app/(app)/cases/[id] Graph tab (case-graph.tsx and
// graph-status.tsx): an opening "Reading your case" orb, then the graph, or the empty, building or
// error state. The app has no socket, so it asks again every [graphProgressPoll] while the graph is
// still being built, and stops when it is done or the screen closes.

/// Lays a graph out; [layoutGraph] in the app, a plain call in tests.
typedef GraphLayout = Future<Float32List> Function(LayoutInput input);

/// Which cases show a Graph tab. As on the web, only GRAPHIFY_DISABLED hides it: a graph that
/// loads, is building or fails keeps the tab, which then draws the case map's own items. Hidden
/// until the first check comes back.
class GraphAvailability extends ChangeNotifier {
  GraphAvailability(this.graphs);
  final GraphRepository graphs;
  final _known = <String, bool>{};
  final _asked = <String>{};

  /// Whether [caseId] has a Graph tab: false until the first check comes back, which this starts.
  bool shows(String caseId) {
    final known = _known[caseId];
    if (known != null) return known;
    if (_asked.add(caseId)) unawaited(_check(caseId));
    return false;
  }

  Future<void> _check(String caseId) async {
    try {
      await graphs.caseGraph(caseId);
      remember(caseId, true);
    } catch (e) {
      remember(caseId, !isGraphDisabled(e));
    }
  }

  /// What the Graph tab itself learned: the graph loaded, or the feature is off.
  void remember(String caseId, bool shown) {
    if (_known[caseId] == shown) return;
    _known[caseId] = shown;
    notifyListeners();
  }
}

class CaseGraphPage extends StatefulWidget {
  const CaseGraphPage({
    super.key,
    required this.caseId,
    required this.graphs,
    required this.documents,
    required this.tenant,
    this.availability,
    this.layout = layoutGraph,
    this.clock,
    this.openOriginal,
    this.filipino = false,
    this.prefs,
    this.maps,
    this.timeZone = deviceTimeZone,
    this.loadName,
    this.onConfirmDate,
    this.thumbStore,
    this.conversations,
    this.confirmConsent,
    this.packStore,
    this.homeTitle,
    this.homeActions = const [],
    this.onHomeTitle,
  });

  /// Shown as Home: the case's name as the title, no back button, and [homeActions] in the
  /// bar. Null on the case's own graph screen.
  final String? homeTitle;
  final List<Widget> homeActions;

  /// On Home with more than one active case: the title opens the case switcher.
  final VoidCallback? onHomeTitle;
  final String caseId;
  final GraphRepository graphs;
  final DocumentsRepository documents;
  final String tenant;
  final GraphAvailability? availability;
  final GraphLayout layout;

  /// Whether the client reads the app in Filipino.
  final bool filipino;

  /// The grouping, look and forces; the phone's own ([graphPrefs]) when null.
  final GraphPrefs? prefs;

  /// The case map's routes; on the graph's own requests when null.
  final CaseMapRepository? maps;

  /// The phone's time zone for the case map (an IANA name, or null for UTC).
  final String? Function() timeZone;

  /// The signed-in client's name, for the greeting; none when null or when it fails.
  final Future<String?> Function()? loadName;

  /// Goes to where the client checks their dates, from a date's Confirm the date.
  final VoidCallback? onConfirmDate;

  /// Where the cards' previews are kept between visits; the phone's cache folder when null.
  final ThumbStore? thumbStore;

  /// The case's chat, for the box under the map; no box when null.
  final ConversationRepository? conversations;

  /// The conversation's consent step, before the first question.
  final Future<bool> Function(BuildContext context)? confirmConsent;

  /// Where the reply pack is kept; the phone's own settings when null.
  final ReplyPackStore? packStore;

  /// The time now, for the progress; the device's clock when null.
  final DateTime Function()? clock;

  /// Opens a document's original; the case's original viewer when null.
  final Future<void> Function(BuildContext context, String id, String name)?
  openOriginal;

  @override
  State<CaseGraphPage> createState() => CaseGraphPageState();
}

enum _Failure { none, disabled, unavailable, other }

class CaseGraphPageState extends State<CaseGraphPage> {
  DocumentGraph? _graph;
  List<ProgressDocument> _documents = const [];
  _Failure _failure = _Failure.none;
  bool _loaded = false;
  bool _loading = false;
  Timer? _poll;

  CanvasGraph? _canvas;
  Map<String, Offset>? _positions;
  String? _laidOut;
  bool _layoutFailed = false;
  final _viewport = GraphViewport();
  final _search = TextEditingController();
  String? _selected;
  Set<String>? _matches;

  /// The document a local graph is drawn around, and how many steps out it reaches; none, the
  /// whole case.
  String? _localCenter;
  int _localDepth = 1;
  DocumentGraph? _localGraph;
  bool _localLoading = false;
  bool _localFailed = false;

  /// Whether the documents show as a list in place of the canvas.
  bool _asList = false;

  /// How the list orders its rows, for this visit.
  ListOrder _listOrder = ListOrder.important;

  /// What the settings leave out and which names show as dots, for this visit.
  final _filters = ValueNotifier(const GraphFilters());

  /// The groups the documents are drawn in; null under Connections, which lays them out freely.
  List<DocumentGroup>? _groups;
  String? _grouped;

  /// The groups spaced for the room the canvas had when they were last arranged.
  ({Size room, double nodeSize, _Arranged arranged})? _arranged;

  /// Whether the next arrangement opens By date's timeline on this week, as the prototype's map
  /// opens with today in view. Set again whenever the dots move.
  bool _focusToday = true;

  GraphPrefs get _prefs => widget.prefs ?? graphPrefs;

  /// The case map, merged into the graph: missing items and dates as dots of their own, and each
  /// item's status. Null until it loads, and when it fails (the graph then shows as before).
  CaseMap? _map;
  bool _mapAsked = false;

  /// The case's documents as the map was last read with: when they change, the map is read again.
  String? _mapSignature;
  Set<String>? _onCase;

  /// The API's graph with the map's items on it.
  DocumentGraph? _merged;

  /// Keys marked new on this visit: they stay new until the screen is left.
  final _sticky = <String>{};
  bool _visitMarked = false;
  MapFilters _mapFilters = const MapFilters();
  String? _name;
  Timer? _minute;
  late final BriefingPlayer _briefing = BriefingPlayer(
    isOnMap: (key) => _canvas?.nodes.any((n) => n.key == key) ?? false,
    onShow: _showStep,
    onEnd: _endBriefing,
  );

  CaseMapRepository get _maps =>
      widget.maps ?? CaseMapRepository(widget.graphs.request);

  DateTime get _now => widget.clock?.call() ?? DateTime.now();

  /// The chosen grouping; status and source need the case map, so without it (or on a local graph)
  /// the documents group by date.
  GroupMode get _mode {
    final mode = _prefs.groupMode;
    final hasMap = _map != null && _localCenter == null;
    return !hasMap && mapGroupModes.contains(mode) ? GroupMode.date : mode;
  }

  /// The map's marks with this visit's new items kept new; null without the map or on a local graph.
  MapMarks? get _marks {
    final merged = _merged;
    if (_map == null || merged == null || _localCenter != null) return null;
    return keepFresh(_sticky, mapMarks(merged));
  }

  GraphSettings? _layoutSettings;

  /// The graph on screen: the local one around a document, or the whole case's.
  DocumentGraph? get _shown => _localCenter != null ? _localGraph : _merged;

  /// The cards' previews, fetched from the documents' originals.
  late final ThumbCache _thumbs = ThumbCache(
    caseId: widget.caseId,
    fetch: (id) => widget.documents.previewOriginal(widget.caseId, id),
    store: widget.thumbStore,
  );

  ({DocumentGraph graph, String language, Map<String, CardInfo> cards})?
  _cardsKept;

  /// What each file's card says: its type, pages, upload day and links. Dates and missing items
  /// from the case map have no file, so they stay dots.
  Map<String, CardInfo> _cardsFor(BuildContext context, DocumentGraph graph) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final language = '$locale/${GraphLanguage.filipinoOf(context)}';
    final kept = _cardsKept;
    if (kept != null &&
        identical(kept.graph, graph) &&
        kept.language == language) {
      return kept.cards;
    }
    final cards = <String, CardInfo>{
      for (final node in graph.nodes)
        if (node.item?.kind != 'missing' && node.item?.kind != 'date')
          node.key: () {
            final type = documentType(node.mimeType, node.name);
            final pages = node.pageCount;
            final uploaded = DateTime.tryParse(node.uploadedAt);
            return CardInfo(
              name: node.name,
              mimeType: node.mimeType,
              icon: documentIcon(type),
              facts: [
                documentTypeLabel(context, type),
                if (pages != null)
                  pages == 1
                      ? words(context, '1 page', '1쪽', '1 pahina')
                      : words(
                          context,
                          '$pages pages',
                          '$pages쪽',
                          '$pages pahina',
                        ),
                if (uploaded != null)
                  DateFormat.yMMMd(locale).format(uploaded.toLocal()),
              ].join(' · '),
              links: node.degree == 1
                  ? words(context, '1 link', '링크 1개', '1 link')
                  : words(
                      context,
                      '${node.degree} links',
                      '링크 ${node.degree}개',
                      '${node.degree} link',
                    ),
            );
          }(),
    };
    _cardsKept = (graph: graph, language: language, cards: cards);
    return cards;
  }

  /// Whether the page is waiting to ask for the graph again; for tests.
  @visibleForTesting
  bool get polling => _poll?.isActive ?? false;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPrefs);
    _filters.addListener(_onFilters);
    unawaited(_prefs.restore());
    unawaited(_load());
    unawaited(_loadName());
    _briefing.addListener(_onBriefing);
    // The greeting and the briefing's days move on past midnight.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _map != null) setState(() {});
    });
  }

  Future<void> _loadName() async {
    final load = widget.loadName;
    if (load == null) return;
    try {
      final name = await load();
      if (mounted) setState(() => _name = name);
    } catch (_) {}
  }

  void _onBriefing() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _chat?.dispose();
    _pack
      ..removeListener(_onPack)
      ..dispose();
    _prefs.removeListener(_onPrefs);
    _filters.dispose();
    _poll?.cancel();
    _minute?.cancel();
    _briefing
      ..removeListener(_onBriefing)
      ..dispose();
    _viewport.dispose();
    _search.dispose();
    _thumbs.dispose();
    super.dispose();
  }

  /// The client's reply pack for this case, kept on the phone.
  late final _pack = ReplyPackController(
    caseId: widget.caseId,
    store: widget.packStore ?? const PrefsReplyPackStore(),
  )..addListener(_onPack);

  void _onPack() {
    if (mounted) setState(() {});
  }

  /// The pack belongs to the case's whole map, as on the web.
  bool get _withPack => _map != null && _localCenter == null;

  Set<String>? get _packed => _withPack ? {..._pack.pack.ids} : null;

  void _openPack() {
    _briefing.pause();
    final chat = _chat;
    unawaited(
      showReplyPackSheet(
        context,
        pack: _pack,
        titleOf: (key) => _onCanvas(key) ? _askTargetOf(key)?.title : null,
        onPick: _tapDot,
        onPutInChat: chat == null
            ? null
            : (text) {
                // In the box for the client to read and send themselves; never sent from here.
                chat.input.text = text;
                _openAssistant();
              },
      ),
    );
  }

  bool _onCanvas(String key) =>
      _canvas?.nodes.any((n) => n.key == key) ?? false;

  /// The chat box under the map, on the case's own conversation.
  late final GraphChat? _chat = widget.conversations == null
      ? null
      : GraphChat(
          repo: widget.conversations!,
          caseId: widget.caseId,
          language: _replyLanguage,
          confirmConsent: widget.confirmConsent,
        );
  final _chatBox = GlobalKey();
  late final _drop = ChatDropTracker(() {
    final box = _chatBox.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  });

  /// The item being dragged from the map, and where the finger is on screen.
  ({AskTarget item, Offset at})? _dragging;

  /// The language the case's assistant answers in, as the Conversation tab picks it.
  String? _replyLanguage() {
    if (!mounted) return null;
    if (widget.tenant == 'PH') return widget.filipino ? 'tl' : null;
    return Localizations.localeOf(context).languageCode == 'ko' ? 'ko' : 'en';
  }

  /// What a question about the dot [key] is about: a document goes by its id, a missing item, a
  /// date or a name by its title. Null for a key not on the map.
  AskTarget? _askTargetOf(String key) {
    final item = _map?.items.where((i) => nodeKeyOf(i) == key).firstOrNull;
    final node = _shown?.nodes.where((n) => n.key == key).firstOrNull;
    if (node != null) {
      return AskTarget(
        key: key,
        title: node.name,
        documentId: item != null ? item.documentId : key,
      );
    }
    final dot = _canvas?.nodes.where((n) => n.key == key).firstOrNull;
    if (dot == null) return null;
    return AskTarget(key: key, title: dot.label);
  }

  /// Every item on the map, for the chips under the assistant's messages.
  List<AskTarget> get _askItems => [
    for (final n in _canvas?.nodes ?? const <CanvasNode>[])
      ?_askTargetOf(n.key),
  ];

  void _ask(String key) {
    final target = _askTargetOf(key);
    if (target != null) _chat?.ask(target);
  }

  void _openAssistant() {
    final chat = _chat;
    if (chat == null) return;
    _briefing.pause();
    unawaited(
      showGraphAssistant(
        context,
        chat: chat,
        items: _askItems,
        onPick: _tapDot,
      ),
    );
  }

  void _holdDot(String key, Offset at) {
    final target = _askTargetOf(key);
    final chat = _chat;
    if (target == null || chat == null) return;
    _drop.move(at);
    chat.dropOver = _drop.over;
    setState(() => _dragging = (item: target, at: at));
  }

  void _holdMove(Offset at) {
    final dragging = _dragging;
    if (dragging == null) return;
    if (_drop.move(at)) _chat?.dropOver = _drop.over;
    setState(() => _dragging = (item: dragging.item, at: at));
  }

  void _holdEnd(Offset? at) {
    final dragging = _dragging;
    if (dragging == null) return;
    final hit = _drop.end(at);
    _chat?.dropOver = false;
    setState(() => _dragging = null);
    if (hit) _chat?.ask(dragging.item);
  }

  GraphProgress get _progress => graphProgress(
    _documents,
    _graph,
    now: widget.clock?.call() ?? DateTime.now(),
  );

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    _poll?.cancel();
    DocumentGraph? graph;
    var failure = _Failure.none;
    List<ProgressDocument>? documents;
    Set<String>? onCase;
    CaseMap? map = _map;
    final firstMap = !_mapAsked;
    _mapAsked = true;
    await Future.wait([
      widget.graphs.caseGraph(widget.caseId).then((g) => graph = g).catchError((
        Object e,
      ) {
        failure = isGraphDisabled(e)
            ? _Failure.disabled
            : isGraphUnavailable(e)
            ? _Failure.unavailable
            : _Failure.other;
        return const DocumentGraph(nodes: [], edges: []);
      }),
      widget.documents
          .load(widget.caseId)
          .then((library) {
            onCase = {for (final f in library.files) f.id};
            return documents = [
              for (final f in library.files)
                ProgressDocument(f.status, f.added),
            ];
          })
          .catchError((Object _) => <ProgressDocument>[]),
      if (firstMap) _readMap().then((m) => map = m),
    ]);
    // An upload or a removal since the map was read: read it again.
    final signature = onCase == null ? null : documentsSignature(onCase!);
    if (firstMap) {
      _mapSignature = signature;
    } else if (signature != null && signature != _mapSignature) {
      _mapSignature = signature;
      map = await _readMap() ?? map;
    }
    _loading = false;
    if (!mounted) return;
    // The Graph tab hides only where the graph service is switched off, as on the web; a graph
    // that is building or failing keeps it.
    if (failure == _Failure.disabled) {
      widget.availability?.remember(widget.caseId, false);
    } else {
      widget.availability?.remember(widget.caseId, true);
    }
    // A graph that fails, or is switched off, still leaves the map's own items to draw: the
    // case's documents, photos, missing items and dates.
    if (map != null && failure != _Failure.none) {
      failure = _Failure.none;
      graph = null;
    }
    setState(() {
      _loaded = true;
      _failure = failure;
      if (failure == _Failure.none) _graph = graph;
      if (documents != null) _documents = documents!;
      if (onCase != null) _onCase = onCase;
      _map = map;
      _merged = _map == null
          ? _graph
          : withMapItems(_graph, _map!, onCase: _onCase);
      _sticky.addAll(_marks?.fresh ?? const {});
    });
    if (failure == _Failure.none) {
      _markVisit();
      await _layOut();
      _briefing.recheck();
      if (mounted && _progress.building) {
        _poll = Timer(graphProgressPoll, _load);
      }
    }
  }

  void _onPrefs() {
    final forces = _layoutSettings?.forces;
    final now = _prefs.settings.forces;
    final forcesMoved =
        forces != null &&
        (forces.centerForce != now.centerForce ||
            forces.repelForce != now.repelForce ||
            forces.linkForce != now.linkForce);
    if (_groups == null && _mode != GroupMode.links ||
        _groups != null && _mode == GroupMode.links ||
        _groups != null && _grouped?.startsWith('${_mode.name}|') != true ||
        _groups == null && forcesMoved) {
      unawaited(_layOut());
    } else {
      setState(() {});
    }
  }

  void _onFilters() => unawaited(_layOut());

  Future<CaseMap?> _readMap() async {
    try {
      return await _maps.caseMap(widget.caseId, timeZone: widget.timeZone());
    } catch (_) {
      return null;
    }
  }

  /// Stores the visit once, when the map first draws; this visit's new items stay new until the
  /// screen is left.
  void _markVisit() {
    if (_visitMarked || _map == null) return;
    _visitMarked = true;
    unawaited(_maps.markVisit(widget.caseId).catchError((Object _) => null));
  }

  /// The map's items drawn on the canvas just now.
  List<CaseMapItem> get _itemsOnCanvas {
    final map = _map, canvas = _canvas;
    if (map == null || canvas == null || _localCenter != null) return const [];
    final keys = {for (final n in canvas.nodes) n.key};
    return [
      for (final item in map.items)
        if (keys.contains(nodeKeyOf(item))) item,
    ];
  }

  List<BriefingStep> _briefingSteps(Map<String, String>? statusOf) =>
      buildBriefing(_itemsOnCanvas, _now, statusOf: statusOf);

  void _playBriefing() {
    _briefing.autoAdvance =
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    _briefing.play(_briefingSteps(_marks?.statusOf));
  }

  /// A step picks its item without opening its sheet, and moves the map to it.
  void _showStep(String key) {
    if (!mounted) return;
    setState(() => _selected = key);
    final at = _drawnPositions?[key];
    if (at != null) _viewport.centerOn(at, zoom: 1.5);
  }

  /// Ending it lets go of the last step's item.
  void _endBriefing() {
    if (mounted) setState(() => _selected = null);
  }

  /// Where each dot was last drawn, in graph units.
  Map<String, Offset>? _drawnPositions;

  void _setMapFilters(MapFilters filters) {
    final framing = filters.today && !_mapFilters.today;
    setState(() => _mapFilters = filters);
    if (framing) _frameToday();
  }

  /// Turning Today on takes the map to this week, as the prototype's Today does: By date's
  /// timeline frames this week's group; any other grouping frames what's dated this week.
  void _frameToday() {
    final track = _arranged?.arranged.timeline;
    if (track != null) {
      _viewport.frame(track.focus, maxZoom: todayZoom);
      return;
    }
    final map = _map, drawn = _drawnPositions;
    if (map == null || drawn == null) return;
    final out = applyMapFilters(map.items, const MapFilters(today: true), _now);
    final week = <String, Offset>{
      for (final item in map.items)
        if (!out.contains(nodeKeyOf(item)) && drawn[nodeKeyOf(item)] != null)
          nodeKeyOf(item): drawn[nodeKeyOf(item)]!,
    };
    if (week.isEmpty) return;
    final pitch = _arranged?.arranged.pitch ?? 1;
    _viewport.frame(graphBounds(week).inflate(pitch * 2), maxZoom: todayZoom);
  }

  /// Lays the graph out again only when its dots, links, grouping or forces have changed since the
  /// last time. Grouped, the documents sit in a circle per group, in rows; under Connections they
  /// are laid out freely.
  Future<void> _layOut() async {
    final graph = _shown;
    if (graph == null) return;
    var canvas = toCanvasGraph(graph, _filters.value.options(graph));
    final mode = _mode;
    if (mode != GroupMode.links) {
      final documents = {
        for (final n in canvas.nodes)
          if (n.kind == CanvasNodeKind.document) n.key,
      };
      final groups = [
        for (final g in groupDocuments(graph, mode, now: widget.clock?.call()))
          if (g.documentIds.any(documents.contains))
            DocumentGroup(
              key: g.key,
              name: g.name,
              color: g.color,
              documentIds: [
                for (final id in g.documentIds)
                  if (documents.contains(id)) id,
              ],
            ),
      ];
      final colorOf = {
        for (final g in groups)
          for (final id in g.documentIds) id: g.color,
      };
      canvas = CanvasGraph([
        for (final n in canvas.nodes)
          n.kind == CanvasNodeKind.document
              ? CanvasNode(
                  key: n.key,
                  label: n.label,
                  size: n.size,
                  group: colorOf[n.key] ?? -1,
                  kind: n.kind,
                  pages: n.pages,
                )
              : n,
      ], canvas.edges);
      final signature = [
        mode.name,
        for (final g in groups) '${g.key}:${g.documentIds.join(',')}',
        for (final n in canvas.nodes)
          if (n.kind == CanvasNodeKind.entity) n.key,
      ].join('|');
      setState(() {
        final moved = signature != _grouped;
        _canvas = canvas;
        _groups = groups;
        _positions = null;
        _laidOut = null;
        _layoutFailed = false;
        if (moved) {
          _grouped = signature;
          _arranged = null;
          _focusToday = true;
          _viewport.refit();
        }
        _matches = searchMatches(canvas.nodes, _search.text, _names);
      });
      return;
    }
    final settings = _prefs.settings;
    final forces = settings.forces;
    final signature = [
      for (final n in canvas.nodes) n.key,
      '|',
      for (final e in canvas.edges) e.key,
      '|${forces.centerForce},${forces.repelForce},${forces.linkForce}',
    ].join(',');
    if (signature == _laidOut) {
      setState(() {
        _canvas = canvas;
        _groups = null;
      });
      return;
    }
    final index = {for (final (i, n) in canvas.nodes.indexed) n.key: i};
    try {
      final xy = await widget.layout(
        LayoutInput(
          ids: [for (final n in canvas.nodes) n.key],
          sources: [for (final e in canvas.edges) index[e.source]!],
          targets: [for (final e in canvas.edges) index[e.target]!],
          weights: [for (final e in canvas.edges) e.weight],
          forces: forces,
        ),
      );
      if (!mounted) return;
      setState(() {
        _canvas = canvas;
        _groups = null;
        _grouped = null;
        _layoutSettings = settings;
        _positions = {
          for (final (i, n) in canvas.nodes.indexed)
            n.key: Offset(xy[i * 2], xy[i * 2 + 1]),
        };
        _laidOut = signature;
        _layoutFailed = false;
        _viewport.refit();
        _matches = searchMatches(canvas.nodes, _search.text, _names);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _canvas = canvas;
          _groups = null;
          _grouped = null;
          _positions = null;
          _laidOut = null;
          _layoutFailed = true;
          _matches = searchMatches(canvas.nodes, _search.text, _names);
        });
      }
    }
  }

  /// The groups spaced so every name fits over its circle in [room], the canvas's size; worked out
  /// again only when the room changes by a step.
  _Arranged _arrange(BuildContext context, Size room) {
    final stepped = Size(
      math.max(_roomStep, (room.width / _roomStep).floor() * _roomStep),
      math.max(_roomStep, (room.height / _roomStep).floor() * _roomStep),
    );
    final kept = _arranged;
    final nodeSize = _prefs.settings.nodeSize;
    if (kept != null && kept.room == stepped && kept.nodeSize == nodeSize) {
      return kept.arranged;
    }
    final groups = _groups!;
    final canvas = _canvas!;
    final labels = {
      for (final g in groups)
        g.key: '${groupNameLabel(context, g.name)} · ${g.documentIds.length}',
    };
    final size = _pillSize(context, 'Ag');
    final reach = canvas.nodes
        .where((n) => n.kind == CanvasNodeKind.document)
        .fold(
          minDotRadius,
          (r, n) => math.max(r, dotRadius(n.size, 1, nodeScale: nodeSize)),
        );
    // By date runs as one timeline, oldest on the left; the other groupings wrap to fit.
    final timeline = _mode == GroupMode.date;
    final rowRoom = RowRoom(
      width: stepped.width - _fitMargin * 2,
      height: stepped.height - _fitMargin * 2,
      labelWidths: {
        for (final e in labels.entries)
          e.key: _pillSize(context, e.value).width,
      },
      labelHeight: size.height + _pillLift,
      gap: dotGap,
      dotReach: reach,
    );
    final arrangement = arrangeGroups([
      for (final g in groups) (key: g.key, documentIds: g.documentIds),
    ], timeline ? timelineRoom(rowRoom, groups.length) : rowRoom);
    final track = timeline ? timelineOf(arrangement.boxes) : null;
    if (_focusToday) {
      _focusToday = false;
      // A timeline longer than the screen opens on this week; the canvas fits after this build.
      if (track != null && timelineScrolls(groups.length)) {
        _viewport.refit(focus: track.focus, maxZoom: todayZoom);
      }
    }
    final positions = <String, Offset>{
      for (final e in arrangement.positions.entries)
        e.key: Offset(e.value.x, e.value.y),
    };
    // A name dot sits among the documents that mention it.
    for (final n in canvas.nodes) {
      if (n.kind != CanvasNodeKind.entity) continue;
      final around = [
        for (final e in canvas.edges)
          if (e.source == n.key && positions[e.target] != null)
            positions[e.target]!,
      ];
      if (around.isEmpty) continue;
      positions[n.key] =
          around.reduce((a, b) => a + b) / around.length.toDouble() +
          const Offset(0.35, -0.35);
    }
    final colorOf = {for (final g in groups) g.key: g.color};
    final arranged = _Arranged(
      positions: positions,
      labels: [
        for (final box in arrangement.boxes)
          GraphGroupLabel(
            key: box.key,
            label: labels[box.key] ?? '',
            color: timeline && box.key == thisWeekKey
                ? Brand.of(context).highlight
                : groupColor(colorOf[box.key] ?? -1) ?? Brand.of(context).muted,
            x: box.x,
            y: box.y,
            width: box.width,
            height: box.height,
          ),
      ],
      cardGroups: [
        for (final box in arrangement.boxes)
          CardGroup(
            box.key,
            groups.where((g) => g.key == box.key).firstOrNull?.documentIds ??
                const [],
            Offset(box.x, box.y),
          ),
      ],
      pitch: arrangement.pitch,
      frame: arrangement.frame == null
          ? null
          : Rect.fromCenter(
              center: Offset.zero,
              width: arrangement.frame!.width,
              height: arrangement.frame!.height,
            ),
      timeline: track,
    );
    _arranged = (room: stepped, nodeSize: nodeSize, arranged: arranged);
    return arranged;
  }

  Map<String, List<String>> get _names =>
      _shown == null ? const {} : namesByDocument(_shown!);

  /// Draws only the documents up to [depth] steps from [documentId].
  Future<void> _showLocal(String documentId, [int depth = 1]) async {
    setState(() {
      _localCenter = documentId;
      _localDepth = depth;
      _localLoading = true;
      _localFailed = false;
      _selected = documentId;
    });
    try {
      final local = await widget.graphs.localGraph(
        widget.caseId,
        documentId,
        depth: depth,
      );
      if (!mounted || _localCenter != documentId || _localDepth != depth) {
        return;
      }
      setState(() {
        _localGraph = local;
        _localLoading = false;
      });
      await _layOut();
    } catch (_) {
      if (mounted && _localCenter == documentId) {
        setState(() {
          _localLoading = false;
          _localFailed = true;
        });
      }
    }
  }

  void _backToAll() {
    setState(() {
      _localCenter = null;
      _localGraph = null;
      _localFailed = false;
      _localLoading = false;
    });
    unawaited(_layOut());
  }

  /// After a link is hidden: the whole graph, and the local one if it is showing.
  void _refresh() {
    unawaited(_load());
    final center = _localCenter;
    if (center != null) unawaited(_showLocal(center, _localDepth));
  }

  void _tapDot(String? key) {
    setState(() => _selected = key);
    final graph = _shown;
    if (key == null || graph == null || !graph.nodes.any((n) => n.key == key)) {
      return;
    }
    _briefing.pause();
    final item = _map?.items.where((i) => nodeKeyOf(i) == key).firstOrNull;
    if (item != null && !item.isDocument && _localCenter == null) {
      unawaited(
        showMapItemSheet(
          context,
          item: item,
          now: _now,
          onUpload: _addProof,
          onConfirmDate: widget.onConfirmDate,
          onAsk: _chat == null ? null : () => _ask(key),
          linked: _linkedTo(key),
          onGoTo: _goTo,
        ),
      );
      return;
    }
    _openSheet(graph, key);
  }

  /// The items linked to [key] on the canvas, by key and title, for the sheet's Go to chips.
  List<({String key, String title})> _linkedTo(String key) {
    final canvas = _canvas;
    if (canvas == null) return const [];
    final seen = <String>{};
    return [
      for (final e in canvas.edges)
        if (e.source == key || e.target == key)
          if (e.source == key ? e.target : e.source case final other
              when seen.add(other))
            if (_askTargetOf(other) case final target?)
              (key: other, title: target.title),
    ];
  }

  /// Goes to a linked item: the map moves to it and its own sheet opens.
  void _goTo(String key) {
    final at = _drawnPositions?[key];
    if (at != null) _viewport.centerOn(at, zoom: 1.5);
    _tapDot(key);
  }

  void _openSheet(DocumentGraph graph, String documentId) {
    unawaited(
      showDocumentSheet(
        context,
        graph: graph,
        documentId: documentId,
        caseId: widget.caseId,
        graphs: widget.graphs,
        openOriginal: (id, name) =>
            (widget.openOriginal ?? _openCaseOriginal)(context, id, name),
        onSelect: (id) {
          setState(() => _selected = id);
          final shown = _shown;
          if (shown != null) _openSheet(shown, id);
        },
        onShowLocal: (id) => unawaited(_showLocal(id)),
        filipino: widget.filipino,
        onHidden: _refresh,
        onAsk: _chat == null ? null : _ask,
        inPack: _pack.contains(documentId),
        onTogglePack: _withPack && graph.nodes.any((n) => n.key == documentId)
            ? () => _pack.toggle(documentId)
            : null,
      ),
    );
  }

  Future<void> _openCaseOriginal(
    BuildContext context,
    String id,
    String name,
  ) => showCaseOriginal(context, widget.documents, widget.caseId, id, name);

  void _onSearch(String query) {
    final canvas = _canvas;
    if (canvas == null) return;
    final matches = searchMatches(canvas.nodes, query, _names);
    setState(() {
      _matches = matches;
      if (matches != null && matches.isNotEmpty) {
        _selected = canvas.nodes.firstWhere((n) => matches.contains(n.key)).key;
      } else if (matches == null) {
        _selected = null;
      }
    });
  }

  Future<void> _addProof() async {
    final added = await showAddProofSheet(
      context,
      documents: widget.documents,
      caseId: widget.caseId,
      tenant: widget.tenant,
    );
    if (added && mounted) unawaited(_load());
  }

  void _retry() {
    setState(() => _loaded = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final path = '/cases/${Uri.encodeComponent(widget.caseId)}';
    return GraphLanguage(
      filipino: widget.filipino,
      child: Builder(builder: (context) => _page(context, b, path)),
    );
  }

  Widget _page(BuildContext context, Brand b, String path) {
    return Scaffold(
      backgroundColor: b.canvas,
      appBar: widget.homeTitle != null
          ? AppBar(
              key: const Key('home-bar'),
              backgroundColor: b.canvas,
              foregroundColor: b.text,
              elevation: 0,
              automaticallyImplyLeading: false,
              titleSpacing: 18,
              title: _homeTitle(context, b),
              actions: [...widget.homeActions, const SizedBox(width: 6)],
            )
          : AppBar(
              backgroundColor: b.canvas,
              foregroundColor: b.text,
              elevation: 0,
              leading: IconButton(
                tooltip: words(
                  context,
                  'Back to the case',
                  '사건으로 돌아가기',
                  'Bumalik sa kaso',
                ),
                icon: const Icon(Icons.arrow_back),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go(path),
              ),
              title: Text(words(context, 'Graph', '관계도', 'Graph')),
            ),
      body: SafeArea(
        child: Stack(
          key: _stage,
          children: [
            Positioned.fill(child: _body(context)),
            ?_dragChip(context),
          ],
        ),
      ),
    );
  }

  final _stage = GlobalKey();

  /// Home's title: the case's name, and with more than one active case a way to switch.
  Widget _homeTitle(BuildContext context, Brand b) {
    final text = Text(
      widget.homeTitle!,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: display(22).copyWith(color: b.text),
    );
    final onTap = widget.onHomeTitle;
    if (onTap == null) return text;
    return Semantics(
      button: true,
      hint: words(
        context,
        'Switch to another case',
        '다른 사건으로 전환',
        'Lumipat sa ibang kaso',
      ),
      child: InkWell(
        key: const Key('home-switch-case'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              const SizedBox(width: 4),
              Icon(Icons.expand_more, color: b.muted),
            ],
          ),
        ),
      ),
    );
  }

  /// The item under the finger while it is dragged from the map to the chat box.
  Widget? _dragChip(BuildContext context) {
    final dragging = _dragging;
    final stage = _stage.currentContext?.findRenderObject();
    if (dragging == null || stage is! RenderBox || !stage.hasSize) return null;
    final at = stage.globalToLocal(dragging.at);
    final b = Brand.of(context);
    return Positioned(
      left: at.dx - 24,
      top: at.dy - 56,
      child: IgnorePointer(
        child: Material(
          key: const Key('graph-drag-chip'),
          color: b.text,
          elevation: 6,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                dragging.item.title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: b.canvas,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final graph = _merged;
    final progress = _progress;
    if (!_loaded ||
        (graph != null &&
            graph.nodes.isNotEmpty &&
            _positions == null &&
            _groups == null &&
            !_layoutFailed)) {
      return const GraphOpeningOrb();
    }
    switch (_failure) {
      case _Failure.disabled:
        return _Message(
          title: words(
            context,
            'The graph is off',
            '관계도를 사용할 수 없습니다',
            'Naka-off ang graph',
          ),
          body: words(
            context,
            'The graph isn’t switched on for this case.',
            '이 사건에는 관계도가 켜져 있지 않습니다.',
            'Hindi naka-on ang graph para sa kasong ito.',
          ),
        );
      case _Failure.unavailable:
      case _Failure.other:
        return _Message(
          title: words(
            context,
            'We couldn’t load the graph',
            '관계도를 불러오지 못했습니다',
            'Hindi namin ma-load ang graph',
          ),
          body: _failure == _Failure.unavailable
              ? words(
                  context,
                  'The graph service isn’t answering just now.',
                  '지금은 관계도 서비스가 응답하지 않습니다.',
                  'Hindi sumasagot ang graph sa ngayon.',
                )
              : words(
                  context,
                  'Check your connection and try again.',
                  '연결을 확인하고 다시 시도해 주세요.',
                  'Tingnan ang iyong koneksyon at subukan ulit.',
                ),
          action: words(context, 'Try again', '다시 시도', 'Subukan ulit'),
          onAction: _retry,
        );
      case _Failure.none:
        break;
    }
    if (progress.stage == GraphStage.empty && (graph?.nodes.isEmpty ?? true)) {
      return _Message(
        title: words(
          context,
          'No documents yet',
          '아직 문서가 없습니다',
          'Wala pang dokumento',
        ),
        body: words(
          context,
          'Add proof to see how your documents connect.',
          '증거를 추가하면 문서들이 어떻게 연결되는지 볼 수 있습니다.',
          'Magdagdag ng patunay para makita kung paano magkakaugnay ang iyong mga dokumento.',
        ),
        action: words(context, 'Add proof', '증거 추가', 'Magdagdag ng patunay'),
        onAction: _addProof,
      );
    }
    final canvas = _canvas;
    final positions = _positions;
    final shown = _shown;
    final groups = _groups;
    final hasDots =
        canvas != null &&
        (positions != null || groups != null) &&
        canvas.nodes.isNotEmpty;
    final hasDocuments = shown != null && shown.nodes.isNotEmpty;
    final asList = hasDocuments && (_asList || _layoutFailed);
    final marks = _marks;
    final map = _map;
    final dimmed = marks == null || map == null
        ? null
        : applyMapFilters(map.items, _mapFilters, _now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progress.building) GraphBuilding(progress: progress),
        if (_localCenter != null) _localBar(context),
        if (_localLoading) const LinearProgressIndicator(minHeight: 2),
        if (_localFailed)
          Expanded(
            child: _Message(
              title: words(
                context,
                'We couldn’t load the linked documents',
                '연결된 문서를 불러오지 못했습니다',
                'Hindi namin ma-load ang mga kaugnay na dokumento',
              ),
              body: words(
                context,
                'Check your connection and try again.',
                '연결을 확인하고 다시 시도해 주세요.',
                'Tingnan ang iyong koneksyon at subukan ulit.',
              ),
              action: words(context, 'Try again', '다시 시도', 'Subukan ulit'),
              onAction: () => _showLocal(_localCenter!, _localDepth),
            ),
          )
        else if (hasDots || asList) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                Expanded(child: _searchField(context)),
                IconButton(
                  key: const Key('graph-settings'),
                  tooltip: words(
                    context,
                    'Graph settings',
                    '관계도 설정',
                    'Mga setting ng graph',
                  ),
                  icon: const Icon(Icons.tune),
                  onPressed: () => showGraphSettings(
                    context,
                    graph: shown!,
                    filters: _filters,
                    prefs: _prefs,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    graphCountLabel(context, shown!),
                    key: const Key('graph-count'),
                    style: TextStyle(
                      fontSize: 12,
                      color: Brand.of(context).muted,
                    ),
                  ),
                ),
                if (!_layoutFailed) _viewMode(context),
              ],
            ),
          ),
          if (!asList)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
              child: Row(
                children: [
                  GroupByButton(
                    mode: _mode,
                    withMap: _map != null && _localCenter == null,
                    onChanged: (mode) => _prefs.groupMode = mode,
                  ),
                  if (marks != null) ...[
                    const SizedBox(width: 4),
                    MapFilterToggles(
                      filters: _mapFilters,
                      onChanged: _setMapFilters,
                    ),
                  ],
                  const SizedBox(width: 4),
                  MapZoomBar(viewport: _viewport),
                ],
              ),
            ),
          Expanded(
            child: asList
                ? GraphListView(
                    caseId: widget.caseId,
                    graph: shown,
                    graphs: widget.graphs,
                    only: _matches,
                    groups: _listSections(context),
                    order: _listOrder,
                    onOrder: (order) => setState(() => _listOrder = order),
                    note: _layoutFailed
                        ? words(
                            context,
                            'The graph couldn’t be drawn, so here are your documents and how they connect.',
                            '관계도를 그릴 수 없어 문서와 연결을 목록으로 보여 드립니다.',
                            'Hindi maiguhit ang graph, kaya narito ang iyong mga dokumento at kung paano sila magkakaugnay.',
                          )
                        : null,
                    onOpenDocument: (id, name) =>
                        (widget.openOriginal ?? _openCaseOriginal)(
                          context,
                          id,
                          name,
                        ),
                    onHidden: _refresh,
                  )
                : _onMap(
                    context,
                    marks,
                    groups != null
                        ? LayoutBuilder(
                            builder: (context, room) {
                              final arranged = _arrange(context, room.biggest);
                              _drawnPositions = arranged.positions;
                              return GraphCanvas(
                                graph: canvas!,
                                positions: arranged.positions,
                                viewport: _viewport,
                                selected: _selected,
                                matches: _matches,
                                onTapDot: _tapDot,
                                onHoldDot: _chat == null ? null : _holdDot,
                                onHoldMove: _holdMove,
                                onHoldEnd: _holdEnd,
                                groups: arranged.labels,
                                pitch: arranged.pitch,
                                frame: arranged.frame,
                                look: _prefs.settings.look,
                                statusOf: marks?.statusOf,
                                dimmed: dimmed,
                                packed: _packed,
                                cards: _cardsFor(context, shown),
                                thumbs: _thumbs,
                                cardGroups: arranged.cardGroups,
                                timeline: arranged.timeline,
                                todayLabel: words(
                                  context,
                                  'Today',
                                  '오늘',
                                  'Ngayon',
                                ),
                                semanticLabel: graphCanvasLabel(context, shown),
                              );
                            },
                          )
                        // A LayoutBuilder like the grouped map's, so the canvas keeps its state
                        // between All together and a grouping and its dots slide across.
                        : LayoutBuilder(
                            builder: (context, _) {
                              _drawnPositions = positions;
                              return GraphCanvas(
                                graph: canvas!,
                                positions: positions!,
                                viewport: _viewport,
                                selected: _selected,
                                matches: _matches,
                                onTapDot: _tapDot,
                                onHoldDot: _chat == null ? null : _holdDot,
                                onHoldMove: _holdMove,
                                onHoldEnd: _holdEnd,
                                look: _prefs.settings.look,
                                statusOf: marks?.statusOf,
                                dimmed: dimmed,
                                packed: _packed,
                                cards: _cardsFor(context, shown),
                                thumbs: _thumbs,
                                semanticLabel: graphCanvasLabel(context, shown),
                              );
                            },
                          ),
                  ),
          ),
          if (_chat case final chat?)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: GraphChatBar(
                chat: chat,
                boxKey: _chatBox,
                onSent: _openAssistant,
                onOpen: _openAssistant,
              ),
            ),
        ] else if (!progress.building)
          Expanded(
            child: _Message(
              title: words(
                context,
                'No links yet',
                '아직 연결이 없습니다',
                'Wala pang ugnayan',
              ),
              body: words(
                context,
                'Your documents are read, but none of them link to each other yet.',
                '문서는 읽었지만 아직 서로 연결된 문서가 없습니다.',
                'Nabasa na ang iyong mga dokumento, pero wala pang magkakaugnay sa kanila.',
              ),
            ),
          )
        else
          const Spacer(),
      ],
    );
  }

  /// The canvas with the case map's greeting, legend and briefing laid over it. A phone folds the
  /// greeting to a pill at the bottom; a wide screen shows it whole at the top.
  Widget _onMap(BuildContext context, MapMarks? marks, Widget canvas) {
    final map = _map;
    if (marks == null || map == null) return canvas;
    final now = _now;
    final steps = _briefingSteps(marks.statusOf);
    final needsYou = needsYouCount(map.items, now, statusOf: marks.statusOf);
    final playing = _briefing.playing;
    return LayoutBuilder(
      builder: (context, room) {
        final wide = room.maxWidth >= 720;
        final greeting = GreetingHeader(
          name: _name,
          now: now,
          needsYou: needsYou,
          canPlay: steps.isNotEmpty,
          onPlay: _playBriefing,
          folded: !wide,
        );
        final packed = _withPack ? _pack.pack.ids.where(_onCanvas).length : 0;
        final pill = packed > 0
            ? ReplyPackPill(count: packed, onOpen: _openPack)
            : null;
        return Stack(
          children: [
            Positioned.fill(child: canvas),
            if (wide && !playing)
              PositionedDirectional(top: 12, start: 12, child: greeting),
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 12,
              child: playing
                  ? BriefingBar(player: _briefing)
                  : wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (pill != null) ...[pill, const SizedBox(width: 12)],
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.bottomEnd,
                            child: GraphLegend(
                              statuses: {...marks.statusOf.values},
                              onMap: true,
                              folded: false,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (pill != null) ...[
                                pill,
                                const SizedBox(height: 8),
                              ],
                              greeting,
                            ],
                          ),
                        ),
                        const Spacer(),
                        GraphLegend(
                          statuses: {...marks.statusOf.values},
                          onMap: true,
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _searchField(BuildContext context) => TextField(
    key: const Key('graph-search'),
    controller: _search,
    onChanged: _onSearch,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      isDense: true,
      prefixIcon: const Icon(Icons.search, size: 20),
      hintText: words(
        context,
        'Search documents and names',
        '문서와 이름 검색',
        'Maghanap ng dokumento at pangalan',
      ),
    ),
  );

  Widget _viewMode(BuildContext context) => SegmentedButton<bool>(
    key: const Key('graph-view-mode'),
    showSelectedIcon: false,
    style: const ButtonStyle(
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    segments: [
      ButtonSegment(
        value: false,
        icon: const Icon(Icons.hub_outlined, size: 16),
        label: Text(words(context, 'Graph', '관계도', 'Graph')),
      ),
      ButtonSegment(
        value: true,
        icon: const Icon(Icons.view_list_outlined, size: 16),
        label: Text(words(context, 'List', '목록', 'Listahan')),
      ),
    ],
    selected: {_asList},
    onSelectionChanged: (picked) => setState(() => _asList = picked.first),
  );

  /// The groups the list shows its documents under, when the canvas draws them in groups.
  List<ListSection>? _listSections(BuildContext context) => _groups == null
      ? null
      : [
          for (final g in _groups!)
            ListSection(g.key, groupNameLabel(context, g.name), g.documentIds),
        ];
}

extension on CaseGraphPageState {
  /// Which document the local graph is around, how far it reaches, and the way back.
  Widget _localBar(BuildContext context) {
    final b = Brand.of(context);
    final center = _graph?.nodes
        .where((n) => n.key == _localCenter)
        .firstOrNull
        ?.name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  center == null
                      ? words(
                          context,
                          'Linked documents',
                          '연결된 문서',
                          'Mga kaugnay na dokumento',
                        )
                      : words(
                          context,
                          'Linked to $center',
                          '$center와(과) 연결된 문서',
                          'Kaugnay ng $center',
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
                ),
              ),
              TextButton.icon(
                onPressed: _backToAll,
                icon: const Icon(Icons.arrow_back, size: 16),
                label: Text(
                  words(
                    context,
                    'Back to all documents',
                    '전체 문서로 돌아가기',
                    'Bumalik sa lahat ng dokumento',
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                words(context, 'Steps away', '연결 단계', 'Layo'),
                style: TextStyle(fontSize: 13, color: b.muted),
              ),
              const SizedBox(width: 8),
              SegmentedButton<int>(
                key: const Key('graph-local-depth'),
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  for (final d in const [1, 2, 3])
                    ButtonSegment(value: d, label: Text('$d')),
                ],
                selected: {_localDepth},
                onSelectionChanged: (picked) =>
                    _showLocal(_localCenter!, picked.first),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a screen reader hears on the canvas: the counts, and that the list reads more easily.
String graphCanvasLabel(BuildContext context, DocumentGraph graph) => words(
  context,
  'Graph of ${graphCountLabel(context, graph)}. Switch to List to read them one by one.',
  '관계도: ${graphCountLabel(context, graph)}. 목록으로 바꾸면 하나씩 읽을 수 있습니다.',
  'Graph ng ${graphCountLabel(context, graph)}. Lumipat sa Listahan para basahin isa-isa.',
);

/// "12 documents, 18 links".
String graphCountLabel(BuildContext context, DocumentGraph graph) {
  final docs = graph.documentCount;
  final links = graph.linkCount;
  return words(
    context,
    '$docs ${docs == 1 ? 'document' : 'documents'}, '
        '$links ${links == 1 ? 'link' : 'links'}',
    '문서 $docs개, 연결 $links개',
    '$docs dokumento, $links ugnayan',
  );
}

/// The words for where the build is: "Reading documents (3 of 12)".
String graphStageLabel(
  BuildContext context,
  GraphProgress progress,
) => switch (progress.stage) {
  GraphStage.reading => words(
    context,
    'Reading documents (${progress.read} of ${progress.total - progress.failed})',
    '문서를 읽는 중 (${progress.total - progress.failed}개 중 ${progress.read}개)',
    'Binabasa ang mga dokumento (${progress.read} sa ${progress.total - progress.failed})',
  ),
  GraphStage.connecting => words(
    context,
    'Finding links between documents',
    '문서 사이의 연결을 찾는 중',
    'Hinahanap ang ugnayan ng mga dokumento',
  ),
  GraphStage.grouping => words(
    context,
    'Grouping documents',
    '관련 문서를 묶는 중',
    'Pinagpapangkat ang mga dokumento',
  ),
  GraphStage.empty || GraphStage.done => '',
};

class GraphBuilding extends StatelessWidget {
  const GraphBuilding({super.key, required this.progress});
  final GraphProgress progress;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            graphStageLabel(context, progress),
            style: TextStyle(fontSize: 13, color: b.text),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 4,
              color: b.accent,
              backgroundColor: b.line,
              semanticsLabel: graphStageLabel(context, progress),
            ),
          ),
        ],
      ),
    );
  }
}

/// The opening "Reading your case" circle, as the web client's opening orb: it holds while the
/// first load and layout run, so the graph never shows half drawn.
class GraphOpeningOrb extends StatelessWidget {
  const GraphOpeningOrb({super.key});

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final title = words(
      context,
      'Reading your case',
      '사건 자료를 읽는 중',
      'Binabasa ang iyong kaso',
    );
    return Center(
      child: Semantics(
        liveRegion: true,
        label: title,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Orb(size: 112),
              const SizedBox(height: 18),
              Text(title, style: display(18).copyWith(color: b.text)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: b.muted),
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// The canvas's margin when it fits the graph, and the step its room is rounded down to, so the
/// groups aren't spaced again for every pixel the screen moves.
const _fitMargin = 24.0;
const _roomStep = 40.0;

/// How far a group's name sits over its circle.
const _pillLift = 8.0;

/// A group's name pill as the canvas draws it.
Size _pillSize(BuildContext context, String label) {
  final painter = TextPainter(
    text: TextSpan(
      text: label,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 180);
  return Size(painter.width + 20, painter.height + 8);
}

/// The documents laid out in their groups, ready for the canvas.
class _Arranged {
  const _Arranged({
    required this.positions,
    required this.labels,
    this.cardGroups = const [],
    this.pitch,
    this.frame,
    this.timeline,
  });
  final Map<String, Offset> positions;
  final List<GraphGroupLabel> labels;

  /// By date's timeline under the groups; null for the other groupings.
  final Timeline? timeline;

  /// Each group's documents and centre, for its cards' cluster.
  final List<CardGroup> cardGroups;
  final double? pitch;
  final Rect? frame;
}
