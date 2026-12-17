import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import '../documents/office_preview.dart';
import 'graph_labels.dart';

// Small previews of a case's files for the graph's cards (the web's graph-thumbs.ts). Every
// preview is one small picture the size of a card's preview area, so many cards on screen stay
// cheap:
//  - an image, shrunk and cropped to fill it (a tall screenshot kept from its top)
//  - a Word file, its opening lines
//  - a text file, its opening lines
// Anything else (a PDF, a spreadsheet, audio, video) shows its icon: the app has no PDF renderer
// yet. Each preview is made once, a few at a time, and kept on the phone, so a later visit shows
// it without downloading the file again.

/// The preview picture's size: a card's preview area at twice the pixels, for sharp screens.
const thumbSize = Size(300, 224);

/// How much of a text or Word file's opening a card shows.
const thumbTextChars = 1200;

/// How many files are fetched at once.
const thumbsAtOnce = 3;

/// A file's preview.
sealed class CardThumb {
  const CardThumb();
}

class PictureThumb extends CardThumb {
  const PictureThumb(this.image);
  final ui.Image image;
}

class TextThumb extends CardThumb {
  const TextThumb(this.text);
  final String text;
}

/// No preview: the card shows the file's icon.
class NoThumb extends CardThumb {
  const NoThumb();
}

enum ThumbSource { picture, text, word, none }

ThumbSource thumbSourceOf(String? mimeType, String name) =>
    switch (documentType(mimeType, name)) {
      DocumentType.image => ThumbSource.picture,
      DocumentType.text => ThumbSource.text,
      DocumentType.word =>
        name.toLowerCase().endsWith('.doc')
            ? ThumbSource.none
            : ThumbSource.word,
      _ => ThumbSource.none,
    };

/// Where a picture of [source]'s size is drawn so it fills [preview], cropped: a wide one (a photo
/// of a room) from its middle, a tall one (a phone screenshot of messages) from its top, where its
/// header and first message are.
Rect coverRect(Size source, Size preview) {
  final scale = [
    preview.width / source.width,
    preview.height / source.height,
  ].reduce((a, b) => a > b ? a : b);
  final width = source.width * scale, height = source.height * scale;
  final tall = source.height > source.width;
  return Rect.fromLTWH(
    (preview.width - width) / 2,
    tall ? 0 : (preview.height - height) / 2,
    width,
    height,
  );
}

/// Shrinks a picture file to fill [thumbSize], cropped as [coverRect] says.
Future<ui.Image> shrinkPicture(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  try {
    final at = coverRect(
      Size(descriptor.width.toDouble(), descriptor.height.toDouble()),
      thumbSize,
    );
    final codec = await descriptor.instantiateCodec(
      targetWidth: at.width.ceil(),
      targetHeight: at.height.ceil(),
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImage(
      frame.image,
      at.topLeft,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      thumbSize.width.toInt(),
      thumbSize.height.toInt(),
    );
    picture.dispose();
    frame.image.dispose();
    return image;
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

String _blockText(WordBlock block) => switch (block) {
  WordParagraph(:final runs) => runs.map((r) => r.text).join(),
  WordTable(:final rows) =>
    rows
        .map(
          (row) => row.map((cell) => cell.map(_blockText).join(' ')).join('  '),
        )
        .join('\n'),
};

/// A Word file's opening lines.
String wordOpening(Uint8List bytes) {
  final text = StringBuffer();
  for (final block in parseDocx(bytes).blocks) {
    final line = _blockText(block).trim();
    if (line.isEmpty) continue;
    if (text.isNotEmpty) text.write('\n');
    text.write(line);
    if (text.length >= thumbTextChars) break;
  }
  final all = text.toString();
  return all.length > thumbTextChars ? all.substring(0, thumbTextChars) : all;
}

/// Where previews are kept between visits.
abstract class ThumbStore {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List bytes);
}

/// Previews kept in the phone's cache folder, which the phone may clear when it needs room.
class FileThumbStore implements ThumbStore {
  FileThumbStore([Future<Directory> Function()? folder])
    : _folder = folder ?? getTemporaryDirectory;
  final Future<Directory> Function() _folder;

  /// Bump to drop every stored preview, e.g. when the way they're drawn changes.
  static const _name = 'graph-thumbs-v1';

  Future<File> _file(String key) async {
    final dir = Directory('${(await _folder()).path}/$_name');
    return File('${dir.path}/${base64Url.encode(utf8.encode(key))}');
  }

  @override
  Future<Uint8List?> read(String key) async {
    try {
      final file = await _file(key);
      return await file.exists() ? await file.readAsBytes() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    try {
      final file = await _file(key);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // Storage full or blocked: the preview is still shown for this visit.
    }
  }
}

const _textMark = 0, _pictureMark = 1;

/// One case's previews: asked for by the cards on screen, made a few at a time, kept for the visit
/// and on the phone. Listeners hear when a preview is ready.
class ThumbCache extends ChangeNotifier {
  ThumbCache({
    required this.caseId,
    required this.fetch,
    ThumbStore? store,
    this.atOnce = thumbsAtOnce,
    this.readInBackground = !kIsWeb,
  }) : store = store ?? FileThumbStore();

  final String caseId;

  /// A file's bytes by its document id.
  final Future<Uint8List> Function(String documentId) fetch;
  final ThumbStore store;
  final int atOnce;

  /// Word files are read on a background isolate; tests read them in place.
  final bool readInBackground;

  final _thumbs = <String, CardThumb>{};
  final _asked = <String>{};
  final _queue = <(String, String?, String)>[];
  var _running = 0;
  var _disposed = false;

  /// The file's preview, or null while it's made (or before any card asked for it).
  CardThumb? thumbOf(String documentId) => _thumbs[documentId];

  /// Asks for a file's preview; it's made once, and a failure shows the file's icon for the rest
  /// of the visit. Safe to call while painting: nothing is heard until later.
  void want(String documentId, String? mimeType, String name) {
    if (!_asked.add(documentId)) return;
    if (thumbSourceOf(mimeType, name) == ThumbSource.none) {
      _thumbs[documentId] = const NoThumb();
      return;
    }
    _queue.add((documentId, mimeType, name));
    scheduleMicrotask(_next);
  }

  String _key(String documentId) => '$caseId/$documentId';

  void _next() {
    while (!_disposed && _running < atOnce && _queue.isNotEmpty) {
      final (id, mime, name) = _queue.removeAt(0);
      _running++;
      unawaited(
        _make(id, thumbSourceOf(mime, name)).then(
          (thumb) => _done(id, thumb),
          onError: (Object _) => _done(id, const NoThumb()),
        ),
      );
    }
  }

  void _done(String id, CardThumb thumb) {
    _running--;
    if (_disposed) {
      if (thumb is PictureThumb) thumb.image.dispose();
      return;
    }
    _thumbs[id] = thumb;
    notifyListeners();
    _next();
  }

  Future<CardThumb> _make(String id, ThumbSource source) async {
    final stored = await store.read(_key(id));
    if (stored != null && stored.isNotEmpty) {
      final body = Uint8List.sublistView(stored, 1);
      if (stored.first == _textMark) {
        return TextThumb(utf8.decode(body, allowMalformed: true));
      }
      final codec = await ui.instantiateImageCodec(body);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return PictureThumb(frame.image);
    }
    final bytes = await fetch(id);
    switch (source) {
      case ThumbSource.picture:
        final image = await shrinkPicture(bytes);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png != null) {
          unawaited(
            store.write(
              _key(id),
              Uint8List.fromList([_pictureMark, ...png.buffer.asUint8List()]),
            ),
          );
        }
        return PictureThumb(image);
      case ThumbSource.text || ThumbSource.word:
        final text = source == ThumbSource.text
            ? utf8.decode(
                bytes.length > thumbTextChars * 4
                    ? bytes.sublist(0, thumbTextChars * 4)
                    : bytes,
                allowMalformed: true,
              )
            : readInBackground
            ? await compute(wordOpening, bytes)
            : wordOpening(bytes);
        final opening = text.length > thumbTextChars
            ? text.substring(0, thumbTextChars)
            : text;
        unawaited(
          store.write(
            _key(id),
            Uint8List.fromList([_textMark, ...utf8.encode(opening)]),
          ),
        );
        return TextThumb(opening);
      case ThumbSource.none:
        return const NoThumb();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in _thumbs.values) {
      if (t is PictureThumb) t.image.dispose();
    }
    _thumbs.clear();
    super.dispose();
  }
}
