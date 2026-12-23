import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design_system/load_states.dart';
import '../../design_system/theme.dart';
import '../cases/case_repository.dart';
import '../cases/client_shell.dart';

/// The case Home shows: the active case changed most recently, or null with none.
ClientCase? homeCase(List<ClientCase> cases) {
  if (cases.isEmpty) return null;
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

/// The Home tab: the graph of the client's latest active case inside the four tabs, or, with
/// no case yet, a way to tell us what happened.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repo,
    required this.tenant,
    required this.graph,
    this.openClient,
    this.onHomeCase,
  });
  final CaseRepository repo;
  final String tenant;

  /// The case's graph screen, shown as Home.
  final Widget Function(ClientCase item) graph;
  final Future<bool> Function(Uri)? openClient;

  /// Told which case Home shows (null with none), so a link to its graph can open Home.
  final ValueChanged<String?>? onHomeCase;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<ClientCase?> latest = load();

  Future<ClientCase?> load() async {
    final found = homeCase(await widget.repo.list());
    widget.onHomeCase?.call(found?.id);
    return found;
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
  }

  @override
  void dispose() {
    widget.repo.removeListener(reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ClientCase?>(
    future: latest,
    builder: (context, snap) {
      final item = snap.data;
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
            child: widget.graph(item),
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
