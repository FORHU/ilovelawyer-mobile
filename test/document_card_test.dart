import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_card.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';
import 'package:ilovelawyer_mobile/features/graph/card_cluster.dart';
import 'package:ilovelawyer_mobile/features/graph/thumb_cache.dart';

/// Previews kept in memory, as the phone's cache folder would keep them.
class MemoryStore implements ThumbStore {
  final kept = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => kept[key];
  @override
  Future<void> write(String key, Uint8List bytes) async => kept[key] = bytes;
}

/// A made-up picture file, [width] by [height], as PNG bytes.
Future<Uint8List> png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Uint8List docx(List<String> lines) {
  const w =
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';
  final body = lines
      .map((l) => '<w:p><w:r><w:t xml:space="preserve">$l</w:t></w:r></w:p>')
      .join();
  final archive = Archive()
    ..add(
      ArchiveFile.string(
        'word/document.xml',
        '<?xml version="1.0" encoding="UTF-8"?><w:document $w><w:body>$body</w:body></w:document>',
      ),
    );
  return ZipEncoder().encodeBytes(archive);
}

const preview = Size(520, 400);

void main() {
  group('coverRect', () {
    test('keeps a tall screenshot from its top', () {
      final at = coverRect(const Size(1080, 2340), preview);
      expect(at.top, 0);
      expect(at.width, closeTo(520, 1e-9));
      expect(at.height, greaterThan(400));
      expect(at.left, closeTo(0, 1e-9));
    });

    test('crops a wide photo from its middle', () {
      final at = coverRect(const Size(4000, 2000), preview);
      expect(at.height, closeTo(400, 1e-9));
      expect(at.width, closeTo(800, 1e-9));
      expect(at.left, closeTo(-140, 1e-9));
      expect(at.top, closeTo(0, 1e-9));
    });

    test('centres a landscape photo a little taller than the preview', () {
      final at = coverRect(const Size(1200, 1000), preview);
      expect(at.width, closeTo(520, 1e-9));
      expect(at.top, closeTo((400 - at.height) / 2, 1e-9));
      expect(at.top, lessThan(0));
    });

    test('always fills the preview', () {
      for (final source in const [
        Size(300, 300),
        Size(50, 900),
        Size(900, 50),
      ]) {
        final at = coverRect(source, preview);
        expect(at.left, lessThanOrEqualTo(0));
        expect(at.top, lessThanOrEqualTo(0));
        expect(at.right, greaterThanOrEqualTo(520 - 1e-9));
        expect(at.bottom, greaterThanOrEqualTo(400 - 1e-9));
      }
    });
  });

  test('pictures, text and Word files get a preview; the rest their icon', () {
    expect(thumbSourceOf('image/jpeg', 'Chat.jpg'), ThumbSource.picture);
    expect(thumbSourceOf(null, 'Screenshot.PNG'), ThumbSource.picture);
    expect(thumbSourceOf('text/plain', 'Notes.txt'), ThumbSource.text);
    expect(thumbSourceOf(null, 'Letter.docx'), ThumbSource.word);
    expect(thumbSourceOf(null, 'Old letter.doc'), ThumbSource.none);
    expect(thumbSourceOf('application/pdf', 'Lease.pdf'), ThumbSource.none);
    expect(thumbSourceOf(null, 'Rent.xlsx'), ThumbSource.none);
  });

  test("a Word file's preview is its opening lines", () {
    expect(
      wordOpening(docx(['Tenancy agreement', '', 'Between Maria and Sam'])),
      'Tenancy agreement\nBetween Maria and Sam',
    );
    final long = wordOpening(
      docx([for (var i = 0; i < 200; i++) 'Line $i of the lease']),
    );
    expect(long.length, thumbTextChars);
  });

  test('cards show from 150% zoom', () {
    expect(cardsShown(1.49), isFalse);
    expect(cardsShown(1.5), isTrue);
    expect(cardsShown(3), isTrue);
  });

  test('the picked card sits just above its dot', () {
    final rect = pickedCardRect(const Offset(200, 300), 6);
    expect(rect.size, cardSize);
    expect(rect.center.dx, 200);
    expect(rect.bottom, 300 - 6 - 8);
  });

  group('layoutCards', () {
    const positions = {
      'a': Offset(0, 0),
      'b': Offset(0.01, 0),
      'c': Offset(5, 5),
      'missing:m1': Offset(1, 1),
    };

    test('a card is cardSize on screen at 150% zoom', () {
      final layout = layoutCards(
        positions: positions,
        files: {'a'},
        fitScale: 20,
      );
      expect(layout.card.width * 20 * cardZoom, closeTo(cardSize.width, 1e-9));
      expect(
        layout.card.height * 20 * cardZoom,
        closeTo(cardSize.height, 1e-9),
      );
    });

    test(
      'ungrouped, each card sits on its dot, and cards that would overlap move apart',
      () {
        final layout = layoutCards(
          positions: positions,
          files: {'a', 'b', 'c'},
          fitScale: 200,
        );
        expect(layout.at.keys, unorderedEquals(['a', 'b', 'c']));
        expect(layout.at['c'], const Offset(5, 5));
        final a = layout.at['a']!, b = layout.at['b']!;
        expect((a.dx - b.dx).abs(), greaterThanOrEqualTo(layout.card.width));
        expect(layout.boxes, isEmpty);
      },
    );

    test(
      'grouped, the biggest document leads its cluster; items with no file stay dots',
      () {
        final layout = layoutCards(
          positions: positions,
          files: {'a', 'b', 'c'},
          fitScale: 20,
          groups: const [
            CardGroup('g', ['a', 'b', 'c', 'missing:m1'], Offset(10, 10)),
          ],
          sizeOf: (id) => id == 'c' ? 9 : 1,
        );
        expect(layout.at.keys, unorderedEquals(['a', 'b', 'c']));
        // The hero sits in the middle column, the others lowered beside it.
        expect(layout.at['c']!.dx, closeTo(10, 1e-9));
        expect(layout.at['a']!.dy, greaterThan(layout.at['c']!.dy));
        expect(layout.boxes.keys, ['g']);
        expect(layout.boxes['g']!.center.dx, closeTo(10, 1e-9));
      },
    );
  });

  group('ThumbCache', () {
    late MemoryStore store;
    late List<String> fetched;
    late Map<String, FutureOr<Uint8List> Function()> files;

    ThumbCache cache({int atOnce = thumbsAtOnce}) => ThumbCache(
      caseId: 'c1',
      fetch: (id) async {
        fetched.add(id);
        return files[id]!();
      },
      store: store,
      atOnce: atOnce,
      readInBackground: false,
    );

    setUp(() {
      store = MemoryStore();
      fetched = [];
      files = {};
    });

    test("a text file's preview is its opening, kept on the phone", () async {
      files['t'] = () => Uint8List.fromList(
        utf8.encode('Dear landlord,\nthe boiler is broken.'),
      );
      final thumbs = cache();
      var heard = 0;
      thumbs.addListener(() => heard++);
      thumbs.want('t', 'text/plain', 'Letter.txt');
      expect(thumbs.thumbOf('t'), isNull);
      await pumpEventQueue();
      expect(
        (thumbs.thumbOf('t')! as TextThumb).text,
        'Dear landlord,\nthe boiler is broken.',
      );
      expect(heard, 1);
      expect(store.kept.keys, ['c1/t']);

      // Next visit: from the phone, with no download.
      final again = cache();
      again.want('t', 'text/plain', 'Letter.txt');
      await pumpEventQueue();
      expect(
        (again.thumbOf('t')! as TextThumb).text,
        startsWith('Dear landlord'),
      );
      expect(fetched, ['t']);
      thumbs.dispose();
      again.dispose();
    });

    test('a long text file is cut to the opening', () async {
      files['t'] = () => Uint8List.fromList(utf8.encode('x' * 5000));
      final thumbs = cache();
      thumbs.want('t', null, 'Notes.txt');
      await pumpEventQueue();
      expect(
        (thumbs.thumbOf('t')! as TextThumb).text,
        hasLength(thumbTextChars),
      );
      thumbs.dispose();
    });

    test('a Word file shows its opening lines', () async {
      files['w'] = () =>
          docx(['Witness statement', 'I saw the leak on Monday.']);
      final thumbs = cache();
      thumbs.want('w', null, 'Statement.docx');
      await pumpEventQueue();
      expect(
        (thumbs.thumbOf('w')! as TextThumb).text,
        'Witness statement\nI saw the leak on Monday.',
      );
      thumbs.dispose();
    });

    test('a PDF shows its icon, with no download', () async {
      final thumbs = cache();
      thumbs.want('p', 'application/pdf', 'Lease.pdf');
      expect(thumbs.thumbOf('p'), isA<NoThumb>());
      await pumpEventQueue();
      expect(fetched, isEmpty);
      thumbs.dispose();
    });

    test(
      'a file that fails to load shows its icon, and is asked for once',
      () async {
        files['t'] = () => throw StateError('offline');
        final thumbs = cache();
        thumbs.want('t', null, 'Notes.txt');
        await pumpEventQueue();
        expect(thumbs.thumbOf('t'), isA<NoThumb>());
        thumbs.want('t', null, 'Notes.txt');
        await pumpEventQueue();
        expect(fetched, ['t']);
        expect(store.kept, isEmpty);
        thumbs.dispose();
      },
    );

    test('only a few files are fetched at once', () async {
      final gates = <String, Completer<Uint8List>>{};
      for (var i = 0; i < 6; i++) {
        final c = Completer<Uint8List>();
        gates['t$i'] = c;
        files['t$i'] = () => c.future;
      }
      final thumbs = cache(atOnce: 2);
      for (var i = 0; i < 6; i++) {
        thumbs.want('t$i', null, 'Note $i.txt');
      }
      await pumpEventQueue();
      expect(fetched, ['t0', 't1']);
      gates['t0']!.complete(Uint8List.fromList(utf8.encode('zero')));
      await pumpEventQueue();
      expect(fetched, ['t0', 't1', 't2']);
      for (final c in gates.values) {
        if (!c.isCompleted) c.complete(Uint8List.fromList(utf8.encode('more')));
      }
      await pumpEventQueue();
      expect(fetched, hasLength(6));
      thumbs.dispose();
    });

    testWidgets(
      'a picture is shrunk to the preview size and kept as a picture',
      (tester) async {
        await tester.runAsync(() async {
          final bytes = await png(1080, 2340);
          files['s'] = () => bytes;
          final thumbs = cache();
          thumbs.want('s', 'image/png', 'Chat screenshot.png');
          for (var i = 0; i < 50 && thumbs.thumbOf('s') == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          final image = (thumbs.thumbOf('s')! as PictureThumb).image;
          expect(image.width, thumbSize.width);
          expect(image.height, thumbSize.height);
          expect(store.kept['c1/s']!.first, 1);

          final again = cache();
          again.want('s', 'image/png', 'Chat screenshot.png');
          for (var i = 0; i < 50 && again.thumbOf('s') == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          expect(
            (again.thumbOf('s')! as PictureThumb).image.width,
            thumbSize.width,
          );
          expect(fetched, ['s']);
          thumbs.dispose();
          again.dispose();
        });
      },
    );
  });
}
