import 'package:flutter/widgets.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// The Sentry project's DSN. Empty (local runs, tests, builds without it) leaves Sentry off.
const sentryDsn = String.fromEnvironment('SENTRY_DSN');

/// Starts the app, reporting crashes and unhandled errors to Sentry when [sentryDsn] is set.
Future<void> runWithErrorReporting(Widget Function() app) async {
  if (sentryDsn.isEmpty) {
    runApp(app());
    return;
  }
  await SentryFlutter.init((options) {
    options.dsn = sentryDsn;
    options.environment = const String.fromEnvironment(
      'CLIENT_WEB_TIER',
      defaultValue: 'dev',
    );
    // Clients write about their legal matters: no IP, cookies, request bodies,
    // screenshots or replays. Errors carry the stack trace and breadcrumbs only.
    options.sendDefaultPii = false;
    options.attachScreenshot = false;
    options.attachViewHierarchy = false;
    options.maxRequestBodySize = MaxRequestBodySize.never;
    options.tracesSampleRate = 0.2;
  }, appRunner: () => runApp(SentryWidget(child: app())));
}

/// Records route changes as breadcrumbs and navigation transactions.
final sentryNavigatorObserver = SentryNavigatorObserver();
