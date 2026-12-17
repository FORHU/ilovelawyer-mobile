import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/case_map.dart';
import 'package:ilovelawyer_mobile/features/graph/case_map_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';

// The web client's lib/cases/__tests__/case-map.test.ts, ported. Made-up items only.

final now = DateTime.utc(2026, 12, 16, 9); // a Wednesday

CaseMapItem item(
  String id, {
  String status = 'none',
  String? title,
  String? date = '2026-12-01T00:00:00.000Z',
  int parts = 0,
}) {
  final at = id.indexOf(':');
  final kind = id.substring(0, at), raw = id.substring(at + 1);
  return CaseMapItem(
    id: id,
    kind: kind,
    title: title ?? raw,
    date: date,
    addedAt: '2026-12-01T00:00:00.000Z',
    status: status,
    parts: parts,
    documentId: kind == 'doc' || kind == 'photo' ? raw : null,
  );
}

CaseMap mapOf(List<CaseMapItem> items, [List<CaseMapLink> links = const []]) =>
    CaseMap(items: items, links: links);

DocumentGraph graphOf(
  List<String> keys, [
  List<(String, String)> edges = const [],
]) => DocumentGraph(
  nodes: [
    for (final key in keys)
      GraphNode(
        key: key,
        name: '$key.pdf',
        mimeType: 'application/pdf',
        pageCount: 4,
        uploadedAt: '2026-12-01T00:00:00.000Z',
        degree: 1,
        community: 'g1',
        pageRank: 0.7,
      ),
  ],
  edges: [
    for (final (source, target) in edges)
      GraphEdge(
        key: '$source-$target',
        source: source,
        target: target,
        kind: LinkKind.similarContent,
        weight: 0.6,
        confidence: 0.9,
      ),
  ],
  communities: const [GraphCommunity('g1', 'Rent', 1)],
  documentCount: keys.length,
  linkCount: edges.length,
  built: true,
);

void main() {
  group('case map on the graph', () {
    test(
      'every item becomes a dot with its status; documents keep their graph details',
      () {
        final out = withMapItems(
          graphOf(['a']),
          mapOf([
            item('doc:a', status: 'new'),
            item('missing:m1', status: 'missing', title: 'Receipt'),
            item('date:t1', status: 'need'),
          ]),
        );
        expect(out.nodes.map((n) => n.key), ['a', 'missing:m1', 'date:t1']);
        final a = out.nodes[0];
        expect(a.name, 'a.pdf');
        expect(a.pageRank, 0.7);
        expect(a.community, 'g1');
        expect(a.item!.kind, 'doc');
        expect(a.item!.status, 'new');
        final m = out.nodes[1];
        expect(m.name, 'Receipt');
        expect(m.pageCount, 0);
        expect(m.community, isNull);
        expect(m.item!.kind, 'missing');
        expect(m.item!.status, 'missing');
        expect(out.documentCount, 3);
      },
    );

    test('links become edges, only between dots on the map', () {
      final out = withMapItems(
        graphOf(['a', 'b'], [('a', 'b')]),
        mapOf([item('doc:a'), item('doc:b')]),
      );
      expect(out.edges.map((e) => e.key), ['a-b']);
      final gone = withMapItems(
        graphOf(['a', 'b'], [('a', 'b')]),
        mapOf([item('doc:a')]),
      );
      expect(gone.edges, isEmpty);
    });

    test(
      "a new upload the graph has but the map hasn't listed yet still draws",
      () {
        final out = withMapItems(
          graphOf(['a', 'b'], [('a', 'b')]),
          mapOf([item('doc:a')]),
          onCase: {'a', 'b'},
        );
        expect(out.nodes.map((n) => n.key), ['a', 'b']);
        expect(out.nodes[1].item, isNull);
        expect(out.edges.map((e) => e.key), ['a-b']);
        // A document no longer on the case stays off, whatever the graph still holds.
        expect(
          withMapItems(
            graphOf(['a', 'b']),
            mapOf([item('doc:a')]),
            onCase: {'a'},
          ).nodes.map((n) => n.key),
          ['a'],
        );
      },
    );

    test(
      "the case's documents change the signature only when one is added or removed",
      () {
        expect(documentsSignature(['b', 'a']), documentsSignature(['a', 'b']));
        expect(
          documentsSignature(['a']),
          isNot(documentsSignature(['a', 'c'])),
        );
      },
    );

    test('missing items and dates get no size from page rank', () {
      final out = withMapItems(
        graphOf([]),
        mapOf([item('missing:m1'), item('date:t1')]),
      );
      expect(out.nodes.every((n) => n.pageRank == 0 && n.degree == 0), isTrue);
    });

    test(
      'a document missing from the graph still draws, from the map alone',
      () {
        final out = withMapItems(
          graphOf(['a']),
          mapOf([item('doc:a'), item('photo:p')]),
        );
        expect(out.nodes.map((n) => n.key), ['a', 'p']);
        expect(out.nodes[1].name, 'p');
        expect(out.nodes[1].mimeType, 'image/*');
        expect(out.nodes[1].item!.kind, 'photo');
      },
    );

    test("with no graph at all the map's own links draw", () {
      final out = withMapItems(
        null,
        mapOf(
          [item('doc:a'), item('doc:b')],
          const [
            CaseMapLink(
              id: 'l1',
              source: 'doc:a',
              target: 'doc:b',
              kind: 'REFERENCES',
              weight: 0.4,
            ),
            CaseMapLink(
              id: 'l2',
              source: 'doc:a',
              target: 'doc:b',
              kind: 'SOMETHING_NEW',
              weight: 0.4,
            ),
          ],
        ),
      );
      expect(out.nodes.map((n) => n.key), ['a', 'b']);
      expect(out.edges, hasLength(1));
      final e = out.edges.single;
      expect((e.key, e.source, e.target), ('l1', 'a', 'b'));
      expect(e.kind, LinkKind.references);
      expect(e.weight, 0.4);
    });

    test('marks: new is fresh, need rings, every status is kept by key', () {
      final out = withMapItems(
        null,
        mapOf([
          item('doc:a', status: 'new'),
          item('date:t1', status: 'need'),
          item('missing:m', status: 'missing'),
        ]),
      );
      final marks = mapMarks(out);
      expect(marks.fresh, {'a'});
      expect(marks.ring, {'date:t1'});
      expect(marks.statusOf['missing:m'], 'missing');
    });

    test('reads the API answer tolerantly', () {
      final map = CaseMap.from({
        'items': [
          {
            'id': 'doc:d1',
            'kind': 'doc',
            'title': 'Lease',
            'status': 'need',
            'source': 'email',
            'people': ['Ana Cruz', 3],
            'parts': 2,
            'documentId': 'd1',
          },
          {'id': 'x:1', 'kind': 'video', 'title': 'Skipped'},
          {'id': 'date:1', 'kind': 'date', 'status': 'later', 'source': 'fax'},
        ],
        'links': [
          {'id': 'l', 'source': 'doc:d1', 'target': 'date:1', 'kind': 'X'},
          {'id': 'bad'},
        ],
        'graph': 'building',
        'previousVisitAt': '2026-12-10T00:00:00.000Z',
      });
      expect(map.items.map((i) => i.id), ['doc:d1', 'date:1']);
      expect(map.items[0].people, ['Ana Cruz']);
      expect(map.items[0].parts, 2);
      expect(map.items[0].source, 'email');
      expect(map.items[1].status, 'none');
      expect(map.items[1].source, 'upload');
      expect(map.links.map((l) => l.id), ['l']);
      expect(map.graph, 'building');
      expect(map.previousVisitAt, '2026-12-10T00:00:00.000Z');
    });
  });

  group('map filters', () {
    final items = [
      item('date:soon', status: 'need', date: '2026-12-18T00:00:00.000Z'),
      item('missing:m', status: 'missing', date: '2026-12-01T00:00:00.000Z'),
      item('doc:week', status: 'new', date: '2026-12-14T08:00:00.000Z'),
      item('doc:old', status: 'seen', date: '2026-11-02T08:00:00.000Z'),
    ];
    List<String> keys(Set<String> s) => s.toList()..sort();

    test('nothing on dims nothing', () {
      expect(applyMapFilters(items, const MapFilters(), now), isEmpty);
    });

    test('needs you dims everything not need or missing', () {
      expect(
        keys(applyMapFilters(items, const MapFilters(needsYou: true), now)),
        ['old', 'week'],
      );
    });

    test('today keeps items dated this week', () {
      expect(keys(applyMapFilters(items, const MapFilters(today: true), now)), [
        'missing:m',
        'old',
      ]);
    });

    test('both together keep the overlap', () {
      expect(
        keys(
          applyMapFilters(
            items,
            const MapFilters(needsYou: true, today: true),
            now,
          ),
        ),
        ['missing:m', 'old', 'week'],
      );
    });
  });

  group("keeping this visit's new marks", () {
    test('keeps keys marked new earlier while they are still on the map', () {
      final later = mapMarks(
        withMapItems(
          null,
          mapOf([
            item('doc:a', status: 'seen'),
            item('doc:b'),
            item('missing:m', status: 'missing'),
          ]),
        ),
      );
      final kept = keepFresh({'a', 'gone', 'missing:m'}, later);
      expect(kept.fresh, {'a'});
      expect(kept.statusOf['a'], 'new');
      expect(kept.statusOf['b'], 'none');
      expect(kept.statusOf['missing:m'], 'missing');
    });

    test('adds what is new on the latest read', () {
      final later = mapMarks(
        withMapItems(
          null,
          mapOf([item('doc:a'), item('doc:c', status: 'new')]),
        ),
      );
      expect(keepFresh({'a'}, later).fresh, {'a', 'c'});
    });
  });

  group('status colours', () {
    const ink = Color(0xFF111111), group = Color(0xFF222222);
    const grey = Color(0xFF333333);
    test('need gold, new in ink, seen grey, the rest to the group', () {
      expect(statusColor('need', ink, group), needColor);
      expect(statusColor('new', ink, group), ink);
      expect(statusColor('seen', ink, group), seenColor);
      expect(statusColor('none', ink, group), group);
      expect(statusColor('none', ink, group, grey), grey);
      expect(statusColor('missing', ink, group, grey), grey);
      expect(statusColor(null, ink, group, grey), group);
      expect(statusColor(null, ink, group), group);
    });
  });

  group('days left', () {
    test('counts whole days from the viewer\'s today to a date', () {
      CaseMapItem on(String day) =>
          item('date:x', date: '${day}T00:00:00.000Z');
      expect(daysLeft(on('2026-12-16'), now), 0);
      expect(daysLeft(on('2026-12-18'), now), 2);
      expect(daysLeft(on('2026-12-10'), now), isNull);
      expect(daysLeft(item('doc:x'), now), isNull);
      expect(daysLeft(item('date:x', date: null), now), isNull);
    });

    test('weeks start on Monday', () {
      expect(weekStart(now), DateTime.utc(2026, 12, 14));
      expect(
        weekStart(DateTime.utc(2026, 12, 14, 1)),
        DateTime.utc(2026, 12, 14),
      );
      expect(
        weekStart(DateTime.utc(2026, 12, 20, 23)),
        DateTime.utc(2026, 12, 14),
      );
    });
  });

  group('the map routes', () {
    test('ask with the time zone, and store the visit', () async {
      final calls = <String>[];
      final maps = CaseMapRepository((method, path, {body}) async {
        calls.add('$method $path');
        if (method == 'POST') {
          return {'previousVisitAt': '2026-12-10T00:00:00.000Z'};
        }
        return {
          'items': [
            {'id': 'missing:m', 'kind': 'missing', 'title': 'Receipt'},
          ],
        };
      });
      final map = await maps.caseMap('c 1', timeZone: 'Asia/Manila');
      expect(map.items.single.title, 'Receipt');
      expect(await maps.markVisit('c 1'), '2026-12-10T00:00:00.000Z');
      await maps.caseMap('c 1');
      expect(calls, [
        'GET /client/cases/c%201/map?tz=Asia%2FManila',
        'POST /client/cases/c%201/map/visit',
        'GET /client/cases/c%201/map',
      ]);
    });

    test('the phone\'s zone goes as an IANA name', () {
      expect(deviceTimeZone(DateTime.utc(2026)), 'UTC');
      final local = deviceTimeZone(DateTime(2026, 12, 16));
      // Whatever the machine's zone: a name the API's Intl takes, or none.
      expect(local == null || local == 'UTC' || local.contains('/'), isTrue);
    });
  });
}
