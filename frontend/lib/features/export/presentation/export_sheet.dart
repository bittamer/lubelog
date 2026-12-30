import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/appearance.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/platform/page.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../../garage/data/garage_repository.dart';
import '../../history/domain/history_filter.dart';
import '../../history/presentation/history_screen.dart' show recordTypeLabel;
import '../../statistics/domain/maintenance_stats.dart';
import '../../statistics/domain/stats_period.dart';
import '../../statistics/domain/stats_providers.dart';
import '../../statistics/presentation/stats_screen.dart' show statsTabLabel;
import '../../sync/domain/sync_controller.dart';
import '../../sync/presentation/sync_indicator.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../data/export_api.dart';
import '../domain/export_selection.dart';

enum _Kind { records, results, print }

enum _Outcome { saved, empty, offline, failed }

/// Takes what the page underneath shows out of the app: as a spreadsheet, and from History on paper.
/// The server makes both from its own records.
class ExportSheet extends ConsumerStatefulWidget {
  const ExportSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  ConsumerState<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<ExportSheet> {
  _Kind? _busy;
  _Outcome? _outcome;
  String _saved = '';

  bool get _ofStats => beneathSheet(widget.state) == Routes.stats;

  HistoryExport _history() {
    // A vehicle's own History has its address and keeps its filters to itself.
    final own = widget.state.pathParameters['id'];
    final filter = ref.watch(own == null ? historyFilterProvider : pageFilterProvider);
    final vehicle = own ?? filter.vehicleId ?? ref.watch(chosenVehicleProvider)?.id;
    return HistoryExport(filter, vehicleId: vehicle, now: ref.watch(clockProvider)());
  }

  StatsExport _stats() {
    final today = CalendarDate.fromDateTime(ref.watch(clockProvider)().toLocal());
    final tab = ref.watch(statsTabProvider);
    final bar = tab == StatsTab.maintenance ? ref.watch(selectedServiceBucketProvider) : null;
    final vehicle = ref.watch(chosenVehicleProvider);
    return (
      tab: tab,
      vehicleId: vehicle?.id,
      activeOnly: vehicle == null && ref.watch(statsActiveOnlyProvider),
      span: bar?.span ?? ref.watch(statsPeriodProvider).resolve(today),
      task: tab == StatsTab.maintenance ? ref.watch(maintenanceTaskProvider) : '',
    );
  }

  Future<void> _save(_Kind kind, String name, Future<Uint8List?> Function(String garageId) make) async {
    final account = ref.read(accountIdProvider);
    if (_busy != null || account == null) return;
    setState(() {
      _busy = kind;
      _outcome = null;
    });
    _Outcome outcome;
    try {
      final garage = await ref.read(personalGarageProvider(account).future);
      final file = await make(garage.id);
      if (!mounted) return;
      if (file != null) saveCopy(name, file, 'text/csv');
      outcome = file == null ? _Outcome.empty : _Outcome.saved;
      _saved = name;
    } on Object catch (error) {
      outcome = ApiFailure.from(error).code == ApiFailure.unreachable ? _Outcome.offline : _Outcome.failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _outcome = outcome;
    });
  }

  void _print(HistoryExport wanted) {
    final account = ref.read(accountIdProvider);
    final garage = account == null ? null : ref.read(personalGarageProvider(account)).value?.id;
    if (_busy != null || account == null) return;
    // A new tab has to open at once, or the browser takes it for an advertisement and blocks it.
    final offline = garage == null || ref.read(syncProvider(account)).problem == SyncProblem.unreachable;
    setState(() => _outcome = offline ? _Outcome.offline : null);
    if (offline) return;
    final theme = ref.read(appearanceProvider);
    openLink(
      ExportApi.printPage(
        garage,
        wanted,
        language: ref.read(languageProvider).languageCode,
        theme: theme == ThemeMode.system ? null : theme.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    state: widget.state,
    title: (strings) => _ofStats ? strings.exportStats : strings.exportHistory,
    builder: (context, strings, close) {
      final (:waiting, :refused, files: _, cached: _) = ref.watch(syncCountsProvider).value ?? noCounts;
      final content = _ofStats ? _statsContent(strings) : _historyContent(strings);
      return [
        FactPanel(facts: content.facts),
        const SizedBox(height: Space.md),
        if (waiting + refused > 0) ...[
          Notice(strings.exportWaiting(waiting + refused), tone: NoticeTone.information),
          const SizedBox(height: Space.md),
        ],
        switch (_outcome) {
          null => const SizedBox.shrink(),
          _Outcome.saved => _Said(SignalIcons.check, strings.exportSaved(_saved)),
          _Outcome.empty => _Said(SignalIcons.search, strings.exportEmpty),
          _Outcome.offline => _problem(strings.exportOffline),
          _Outcome.failed => _problem(strings.exportFailed),
        },
        ...content.actions,
        const SizedBox(height: Space.sm),
        Text(
          _ofStats ? '${strings.exportAsEntered} ${strings.exportWorkedOut}' : strings.exportAsEntered,
          style: sans(13, color: Signal.of(context).muted),
        ),
      ];
    },
  );

  static Widget _problem(String text) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Notice(text, tone: NoticeTone.problem),
  );

  Widget _action(_Kind kind, SignalIcons icon, String title, String hint, VoidCallback onPressed) => ActionRow(
    key: ValueKey('export-${kind.name}'),
    leading: icon,
    title: title,
    subtitle: _busy == kind ? Strings.of(context).exportWorking : hint,
    trailing: kind == _Kind.print ? SignalIcons.outside : SignalIcons.save,
    onPressed: onPressed,
  );

  String? _nameOf(String? vehicleId) =>
      (ref.watch(vehicleListProvider).value ?? const []).where((v) => v.id == vehicleId).firstOrNull?.name;

  static String _dates(Strings strings, Formats formats, String? start, String? end) => switch ((start, end)) {
    (final start?, final end?) when start == end => formats.date(start),
    (final start?, final end?) => strings.historyCustomRange(formats.date(start), formats.date(end)),
    (final start?, null) => strings.historyFromDate(formats.date(start)),
    (null, final end?) => strings.historyUntilDate(formats.date(end)),
    (null, null) => strings.dateRangeAll,
  };

  ({Map<String, String> facts, List<Widget> actions}) _historyContent(Strings strings) {
    final wanted = _history(), filter = wanted.filter;
    final formats = ref.watch(formatsProvider);
    final language = ref.watch(languageProvider).languageCode;
    final vehicle = _nameOf(wanted.vehicleId);
    final filters = [
      for (final type in filter.types) recordTypeLabel(type, strings),
      for (final category in filter.maintenanceCategories) visitKind(category, strings),
      for (final category in filter.expenseCategories) category.nameIn(strings),
      for (final tag in filter.tags) '#$tag',
      if (filter.hasFuelGrade) filter.fuelGrade!,
      if (filter.hasQuery) '“${filter.query.trim()}”',
    ];
    return (
      facts: {
        strings.historyTableVehicle: wanted.vehicleId == null ? strings.allVehicles : vehicle ?? strings.unknownVehicle,
        strings.exportDates: _dates(strings, formats, wanted.start, wanted.end),
        strings.filters: filters.isEmpty ? strings.exportNoFilters : filters.join(' · '),
      },
      actions: [
        _action(
          _Kind.records,
          SignalIcons.expense,
          strings.exportCsv,
          strings.exportCsvHint,
          () => _save(
            _Kind.records,
            exportName('history', vehicle: vehicle, start: wanted.start, end: wanted.end),
            (garage) => ref.read(exportApiProvider).history(garage, wanted, language),
          ),
        ),
        _action(_Kind.print, SignalIcons.print, strings.exportPrint, strings.exportPrintHint, () => _print(wanted)),
      ],
    );
  }

  ({Map<String, String> facts, List<Widget> actions}) _statsContent(Strings strings) {
    final wanted = _stats();
    final formats = ref.watch(formatsProvider);
    final language = ref.watch(languageProvider).languageCode;
    final units = ref.watch(unitsProvider);
    final vehicle = _nameOf(wanted.vehicleId);
    final start = wanted.span?.start.iso, end = wanted.span?.end.iso;
    void save(_Kind kind) {
      final results = kind == _Kind.results;
      _save(
        kind,
        exportName('${wanted.tab.name}${results ? '-results' : ''}', vehicle: vehicle, start: start, end: end),
        (garage) => ref.read(exportApiProvider).stats(garage, wanted, language, units, results: results),
      );
    }

    return (
      facts: {
        strings.historyTableVehicle: vehicle ?? strings.allVehicles,
        if (wanted.activeOnly) strings.filters: strings.statsActiveOnly,
        strings.exportDates: _dates(strings, formats, start, end),
        strings.stats: statsTabLabel(wanted.tab, strings),
        if (wanted.task.isNotEmpty)
          strings.visitTask: ref.watch(maintenanceStatsProvider(wanted.task)).tasks[wanted.task] ?? wanted.task,
      },
      actions: [
        _action(
          _Kind.records,
          SignalIcons.history,
          strings.exportRecords,
          strings.exportRecordsHint,
          () => save(_Kind.records),
        ),
        _action(
          _Kind.results,
          SignalIcons.stats,
          strings.exportResults,
          strings.exportResultsHint,
          () => save(_Kind.results),
        ),
      ],
    );
  }
}

/// How an export went, when nothing is wrong.
class _Said extends StatelessWidget {
  const _Said(this.icon, this.text);
  final SignalIcons icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            SignalIcon(icon, color: signal.action),
            Expanded(
              child: Text(text, style: sans(15, height: 1.45, color: signal.ink)),
            ),
          ],
        ),
      ),
    );
  }
}
