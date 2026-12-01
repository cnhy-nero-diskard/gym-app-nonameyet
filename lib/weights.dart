import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:csv/csv.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'interpretation.dart';
import 'journal_store.dart';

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

List<Json> weightPreview(
  List<List<String>> rows,
  int dateCol,
  int weightCol,
  int unitCol,
  int timeCol,
  String headerUnit,
  Set<String> existing,
) {
  final seen = {...existing};
  return [
    for (final row in rows.skip(1))
      (() {
        String field(int i) => i >= 0 && i < row.length ? row[i] : '';
        final dateText = [
          field(dateCol),
          field(timeCol),
        ].where((v) => v.isNotEmpty).join(' ');
        final day = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(.*)$')
            .firstMatch(dateText);
        DateTime? date;
        if (day != null) {
          final iso =
              '${day[1]}-${day[2]!.padLeft(2, '0')}-${day[3]!.padLeft(2, '0')}${day[4]}';
          final dayOnly = DateTime.tryParse(iso.substring(0, 10));
          if (dayOnly != null &&
              dayOnly.month == int.tryParse(day[2]!) &&
              dayOnly.day == int.tryParse(day[3]!)) {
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
  Set<String> existing = {};
  String? message;
  bool saving = false;
  @override
  void dispose() {
    paste.dispose();
    super.dispose();
  }

  Future<void> parse(String text) async {
    try {
      final input = csvRows(text);
      if (input.length < 2) {
        throw const FormatException('Include the header and at least one row.');
      }
      final headers = input.first.map((s) => s.toLowerCase()).toList();
      final known = await widget.store.sessions
          .where('kind', isEqualTo: 'weight')
          .get();
      if (!mounted) return;
      setState(() {
        rows = input;
        existing = known.docs.map((d) => d.id).toSet();
        message = null;
        date = headers.indexWhere((s) => RegExp(r'date|timestamp').hasMatch(s));
        time = headers.indexWhere((s) => s == 'time');
        weight = headers.indexWhere(
          (s) => s.contains('weight') && !s.contains('unit'),
        );
        unit = headers.indexWhere((s) => s.contains('unit'));
        headerUnit = weight < 0
            ? ''
            : RegExp(r'\b(kg|lb)s?\b').firstMatch(headers[weight])?[1] ?? '';
      });
    } catch (e) {
      if (mounted) setState(() => message = 'Could not preview CSV: $e');
    }
  }

  Future<void> file() async {
    try {
      final f = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'CSV',
            extensions: ['csv'],
            mimeTypes: [
              'text/*',
              'application/vnd.ms-excel',
              'application/csv',
              'application/octet-stream',
            ],
          ),
        ],
      );
      if (f != null) await parse(utf8.decode(await f.readAsBytes()));
    } catch (e) {
      if (mounted) setState(() => message = 'Could not open CSV: $e');
    }
  }

  Future<void> save(List<Json> valid) async {
    setState(() => saving = true);
    var added = 0;
    try {
      for (final row in valid) {
        final ref = widget.store.sessions.doc(row['id']);
        final created = await FirebaseFirestore.instance.runTransaction((
          t,
        ) async {
          if ((await t.get(ref)).exists) return false;
          t.set(ref, {
            'kind': 'weight',
            'source': 'Arboleaf CSV',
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
            child: const Text('Open Arboleaf CSV'),
          ),
          if (rows.isEmpty) ...[
            TextField(
              controller: paste,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Or paste CSV'),
            ),
            TextButton(
              onPressed: () => parse(paste.text),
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
              child: const Text('Choose another CSV'),
            ),
          ],
          if (message != null) Text(message!),
        ],
      ),
    );
  }
}
