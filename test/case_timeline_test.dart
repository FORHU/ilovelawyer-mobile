import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_timeline.dart';
import 'package:ilovelawyer_mobile/features/cases/timeline_events.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

typedef Json = Map<String, dynamic>;

const events = '/client/cases/c1/timeline-events';

/// A TimelineApi over a scripted API: [answers] by "METHOD path", recording each call.
class Api {
  Api(this.answers);
  final Map<String, Object?> answers;
  final calls = <(String, String, Object?)>[];
  late final api = TimelineApi((method, path, {body}) async {
    calls.add((method, path, body));
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    if (answer is Object? Function(Object?)) return answer(body);
    return answer;
  });
  Json bodyOf(String method) =>
      calls.lastWhere((c) => c.$1 == method).$3 as Json;
  bool sent(String method) => calls.any((c) => c.$1 == method);
}

Json event({
  String id = 'e1',
  String title = 'Deposit paid',
  String? date = '2024-03-05',
  String precision = 'DAY',
  bool approximate = false,
  bool disputed = false,
  List<String> people = const [],
  String? explanation,
  List<Json> links = const [],
  int revision = 1,
  String origin = 'CLIENT',
  String? intakeItemId,
}) => {
  'id': id,
  'title': title,
  'explanation': explanation,
  'people': people,
  'date': date,
  'datePrecision': precision,
  'approximate': approximate,
  'disputed': disputed,
  'links': links,
  'revision': revision,
  'origin': origin,
  'intakeItemId': intakeItemId,
};

Json suggestion(String id, String text, {String? date, String? doc}) => {
  'id': id,
  'text': text,
  'date': date,
  'datePrecision': date == null ? 'UNKNOWN' : 'DAY',
  'sources': [
    if (doc != null)
      {
        'kind': 'DOCUMENT',
        'documentId': doc,
        'documentName': 'lease.pdf',
        'messageId': null,
        'page': null,
      },
  ],
};

/// The scripted API keeps what is saved, as the service does: a reload shows it.
Map<String, Object?> answers({
  List<Json>? saved,
  List<Json> intake = const [],
  Object? post,
  Object? patch,
}) {
  final store = [
    ...(saved ?? [event()]),
  ];
  Json keep(Json row) {
    final at = store.indexWhere((e) => e['id'] == row['id']);
    at == -1 ? store.add(row) : store[at] = row;
    return row;
  }

  return {
    'GET $events': (Object? _) => [...store],
    'GET /client/cases/c1/intake': {'status': 'READY', 'timeline': intake},
    'GET /client/cases/c1': {
      'id': 'c1',
      'documents': [
        {'id': 'd1', 'name': 'lease.pdf', 'note': null, 'category': null},
        {
          'id': 'd2',
          'name': 'receipt.jpg',
          'note': 'deposit',
          'category': null,
        },
      ],
    },
    'GET /client/cases/c1/evidence/references': [
      {
        'id': 'r1',
        'label': 'Bank statement',
        'heldBy': 'My bank',
        'note': null,
      },
    ],
    'POST $events':
        post ?? (Object? body) => keep({...body as Json, 'revision': 1}),
    'PATCH $events/e1':
        patch ??
        (Object? body) => keep({
          ...body as Json,
          'id': 'e1',
          'revision': (body['revision'] as int) + 1,
        }),
  };
}

Future<void> show(
  WidgetTester tester,
  Api api, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [CaseTimeline(api: api.api, caseId: 'c1')],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder key(String k) => find.byKey(ValueKey(k));

Future<void> choose(WidgetTester tester, String dropdown, String item) async {
  await tap(tester, key(dropdown));
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  test('a suggestion starts an event with its date and the case files', () {
    final item = IntakeEvent.from({
      ...suggestion('i1', 'Moved in', doc: 'd1'),
      'date': '2024-03-05T00:00:00.000Z',
      'datePrecision': 'MONTH',
    });
    final fields = initialFields(item, ['d1']);
    expect(fields.title, 'Moved in');
    expect(fields.date, '2024-03');
    expect(fields.precision, DatePrecision.month);
    expect(fields.links, [const EventLink('DOCUMENT', 'd1')]);
    // A file no longer on the case isn't linked.
    expect(initialFields(item, ['d2']).links, isEmpty);
    final undated = initialFields(IntakeEvent.from(suggestion('i2', 'Later')));
    expect(undated.date, isNull);
    expect(undated.precision, DatePrecision.unknown);
  });

  test('saved suggestions drop out; a repeated id only starts a new event', () {
    final generated = [
      IntakeEvent.from(suggestion('a', 'Adopted')),
      IntakeEvent.from(suggestion('b', 'Fresh')),
      IntakeEvent.from(suggestion('c', 'Twice')),
      IntakeEvent.from(suggestion('c', 'Twice again')),
    ];
    final saved = [TimelineEvent.from(event(intakeItemId: 'a'))];
    final list = intakeSuggestions(generated, saved);
    expect(
      [for (final s in list) (s.item.text, s.unique)],
      [('Fresh', true), ('Twice', false), ('Twice again', false)],
    );
  });

  test('dates are checked as the API checks them', () {
    expect(validEventDate('2024-02-29', DatePrecision.day), isTrue);
    expect(validEventDate('2023-02-29', DatePrecision.day), isFalse);
    expect(validEventDate('2024-13', DatePrecision.month), isFalse);
    expect(validEventDate('2024-03', DatePrecision.month), isTrue);
    expect(validEventDate('24', DatePrecision.year), isFalse);
    expect(validEventDate(null, DatePrecision.unknown), isTrue);
    expect(validEventDate('2024', DatePrecision.unknown), isFalse);
    expect(DatePrecision.year.cut('2024-03-05'), '2024');
    expect(DatePrecision.day.cut('2024-03'), isNull);
    expect(peopleFrom(' Ann \n\nBen\nAnn\n'), ['Ann', 'Ben']);
  });

  testWidgets('saved events show their dates, people, notes and evidence', (
    tester,
  ) async {
    final api = Api(
      answers(
        saved: [
          event(
            approximate: true,
            disputed: true,
            people: ['Landlord', 'Agent'],
            explanation: 'Paid by transfer.',
            links: [
              {'kind': 'DOCUMENT', 'itemId': 'd2'},
              {'kind': 'REFERENCE', 'itemId': 'r1'},
              {'kind': 'DOCUMENT', 'itemId': 'gone'},
            ],
          ),
          event(
            id: 'e2',
            title: 'Keys returned',
            date: null,
            precision: 'UNKNOWN',
          ),
        ],
      ),
    );
    await show(tester, api);
    expect(find.text('Deposit paid'), findsOneWidget);
    expect(
      find.text('Mar 5, 2024 · Approximate date · Disputed date'),
      findsOneWidget,
    );
    expect(find.text('People involved · Landlord, Agent'), findsOneWidget);
    expect(find.text('Paid by transfer.'), findsOneWidget);
    expect(find.text('receipt.jpg'), findsOneWidget);
    expect(find.text('Bank statement'), findsOneWidget);
    expect(find.text('Unavailable evidence'), findsOneWidget);
    expect(find.text('Unknown date'), findsOneWidget);
  });

  testWidgets('a client adds an event with an approximate month', (
    tester,
  ) async {
    final api = Api(answers(saved: []));
    await show(tester, api);
    expect(find.text('No events recorded yet.'), findsOneWidget);
    await tap(tester, key('timeline-add'));
    await tester.enterText(key('event-title'), '  Landlord kept deposit ');
    await choose(tester, 'event-precision', 'Month');
    await choose(tester, 'event-month', 'April');
    await tester.enterText(key('event-year'), '2024');
    await tap(tester, key('event-approximate'));
    await tester.enterText(key('event-people'), 'Landlord\n Landlord \nAgent');
    await tester.enterText(key('event-explanation'), ' No reply to my email. ');
    await tap(tester, key('event-link-DOCUMENT-d1'));
    await tap(tester, key('event-link-REFERENCE-r1'));
    await tap(tester, key('event-save'));

    final body = api.bodyOf('POST');
    expect(body['id'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(body.containsKey('intakeItemId'), isFalse);
    expect(body['title'], 'Landlord kept deposit');
    expect(body['date'], '2024-04');
    expect(body['datePrecision'], 'MONTH');
    expect(body['approximate'], isTrue);
    expect(body['disputed'], isFalse);
    expect(body['people'], ['Landlord', 'Agent']);
    expect(body['explanation'], 'No reply to my email.');
    expect(body['links'], [
      {'kind': 'DOCUMENT', 'itemId': 'd1'},
      {'kind': 'REFERENCE', 'itemId': 'r1'},
    ]);
    expect(find.text('Landlord kept deposit'), findsOneWidget);
    expect(find.text('Event saved.'), findsOneWidget);
  });

  testWidgets('a date must be given unless it is unknown', (tester) async {
    final api = Api(answers(saved: []));
    await show(tester, api);
    await tap(tester, key('timeline-add'));
    await tap(tester, key('event-save'));
    expect(find.text('Please give the event a title.'), findsOneWidget);
    await tester.enterText(key('event-title'), 'Moved in');
    await choose(tester, 'event-precision', 'Day');
    await tap(tester, key('event-save'));
    expect(
      find.text('Enter the date, or choose Unknown date.'),
      findsOneWidget,
    );
    expect(api.sent('POST'), isFalse);
    await choose(tester, 'event-precision', 'Year');
    await tester.enterText(key('event-year'), '2023');
    await tap(tester, key('event-disputed'));
    await tap(tester, key('event-save'));
    final body = api.bodyOf('POST');
    expect(body['date'], '2023');
    expect(body['datePrecision'], 'YEAR');
    expect(body['disputed'], isTrue);
    expect(body['explanation'], isNull);
  });

  testWidgets(
    'editing sends the revision; an unknown date clears approximate',
    (tester) async {
      final api = Api(
        answers(
          saved: [event(approximate: true, revision: 0, origin: 'STORED')],
        ),
      );
      await show(tester, api);
      await tap(tester, key('timeline-edit-e1'));
      expect(find.text('Edit event'), findsWidgets);
      await choose(tester, 'event-precision', 'Unknown date');
      expect(key('event-approximate'), findsNothing);
      await tap(tester, key('event-save'));
      final body = api.bodyOf('PATCH');
      expect(body['revision'], 0);
      expect(body['date'], isNull);
      expect(body['datePrecision'], 'UNKNOWN');
      expect(body['approximate'], isFalse);
      expect(body.containsKey('id'), isFalse);
      expect(find.text('Unknown date'), findsOneWidget);
    },
  );

  testWidgets('a suggestion is reviewed and saved with its intake id', (
    tester,
  ) async {
    final api = Api(
      answers(
        saved: [event(intakeItemId: 'done')],
        intake: [
          suggestion('done', 'Already saved'),
          suggestion('i1', 'Signed the lease', date: '2023-09-01', doc: 'd1'),
          suggestion('dup', 'Called the agent'),
          suggestion('dup', 'Called the agent again'),
        ],
      ),
    );
    await show(tester, api);
    expect(find.text('Suggested timeline events'), findsOneWidget);
    expect(find.text('Already saved'), findsNothing);
    expect(find.text('Review and save event'), findsOneWidget);
    expect(find.text('Create a separate event'), findsNWidgets(2));
    await tap(tester, key('timeline-suggestion-0'));
    await tap(tester, key('event-save'));
    final body = api.bodyOf('POST');
    expect(body['intakeItemId'], 'i1');
    expect(body['title'], 'Signed the lease');
    expect(body['date'], '2023-09-01');
    expect(body['datePrecision'], 'DAY');
    expect(body['links'], [
      {'kind': 'DOCUMENT', 'itemId': 'd1'},
    ]);

    await tap(tester, key('timeline-suggestion-1'));
    await tap(tester, key('event-save'));
    expect(api.bodyOf('POST').containsKey('intakeItemId'), isFalse);
  });

  testWidgets('a changed event is reloaded before it is edited again', (
    tester,
  ) async {
    final api = Api(
      answers(
        patch: const ApiException(409, 'changed', code: 'TIMELINE_CONFLICT'),
      ),
    );
    await show(tester, api);
    await tap(tester, key('timeline-edit-e1'));
    await tester.enterText(key('event-title'), 'My version');
    await tap(tester, key('event-save'));
    expect(
      find.text(
        'This event changed. Reload the saved event before editing again.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(key('event-save')).onPressed, isNull);

    api.answers['GET $events'] = [
      event(
        title: 'Their version',
        revision: 4,
        precision: 'YEAR',
        date: '2024',
      ),
    ];
    api.answers['PATCH $events/e1'] = (Object? body) => {
      ...body as Json,
      'id': 'e1',
      'revision': 5,
    };
    await tap(tester, key('event-reload'));
    expect(
      tester.widget<TextField>(key('event-title')).controller!.text,
      'Their version',
    );
    expect(
      tester.widget<TextField>(key('event-year')).controller!.text,
      '2024',
    );
    await tap(tester, key('event-save'));
    final body = api.bodyOf('PATCH');
    expect(body['revision'], 4);
    expect(body['date'], '2024');
    expect(body['datePrecision'], 'YEAR');
  });

  testWidgets('a list that fails to load can be tried again', (tester) async {
    final api = Api(
      answers()..['GET $events'] = const ApiException(500, 'down'),
    );
    await show(tester, api);
    expect(find.text('Could not load saved events.'), findsOneWidget);
    expect(key('timeline-add'), findsNothing);
    api.answers['GET $events'] = [event()];
    await tap(tester, key('timeline-retry'));
    expect(find.text('Deposit paid'), findsOneWidget);
  });

  testWidgets('Korean clients see the timeline in Korean', (tester) async {
    final api = Api(
      answers(
        saved: [event(approximate: true)],
        intake: [suggestion('i1', '계약 체결')],
      ),
    );
    await show(tester, api, locale: const Locale('ko'));
    expect(find.text('사건 연표'), findsOneWidget);
    expect(find.text('사건 추가'), findsOneWidget);
    expect(find.textContaining('대략적인 날짜'), findsOneWidget);
    expect(find.text('검토 후 사건 저장'), findsOneWidget);
    await tap(tester, key('timeline-add'));
    expect(find.text('사건 저장'), findsOneWidget);
    expect(find.text('날짜 단위'), findsOneWidget);
  });
}
