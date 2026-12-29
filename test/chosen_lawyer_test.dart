import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/lawyers/chosen_lawyer.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kim = ChosenLawyer(
  id: 'l1',
  name: 'Sarah Kim',
  caseAreas: ['HOUSING'],
  qualifiedJurisdictions: ['ENGLAND_WALES'],
);

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ChosenLawyers', () {
    test('choose, attach and forget, kept across a restart', () async {
      final lawyers = ChosenLawyers();
      await lawyers.sync('UK/u1');
      lawyers.choose(kim);
      expect(lawyers.pending?.id, 'l1');
      lawyers.attach('c1');
      expect(lawyers.pending, isNull);
      expect(lawyers.forCase('c1')?.name, 'Sarah Kim');
      await settle();

      final again = ChosenLawyers();
      await again.sync('UK/u1');
      expect(again.forCase('c1')?.caseAreas, ['HOUSING']);
      again.forget('c1');
      expect(again.forCase('c1'), isNull);
      await settle();
      final store = await SharedPreferences.getInstance();
      expect(store.getString(ChosenLawyers.storageKey), isNull);
    });

    test('another account never sees the pending lawyer', () async {
      final lawyers = ChosenLawyers();
      await lawyers.sync('UK/u1');
      lawyers.choose(kim);
      await settle();

      final other = ChosenLawyers();
      await other.sync('UK/u2');
      expect(other.pending, isNull);
      final store = await SharedPreferences.getInstance();
      expect(store.getString(ChosenLawyers.storageKey), isNull);
    });

    test('signing out wipes what was chosen', () async {
      final lawyers = ChosenLawyers();
      await lawyers.sync('KR/u1');
      lawyers.choose(kim);
      lawyers.attach('c1');
      lawyers.choose(kim);
      await settle();
      await lawyers.sync(null);
      expect(lawyers.pending, isNull);
      expect(lawyers.forCase('c1'), isNull);
      final store = await SharedPreferences.getInstance();
      expect(store.getString(ChosenLawyers.storageKey), isNull);
      // Signed out: nothing is chosen.
      lawyers.choose(kim);
      expect(lawyers.pending, isNull);
    });

    test('a saved choice from another account is dropped on restart', () async {
      SharedPreferences.setMockInitialValues({
        ChosenLawyers.storageKey: jsonEncode({
          'owner': 'UK/u1',
          'pending': kim.toJson(),
          'byCase': {},
        }),
      });
      final lawyers = ChosenLawyers();
      await lawyers.sync('UK/u9');
      expect(lawyers.pending, isNull);
    });
  });

  group('chosenLawyerFit', () {
    test('unknown until the case has its area and part of the UK', () {
      expect(
        chosenLawyerFit(kim, areas: [], ukJurisdiction: null, tenant: 'UK'),
        ChosenLawyerFit.unknown,
      );
      expect(
        chosenLawyerFit(
          kim,
          areas: ['HOUSING'],
          ukJurisdiction: null,
          tenant: 'UK',
        ),
        ChosenLawyerFit.unknown,
      );
    });

    test('fits only in their area and part of the UK', () {
      expect(
        chosenLawyerFit(
          kim,
          areas: ['HOUSING'],
          ukJurisdiction: 'ENGLAND_WALES',
          tenant: 'UK',
        ),
        ChosenLawyerFit.fits,
      );
      expect(
        chosenLawyerFit(
          kim,
          areas: ['HOUSING'],
          ukJurisdiction: 'SCOTLAND',
          tenant: 'UK',
        ),
        ChosenLawyerFit.mismatch,
      );
      expect(
        chosenLawyerFit(
          kim,
          areas: ['EMPLOYMENT'],
          ukJurisdiction: null,
          tenant: 'KR',
        ),
        ChosenLawyerFit.mismatch,
      );
    });
  });

  Widget app(ChosenLawyers lawyers, Widget child) => ChosenLawyerScope(
    lawyers: lawyers,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: ListView(children: [child])),
    ),
  );

  testWidgets('New case names the lawyer, and the X drops them', (t) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    lawyers.choose(kim);
    await t.pumpWidget(app(lawyers, const ChosenLawyerBanner(tenant: 'UK')));
    expect(find.textContaining('For Sarah Kim.'), findsOneWidget);
    expect(find.textContaining('send it to Sarah.'), findsOneWidget);
    await t.tap(find.byKey(const Key('chosen-lawyer-drop')));
    await t.pump();
    expect(lawyers.pending, isNull);
    expect(find.byKey(const Key('chosen-lawyer-banner')), findsNothing);
  });

  testWidgets('the case offers to send it to the chosen lawyer', (t) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    lawyers.choose(kim);
    lawyers.attach('c1');
    ChosenLawyer? sent;
    await t.pumpWidget(
      app(
        lawyers,
        ChosenLawyerCard(
          caseId: 'c1',
          tenant: 'UK',
          areas: const ['HOUSING'],
          ukJurisdiction: 'ENGLAND_WALES',
          onSend: (l) => sent = l,
          onChooseAnother: () {},
        ),
      ),
    );
    expect(find.text('Send your case to Sarah'), findsOneWidget);
    await t.tap(find.byKey(const Key('chosen-lawyer-send')));
    expect(sent?.id, 'l1');
  });

  testWidgets('a lawyer who does not take the case: choose someone else', (
    t,
  ) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    lawyers.choose(kim);
    lawyers.attach('c1');
    var browsing = false;
    await t.pumpWidget(
      app(
        lawyers,
        ChosenLawyerCard(
          caseId: 'c1',
          tenant: 'UK',
          areas: const ['HOUSING'],
          ukJurisdiction: 'SCOTLAND',
          onSend: (_) => fail('no send to a lawyer who does not fit'),
          onChooseAnother: () => browsing = true,
        ),
      ),
    );
    expect(find.text('Sarah doesn’t take this kind of case'), findsOneWidget);
    expect(find.byKey(const Key('chosen-lawyer-send')), findsNothing);
    await t.tap(find.byKey(const Key('chosen-lawyer-another')));
    await t.pump();
    expect(browsing, isTrue);
    expect(lawyers.forCase('c1'), isNull);
    expect(find.byKey(const Key('chosen-lawyer-card')), findsNothing);
  });

  testWidgets('no case yet: choosing the lawyer opens New case', (t) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    Future<dynamic> api(String m, String path, {Object? body}) async {
      if (path == '/client/cases') return <Map<String, dynamic>>[];
      return <String, dynamic>{};
    }

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ConsultationRequestPage(
            request: api,
            tenant: 'UK',
            lawyer: {...kim.toJson(), 'registrationNumber': 'REG'},
          ),
        ),
        GoRoute(
          path: '/cases/new',
          builder: (_, _) => const Scaffold(body: Text('New case page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ChosenLawyerScope(
        lawyers: lawyers,
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('You don’t have a case yet.'), findsOneWidget);
    await t.tap(find.byKey(const Key('choose-lawyer-first')));
    await t.pumpAndSettle();
    expect(lawyers.pending?.id, 'l1');
    expect(lawyers.pending?.caseAreas, ['HOUSING']);
    expect(find.text('New case page'), findsOneWidget);
  });

  testWidgets('a lawyer only the phone holds goes to the API with the case', (
    t,
  ) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    lawyers.choose(kim);
    lawyers.attach('c1');
    final chosen = <String?>[];
    await t.pumpWidget(
      app(
        lawyers,
        ChosenLawyerCard(
          caseId: 'c1',
          tenant: 'UK',
          areas: const ['HOUSING'],
          ukJurisdiction: 'ENGLAND_WALES',
          known: true,
          choose: (id) async => chosen.add(id),
          onSend: (_) {},
          onChooseAnother: () {},
        ),
      ),
    );
    await t.pump();
    expect(chosen, ['l1']);
    expect(lawyers.forCase('c1'), isNull);
  });

  testWidgets('one the API refuses is dropped from the phone too', (t) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    lawyers.choose(kim);
    lawyers.attach('c1');
    await t.pumpWidget(
      app(
        lawyers,
        ChosenLawyerCard(
          caseId: 'c1',
          tenant: 'UK',
          areas: const ['HOUSING'],
          ukJurisdiction: 'ENGLAND_WALES',
          known: true,
          choose: (id) async => throw const ApiException(
            409,
            'A request is open',
            code: 'REQUEST_ALREADY_OPEN',
          ),
          onSend: (_) {},
          onChooseAnother: () {},
        ),
      ),
    );
    await t.pump();
    expect(lawyers.forCase('c1'), isNull);
  });

  testWidgets('the API keeps the lawyer: choosing another takes them off', (
    t,
  ) async {
    final lawyers = ChosenLawyers();
    await lawyers.sync('UK/u1');
    final chosen = <String?>[];
    var browsing = false;
    await t.pumpWidget(
      app(
        lawyers,
        ChosenLawyerCard(
          caseId: 'c1',
          tenant: 'UK',
          areas: const ['HOUSING'],
          ukJurisdiction: 'ENGLAND_WALES',
          kept: kim.toJson(),
          known: true,
          choose: (id) async => chosen.add(id),
          onSend: (_) {},
          onChooseAnother: () => browsing = true,
        ),
      ),
    );
    expect(find.text('Send your case to Sarah'), findsOneWidget);
    await t.tap(find.byKey(const Key('chosen-lawyer-another')));
    await t.pump();
    expect(chosen, [null]);
    expect(browsing, isTrue);
  });
}
