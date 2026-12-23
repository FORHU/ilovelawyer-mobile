import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/lawyer_tab.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Phase 5 of the Talk & Snap redesign: the case cards, the Lawyer tab, the interview's scope,
// copy and delete, and the Documents filter.

Widget app(Widget home) => MaterialApp(
  theme: brandTheme(brightness: Brightness.light),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: home),
);

DocumentsRepository docsOver(CaseRequest request) => DocumentsRepository(
  request: request,
  apiOrigin: Uri.parse('https://api.example.test'),
  clientWebOrigin: () => Uri.parse('https://client.example.test'),
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('case cards', () {
    testWidgets('the newest case gets See Home; each card says what is next', (
      tester,
    ) async {
      final now = DateTime.now().toUtc();
      Future<dynamic> api(String method, String path, {Object? body}) async =>
          path == '/client/cases'
          ? [
              {
                'id': 'older',
                'title': 'Deposit kept',
                'updatedAt': now
                    .subtract(const Duration(days: 3))
                    .toIso8601String(),
                'areas': [
                  {'code': 'HOUSING', 'name': 'Housing'},
                ],
                'progress': {
                  'done': 1,
                  'total': 5,
                  'next': {'kind': 'step', 'step': 'story'},
                },
              },
              {
                'id': 'newer',
                'title': 'Unfair dismissal',
                'updatedAt': now.toIso8601String(),
                'progress': {
                  'done': 3,
                  'total': 5,
                  'documents': 2,
                  'next': {'kind': 'evidence', 'label': 'payslip', 'id': 'e1'},
                },
              },
            ]
          : <dynamic>[];
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => MyCases(
              repo: CaseRepository(api),
              signOut: () async {},
              tenant: 'UK',
              openClient: (_) async => true,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp.router(
          theme: brandTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cases-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('case-see-home-newer')), findsOneWidget);
      expect(find.byKey(const ValueKey('case-continue-newer')), findsNothing);
      expect(find.byKey(const ValueKey('case-continue-older')), findsOneWidget);
      expect(find.text('Next: add payslip'), findsOneWidget);
      expect(find.text('Next: tell us what happened'), findsOneWidget);
      expect(find.text('Updated today · 2 documents'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('case-progress-newer')),
      );
      expect(bar.value, closeTo(.6, .001));
    });

    testWidgets('caseUpdated says today, yesterday or the day', (tester) async {
      await tester.pumpWidget(app(const SizedBox()));
      final context = tester.element(find.byType(SizedBox));
      final now = DateTime(2026, 12, 23, 15);
      expect(
        caseUpdated(context, DateTime(2026, 12, 23, 1), now: now),
        'Updated today',
      );
      expect(
        caseUpdated(context, DateTime(2026, 12, 22, 23), now: now),
        'Updated yesterday',
      );
      expect(
        caseUpdated(context, DateTime(2026, 12, 2), now: now),
        startsWith('Updated '),
      );
    });
  });

  group('Lawyer tab', () {
    test('stages follow the request', () {
      expect(lawyerStage({'status': 'ROUTED'}), 0);
      expect(lawyerStage({'status': 'CLAIMED'}), 1);
      expect(lawyerStage({'status': 'QUOTED'}), 2);
      expect(lawyerStage({'status': 'ENGAGED'}), 3);
      expect(lawyerStage({'status': 'CLOSED', 'engagedAt': '2026-12-01'}), 3);
      expect(lawyerStage({'status': 'CLOSED'}), -1);
      expect(lawyerStage({'status': 'WITHDRAWN'}), -1);
    });

    Future<List<String>> pumpTab(
      WidgetTester tester,
      List<Map> requests, {
      String tenant = 'UK',
    }) async {
      final calls = <String>[];
      Future<dynamic> api(String method, String path, {Object? body}) async {
        calls.add('$method $path');
        if (path.endsWith('/withdraw')) {
          return {...requests.first, 'status': 'WITHDRAWN'};
        }
        return null;
      }

      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          LawyerTab(
            requests: requests,
            repo: CaseRepository(api),
            tenant: tenant,
            caseId: 'c1',
            documents: docsOver(api),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return calls;
    }

    testWidgets('a quoted request shows the quote, and can be cancelled', (
      tester,
    ) async {
      final calls = await pumpTab(tester, [
        {
          'id': 'r1',
          'status': 'QUOTED',
          'lawyer': {'name': 'Priya Shah', 'firmName': 'Shah & Co'},
          'quote': {
            'type': 'FIXED_FEE',
            'amount': {'amountMinor': 25000, 'currency': 'GBP'},
            'message': 'I can draft your claim this week.',
          },
        },
      ]);
      expect(find.text('Priya Shah'), findsOneWidget);
      expect(find.text('PS'), findsOneWidget);
      expect(find.byKey(const ValueKey('stage-1-done')), findsOneWidget);
      expect(find.byKey(const ValueKey('stage-2-now')), findsOneWidget);
      expect(find.text('£250'), findsOneWidget);
      expect(find.text('I can draft your claim this week.'), findsOneWidget);
      expect(find.text('Read the reply'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('lawyer-cancel-r1')));
      expect(find.text('Cancel your request'), findsWidgets);
      await tap(tester, find.byKey(const ValueKey('lawyer-cancel-confirm')));
      expect(calls, contains('POST /client/lawyer-requests/r1/withdraw'));
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byKey(const ValueKey('lawyer-cancel-r1')), findsNothing);
      expect(find.byKey(const ValueKey('stage-0-next')), findsOneWidget);
    });

    testWidgets('a confirmed lawyer can no longer be cancelled here', (
      tester,
    ) async {
      await pumpTab(tester, [
        {
          'id': 'r2',
          'status': 'ENGAGED',
          'lawyer': {'name': 'Tom Reed'},
        },
      ]);
      expect(find.text('Working on it'), findsOneWidget);
      expect(find.byKey(const ValueKey('stage-3-now')), findsOneWidget);
      expect(find.byKey(const ValueKey('lawyer-cancel-r2')), findsNothing);
    });

    testWidgets('no request on PH: lawyers are coming soon', (tester) async {
      await pumpTab(tester, const [], tenant: 'PH');
      expect(find.text('Lawyers are coming soon'), findsOneWidget);
      expect(find.byKey(const ValueKey('overview-find-lawyer')), findsNothing);
    });

    testWidgets('no request on UK: find a lawyer', (tester) async {
      await pumpTab(tester, const []);
      expect(find.text('Get a lawyer'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('overview-find-lawyer')),
        findsOneWidget,
      );
    });
  });

  group('interview', () {
    tearDown(() => CaseInterview.scopeOffered = false);

    Future<(List<String>, List<Object?>)> pumpChat(WidgetTester tester) async {
      final calls = <String>[];
      final bodies = <Object?>[];
      final repo = CaseRepository((method, path, {body}) async {
        calls.add('$method $path');
        if (method == 'POST') bodies.add(body);
        if (method != 'GET') return {};
        if (path.endsWith('/questions') ||
            path.endsWith('/intake') ||
            path.endsWith('/lawyer-readiness')) {
          return null;
        }
        if (path.startsWith('/client/lawyer-requests')) return {'data': []};
        return {
          'replying': false,
          'messages': [
            {'id': 'm1', 'role': 'user', 'text': 'Hi', 'replyStatus': 'DONE'},
            {'id': 'a1', 'role': 'assistant', 'text': 'Hello, tell me more.'},
          ],
        };
      });
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(CaseInterview(id: 'c1', repo: repo, tenant: 'UK')),
      );
      await tester.pump();
      await tester.pump();
      return (calls, bodies);
    }

    testWidgets('the scope sheet changes what the next message is about', (
      tester,
    ) async {
      CaseInterview.scopeOffered = true;
      final (_, bodies) = await pumpChat(tester);
      expect(find.text('Your whole case ▾'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-scope')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('scope-general')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('chat-input')),
        'What is notice?',
      );
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pump();
      await tester.pump();
      expect(bodies.last, {
        'text': 'What is notice?',
        'scope': {'kind': 'general'},
      });
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no scope chip or scope until the API takes it', (
      tester,
    ) async {
      final (_, bodies) = await pumpChat(tester);
      expect(find.byKey(const Key('chat-scope')), findsNothing);
      await tester.enterText(find.byKey(const Key('chat-input')), 'Hello');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pump();
      await tester.pump();
      expect(bodies.last, {'text': 'Hello'});
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('copy and delete sit under each message', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final (calls, _) = await pumpChat(tester);
      expect(find.byKey(const ValueKey('msg-copy-m1')), findsOneWidget);
      expect(find.byKey(const ValueKey('msg-copy-a1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('msg-copy-a1')));
      await tester.pump();
      expect(copied, 'Hello, tell me more.');

      await tester.tap(find.byKey(const ValueKey('msg-delete-m1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('msg-delete-confirm')));
      await tester.pump();
      await tester.pump();
      expect(calls, contains('DELETE /client/cases/c1/messages/m1'));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Documents', () {
    testWidgets('the filter sheet changes the view, and it is remembered', (
      tester,
    ) async {
      Future<dynamic> api(String method, String path, {Object? body}) async {
        if (path.endsWith('/folders')) return {'folders': <String>[]};
        if (method == 'GET' && !path.contains('/intake')) {
          return {
            'documents': [
              {'id': 'a', 'name': 'payslip.pdf', 'status': 'READY'},
              {
                'id': 'b',
                'name': 'photo.jpg',
                'status': 'READY',
                'note': 'The broken window',
                'noteBy': 'CLIENT',
              },
            ],
          };
        }
        return null;
      }

      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDocuments(caseId: 'c1', repository: docsOver(api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('documents-upload')), findsOneWidget);
      expect(find.byType(GridView), findsNothing);

      await tap(tester, find.byKey(const ValueKey('documents-filter')));
      await tap(tester, find.byKey(const ValueKey('doc-view-boxes')));
      await tap(tester, find.byKey(const ValueKey('doc-filter-apply')));
      expect(find.byKey(const ValueKey('box-explained-b')), findsOneWidget);
      expect(find.byKey(const ValueKey('box-explained-a')), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('documentsView:c1'), 'boxes');
    });
  });
}
