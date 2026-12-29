import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/citation_text.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

const era = 'https://www.legislation.gov.uk/ukpga/1996/18/section/94';
const reply =
    'You may have a claim under [Employment Rights Act 1996, s.94]($era). '
    'See also [Polkey v AE Dayton](https://caselaw.nationalarchives.gov.uk/ukhl/1987/8).';

/// The case chat over a fake API, recording what's sent and which links open.
class Chat {
  Chat({this.missing = const [], this.questionsStatus});
  final List<String> missing;
  final String? questionsStatus;
  final sent = <Map>[];
  final opened = <Uri>[];
  bool openWorks = true;
  final messages = <Map<String, dynamic>>[
    {'id': 'a1', 'role': 'ai', 'text': reply},
  ];

  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (method == 'POST' && path.endsWith('/messages')) {
      sent.add(body as Map);
      messages.add({
        'id': 'u${sent.length}',
        'role': 'user',
        'text': body['text'],
        'replyStatus': 'DONE',
      });
      return {'messageId': 'u'};
    }
    if (path.endsWith('/messages?account=true')) {
      return {'replying': false, 'messages': messages};
    }
    if (path.endsWith('/intake')) {
      return {
        'status': 'READY',
        'missing': [
          for (final (i, q) in missing.indexed)
            {'id': 'g$i', 'question': q, 'why': ''},
        ],
      };
    }
    if (path.endsWith('/questions')) {
      return questionsStatus == null ? null : {'status': questionsStatus};
    }
    if (path.endsWith('/lawyer-readiness')) {
      return {'enabled': false, 'ready': false};
    }
    if (path.startsWith('/client/lawyer-requests')) return {'data': []};
    return {};
  }

  Future<void> pump(
    WidgetTester tester, {
    String tenant = 'UK',
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(brightness: Brightness.dark),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CaseInterview(
            id: 'c1',
            repo: CaseRepository(request),
            tenant: tenant,
            placeKnown: true,
            openLink: (uri) async {
              opened.add(uri);
              return openWorks;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('citations split exactly as the web splits them', () {
    expect(citationSegments(reply), [
      const TextSegment('You may have a claim under '),
      const LinkSegment('Employment Rights Act 1996, s.94', era),
      const TextSegment('. See also '),
      const LinkSegment(
        'Polkey v AE Dayton',
        'https://caselaw.nationalarchives.gov.uk/ukhl/1987/8',
      ),
      const TextSegment('.'),
    ]);
    expect(citationSegments('No links here'), [
      const TextSegment('No links here'),
    ]);
    // Only web addresses become links.
    expect(citationSegments('[x](javascript:alert(1))'), [
      const TextSegment('[x](javascript:alert(1))'),
    ]);
    expect(citationSegments('[Act](https://a.example/b)'), [
      const LinkSegment('Act', 'https://a.example/b'),
    ]);
  });

  testWidgets('citations show as pills that open the source page', (
    tester,
  ) async {
    final chat = Chat();
    await chat.pump(tester);
    expect(find.textContaining('](https://'), findsNothing);
    expect(find.text('Employment Rights Act 1996, s.94'), findsOneWidget);
    expect(find.text('Polkey v AE Dayton'), findsOneWidget);
    await tap(tester, find.text('Employment Rights Act 1996, s.94'));
    expect(chat.opened, [Uri.parse(era)]);
  });

  testWidgets('a link that won’t open says so', (tester) async {
    final chat = Chat()..openWorks = false;
    await chat.pump(tester);
    await tap(tester, find.text('Polkey v AE Dayton'));
    expect(find.text('Couldn’t open the link.'), findsOneWidget);
  });

  testWidgets('the client’s own words stay as typed', (tester) async {
    final chat = Chat();
    chat.messages.add({
      'id': 'u0',
      'role': 'user',
      'text': 'I read [this](https://a.example/b)',
      'replyStatus': 'DONE',
    });
    await chat.pump(tester);
    expect(find.text('I read [this](https://a.example/b)'), findsOneWidget);
  });

  testWidgets('questions still to cover show and send when tapped', (
    tester,
  ) async {
    final chat = Chat(
      missing: ['When did your job start?', 'What did your contract say?'],
    );
    await chat.pump(tester);
    expect(
      find.text(
        '2 things still to cover. See the Overview tab, or tap to ask here',
      ),
      findsOneWidget,
    );
    expect(find.text('When did your job start?'), findsNothing);
    await tap(tester, find.byKey(const Key('chat-gaps')));
    expect(find.text('When did your job start?'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('chat-gap-0')));
    expect(chat.sent.single, {'text': 'When did your job start?'});
  });

  testWidgets('held back while the case’s questions are under way', (
    tester,
  ) async {
    final chat = Chat(missing: ['When?'], questionsStatus: 'OPEN');
    await chat.pump(tester);
    expect(find.byKey(const Key('chat-gaps')), findsNothing);
  });

  testWidgets('nothing to cover, nothing shown', (tester) async {
    await Chat().pump(tester);
    expect(find.byKey(const Key('chat-gaps')), findsNothing);
  });

  testWidgets('Korean clients see it in Korean', (tester) async {
    final chat = Chat(missing: ['언제 입사했나요?']);
    await chat.pump(tester, tenant: 'KR', locale: const Locale('ko'));
    expect(
      find.text('아직 다룰 내용이 1개 있어요. 개요 탭을 보거나, 눌러서 여기서 물어보세요'),
      findsOneWidget,
    );
    expect(find.text('Employment Rights Act 1996, s.94'), findsOneWidget);
  });
}
