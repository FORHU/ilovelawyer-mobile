import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_socket.dart';
import '../../design_system/orb.dart';
import '../../design_system/theme.dart';

/// Case chat answers that arrived while their case's Interview wasn't open.
///
/// Each one shows the answer-ready card once and keeps a red dot on that case's Interview tab
/// until the Interview is opened.
class AnswerAlerts extends ChangeNotifier {
  AnswerAlerts({required this.isOpen, this.titleOf});

  /// Whether the client is looking at this case's answers right now.
  final bool Function(String caseId) isOpen;

  /// The case's name for the card; null when it can't be found.
  final Future<String?> Function(String caseId)? titleOf;

  final _unread = <String>{};
  StreamSubscription<LiveEvent>? _events;

  /// The card on screen: the case and, once known, its name.
  ({String caseId, String? title})? card;

  /// Follows a live event stream for `chat:done`.
  void listen(Stream<LiveEvent> events) {
    _events?.cancel();
    _events = events.listen((e) {
      if (e.name != 'chat:done') return;
      final id = e.data['caseId'];
      if (id is String && id.isNotEmpty) unawaited(answered(id));
    });
  }

  /// An answer for [caseId] is ready.
  Future<void> answered(String caseId) async {
    if (isOpen(caseId)) return;
    _unread.add(caseId);
    card = (caseId: caseId, title: null);
    notifyListeners();
    String? title;
    try {
      title = await titleOf?.call(caseId);
    } catch (_) {}
    if (title != null && card?.caseId == caseId && card?.title == null) {
      card = (caseId: caseId, title: title);
      notifyListeners();
    }
  }

  /// Whether [caseId]'s Interview tab carries the red dot.
  bool unread(String caseId) => _unread.contains(caseId);

  /// The client opened [caseId]'s answers: the dot and its card go.
  void opened(String caseId) {
    final changed = _unread.remove(caseId) | (card?.caseId == caseId);
    if (card?.caseId == caseId) card = null;
    if (changed) notifyListeners();
  }

  /// × on the card: the card goes, the dot stays until the Interview is opened.
  void dismiss() {
    if (card == null) return;
    card = null;
    notifyListeners();
  }

  /// Signing out forgets everything.
  void clear() {
    if (_unread.isEmpty && card == null) return;
    _unread.clear();
    card = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }
}

/// Gives the screens below it the answer alerts.
class AnswerAlertsScope extends InheritedNotifier<AnswerAlerts> {
  const AnswerAlertsScope({
    super.key,
    required AnswerAlerts alerts,
    required super.child,
  }) : super(notifier: alerts);

  /// The alerts, rebuilding [context] when they change; null where the app runs without them.
  static AnswerAlerts? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AnswerAlertsScope>()?.notifier;
}

/// “Your answer is ready”, on top of whatever screen is open, with Open and ×.
class AnswerReadyCard extends StatelessWidget {
  const AnswerReadyCard({super.key, this.open});

  /// Opens the case's Interview. Defaults to the router.
  final void Function(String caseId)? open;

  @override
  Widget build(BuildContext context) {
    final alerts = AnswerAlertsScope.maybeOf(context);
    final card = alerts?.card;
    if (alerts == null || card == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    String t(String en, String kr) => ko ? kr : en;
    final heading = t('Your answer is ready', '답변이 준비되었습니다');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Material(
          key: const Key('answer-ready-card'),
          color: b.panel,
          elevation: 6,
          shadowColor: Colors.black26,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: b.line),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(
              children: [
                const Orb(size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        heading,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: b.text,
                        ),
                      ),
                      if (card.title case final title?)
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: b.muted),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('answer-ready-open'),
                  style: TextButton.styleFrom(foregroundColor: b.accent),
                  onPressed: () {
                    final id = card.caseId;
                    alerts.opened(id);
                    if (open != null) {
                      open!(id);
                    } else {
                      context.go('/cases/${Uri.encodeComponent(id)}');
                    }
                  },
                  child: Text(t('Open', '열기')),
                ),
                IconButton(
                  key: const Key('answer-ready-close'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: alerts.dismiss,
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
