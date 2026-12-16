import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_removal.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A CaseRepository over a scripted API: [answers] by "METHOD path", recording each call.
class Api {
  Api([Map<String, Object?>? answers]) : answers = answers ?? {};
  final Map<String, Object?> answers;
  final calls = <(String, String, Object?)>[];
  late final repo = CaseRepository((method, path, {body}) async {
    calls.add((method, path, body));
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    return answer;
  });
  List<String> get sent => [for (final c in calls) '${c.$1} ${c.$2}'];
}

List<Object?> asList((String, String, Object?) c) => [c.$1, c.$2, c.$3];

Widget host(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: child)),
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openMenu(WidgetTester tester) =>
    tap(tester, find.byIcon(Icons.more_horiz));

CaseActionsMenu menu(
  Api api,
  String tenant, {
  bool archived = false,
  VoidCallback? onRemoved,
  VoidCallback? onOpenLawyerTab,
}) => CaseActionsMenu(
  repo: api.repo,
  tenant: tenant,
  caseId: 'c1',
  title: 'Unpaid wages',
  archived: archived,
  onRemoved: onRemoved,
  onOpenLawyerTab: onOpenLawyerTab,
);

void main() {
  for (final tenant in ['UK', 'PH']) {
    testWidgets(
      '$tenant deletes a case with a 30-day restore period, or now when chosen',
      (tester) async {
        final api = Api();
        var removed = 0;
        await tester.pumpWidget(
          host(menu(api, tenant, onRemoved: () => removed++)),
        );
        await openMenu(tester);
        expect(find.text('Archive case'), findsOneWidget);
        await tap(tester, find.text('Delete case'));
        expect(find.textContaining('30 days to restore'), findsOneWidget);
        expect(
          find.textContaining('open lawyer request'),
          tenant == 'PH' ? findsNothing : findsOneWidget,
        );
        await tap(tester, find.widgetWithText(FilledButton, 'Delete case'));
        expect(asList(api.calls.single), ['DELETE', '/client/cases/c1', null]);
        expect(find.textContaining('pending deletion'), findsOneWidget);

        await openMenu(tester);
        await tap(tester, find.text('Delete case'));
        await tap(tester, find.byKey(const ValueKey('delete-now')));
        await tap(tester, find.widgetWithText(FilledButton, 'Delete now'));
        expect(asList(api.calls.last), [
          'DELETE',
          '/client/cases/c1?now=true',
          {'confirm': true},
        ]);
        expect(find.text('Case deleted.'), findsOneWidget);
        expect(removed, 2);
      },
    );
  }

  testWidgets('UK archives and restores a case', (tester) async {
    final api = Api();
    await tester.pumpWidget(host(menu(api, 'UK')));
    await openMenu(tester);
    await tap(tester, find.text('Archive case'));
    await tap(tester, find.widgetWithText(FilledButton, 'Archive case'));
    expect(api.sent, ['POST /client/cases/c1/archive']);
    expect(find.textContaining('Case archived'), findsOneWidget);

    await tester.pumpWidget(host(menu(api, 'UK', archived: true)));
    await openMenu(tester);
    await tap(tester, find.text('Restore case'));
    expect(api.sent.last, 'POST /client/cases/c1/unarchive');
    expect(find.text('Case restored.'), findsOneWidget);
  });

  testWidgets(
    'KR offers Delete only on an archived case, and deletes it for good',
    (tester) async {
      final api = Api();
      await tester.pumpWidget(host(menu(api, 'KR')));
      await openMenu(tester);
      expect(find.text('Archive case'), findsOneWidget);
      expect(find.text('Delete case'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await tester.pumpWidget(host(menu(api, 'KR', archived: true)));
      await openMenu(tester);
      expect(find.text('Restore case'), findsOneWidget);
      await tap(tester, find.text('Delete case'));
      expect(find.textContaining('permanently deleted'), findsOneWidget);
      expect(find.byKey(const ValueKey('delete-now')), findsNothing);
      await tap(tester, find.text('Yes, delete'));
      expect(asList(api.calls.single), [
        'DELETE',
        '/client/cases/c1?now=true',
        {'confirm': true},
      ]);
    },
  );

  testWidgets(
    'KR says a case with an open lawyer request can’t be archived, in Korean, and sends no archive',
    (tester) async {
      final api = Api({
        'GET /client/lawyer-requests?caseId=c1&limit=5': {
          'data': [
            {'status': 'WITHDRAWN'},
            {'status': 'PENDING'},
          ],
        },
      });
      var lawyerTab = false;
      await tester.pumpWidget(
        host(
          menu(api, 'KR', onOpenLawyerTab: () => lawyerTab = true),
          locale: const Locale('ko'),
        ),
      );
      await openMenu(tester);
      await tap(tester, find.text('사건 보관'));
      expect(find.text('이 사건은 보관할 수 없습니다'), findsOneWidget);
      expect(find.textContaining('변호사의 답변을 기다리는 요청'), findsOneWidget);
      await tap(tester, find.text('변호사 탭 열기'));
      expect(lawyerTab, true);
      expect(api.sent, ['GET /client/lawyer-requests?caseId=c1&limit=5']);
    },
  );

  testWidgets(
    'a lawyer accepting while the dialog is open still gets a clear refusal',
    (tester) async {
      final api = Api({
        'GET /client/lawyer-requests?caseId=c1&limit=5': {'data': []},
        'POST /client/cases/c1/archive': const ApiException(
          409,
          'conflict',
          code: 'CASE_HAS_ACTIVE_ENGAGEMENT',
        ),
      });
      await tester.pumpWidget(host(menu(api, 'KR')));
      await openMenu(tester);
      await tap(tester, find.text('Archive case'));
      await tap(tester, find.widgetWithText(FilledButton, 'Archive case'));
      expect(find.text('This case can’t be archived'), findsOneWidget);
      expect(find.textContaining('A lawyer has accepted'), findsOneWidget);
    },
  );

  testWidgets('a failed erasure says nothing was deleted', (tester) async {
    final api = Api({
      'DELETE /client/cases/c1?now=true': const ApiException(
        503,
        'down',
        code: 'CASE_ERASURE_UNAVAILABLE',
      ),
    });
    await tester.pumpWidget(host(menu(api, 'KR', archived: true)));
    await openMenu(tester);
    await tap(tester, find.text('Delete case'));
    await tap(tester, find.text('Yes, delete'));
    expect(find.textContaining('Nothing was deleted'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets(
    'pending deletion offers Restore until the deadline and Delete now',
    (tester) async {
      final now = DateTime.utc(2026, 12, 15);
      final api = Api({
        'GET /client/cases/pending-deletion': [
          {
            'id': 'p1',
            'caseName': 'Deposit dispute',
            'clientPurgeAt': '2027-01-10T00:00:00Z',
            'clientPurgeStarted': false,
          },
          {
            'id': 'p2',
            'caseName': 'Old claim',
            'clientPurgeAt': '2026-12-01T00:00:00Z',
            'clientPurgeStarted': false,
          },
        ],
      });
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: PendingDeletion(
              repo: api.repo,
              tenant: 'UK',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pending deletion'), findsOneWidget);
      expect(find.text('Restore until 10 Jan 2027'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);

      await tap(tester, find.text('Restore'));
      expect(api.sent.last, 'POST /client/cases/p1/restore-deletion');

      await tap(tester, find.text('Delete now').last);
      await tap(tester, find.text('Confirm deletion'));
      expect(asList(api.calls.last), [
        'DELETE',
        '/client/cases/p2?now=true',
        {'confirm': true},
      ]);
    },
  );

  testWidgets('KR has no pending deletion and asks for none', (tester) async {
    final api = Api();
    await tester.pumpWidget(
      host(PendingDeletion(repo: api.repo, tenant: 'KR')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pending deletion'), findsNothing);
    expect(api.calls, isEmpty);
  });
}
