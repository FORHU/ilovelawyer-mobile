import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_labels.dart';

import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

/// d1's one link: to d2, about Maria Santos, with a quote from page 2 of d2.
Json depositLink() => {
  'document': {
    'id': 'd2',
    'name': 'Deposit receipt.jpg',
    'mimeType': 'image/jpeg',
  },
  'strength': 0.7,
  'links': [
    {
      'id': 'l1',
      'kind': 'SHARES_ENTITY',
      'confidence': 0.8,
      'reason': 'Both mention Maria Santos',
      'evidence': [
        {
          'documentId': 'd2',
          'quote': 'Received from Maria Santos',
          'entity': 'Maria Santos',
          'page': 2,
        },
      ],
    },
  ],
};

FakeCase sheetCase() => FakeCase()
  ..graph = graphJson(
    [
      node(
        'd1',
        'Tenancy agreement.pdf',
        mimeType: 'application/pdf',
        pageCount: 4,
        community: 'g1',
      ),
      node('d2', 'Deposit receipt.jpg', mimeType: 'image/jpeg'),
    ],
    edges: [edge('l1', 'd1', 'd2', kind: 'SHARES_ENTITY')],
    communities: [
      {'id': 'g1', 'label': 'Tenancy', 'size': 1},
    ],
  )
  ..connections = {
    'd1': [depositLink()],
    'd2': [],
  }
  ..local = {
    'd1/1': graphJson(
      [node('d1', 'Tenancy agreement.pdf'), node('d2', 'Deposit receipt.jpg')],
      edges: [edge('l1', 'd1', 'd2')],
      centerId: 'd1',
    ),
    'd1/2': graphJson([node('d1', 'Tenancy agreement.pdf')], centerId: 'd1'),
  };

Future<void> tapDot(WidgetTester tester, String key) async {
  tester.widget<GraphCanvas>(find.byType(GraphCanvas)).onTapDot!(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a tapped dot opens its sheet with what it is and its links', (
    tester,
  ) async {
    final fake = sheetCase();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await tapDot(tester, 'd1');

    expect(find.text('Tenancy agreement.pdf'), findsOneWidget);
    expect(find.textContaining('PDF · 4 pages · Uploaded'), findsOneWidget);
    expect(find.text('Group: Tenancy'), findsOneWidget);
    expect(find.text('Deposit receipt.jpg'), findsOneWidget);
    expect(find.text('Shared details'), findsOneWidget);
    expect(find.text('Both mention Maria Santos'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Link strength 70%'), findsOneWidget);
    semantics.dispose();

    await tester.tap(find.text('Show where (1)'));
    await tester.pumpAndSettle();
    expect(find.text('“Received from Maria Santos”'), findsOneWidget);
    expect(find.text('Deposit receipt.jpg, page 2'), findsOneWidget);
  });

  testWidgets('picking a linked document moves the sheet to it', (
    tester,
  ) async {
    await tester.pumpWidget(app(sheetCase()));
    await settle(tester);
    await tapDot(tester, 'd1');
    await tester.tap(find.text('Deposit receipt.jpg'));
    await tester.pumpAndSettle();
    expect(find.text('No connected documents found yet.'), findsOneWidget);
    expect(find.textContaining('Image · 1 page'), findsOneWidget);
    expect(tester.widget<GraphCanvas>(find.byType(GraphCanvas)).selected, 'd2');
  });

  testWidgets('Open document opens the original', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      app(
        sheetCase(),
        openOriginal: (_, id, name) async => opened.add('$id $name'),
      ),
    );
    await settle(tester);
    await tapDot(tester, 'd1');
    await tester.tap(find.text('Open document'));
    await tester.pumpAndSettle();
    expect(opened, ['d1 Tenancy agreement.pdf']);
  });

  testWidgets('"These aren\'t related" asks, hides the link and refreshes', (
    tester,
  ) async {
    final fake = sheetCase();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await tapDot(tester, 'd1');
    expect(fake.graphCalls, 1);

    await tester.tap(find.byTooltip('These aren’t related'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.calls.where((c) => c.startsWith('PATCH')), isEmpty);

    fake.connections['d1'] = [];
    await tester.tap(find.byTooltip('These aren’t related'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide link'));
    await tester.pumpAndSettle();
    expect(fake.calls, contains('PATCH /client/cases/c1/document-links/l1'));
    expect(fake.bodies['PATCH /client/cases/c1/document-links/l1'], {
      'hidden': true,
    });
    expect(fake.graphCalls, 2);
    expect(find.text('No connected documents found yet.'), findsOneWidget);
  });

  testWidgets('Show linked documents draws the local graph, 1 to 3 steps', (
    tester,
  ) async {
    final fake = sheetCase();
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await tapDot(tester, 'd1');
    await tester.tap(find.text('Show linked documents'));
    await tester.pumpAndSettle();
    await settle(tester);

    expect(
      fake.calls,
      contains('GET /client/cases/c1/documents/d1/local-graph?depth=1'),
    );
    expect(find.text('Linked to Tenancy agreement.pdf'), findsOneWidget);
    expect(find.text('2 documents, 1 link'), findsOneWidget);

    await tester.tap(find.text('2'));
    await settle(tester);
    expect(
      fake.calls,
      contains('GET /client/cases/c1/documents/d1/local-graph?depth=2'),
    );
    expect(find.text('1 document, 0 links'), findsOneWidget);

    await tester.tap(find.text('Back to all documents'));
    await settle(tester);
    expect(find.textContaining('Linked to'), findsNothing);
    expect(find.text('2 documents, 1 link'), findsOneWidget);
  });

  testWidgets('a failed local graph offers Try again', (tester) async {
    final fake = sheetCase()..local['d1/1'] = Exception('offline');
    await tester.pumpWidget(app(fake));
    await settle(tester);
    await tapDot(tester, 'd1');
    await tester.tap(find.text('Show linked documents'));
    await tester.pumpAndSettle();
    expect(find.text('We couldn’t load the linked documents'), findsOneWidget);
    expect(find.text('Back to all documents'), findsOneWidget);
  });

  testWidgets('reasons name up to three names, then count the rest', (
    tester,
  ) async {
    late String reason, plain;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            reason = linkReason(context, LinkKind.sharesEntity, [
              for (final name in ['Ana', 'Ben', 'Cy', 'Dee'])
                LinkEvidence(documentId: 'd1', quote: '', entity: name),
            ]);
            plain = linkReason(context, LinkKind.sharesEntity, null);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(reason, 'Both mention Ana, Ben, Cy and 1 more');
    expect(plain, 'Mention the same things');
  });

  test('tells the file type from the mime type or the name', () {
    expect(documentType('application/pdf', 'a'), DocumentType.pdf);
    expect(documentType(null, 'photo.HEIC'), DocumentType.image);
    expect(documentType(null, 'mail.eml'), DocumentType.email);
    expect(documentType(null, 'sheet.xlsx'), DocumentType.spreadsheet);
    expect(documentType(null, 'notes'), DocumentType.file);
  });
  testWidgets(
    'a Filipino reader gets the graph, its sheet and its dialog in Filipino',
    (tester) async {
      await tester.pumpWidget(app(sheetCase(), filipino: true));
      await settle(tester);
      expect(find.text('2 dokumento, 1 ugnayan'), findsOneWidget);
      expect(find.text('Listahan'), findsOneWidget);

      await tapDot(tester, 'd1');
      expect(find.text('Buksan ang dokumento'), findsOneWidget);
      expect(find.text('Pangkat: Tenancy'), findsOneWidget);
      expect(find.text('Parehong pangalan'), findsOneWidget);
      expect(
        find.text('Parehong binabanggit ang Maria Santos'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Hindi magkaugnay ang mga ito'));
      await tester.pumpAndSettle();
      expect(find.text('Hindi ba magkaugnay ang mga ito?'), findsOneWidget);
      expect(find.text('Kanselahin'), findsOneWidget);
    },
  );
  testWidgets('a Korean phone gets the graph in Korean', (tester) async {
    await tester.pumpWidget(app(sheetCase(), locale: const Locale('ko')));
    await settle(tester);
    expect(find.text('문서 2개, 연결 1개'), findsOneWidget);
    expect(find.text('목록'), findsOneWidget);

    await tapDot(tester, 'd1');
    expect(find.text('문서 열기'), findsOneWidget);
    expect(find.text('그룹: Tenancy'), findsOneWidget);
    expect(find.text('둘 다 Maria Santos을(를) 언급함'), findsOneWidget);
  });
}
