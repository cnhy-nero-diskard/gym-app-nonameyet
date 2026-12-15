import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';
import 'journal_store.dart';
import 'connection/services.dart';

List<List<String>> csvRows(String source) {
  final data = source
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  return const CsvToListConverter(
        eol: '\n',
        shouldParseNumbers: false,
        allowInvalid: false,
      )
      .convert(data)
      .map((r) => r.map((v) => v.toString().trim()).toList())
      .where((r) => r.any((v) => v.isNotEmpty))
      .toList();
}

bool isXlsx(List<int> bytes) =>
    bytes.length > 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4B &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

/// Rows of an exported CSV file or of the first sheet of an XLSX workbook.
List<List<String>> exportRows(List<int> bytes) =>
    isXlsx(bytes) ? xlsxRows(bytes) : csvRows(utf8.decode(bytes));

/// Text files stored in a ZIP archive, by path. Enough for XLSX exports:
/// stored or deflated entries, no ZIP64 and no encryption.
Map<String, String> _zipTexts(List<int> source) {
  final b = ByteData.sublistView(Uint8List.fromList(source));
  int u16(int at) => b.getUint16(at, Endian.little);
  int u32(int at) => b.getUint32(at, Endian.little);
  var end = b.lengthInBytes - 22;
  while (end >= 0 && u32(end) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('The workbook is not readable.');
  final files = <String, String>{};
  var at = u32(end + 16);
  for (var i = u16(end + 10); i > 0; i--) {
    if (u32(at) != 0x02014b50) {
      throw const FormatException('The workbook is not readable.');
    }
    final method = u16(at + 10), size = u32(at + 20);
    final nameLength = u16(at + 28), local = u32(at + 42);
    final name = utf8.decode(source.sublist(at + 46, at + 46 + nameLength));
    at += 46 + nameLength + u16(at + 30) + u16(at + 32);
    final start = local + 30 + u16(local + 26) + u16(local + 28);
    final data = source.sublist(start, start + size);
    if (method != 0 && method != 8) {
      throw FormatException('Unsupported compression in $name.');
    }
    files[name] = utf8.decode(
      method == 8 ? ZLibDecoder(raw: true).convert(data) : data,
    );
  }
  return files;
}

String _xmlText(String s) => s.replaceAllMapped(
  RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'),
  (m) => switch (m[1]!) {
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'quot' => '"',
    'apos' => "'",
    final n when n.startsWith('#x') => String.fromCharCode(
      int.parse(n.substring(2), radix: 16),
    ),
    final n => String.fromCharCode(int.parse(n.substring(1))),
  },
);

String _runs(String xml) => [
  for (final m in RegExp(
    r'<t(?:\s[^>]*)?>(.*?)</t>',
    dotAll: true,
  ).allMatches(xml.replaceAll(RegExp(r'<rPh\b.*?</rPh>', dotAll: true), '')))
    _xmlText(m[1]!),
].join();

String? _attr(String attrs, String name) =>
    RegExp('\\b$name="([^"]*)"').firstMatch(attrs)?[1];

/// Rows of the first sheet of an XLSX workbook, as displayed text.
List<List<String>> xlsxRows(List<int> bytes) {
  final files = _zipTexts(bytes);
  var path = 'xl/worksheets/sheet1.xml';
  final sheet = RegExp(r'<sheet\b[^>]*>')
      .firstMatch(files['xl/workbook.xml'] ?? '');
  final id = sheet == null ? null : _attr(sheet[0]!, 'r:id');
  for (final rel in RegExp(
    r'<Relationship\b[^>]*>',
  ).allMatches(files['xl/_rels/workbook.xml.rels'] ?? '')) {
    if (id != null && _attr(rel[0]!, 'Id') == id) {
      final target = _attr(rel[0]!, 'Target')!;
      path = target.startsWith('/') ? target.substring(1) : 'xl/$target';
    }
  }
  final xml = files[path];
  if (xml == null) throw const FormatException('The workbook has no sheet.');
  final shared = [
    for (final m in RegExp(
      r'<si>(.*?)</si>',
      dotAll: true,
    ).allMatches(files['xl/sharedStrings.xml'] ?? ''))
      _runs(m[1]!),
  ];
  final rows = <List<String>>[];
  for (final row in RegExp(
    r'<row\b[^>]*?(?:/>|>(.*?)</row>)',
    dotAll: true,
  ).allMatches(xml)) {
    final cells = <String>[];
    for (final c in RegExp(
      r'<c\b([^>]*?)(?:/>|>(.*?)</c>)',
      dotAll: true,
    ).allMatches(row[1] ?? '')) {
      final ref = _attr(c[1]!, 'r');
      var col = cells.length;
      if (ref != null) {
        col = 0;
        for (final ch in RegExp(r'^[A-Z]+').firstMatch(ref)![0]!.codeUnits) {
          col = col * 26 + ch - 64;
        }
        col--;
      }
      final body = c[2] ?? '';
      final raw = _xmlText(
        RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body)?[1] ?? '',
      );
      final value = switch (_attr(c[1]!, 't')) {
        'inlineStr' => _runs(body),
        's' => raw.isEmpty ? '' : shared[int.parse(raw)],
        'b' => raw == '1' ? 'TRUE' : 'FALSE',
        _ => raw,
      };
      while (cells.length <= col) {
        cells.add('');
      }
      cells[col] = value.trim();
    }
    if (cells.any((v) => v.isNotEmpty)) rows.add(cells);
  }
  return rows;
}

final _yearLast = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})(.*)$');

/// Columns to map from export headers. Arboleaf exports name the
/// timestamp column "Measure Time" and put the unit in "Weight(kg)".
({int date, int time, int weight, int unit, String headerUnit})
guessWeightColumns(List<String> headers) {
  final h = headers.map((s) => s.toLowerCase().trim()).toList();
  final date = h.indexWhere(
    (s) => RegExp(r'date|timestamp|measure(?:ment)? time').hasMatch(s),
  );
  var weight = h.indexWhere((s) => RegExp(r'^(body )?weight\b').hasMatch(s));
  if (weight < 0) {
    weight = h.indexWhere((s) => s.contains('weight') && !s.contains('unit'));
  }
  return (
    date: date,
    time: h.indexWhere((s) => s == 'time'),
    weight: weight,
    unit: h.indexWhere((s) => s.contains('unit')),
    headerUnit: weight < 0
        ? ''
        : RegExp(r'\b(kg|lb)s?\b').firstMatch(h[weight])?[1] ?? '',
  );
}

/// Whether year-last dates in a column need a day-first reading, which is
/// only certain when a first part is above 12. Arboleaf writes month first.
bool dayFirstDates(List<List<String>> rows, int dateCol) => rows
    .skip(1)
    .map((r) => dateCol >= 0 && dateCol < r.length ? r[dateCol] : '')
    .map(_yearLast.firstMatch)
    .any((m) => m != null && int.parse(m[1]!) > 12);

bool hasYearLastDates(List<List<String>> rows, int dateCol) => rows
    .skip(1)
    .any(
      (r) =>
          dateCol >= 0 && dateCol < r.length && _yearLast.hasMatch(r[dateCol]),
    );

List<Json> weightPreview(
  List<List<String>> rows,
  int dateCol,
  int weightCol,
  int unitCol,
  int timeCol,
  String headerUnit,
  Set<String> existing, {
  bool dayFirst = false,
}) {
  final seen = {...existing};
  return [
    for (final row in rows.skip(1))
      (() {
        String field(int i) => i >= 0 && i < row.length ? row[i] : '';
        final dateText = [
          field(dateCol),
          field(timeCol),
        ].where((v) => v.isNotEmpty).join(' ');
        final first = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(.*)$')
            .firstMatch(dateText);
        final last = _yearLast.firstMatch(dateText);
        final (y, mo, d, rest) = first != null
            ? (first[1]!, first[2]!, first[3]!, first[4]!)
            : last == null
            ? ('', '', '', '')
            : dayFirst
            ? (last[3]!, last[2]!, last[1]!, last[4]!)
            : (last[3]!, last[1]!, last[2]!, last[4]!);
        DateTime? date;
        if (y.isNotEmpty) {
          final iso = '$y-${mo.padLeft(2, '0')}-${d.padLeft(2, '0')}$rest';
          final dayOnly = DateTime.tryParse(iso.substring(0, 10));
          if (dayOnly != null &&
              dayOnly.month == int.tryParse(mo) &&
              dayOnly.day == int.tryParse(d)) {
            date = DateTime.tryParse(iso);
          }
        }
        final m = RegExp(
          r'^([+]?\d+(?:\.\d+)?)\s*(kgs?|lbs?)?$',
          caseSensitive: false,
        ).firstMatch(field(weightCol));
        final amount = double.tryParse(m?[1] ?? '');
        String canonical(String s) =>
            s.toLowerCase().replaceFirst(RegExp(r's$'), '');
        final explicit = canonical(field(unitCol));
        final attached = canonical(m?[2] ?? '');
        final unit = explicit.isNotEmpty
            ? explicit
            : attached.isNotEmpty
            ? attached
            : headerUnit;
        final problem = date == null
            ? 'Review timestamp'
            : amount == null || !amount.isFinite || amount <= 0
            ? 'Invalid weight'
            : !['kg', 'lb'].contains(unit)
            ? 'Review unit'
            : explicit.isNotEmpty && attached.isNotEmpty && explicit != attached
            ? 'Conflicting units'
            : null;
        final id = problem == null
            ? 'weight_${date!.millisecondsSinceEpoch}_${amount}_$unit'
            : '';
        final duplicate = problem == null && !seen.add(id);
        return <String, dynamic>{
          'id': id,
          'date': date == null ? null : Timestamp.fromDate(date),
          'dateText': dateText,
          'weight': amount,
          'unit': unit,
          'original': row.join(' · '),
          'columns': row,
          'problem': problem,
          'duplicate': duplicate,
        };
      })(),
  ];
}

class WeightImport extends StatefulWidget {
  const WeightImport({super.key, required this.store});
  final JournalStore store;
  @override
  State<WeightImport> createState() => _WeightImportState();
}

class _WeightImportState extends State<WeightImport> {
  final paste = TextEditingController();
  List<List<String>> rows = [];
  int date = -1, weight = -1, unit = -1, time = -1;
  String headerUnit = '';
  bool dayFirst = false;
  String source = 'Arboleaf CSV';
  Set<String> existing = {};
  String? message;
  bool saving = false;
  @override
  void dispose() {
    paste.dispose();
    super.dispose();
  }

  Future<void> parse(List<List<String>> Function() read, String from) async {
    try {
      final input = read();
      if (input.length < 2) {
        throw const FormatException('Include the header and at least one row.');
      }
      final guess = guessWeightColumns(input.first);
      final known = await widget.store.sessions
          .where('kind', isEqualTo: 'weight')
          .get();
      if (!mounted) return;
      setState(() {
        rows = input;
        source = from;
        existing = known.docs.map((d) => d.id).toSet();
        message = null;
        date = guess.date;
        time = guess.time;
        weight = guess.weight;
        unit = guess.unit;
        headerUnit = guess.headerUnit;
        dayFirst = dayFirstDates(input, date);
      });
    } catch (e) {
      if (mounted) setState(() => message = 'Could not preview export: $e');
    }
  }

  Future<void> file() async {
    try {
      final f = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Arboleaf export',
            extensions: ['xlsx', 'csv'],
            mimeTypes: [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              'text/*',
              'application/vnd.ms-excel',
              'application/csv',
              'application/octet-stream',
            ],
          ),
        ],
      );
      if (f == null) return;
      final bytes = await f.readAsBytes();
      await parse(
        () => exportRows(bytes),
        isXlsx(bytes) ? 'Arboleaf XLSX' : 'Arboleaf CSV',
      );
    } catch (e) {
      if (mounted) setState(() => message = 'Could not open export: $e');
    }
  }

  Future<void> save(List<Json> valid) async {
    setState(() => saving = true);
    var added = 0;
    try {
      for (final row in valid) {
        final ref = widget.store.sessions.doc(row['id']);
        final created = await services.firestore.runTransaction((t) async {
          if ((await t.get(ref)).exists) return false;
          t.set(ref, {
            'kind': 'weight',
            'source': source,
            'date': row['date'],
            'weight': row['weight'],
            'unit': row['unit'],
            'label': "${row['weight']} ${row['unit']}",
            'original': row['original'],
            'headers': rows.first,
            'columns': row['columns'],
            'reportedTime': row['dateText'],
          });
          return true;
        });
        if (created) added++;
        existing.add(row['id']);
      }
      if (mounted) setState(() => message = 'Saved $added new weigh-ins.');
    } catch (e) {
      if (mounted) {
        setState(() => message = 'Save interrupted. Retry this import. $e');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget mapping(String label, int value, ValueChanged<int> set) =>
      DropdownButtonFormField<int>(
        key: ValueKey([label, value, rows.first.join('|')].join(':')),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem(value: -1, child: Text('Unassigned')),
          for (final (i, h) in rows.first.indexed)
            DropdownMenuItem(value: i, child: Text(h)),
        ],
        onChanged: saving ? null : (v) => setState(() => set(v!)),
      );

  @override
  Widget build(BuildContext context) {
    final values = weightPreview(
      rows,
      date,
      weight,
      unit,
      time,
      headerUnit,
      existing,
      dayFirst: dayFirst,
    );
    final valid = values
        .where((r) => r['problem'] == null && !r['duplicate'])
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Import weigh-ins')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OutlinedButton(
            onPressed: saving ? null : file,
            child: const Text('Open Arboleaf export (.xlsx or .csv)'),
          ),
          if (rows.isEmpty) ...[
            TextField(
              controller: paste,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Or paste CSV'),
            ),
            TextButton(
              onPressed: () => parse(() => csvRows(paste.text), 'Arboleaf CSV'),
              child: const Text('Preview CSV'),
            ),
          ] else ...[
            mapping('Date or timestamp', date, (v) => date = v),
            mapping('Separate time (optional)', time, (v) => time = v),
            mapping('Weight', weight, (v) => weight = v),
            mapping('Unit column (optional)', unit, (v) => unit = v),
            DropdownButtonFormField<String>(
              initialValue: headerUnit,
              decoration: const InputDecoration(
                labelText: 'Unit from export header',
              ),
              items: [
                for (final u in ['', 'kg', 'lb'])
                  DropdownMenuItem(
                    value: u,
                    child: Text(u.isEmpty ? 'Unspecified' : u),
                  ),
              ],
              onChanged: saving ? null : (v) => setState(() => headerUnit = v!),
            ),
            if (hasYearLastDates(rows, date))
              DropdownButtonFormField<bool>(
                key: ValueKey(['order', date, rows.first.join('|')].join(':')),
                initialValue: dayFirst,
                decoration: const InputDecoration(labelText: 'Date order'),
                items: const [
                  DropdownMenuItem(
                    value: false,
                    child: Text('Month first (12/31/2026)'),
                  ),
                  DropdownMenuItem(
                    value: true,
                    child: Text('Day first (31/12/2026)'),
                  ),
                ],
                onChanged: saving ? null : (v) => setState(() => dayFirst = v!),
              ),
            for (final r in values)
              ListTile(
                title: Text(r['original']),
                subtitle: Text(
                  r['problem'] ??
                      (r['duplicate']
                          ? 'Already included'
                          : "${r['dateText']} · ${r['weight']} ${r['unit']}"),
                ),
              ),
            FilledButton(
              onPressed: saving || valid.isEmpty ? null : () => save(valid),
              child: Text('Save ${valid.length} valid readings'),
            ),
            TextButton(
              onPressed: saving ? null : () => setState(() => rows = []),
              child: const Text('Choose another export'),
            ),
          ],
          if (message != null) Text(message!),
        ],
      ),
    );
  }
}
