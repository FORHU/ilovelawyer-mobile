import 'graph_fixtures.dart';
import 'graph_page_fixtures.dart';

// Two made-up cases for checking the graph at a real size, so no client's files are ever used:
// a 25-document tenancy dispute where every kind of link shows, and the same dispute grown to
// 200 documents for speed. The same cases drive the widget tests and the on-device frame check.

/// The made-up tenancy dispute's first documents, each with its file type and group.
const _core = [
  ('Tenancy agreement v1.pdf', 'application/pdf', 'tenancy'),
  ('Tenancy agreement v2.pdf', 'application/pdf', 'tenancy'),
  ('Tenancy agreement v2 scan.pdf', 'application/pdf', 'tenancy'),
  ('Deposit receipt.jpg', 'image/jpeg', 'deposit'),
  ('Deposit protection certificate.pdf', 'application/pdf', 'deposit'),
  ('Check-in inventory.docx', _word, 'condition'),
  ('Check-out inventory.docx', _word, 'condition'),
  ('Letter before action.pdf', 'application/pdf', 'letters'),
  ('Reply from the landlord.pdf', 'application/pdf', 'letters'),
  ('Email: Boiler not working.eml', 'message/rfc822', 'repairs'),
  ('Email: Re: Boiler not working.eml', 'message/rfc822', 'repairs'),
  ('Email: Re: Re: Boiler not working.eml', 'message/rfc822', 'repairs'),
  ('Photo of damp, bedroom.jpg', 'image/jpeg', 'repairs'),
  ('Photo of damp, bathroom.jpg', 'image/jpeg', 'repairs'),
  ('Photo of damp, hallway.jpg', 'image/jpeg', 'repairs'),
];
const _word =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

/// The links that give every kind its own example: (from, to, kind, strength).
const _coreLinks = [
  (1, 0, 'VERSION_OF', 0.9),
  (2, 1, 'DUPLICATE', 0.95),
  (3, 4, 'SHARES_ENTITY', 0.7),
  (1, 3, 'SHARES_ENTITY', 0.6),
  (5, 6, 'SIMILAR_CONTENT', 0.8),
  (7, 1, 'REFERENCES', 0.7),
  (8, 7, 'REFERENCES', 0.75),
  (9, 10, 'SAME_THREAD', 0.9),
  (10, 11, 'SAME_THREAD', 0.9),
  (12, 13, 'SAME_EVENT', 0.8),
  (13, 14, 'SAME_EVENT', 0.8),
  (9, 12, 'SIMILAR_CONTENT', 0.5),
];

const _groups = {
  'tenancy': 'Tenancy agreement',
  'deposit': 'Deposit',
  'condition': 'Condition of the flat',
  'letters': 'Letters',
  'repairs': 'Repairs',
};

const _people = ['Maria Santos', 'Daniel Okafor', 'Harbour Lettings Ltd'];

/// The made-up case with [size] documents, at least the 15 the links above need.
FakeCase madeUpCase(int size) {
  assert(size >= _core.length);
  final docs = <(String, String, String)>[
    ..._core,
    for (var i = _core.length; i < size; i++) _extra(i),
  ];
  final links = <(int, int, String, double)>[
    ..._coreLinks,
    for (var i = _core.length; i < size; i++) ..._extraLinks(i, docs),
  ];
  final degree = List.filled(size, 0);
  for (final (a, b, _, _) in links) {
    degree[a]++;
    degree[b]++;
  }
  String id(int i) => 'd${i + 1}';
  final groupKeys = _groups.keys.toList();
  final fake = FakeCase()
    ..graph = graphJson(
      [
        for (var i = 0; i < size; i++)
          node(
            id(i),
            docs[i].$1,
            mimeType: docs[i].$2,
            community: docs[i].$3,
            degree: degree[i],
            pageRank: 0.1 + 0.8 * degree[i] / (size / 4 + degree[i]),
            pageCount: docs[i].$2 == 'application/pdf' ? 1 + i % 5 : 1,
            uploadedAt: DateTime.utc(2026, 10, 1 + i % 60).toIso8601String(),
            entities: [
              entity('p${i % _people.length}', _people[i % _people.length]),
            ],
          ),
      ],
      edges: [
        for (final (n, (a, b, kind, strength)) in links.indexed)
          edge('l${n + 1}', id(a), id(b), kind: kind, weight: strength),
      ],
      communities: [
        for (final (n, key) in groupKeys.indexed)
          {
            'id': key,
            'label': _groups[key],
            'size': docs.where((d) => d.$3 == key).length,
            'rank': n,
          },
      ],
    )
    ..documents = [
      for (var i = 0; i < size; i++)
        {
          'id': id(i),
          'name': docs[i].$1,
          'status': 'READY',
          'uploadedAt': '2026-12-01T09:00:00.000Z',
        },
    ];
  // Each document's connections, as the API answers: one entry per linked document.
  for (var i = 0; i < size; i++) {
    fake.connections[id(i)] = [
      for (final (n, (a, b, kind, strength)) in links.indexed)
        if (a == i || b == i)
          {
            'document': {
              'id': id(a == i ? b : a),
              'name': docs[a == i ? b : a].$1,
              'mimeType': docs[a == i ? b : a].$2,
            },
            'strength': strength,
            'links': [
              {
                'id': 'l${n + 1}',
                'kind': kind,
                'confidence': strength,
                'evidence': [
                  {
                    'documentId': id(a == i ? b : a),
                    'quote': 'Signed by ${_people[n % _people.length]}',
                    'entity': _people[n % _people.length],
                    'page': 1,
                  },
                ],
              },
            ],
          },
    ];
  }
  return fake;
}

/// A document past the first 15: more photos, emails, notes and receipts, in turn.
(String, String, String) _extra(int i) => switch (i % 4) {
  0 => ('Photo of damage $i.jpg', 'image/jpeg', 'repairs'),
  1 => ('Email: Rent query $i.eml', 'message/rfc822', 'letters'),
  2 => ('Visit note $i.docx', _word, 'condition'),
  _ => ('Rent receipt $i.pdf', 'application/pdf', 'deposit'),
};

/// Two links for a document past the first 15: one to a document in its own group and one to a
/// core document, so the graph stays one piece and the big case looks like a real one.
List<(int, int, String, double)> _extraLinks(
  int i,
  List<(String, String, String)> docs,
) {
  final group = docs[i].$3;
  var same = i - 4;
  while (same >= 0 && docs[same].$3 != group) {
    same--;
  }
  final kind = switch (group) {
    'repairs' => 'SAME_EVENT',
    'letters' => 'SAME_THREAD',
    'condition' => 'SIMILAR_CONTENT',
    _ => 'SHARES_ENTITY',
  };
  return [
    if (same >= 0) (i, same, kind, 0.4 + (i % 5) / 10),
    (i, i % _core.length, 'SHARES_ENTITY', 0.3 + (i % 3) / 10),
  ];
}
