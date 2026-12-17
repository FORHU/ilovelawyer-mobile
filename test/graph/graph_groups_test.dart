import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';

import 'graph_fixtures.dart';

// Ported from the web client's lib/documents/__tests__/graph-groups.test.ts. The web's y grows
// upwards; here y grows downwards, so "the first row is the top one" is the smallest y.

const utc = Duration.zero;
const seoul = Duration(hours: 9);
const losAngeles = Duration(hours: -8);

/// Each group as "key [ids]", to compare whole lists at once.
List<String> keysAndIds(List<DocumentGroup> groups) => [
  for (final g in groups) '${g.key} ${g.documentIds}',
];

DocumentGraph withItems(
  DocumentGraph graph,
  Map<String, (String, String)> items,
) => graph.copyWith(
  nodes: [
    for (final n in graph.nodes)
      if (items[n.key] case (final status, final source))
        n.withItem(
          MapItemInfo(kind: 'doc', status: status, source: source, mapId: 'x'),
        )
      else
        n,
  ],
);

void main() {
  group('group by', () {
    test(
      "groups by topic in graphify's order, the most important first, with the rest last",
      () {
        final graph = graphOf(
          [
            node('a', 'A.pdf', community: 'g2'),
            node('b', 'B.pdf', community: 'g1', pageRank: 0.2),
            node('c', 'C.pdf', community: 'g1', pageRank: 0.9),
            node('d', 'D.pdf'),
          ],
          communities: [
            {'id': 'g1', 'label': 'Rent', 'size': 2},
            {'id': 'g2', 'label': null, 'size': 1},
          ],
        );
        expect(
          [
            for (final g in groupDocuments(graph, GroupMode.topic))
              '${g.key} ${g.color} ${g.documentIds}',
          ],
          ['topic:g1 0 [c, b]', 'topic:g2 1 [a]', 'topic:none -1 [d]'],
        );
      },
    );

    test('groups by file type, from the MIME type or else the name', () {
      expect(fileKind('application/pdf', 'x'), FileKind.pdf);
      expect(fileKind(null, 'Notice.DOCX'), FileKind.word);
      expect(fileKind('image/png', 'x'), FileKind.image);
      expect(fileKind(null, 'thing.bin'), FileKind.other);
      final graph = graphOf([
        node('a', 'a.png'),
        node('b', 'b.pdf'),
        node('c', 'c.pdf'),
      ]);
      expect(
        [
          for (final g in groupDocuments(graph, GroupMode.type))
            (g.key, g.documentIds.length),
        ],
        [('file:pdf', 2), ('file:image', 1)],
      );
    });

    test(
      "groups by upload month, earliest first, with this week's uploads last",
      () {
        final now = DateTime.parse('2026-12-16T12:00:00Z');
        final graph = graphOf([
          node('w', 'W', uploadedAt: '2026-12-15T10:00:00Z'),
          node('d', 'D', uploadedAt: '2026-12-03T10:00:00Z'),
          node('n', 'N', uploadedAt: '2026-11-20T10:00:00Z'),
          node('m', 'M', uploadedAt: '2026-12-14T00:00:00Z'),
        ]);
        final groups = groupDocuments(
          graph,
          GroupMode.date,
          now: now,
          dayOf: dayAtOffset(utc),
        );
        expect(keysAndIds(groups), [
          'date:2026-11-01 [n]',
          'date:2026-12-01 [d]',
          'date:thisWeek [m, w]',
        ]);
        expect(groups[0].name, const MonthName('2026-11-01'));
        expect(groups[2].name, isA<ThisWeekName>());
      },
    );

    test(
      'merges the oldest months into one Before group, 12 groups at most',
      () {
        final now = DateTime.parse('2026-12-16T12:00:00Z');
        final months = [
          for (var i = 0; i < 14; i++)
            node(
              'm$i',
              'M$i',
              uploadedAt: DateTime.utc(2025, 11 + i, 1).toIso8601String(),
            ),
        ];
        final groups = groupDocuments(
          graphOf([
            ...months,
            node('w', 'W', uploadedAt: '2026-12-15T00:00:00Z'),
          ]),
          GroupMode.date,
          now: now,
          dayOf: dayAtOffset(utc),
        );
        expect(groups, hasLength(12));
        expect(groups[0].key, 'date:before');
        expect(groups[0].name, const BeforeName('2026-03-01'));
        expect(groups[0].documentIds, ['m0', 'm1', 'm2', 'm3']);
        expect(groups[1].key, 'date:2026-03-01');
        expect(groups.last.key, 'date:thisWeek');
      },
    );

    test('puts a document with no upload date in the oldest group', () {
      final now = DateTime.parse('2026-12-16T12:00:00Z');
      final graph = graphOf([
        node('x', 'X', uploadedAt: ''),
        node('a', 'A', uploadedAt: '2026-10-05T00:00:00Z'),
        node('b', 'B', uploadedAt: '2026-11-05T00:00:00Z'),
      ]);
      expect(
        keysAndIds(
          groupDocuments(
            graph,
            GroupMode.date,
            now: now,
            dayOf: dayAtOffset(utc),
          ),
        ),
        ['date:2026-10-01 [x, a]', 'date:2026-11-01 [b]'],
      );
    });

    test(
      'puts every document in one group for All together, and for Connections',
      () {
        final graph = graphOf([
          node('a', 'A', pageRank: 0.1),
          node('b', 'B', pageRank: 0.9),
        ]);
        final all = groupDocuments(graph, GroupMode.all);
        expect(keysAndIds(all), ['all [b, a]']);
        expect(all.single.name, const AllName());
        expect(
          keysAndIds(groupDocuments(graph, GroupMode.links)),
          keysAndIds(all),
        );
      },
    );

    test("starts the week on the viewer's own Monday", () {
      expect(
        weekStart(DateTime.parse('2026-12-16T12:00:00Z'), dayAtOffset(utc)),
        '2026-12-14',
      );
      expect(
        weekStart(DateTime.parse('2026-12-14T00:00:00Z'), dayAtOffset(utc)),
        '2026-12-14',
      );
      expect(
        weekStart(DateTime.parse('2026-12-20T23:59:00Z'), dayAtOffset(utc)),
        '2026-12-14',
      );
      // 23:00 UTC on Sunday is already 08:00 on Monday in Seoul.
      expect(
        weekStart(DateTime.parse('2026-12-13T23:00:00Z'), dayAtOffset(seoul)),
        '2026-12-14',
      );
      expect(
        weekStart(DateTime.parse('2026-12-13T23:00:00Z'), dayAtOffset(utc)),
        '2026-12-07',
      );
    });

    test("files an upload by the viewer's own day and month", () {
      final now = DateTime.parse('2026-12-16T03:00:00Z');
      final graph = graphOf([
        node('mon', 'Mon', uploadedAt: '2026-12-13T23:00:00Z'),
        node('dec', 'Dec', uploadedAt: '2026-11-30T17:00:00Z'),
      ]);
      expect(
        keysAndIds(
          groupDocuments(
            graph,
            GroupMode.date,
            now: now,
            dayOf: dayAtOffset(seoul),
          ),
        ),
        ['date:2026-12-01 [dec]', 'date:thisWeek [mon]'],
      );
      expect(
        keysAndIds(
          groupDocuments(
            graph,
            GroupMode.date,
            now: now,
            dayOf: dayAtOffset(utc),
          ),
        ),
        ['date:2026-11-01 [dec]', 'date:2026-12-01 [mon]'],
      );
    });

    test(
      "groups a document by the day it's about when the case found one, else by its upload day",
      () {
        final now = DateTime.parse('2026-12-16T09:00:00Z');
        const uploadedAt = '2026-12-15T08:00:00Z';
        final graph = graphOf([
          node(
            'march',
            'Rent receipt March',
            uploadedAt: uploadedAt,
            documentDate: '2025-03-01',
          ),
          node(
            'april',
            'Rent receipt April',
            uploadedAt: uploadedAt,
            documentDate: '2025-04-01',
          ),
          node('photo', 'Photo', uploadedAt: uploadedAt),
          node('odd', 'Odd date', uploadedAt: uploadedAt, documentDate: 'soon'),
        ]);
        expect(
          keysAndIds(
            groupDocuments(
              graph,
              GroupMode.date,
              now: now,
              dayOf: dayAtOffset(utc),
            ),
          ),
          [
            'date:2025-03-01 [march]',
            'date:2025-04-01 [april]',
            'date:thisWeek [odd, photo]',
          ],
        );
        // The day it's about is a calendar day, the same in every time zone.
        expect(
          groupDocuments(
            graph,
            GroupMode.date,
            now: now,
            dayOf: dayAtOffset(losAngeles),
          )[0].documentIds,
          ['march'],
        );
      },
    );

    test(
      'falls back to the latest date a document mentions, then a date in its file name',
      () {
        final now = DateTime.parse('2026-12-16T09:00:00Z');
        const uploadedAt = '2026-12-15T08:00:00Z';
        Json date(String name) => entity(name, name, 'DATE');
        final graph = graphOf([
          node(
            'search',
            'deposit-scheme-search.pdf',
            uploadedAt: uploadedAt,
            entities: [
              date('1 Mar 2025'),
              date('20 March 2026'),
              date('21 December 2026'),
            ],
          ),
          node(
            'receipt',
            'rent-receipt-03-may-2025.pdf',
            uploadedAt: uploadedAt,
          ),
          node('photo', 'IMG_0042.jpg', uploadedAt: uploadedAt),
        ]);
        expect(
          keysAndIds(
            groupDocuments(
              graph,
              GroupMode.date,
              now: now,
              dayOf: dayAtOffset(utc),
            ),
          ),
          [
            'date:2025-05-01 [receipt]',
            'date:2026-03-01 [search]',
            'date:thisWeek [photo]',
          ],
        );
      },
    );

    test('splits the menu into the main modes and More', () {
      expect(mainGroupModes, [
        GroupMode.all,
        GroupMode.type,
        GroupMode.date,
        GroupMode.person,
        GroupMode.status,
        GroupMode.source,
      ]);
      expect(moreGroupModes, [GroupMode.links, GroupMode.topic]);
    });

    test('puts dates after this week in their own group, last', () {
      final now = DateTime.parse('2026-12-16T09:00:00Z');
      final graph = graphOf([
        node('hearing', 'Hearing', uploadedAt: '2026-12-30T00:00:00Z'),
        node('thu', 'Thursday', uploadedAt: '2026-12-17T00:00:00Z'),
        node('old', 'Old', uploadedAt: '2026-11-02T00:00:00Z'),
      ]);
      expect(
        keysAndIds(
          groupDocuments(
            graph,
            GroupMode.date,
            now: now,
            dayOf: dayAtOffset(utc),
          ),
        ),
        [
          'date:2026-11-01 [old]',
          'date:thisWeek [thu]',
          'date:upcoming [hearing]',
        ],
      );
    });

    test(
      "groups by the case map's status and source, in the order that matters to the client",
      () {
        final graph = withItems(
          graphOf([
            node('a', 'A'),
            node('b', 'B'),
            node('c', 'C'),
            node('d', 'D'),
            node('e', 'E'),
            node('f', 'F'),
          ]),
          {
            'a': ('seen', 'email'),
            'b': ('need', 'lawyer'),
            'c': ('none', 'upload'),
            'd': ('missing', 'intake'),
            'e': ('new', 'upload'),
          },
        );
        List<String> sorted(List<DocumentGroup> groups) => [
          for (final g in groups) '${g.key} ${[...g.documentIds]..sort()}',
        ];
        expect(sorted(groupDocuments(graph, GroupMode.status)), [
          'status:need [b]',
          'status:new [e]',
          'status:seen [a]',
          'status:missing [d]',
          'status:none [c, f]',
        ]);
        expect(sorted(groupDocuments(graph, GroupMode.source)), [
          'source:upload [c, e, f]',
          'source:email [a]',
          'source:intake [d]',
          'source:lawyer [b]',
        ]);
      },
    );

    test(
      'groups by the person a document names who is most common, skipping one named nearly everywhere',
      () {
        final client = entity('p0', 'Amira Khan');
        final hughes = entity('p1', 'Mr Hughes');
        final priya = entity('p2', 'Priya Shah');
        final graph = graphOf([
          node('a', 'A', entities: [client, hughes]),
          node('b', 'B', entities: [client, hughes, priya]),
          node('c', 'C', entities: [client, priya]),
          node('d', 'D', entities: [client]),
          node(
            'e',
            'E',
            entities: [entity('o1', 'Kestrel Lettings', 'ORGANIZATION')],
          ),
          node('f', 'F', entities: [client]),
          node('g', 'G', entities: [client]),
        ]);
        expect(
          [
            for (final g in groupDocuments(graph, GroupMode.person))
              '${(g.name as PersonName).name} ${[...g.documentIds]..sort()}',
          ],
          [
            'Amira Khan [d, f, g]',
            'Mr Hughes [a, b]',
            'Kestrel Lettings [e]',
            'Priya Shah [c]',
          ],
        );
        expect(
          groupDocuments(
            graphOf([node('x', 'X')]),
            GroupMode.person,
          ).single.name,
          isA<NoPersonName>(),
        );
      },
    );
  });

  group('group layout', () {
    double distance(GraphPoint a, GraphPoint b) =>
        math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
    const origin = GraphPoint(0, 0);

    test(
      'packs a group in a circle, no two closer than the spacing, the first in the middle',
      () {
        final disc = discPoints(19);
        expect(disc.points.first.x, 0);
        expect(disc.points.first.y, 0);
        for (final p in disc.points) {
          expect(distance(p, origin), lessThanOrEqualTo(disc.radius));
        }
        for (var i = 0; i < disc.points.length; i++) {
          for (var j = i + 1; j < disc.points.length; j++) {
            expect(
              distance(disc.points[i], disc.points[j]),
              greaterThan(spacing * 0.99),
            );
          }
        }
        // 19 is a full hexagon: two rings around the middle.
        expect(disc.radius, closeTo(2 * spacing + spacing / 2, 1e-5));
      },
    );

    test("gives every document its own place inside its group's circle", () {
      final groups = [
        (key: 'g1', documentIds: ['a', 'b', 'c', 'd', 'e']),
        (key: 'g2', documentIds: ['f', 'g']),
        (key: 'g3', documentIds: ['h']),
      ];
      final arranged = arrangeGroups(groups);
      expect(arranged.positions, hasLength(8));
      final cells = {
        for (final p in arranged.positions.values)
          '${p.x.toStringAsFixed(3)},${p.y.toStringAsFixed(3)}',
      };
      expect(cells, hasLength(8));
      for (final g in groups) {
        final box = arranged.boxes.firstWhere((b) => b.key == g.key);
        for (final id in g.documentIds) {
          expect(
            distance(arranged.positions[id]!, GraphPoint(box.x, box.y)),
            lessThanOrEqualTo(box.width / 2 + 1e-9),
          );
        }
      }
    });

    List<({String key, List<String> documentIds})> sized(
      String prefix,
      List<int> sizes,
    ) => [
      for (final (i, n) in sizes.indexed)
        (
          key: '$prefix$i',
          documentIds: [for (var j = 0; j < n; j++) '$prefix$i-$j'],
        ),
    ];

    test(
      'sets the circles side by side in order, left to right, without overlapping',
      () {
        for (final count in [2, 4, 9, 13]) {
          final boxes = arrangeGroups(
            sized('d', [for (var i = 0; i < count; i++) i == 1 ? 30 : i + 2]),
          ).boxes;
          expect(boxes.map((b) => b.key), [
            for (var i = 0; i < count; i++) 'd$i',
          ]);
          for (var i = 0; i < boxes.length; i++) {
            for (var j = i + 1; j < boxes.length; j++) {
              final a = boxes[i], b = boxes[j];
              final apart =
                  (a.x - b.x).abs() >=
                      a.width / 2 + b.width / 2 + spacing * 3 - 1e-6 ||
                  (a.y - b.y).abs() >=
                      a.height / 2 + b.height / 2 + spacing * 4 - 1e-6;
              expect(apart, isTrue);
              if ((a.y - b.y).abs() < (a.height + b.height) / 2) {
                expect(b.x, greaterThan(a.x));
              } else {
                expect(b.y, greaterThan(a.y)); // a lower row
              }
            }
          }
        }
      },
    );

    test('keeps a few groups on one row, centred on the origin', () {
      final boxes = arrangeGroups(sized('e', [7, 7, 7, 7])).boxes;
      expect({for (final b in boxes) b.y.toStringAsFixed(6)}, hasLength(1));
      expect(boxes[0].y, closeTo(0, 1e-6));
      expect(boxes[0].x + boxes[3].x, closeTo(0, 1e-6));
    });

    test(
      'wraps many groups onto rows that fill evenly, the first at the top',
      () {
        final boxes = arrangeGroups(sized('m', List.filled(13, 4))).boxes;
        final rows = {for (final b in boxes) b.y.toStringAsFixed(6)}.toList();
        expect(rows.length, greaterThan(1));
        final counts = [
          for (final y in rows)
            boxes.where((b) => b.y.toStringAsFixed(6) == y).length,
        ];
        expect(
          counts.reduce(math.max) - counts.reduce(math.min),
          lessThanOrEqualTo(1),
        );
        expect(
          double.parse(rows.first),
          boxes.map((b) => b.y).reduce(math.min),
        );
        expect(counts.first, counts.reduce(math.max));
        final left = boxes.map((b) => b.x - b.width / 2).reduce(math.min);
        final right = boxes.map((b) => b.x + b.width / 2).reduce(math.max);
        expect(left + right, closeTo(0, 1e-6));
        final top = boxes.map((b) => b.y - b.height / 2).reduce(math.min);
        final bottom = boxes.map((b) => b.y + b.height / 2).reduce(math.max);
        expect(right - left, greaterThan(bottom - top));
      },
    );

    test('places a single group at the origin', () {
      final box = arrangeGroups([
        (key: 'only', documentIds: ['a', 'b', 'c']),
      ]).boxes.single;
      expect((box.key, box.x, box.y), ('only', 0.0, 0.0));
    });

    group('spaced for a screen', () {
      RowRoom roomFor(
        List<String> keys,
        double width,
        double height, [
        double Function(int i)? label,
      ]) => RowRoom(
        width: width,
        height: height,
        labelWidths: {
          for (final (i, k) in keys.indexed)
            k: label?.call(i) ?? 100.0 + (i % 4) * 20,
        },
        labelHeight: 26,
        gap: 8,
        dotReach: 10,
      );

      // Each name over its group at the scale the frame fits the room: none touching another or a
      // circle.
      List<GroupBox> check(
        List<({String key, List<String> documentIds})> groups,
        RowRoom room,
      ) {
        final arranged = arrangeGroups(groups, room);
        final frame = arranged.frame!;
        final scale = math.min(
          room.width / frame.width,
          room.height / frame.height,
        );
        expect(frame.width * scale, lessThanOrEqualTo(room.width + 1e-6));
        expect(frame.height * scale, lessThanOrEqualTo(room.height + 1e-6));
        final circles = [
          for (final b in arranged.boxes)
            Rect(
              b.x * scale - b.width / 2 * scale - room.dotReach,
              b.y * scale - b.height / 2 * scale - room.dotReach,
              b.x * scale + b.width / 2 * scale + room.dotReach,
              b.y * scale + b.height / 2 * scale + room.dotReach,
            ),
        ];
        final names = [
          for (final (i, b) in arranged.boxes.indexed)
            Rect(
              b.x * scale - room.labelWidths[b.key]! / 2,
              circles[i].top - room.gap - room.labelHeight,
              b.x * scale + room.labelWidths[b.key]! / 2,
              circles[i].top - room.gap,
            ),
        ];
        for (var i = 0; i < names.length; i++) {
          expect(
            names[i].left,
            greaterThanOrEqualTo(-frame.width / 2 * scale - 1e-6),
          );
          expect(
            names[i].right,
            lessThanOrEqualTo(frame.width / 2 * scale + 1e-6),
          );
          expect(
            names[i].top,
            greaterThanOrEqualTo(-frame.height / 2 * scale - 1e-6),
          );
          for (var j = 0; j < names.length; j++) {
            if (j > i) expect(names[i].overlaps(names[j]), isFalse);
            expect(names[i].overlaps(circles[j]), isFalse);
          }
        }
        return arranged.boxes;
      }

      test('puts a few groups in one row when the stage is wide', () {
        final groups = sized('w', [6, 6, 10, 9, 8, 6]);
        final boxes = check(
          groups,
          roomFor([for (final g in groups) g.key], 1300, 400),
        );
        expect({for (final b in boxes) b.y.toStringAsFixed(6)}, hasLength(1));
        expect(boxes.map((b) => b.key), [for (final g in groups) g.key]);
      });

      test('wraps many groups onto rows so every name fits over its group', () {
        final groups = sized('y', [17, 2, 1, 3, 2, 2, 11, 3, 2, 1, 1, 1, 1]);
        final boxes = check(
          groups,
          roomFor(
            [for (final g in groups) g.key],
            1216,
            262,
            (i) => [170.0, 120.0, 125.0, 140.0][i % 4],
          ),
        );
        expect(
          {for (final b in boxes) b.y.toStringAsFixed(6)}.length,
          greaterThan(1),
        );
        expect(boxes.map((b) => b.key), [for (final g in groups) g.key]);
      });

      test(
        'keeps a gap between neighbouring dots on screen when the room allows it',
        () {
          final groups = sized('p', [18, 2, 1, 2, 3, 2, 13, 7, 1, 1, 1, 1]);
          final room = roomFor(
            [for (final g in groups) g.key],
            1216,
            460,
            (i) => [170.0, 120.0, 125.0, 140.0][i % 4],
          );
          check(groups, room);
          final arranged = arrangeGroups(groups, room);
          final frame = arranged.frame!;
          final scale = math.min(
            room.width / frame.width,
            room.height / frame.height,
          );
          for (final g in groups) {
            final points = [
              for (final id in g.documentIds) arranged.positions[id]!,
            ];
            for (var i = 0; i < points.length; i++) {
              for (var j = i + 1; j < points.length; j++) {
                expect(
                  distance(points[i], points[j]) * scale,
                  greaterThanOrEqualTo(dotPitch(room) - 1e-6),
                );
              }
            }
          }
        },
      );

      test(
        'spreads the dots less in a short room, so every name still fits',
        () {
          final groups = sized('q', [18, 2, 1, 2, 3, 2, 13, 7, 1, 1, 1, 1]);
          final keys = [for (final g in groups) g.key];
          double label(int i) => [170.0, 120.0, 125.0, 140.0][i % 4];
          final short = roomFor(keys, 1216, 262, label);
          check(groups, short);
          double pxBetween(RowRoom room) {
            final a = arrangeGroups(groups, room);
            return a.pitch! *
                math.min(
                  room.width / a.frame!.width,
                  room.height / a.frame!.height,
                );
          }

          expect(
            pxBetween(short),
            lessThan(pxBetween(roomFor(keys, 1216, 460, label))),
          );
        },
      );

      test("still spaces every group when the names can't all fit", () {
        final groups = sized('z', List.filled(12, 3));
        final arranged = arrangeGroups(
          groups,
          roomFor([for (final g in groups) g.key], 300, 120),
        );
        expect(arranged.boxes, hasLength(12));
        expect(arranged.frame, isNotNull);
      });
    });
  });
}

class Rect {
  const Rect(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;
  bool overlaps(Rect o) =>
      left < o.right - 1e-6 &&
      o.left < right - 1e-6 &&
      top < o.bottom - 1e-6 &&
      o.top < bottom - 1e-6;
}
