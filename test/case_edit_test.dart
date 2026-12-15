import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_edit.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

/// A CaseRepository over a scripted API: [answers] by "METHOD path", recording each call.
class Api {
  Api(this.answers);
  final Map<String, Object?> answers;
  final calls = <(String, String, Object?)>[];
  late final repo = CaseRepository((method, path, {body}) async {
    calls.add((method, path, body));
    final answer = answers['$method $path'];
    if (answer is ApiException) throw answer;
    return answer;
  });
  Object? bodyOf(String method) => calls.lastWhere((c) => c.$1 == method).$3;
  bool sent(String method) => calls.any((c) => c.$1 == method);
}

Json caseJson({
  String title = 'Unpaid wages',
  String? uk = 'Scotland',
  bool outsideUk = false,
  String notes = 'What happened: Paid late.\n\nWhat I want: My pay.',
  List<Json> others = const [
    {'id': 'p1', 'name': 'Acme Ltd', 'role': 'Opposing party'},
  ],
}) => {
  'id': 'c1',
  'title': title,
  'areas': [
    {'code': 'EMPLOYMENT', 'name': 'Employment'},
  ],
  'ukJurisdiction': uk,
  'outsideUk': outsideUk,
  'where': 'Glasgow',
  'notes': notes,
  'side': 'CLAIMANT',
  'others': others,
};

const areas = [
  {'code': 'EMPLOYMENT', 'name': 'Employment'},
  {'code': 'HOUSING', 'name': 'Housing'},
];

Map<String, Object?> answers({String? request, Object? patch}) => {
  'GET /client/case-areas': areas,
  'GET /client/lawyer-requests?caseId=c1&limit=5': {
    'data': [
      if (request != null) {'status': request},
    ],
  },
  'PATCH /client/cases/c1': patch ?? caseJson(),
};

Future<bool?> open(
  WidgetTester tester,
  Api api,
  ClientCase item, {
  String tenant = 'UK',
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  bool? saved;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await editCaseDetails(
              context,
              repo: api.repo,
              tenant: tenant,
              item: item,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return saved;
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String key) => find.byKey(ValueKey(key));

void main() {
  test('notes split and join exactly as the web app does', () {
    expect(parseNotes('What happened: A.\n\nWhat I want: B.'), (
      happened: 'A.',
      wants: 'B.',
    ));
    expect(parseNotes('A story told in the chat'), (
      happened: 'A story told in the chat',
      wants: '',
    ));
    expect(composeNotes(happened: ' A. ', wants: ''), 'What happened: A.');
    expect(
      composeNotes(happened: 'A.', wants: 'B.'),
      'What happened: A.\n\nWhat I want: B.',
    );
    expect(composeNotes(happened: '', wants: ''), '');
  });

  test('a case reads its issue codes, side and other people', () {
    final c = ClientCase.from(caseJson());
    expect(c.areaCodes, ['EMPLOYMENT']);
    expect(c.side, 'CLAIMANT');
    expect(c.others, [const CaseParty('Acme Ltd', 'Opposing party')]);
  });

  testWidgets('UK client edits the details and only the changes are sent', (
    tester,
  ) async {
    final api = Api(answers());
    await open(tester, api, ClientCase.from(caseJson()));
    expect(find.text('Edit case details'), findsOneWidget);

    await tester.enterText(field('edit-title'), '  Wages owed  ');
    await tap(tester, find.text('Housing'));
    await tap(tester, find.text('Northern Ireland'));
    await tap(tester, find.text('I’m responding to one'));
    await tap(tester, field('edit-add-party'));
    await tester.enterText(field('edit-party-1'), 'Jane Smith');
    await tester.enterText(field('edit-wants'), 'My pay and costs.');
    await tap(tester, field('edit-save'));

    expect(api.bodyOf('PATCH'), {
      'title': 'Wages owed',
      'areas': ['EMPLOYMENT', 'HOUSING'],
      'ukJurisdiction': 'Northern Ireland',
      'outsideUk': false,
      'side': 'RESPONDENT',
      'others': [
        {'name': 'Acme Ltd', 'role': 'Opposing party'},
        {'name': 'Jane Smith', 'role': 'Opposing party'},
      ],
      'notes': 'What happened: Paid late.\n\nWhat I want: My pay and costs.',
    });
    expect(find.text('Case details saved.'), findsOneWidget);
    expect(find.text('Edit case details'), findsNothing);
  });

  testWidgets('saving with nothing changed sends nothing', (tester) async {
    final api = Api(answers());
    await open(tester, api, ClientCase.from(caseJson()));
    await tap(tester, field('edit-save'));
    expect(api.sent('PATCH'), false);
    expect(find.text('Edit case details'), findsNothing);
  });

  testWidgets('a title and a type of issue are required', (tester) async {
    final api = Api(answers());
    await open(tester, api, ClientCase.from(caseJson()));
    await tester.enterText(field('edit-title'), '   ');
    await tap(tester, find.text('Employment'));
    await tap(tester, field('edit-save'));
    expect(find.text('Please give your case a title.'), findsOneWidget);
    expect(
      find.text('Please choose at least one type of issue.'),
      findsOneWidget,
    );
    expect(api.sent('PATCH'), false);
  });

  testWidgets(
    'an older case marked outside the UK must pick a part of the UK',
    (tester) async {
      final api = Api(answers());
      await open(
        tester,
        api,
        ClientCase.from(caseJson(uk: null, outsideUk: true)),
      );
      expect(find.textContaining('marked outside the UK'), findsOneWidget);
      await tap(tester, field('edit-save'));
      expect(find.text('Please choose where this happened.'), findsOneWidget);
      expect(api.sent('PATCH'), false);
      await tap(tester, find.text('England and Wales'));
      await tap(tester, field('edit-save'));
      expect(api.bodyOf('PATCH'), {
        'ukJurisdiction': 'England and Wales',
        'outsideUk': false,
      });
    },
  );

  testWidgets(
    'a lawyer holding the request locks the type of issue, region and people',
    (tester) async {
      final api = Api(answers(request: 'QUOTED'));
      await open(tester, api, ClientCase.from(caseJson()));
      expect(field('edit-locked'), findsOneWidget);
      final chip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, 'Housing'),
      );
      expect(chip.onSelected, isNull);
      expect(
        tester.widget<TextButton>(field('edit-add-party')).onPressed,
        isNull,
      );
      await tester.enterText(field('edit-title'), 'Wages owed');
      await tap(tester, field('edit-save'));
      expect(api.bodyOf('PATCH'), {'title': 'Wages owed'});
    },
  );

  testWidgets('a lock that arrives with the save is explained', (tester) async {
    final api = Api(
      answers(
        patch: const ApiException(
          409,
          'conflict',
          code: 'CASE_LOCKED_BY_REQUEST',
        ),
      ),
    );
    await open(tester, api, ClientCase.from(caseJson()));
    await tap(tester, find.text('Housing'));
    await tap(tester, field('edit-save'));
    expect(field('edit-locked'), findsOneWidget);
    expect(find.text('Edit case details'), findsOneWidget);
  });

  testWidgets('KR edits in Korean, without the UK region question', (
    tester,
  ) async {
    final api = Api(answers());
    await open(
      tester,
      api,
      ClientCase.from(caseJson(uk: null, notes: '채팅에서 말한 이야기')),
      tenant: 'KR',
      locale: const Locale('ko'),
    );
    expect(find.text('사건 정보 수정'), findsOneWidget);
    expect(find.text('Which part of the UK? *'), findsNothing);
    expect(
      tester.widget<TextField>(field('edit-happened')).controller!.text,
      '채팅에서 말한 이야기',
    );
    await tester.enterText(field('edit-where'), '서울특별시 강남구');
    await tap(tester, field('edit-save'));
    expect(api.bodyOf('PATCH'), {'where': '서울특별시 강남구'});
    expect(find.text('사건 정보를 저장했습니다.'), findsOneWidget);
  });
}
