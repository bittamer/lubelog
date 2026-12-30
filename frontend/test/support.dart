import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        DatabaseConnection,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
        OpeningDetails,
        TransactionExecutor;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odometrix/app/app.dart';
import 'package:odometrix/app/appearance.dart';
import 'package:odometrix/app/design/icons.dart';
import 'package:odometrix/app/installation.dart';
import 'package:odometrix/app/platform/page_memory.dart' as page;
import 'package:odometrix/app/platform/pdf_memory.dart' as pdf;
import 'package:odometrix/app/sheet.dart';
import 'package:odometrix/core/api/generated/odometrix_api.dart' show MeterChange, OdometrixApi, Reminder, SavedRepeat;
import 'package:odometrix/core/api/transport.dart';
import 'package:odometrix/core/clock.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/core/storage/attachment_store.dart';
import 'package:odometrix/core/storage/file_store.dart';
import 'package:odometrix/core/storage/local_store.dart';
import 'package:odometrix/core/sync/attachment_api.dart';
import 'package:odometrix/core/sync/record_api.dart';
import 'package:odometrix/core/sync/sync_engine.dart';
import 'package:odometrix/features/auth/presentation/auth_controller.dart';
import 'package:odometrix/features/care/domain/completion.dart';
import 'package:odometrix/features/care/domain/recurrence.dart';
import 'package:odometrix/features/history/domain/vehicle_distance.dart';
import 'package:odometrix/features/statistics/domain/stats_period.dart' show CalendarDate;
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// A vehicle as the server answers it, with only what every vehicle has unless [more] says otherwise.
Map<String, Object?> vehicle(
  String id,
  String name, {
  String type = 'car',
  String powertrain = 'combustion',
  bool archived = false,
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'garage_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
  'name': name,
  'vehicle_class': type,
  'powertrain': powertrain,
  for (final text in ['make', 'model', 'license_plate', 'vin', 'notes', 'purchase_currency', 'sale_currency']) text: '',
  for (final value in [
    'year',
    'fuel_tank_litres',
    'battery_capacity_kwh',
    'purchased_at',
    'purchase_price',
    'purchase_odometer_km',
    'sold_at',
    'sale_price',
    'sale_odometer_km',
    'photo_version',
  ])
    value: null,
  'archived_at': archived ? '2026-12-28T03:00:00Z' : null,
  'created_at': '2026-12-01T03:00:00Z',
  'updated_at': '2026-12-01T03:00:00Z',
  ...more,
};

final avanza = vehicle('a', 'Avanza', more: {'year': 2022});
final xsr = vehicle('x', 'XSR 155', type: 'motorcycle');
final ioniq = vehicle('i', 'Ioniq 5', powertrain: 'battery_electric');
final outlander = vehicle('o', 'Outlander PHEV', powertrain: 'plug_in_hybrid');
final vario = vehicle('v', 'Vario 125', type: 'motorcycle', archived: true);

/// A reading as the server answers it.
Map<String, Object?> readingRecord(
  String clientId, {
  String vehicle = 'x',
  String at = '2026-12-14T01:20:00Z',
  String value = '18204.0',
  String unit = 'km',
  String? km,
  String change = 'none',
  String? end,
  String notes = '',
}) => {
  'id': 'server-$clientId',
  'garage_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
  'vehicle_id': vehicle,
  'client_id': clientId,
  'record_type': 'reading',
  'charging': null,
  'fuel': null,
  'expense': null,
  'note': null,
  'occurred_at': at,
  'description': '',
  'notes': notes,
  'total_amount': null,
  'currency': '',
  'author_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001',
  'version': 1,
  'created_at': at,
  'updated_at': at,
  'maintenance': null,
  'completes': null,
  'reading': {
    'entered_value': value,
    'entered_unit': unit,
    'odometer_km': km ?? value,
    'meter_change': change,
    'meter_end_value': end,
  },
};

/// A reminder as the server answers it. Without a date and a distance it is planned work.
Map<String, Object?> reminder(
  String id,
  String title, {
  String vehicle = 'x',
  String? date,
  String? km,
  String setAt = '2026-12-15T00:00:00Z',
  String? snoozed,
  String notes = '',
  int? every,
  String period = 'month',
  String? far,
  bool fixed = false,
  String? paused,
  int? warnDays,
  String? warnKm,
  Map<String, Object?>? payment,
}) => {
  'id': id,
  'garage_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
  'vehicle_id': vehicle,
  'client_id': 'client-$id',
  'title': title,
  'notes': notes,
  'due_date': date,
  'due_odometer': km == null ? null : {'entered_value': km, 'entered_unit': 'km', 'odometer_km': km, 'set_at': setAt},
  'repeat': every == null && far == null
      ? null
      : {
          'every': every,
          'period': every == null ? null : period,
          'distance': far == null ? null : {'entered_value': far, 'entered_unit': 'km'},
          'fixed': fixed,
          'anchor_date': date,
          'paused_at': paused,
        },
  'warn_days': warnDays,
  'warn_distance': warnKm == null ? null : {'entered_value': warnKm, 'entered_unit': 'km'},
  'payment': payment == null ? null : {'label': '', 'total_amount': null, 'currency': '', ...payment},
  'snoozed_until': snoozed,
  'completed_at': null,
  'version': 1,
  'created_at': '2026-12-15T00:00:00Z',
  'updated_at': '2026-12-15T00:00:00Z',
};

/// A file as the server answers it.
Map<String, Object?> attachment(
  String clientId,
  String name, {
  String vehicle = 'x',
  String? record,
  int size = 1024,
}) => {
  'client_id': clientId,
  'vehicle_id': vehicle,
  'record_client_id': record,
  'kind': name.endsWith('.pdf') ? 'pdf' : 'image',
  'name': name,
  'size': size,
  'author_id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001',
  'created_at': '2026-12-14T01:20:00Z',
};

/// The start of a PDF is all the app looks at.
final smallPdf = Uint8List.fromList(ascii.encode('%PDF-1.7 synthetic invoice 4471'));

/// What a file picker hands over.
page.PickedFile picked(String name, Uint8List bytes) => (name: name, size: bytes.length, bytes: bytes);

/// The API's way to write a time on this device's clock, so pages look the same in every time zone.
String local(int month, int day, int hour, int minute) =>
    DateTime(2026, month, day, hour, minute).toUtc().toIso8601String();

/// Leave a reading behind that never reached the server.
Future<void> saveOffline(FakeStorage storage, String km, {String vehicle = 'x', String notes = ''}) async {
  final store = LocalStore(storage.open, '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001');
  await store.addReading(
    NewReading(
      clientId: 'mine',
      garageId: '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
      vehicleId: vehicle,
      occurredAt: DateTime(2026, 12, 29, 14, 5),
      value: Decimal.parse(km),
      unit: DistanceUnit.km,
      km: Decimal.parse(km),
      notes: notes,
    ),
  );
  await store.close();
}

/// The engine that syncs [store], without any screens.
SyncEngine syncEngine(LocalStore store, FakeStorage storage, Dio dio, {AttachmentStore? attachments}) {
  final api = OdometrixApi(dio);
  return SyncEngine(
    store,
    RecordApi(api, dio),
    attachments ?? AttachmentStore(store, storage.openFiles('sari'), budget: 1000),
    AttachmentApi(api),
  );
}

/// Browser storage for the tests: real SQLite in memory. It outlives a reload and can break.
class FakeStorage {
  final _files = <String, sqlite.Database>{};

  /// The browser has no safe storage at all.
  bool missing = false;

  /// Every change fails when it is committed, as on a full device.
  bool full = false;

  /// Attachment files by account, how old they are, and how many bytes still fit.
  final files = <String, Map<String, Uint8List>>{};
  Duration fileAge = Duration.zero;
  int? room;

  /// Everything the browser keeps outside the database.
  List<Uint8List> get allFiles => [for (final folder in files.values) ...folder.values];

  FileStore openFiles(String accountId) => _FakeFiles(this, files[accountId] ??= {});

  /// The next commit reaches storage, but its answer does not reach the app.
  bool loseAnswer = false;
  int opened = 0;

  /// How many more times another page still holds the file.
  int held = 0;

  /// The app is killed after this many more changes, wherever it is then.
  int? changesLeft;

  void _change() {
    final left = changesLeft;
    if (left == null) return;
    if (left == 0) {
      // SQLite undoes what a dead connection had not committed.
      for (final file in _files.values) {
        if (!file.autocommit) file.execute('ROLLBACK');
      }
      throw StateError('killed');
    }
    changesLeft = left - 1;
  }

  Map<String, sqlite.Database> get databases => _files;
  Iterable<String> get names => _files.keys;

  /// SQLite's own word for how carefully it flushes.
  int get synchronous => _files.values.single.select('PRAGMA synchronous').single.values.single! as int;

  /// Put a file here as an earlier version of the app left it.
  void plant(String name, String script) => _files[name] = sqlite.sqlite3.openInMemory()..execute(script);

  /// What a restarted app would find.
  List<Map<String, Object?>> rows([String table = 'local_records']) => [
    for (final file in _files.values) ...file.select('SELECT * FROM $table').map((row) => {...row}),
  ];

  /// The database [name] as an earlier release left it.
  sqlite.Database earlier(String name) => _files[name] = sqlite.sqlite3.openInMemory();

  Future<QueryExecutor> open(String name) async {
    if (missing) throw const StorageUnavailable('test');
    opened++;
    final file = _files[name] ??= sqlite.sqlite3.openInMemory();
    return DatabaseConnection(
      NativeDatabase.opened(file, closeUnderlyingOnClose: false).interceptWith(_Faults(this)),
      closeStreamsSynchronously: true,
    );
  }
}

class _FakeFiles implements FileStore {
  _FakeFiles(this._storage, this._folder);
  final FakeStorage _storage;
  final Map<String, Uint8List> _folder;

  @override
  Future<void> write(String name, Uint8List bytes) async {
    if (_storage.missing) throw const StorageUnavailable('test');
    final room = _storage.room;
    if (room != null && _storage.allFiles.fold(bytes.length, (sum, file) => sum + file.length) > room) {
      throw StateError('QuotaExceededError');
    }
    _folder[name] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> read(String name) async => _folder[name];
  @override
  Future<void> delete(String name) async => _folder.remove(name);
  @override
  Future<List<String>> olderThan(Duration age) async => _storage.fileAge >= age ? [..._folder.keys] : const [];
}

class _Faults extends QueryInterceptor {
  _Faults(this._storage);
  final FakeStorage _storage;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) {
    if (_storage.held > 0) {
      _storage.held--;
      throw sqlite.SqliteException(extendedResultCode: 10, message: 'disk I/O error');
    }
    return super.ensureOpen(executor, _WatchedUser(user, _storage, this));
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) {
    _storage._change();
    return super.runCustom(executor, statement, args);
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    // Drift rolls back by itself after this.
    if (_storage.full) throw StateError('disk I/O error');
    await inner.send();
    if (_storage.loseAnswer) {
      _storage.loseAnswer = false;
      throw StateError('the worker is gone');
    }
  }
}

/// Lets the faults reach the statements that create the tables, and the gap behind them.
class _WatchedUser implements QueryExecutorUser {
  _WatchedUser(this._user, this._storage, this._faults);
  final QueryExecutorUser _user;
  final FakeStorage _storage;
  final _Faults _faults;

  @override
  int get schemaVersion => _user.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {
    await _user.beforeOpen(executor.interceptWith(_faults), details);
    // Drift writes the schema version next.
    _storage._change();
  }
}

const password = 'synthetic-Passphrase-42';

/// A signed-in device as the server lists it. Times without a zone are local, so that goldens look
/// the same everywhere.
Map<String, Object?> device(
  String id,
  String label, {
  String method = 'password',
  bool current = false,
  bool shared = false,
  String seen = '2026-12-29T14:05:00',
}) => {
  'id': id,
  'method': method,
  'device_label': label,
  'is_shared_device': shared,
  'is_current': current,
  'established_at': '2026-12-01T09:00:00',
  'last_seen_at': seen,
  'expires_at': '2027-01-28T14:05:00',
};

/// Behaves like the Django endpoints, including the CSRF token that changes at sign-in.
class FakeServer implements HttpClientAdapter {
  FakeServer({
    this.signedIn = false,
    this.mode = 'local',
    this.method = 'password',
    List<Map<String, Object?>> vehicles = const [],
    List<Map<String, Object?>> records = const [],
  }) : vehicles = [...vehicles],
       records = [...records];

  /// Every attachment with the bytes behind it, the ones that were removed, and each upload that
  /// arrived as its ID, its fields and its size.
  List<Map<String, Object?>> attachments = [];
  final contents = <String, Uint8List>{};
  final removedAttachments = <String>[];
  final uploads = <({String id, Map<String, String> fields, int size})>[];

  /// Every export that was asked for, and what each one holds. Headings alone mean no match.
  final exports = <Uri>[];
  String exported = '"Date"\r\n"2026-12-28"\r\n';

  /// Only the attachment calls fail.
  bool attachmentsReachable = true;

  /// Everything still to do, and what is done.
  List<Map<String, Object?>> reminders = [];
  final finished = <String>[];

  /// Reminders that a record completed, by ID, and whether devices still have to hear of a change.
  final completed = <String, Map<String, Object?>>{};
  bool _remindersMoved = false;

  /// Every record, and how often a reading arrived.
  List<Map<String, Object?>> records;
  final removedRecords = <String>[];
  final cursors = <String?>[];
  final changePages = <String?, Map<String, Object?>>{};
  final readings = <Map<String, Object?>>[];

  /// Only the record calls fail, or only the vehicle calls.
  bool recordsReachable = true, vehiclesReachable = true;

  /// How long a personal device may open its copies, and when the timeline was counted.
  int offlineSeconds = 30 * 24 * 3600;
  DateTime countedAt = DateTime(2026, 12, 29, 14, 5);

  bool signedIn, reachable = true;
  String mode;

  /// How the current session began.
  String method;

  /// Whether the last proof of who is there is recent enough, and how to give a new one.
  bool proven = true;
  bool? hasPassword;
  bool linked = false;

  /// What the last sign-in said about the device.
  bool? sharedDevice;

  /// The one recovery link that works.
  String? recoveryToken;
  List<Map<String, Object?>> sessions = [
    device('s1', 'Chrome on Android', current: true),
    device('s2', 'Firefox on Linux', shared: true),
    device('s3', 'Safari on iPhone', seen: '2026-12-27T08:12:00'),
  ];
  String providerName = 'Pocket ID';
  bool providerReachable = true;

  /// What the administrator decided for everybody.
  Map<String, Object?> installation = {'default_language': null, 'offline_days': 30, 'attachment_max_mb': 15};

  /// What the signed-in account wants to hear about, and each change it sent.
  Map<String, Object?> notifications = {
    'count_in_app': true,
    'all_vehicles': true,
    'vehicle_ids': <Object?>[],
    'odometer_days': null,
    'odometer_from': null,
    'ntfy_available': true,
    'ntfy_server': 'https://ntfy.example.com',
    'ntfy_enabled': false,
    'ntfy_topic': '',
    'ntfy_failing': false,
    'language': 'en',
    'time_zone': 'UTC',
  };
  final notificationChanges = <Map<String, Object?>>[];

  /// Where the last provider sign-in should end.
  String? returnTo;
  int _token = 0;
  Map<String, Object?> user = {
    'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001',
    'username': 'sari',
    'display_name': 'Sari Wulandari',
    'email': '',
    'is_administrator': true,
  };
  Map<String, Object?> garage = {
    'id': '3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0002',
    'name': 'My garage',
    'currency': 'IDR',
    'currency_locked': false,
    'is_personal': true,
    'role': 'owner',
  };

  /// Every vehicle, and the photo behind each one that has any.
  List<Map<String, Object?>> vehicles;
  final photos = <String, Uint8List>{};

  /// What to answer instead, by "METHOD last/segment", once.
  final refusals = <String, (int, Map<String, Object?>)>{};

  /// Requests that take effect although their answer gets lost, once.
  final lostAnswers = <String>{};
  final bodies = <String, Object?>{};
  final _submissions = <String, String>{};

  /// Only the garage call fails, as when the connection drops just after the session answer.
  bool garageReachable = true;
  final requests = <String>[];

  /// Holds the next answers back, to look at a screen while it waits.
  Completer<void>? gate;

  /// Another tab signed in, so this tab's token is stale.
  void replaceToken() => _token++;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add('${options.method} ${options.path}');
    final raw = [
      if (body != null)
        await for (final chunk in body) ...chunk,
    ];
    final sent = utf8.decode(raw, allowMalformed: true);
    await gate?.future;
    if (!reachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
    if (options.method != 'GET' && options.headers['X-CSRFToken'] != 'token-$_token') {
      return _error(403, 'csrf_failed');
    }
    switch (options.path) {
      case '/api/v1/auth/session/':
        return _session();
      case '/api/v1/installation/':
        return _json(200, installation);
      case '/api/v1/notifications/preferences/' || '/api/v1/notifications/topic/' when !signedIn:
        return _error(401, 'not_authenticated');
      case '/api/v1/notifications/preferences/':
        if (refusals.remove('${options.method} notifications') case (final status, final body)?) {
          return _json(status, body);
        }
        if (options.method == 'PATCH') {
          final changes = jsonDecode(sent) as Map<String, Object?>;
          notificationChanges.add(changes);
          final on = changes['ntfy_enabled'] ?? notifications['ntfy_enabled'];
          notifications = {
            ...notifications,
            ...changes,
            'ntfy_topic': on == true ? 'odometrix_k3v7x2q6m4c2t5wa' : '',
            if (changes.containsKey('odometer_days'))
              'odometer_from': changes['odometer_days'] == null ? null : '2026-12-29',
          };
        }
        return _json(200, notifications);
      case '/api/v1/notifications/topic/':
        notifications = {...notifications, 'ntfy_topic': 'odometrix_new4x2q6m4c2t5wa'};
        return _json(200, notifications);
      case '/api/v1/auth/login/':
        if (mode == 'oidc') return _error(403, 'password_sign_in_disabled');
        final {'username': name, 'password': secret, 'shared_device': shared} =
            jsonDecode(sent) as Map<String, Object?>;
        if (name != user['username'] || secret != password) return _error(401, 'invalid_credentials');
        sharedDevice = shared as bool?;
        signedIn = true;
        method = 'password';
        _token++;
        return _session();
      case '/api/v1/auth/oidc/login/':
        if (mode == 'local') return _error(403, 'oidc_sign_in_disabled');
        if (!providerReachable) return _error(503, 'provider_unavailable');
        final body = jsonDecode(sent) as Map<String, Object?>;
        returnTo = body['return_to'] as String?;
        sharedDevice = body['shared_device'] as bool?;
        return _json(200, {'authorization_url': 'https://id.example/authorize?state=s'});
      case '/api/v1/auth/oidc/reauthenticate/':
        if (!providerReachable) return _error(503, 'provider_unavailable');
        returnTo = (jsonDecode(sent) as Map<String, Object?>)['return_to'] as String?;
        return _json(200, {'authorization_url': 'https://id.example/authorize?prompt=login'});
      case '/api/v1/auth/reauthenticate/':
        if ((jsonDecode(sent) as Map<String, Object?>)['password'] != password) {
          return _error(401, 'invalid_credentials');
        }
        proven = true;
        return _session();
      case '/api/v1/auth/recovery/':
        final offered = (jsonDecode(sent) as Map<String, Object?>)['token'];
        if (recoveryToken == null || offered != recoveryToken) return _error(403, 'recovery_link_invalid');
        recoveryToken = null;
        signedIn = true;
        method = 'recovery';
        _token++;
        return _session();
      case '/api/v1/auth/password/':
        if (!proven) return _error(403, 'reauthentication_required');
        final body = jsonDecode(sent) as Map<String, Object?>;
        bodies['password'] = body;
        if (body['new_password'].toString().length < 12) {
          return _json(400, {
            'code': 'invalid',
            'detail': 'Some fields need attention.',
            'field_errors': {
              'new_password': ['This password is too short.'],
            },
          });
        }
        if (body['revoke_others'] == true) sessions = [sessions.first];
        _token++;
        return _session();
      case '/api/v1/auth/sessions/':
        return signedIn ? _json(200, {'sessions': sessions}) : _error(401, 'not_authenticated');
      case '/api/v1/auth/sessions/revoke-others/':
        if (!proven) return _error(403, 'reauthentication_required');
        sessions = [sessions.first];
        return _json(204, null);
      case '/api/v1/auth/logout/':
        final both = (jsonDecode(sent) as Map<String, Object?>)['include_provider'] == true;
        final leaves = signedIn && method == 'oidc' && both;
        signedIn = false;
        return _session({'logout_url': leaves ? 'http://localhost/auth/provider-logout' : null});
      case '/api/v1/me/':
        return signedIn ? _json(200, user) : _error(401, 'not_authenticated');
      case '/api/v1/garages/':
        if (!garageReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
        if (!signedIn) return _error(401, 'not_authenticated');
        return _json(200, {
          'personal_garage': garage,
          'garages': [garage],
        });
    }
    if (options.uri.pathSegments
        case ['api', 'v1', 'garages', final garageId, ''] || ['api', 'v1', 'garages', final garageId]
        when garageId == garage['id']) {
      if (!garageReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
      if (!signedIn) return _error(401, 'not_authenticated');
      if (options.method == 'GET') return _json(200, garage);
      if (options.method == 'PATCH') {
        if (refusals.remove('PATCH garage') case (final status, final body)?) return _json(status, body);
        if (garage['role'] != 'owner') return _error(403, 'permission_denied');
        final body = jsonDecode(sent) as Map<String, Object?>;
        final nextName = body.containsKey('name') ? (body['name'] as String? ?? '').trim() : garage['name']! as String;
        final nextCurrency = body.containsKey('currency')
            ? body['currency'] as String? ?? ''
            : garage['currency']! as String;
        if (nextName.isEmpty || nextName.runes.length > 80) {
          return _json(400, {
            'code': 'invalid',
            'detail': 'Some fields need attention.',
            'field_errors': {
              'name': ['Invalid name.'],
            },
          });
        }
        if (!RegExp(r'^[A-Z]{3}$').hasMatch(nextCurrency) || nextCurrency == 'ZZZ') {
          return _json(400, {
            'code': 'invalid',
            'detail': 'Some fields need attention.',
            'field_errors': {
              'currency': ['Invalid currency.'],
            },
          });
        }
        if (nextCurrency != garage['currency'] && garage['currency_locked'] == true) {
          return _error(409, 'currency_locked');
        }
        garage = {...garage, 'name': nextName, 'currency': nextCurrency};
        return _json(200, garage);
      }
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'vehicles', ...final rest]
        when garageId == garage['id']) {
      if (!signedIn) return _error(401, 'not_authenticated');
      if (!vehiclesReachable) return _error(500, 'server_error');
      final parts = rest.where((part) => part.isNotEmpty).toList();
      final short = '${options.method} ${parts.length > 1 ? parts.last : 'vehicle'}';
      if (refusals.remove(short) case (final status, final body)?) return _json(status, body);
      final answer = _vehicles(options, parts, sent);
      if (lostAnswers.remove(short)) {
        throw DioException.connectionError(requestOptions: options, reason: 'the answer was lost');
      }
      return answer;
    }
    if (options.uri.pathSegments case ['api', 'v1', 'auth', 'sessions', final id, '']) {
      if (!proven) return _error(403, 'reauthentication_required');
      if (!sessions.any((session) => session['id'] == id)) return _error(404, 'not_found');
      sessions = [...sessions.where((session) => session['id'] != id)];
      return _json(204, null);
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'attachments', ...final rest]
        when garageId == garage['id']) {
      if (!attachmentsReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
      if (!signedIn) return _error(401, 'not_authenticated');
      final short = '${options.method} attachment';
      if (rest.first.isNotEmpty && options.method == 'PUT') {
        uploads.add((id: rest.first, fields: _fields(sent), size: raw.length));
      }
      if (refusals.remove(short) case (final status, final body)?) return _json(status, body);
      final answer = _attachments(options.method, rest, latin1.decode(raw));
      if (lostAnswers.remove(short)) {
        throw DioException.connectionError(requestOptions: options, reason: 'the answer was lost');
      }
      return answer;
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'exports', final kind, '']
        when garageId == garage['id']) {
      exports.add(options.uri);
      if (refusals.remove('GET export') case (final status, final body)?) return _json(status, body);
      if (!signedIn) return _error(401, 'not_authenticated');
      if (kind != 'history' && kind != 'stats') return _error(404, 'not_found');
      return ResponseBody.fromString(
        '\ufeff$exported',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/csv; charset=utf-8'],
        },
      );
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'changes', '']
        when garageId == garage['id']) {
      final cursor = options.uri.queryParameters['cursor'];
      cursors.add(cursor);
      if (!signedIn) return _error(401, 'not_authenticated');
      if (!recordsReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
      if (changePages.isNotEmpty && !changePages.containsKey(cursor)) return _error(410, 'cursor_expired');
      final archived = {
        for (final entry in vehicles)
          if (entry['archived_at'] != null) entry['id'],
      };
      return _json(200, {
        'garage_id': garageId,
        'cursor': 'page-${cursors.length}',
        'more': false,
        'vehicles_changed': false,
        'reminders_changed': _remindersMoved,
        'records': [
          for (final record in records)
            if (!archived.contains(record['vehicle_id'])) record,
        ],
        'removed_records': removedRecords,
        'files': {'attachments': attachments, 'removed': removedAttachments},
        ...?changePages[cursor],
      });
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'reminders', ...final rest]
        when garageId == garage['id']) {
      if (!signedIn) return _error(401, 'not_authenticated');
      final parts = rest.where((part) => part.isNotEmpty).toList();
      final short = '${options.method} ${parts.length > 1 ? parts.last : 'reminder'}';
      if (refusals.remove(short) case (final status, final body)?) return _json(status, body);
      final answer = _reminders(options, parts, sent);
      if (lostAnswers.remove(short)) {
        throw DioException.connectionError(requestOptions: options, reason: 'the answer was lost');
      }
      return answer;
    }
    if (options.uri.pathSegments case ['api', 'v1', 'garages', final garageId, 'records', ...final rest]
        when garageId == garage['id']) {
      if (!recordsReachable) throw DioException.connectionError(requestOptions: options, reason: 'offline');
      if (!signedIn) return _error(401, 'not_authenticated');
      if (options.method == 'GET' && rest.first == 'summary') return _json(200, _summary());
      if (options.method == 'GET') {
        final query = options.uri.queryParameters;
        final archived = {
          for (final entry in vehicles)
            if (entry['archived_at'] != null) entry['id'],
        };
        return _json(200, {
          'records': [
            for (final record in records)
              if ((query['vehicle_id'] ?? record['vehicle_id']) == record['vehicle_id'] &&
                  (query['active_only'] != 'true' || !archived.contains(record['vehicle_id'])))
                record,
          ],
        });
      }
      if (options.method == 'PUT' || options.method == 'DELETE') {
        final current = records.where((r) => r['id'] == rest.first).firstOrNull;
        if (current == null) return _error(404, 'not_found');
        if (options.uri.queryParameters['version'] != '${current['version']}') return _error(409, 'stale_record');
        records.remove(current);
        _reopen(current);
        if (options.method == 'DELETE') return _json(204, null);
        final data = jsonDecode(sent) as Map<String, Object?>;
        final input = data[current['record_type']]! as Map<String, Object?>;
        if (current['record_type'] == 'reading') {
          _reading(input);
        } else {
          final observation = input['reading'] as Map<String, Object?>?;
          records.insert(0, {
            ...current,
            ...input,
            'reading': observation == null
                ? null
                : {
                    ...observation,
                    'odometer_km': observation['entered_value'],
                    'meter_change': 'none',
                    'meter_end_value': null,
                  },
          });
        }
        records.first['version'] = (current['version']! as int) + 1;
        final keeps = input.containsKey('completes') ? input['completes'] : _named(current['completes']);
        records.first['completes'] = _complete(records.first, keeps as Map<String, Object?>?);
        return _json(200, records.first);
      }
      final short = 'POST ${rest.first}';
      final body = jsonDecode(sent) as Map<String, Object?>;
      if (rest.first == 'charging') {
        bodies['charging'] = body;
      } else {
        readings.add(body);
      }
      if (refusals.remove(short) case (final status, final body)?) return _json(status, body);
      final answer = rest.first == 'charging' ? _charging(body) : _reading(body);
      if (lostAnswers.remove(short)) {
        throw DioException.connectionError(requestOptions: options, reason: 'the answer was lost');
      }
      return answer;
    }
    return _error(404, 'not_found');
  }

  ResponseBody _reminders(RequestOptions options, List<String> parts, String sent) {
    final body = sent.isEmpty ? const <String, Object?>{} : jsonDecode(sent) as Map<String, Object?>;
    Map<String, Object?>? due(Map<String, Object?>? before) => switch (body['due_odometer']) {
      final Map<String, Object?> entered => {
        'set_at': DateTime.utc(2026, 12, 29).toIso8601String(),
        ...?before?['due_odometer'] as Map<String, Object?>?,
        ...entered,
        'odometer_km': entered['entered_value'],
      },
      _ => null,
    };
    // What is left out is cleared, and a schedule counts from the last time if that was sent.
    Map<String, Object?> written(Map<String, Object?>? before) {
      final repeat = body['repeat'] as Map<String, Object?>?, last = body['last_done'] as Map<String, Object?>?;
      final old = before?['repeat'] as Map<String, Object?>?;
      final values = {
        'title': body['title'],
        'notes': body['notes'],
        'due_date': body['due_date'],
        'due_odometer': due(before),
        'warn_days': body['warn_days'],
        'warn_distance': body['warn_distance'],
        'payment': switch (body['payment']) {
          final Map<String, Object?> payment => {'total_amount': null, ...payment},
          _ => null,
        },
        'repeat': repeat == null
            ? null
            : {
                'every': null,
                'period': null,
                'distance': null,
                ...repeat,
                'anchor_date': last?['date'] ?? body['due_date'],
                'paused_at': old?['paused_at'],
              },
      };
      if (last == null) return values;
      final rule = Rule.saved(SavedRepeat.fromJson(values['repeat']! as Map<String, Object?>))!;
      final read = last['odometer'] as Map<String, Object?>?, at = DateTime.parse(last['at']! as String);
      final mark = rule.nextMark(
        read == null
            ? null
            : Mark(
                Decimal.parse(read['entered_value']! as String),
                DistanceUnit.values.byName(read['entered_unit']! as String),
                at,
              ),
      );
      return {
        ...values,
        'due_date': rule.nextDate(CalendarDate.parse(last['date']! as String))?.iso,
        'due_odometer': mark == null
            ? null
            : {
                'entered_value': '${mark.value}',
                'entered_unit': mark.unit.name,
                'odometer_km': '${mark.unit.toKm(mark.value).round(scale: 1)}',
                'set_at': last['at'],
              },
      };
    }

    if (parts.isEmpty && options.method == 'GET') {
      final active = {
        for (final entry in vehicles)
          if (entry['archived_at'] == null) entry['id'],
      };
      return _json(200, {
        'reminders': [
          for (final row in reminders)
            if (active.contains(row['vehicle_id'])) row,
        ],
      });
    }
    if (parts.isEmpty) {
      final known = reminders.where((row) => row['client_id'] == body['client_id']).firstOrNull;
      if (known != null) return known['title'] == body['title'] ? _json(200, known) : _error(409, 'conflict');
      bodies['reminder'] = body;
      final added = {
        ...reminder('new-${reminders.length + 1}', '', vehicle: body['vehicle_id']! as String),
        ...written(null),
        'client_id': body['client_id'],
      };
      reminders = [...reminders, added];
      return _json(201, added);
    }
    final at = reminders.indexWhere((row) => row['id'] == parts.first);
    if (at < 0) return _error(404, 'not_found');
    final row = reminders[at], version = row['version']! as int;
    if (options.uri.queryParameters['version'] != '$version') return _error(409, 'stale_reminder');
    ResponseBody change(Map<String, Object?> values) {
      reminders = [...reminders]..[at] = {...row, ...values, 'version': version + 1};
      return _json(200, reminders[at]);
    }

    switch ((options.method, parts.skip(1).firstOrNull)) {
      case ('PUT', _):
        bodies['reminder'] = body;
        final moved = written(row);
        final same = moved['due_date'] == row['due_date'] && '${moved['due_odometer']}' == '${row['due_odometer']}';
        return change({...moved, if (!same) 'snoozed_until': null});
      case ('POST', 'snooze'):
        return change({'snoozed_until': body['until']});
      case ('POST', 'pause'):
        final repeat = row['repeat'] as Map<String, Object?>?;
        if (repeat == null) return _error(400, 'invalid');
        return change({
          'repeat': {...repeat, 'paused_at': body['paused'] == true ? '2026-12-29T07:05:00Z' : null},
        });
      case ('POST', 'complete') when row['repeat'] != null:
        return _error(400, 'invalid');
    }
    reminders = [...reminders]..removeAt(at);
    if (options.method == 'DELETE') return _json(204, null);
    finished.add(parts.first);
    return _json(200, {...row, 'completed_at': '2026-12-29T07:05:00Z', 'version': version + 1});
  }

  static Map<String, Object?>? _named(Object? answered) => switch (answered) {
    {'done_on': final day, 'reminders': final List<Object?> rows} => {
      'done_on': day,
      'reminder_ids': [for (final row in rows) (row! as Map<String, Object?>)['reminder_id']],
    },
    _ => null,
  };

  /// Close what a record names, and let schedules go on, as Django does in the same transaction.
  Map<String, Object?>? _complete(Map<String, Object?> record, Map<String, Object?>? completes) {
    if (completes == null) return null;
    _remindersMoved = true;
    final readings = {
      for (final row in records)
        if (row['vehicle_id'] == record['vehicle_id'])
          if (row['reading'] case final Map<String, Object?> read)
            row['client_id']: (
              Observation(
                id: row['client_id']! as String,
                at: DateTime.parse(row['occurred_at']! as String),
                value: Decimal.parse(read['entered_value']! as String),
                unit: DistanceUnit.values.byName(read['entered_unit']! as String),
                change: MeterChange.fromJson(read['meter_change']),
              ),
              Mark(
                Decimal.parse(read['entered_value']! as String),
                DistanceUnit.values.byName(read['entered_unit']! as String),
                DateTime.parse(row['occurred_at']! as String),
              ),
            ),
    };
    final mine = readings[record['client_id']];
    return {
      'done_on': completes['done_on'],
      'reminders': [
        for (final id in (completes['reminder_ids']! as List<Object?>).cast<String>())
          () {
            final open = reminders.where((row) => row['id'] == id).firstOrNull;
            if (open == null) {
              final before = completed[id];
              return {
                'reminder_id': id,
                'title': before?['title'] ?? '',
                'outcome': before == null ? 'gone' : 'already_done',
              };
            }
            completed[id] = open;
            final next = nextOccurrence(
              Reminder.fromJson(open),
              doneOn: completes['done_on']! as String,
              reading: mine?.$1,
              mark: mine?.$2,
              distance: VehicleDistance.measure(readings.values.map((row) => row.$1)),
            );
            reminders = [
              ...reminders.where((row) => row != open),
              if (next != null) {...next.toJson(), 'version': 1},
            ];
            return {'reminder_id': id, 'title': open['title'], 'outcome': 'completed'};
          }(),
      ],
    };
  }

  /// A record that is gone or changed completes nothing.
  void _reopen(Map<String, Object?> record) {
    final completes = record['completes'] as Map<String, Object?>?;
    for (final row in (completes?['reminders'] as List<Object?>? ?? const []).cast<Map<String, Object?>>()) {
      final id = row['reminder_id']! as String;
      if (row['outcome'] != 'completed' || !completed.containsKey(id)) continue;
      _remindersMoved = true;
      reminders = [...reminders.where((other) => other['id'] != followingId(id)), completed.remove(id)!];
    }
  }

  Map<String, Object?> _summary() {
    final months = <(Object?, String), int>{};
    for (final record in records) {
      final at = DateTime.parse(record['occurred_at']! as String).toLocal();
      final key = (record['vehicle_id'], '${at.year}-${'${at.month}'.padLeft(2, '0')}');
      months[key] = (months[key] ?? 0) + 1;
    }
    return {
      'as_of': countedAt.toUtc().toIso8601String(),
      'time_zone': 'UTC',
      'months': [
        for (final MapEntry(key: (vehicle, month), value: count) in months.entries)
          {'vehicle_id': vehicle, 'month': month, 'records': count},
      ],
    };
  }

  static Map<String, String> _fields(String sent) => {
    for (final part in RegExp('name="([a-z_]+)"\r\n\r\n(.*)\r\n').allMatches(sent)) part[1]!: part[2]!,
  };

  ResponseBody _attachments(String method, List<String> rest, String sent) {
    if (rest.first.isEmpty) return _json(200, {'attachments': attachments, 'removed': removedAttachments});
    final id = rest.first;
    final known = attachments.where((file) => file['client_id'] == id).firstOrNull;
    switch (method) {
      case 'PUT':
        if (removedAttachments.contains(id)) return _error(410, 'attachment_removed');
        if (known != null) return _json(200, known);
        final fields = _fields(sent);
        final file = RegExp('filename="([^"]*)".*?\r\n\r\n', dotAll: true).firstMatch(sent)!;
        final bytes = latin1.encode(sent.substring(file.end, sent.indexOf('\r\n--', file.end)));
        contents[id] = bytes;
        final stored = attachment(
          id,
          file[1]!,
          vehicle: fields['vehicle_id']!,
          record: fields['record_client_id'],
          size: bytes.length,
        );
        attachments = [...attachments, stored];
        return _json(200, stored);
      case 'DELETE':
        attachments = [...attachments.where((file) => file['client_id'] != id)];
        contents.remove(id);
        if (!removedAttachments.contains(id)) removedAttachments.add(id);
        return _json(204, null);
      default:
        final bytes = contents[id];
        if (bytes == null) return _error(404, 'not_found');
        return ResponseBody.fromBytes(
          bytes,
          200,
          headers: {
            'content-type': ['application/octet-stream'],
          },
        );
    }
  }

  ResponseBody _charging(Map<String, Object?> body) {
    final known = records.where((record) => record['client_id'] == body['client_id']).firstOrNull;
    if (known != null) return _json(200, known);
    final reading = body['reading'] as Map<String, Object?>?;
    final record = {
      ...readingRecord(body['client_id']! as String),
      ...body,
      'record_type': 'charging',
      'reading': reading == null
          ? null
          : {...reading, 'odometer_km': reading['entered_value'], 'meter_change': 'none', 'meter_end_value': null},
    };
    records = [record, ...records];
    return _json(201, record);
  }

  ResponseBody _reading(Map<String, Object?> body) {
    final known = records.where((record) => record['client_id'] == body['client_id']).firstOrNull;
    if (known != null) return _json(200, known);
    if (body['maintenance'] != null || body['note'] != null || body['expense'] != null || body['fuel'] != null) {
      final reading = body['reading'] as Map<String, Object?>?;
      final type = body['note'] != null
          ? 'note'
          : body['expense'] != null
          ? 'expense'
          : body['fuel'] != null
          ? 'fuel'
          : 'maintenance';
      final visit = {
        ...readingRecord(body['client_id']! as String),
        ...body,
        'record_type': type,
        'reading': reading == null
            ? null
            : {...reading, 'odometer_km': reading['entered_value'], 'meter_change': 'none', 'meter_end_value': null},
      };
      if (body['total_amount'] != null || (body['currency'] is String && (body['currency']! as String).isNotEmpty)) {
        garage = {...garage, 'currency_locked': true};
      }
      records = [visit, ...records];
      visit['completes'] = _complete(visit, body['completes'] as Map<String, Object?>?);
      return _json(201, visit);
    }
    final value = Decimal.parse(body['entered_value']! as String);
    final km = body['entered_unit'] == 'km' ? value : (value * Decimal.parse('1.609344')).round(scale: 1);
    final record = readingRecord(
      body['client_id']! as String,
      vehicle: body['vehicle_id']! as String,
      at: body['occurred_at']! as String,
      value: value.toStringAsFixed(1),
      unit: body['entered_unit']! as String,
      km: km.toStringAsFixed(1),
      change: body['meter_change'] as String? ?? 'none',
      end: body['meter_end_value'] as String?,
      notes: body['notes'] as String? ?? '',
    );
    records = [record, ...records];
    return _json(201, record);
  }

  ResponseBody _vehicles(RequestOptions options, List<String> parts, String sent) {
    if (parts.isEmpty) {
      if (options.method == 'GET') {
        return _json(200, {
          'vehicles': [
            for (final entry in vehicles)
              if (entry['archived_at'] == null || options.uri.queryParameters['include_archived'] == 'true') entry,
          ],
        });
      }
      final body = jsonDecode(sent) as Map<String, Object?>;
      bodies['create'] = body;
      final submission = body.remove('submission_id')! as String;
      final known = _submissions[submission];
      if (known == null) {
        _submissions[submission] = 'new-${_submissions.length + 1}';
        vehicles = [...vehicles, vehicle(_submissions[submission]!, '', more: body)];
      }
      return _json(201, vehicles.firstWhere((entry) => entry['id'] == _submissions[submission]));
    }
    final at = vehicles.indexWhere((entry) => entry['id'] == parts.first);
    if (at < 0) return _error(404, 'not_found');
    ResponseBody change(Map<String, Object?> values) {
      vehicles = [...vehicles]..[at] = {...vehicles[at], ...values};
      return _json(200, vehicles[at]);
    }

    switch ((options.method, parts.skip(1).firstOrNull)) {
      case ('GET', 'photo'):
        final photo = photos[parts.first];
        if (photo == null) return _error(404, 'not_found');
        return ResponseBody.fromBytes(
          photo,
          200,
          headers: {
            'content-type': ['image/jpeg'],
          },
        );
      case ('PUT', 'photo'):
        photos[parts.first] = smallPhoto;
        return change({'photo_version': '3f0c4dfc-0f5e-4a56-9d5c-${'${requests.length}'.padLeft(12, '0')}'});
      case ('DELETE', 'photo'):
        photos.remove(parts.first);
        return change({'photo_version': null});
      case ('PATCH', null):
        final body = jsonDecode(sent) as Map<String, Object?>;
        bodies['edit'] = body;
        return change(body);
      case ('POST', 'archive'):
        return change({'archived_at': '2026-12-29T03:00:00Z'});
      case ('POST', 'unarchive'):
        return change({'archived_at': null});
    }
    if (!proven) return _error(403, 'reauthentication_required');
    vehicles = [...vehicles]..removeAt(at);
    return _json(204, null);
  }

  ResponseBody _session([Map<String, Object?> more = const {}]) => _json(200, {
    'auth_mode': mode,
    'csrf_token': 'token-$_token',
    'user': signedIn ? user : null,
    'session_method': signedIn ? method : null,
    'is_shared_device': signedIn && sharedDevice == true,
    'offline_access_seconds': signedIn && sharedDevice != true ? offlineSeconds : 0,
    'reauthenticated_at': signedIn ? '2026-12-29T07:00:00Z' : null,
    'recently_authenticated': signedIn && proven,
    'can_use_password': signedIn && (hasPassword ?? (method == 'password' && mode != 'oidc')),
    'can_use_provider': signedIn && mode != 'local' && (linked || method == 'oidc'),
    'oidc_provider_name': mode == 'local' ? null : providerName,
    ...more,
  });

  ResponseBody _error(int status, String code) =>
      _json(status, {'code': code, 'detail': code, 'field_errors': <String, Object?>{}});

  ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      'content-type': ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// A small sunset for the photo tests.
final smallPhoto = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAACAAAAAUEAIAAAAzY3RbAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGYk'
  'tHRP///////wlY99wAAAAHdElNRQfqDB0JHAWFRGJaAAAAJXRFWHRkYXRlOmNyZWF0ZQAyMDI2LTEyLTI5VDA5OjI4OjA1KzAwOjAw+O9DpgAA'
  'ACV0RVh0ZGF0ZTptb2RpZnkAMjAyNi0xMi0yOVQwOToyODowNSswMDowMImy+xoAAAAodEVYdGRhdGU6dGltZXN0YW1wADIwMjYtMTItMjlUMD'
  'k6Mjg6MDUrMDA6MDDep9rFAAAAYUlEQVRIx+2XsQ0AIAgENTE6tqs4gPb2sBSFxiEsyBmZgMs/8MRaW5szYCsV2cPMu40bAF1sgIxXQHZnAyhe'
  'AfoM8BXAA8AtVBS+hR64A3wLwQHoFsr0MMfPQnQL/X/AuQ4HEleavd4XVgAAAABJRU5ErkJggg==',
);

/// The name under which this browser keeps something for the account in [FakeServer].
String kept(String name) => '$name@3f0c4dfc-0f5e-4a56-9d5c-5b1a5b1f0001';

/// A made-up workshop receipt.
final receipt = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAJYAAADmAgMAAABKTZSwAAAADFBMVEVvZ137+fMqKCUAAAA7USVXAAACx0lEQVR42u2az2sTQRTHP9PMeFHISBO9'
  'evRQQfEa6ATsuVtI/spE3IK3BjqBePYgLd69CCk4RbCHnToeNslukt2aVpHazhzCZvLJm3nvfd+bzQ+I43rDACBrX2/nwLQOE731uSWsX2talheo'
  'H1ubORKx2iy0d7ZH3cao2xi59s72qCs5m2Tr1jKGklS4IWSkMhwfVS+qy+lfmShhDoGXFsDmXBWmSDwtSADwML9c3VsKDpMWNtLavfmSsuviFiDM'
  'rgLgKvfmepCge8ooEkCten6Veqf2vxeSvpHeqmOSh6OETQexTpcCoszDD4QXx1pNAcS+POw05XDVWtApHQemk7997Jpy7NYW1WiHaeFmheBAS7G8'
  'qCuqYb6LfVnvgrCLZm7dVZ4OHy8VyRrm8qYQ3mEBfMA4H9Yw4WDigcnsrNKHflcvF6BKagObpXdNSGrvoHykqqSnDpLeGhaOZj1zFgfheF8opEiw'
  'kHtkJ4scuQYUCimygP+I7SyeNm2pQ5cWXc52sI+w1Z6G0rzCZHUBWWoj53tUKAR4tZAH+O72qHOvFbIImjAAqp+obqGQ9fu3PBfBTlty/LpCIYnk'
  'bQLfL5speDMo95BiUTk+d3Jiv5Ef9yTVe/O7mfbOgHcAzlZiWtoTF5IUHZKyjFcwiXiJshqvLCCUqOwh5363qX3HgDcAo9173kP+8BCX8RC/Emv3'
  '2qrfmtXIQb9tVNKmV2HNmGURYor22cgfn3Px5OLywZcf+ezXT43PW6dPnx39hNMbu1DkVRmR1GK+1Nc3CYie6mxSizmz0d5ahTnxpgZrIc7mJ6BX'
  'TnRadr8Cs7bscrDYwMZVH4ax6m/XrbuPn+sjFrFbiYkYkH+JSSnRRiA1Rkq0EKUb9hi3iEUsYhH7i1h+wFX90jUfg2svGu523EwUUsQidh+x+v8S'
  'zL5NrcfC8DfWBpu0nTiAX8ZN2QLhU4zPAAAAAElFTkSuQmCC',
);

/// Start the app the way bootstrap() does: ask for the session, then draw.
Future<ProviderContainer> launch(
  WidgetTester tester,
  FakeServer server, {
  Size size = const Size(412, 844),
  ThemeMode theme = ThemeMode.dark,
  double textScale = 1,
  bool reducedMotion = false,
  String at = '/',
  List<Locale> device = const [Locale('en', 'US')],
  Map<String, String> saved = const {},
  FakeStorage? storage,
  DateTime? now,
  DateTime Function()? clock,
  bool? storageKept,
  int? cacheBudget,
  bool camera = true,
  List<Uint8List> pages = const [],
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  page.savedPreferences
    ..clear()
    ..addAll(saved);
  page.openedLinks.clear();
  page.visitedPages.clear();
  page.nextPhoto = null;
  page.nextFiles = const [];
  page.pickedWithCamera.clear();
  page.savedCopies.clear();
  page.canTakePhoto = camera;
  pdf.nextPdfPages = pages;
  page.onlineListeners.clear();
  page.storageKept = storageKept;
  page.storageRequests = 0;
  tester.platformDispatcher
    ..defaultRouteNameTestValue = at
    ..localesTestValue = device
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reducedMotion);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  final kept = storage ?? FakeStorage();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      dioProvider.overrideWithValue(Dio(BaseOptions(baseUrl: 'http://localhost'))..httpClientAdapter = server),
      openStorageProvider.overrideWithValue(kept.open),
      openFilesProvider.overrideWithValue(kept.openFiles),
      if (cacheBudget != null) cacheBudgetProvider.overrideWithValue(cacheBudget),
      if (now != null) clockProvider.overrideWithValue(() => now),
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
  );
  addTearDown(container.dispose);
  if (!saved.containsKey('theme')) container.read(appearanceProvider.notifier).choose(theme);
  await tester.runAsync(
    () => Future.wait([
      container.read(authControllerProvider.notifier).restore(),
      container.read(installationProvider.notifier).load(),
    ]),
  );
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const OdometrixApp()));
  await settle(tester);
  return container;
}

/// Let real async work such as Dio finish, then the animations it caused.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Settle as often as it takes for [done], for work with many steps. The test fails where it looks
/// next if that never comes.
Future<void> settleUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 20 && !done(); i++) {
    await settle(tester);
  }
}

/// Wait until every photo on the screen is decoded, however long that takes.
Future<void> showPhotos(WidgetTester tester) async {
  for (final photo in find.byType(Image, skipOffstage: false).evaluate().toList()) {
    await tester.runAsync(() => precacheImage((photo.widget as Image).image, photo));
  }
  await tester.pumpAndSettle();
}

Finder get usernameField => find.byType(TextField).first;
Finder get passwordField => find.byType(TextField).last;
Finder get signInButton => find.widgetWithText(TextButton, 'Sign in');

Finder get providerButton => find.widgetWithText(TextButton, 'Sign in with Pocket ID');

Future<void> enterCredentials(WidgetTester tester, {String name = 'sari', String secret = password}) async {
  await tester.enterText(usernameField, name);
  await tester.enterText(passwordField, secret);
  await tester.pump();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

Finder iconButton(SignalIcons icon) =>
    find.byWidgetPredicate((widget) => widget is RoundButton && widget.icon == icon, description: '$icon button');

Future<void> openSettings(WidgetTester tester) => tapVisible(tester, iconButton(SignalIcons.settings));

/// The browser's session history, driven by the same messages the web engine sends and receives.
class FakeBrowser {
  FakeBrowser(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method != 'routeInformationUpdated') return null;
      final arguments = call.arguments as Map<Object?, Object?>;
      final entry = (arguments['uri']! as String, arguments['state']);
      if (arguments['replace'] == true) {
        _entries[_at] = entry;
      } else {
        _entries.replaceRange(++_at, _entries.length, [entry]);
      }
      return null;
    });
    page.browserBack = () => unawaited(_go(-1));
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null);
      page.browserBack = null;
    });
  }

  final WidgetTester tester;
  final List<(String, Object?)> _entries = [('about:blank', null), ('/', null)];
  int _at = 1;

  String get address => _entries[_at].$1;
  int get length => _entries.length - 1;
  bool get left => _at == 0;

  Future<void> back() => _step(-1);
  Future<void> forward() => _step(1);

  Future<void> _step(int by) async {
    unawaited(_go(by));
    await settle(tester);
  }

  Future<void> _go(int by) async {
    _at += by;
    if (left) return;
    final (uri, state) = _entries[_at];
    const codec = JSONMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      codec.encodeMethodCall(MethodCall('pushRouteInformation', {'location': uri, 'state': state})),
      null,
    );
  }
}
