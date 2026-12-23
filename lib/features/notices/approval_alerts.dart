import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../design_system/theme.dart';
import '../cases/case_repository.dart' show CaseRequest;

// The KR client's consultation alerts, as the web header's bell shows them
// (components/shell/consultation-alerts.tsx, lib/lawyer-requests/approval-alerts.ts): a lawyer
// approved a consultation request, and the alert opens the case's Lawyer tab. Push to the phone
// comes later; until then the bell checks every minute and when the app comes back.

const approvalAlertType = 'KR_CONSULTATION_APPROVED';

class ApprovalAlert {
  const ApprovalAlert({
    required this.id,
    required this.title,
    required this.message,
    required this.link,
    required this.isRead,
    required this.createdAt,
  });
  final String id, title, message;
  final String? link;
  final bool isRead;
  final DateTime? createdAt;

  static ApprovalAlert? from(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    return ApprovalAlert(
      id: raw['id'] as String,
      title: text('title'),
      message: text('message'),
      link: raw['link'] is String ? raw['link'] as String : null,
      isRead: raw['isRead'] == true,
      createdAt: DateTime.tryParse(text('createdAt'))?.toLocal(),
    );
  }
}

typedef AlertPage = ({List<ApprovalAlert> alerts, String? next});

/// The alert refers to the client's original case. Only that page of the app is opened.
String? approvalCaseHref(String? link) =>
    link != null &&
        RegExp(r'^/cases/[A-Za-z0-9_-]+\?tab=lawyer$').hasMatch(link)
    ? link
    : null;

/// The signed-in KR client's alerts: whether one is unread, a page of them, and marking one read.
class ApprovalAlerts extends ChangeNotifier {
  ApprovalAlerts(this._request, {this.every = const Duration(seconds: 60)});
  final CaseRequest _request;
  final Duration every;
  String? _account;
  Timer? _poll;
  AppLifecycleListener? _life;
  bool _unread = false;
  int _generation = 0;

  /// Set only for a signed-in KR client.
  String? get account => _account;
  bool get unread => _unread;

  /// Follows the session: the bell shows for a KR client and goes on sign-out.
  void sync(String? account, {required bool kr}) {
    final next = kr ? account : null;
    if (next == _account) return;
    _generation++;
    _account = next;
    _unread = false;
    _poll?.cancel();
    _poll = null;
    _life?.dispose();
    _life = null;
    notifyListeners();
    if (next == null) return;
    _poll = Timer.periodic(every, (_) => refresh());
    _life = AppLifecycleListener(onResume: refresh);
    refresh();
  }

  Future<AlertPage> page({String? cursor, bool unreadOnly = false}) async {
    final query = Uri(
      queryParameters: {
        'type': approvalAlertType,
        'limit': unreadOnly ? '1' : '20',
        'cursor': ?cursor,
        if (unreadOnly) 'unreadOnly': 'true',
      },
    ).query;
    final data = await _request('GET', '/notifications?$query');
    final rows = data is Map && data['notifications'] is List
        ? data['notifications'] as List
        : const [];
    final next = data is Map ? data['nextCursor'] : null;
    return (
      alerts: [for (final row in rows) ?ApprovalAlert.from(row)],
      next: next is String && next.isNotEmpty ? next : null,
    );
  }

  /// Whether an unread alert is waiting, for the dot on the bell.
  Future<void> refresh() async {
    final generation = _generation;
    if (_account == null) return;
    try {
      final found = (await page(unreadOnly: true)).alerts.isNotEmpty;
      if (generation != _generation || found == _unread) return;
      _unread = found;
      notifyListeners();
    } catch (_) {
      /* Checked again at the next minute. */
    }
  }

  /// Marks the alert read and gives the page it opens, if any.
  Future<String?> open(ApprovalAlert alert) async {
    if (!alert.isRead) {
      await _request(
        'PUT',
        '/notifications/${Uri.encodeComponent(alert.id)}/read',
      );
      unawaited(refresh());
    }
    return approvalCaseHref(alert.link);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _life?.dispose();
    super.dispose();
  }
}

class ApprovalAlertsScope extends InheritedNotifier<ApprovalAlerts> {
  const ApprovalAlertsScope({
    super.key,
    required ApprovalAlerts alerts,
    required super.child,
  }) : super(notifier: alerts);

  static ApprovalAlerts? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ApprovalAlertsScope>()
      ?.notifier;
}

/// The bell in the app bar, with a dot while an alert is unread. Shows only for a KR client.
class ApprovalBell extends StatelessWidget {
  const ApprovalBell({super.key});

  @override
  Widget build(BuildContext context) {
    final alerts = ApprovalAlertsScope.maybeOf(context);
    if (alerts == null || alerts.account == null) {
      return const SizedBox.shrink();
    }
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    String t(String en, String kr) => ko ? kr : en;
    final unread = alerts.unread;
    return IconButton(
      key: const Key('approval-bell'),
      tooltip: unread
          ? t('Consultation alerts, unread', '상담 알림, 읽지 않은 알림 있음')
          : t('Consultation alerts', '상담 알림'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.75,
          child: ApprovalAlertList(alerts: alerts, korean: ko),
        ),
      ),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_none_outlined),
          if (unread)
            Positioned(
              right: 1,
              top: 1,
              child: Container(
                key: const Key('approval-bell-dot'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Brand.of(context).accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The alerts, newest first, 20 at a time. Pressing one marks it read and opens its case.
class ApprovalAlertList extends StatefulWidget {
  const ApprovalAlertList({
    super.key,
    required this.alerts,
    required this.korean,
  });
  final ApprovalAlerts alerts;
  final bool korean;
  @override
  State<ApprovalAlertList> createState() => _ApprovalAlertListState();
}

class _ApprovalAlertListState extends State<ApprovalAlertList> {
  final rows = <ApprovalAlert>[];
  String? next;
  bool loading = true, loadFailed = false, opening = false, openFailed = false;

  String t(String en, String kr) => widget.korean ? kr : en;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      loadFailed = false;
    });
    try {
      final got = await widget.alerts.page(cursor: next);
      if (!mounted) return;
      setState(() {
        rows.addAll(got.alerts);
        next = got.next;
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadFailed = true;
      });
    }
  }

  Future<void> select(ApprovalAlert alert) async {
    setState(() {
      opening = true;
      openFailed = false;
    });
    try {
      final href = await widget.alerts.open(alert);
      if (!mounted) return;
      final i = rows.indexWhere((r) => r.id == alert.id);
      setState(() {
        opening = false;
        if (i >= 0) {
          rows[i] = ApprovalAlert(
            id: alert.id,
            title: alert.title,
            message: alert.message,
            link: alert.link,
            isRead: true,
            createdAt: alert.createdAt,
          );
        }
      });
      if (href != null) {
        final router = GoRouter.of(context);
        Navigator.of(context).pop();
        router.push(href);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        opening = false;
        openFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ListView(
      key: const Key('approval-alerts'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(t('Consultation alerts', '상담 알림'), style: display(22)),
        const SizedBox(height: 12),
        for (final alert in rows)
          InkWell(
            key: ValueKey('approval-alert-${alert.id}'),
            onTap: opening ? null : () => select(alert),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: b.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(alert.message, style: TextStyle(color: b.muted)),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (alert.createdAt != null)
                        DateFormat.yMMMd(
                          locale,
                        ).add_jm().format(alert.createdAt!),
                      if (!alert.isRead) t('Unread alert', '읽지 않음'),
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: b.muted),
                  ),
                ],
              ),
            ),
          ),
        if (loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(t('Loading…', '불러오는 중…')),
          )
        else if (loadFailed) ...[
          Text(t('Couldn’t load consultation alerts.', '상담 알림을 불러오지 못했습니다.')),
          TextButton(
            key: const Key('approval-alerts-retry'),
            onPressed: load,
            child: Text(t('Try again', '다시 시도')),
          ),
        ] else if (rows.isEmpty)
          Text(t('No consultation alerts yet.', '아직 상담 알림이 없습니다.'))
        else if (next != null)
          TextButton(
            key: const Key('approval-alerts-more'),
            onPressed: load,
            child: Text(t('Show more', '더 보기')),
          ),
        if (openFailed)
          Text(
            t(
              'Couldn’t open this alert. Try again.',
              '알림을 열지 못했습니다. 다시 시도하세요.',
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
