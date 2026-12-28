import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:xml/xml.dart';

const adminSheetMime =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const adminSheetMaxBytes = 5 * 1024 * 1024;
const _maxExpandedBytes = 25 * 1024 * 1024;

/// The file itself cannot be used, as opposed to a problem in one of its rows.
class AdminSheetException implements Exception {
  const AdminSheetException(this.message);
  final String message;
}

/// A row with the number people see beside it in Excel.
typedef SheetRow = ({int line, List<String> cells});
typedef SheetColumn = ({String title, int width});

/// A dropdown of [values] for the cells in [range].
typedef SheetChoice = ({String range, List<String> values});
typedef SheetPage = ({
  String name,
  List<List<String>> rows,
  List<SheetChoice> choices,
});

/// Reads the first visible sheet of an Excel file, or a CSV. Empty rows are
/// left out; the first row returned is the header.
List<SheetRow> readAdminSheet(
  Uint8List bytes,
  String filename, {
  required int maxRows,
}) {
  if (bytes.length > adminSheetMaxBytes) {
    throw const AdminSheetException('Tệp lớn hơn 5 MB.');
  }
  final name = filename.toLowerCase();
  final List<SheetRow> rows;
  try {
    if (name.endsWith('.xlsx')) {
      rows = _xlsxRows(bytes, maxRows);
    } else if (name.endsWith('.csv')) {
      rows = _csvRows(bytes, maxRows);
    } else {
      throw const AdminSheetException('Chọn tệp Excel .xlsx hoặc CSV.');
    }
  } on AdminSheetException {
    rethrow;
  } catch (_) {
    throw const AdminSheetException(
      'Không đọc được tệp. Mở bằng Excel, lưu lại dạng .xlsx rồi thử lại.',
    );
  }
  final filled = rows
      .where((row) => row.cells.any((cell) => cell.isNotEmpty))
      .toList();
  if (filled.isEmpty) {
    throw const AdminSheetException('Trang tính đang trống.');
  }
  return filled;
}

/// Compares header text without case, spacing or a trailing asterisk.
String sheetLabel(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[\s*]+'), ' ').trim();

List<SheetRow> _csvRows(Uint8List bytes, int maxRows) {
  final text = utf8
      .decode(bytes)
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  // Excel writes semicolons on computers that use a decimal comma.
  final first = text.split('\n').first;
  final semicolon = ';'.allMatches(first).length > ','.allMatches(first).length;
  final rows = CsvToListConverter(
    eol: '\n',
    fieldDelimiter: semicolon ? ';' : ',',
    shouldParseNumbers: false,
  ).convert(text);
  if (rows.length > maxRows) {
    throw AdminSheetException(
      'Tệp có quá nhiều dòng, tối đa ${maxRows - 1} dòng dữ liệu.',
    );
  }
  return [
    for (final (index, row) in rows.indexed)
      (line: index + 1, cells: [for (final cell in row) '$cell'.trim()]),
  ];
}

List<SheetRow> _xlsxRows(Uint8List bytes, int maxRows) {
  final archive = ZipDecoder().decodeBytes(bytes);
  if (archive.files.fold<int>(0, (total, file) => total + file.size) >
      _maxExpandedBytes) {
    throw const AdminSheetException('Tệp có quá nhiều dữ liệu.');
  }
  XmlDocument? part(String path) {
    final file = archive.findFile(path);
    return file == null
        ? null
        : XmlDocument.parse(utf8.decode(file.readBytes()!));
  }

  final sheet = part('xl/workbook.xml')!
      .findAllElements('sheet', namespace: '*')
      .firstWhere(
        (element) =>
            const {null, 'visible'}.contains(element.getAttribute('state')),
      );
  final id = sheet.attributes
      .firstWhere((attribute) => attribute.name.local == 'id')
      .value;
  final target = part('xl/_rels/workbook.xml.rels')!
      .findAllElements('Relationship', namespace: '*')
      .firstWhere((element) => element.getAttribute('Id') == id)
      .getAttribute('Target')!;
  final document = part(
    target.startsWith('/') ? target.substring(1) : 'xl/$target',
  )!;
  final shared = [
    for (final item
        in part('xl/sharedStrings.xml')
                ?.findAllElements('si', namespace: '*') ??
            const <XmlElement>[])
      _text(item),
  ];

  final rows = <SheetRow>[];
  var line = 0;
  for (final row in document.findAllElements('row', namespace: '*')) {
    line = int.tryParse(row.getAttribute('r') ?? '') ?? line + 1;
    final cells = <String>[];
    for (final cell in row.findElements('c', namespace: '*')) {
      final column = _columnOf(cell.getAttribute('r')) ?? cells.length;
      // Anything this far right is not part of the form.
      if (column >= 64) continue;
      while (cells.length <= column) {
        cells.add('');
      }
      final value =
          cell.getElement('v', namespace: '*')?.innerText.trim() ?? '';
      cells[column] = switch (cell.getAttribute('t')) {
        's' => value.isEmpty ? '' : shared[int.parse(value)],
        'inlineStr' => _text(cell.getElement('is', namespace: '*')!),
        'str' || 'b' || 'e' => value,
        _ => _number(value),
      }.trim();
    }
    if (cells.every((cell) => cell.isEmpty)) continue;
    rows.add((line: line, cells: cells));
    if (rows.length > maxRows) {
      throw AdminSheetException(
        'Tệp có quá nhiều dòng, tối đa ${maxRows - 1} dòng dữ liệu.',
      );
    }
  }
  return rows;
}

/// Joins rich text runs and skips phonetic guides, which Excel stores beside
/// the Chinese text rather than inside it.
String _text(XmlElement item) => item
    .findAllElements('t', namespace: '*')
    .where((node) => (node.parent as XmlElement?)?.name.local != 'rPh')
    .map((node) => node.innerText)
    .join();

String _number(String value) {
  final number = double.tryParse(value);
  return number != null &&
          number == number.roundToDouble() &&
          number.abs() < 1e15
      ? number.toInt().toString()
      : value;
}

int? _columnOf(String? reference) {
  final letters = RegExp(r'^[A-Z]+').stringMatch(reference ?? '');
  if (letters == null) return null;
  return letters.codeUnits.fold<int>(0, (sum, unit) => sum * 26 + unit - 64) -
      1;
}

/// Builds a real .xlsx with a frozen, coloured header on every page.
Uint8List buildAdminWorkbook(List<SheetColumn> columns, List<SheetPage> pages) {
  final archive = Archive();
  void add(String path, String content) => archive.addFile(
    ArchiveFile.string(
      path,
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n$content',
    ),
  );
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  const sheetType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml';

  String numbered(String Function(int) line) =>
      [for (var number = 1; number <= pages.length; number++) line(number)]
          .join();

  String sheet(SheetPage page) {
    final body = StringBuffer();
    for (final (index, row) in [
      [for (final column in columns) column.title],
      ...page.rows,
    ].indexed) {
      final line = index + 1;
      body.write('<row r="$line">');
      for (var column = 0; column < columns.length; column++) {
        final text = column < row.length ? row[column] : '';
        final cell = 'r="${String.fromCharCode(65 + column)}$line"';
        final style = index == 0 ? 1 : 2;
        body.write(
          text.isEmpty
              ? '<c $cell s="$style"/>'
              : '<c $cell s="$style" t="inlineStr"><is>'
                    '<t xml:space="preserve">'
                    '${const HtmlEscape(HtmlEscapeMode.element).convert(text)}'
                    '</t></is></c>',
        );
      }
      body.write('</row>');
    }
    final widths = [
      for (final (index, column) in columns.indexed)
        '<col min="${index + 1}" max="${index + 1}" '
            'width="${column.width}" customWidth="1"/>',
    ].join();
    return '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews><cols>$widths</cols>'
        '<sheetData>$body</sheetData>${_choices(page.choices)}</worksheet>';
  }

  add(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$sheetType.sheet.main+xml"/>'
        '${numbered((n) => '<Override PartName="/xl/worksheets/sheet$n.xml" ContentType="$sheetType.worksheet+xml"/>')}'
        '<Override PartName="/xl/styles.xml" ContentType="$sheetType.styles+xml"/></Types>',
  );
  add(
    '_rels/.rels',
    '<Relationships xmlns="$package"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '${numbered((n) => '<sheet name="${pages[n - 1].name}" sheetId="$n" r:id="rId$n"/>')}'
        '</sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships xmlns="$package">'
        '${numbered((n) => '<Relationship Id="rId$n" Type="$rel/worksheet" Target="worksheets/sheet$n.xml"/>')}'
        '<Relationship Id="rId${pages.length + 1}" Type="$rel/styles" Target="styles.xml"/></Relationships>',
  );
  // Text format (49) stops Excel from turning answers such as 3-4 into dates.
  add(
    'xl/styles.xml',
    '<styleSheet xmlns="$main"><fonts count="2">'
        '<font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF006E78"/></patternFill></fill></fills>'
        '<borders count="1"><border/></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1">'
        '<alignment vertical="top" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
  );
  for (final (index, page) in pages.indexed) {
    add('xl/worksheets/sheet${index + 1}.xml', sheet(page));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

String _choices(List<SheetChoice> choices) => choices.isEmpty
    ? ''
    : '<dataValidations count="${choices.length}">${[for (final choice in choices) '<dataValidation type="list" allowBlank="1" showErrorMessage="1" sqref="${choice.range}">'
            '<formula1>"${choice.values.join(',')}"</formula1></dataValidation>'].join()}</dataValidations>';
