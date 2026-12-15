import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/tour/client_tour.dart';

/// The tour store over a fake API: each track's saved status, and every call.
class TourApi {
  TourApi([Map<String, String>? status]) : status = {...?status};
  final Map<String, String> status;
  final calls = <(String, String, Object?)>[];
  String account = 'UK/u1';
  late final progress = TourProgress((method, path, {body}) async {
    calls.add((method, path, body));
    final track = path.split('/').last;
    if (method == 'PUT') status[track] = (body as Map)['status'] as String;
    return {'track': track, 'status': status[track] ?? 'NOT_STARTED'};
  }, () => account);
  List<(String, String, Object?)> get puts =>
      calls.where((c) => c.$1 == 'PUT').toList();
}

/// A stand-in case page with the controls the tour points at.
Widget casePage(TourApi api, {int cases = 1, String tenant = 'UK'}) =>
    MaterialApp(
      home: CaseTourHost(
        progress: api.progress,
        child: Scaffold(
          body: Builder(
            builder: (context) {
              final host = CaseTourHost.maybeOf(context)!;
              List<TourStep> steps() => caseTourSteps(
                ko: false,
                ai: tenant != 'PH',
                lawyers: tenant != 'PH',
                credits: tenant != 'KR',
              );
              host.firstVisit(
                steps: steps,
                countCases: () async => cases,
                ko: false,
              );
              return Column(
                children: [
                  Row(
                    children: [
                      Text('Overview', key: host.keyFor('tab-overview')),
                      const SizedBox(width: 20),
                      Text('Documents', key: host.keyFor('tab-docs')),
                      const Spacer(),
                      IconButton(
                        key: host.keyFor('case-menu'),
                        icon: const Icon(Icons.more_horiz),
                        onPressed: () => showCaseGuide(
                          context,
                          ko: false,
                          steps: steps(),
                          onTour: () => host.run(steps(), ko: false),
                          onQuestion: (step) =>
                              host.run([step], ko: false, save: false),
                          onSupport: () {},
                        ),
                      ),
                    ],
                  ),
                  Expanded(child: Container(key: host.keyFor('composer'))),
                ],
              );
            },
          ),
        ),
      ),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump();
  }
  await t.pumpAndSettle();
}

void main() {
  group('TourProgress', () {
    test('reads which tracks are done from the API', () async {
      final api = TourApi({
        'client-welcome': 'COMPLETED',
        'client-cases': 'DISMISSED',
        'client-chat': 'IN_PROGRESS',
      });
      expect(await api.progress.seen(), {'client-welcome', 'client-cases'});
      expect(
        api.calls.map((c) => c.$2),
        containsAll([
          '/users/me/tour/client-case',
          '/users/me/tour/client-lawyer',
        ]),
      );
      await api.progress.seen();
      expect(api.calls.length, 6, reason: 'read once per account');
      api.account = 'UK/u2';
      await api.progress.seen();
      expect(api.calls.length, 12);
    });

    test("a new client's first case shows the tour", () async {
      final api = TourApi();
      expect(await api.progress.shouldShowCaseTour(() async => 1), isTrue);
      expect(api.puts, isEmpty);
    });

    test(
      'an account that had cases before any tour puts every tour away',
      () async {
        final api = TourApi();
        expect(await api.progress.shouldShowCaseTour(() async => 4), isFalse);
        expect(
          api.puts.map((c) => c.$2.split('/').last).toSet(),
          clientTourTracks.toSet(),
        );
        expect(api.status.values.toSet(), {'DISMISSED'});
        expect((api.puts.first.$3 as Map)['currentStep'], isNull);
      },
    );

    test(
      'a client who has seen another tour still gets this one; one who saw it does not',
      () async {
        expect(
          await TourApi({
            'client-welcome': 'COMPLETED',
          }).progress.shouldShowCaseTour(() async => 3),
          isTrue,
        );
        expect(
          await TourApi({
            'client-case': 'DISMISSED',
          }).progress.shouldShowCaseTour(() async => 1),
          isFalse,
        );
      },
    );
  });

  test('the steps follow what the site offers', () {
    List<String> ids(String tenant) => caseTourSteps(
      ko: false,
      ai: tenant != 'PH',
      lawyers: tenant != 'PH',
      credits: tenant != 'KR',
    ).map((s) => s.id).toList();
    expect(ids('UK'), [
      'composer',
      'tab-overview',
      'tab-docs',
      'case-credits',
      'get-lawyer',
    ]);
    expect(ids('KR'), ['composer', 'tab-overview', 'tab-docs', 'get-lawyer']);
    expect(ids('PH'), ['tab-overview', 'tab-docs']);
    expect(
      caseTourSteps(
        ko: true,
        ai: true,
        lawyers: true,
        credits: false,
      ).first.title,
      '인터뷰',
    );
  });

  testWidgets(
    'a new client walks through the case tour and it is saved as finished',
    (t) async {
      final api = TourApi();
      await t.pumpWidget(casePage(api));
      await settle(t);
      expect(find.text('The interview'), findsOneWidget);
      expect(find.text('Your case · 1 / 5'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tour-next')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('tour-title')), findsOneWidget);
      expect(find.text('Overview').evaluate().length, 2);
      await t.tap(find.byKey(const ValueKey('tour-back')));
      await t.pumpAndSettle();
      expect(find.text('The interview'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byKey(const ValueKey('tour-next')));
        await t.pumpAndSettle();
      }
      expect(find.text('Get a lawyer'), findsOneWidget);
      expect(find.text('Finish tour'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tour-next')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('tour-card')), findsNothing);
      expect(
        find.text("That's the tour. Open the guide whenever you need it."),
        findsOneWidget,
      );
      final put = api.puts.single;
      expect(put.$2, '/users/me/tour/client-case');
      expect((put.$3 as Map)['status'], 'COMPLETED');
      expect((put.$3 as Map)['doneSteps'], [
        'composer',
        'tab-overview',
        'tab-docs',
        'case-credits',
        'get-lawyer',
      ]);
      await t.pumpAndSettle(const Duration(seconds: 4));
    },
  );

  testWidgets('skipping saves the tour as dismissed with the steps seen', (
    t,
  ) async {
    final api = TourApi();
    await t.pumpWidget(casePage(api, tenant: 'PH'));
    await settle(t);
    expect(find.text('Your case · 1 / 2'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tour-skip')));
    await settle(t);
    final body = api.puts.single.$3 as Map;
    expect(body['status'], 'DISMISSED');
    expect(body['doneSteps'], ['tab-overview']);
  });

  testWidgets(
    'a seen tour does not come back, and the guide replays it from the case menu',
    (t) async {
      final api = TourApi({'client-case': 'COMPLETED'});
      await t.pumpWidget(casePage(api));
      await settle(t);
      expect(find.byKey(const ValueKey('tour-card')), findsNothing);

      await t.tap(find.byIcon(Icons.more_horiz));
      await t.pumpAndSettle();
      expect(find.text('How many credits do I have?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('guide-question-0')));
      await t.pumpAndSettle();
      expect(find.text('Documents').evaluate().length, 2);
      expect(find.text('Got it'), findsOneWidget);
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();
      expect(api.puts, isEmpty, reason: 'a single answer is not the tour');

      await t.tap(find.byIcon(Icons.more_horiz));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('guide-tour')));
      await t.pumpAndSettle();
      expect(find.text('The interview'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tour-skip')));
      await t.pumpAndSettle();
      expect((api.puts.single.$3 as Map)['status'], 'DISMISSED');
    },
  );
}
