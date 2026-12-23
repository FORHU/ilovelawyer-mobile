import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/theme.dart';
import '../notices/approval_alerts.dart';

const webGold = gold;
bool korean(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ko';
String label(BuildContext context, String en, String ko) =>
    korean(context) ? ko : en;

class ClientHeader extends StatelessWidget implements PreferredSizeWidget {
  const ClientHeader({super.key, this.actions = const []});
  final List<Widget> actions;
  @override
  Size get preferredSize => const Size.fromHeight(54);
  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    titleSpacing: 18,
    title: const BrandLockup(),
    actions: [...actions, const ApprovalBell(), const SizedBox(width: 6)],
  );
}

/// The four places at the bottom of the signed-in app, in the order they show.
enum ClientTab {
  home('/home'),
  cases('/cases'),
  lawyers('/lawyers'),
  account('/settings');

  const ClientTab(this.path);

  /// Where the tab goes.
  final String path;
}

/// Home · Cases · Find a lawyer · Account, on every site. The open tab is told by its gold
/// icon and label and a gold dot under the label, as the design draws it.
class ClientTabs extends StatelessWidget {
  const ClientTabs({
    super.key,
    required this.tenant,
    required this.current,
    this.openClient,
  });
  final String tenant;

  /// The open tab; null on a screen that sits under the tabs without being one of them.
  final ClientTab? current;
  final Future<bool> Function(Uri)? openClient;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final selected = current?.index;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: b.line)),
      ),
      child: Stack(
        children: [
          NavigationBar(
            key: const Key('client-tabs'),
            height: 66,
            // NavigationBar needs a selection; with none, nothing is drawn as chosen.
            selectedIndex: selected ?? 0,
            onDestinationSelected: (i) => context.go(ClientTab.values[i].path),
            destinations: [
              for (final tab in ClientTab.values)
                NavigationDestination(
                  key: Key('tab-${tab.name}'),
                  icon: Icon(
                    _icon(tab),
                    color: selected == null ? b.muted : null,
                  ),
                  selectedIcon: Icon(
                    _icon(tab, filled: selected != null),
                    color: selected == null ? b.muted : null,
                  ),
                  label: _label(context, tab),
                ),
            ],
          ),
          if (selected != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: Alignment(
                    -1 + (2 * selected + 1) / ClientTab.values.length,
                    1,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Container(
                      key: const Key('client-tab-dot'),
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: b.accent,
                        shape: BoxShape.circle,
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

  static IconData _icon(ClientTab tab, {bool filled = false}) => switch (tab) {
    ClientTab.home => filled ? Icons.home : Icons.home_outlined,
    ClientTab.cases => filled ? Icons.folder : Icons.folder_outlined,
    ClientTab.lawyers => filled ? Icons.person_search : Icons.search,
    ClientTab.account => filled ? Icons.person : Icons.person_outline,
  };

  static String _label(BuildContext context, ClientTab tab) => switch (tab) {
    ClientTab.home => label(context, 'Home', '홈'),
    ClientTab.cases => label(context, 'Cases', '사건'),
    ClientTab.lawyers => label(context, 'Find a lawyer', '변호사 찾기'),
    ClientTab.account => label(context, 'Account', '계정'),
  };
}

/// The round gold “+” that starts a new case, story first. Shown on Home and Cases.
class NewCaseButton extends StatelessWidget {
  const NewCaseButton({super.key});
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return SizedBox.square(
      dimension: 54,
      child: FloatingActionButton(
        key: const Key('new-case-button'),
        heroTag: 'new-case',
        tooltip: label(context, 'New case', '새 사건'),
        onPressed: () => context.push('/cases/new'),
        backgroundColor: b.highlight,
        foregroundColor: const Color(0xff15130f),
        elevation: 2,
        highlightElevation: 4,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, size: 28),
      ),
    );
  }
}

/// The signed-in app's frame: the four tabs at the bottom and the new-case button on Home and
/// Cases.
class ClientShell extends StatelessWidget {
  const ClientShell({
    super.key,
    required this.tenant,
    required this.current,
    required this.body,
    this.appBar,
    this.openClient,
    this.backgroundColor,
    this.fabLift = 0,
  });
  final String tenant;
  final ClientTab? current;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Future<bool> Function(Uri)? openClient;
  final Color? backgroundColor;

  /// How far above its usual place the new-case button sits, to clear a chat bar.
  final double fabLift;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: backgroundColor,
    appBar: appBar,
    floatingActionButtonLocation: fabLift == 0 ? null : _LiftedFab(fabLift),
    floatingActionButton:
        current == ClientTab.home || current == ClientTab.cases
        ? const NewCaseButton()
        : null,
    bottomNavigationBar: ClientTabs(
      tenant: tenant,
      current: current,
      openClient: openClient,
    ),
    body: body,
  );
}

class _LiftedFab extends StandardFabLocation
    with FabEndOffsetX, FabFloatOffsetY {
  const _LiftedFab(this.lift);
  final double lift;
  @override
  double getOffsetY(
    ScaffoldPrelayoutGeometry scaffoldGeometry,
    double adjustment,
  ) => super.getOffsetY(scaffoldGeometry, adjustment) - lift;
}
