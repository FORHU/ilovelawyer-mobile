import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../design_system/brand_sheet.dart';
import '../../design_system/load_states.dart';
import '../../design_system/theme.dart';
import '../cases/case_repository.dart';
import '../cases/client_shell.dart';

/// The case Home shows: the one the client picked with the switcher while it is still active,
/// else the active case changed most recently; null with none.
ClientCase? homeCase(List<ClientCase> cases, {String? chosen}) {
  if (cases.isEmpty) return null;
  if (chosen != null) {
    final picked = cases.where((c) => c.id == chosen).firstOrNull;
    if (picked != null) return picked;
  }
  final sorted = [...cases]
    ..sort((a, b) {
      final x = a.updatedAt, y = b.updatedAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
  return sorted.first;
}

const homeChoiceKey = 'ilovelawyer.home-case.v1';

/// The case the client picked for Home with the switcher, kept on the phone. Where the phone's
/// storage can't be reached, it lasts until the app closes.
class HomeChoice extends ChangeNotifier {
  HomeChoice({this.stored = true});

  /// Whether to read and keep the choice in the phone's storage; tests keep it in memory.
  final bool stored;

  String? _id;
  Future<void>? _restoring;

  String? get id => _id;

  /// Reads what this phone kept, once.
  Future<void> restore() => _restoring ??= _restore();

  Future<void> _restore() async {
    if (!stored) return;
    try {
      final store = await SharedPreferences.getInstance();
      _id = store.getString(homeChoiceKey) ?? _id;
    } catch (_) {
      // Storage unavailable: Home shows the latest case.
    }
  }

  set id(String? value) {
    if (value == _id) return;
    _id = value;
    notifyListeners();
    if (!stored) return;
    SharedPreferences.getInstance()
        .then(
          (store) => value == null
              ? store.remove(homeChoiceKey)
              : store.setString(homeChoiceKey, value),
        )
        .ignore();
  }
}

/// The phone's Home choice, shared by Home and the cases list.
final homeChoice = HomeChoice();

/// The Home tab: the graph of the client's Home case inside the four tabs, or, with no case yet,
/// a way to tell us what happened. With more than one active case, the graph's title switches.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repo,
    required this.tenant,
    required this.graph,
    this.openClient,
    this.onHomeCase,
    this.choice,
  });
  final CaseRepository repo;
  final String tenant;

  /// The case's graph screen, shown as Home. [switchCase] opens the case switcher; null with only
  /// one active case.
  final Widget Function(ClientCase item, VoidCallback? switchCase) graph;
  final Future<bool> Function(Uri)? openClient;

  /// Told which case Home shows (null with none), so a link to its graph can open Home.
  final ValueChanged<String?>? onHomeCase;

  /// Where the picked case is kept; the phone's own ([homeChoice]) when null.
  final HomeChoice? choice;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<({ClientCase? shown, List<ClientCase> all})> latest = load();

  HomeChoice get _choice => widget.choice ?? homeChoice;

  /// The case Home shows now, to tell whether the stored choice changes it.
  String? _shownId;

  Future<({ClientCase? shown, List<ClientCase> all})> load() async {
    final all = await widget.repo.list();
    final found = homeCase(all, chosen: _choice.id);
    _shownId = found?.id;
    widget.onHomeCase?.call(found?.id);
    return (shown: found, all: all);
  }

  void reload() {
    final next = load();
    if (mounted) {
      setState(() {
        latest = next;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.repo.addListener(reload);
    // Read in the background, as the graph's own choices are: the phone answers long before the
    // cases list does. A load still running reads the choice when the list comes back; one already
    // shown is redone only when the choice names another case.
    _choice.restore().then((_) {
      final id = _choice.id, shown = _shownId;
      if (mounted && id != null && shown != null && id != shown) reload();
    }).ignore();
  }

  @override
  void dispose() {
    widget.repo.removeListener(reload);
    super.dispose();
  }

  Future<void> _switch(List<ClientCase> all, ClientCase shown) async {
    final picked = await showBrandSheet<ClientCase>(
      context,
      page: SheetPage(
        title: label(context, 'Your cases', '내 사건'),
        body: (context) => CaseSwitcherList(
          cases: all,
          current: shown.id,
          onPick: (c) => Navigator.of(context).pop(c),
        ),
      ),
    );
    if (picked == null || picked.id == shown.id || !mounted) return;
    _choice.id = picked.id;
    reload();
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<({ClientCase? shown, List<ClientCase> all})>(
    future: latest,
    builder: (context, snap) {
      final item = snap.data?.shown;
      final all = snap.data?.all ?? const <ClientCase>[];
      final done = snap.connectionState == ConnectionState.done;
      // With a case, the graph screen brings its own bar.
      if (done && !snap.hasError && item != null) {
        return ClientShell(
          tenant: widget.tenant,
          current: ClientTab.home,
          openClient: widget.openClient,
          fabLift: 76,
          body: KeyedSubtree(
            key: ValueKey('home-${item.id}'),
            child: widget.graph(
              item,
              all.length > 1 ? () => _switch(all, item) : null,
            ),
          ),
        );
      }
      final Widget body;
      if (!done) {
        body = LoadingNote(message: label(context, 'Loading…', '불러오는 중…'));
      } else if (snap.hasError) {
        body = LoadError(
          title: label(
            context,
            'Could not load your cases.',
            '사건을 불러오지 못했습니다.',
          ),
          hint: label(
            context,
            'Check your connection, then try again. Nothing you added is lost.',
            '인터넷 연결을 확인한 뒤 다시 시도해 주세요. 추가한 내용은 그대로 있습니다.',
          ),
          retryLabel: label(context, 'Try again', '다시 시도'),
          onRetry: reload,
        );
      } else {
        body = Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: EmptyCard(
                key: const Key('home-empty'),
                icon: Icons.auto_stories_outlined,
                title: label(
                  context,
                  'Your case starts with your story',
                  '사건은 이야기에서 시작됩니다',
                ),
                message: label(
                  context,
                  'Say or write what happened, in your own words. We turn it into a case you can build on.',
                  '무슨 일이 있었는지 편하게 말하거나 적어 주세요. 그 내용으로 사건을 만들어 드립니다.',
                ),
                actionLabel: label(
                  context,
                  'Tell us what happened',
                  '무슨 일이 있었는지 알려 주세요',
                ),
                onAction: () => context.push('/cases/new'),
              ),
            ),
          ),
        );
      }
      return ClientShell(
        tenant: widget.tenant,
        current: ClientTab.home,
        openClient: widget.openClient,
        backgroundColor: Brand.of(context).paper,
        appBar: const ClientHeader(),
        body: body,
      );
    },
  );
}

/// The switcher's list: each active case with its progress, the one Home shows ticked.
class CaseSwitcherList extends StatelessWidget {
  const CaseSwitcherList({
    super.key,
    required this.cases,
    required this.current,
    required this.onPick,
  });
  final List<ClientCase> cases;
  final String current;
  final ValueChanged<ClientCase> onPick;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in cases)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: c.id == current ? b.accentSoft : b.panel,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: Key('switch-case-${c.id}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => onPick(c),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: display(17).copyWith(color: b.text),
                            ),
                            if (c.progress case final p? when p.total > 0) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: LinearProgressIndicator(
                                  value: (p.done / p.total).clamp(0.0, 1.0),
                                  minHeight: 5,
                                  color: b.accent,
                                  backgroundColor: b.sunk,
                                  semanticsLabel: label(
                                    context,
                                    '${p.done} of ${p.total} steps done',
                                    '${p.total}단계 중 ${p.done}단계 완료',
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        c.id == current
                            ? Icons.check_circle
                            : Icons.chevron_right,
                        color: c.id == current ? b.accent : b.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
