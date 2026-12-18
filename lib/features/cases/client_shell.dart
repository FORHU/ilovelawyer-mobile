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

class ClientTabs extends StatelessWidget {
  const ClientTabs({
    super.key,
    required this.tenant,
    required this.settings,
    this.lawyers = false,
    required this.openClient,
  });
  final String tenant;
  final bool settings, lawyers;
  final Future<bool> Function(Uri) openClient;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: Brand.of(context).line)),
    ),
    child: _tabs(context),
  );

  Widget _tabs(BuildContext context) => NavigationBar(
    height: 66,
    selectedIndex: settings
        ? (tenant == 'PH' ? 1 : 2)
        : lawyers && tenant != 'PH'
        ? 1
        : 0,
    onDestinationSelected: (index) {
      if (index == 0) {
        context.go('/cases');
      } else if (tenant != 'PH' && index == 1) {
        context.go('/lawyers');
      } else {
        context.go('/settings');
      }
    },
    destinations: [
      NavigationDestination(
        icon: const Icon(Icons.folder_outlined),
        label: label(context, 'Cases', '사건'),
      ),
      if (tenant != 'PH')
        NavigationDestination(
          icon: const Icon(Icons.search),
          label: label(context, 'Find a lawyer', '변호사 찾기'),
        ),
      NavigationDestination(
        icon: const Icon(Icons.settings_outlined),
        label: label(context, 'Settings', '설정'),
      ),
    ],
  );
}

class ClientSettings extends StatelessWidget {
  const ClientSettings({
    super.key,
    required this.tenant,
    required this.openClient,
    required this.signOut,
  });
  final String tenant;
  final Future<bool> Function(Uri) openClient;
  final VoidCallback signOut;
  @override
  Widget build(BuildContext context) {
    final groups = <String, List<(String, String, IconData)>>{
      label(context, 'Preferences', '환경 설정'): [
        ('profile', label(context, 'Profile', '프로필'), Icons.person_outline),
        if (tenant == 'KR')
          ('language', label(context, 'Language', '언어'), Icons.language),
        (
          'appearance',
          label(context, 'Appearance', '화면 설정'),
          Icons.desktop_windows_outlined,
        ),
      ],
      label(context, 'Privacy & terms', '개인정보 및 약관'): [
        ('ai-use', label(context, 'AI use', 'AI 이용'), Icons.shield_outlined),
        (
          tenant == 'KR' ? 'terms' : 'legal',
          label(context, 'Terms & privacy', '약관 및 개인정보'),
          Icons.description_outlined,
        ),
        if (tenant != 'KR')
          (
            'terms',
            tenant == 'PH'
                ? 'Complaint or privacy request'
                : 'Make a data protection complaint',
            Icons.edit_outlined,
          ),
      ],
      label(context, 'Account access', '계정 관리'): [
        if (tenant != 'KR')
          ('connected-accounts', 'Connected accounts', Icons.link),
        ('account', label(context, 'Account', '계정'), Icons.key_outlined),
      ],
      label(context, 'Help', '도움말'): [
        (
          'support',
          label(context, 'Help and support', '도움말 및 고객지원'),
          Icons.support_agent,
        ),
      ],
    };
    return Scaffold(
      appBar: ClientHeader(
        actions: [
          IconButton(
            onPressed: signOut,
            tooltip: label(context, 'Sign out', '로그아웃'),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      bottomNavigationBar: ClientTabs(
        tenant: tenant,
        settings: true,
        openClient: openClient,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        children: [
          Semantics(
            header: true,
            child: Text(
              label(context, 'Settings', '설정'),
              style: display(40).copyWith(color: Brand.of(context).text),
            ),
          ),
          const SizedBox(height: 10),
          for (final group in groups.entries) ...[
            Eyebrow(
              group.key,
              padding: const EdgeInsets.fromLTRB(2, 18, 0, 10),
            ),
            BrandPanel(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final (i, item) in group.value.indexed) ...[
                      if (i > 0) const Divider(height: 1, indent: 52),
                      ListTile(
                        minTileHeight: 56,
                        leading: Icon(item.$3, size: 20),
                        title: Text(
                          item.$2,
                          style: const TextStyle(fontSize: 15),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: Brand.of(context).muted,
                        ),
                        onTap: () => context.push(
                          item.$1 == 'support'
                              ? '/support?from=/settings'
                              : '/settings?section=${item.$1}',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
