import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/semantics.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:web/web.dart' as web;

import 'capture_repository.dart';
import 'database.dart';
import 'test_hooks.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Builds the DOM accessibility tree so browser tests drive the real controls.
  SemanticsBinding.instance.ensureSemantics();

  final options = Uri.base.queryParameters;
  final policy = switch (options['storage']) {
    'indexeddb' => StoragePolicy.indexedDb,
    'drift-default' => StoragePolicy.driftDefault,
    _ => StoragePolicy.opfsOnly,
  };

  if (options['seedV1'] case final count?) {
    final (connection, storage) = await openStorage(policy);
    final legacy = LegacyV1Database(connection);
    await legacy.seed(int.parse(count));
    await legacy.close();
    runApp(
      MaterialApp(home: Text('Version 1 database seeded in ${storage.name}')),
    );
    return;
  }

  final repository = CaptureRepository(
    policy: policy,
    interruptMigration: options['interruptMigration'] == '1',
    reopenAfterFailure: options['reopen'] != '0',
  );
  Object? openError;
  try {
    await repository.open();
    await repository.sweepOrphans();
    installTestHooks(repository);
  } catch (error) {
    openError = error;
  }
  runApp(
    MaterialApp(
      title: 'Odometrix offline prototype',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF6A00),
          brightness: Brightness.dark,
        ),
      ),
      home: openError == null
          ? CapturePage(repository, autoSync: options['autosync'] != '0')
          : Scaffold(
              body: Center(
                child: Text(
                  'Saving is unavailable in this browser. $openError',
                ),
              ),
            ),
    ),
  );
}

class CapturePage extends StatefulWidget {
  const CapturePage(this.repository, {required this.autoSync, super.key});
  final CaptureRepository repository;
  final bool autoSync;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  static const _uuid = Uuid();
  late final _sync = SyncService(widget.repository);
  final _odometer = TextEditingController();
  final _note = TextEditingController();
  final _search = TextEditingController();
  late final JSFunction _onOnline = ((web.Event _) => _runSync().ignore()).toJS;
  Timer? _timer;

  String _draftId = _uuid.v4();
  ReceiptDraft? _receipt;
  bool _saving = false;
  bool _syncing = false;
  String _message = '';
  String _syncMessage = '';
  List<Entry> _entries = [];
  int? _pending;

  @override
  void initState() {
    super.initState();
    _refresh();
    if (widget.autoSync) {
      web.window.addEventListener('online', _onOnline);
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _runSync());
      _runSync();
    }
  }

  @override
  void dispose() {
    web.window.removeEventListener('online', _onOnline);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final List<Entry> entries;
    final int pending;
    try {
      entries = await widget.repository.history(search: _search.text);
      pending = (await widget.repository.pending()).length;
    } catch (_) {
      if (mounted) setState(() => _pending = null);
      return;
    }
    if (mounted) {
      setState(() {
        _entries = entries;
        _pending = pending;
      });
    }
  }

  Future<void> _pick(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _receipt = ReceiptDraft(
        _uuid.v4(),
        file.name,
        file.mimeType ?? 'application/octet-stream',
        bytes,
      );
    });
  }

  Future<void> _save() async {
    final odometer = int.tryParse(_odometer.text.trim());
    if (odometer == null || odometer < 0) {
      setState(() => _message = 'Enter the odometer reading in kilometres.');
      return;
    }
    setState(() {
      _saving = true;
      _message = '';
    });
    try {
      await widget.repository.save(
        Draft(
          id: _draftId,
          odometerKm: odometer,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          receipt: _receipt,
        ),
      );
      _message = 'Saved on this device. Waiting to sync.';
      _draftId = _uuid.v4();
      _odometer.clear();
      _note.clear();
      _receipt = null;
    } catch (error) {
      // The form and its id stay as they are so nothing has to be retyped.
      final cause = '$error'.split('\n').first;
      _message =
          'Not saved. This device could not store the entry. '
          '(${cause.length > 160 ? cause.substring(0, 160) : cause})';
    }
    if (mounted) setState(() => _saving = false);
    countFinishedSave();
    await _refresh();
    if (widget.autoSync) unawaited(_runSync());
  }

  Future<void> _runSync() async {
    if (_syncing || _saving) return;
    _syncing = true;
    try {
      final result = await _sync.run();
      _syncMessage = result.error == null
          ? 'Synchronized.'
          : 'Sync failed. Entries are kept on this device.';
    } catch (error) {
      _syncMessage = 'Sync failed. Entries are kept on this device.';
    } finally {
      _syncing = false;
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Offline capture prototype')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Storage: ${widget.repository.backend}'),
          const SizedBox(height: 12),
          TextField(
            controller: _odometer,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Odometer (km)'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => _pick(ImageSource.camera),
                child: const Text('Take receipt photo'),
              ),
              OutlinedButton(
                onPressed: () => _pick(ImageSource.gallery),
                child: const Text('Choose photo'),
              ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save reading'),
              ),
              TextButton(
                onPressed: _saving ? null : _runSync,
                child: const Text('Sync now'),
              ),
            ],
          ),
          if (_receipt case final receipt?) ...[
            Text('Receipt attached: ${receipt.bytes.length} bytes'),
            SizedBox(height: 120, child: Image.memory(receipt.bytes)),
          ],
          const SizedBox(height: 12),
          Text(_message),
          Text(
            _pending == null
                ? 'Saved entries are not readable yet.'
                : 'Pending: $_pending',
          ),
          Text(_syncMessage),
          TextField(
            controller: _search,
            onChanged: (_) => _refresh(),
            decoration: const InputDecoration(labelText: 'Search notes'),
          ),
          for (final entry in _entries)
            EntryTile(widget.repository, entry, key: ValueKey(entry.id)),
        ],
      ),
    );
  }
}

class EntryTile extends StatelessWidget {
  const EntryTile(this.repository, this.entry, {super.key});
  final CaptureRepository repository;
  final Entry entry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          '${entry.odometerKm} km · ${entry.state}'
          '${entry.note == null ? '' : ' · ${entry.note}'}',
        ),
      ),
      FutureBuilder(
        future: repository
            .attachmentsFor(entry.id)
            .then(
              (files) =>
                  files.isEmpty ? null : repository.files.read(files.first.id),
            ),
        builder: (_, snapshot) => switch (snapshot.data) {
          final bytes? => Image.memory(
            bytes,
            height: 64,
            semanticLabel: 'Receipt for ${entry.odometerKm} km',
          ),
          null => const SizedBox(height: 32),
        },
      ),
    ],
  );
}
