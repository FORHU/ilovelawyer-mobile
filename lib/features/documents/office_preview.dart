import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../../design_system/theme.dart';
import '../cases/client_shell.dart';

// Word (.docx) and Excel (.xlsx, .xlsm) shown in the app, as the client web app does with
// docx-preview and xlsx-preview. Both are zipped XML: this reads the text, headings, lists, tables
// and pictures of a document, and the cell values of each sheet. Layout, fonts and colours aren't
// kept: it's for reading what's there. Legacy .doc and .xls still open in another app.

enum OfficeKind { word, excel }

OfficeKind? officeKindOf(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'docx' => OfficeKind.word,
    'xlsx' || 'xlsm' => OfficeKind.excel,
    _ => null,
  };
}

/// The file isn't a document this can read (damaged, encrypted, or too big once unzipped).
class OfficePreviewException implements Exception {
  const OfficePreviewException(this.reason);
  final String reason;
  @override
  String toString() => 'OfficePreviewException: $reason';
}

/// No part of a file is unzipped past this, so a small zip can't expand into gigabytes.
const _partLimit = 40 * 1024 * 1024;

/// An in-memory sink that stops at [limit] bytes. The sizes a zip states for a part (central
/// directory, local header, data descriptor) are the file's own claims, so the limit is held on
/// the bytes actually unzipped, not on [ArchiveFile.size].
class _CappedOutput extends OutputMemoryStream {
  _CappedOutput(this.limit) : super(size: 64 * 1024);
  final int limit;
  bool exceeded = false;

  void _room(int count) {
    if (length + count > limit) {
      exceeded = true;
      throw const OfficePreviewException('part too large');
    }
  }

  @override
  void reserve(int total) => super.reserve(total < limit ? total : limit);

  @override
  void writeByte(int value) {
    _room(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _room(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _room(stream.length);
    super.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _room(count);
    super.writeBackReference(distance, count);
  }
}

/// The part's bytes, or null when it unzips past [_partLimit].
Uint8List? _read(ArchiveFile file) {
  if (file.size > _partLimit) return null;
  final out = _CappedOutput(_partLimit);
  try {
    file.writeContent(out);
  } catch (_) {
    if (!out.exceeded) rethrow;
  }
  // Checked here too: a decoder may catch the throw above and just stop.
  return out.exceeded ? null : out.getBytes();
}

Archive _unzip(Uint8List bytes) {
  try {
    return ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const OfficePreviewException('not a zip');
  }
}

XmlDocument? _xml(Archive zip, String path) {
  final file = zip.findFile(path);
  if (file == null) return null;
  final bytes = _read(file);
  if (bytes == null) throw const OfficePreviewException('part too large');
  try {
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  } catch (_) {
    throw OfficePreviewException('bad xml in $path');
  }
}

Uint8List? _bytes(Archive zip, String path) {
  final file = zip.findFile(path);
  return file == null ? null : _read(file);
}

String? _attr(XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

Iterable<XmlElement> _kids(XmlElement e, [String? local]) =>
    e.childElements.where((c) => local == null || c.name.local == local);

XmlElement? _kid(XmlElement e, String local) => _kids(e, local).firstOrNull;

/// The part a relationship points at, from the folder of the part that names it.
String _resolve(String base, String target) {
  if (target.startsWith('/')) return target.substring(1);
  final parts = base.split('/')..removeLast();
  for (final step in target.split('/')) {
    if (step == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (step != '.' && step.isNotEmpty) {
      parts.add(step);
    }
  }
  return parts.join('/');
}

Map<String, String> _relationships(Archive zip, String part) {
  final slash = part.lastIndexOf('/');
  final rels =
      '${part.substring(0, slash + 1)}_rels/${part.substring(slash + 1)}.rels';
  final doc = _xml(zip, rels);
  if (doc == null) return const {};
  return {
    for (final r in doc.rootElement.childElements)
      if (_attr(r, 'Id') case final id?)
        if (_attr(r, 'Target') case final target?)
          id: _attr(r, 'TargetMode') == 'External'
              ? target
              : _resolve(part, target),
  };
}

// ---------------------------------------------------------------------------------------------
// Word

class WordRun {
  const WordRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.image,
  });
  final String text;
  final bool bold, italic, underline, strike;

  /// A picture in the text, in place of [text].
  final Uint8List? image;
}

sealed class WordBlock {
  const WordBlock();
}

class WordParagraph extends WordBlock {
  const WordParagraph(
    this.runs, {
    this.heading = 0,
    this.marker,
    this.level = 0,
    this.align = TextAlign.start,
  });
  final List<WordRun> runs;

  /// 1 (title / heading 1) to 6; 0 for body text.
  final int heading;

  /// A list item's bullet or number ("•", "3.", "b.").
  final String? marker;
  final int level;
  final TextAlign align;
  String get text => runs.map((r) => r.text).join();
}

class WordTable extends WordBlock {
  const WordTable(this.rows);

  /// Rows of cells, each cell its own blocks.
  final List<List<List<WordBlock>>> rows;
}

class WordDocument {
  const WordDocument(this.blocks);
  final List<WordBlock> blocks;
}

bool _on(XmlElement? toggle) {
  if (toggle == null) return false;
  final v = _attr(toggle, 'val');
  return v == null || !const {'0', 'false', 'off', 'none'}.contains(v);
}

String _roman(int n) {
  const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const symbols = [
    'm',
    'cm',
    'd',
    'cd',
    'c',
    'xc',
    'l',
    'xl',
    'x',
    'ix',
    'v',
    'iv',
    'i',
  ];
  final out = StringBuffer();
  for (var i = 0; i < values.length; i++) {
    while (n >= values[i]) {
      out.write(symbols[i]);
      n -= values[i];
    }
  }
  return out.toString();
}

String _letters(int n) {
  var out = '';
  while (n > 0) {
    n--;
    out = String.fromCharCode(97 + n % 26) + out;
    n ~/= 26;
  }
  return out;
}

class _WordReader {
  _WordReader(this.zip) {
    rels = _relationships(zip, 'word/document.xml');
    final styles = _xml(zip, 'word/styles.xml');
    for (final s in styles?.rootElement.childElements ?? <XmlElement>[]) {
      if (s.name.local != 'style') continue;
      final id = _attr(s, 'styleId');
      final name = _kid(s, 'name');
      if (id != null && name != null) {
        styleNames[id] = (_attr(name, 'val') ?? '').toLowerCase();
      }
    }
    final numbering = _xml(zip, 'word/numbering.xml')?.rootElement;
    if (numbering != null) {
      final abstract = <String, Map<int, String>>{};
      for (final a in _kids(numbering, 'abstractNum')) {
        abstract[_attr(a, 'abstractNumId') ?? ''] = {
          for (final l in _kids(a, 'lvl'))
            int.tryParse(_attr(l, 'ilvl') ?? '') ?? 0:
                _attr(_kid(l, 'numFmt') ?? l, 'val') ?? 'decimal',
        };
      }
      for (final n in _kids(numbering, 'num')) {
        final id = _attr(n, 'numId');
        final ref = _kid(n, 'abstractNumId');
        if (id != null && ref != null) {
          formats[id] = abstract[_attr(ref, 'val')] ?? const {};
        }
      }
    }
  }
  final Archive zip;
  late final Map<String, String> rels;
  final styleNames = <String, String>{};
  final formats = <String, Map<int, String>>{};
  final counters = <String, List<int>>{};

  List<WordBlock> blocks(XmlElement parent) => [
    for (final e in parent.childElements)
      ...switch (e.name.local) {
        'p' => [paragraph(e)],
        'tbl' => [table(e)],
        'sdt' => blocks(_kid(e, 'sdtContent') ?? e),
        'customXml' || 'ins' => blocks(e),
        _ => const <WordBlock>[],
      },
  ];

  WordTable table(XmlElement e) => WordTable([
    for (final row in _kids(e, 'tr'))
      [for (final cell in _kids(row, 'tc')) blocks(cell)],
  ]);

  String? marker(XmlElement numPr, int level) {
    final id = _attr(_kid(numPr, 'numId') ?? numPr, 'val');
    if (id == null || id == '0') return null;
    final format = formats[id]?[level] ?? 'bullet';
    if (format == 'bullet' || format == 'none') {
      return format == 'none' ? null : '•';
    }
    final count = counters.putIfAbsent(id, () => List.filled(9, 0));
    final at = level.clamp(0, 8);
    count[at]++;
    for (var i = at + 1; i < count.length; i++) {
      count[i] = 0;
    }
    final n = count[at];
    return switch (format) {
      'lowerLetter' => '${_letters(n)}.',
      'upperLetter' => '${_letters(n).toUpperCase()}.',
      'lowerRoman' => '${_roman(n)}.',
      'upperRoman' => '${_roman(n).toUpperCase()}.',
      _ => '$n.',
    };
  }

  WordParagraph paragraph(XmlElement p) {
    final props = _kid(p, 'pPr');
    final style = props == null ? null : _kid(props, 'pStyle');
    final styleName = style == null
        ? ''
        : styleNames[_attr(style, 'val')] ?? (_attr(style, 'val') ?? '');
    final lower = styleName.toLowerCase().replaceAll(' ', '');
    var heading = 0;
    if (lower == 'title') {
      heading = 1;
    } else if (lower == 'subtitle') {
      heading = 3;
    } else if (RegExp(r'^heading(\d)$').firstMatch(lower) case final m?) {
      heading = int.parse(m.group(1)!).clamp(1, 6);
    }
    final numPr = props == null ? null : _kid(props, 'numPr');
    final level = numPr == null
        ? 0
        : int.tryParse(_attr(_kid(numPr, 'ilvl') ?? numPr, 'val') ?? '') ?? 0;
    final jc = props == null ? null : _kid(props, 'jc');
    final align = switch (jc == null ? null : _attr(jc, 'val')) {
      'center' => TextAlign.center,
      'right' || 'end' => TextAlign.end,
      'both' || 'distribute' => TextAlign.justify,
      _ => TextAlign.start,
    };
    return WordParagraph(
      runs(p),
      heading: heading,
      marker: numPr == null ? null : marker(numPr, level),
      level: level,
      align: align,
    );
  }

  List<WordRun> runs(XmlElement parent) => [
    for (final e in parent.childElements)
      ...switch (e.name.local) {
        'r' => run(e),
        'hyperlink' ||
        'ins' ||
        'smartTag' ||
        'fldSimple' ||
        'customXml' ||
        'sdtContent' => runs(e),
        'sdt' => runs(_kid(e, 'sdtContent') ?? e),
        _ => const <WordRun>[],
      },
  ];

  List<WordRun> run(XmlElement r) {
    final props = _kid(r, 'rPr');
    final bold = _on(props == null ? null : _kid(props, 'b'));
    final italic = _on(props == null ? null : _kid(props, 'i'));
    final underline = _on(props == null ? null : _kid(props, 'u'));
    final strike = _on(props == null ? null : _kid(props, 'strike'));
    WordRun text(String t) => WordRun(
      t,
      bold: bold,
      italic: italic,
      underline: underline,
      strike: strike,
    );
    final out = <WordRun>[];
    final buffer = StringBuffer();
    void flush() {
      if (buffer.isNotEmpty) {
        out.add(text(buffer.toString()));
        buffer.clear();
      }
    }

    for (final e in r.childElements) {
      switch (e.name.local) {
        case 't':
          buffer.write(e.innerText);
        case 'tab':
          buffer.write('\t');
        case 'br' || 'cr':
          buffer.write('\n');
        case 'noBreakHyphen':
          buffer.write('-');
        case 'drawing' || 'pict':
          for (final blip in e.descendantElements.where(
            (d) => d.name.local == 'blip' || d.name.local == 'imagedata',
          )) {
            final id = _attr(blip, 'embed') ?? _attr(blip, 'id');
            final path = id == null ? null : rels[id];
            final image = path == null ? null : _bytes(zip, path);
            if (image != null) {
              flush();
              out.add(WordRun('', image: image));
            }
          }
      }
    }
    flush();
    return out;
  }
}

/// Reads a .docx. Throws [OfficePreviewException] when it isn't one.
WordDocument parseDocx(Uint8List bytes) {
  final zip = _unzip(bytes);
  final document = _xml(zip, 'word/document.xml');
  if (document == null) {
    throw const OfficePreviewException('no word/document.xml');
  }
  final body = document.rootElement.childElements
      .where((e) => e.name.local == 'body')
      .firstOrNull;
  if (body == null) return const WordDocument([]);
  return WordDocument(_WordReader(zip).blocks(body));
}

// ---------------------------------------------------------------------------------------------
// Excel

class SheetGrid {
  const SheetGrid(this.name, this.rows, {this.truncated = false});
  final String name;

  /// Cell text, row by row from A1; every row as wide as the widest.
  final List<List<String>> rows;

  /// Rows or columns past what's shown were left out.
  final bool truncated;
  int get columns => rows.isEmpty ? 0 : rows.first.length;
}

class Workbook {
  const Workbook(this.sheets);
  final List<SheetGrid> sheets;
}

const maxSheetRows = 2000, maxSheetColumns = 60;

/// "AB12" → 27 (0-based column), or null.
int? _column(String ref) {
  var n = 0, any = false;
  for (final c in ref.toUpperCase().codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
    any = true;
  }
  return any ? n - 1 : null;
}

String columnName(int index) {
  var n = index + 1, out = '';
  while (n > 0) {
    n--;
    out = String.fromCharCode(65 + n % 26) + out;
    n ~/= 26;
  }
  return out;
}

bool _dateFormat(int id, String? code) {
  if ((id >= 14 && id <= 22) || (id >= 45 && id <= 47)) return true;
  if (code == null) return false;
  final bare = code
      .replaceAll(RegExp(r'"[^"]*"'), '')
      .replaceAll(RegExp(r'\[[^\]]*\]'), '')
      .replaceAll(RegExp(r'\\.'), '')
      .toLowerCase();
  return RegExp('[dmyhs]').hasMatch(bare) && !bare.contains('general');
}

String _two(int n) => n.toString().padLeft(2, '0');

String _number(String raw) {
  final value = double.tryParse(raw);
  if (value == null) return raw;
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  var text = value.toStringAsPrecision(12);
  if (text.contains('e')) return text;
  if (text.contains('.')) {
    text = text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}

String _date(String raw, {required bool date1904, required bool time}) {
  final serial = double.tryParse(raw);
  if (serial == null) return raw;
  final base = date1904 ? DateTime.utc(1904) : DateTime.utc(1899, 12, 30);
  final d = base.add(Duration(milliseconds: (serial * 86400000).round()));
  final day = '${d.year}-${_two(d.month)}-${_two(d.day)}';
  final hasTime = d.hour != 0 || d.minute != 0 || d.second != 0;
  if (serial < 1) return '${_two(d.hour)}:${_two(d.minute)}';
  return time && hasTime ? '$day ${_two(d.hour)}:${_two(d.minute)}' : day;
}

String _richText(XmlElement e) => e.descendantElements
    .where(
      (t) =>
          t.name.local == 't' &&
          !t.ancestorElements.any((a) => a.name.local == 'rPh'),
    )
    .map((t) => t.innerText)
    .join();

/// Reads an .xlsx / .xlsm. Throws [OfficePreviewException] when it isn't one.
Workbook parseXlsx(Uint8List bytes) {
  final zip = _unzip(bytes);
  final workbook = _xml(zip, 'xl/workbook.xml')?.rootElement;
  if (workbook == null) throw const OfficePreviewException('no workbook');
  final rels = _relationships(zip, 'xl/workbook.xml');
  final props = _kid(workbook, 'workbookPr');
  final date1904 =
      props != null && const {'1', 'true'}.contains(_attr(props, 'date1904'));
  final shared = [
    for (final si
        in _xml(zip, 'xl/sharedStrings.xml')?.rootElement.childElements ??
            <XmlElement>[])
      if (si.name.local == 'si') _richText(si),
  ];
  final styles = _xml(zip, 'xl/styles.xml')?.rootElement;
  final codes = <int, String>{
    for (final f
        in (styles == null ? null : _kid(styles, 'numFmts'))?.childElements ??
            <XmlElement>[])
      int.tryParse(_attr(f, 'numFmtId') ?? '') ?? -1:
          _attr(f, 'formatCode') ?? '',
  };
  final xfs = [
    for (final xf
        in (styles == null ? null : _kid(styles, 'cellXfs'))?.childElements ??
            <XmlElement>[])
      int.tryParse(_attr(xf, 'numFmtId') ?? '') ?? 0,
  ];
  ({bool date, bool time}) dateStyle(int s) {
    if (s < 0 || s >= xfs.length) return (date: false, time: false);
    final id = xfs[s];
    final code = codes[id];
    final date = _dateFormat(id, code);
    final time =
        date &&
        ((id >= 18 && id <= 22) ||
            (id >= 45 && id <= 47) ||
            RegExp('[hs]').hasMatch(
              (code ?? '').replaceAll(RegExp(r'"[^"]*"'), '').toLowerCase(),
            ));
    return (date: date, time: time);
  }

  final sheets = <SheetGrid>[];
  final list = _kid(workbook, 'sheets');
  for (final sheet in list?.childElements ?? <XmlElement>[]) {
    if (sheet.name.local != 'sheet') continue;
    final name = _attr(sheet, 'name') ?? 'Sheet ${sheets.length + 1}';
    final path = rels[_attr(sheet, 'id') ?? ''];
    final xml = path == null ? null : _xml(zip, path)?.rootElement;
    final data = xml == null ? null : _kid(xml, 'sheetData');
    if (data == null) {
      // A chart sheet or a missing part: nothing to show as cells.
      sheets.add(SheetGrid(name, const []));
      continue;
    }
    final cells = <int, Map<int, String>>{};
    var truncated = false, maxColumn = -1, nextRow = 0;
    for (final row in _kids(data, 'row')) {
      final r = (int.tryParse(_attr(row, 'r') ?? '') ?? nextRow + 1) - 1;
      nextRow = r + 1;
      if (r >= maxSheetRows) {
        truncated = true;
        break;
      }
      var nextColumn = 0;
      for (final c in _kids(row, 'c')) {
        final column = _column(_attr(c, 'r') ?? '') ?? nextColumn;
        nextColumn = column + 1;
        if (column >= maxSheetColumns) {
          truncated = true;
          continue;
        }
        final type = _attr(c, 't');
        final v = _kid(c, 'v')?.innerText;
        String? text;
        switch (type) {
          case 's':
            final i = int.tryParse(v ?? '');
            text = i != null && i >= 0 && i < shared.length ? shared[i] : null;
          case 'inlineStr':
            final inline = _kid(c, 'is');
            text = inline == null ? null : _richText(inline);
          case 'b':
            text = v == null ? null : (v == '1' ? 'TRUE' : 'FALSE');
          case 'str' || 'e':
            text = v;
          case 'd':
            text = v?.replaceFirst('T00:00:00', '').replaceFirst('T', ' ');
          default:
            if (v != null) {
              final style = dateStyle(int.tryParse(_attr(c, 's') ?? '') ?? -1);
              text = style.date
                  ? _date(v, date1904: date1904, time: style.time)
                  : _number(v);
            }
        }
        if (text == null || text.isEmpty) continue;
        (cells[r] ??= {})[column] = text;
        if (column > maxColumn) maxColumn = column;
      }
    }
    final lastRow = cells.keys.fold(-1, (a, b) => b > a ? b : a);
    sheets.add(
      SheetGrid(name, [
        for (var r = 0; r <= lastRow; r++)
          [for (var c = 0; c <= maxColumn; c++) cells[r]?[c] ?? ''],
      ], truncated: truncated),
    );
  }
  return Workbook(sheets);
}

// ---------------------------------------------------------------------------------------------
// Views

class WordView extends StatelessWidget {
  const WordView(this.document, {super.key});
  final WordDocument document;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (document.blocks.every(
      (block) => block is WordParagraph && block.runs.isEmpty,
    )) {
      return Center(
        child: Text(
          label(context, 'This document is empty.', '빈 문서입니다.'),
          style: TextStyle(color: b.muted),
        ),
      );
    }
    return SelectionArea(
      child: ListView.builder(
        key: const ValueKey('word-view'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        itemCount: document.blocks.length,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _block(context, document.blocks[i]),
        ),
      ),
    );
  }

  static Widget _block(BuildContext context, WordBlock block) =>
      switch (block) {
        WordParagraph p => _paragraph(context, p),
        WordTable t => _table(context, t),
      };

  static Widget _paragraph(BuildContext context, WordParagraph p) {
    final b = Brand.of(context);
    final base = switch (p.heading) {
      1 => display(26),
      2 => display(22),
      3 => display(19),
      0 => const TextStyle(fontSize: 15, height: 1.55),
      _ => const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    }.copyWith(color: b.text);
    final spans = <InlineSpan>[
      for (final r in p.runs)
        if (r.image case final image?)
          WidgetSpan(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: Image.memory(
                  image,
                  fit: BoxFit.contain,
                  cacheWidth: 1600,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          )
        else
          TextSpan(
            text: r.text,
            style: TextStyle(
              fontWeight: r.bold ? FontWeight.w700 : null,
              fontStyle: r.italic ? FontStyle.italic : null,
              decoration: TextDecoration.combine([
                if (r.underline) TextDecoration.underline,
                if (r.strike) TextDecoration.lineThrough,
              ]),
            ),
          ),
    ];
    final text = Text.rich(
      TextSpan(style: base, children: spans),
      textAlign: p.align,
    );
    if (p.marker == null) return text;
    return Padding(
      padding: EdgeInsets.only(left: 18.0 * p.level),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 28, child: Text(p.marker!, style: base)),
          Expanded(child: text),
        ],
      ),
    );
  }

  static Widget _table(BuildContext context, WordTable t) {
    final b = Brand.of(context);
    final width = t.rows.fold(0, (a, r) => r.length > a ? r.length : a);
    if (width == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: b.line),
        children: [
          for (final row in t.rows)
            TableRow(
              children: [
                for (var c = 0; c < width; c++)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 60,
                      maxWidth: 260,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (c < row.length)
                            for (final cell in row[c]) _block(context, cell),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class WorkbookView extends StatelessWidget {
  const WorkbookView(this.workbook, {super.key});
  final Workbook workbook;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (workbook.sheets.isEmpty) return _SheetView(SheetGrid('', const []));
    if (workbook.sheets.length == 1) return _SheetView(workbook.sheets.single);
    return DefaultTabController(
      length: workbook.sheets.length,
      child: Column(
        children: [
          Material(
            color: b.panel,
            child: TabBar(
              key: const ValueKey('sheet-tabs'),
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [for (final s in workbook.sheets) Tab(text: s.name)],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [for (final s in workbook.sheets) _SheetView(s)],
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetView extends StatelessWidget {
  const _SheetView(this.sheet);
  final SheetGrid sheet;
  static const cellWidth = 132.0, headerWidth = 44.0, rowHeight = 34.0;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (sheet.rows.isEmpty) {
      return Center(
        child: Text(
          label(context, 'This sheet is empty.', '이 시트는 비어 있습니다.'),
          style: TextStyle(color: b.muted),
        ),
      );
    }
    final header = TextStyle(fontSize: 12, color: b.muted);
    Widget cell(String text, {double width = cellWidth, TextStyle? style}) =>
        Container(
          width: width,
          height: rowHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(color: b.line),
              bottom: BorderSide(color: b.line),
            ),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style ?? TextStyle(fontSize: 13, color: b.text),
          ),
        );
    final width = headerWidth + sheet.columns * cellWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sheet.truncated)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              label(
                context,
                'Showing the first $maxSheetRows rows and $maxSheetColumns columns. Open the original to see the rest.',
                '처음 $maxSheetRows행과 $maxSheetColumns열만 표시합니다. 나머지는 원본을 열어 확인하세요.',
              ),
              style: TextStyle(fontSize: 12, color: b.muted),
            ),
          ),
        Expanded(
          child: SelectionArea(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    ColoredBox(
                      color: b.panel,
                      child: Row(
                        children: [
                          cell('', width: headerWidth, style: header),
                          for (var c = 0; c < sheet.columns; c++)
                            cell(columnName(c), style: header),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        key: ValueKey('sheet-${sheet.name}'),
                        itemExtent: rowHeight,
                        itemCount: sheet.rows.length,
                        itemBuilder: (_, r) => Row(
                          children: [
                            ColoredBox(
                              color: b.panel,
                              child: cell(
                                '${r + 1}',
                                width: headerWidth,
                                style: header,
                              ),
                            ),
                            for (final value in sheet.rows[r]) cell(value),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
