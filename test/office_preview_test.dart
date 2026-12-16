import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/documents/office_preview.dart';
import 'package:ilovelawyer_mobile/features/documents/original_preview.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

Uint8List zip(Map<String, Object> parts) {
  final archive = Archive();
  parts.forEach(
    (name, content) => archive.add(
      content is String
          ? ArchiveFile.string(name, content)
          : ArchiveFile.bytes(name, content as List<int>),
    ),
  );
  return ZipEncoder().encodeBytes(archive);
}

/// [bytes] (a zip of one part) rewritten so the part's size, given in a zip64 field, is
/// 0xFFFFFFFFFFFFFFFF: read as -1, it passes a `size > limit` check and turns off the archive
/// package's own limit, so only a cap on the bytes actually unzipped stops it.
Uint8List unsizedZip64(Uint8List bytes) {
  const le = Endian.little;
  final data = ByteData.sublistView(bytes);
  final eocd = bytes.length - 22;
  expect(data.getUint32(eocd, le), 0x06054b50);
  final central = data.getUint32(eocd + 16, le);
  final at = central + 46 + data.getUint16(central + 28, le);
  final zip64 = ByteData(12)
    ..setUint16(0, 1, le)
    ..setUint16(2, 8, le)
    ..setUint32(4, 0xffffffff, le)
    ..setUint32(8, 0xffffffff, le);
  final out = Uint8List.fromList([
    ...bytes.sublist(0, at),
    ...zip64.buffer.asUint8List(),
    ...bytes.sublist(at),
  ]);
  final o = ByteData.sublistView(out);
  o.setUint32(central + 24, 0xffffffff, le);
  o.setUint16(central + 30, o.getUint16(central + 30, le) + 12, le);
  final size = out.length - 22 + 12;
  o.setUint32(size, o.getUint32(size, le) + 12, le);
  return out;
}

const w =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"';

String para(String inner, {String props = ''}) =>
    '<w:p>${props.isEmpty ? '' : '<w:pPr>$props</w:pPr>'}$inner</w:p>';
String run(String text, {String props = ''}) =>
    '<w:r>${props.isEmpty ? '' : '<w:rPr>$props</w:rPr>'}<w:t xml:space="preserve">$text</w:t></w:r>';
String item(String text, int numId) => para(
  run(text),
  props: '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="$numId"/></w:numPr>',
);

final docx = zip({
  'word/document.xml':
      '<?xml version="1.0" encoding="UTF-8"?><w:document $w><w:body>'
      '${para(run('Tenancy agreement'), props: '<w:pStyle w:val="Title"/>')}'
      '${para(run('Parties'), props: '<w:pStyle w:val="Heading1"/><w:jc w:val="center"/>')}'
      '${para('${run('Landlord:', props: '<w:b/>')}${run(' Jane', props: '<w:b w:val="0"/><w:i/>')}<w:r><w:tab/><w:t>Smith</w:t><w:br/><w:t>Flat 2</w:t></w:r>')}'
      '${item('First', 1)}${item('Second', 1)}${item('Point', 2)}'
      '${para('<w:hyperlink r:id="rId9">${run('link text', props: '<w:u w:val="single"/>')}</w:hyperlink><w:del><w:r><w:delText>gone</w:delText></w:r></w:del>')}'
      '${para('<w:r><w:drawing><a:graphic><a:graphicData><a:blip r:embed="rId5"/></a:graphicData></a:graphic></w:drawing></w:r>')}'
      '<w:tbl><w:tr><w:tc>${para(run('Rent'))}</w:tc><w:tc>${para(run('£850'))}</w:tc></w:tr>'
      '<w:tr><w:tc>${para(run('Deposit'))}</w:tc><w:tc>${para(run('£1,000'))}</w:tc></w:tr></w:tbl>'
      '<w:sdt><w:sdtContent>${para(run('In a control'))}</w:sdtContent></w:sdt>'
      '<w:sectPr/></w:body></w:document>',
  'word/styles.xml':
      '<w:styles $w>'
      '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/></w:style>'
      '</w:styles>',
  'word/numbering.xml':
      '<w:numbering $w>'
      '<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>'
      '<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>'
      '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
      '<w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>'
      '</w:numbering>',
  'word/_rels/document.xml.rels':
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId5" Type="image" Target="media/image1.png"/>'
      '<Relationship Id="rId9" Type="hyperlink" Target="https://example.test" TargetMode="External"/>'
      '</Relationships>',
  'word/media/image1.png': [1, 2, 3],
});

const s =
    'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';

Uint8List workbook({String sheet1 = '', String sheet2 = ''}) => zip({
  'xl/workbook.xml':
      '<workbook $s><sheets>'
      '<sheet name="Rent" sheetId="1" r:id="rId1"/>'
      '<sheet name="Notes" sheetId="2" r:id="rId2"/>'
      '</sheets></workbook>',
  'xl/_rels/workbook.xml.rels':
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="worksheet" Target="/xl/worksheets/sheet2.xml"/>'
      '</Relationships>',
  'xl/sharedStrings.xml':
      '<sst $s><si><t>Month</t></si><si><t>Amount</t></si>'
      '<si><r><t xml:space="preserve">Paid </t></r><r><t>late</t></r><rPh><t>ignored</t></rPh></si></sst>',
  'xl/styles.xml':
      '<styleSheet $s><numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
      '<cellXfs><xf numFmtId="0"/><xf numFmtId="164"/><xf numFmtId="14"/><xf numFmtId="22"/></cellXfs></styleSheet>',
  'xl/worksheets/sheet1.xml':
      '<worksheet $s><sheetData>$sheet1</sheetData></worksheet>',
  'xl/worksheets/sheet2.xml':
      '<worksheet $s><sheetData>$sheet2</sheetData></worksheet>',
});

final xlsx = workbook(
  sheet1:
      '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>'
      '<row r="2"><c r="A2" s="1"><v>45292</v></c><c r="B2"><v>850.5</v></c><c r="C2" t="b"><v>1</v></c><c r="D2" s="3"><v>45292.75</v></c></row>'
      '<row r="4"><c r="A4" t="inlineStr"><is><t>Total</t></is></c><c r="B4" t="str"><f>SUM(B2:B3)</f><v>1700</v></c><c r="D4"><v>0.30000000000000004</v></c></row>',
);

void main() {
  group('Word', () {
    late WordDocument doc;
    setUpAll(() => doc = parseDocx(docx));
    List<WordParagraph> paragraphs() =>
        doc.blocks.whereType<WordParagraph>().toList();

    test('reads headings, styled runs, tabs and line breaks', () {
      final p = paragraphs();
      expect(p[0].text, 'Tenancy agreement');
      expect(p[0].heading, 1);
      expect(p[1].heading, 1);
      expect(p[1].align, TextAlign.center);
      expect(p[2].text, 'Landlord: Jane\tSmith\nFlat 2');
      expect(p[2].heading, 0);
      expect(p[2].runs[0].bold, isTrue);
      expect(p[2].runs[1].bold, isFalse);
      expect(p[2].runs[1].italic, isTrue);
    });

    test('numbers and bullets list items, keeps links, drops deletions', () {
      final p = paragraphs();
      expect([p[3].marker, p[4].marker, p[5].marker], ['1.', '2.', '•']);
      expect(p[6].text, 'link text');
      expect(p[6].runs.single.underline, isTrue);
    });

    test('reads pictures, tables and content controls', () {
      expect(paragraphs()[7].runs.single.image, [1, 2, 3]);
      final table = doc.blocks.whereType<WordTable>().single;
      expect(
        [
          for (final row in table.rows)
            [for (final cell in row) (cell.single as WordParagraph).text],
        ],
        [
          ['Rent', '£850'],
          ['Deposit', '£1,000'],
        ],
      );
      expect(paragraphs().last.text, 'In a control');
    });

    test('anything else is refused', () {
      expect(
        () => parseDocx(Uint8List.fromList([1, 2, 3])),
        throwsA(isA<OfficePreviewException>()),
      );
      expect(
        () => parseDocx(zip({'other.xml': '<x/>'})),
        throwsA(isA<OfficePreviewException>()),
      );
    });

    test(
      'a part that unzips past the limit is refused, whatever size the zip claims',
      () {
        // 41 MB of XML that deflates to a few KB, with its size rewritten to read as -1.
        final big =
            '<w:document $w><w:body>${' ' * (41 * 1024 * 1024)}</w:body></w:document>';
        expect(
          () => parseDocx(unsizedZip64(zip({'word/document.xml': big}))),
          throwsA(isA<OfficePreviewException>()),
        );
      },
    );
  });

  group('Excel', () {
    test('reads each sheet: text, numbers, booleans, dates and formulas', () {
      final book = parseXlsx(xlsx);
      expect(book.sheets.map((s) => s.name), ['Rent', 'Notes']);
      expect(book.sheets.first.rows, [
        ['Month', 'Amount', 'Paid late', ''],
        ['2024-01-01', '850.5', 'TRUE', '2024-01-01 18:00'],
        ['', '', '', ''],
        ['Total', '1700', '', '0.3'],
      ]);
      expect(book.sheets.first.truncated, isFalse);
      expect(book.sheets.last.rows, isEmpty);
    });

    test('a huge sheet is cut down, and says so', () {
      final book = parseXlsx(
        workbook(
          sheet1:
              '<row r="1"><c r="A1"><v>1</v></c><c r="BZ1"><v>2</v></c></row>'
              '<row r="2500"><c r="A2500"><v>3</v></c></row>',
        ),
      );
      expect(book.sheets.first.rows, [
        ['1'],
      ]);
      expect(book.sheets.first.truncated, isTrue);
    });

    test('column names', () {
      expect([0, 25, 26, 27, 701].map(columnName), [
        'A',
        'Z',
        'AA',
        'AB',
        'ZZ',
      ]);
    });

    test('anything else is refused', () {
      expect(
        () => parseXlsx(zip({'word/document.xml': '<x/>'})),
        throwsA(isA<OfficePreviewException>()),
      );
    });
  });

  group('preview', () {
    setUp(() => parseOfficeInBackground = false);

    Future<List<Uri>> show(
      WidgetTester tester,
      String name,
      List<int> bytes,
    ) async {
      final launched = <Uri>[];
      final repo = DocumentsRepository(
        apiOrigin: Uri.parse('https://api.example.test/api'),
        clientWebOrigin: () => Uri.parse('https://client.example.test'),
        request: (method, path, {body}) async => {'url': '/files/token'},
        storageClient: () =>
            MockClient((_) async => http.Response.bytes(bytes, 200)),
        launchOriginal: (uri) async {
          launched.add(uri);
          return true;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showCaseOriginal(context, repo, 'c1', 'd1', name),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return launched;
    }

    testWidgets('a Word document reads in the app', (tester) async {
      final launched = await show(tester, 'lease.docx', docx);
      expect(launched, isEmpty);
      expect(find.byKey(const ValueKey('word-view')), findsOneWidget);
      expect(
        find.text('Tenancy agreement', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Rent', findRichText: true), findsOneWidget);
      expect(find.text('1.'), findsOneWidget);
      // The original is still a tap away.
      await tester.tap(find.byKey(const ValueKey('preview-open-original')));
      await tester.pumpAndSettle();
      expect(launched, [Uri.parse('https://client.example.test/files/token')]);
    });

    testWidgets('an Excel workbook reads in the app, a tab a sheet', (
      tester,
    ) async {
      final launched = await show(tester, 'rent.xlsx', xlsx);
      expect(launched, isEmpty);
      expect(find.byKey(const ValueKey('sheet-tabs')), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Paid late'), findsOneWidget);
      expect(find.text('850.5'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      await tester.tap(find.text('Notes'));
      await tester.pumpAndSettle();
      expect(find.text('This sheet is empty.'), findsOneWidget);
    });

    testWidgets('a file that can’t be read offers the original instead', (
      tester,
    ) async {
      final launched = await show(tester, 'broken.docx', [1, 2, 3]);
      expect(find.text('Open original'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Open original'));
      await tester.pumpAndSettle();
      expect(launched, hasLength(1));
    });

    testWidgets('legacy .doc still opens in another app', (tester) async {
      final launched = await show(tester, 'old.doc', [1, 2, 3]);
      expect(launched, hasLength(1));
      expect(find.byKey(const ValueKey('word-view')), findsNothing);
    });
  });
}
