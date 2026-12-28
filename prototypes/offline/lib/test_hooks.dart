import 'dart:convert';
import 'dart:js_interop';

import 'package:crypto/crypto.dart';

import 'capture_repository.dart';

@JS('prototypeState')
external set _prototypeState(JSFunction value);

@JS('prototypeQueries')
external set _prototypeQueries(JSFunction value);

@JS('prototypeFinishedSaves')
external int? _finishedSaves;

/// Lets a test tell this save's message from the previous one.
void countFinishedSave() => _finishedSaves = (_finishedSaves ?? 0) + 1;

/// Read-only inspection for browser tests. Captures go through the real form.
void installTestHooks(CaptureRepository repository) {
  _prototypeState = (() => _state(repository).then((s) => s.toJS).toJS).toJS;
  _prototypeQueries = (() => _queries(
    repository,
  ).then((s) => s.toJS).toJS).toJS;
}

Future<List<Map<String, Object?>>> _rows(
  CaptureRepository repository,
  String sql,
) async => [
  for (final row in await repository.db.customSelect(sql).get()) row.data,
];

Future<String> _state(CaptureRepository repository) async {
  final attachments = await _rows(repository, 'SELECT * FROM attachments');
  final files = <String, String?>{};
  for (final id in await repository.files.list()) {
    final bytes = await repository.files.read(id);
    files[id] = bytes == null ? null : sha256.convert(bytes).toString();
  }
  return jsonEncode({
    'backend': repository.backend,
    'userVersion': (await _rows(repository, 'PRAGMA user_version')).single,
    'integrity': (await _rows(repository, 'PRAGMA integrity_check')).first,
    'journalMode': (await _rows(repository, 'PRAGMA journal_mode')).single,
    'columns': [
      for (final c in await _rows(repository, 'PRAGMA table_info(entries)'))
        c['name'],
    ],
    'total': (await _rows(
      repository,
      'SELECT count(*) AS n FROM entries',
    )).single['n'],
    'entries': await _rows(
      repository,
      "SELECT * FROM entries WHERE id NOT LIKE 'seed-%' ORDER BY recorded_at",
    ),
    'attachments': attachments,
    'files': files,
  });
}

const _queryPlans = {
  'latest':
      "SELECT id, recorded_at, odometer_km FROM entries WHERE vehicle = 'Avanza' "
      'ORDER BY recorded_at DESC, id LIMIT 50',
  'search':
      "SELECT id FROM entries WHERE vehicle = 'Avanza' "
      "AND note LIKE '%oil change%' ORDER BY recorded_at DESC, id",
  'monthly':
      "SELECT strftime('%Y-%m', recorded_at / 1000, 'unixepoch') AS month, "
      'max(odometer_km) - min(odometer_km) AS km, count(*) AS n '
      "FROM entries WHERE vehicle = 'Avanza' GROUP BY month ORDER BY month",
};

Future<String> _queries(CaptureRepository repository) async {
  final result = <String, Object?>{};
  for (final MapEntry(key: name, value: sql) in _queryPlans.entries) {
    final times = <double>[];
    var rows = <Map<String, Object?>>[];
    for (var i = 0; i < 15; i++) {
      final watch = Stopwatch()..start();
      rows = await _rows(repository, sql);
      times.add(watch.elapsedMicroseconds / 1000);
    }
    times.sort();
    result[name] = {
      'rows': rows.length,
      'first': rows.first,
      'last': rows.last,
      'medianMs': times[7],
      'maxMs': times.last,
      'plan': [
        for (final step in await _rows(repository, 'EXPLAIN QUERY PLAN $sql'))
          step['detail'],
      ],
    };
  }
  return jsonEncode(result);
}
