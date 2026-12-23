import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_email_picker.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

final origin = Uri.parse('https://api.example.test/api');

/// The client's Gmail and case over a fake API, recording what's posted.
class Gmail {
  Gmail({
    this.connected = true,
    this.matches = const [
      {
        'id': 'm1',
        'subject': 'Your dismissal',
        'from': 'HR <hr@acme.test>',
        'attachmentNames': ['letter.pdf'],
        'relevance': 'high',
        'reason': 'The dismissal letter from your employer.',
      },
      {
        'id': 'm2',
        'subject': 'Rota for March',
        'from': 'Manager <boss@acme.test>',
        'attachmentNames': <String>[],
        'relevance': 'medium',
        'reason': 'Mentions the shifts you were taken off.',
      },
    ],
    this.searched = 40,
  });
  final bool connected;
  final List<Map<String, dynamic>> matches;
  final int searched;
  final posts = <String, List<Map>>{};
  final searches = <String>[];
  var suggestCalls = 0, caseLoads = 0;

  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/client/limits') {
      return {
        'upload': {
          'extensions': ['pdf', 'jpg', 'png', 'docx'],
        },
      };
    }
    if (path.startsWith('/client/gmail/messages?')) {
      searches.add(Uri.parse(path).queryParameters['q'] ?? '');
      if (!connected) {
        throw const ApiException(
          409,
          'Connect Gmail first.',
          code: 'GMAIL_NOT_CONNECTED',
        );
      }
      return {
        'messages': [
          {
            'id': 'm9',
            'subject': 'Payslip',
            'from': 'Payroll',
            'attachmentNames': ['march.pdf'],
          },
        ],
      };
    }
    if (path == '/client/gmail/messages/m1') {
      return {
        'id': 'm1',
        'subject': 'Your dismissal',
        'from': 'HR <hr@acme.test>',
        'attachments': [
          {
            'partId': 'p1',
            'filename': 'letter.pdf',
            'size': 48 * 1024,
            'inline': false,
          },
          {
            'partId': 'p2',
            'filename': 'tool.exe',
            'size': 900,
            'inline': false,
          },
          {'partId': 'p3', 'filename': 'logo.png', 'size': 300, 'inline': true},
        ],
      };
    }
    if (path == '/client/gmail/messages/m9') {
      return {
        'id': 'm9',
        'subject': 'Payslip',
        'from': 'Payroll',
        'attachments': [
          {'partId': 'q1', 'filename': 'march.pdf', 'size': 2048},
        ],
      };
    }
    if (method == 'POST' && path.endsWith('/gmail-suggestions')) {
      suggestCalls++;
      return {'matches': matches, 'searched': searched};
    }
    if (method == 'POST') {
      posts.putIfAbsent(path, () => []).add(body as Map);
      if (path.endsWith('/gmail-imports')) {
        return {
          'documents': [
            if (body['includeEmail'] == true)
              {'id': 'd1', 'name': 'Your dismissal.pdf'},
            for (final id in body['attachmentPartIds'] as List)
              {'id': 'd-$id', 'name': id == 'p1' ? 'letter.pdf' : '$id'},
          ],
        };
      }
      return {'ok': true};
    }
    if (path == '/client/cases/c1') {
      caseLoads++;
      return {'documents': <Map>[], 'title': 'Unfair dismissal'};
    }
    if (path == '/client/cases/c1/documents/folders') return {'folders': []};
    throw StateError('unexpected $method $path');
  }

  DocumentsRepository get repo => DocumentsRepository(
    request: request,
    apiOrigin: origin,
    clientWebOrigin: () => origin,
  );
}

Widget app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// A page with one button that opens [open], and the answer it gave.
class Opener extends StatefulWidget {
  const Opener(this.open, {super.key});
  final Future<bool> Function(BuildContext) open;
  @override
  State<Opener> createState() => OpenerState();
}

class OpenerState extends State<Opener> {
  bool? result;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        ElevatedButton(
          onPressed: () async {
            final answer = await widget.open(context);
            setState(() => result = answer);
          },
          child: const Text('open'),
        ),
        Text('result: $result'),
      ],
    ),
  );
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool? checkbox(WidgetTester tester, String key) => tester
    .widget<Checkbox>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Checkbox),
      ),
    )
    .value;

bool enabled(WidgetTester tester, String key) =>
    tester
        .widget<Checkbox>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Checkbox),
          ),
        )
        .onChanged !=
    null;

void main() {
  // The one-time explanation was seen, unless a test says otherwise.
  setUp(() => SharedPreferences.setMockInitialValues({gmailConsentKey: true}));

  Future<void> openImport(
    WidgetTester tester,
    Gmail gmail, {
    String tenant = 'UK',
  }) async {
    await tester.pumpWidget(
      app(
        Opener(
          (context) =>
              importFromGmail(context, gmail.repo, 'c1', tenant: tenant),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('UK: the AI suggests emails, with how likely each is and why', (
    tester,
  ) async {
    final gmail = Gmail();
    await openImport(tester, gmail);
    expect(find.text('Find emails in Gmail'), findsOneWidget);
    expect(find.byKey(const ValueKey('gmail-suggest-card')), findsOneWidget);
    expect(find.text('Suggest by AI'), findsOneWidget);
    expect(find.text('Payslip'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    expect(gmail.suggestCalls, 1);
    expect(find.text('Suggested by AI'), findsOneWidget);
    expect(
      find.text(
        '2 of the 40 emails it looked at. The AI can miss emails or include unrelated ones, so check before adding.',
      ),
      findsOneWidget,
    );
    expect(find.text('Your dismissal'), findsOneWidget);
    expect(find.text('Likely related'), findsOneWidget);
    expect(find.text('Possibly related'), findsOneWidget);
    expect(
      find.text('The dismissal letter from your employer.'),
      findsOneWidget,
    );
    expect(find.text('Payslip'), findsNothing);

    // Back to search keeps them: no second run until asked.
    await tap(tester, find.byKey(const ValueKey('gmail-back-to-search')));
    expect(find.text('See AI suggestions'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    expect(gmail.suggestCalls, 1);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest-again')));
    expect(gmail.suggestCalls, 2);
  });

  testWidgets(
    'importing a suggested email adds it and the attachments a case takes',
    (tester) async {
      final gmail = Gmail();
      await openImport(tester, gmail);
      await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
      await tap(tester, find.byKey(const ValueKey('gmail-row-m1')));

      expect(find.text('Add to this case'), findsOneWidget);
      expect(find.text('The email, as a PDF'), findsOneWidget);
      expect(checkbox(tester, 'gmail-include-email'), isTrue);
      // The PDF starts ticked; the .exe can't be added; the inline logo isn't offered.
      expect(checkbox(tester, 'gmail-part-p1'), isTrue);
      expect(find.text('48 KB'), findsOneWidget);
      expect(checkbox(tester, 'gmail-part-p2'), isFalse);
      expect(enabled(tester, 'gmail-part-p2'), isFalse);
      expect(
        find.text('900 B · This file type can’t be added to a case'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('gmail-part-p3')), findsNothing);
      expect(find.text('Add 2 to case'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('gmail-include-email')));
      expect(find.text('Add 1 to case'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('gmail-add')));

      expect(gmail.posts['/client/cases/c1/gmail-imports'], [
        {
          'messageId': 'm1',
          'includeEmail': false,
          'attachmentPartIds': ['p1'],
        },
      ]);
      expect(find.text('Added 1 document to this case'), findsOneWidget);
      expect(find.text('letter.pdf'), findsOneWidget);
      expect(
        find.text(
          'They’re in Documents now, and the AI can use them once they’ve been read.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.byKey(const ValueKey('gmail-done')));
      expect(find.text('result: true'), findsOneWidget);
    },
  );

  testWidgets('back from a suggested email returns to the suggestions', (
    tester,
  ) async {
    final gmail = Gmail();
    await openImport(tester, gmail);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    await tap(tester, find.byKey(const ValueKey('gmail-row-m1')));
    expect(find.text('Back to suggestions'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-back')));
    expect(find.text('Suggested by AI'), findsOneWidget);
    expect(gmail.suggestCalls, 1);
  });

  testWidgets('when the AI finds nothing, it says how many it looked at', (
    tester,
  ) async {
    final gmail = Gmail(matches: const [], searched: 25);
    await openImport(tester, gmail);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    expect(
      find.text(
        'The AI didn’t find emails about this case among the 25 it looked at. Try searching yourself, or tell the AI more about who’s involved.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('PH: Gmail search and import, without AI suggestions', (
    tester,
  ) async {
    final gmail = Gmail();
    await openImport(tester, gmail, tenant: 'PH');
    expect(find.byKey(const ValueKey('gmail-suggest-card')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('gmail-row-m9')));
    expect(checkbox(tester, 'gmail-part-q1'), isTrue);
    expect(find.text('2.0 KB'), findsNothing);
    expect(find.text('2 KB'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-add')));
    expect(gmail.posts['/client/cases/c1/gmail-imports']!.single, {
      'messageId': 'm9',
      'includeEmail': true,
      'attachmentPartIds': ['q1'],
    });
    expect(find.text('Added 2 documents to this case'), findsOneWidget);
  });

  testWidgets('before Gmail is connected there are no suggestions to offer', (
    tester,
  ) async {
    final gmail = Gmail(connected: false);
    await openImport(tester, gmail);
    expect(find.text('Connect Gmail'), findsOneWidget);
    expect(find.text('Connect Gmail first.'), findsOneWidget);
    // The design's connect step: what Gmail access does and doesn't do.
    expect(find.text('Find emails about your case'), findsOneWidget);
    expect(
      find.text('Read-only. We never send, delete or change your email.'),
      findsOneWidget,
    );
    expect(find.text('We search only when you ask.'), findsOneWidget);
    expect(
      find.text('Only the emails you pick go into your case.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Connect Gmail'), findsOneWidget);
    expect(find.byKey(const ValueKey('gmail-suggest-card')), findsNothing);
    expect(gmail.suggestCalls, 0);
  });

  testWidgets('proof: a picked email is staged as drafts for the suggestion', (
    tester,
  ) async {
    final gmail = Gmail();
    await tester.pumpWidget(
      app(
        Opener(
          (context) => pickProofEmail(
            context,
            gmail.repo,
            'c1',
            'missing-7',
            tenant: 'UK',
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Add email'), findsOneWidget);
    expect(find.byKey(const ValueKey('gmail-suggest-card')), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-row-m9')));
    // Proof starts with only the email ticked, as before.
    expect(checkbox(tester, 'gmail-part-q1'), isFalse);
    await tap(tester, find.byKey(const ValueKey('gmail-part-q1')));
    await tap(tester, find.byKey(const ValueKey('gmail-add')));
    expect(gmail.posts['/client/cases/c1/evidence/drafts/gmail'], [
      {
        'messageId': 'm9',
        'includeEmail': true,
        'attachmentPartIds': ['q1'],
        'missingEvidenceId': 'missing-7',
      },
    ]);
    expect(gmail.posts['/client/cases/c1/gmail-imports'], isNull);
    expect(find.text('result: true'), findsOneWidget);
  });

  testWidgets('the first time, the promises come before anything is read', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final gmail = Gmail();
    await openImport(tester, gmail, tenant: 'PH');
    expect(find.byKey(const ValueKey('gmail-consent-title')), findsOneWidget);
    for (final promise in [
      'Read-only. We never send, delete or change your email.',
      'We search only when you ask.',
      'Only the emails you pick go into your case.',
      'You can disconnect Gmail at any time in Settings.',
    ]) {
      expect(find.text(promise), findsOneWidget);
    }
    expect(gmail.searches, isEmpty);
    expect(find.byKey(const ValueKey('gmail-search')), findsNothing);

    await tap(tester, find.byKey(const ValueKey('gmail-consent-continue')));
    expect(gmail.searches, ['']);
    expect(find.text('Payslip'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(gmailConsentKey), isTrue);
  });

  testWidgets('agreeing then finding Gmail unconnected does not repeat them', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await openImport(tester, Gmail(connected: false), tenant: 'PH');
    await tap(tester, find.byKey(const ValueKey('gmail-consent-continue')));
    expect(find.byKey(const ValueKey('gmail-connect-title')), findsOneWidget);
    expect(find.text('We search only when you ask.'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Connect Gmail'), findsOneWidget);
  });

  testWidgets('quick filters search with Gmail operators', (tester) async {
    final gmail = Gmail();
    await openImport(tester, gmail, tenant: 'PH');
    await tester.enterText(
      find.byKey(const ValueKey('gmail-search')),
      'payslip',
    );
    await tap(tester, find.byKey(const ValueKey('gmail-filter-attachments')));
    expect(gmail.searches.last, 'payslip has:attachment');
    await tap(tester, find.byKey(const ValueKey('gmail-filter-recent')));
    await tap(tester, find.byKey(const ValueKey('gmail-filter-promotions')));
    expect(
      gmail.searches.last,
      'payslip has:attachment newer_than:1y -category:promotions',
    );
    await tap(tester, find.byKey(const ValueKey('gmail-filter-attachments')));
    expect(gmail.searches.last, 'payslip newer_than:1y -category:promotions');
  });

  testWidgets('suggested emails sit above the other emails', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gmail = Gmail();
    await openImport(tester, gmail);
    expect(find.byKey(const ValueKey('gmail-suggested-section')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    await tap(tester, find.byKey(const ValueKey('gmail-back-to-search')));
    final suggested = tester.getTopLeft(
      find.byKey(const ValueKey('gmail-suggested-section')),
    );
    final first = tester.getTopLeft(find.byKey(const ValueKey('gmail-row-m1')));
    final other = tester.getTopLeft(
      find.byKey(const ValueKey('gmail-other-section')),
    );
    final last = tester.getTopLeft(find.byKey(const ValueKey('gmail-row-m9')));
    expect(suggested.dy, lessThan(first.dy));
    expect(first.dy, lessThan(other.dy));
    expect(other.dy, lessThan(last.dy));
    expect(find.text('Suggested for your case'.toUpperCase()), findsOneWidget);
    expect(find.text('Other emails'.toUpperCase()), findsOneWidget);
  });

  testWidgets('ticked emails are added together, each with what it can take', (
    tester,
  ) async {
    final gmail = Gmail();
    await openImport(tester, gmail);
    await tap(tester, find.byKey(const ValueKey('gmail-suggest')));
    await tap(tester, find.byKey(const ValueKey('gmail-back-to-search')));
    expect(find.byKey(const ValueKey('gmail-add-picked')), findsNothing);
    await tap(tester, find.byKey(const ValueKey('gmail-tick-m1')));
    await tap(tester, find.byKey(const ValueKey('gmail-tick-m9')));
    // Ticking doesn't open the email.
    expect(find.text('The email, as a PDF'), findsNothing);
    expect(find.text('Add 2 emails to case'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-add-picked')));
    expect(gmail.posts['/client/cases/c1/gmail-imports'], [
      {
        'messageId': 'm1',
        'includeEmail': true,
        'attachmentPartIds': ['p1'],
      },
      {
        'messageId': 'm9',
        'includeEmail': true,
        'attachmentPartIds': ['q1'],
      },
    ]);
    expect(find.text('Added 4 documents to this case'), findsOneWidget);
  });

  testWidgets('proof: ticked emails become drafts and close the page', (
    tester,
  ) async {
    final gmail = Gmail();
    await tester.pumpWidget(
      app(
        Opener(
          (context) =>
              pickProofEmail(context, gmail.repo, 'c1', null, tenant: 'PH'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('gmail-tick-m9')));
    expect(find.text('Add 1 email'), findsOneWidget);
    await tap(tester, find.byKey(const ValueKey('gmail-add-picked')));
    expect(gmail.posts['/client/cases/c1/evidence/drafts/gmail'], [
      {
        'messageId': 'm9',
        'includeEmail': true,
        'attachmentPartIds': ['q1'],
      },
    ]);
    expect(find.text('result: true'), findsOneWidget);
  });

  group('Documents tab', () {
    Future<void> documents(
      WidgetTester tester,
      Gmail gmail,
      String tenant,
    ) async {
      await tester.pumpWidget(
        app(
          CaseDocuments(
            caseId: 'c1',
            repository: gmail.repo,
            inCaseWorkspace: true,
            tenant: tenant,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final tenant in ['UK', 'PH']) {
      testWidgets('$tenant offers Gmail import', (tester) async {
        final gmail = Gmail();
        await documents(tester, gmail, tenant);
        expect(find.byKey(const ValueKey('documents-gmail')), findsOneWidget);
      });
    }

    testWidgets('KR has no Gmail', (tester) async {
      await documents(tester, Gmail(), 'KR');
      expect(find.byKey(const ValueKey('documents-gmail')), findsNothing);
    });

    testWidgets('an import reloads the documents', (tester) async {
      final gmail = Gmail();
      await documents(tester, gmail, 'PH');
      final before = gmail.caseLoads;
      await tap(tester, find.byKey(const ValueKey('documents-gmail')));
      expect(find.text('Find emails in Gmail'), findsWidgets);
      await tap(tester, find.byKey(const ValueKey('gmail-row-m9')));
      await tap(tester, find.byKey(const ValueKey('gmail-add')));
      await tap(tester, find.byKey(const ValueKey('gmail-done')));
      expect(find.byKey(const ValueKey('documents-gmail')), findsOneWidget);
      expect(gmail.caseLoads, greaterThan(before));
    });
  });
}
