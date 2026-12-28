import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_pages.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/intake_overview.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A CaseRepository over a scripted API: [answers] by "METHOD path", recording each call.
class Api {
  Api(this.answers);
  final Map<String, Object?> answers;
  final calls = <String>[];
  late final repo = CaseRepository((method, path, {body}) async {
    calls.add('$method $path');
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    if (answer is Object? Function()) return answer();
    return answer;
  });
}

const intakePath = '/client/cases/c1/intake';

Json source(String kind, {String? doc, String? name, int? page}) => {
  'kind': kind,
  'documentId': doc,
  'documentName': name,
  'page': page,
  'messageId': kind == 'CLIENT' ? 'm1' : null,
};

Json item(String id, String text, [List<Json> sources = const []]) => {
  'id': id,
  'text': text,
  'sources': sources,
};

String inDays(int days) => DateTime.now()
    .toUtc()
    .add(Duration(days: days))
    .toIso8601String()
    .substring(0, 10);

Json intake({
  String status = 'READY',
  List<Json>? basics,
  Json? completeness,
  List<Json> goals = const [],
  List<Json> concerns = const [],
  List<Json> questions = const [],
  String? summary = 'You were dismissed after raising a pay complaint.',
  bool allowed = true,
  int leftToday = 2,
  bool budgetReached = false,
}) => {
  'status': status,
  'generatedAt': DateTime.now()
      .subtract(const Duration(minutes: 5))
      .toUtc()
      .toIso8601String(),
  'updates': {
    'allowed': allowed,
    'leftToday': leftToday,
    'budgetReached': budgetReached,
  },
  'summary': summary,
  'people': [
    {
      ...item('p1', 'the employer', [
        source('DOCUMENT', doc: 'd1', name: 'contract.pdf', page: 2),
      ]),
      'name': 'Acme Ltd',
      'role': 'the employer',
    },
  ],
  'timeline': [],
  'facts': [
    item('f1', 'Paid £1,800 a month', [source('CLIENT')]),
  ],
  'goals': goals,
  'concerns': concerns,
  'questionsForLawyer': questions,
  'deadlines': [
    {...item('dl1', 'Tribunal claim deadline'), 'date': inDays(3)},
    {...item('dl2', 'Grievance meeting'), 'date': inDays(-2)},
  ],
  'missing': [
    {'id': 'g1', 'question': 'When did you start?', 'why': 'Length of service'},
  ],
  'conflicts': [
    {
      'id': 'c1',
      'description': 'Your pay differs from the payslip',
      'sources': [
        source('CLIENT'),
        source('DOCUMENT', doc: 'd2', name: 'payslip.pdf'),
      ],
    },
  ],
  'storySoFar': [],
  'basics':
      basics ??
      [
        {'key': 'problem', 'label': 'The problem', 'met': true},
        {'key': 'where', 'label': 'Where in the UK', 'met': true},
        {'key': 'other-side', 'label': 'The other side', 'met': true},
        {
          'key': 'what-happened',
          'label': 'What happened and when',
          'met': false,
        },
        {'key': 'what-you-want', 'label': 'What you want', 'met': false},
      ],
  'completeness': completeness,
  'formFields': {
    'parties': [
      {
        ...item('p1', 'the employer'),
        'name': 'Acme Ltd',
        'role': 'the employer',
      },
    ],
    'witnesses': [],
    'typeOfAction': ['Employment'],
    'venue': null,
    'timeline': [],
    'clientGoals': [item('cg1', 'Compensation for lost pay')],
    'relationship': [item('r1', 'Employment')],
    'roleAndTerms': [item('rt1', 'Warehouse supervisor, £1,800 a month')],
    'reasonGiven': [item('rg1', 'Redundancy')],
    'missing': [],
  },
};

Future<({List<String> opened, List<int> chats})> show(
  WidgetTester tester,
  Api api, {
  String tenant = 'UK',
  Locale locale = const Locale('en'),
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(1000, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  final chats = <int>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            IntakeOverview(
              repo: api.repo,
              caseId: 'c1',
              tenant: tenant,
              pollEvery: const Duration(milliseconds: 50),
              onOpenChat: () => chats.add(1),
              onOpenDocument: (id, name) => opened.add('$id $name'),
            ),
          ],
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return (opened: opened, chats: chats);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('a stated date close by comes first, soonest first', () {
    final now = DateTime.utc(2026, 12, 15);
    final list = [
      IntakeDeadline.from({'text': 'Later', 'date': '2027-03-01'}),
      IntakeDeadline.from({'text': 'Soon', 'date': '2026-12-25'}),
      IntakeDeadline.from({'text': 'Sooner', 'date': '2026-12-16'}),
      IntakeDeadline.from({'text': 'No date', 'date': null}),
    ];
    expect(
      [for (final d in urgentFirst(list, now)) d.text],
      ['Sooner', 'Soon', 'Later', 'No date'],
    );
    expect(daysUntil('2026-12-14', now), -1);
  });

  testWidgets('the overview shows every section the web shows', (tester) async {
    final api = Api({
      'GET $intakePath': intake(goals: [item('g1', 'My job back')]),
    });
    await show(tester, api);

    // Readiness
    expect(find.text('Your case so far'), findsOneWidget);
    expect(find.text('3 of 5 basics covered'), findsOneWidget);
    expect(find.text('Up to date · updated 5 min ago'), findsOneWidget);
    expect(
      find.text(
        '2 of the basics still to cover — the interview will ask about them.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('intake-continue')), findsOneWidget);

    // Still needed, dates, double-check
    expect(find.text('When did you start?'), findsOneWidget);
    expect(find.text('Length of service'), findsOneWidget);
    expect(find.text('Dates you’ve mentioned'), findsOneWidget);
    expect(
      find.text('In 3 days — check this with a lawyer soon.'),
      findsOneWidget,
    );
    expect(
      find.text('This date has passed. Mention it to your lawyer.'),
      findsOneWidget,
    );
    expect(find.text('Your pay differs from the payslip'), findsOneWidget);
    expect(find.text('You said · +1 more'), findsOneWidget);

    // Summary and the case draft: parties, role and terms, reason, what the client wants
    expect(
      find.text('You were dismissed after raising a pay complaint.'),
      findsOneWidget,
    );
    expect(find.text('Acme Ltd (the employer)'), findsOneWidget);
    expect(find.text('Warehouse supervisor, £1,800 a month'), findsOneWidget);
    expect(find.text('Redundancy'), findsOneWidget);
    expect(find.text('Compensation for lost pay'), findsOneWidget);
    expect(find.text('ROLE & TERMS'), findsOneWidget);
    expect(
      find.text('Not yet known'),
      findsNWidgets(3),
    ); // venue, status, witnesses

    // Facts, people, goals
    expect(find.text('Paid £1,800 a month'), findsOneWidget);
    expect(find.text('Acme Ltd'), findsOneWidget);
    expect(find.text('From contract.pdf, p.2'), findsOneWidget);
    expect(find.text('What you want'), findsWidgets);
    expect(find.text('My job back'), findsOneWidget);
    expect(find.text('What worries you'), findsNothing);

    // Questions and the read-only timeline have nothing yet.
    expect(find.text('Nothing here yet · 2 sections'), findsOneWidget);
    expect(find.text('Questions for your lawyer'), findsNothing);
    await tap(tester, find.text('Nothing here yet · 2 sections'));
    expect(find.text('Questions for your lawyer'), findsOneWidget);
    expect(find.text('Timeline'), findsOneWidget);
  });

  testWidgets('Lawyer Readiness says when the case is ready', (tester) async {
    final api = Api({
      'GET $intakePath': intake(
        basics: const [],
        completeness: {
          'ready': true,
          'criteria': [
            {'key': 'a', 'label': 'Who the employer is', 'met': true},
            {'key': 'b', 'label': 'When you were dismissed', 'met': true},
          ],
        },
      ),
    });
    await show(tester, api);
    expect(find.text('Ready for a lawyer'), findsOneWidget);
    expect(find.text('2 of 2 things a lawyer needs'), findsOneWidget);
    expect(find.text('Who the employer is'), findsOneWidget);
    expect(
      find.text('You have what a lawyer needs to get started.'),
      findsOneWidget,
    );
  });

  testWidgets('an out-of-date overview updates and is polled until ready', (
    tester,
  ) async {
    var reads = 0;
    final api = Api({
      'GET $intakePath': () => ++reads == 1
          ? intake(status: 'STALE')
          : intake(summary: 'Updated summary'),
      'POST $intakePath/refresh': () =>
          intake(status: 'RUNNING', allowed: false),
    });
    await show(tester, api);
    expect(find.text('Your latest message isn’t included yet'), findsOneWidget);
    expect(find.text('Update · 2 left today'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('intake-update')));
    await tester.pump();
    await tester.pump();
    expect(api.calls, contains('POST $intakePath/refresh'));
    expect(
      find.text('Updating your overview — usually a minute or two'),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(find.text('Updated summary'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsOneWidget);
  });

  testWidgets('updates run out on UK; KR has no daily count', (tester) async {
    final api = Api({'GET $intakePath': intake(status: 'STALE', leftToday: 0)});
    await show(tester, api);
    expect(find.text('No updates left today'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('intake-update')))
          .onPressed,
      isNull,
    );

    await show(
      tester,
      Api({'GET $intakePath': intake(status: 'STALE', leftToday: 0)}),
      tenant: 'KR',
    );
    expect(find.text('Update'), findsOneWidget);
  });

  testWidgets(
    'a run already going disables Update without saying none are left (client#443)',
    (tester) async {
      await show(
        tester,
        Api({'GET $intakePath': intake(status: 'STALE', allowed: false)}),
      );
      expect(find.text('No updates left today'), findsNothing);
      expect(find.text('Update · 2 left today'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('intake-update')))
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets('a case past its AI budget says so instead of offering Update', (
    tester,
  ) async {
    await show(
      tester,
      Api({'GET $intakePath': intake(status: 'STALE', budgetReached: true)}),
    );
    expect(find.text('This case’s AI limit is used up'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('intake-update')))
          .onPressed,
      isNull,
    );

    // KR has no budget.
    await show(
      tester,
      Api({'GET $intakePath': intake(status: 'STALE', budgetReached: true)}),
      tenant: 'KR',
    );
    expect(find.text('Update'), findsOneWidget);
  });

  testWidgets('while the overview is written, empty sections wait for it', (
    tester,
  ) async {
    final api = Api({
      'GET $intakePath': intake(status: 'RUNNING', summary: null),
    });
    await show(tester, api, settle: false);
    expect(find.text('Summary'), findsOneWidget);
    expect(find.textContaining('Nothing here yet'), findsNothing);
    // Stop polling before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a source opens the interview, a document or a list of both', (
    tester,
  ) async {
    final api = Api({'GET $intakePath': intake()});
    final seen = await show(tester, api);
    await tap(tester, find.text('From contract.pdf, p.2'));
    expect(seen.opened, ['d1 contract.pdf']);
    await tap(tester, find.text('You said').first);
    expect(seen.chats, [1]);
    await tap(tester, find.text('You said · +1 more'));
    await tap(tester, find.text('From payslip.pdf'));
    expect(seen.opened.last, 'd2 payslip.pdf');
    await tap(tester, find.text('Answer in the interview →'));
    expect(seen.chats, [1, 1]);
  });

  testWidgets('an overview that fails to load can be tried again', (
    tester,
  ) async {
    final api = Api({'GET $intakePath': const ApiException(500, 'down')});
    await show(tester, api);
    expect(find.text('Couldn’t load your overview.'), findsOneWidget);
    api.answers['GET $intakePath'] = intake();
    await tap(tester, find.byKey(const ValueKey('intake-retry')));
    expect(find.byKey(const ValueKey('intake-readiness')), findsOneWidget);
  });

  testWidgets('Korean clients see the overview in Korean', (tester) async {
    final api = Api({'GET $intakePath': intake()});
    await show(tester, api, locale: const Locale('ko'), tenant: 'KR');
    expect(find.text('지금까지의 사건 내용'), findsOneWidget);
    expect(find.text('기본 항목 5개 중 3개 완료'), findsOneWidget);
    expect(find.text('상대방'), findsOneWidget);
    expect(find.text('사건 초안'), findsOneWidget);
    expect(find.text('역할 및 조건'.toUpperCase()), findsOneWidget);
    expect(find.text('아직 필요한 정보'), findsOneWidget);
    expect(find.text('인터뷰 계속하기'), findsOneWidget);
  });

  group('on the case page', () {
    Future<Api> page(
      WidgetTester tester,
      String tenant, {
      GraphAvailability? graphTabs,
      Size size = const Size(1000, 6000),
      double textScale = 1,
      Map<String, Object?> answers = const {},
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = Api({
        'GET /client/cases/c1': {
          'id': 'c1',
          'title': 'Unfair dismissal',
          'notes': '',
          'where': '',
        },
        'GET $intakePath': intake(),
        'GET /client/cases/c1/overview': {'summary': null, 'timeline': []},
        'GET /client/cases/c1/timeline-events': [],
        'GET /client/cases/c1/evidence/references': [],
        'GET /client/cases/c1/questions': {'total': 0},
        ...answers,
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDetails(
            repo: api.repo,
            docs: DocumentsRepository(
              request: (method, path, {body}) async => null,
              apiOrigin: Uri.parse('https://api.example.test'),
              clientWebOrigin: () => Uri.parse('https://web.example.test'),
            ),
            tenant: tenant,
            openClient: (_) async => true,
            id: 'c1',
            graphTabs: graphTabs,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('UK shows readiness, the sections and the timeline', (
      tester,
    ) async {
      await page(tester, 'UK');
      expect(find.byKey(const ValueKey('intake-readiness')), findsOneWidget);
      expect(find.text('Case draft'), findsOneWidget);
      expect(find.byKey(const ValueKey('case-timeline')), findsOneWidget);
      expect(find.textContaining('It isn’t legal advice.'), findsOneWidget);
    });

    testWidgets(
      'PH shows readiness, the sections and the timeline, as on the web (client#443)',
      (tester) async {
        final api = await page(tester, 'PH');
        expect(find.byKey(const ValueKey('intake-overview')), findsOneWidget);
        expect(find.byKey(const ValueKey('intake-readiness')), findsOneWidget);
        expect(api.calls, contains('GET $intakePath'));
        expect(find.text('Case draft'), findsOneWidget);
        expect(find.byKey(const ValueKey('case-timeline')), findsOneWidget);
        expect(find.byKey(const ValueKey('intake-continue')), findsOneWidget);
      },
    );
    testWidgets('shows the Graph tab once the case has a graph', (
      tester,
    ) async {
      final tabs = GraphAvailability(
        GraphRepository(
          (method, path, {body}) async => {
            'attributes': {'documentCount': 0, 'linkCount': 0},
            'nodes': [],
            'edges': [],
          },
        ),
      );
      await page(tester, 'UK', graphTabs: tabs);
      expect(find.text('Graph'), findsOneWidget);
      // With the tab showing, the case menu doesn't offer the graph a second time.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('case-menu-graph')), findsNothing);
    });

    testWidgets('hides the Graph tab when the graph is switched off', (
      tester,
    ) async {
      final tabs = GraphAvailability(
        GraphRepository(
          (method, path, {body}) async => throw const ApiException(
            404,
            'Graph is off',
            code: 'GRAPHIFY_DISABLED',
          ),
        ),
      );
      await page(tester, 'UK', graphTabs: tabs);
      expect(find.text('Graph'), findsNothing);
      // The case menu then offers the graph, which draws the case map's own items.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('case-menu-graph')), findsOneWidget);
    });

    testWidgets(
      'fits a narrow phone with large text: nothing overflows, the tiles stack',
      (tester) async {
        await page(
          tester,
          'UK',
          size: const Size(320, 9000),
          textScale: 2,
          answers: {
            'GET /client/cases/c1': {
              'id': 'c1',
              'title': 'Unfair dismissal after a pay complaint',
              'notes': 'What happened: I was dismissed.',
              'where': 'Leeds',
            },
          },
        );
        // Scrolled through to the end: a RenderFlex overflow on the way fails the test.
        await tester.scrollUntilVisible(
          find.text('Add proof'),
          400,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('case-overview')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final interview = tester.getTopLeft(find.text('Interview').last);
        final proof = tester.getTopLeft(find.text('Add proof'));
        expect(proof.dy, greaterThan(interview.dy));
        expect(proof.dx, interview.dx);
      },
    );

    testWidgets('on a wide screen the overview keeps a readable width', (
      tester,
    ) async {
      await page(tester, 'UK', size: const Size(1200, 6000));
      final card = tester.getRect(
        find.byKey(const ValueKey('intake-readiness')),
      );
      expect(card.width, lessThanOrEqualTo(720));
      expect(card.center.dx, closeTo(600, 1));
    });

    testWidgets(
      'case details: collapsed under the AI overview, opens, and Edit stays in reach',
      (tester) async {
        await page(
          tester,
          'UK',
          answers: {
            'GET /client/cases/c1': {
              'id': 'c1',
              'title': 'Unfair dismissal',
              'notes': 'What happened: Dismissed.\n\nWhat I want: My job back.',
              'where': 'Leeds',
              'side': 'CLAIMANT',
              'documents': [
                {'id': 'd1'},
              ],
            },
          },
        );
        expect(find.byKey(const ValueKey('case-details-card')), findsOneWidget);
        expect(find.byKey(const Key('overview-edit-details')), findsOneWidget);
        expect(find.text('Your side'), findsNothing);
        expect(find.text('Your notes'), findsNothing);
        await tap(tester, find.byKey(const ValueKey('case-details-toggle')));
        expect(find.text('Bringing the complaint'), findsOneWidget);
        expect(find.text('Dismissed.'), findsOneWidget);
        expect(find.text('My job back.'), findsOneWidget);
        expect(find.text('Part of the UK'), findsOneWidget);
        expect(find.text('1 attached'), findsOneWidget);
      },
    );

    testWidgets('PH says the overview isn’t legal advice, as UK does', (
      tester,
    ) async {
      await page(tester, 'PH');
      expect(find.text('Part of the UK'), findsNothing);
      expect(
        find.text(
          'This is what we’ve gathered from you so far, to help a lawyer get up to speed quickly. It isn’t legal advice.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'pulling down reloads the overview while the page stays on screen',
      (tester) async {
        final api = await page(tester, 'UK', size: const Size(400, 900));
        int count(String call) => api.calls.where((c) => c == call).length;
        final before = count('GET $intakePath');
        final cases = count('GET /client/cases/c1');
        await tester.fling(
          find.byKey(const ValueKey('case-overview')),
          const Offset(0, 500),
          1000,
        );
        await tester.pump();
        // The case reloads in place: no spinner in place of the page.
        expect(find.byKey(const Key('case-back')), findsOneWidget);
        await tester.pumpAndSettle();
        expect(count('GET $intakePath'), greaterThan(before));
        expect(count('GET /client/cases/c1'), greaterThan(cases));
      },
    );
  });
}
