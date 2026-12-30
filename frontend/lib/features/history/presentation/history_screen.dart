import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/domain/charging.dart';
import '../../capture/domain/expense.dart';
import '../../capture/domain/maintenance.dart';
import '../../export/domain/export_selection.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/corrections.dart';
import '../domain/history_filter.dart';
import '../domain/timeline.dart';
import 'record_row.dart';

/// Saved records by month, newest first, for the chosen vehicle or all of them.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final chosen = ref.watch(chosenVehicleProvider);
    final filter = ref.watch(historyFilterProvider);
    final effectiveVehicleId = filter.vehicleId ?? chosen?.id;
    final allVehicles = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
    final names = {for (final vehicle in allVehicles) vehicle.id: vehicle.name};
    final gaps = _gapsOf(ref, effectiveVehicleId);
    final failed = {
      for (final gap in gaps)
        if (ref.watch(historyLoaderProvider(gap.vehicleId)).failed && names.containsKey(gap.vehicleId))
          names[gap.vehicleId]!,
    };
    final counted = ref.watch(historySummaryProvider).value?.asOf;
    return _Timeline(
      vehicleId: effectiveVehicleId,
      useSharedFilter: true,
      vehicleOverrideName: filter.vehicleId == null ? null : names[filter.vehicleId!],
      gaps: gaps,
      names: effectiveVehicleId == null ? names : const {},
      top: [
        for (final draft in ref.watch(correctionsProvider).value?.values ?? const <LocalRecord>[])
          if (effectiveVehicleId == null || draft.vehicleId == effectiveVehicleId)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: ActionButton(
                label: [
                  strings.reviewEdit,
                  ?names[draft.vehicleId],
                  ref.watch(formatsProvider).moment(draft.occurredAt),
                ].join(' · '),
                style: ActionStyle.outlined,
                onPressed: () => openRecord(context, draft.clientId),
              ),
            ),
        if (gaps.isNotEmpty && counted != null)
          _Aside('${strings.archivedOnDemand} ${strings.counted(ref.watch(formatsProvider).moment(counted))}'),
        for (final name in failed) _Message(strings.archivedLoadFailed(name), tone: NoticeTone.problem),
        if (effectiveVehicleId == null && ref.watch(historyUncountedProvider))
          _Message(strings.archivedUncounted, tone: NoticeTone.information),
      ],
    );
  }
}

/// The history of one vehicle at its own address, which is how an archived one shows its records.
class VehicleHistoryScreen extends StatelessWidget {
  const VehicleHistoryScreen({super.key, required this.vehicleId});
  final String vehicleId;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final vehicle = ref.watch(vehicleListProvider).value?.where((vehicle) => vehicle.id == vehicleId).firstOrNull;
      if (vehicle != null) return _VehicleHistory(vehicle, key: ValueKey(vehicle.id));
      return PageBody(
        children: [
          BackLink(Strings.of(context).vehicles, onPressed: () => context.go(Routes.vehicles)),
          VehicleFinder(vehicleId: vehicleId, builder: (_) => const SizedBox.shrink()),
        ],
      );
    },
  );
}

class _VehicleHistory extends ConsumerStatefulWidget {
  const _VehicleHistory(this.vehicle, {super.key});
  final Vehicle vehicle;

  @override
  ConsumerState<_VehicleHistory> createState() => _VehicleHistoryState();
}

class _VehicleHistoryState extends ConsumerState<_VehicleHistory> {
  String get _id => widget.vehicle.id;

  void _load() => ref.read(historyLoaderProvider(_id).notifier).load();

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final gaps = _gapsOf(ref, _id);
    final loading = ref.watch(historyLoaderProvider(_id));
    final counted = ref.watch(historySummaryProvider).value?.asOf;
    // Opening this page is asking for the records. So is a connection that returns while it is open.
    final known = ref.watch(timelineProvider).hasValue && ref.watch(historySummaryProvider).hasValue;
    final lacking = known && (counted == null || gaps.isNotEmpty);
    if (ref.watch(accountIdProvider) case final account?) {
      ref.listen(syncProvider(account), (before, now) {
        if (before?.syncing == true && !now.syncing && now.problem == null && lacking) _load();
      });
    }
    if (lacking && !loading.busy && !loading.failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final missing = gaps.fold(0, (sum, gap) => sum + gap.records);
    return _Timeline(
      vehicleId: _id,
      useSharedFilter: false,
      explained: loading.failed && lacking,
      gaps: gaps,
      names: const {},
      back: BackLink(widget.vehicle.name, onPressed: () => context.go(Routes.vehicle(_id))),
      top: [
        if (missing > 0)
          _Aside('${strings.recordsAway(missing)}. ${strings.counted(ref.watch(formatsProvider).moment(counted!))}'),
        if (loading.failed && lacking) ...[
          _Message(strings.recordsNotHere, tone: NoticeTone.problem),
          const SizedBox(height: Space.md),
          ActionButton(label: strings.tryAgain, style: ActionStyle.outlined, onPressed: _load),
        ],
      ],
    );
  }
}

List<HistoryGap> _gapsOf(WidgetRef ref, String? vehicleId) => [
  for (final gap in ref.watch(historyGapsProvider))
    if (vehicleId == null || gap.vehicleId == vehicleId) gap,
];

class _Timeline extends ConsumerStatefulWidget {
  const _Timeline({
    required this.vehicleId,
    required this.useSharedFilter,
    required this.gaps,
    required this.names,
    required this.top,
    this.back,
    this.vehicleOverrideName,
    this.explained = false,
  });

  /// Null for the whole garage.
  final String? vehicleId;

  /// True for the main `/history` destination (backed by [historyFilterProvider] and
  /// [historyScrollOffsetProvider]); false for per-vehicle archived history pages.
  final bool useSharedFilter;
  final String? vehicleOverrideName;
  final List<HistoryGap> gaps;

  /// Vehicle names for the rows. Empty when they all belong to one.
  final Map<String, String> names;
  final List<Widget> top;

  /// The way up, above the title.
  final Widget? back;

  /// Whether [top] already says why nothing is here.
  final bool explained;

  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends ConsumerState<_Timeline> {
  late final ScrollController _scroll;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  bool _filtersOpen = false;
  HistoryFilter _localFilter = const HistoryFilter();

  @override
  void initState() {
    super.initState();
    final initialOffset = widget.useSharedFilter ? ref.read(historyScrollOffsetProvider) : 0.0;
    _scroll = ScrollController(initialScrollOffset: initialOffset);
    if (widget.useSharedFilter) {
      _scroll.addListener(_recordScroll);
      _search.text = ref.read(historyFilterProvider).query;
    }
  }

  void _recordScroll() {
    if (!_scroll.hasClients) return;
    ref.read(historyScrollOffsetProvider.notifier).save(_scroll.offset);
  }

  @override
  void dispose() {
    if (widget.useSharedFilter) _scroll.removeListener(_recordScroll);
    _scroll.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  HistoryFilter get _filter => widget.useSharedFilter ? ref.watch(historyFilterProvider) : _localFilter;

  void _setQuery(String value) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).setQuery(value);
    } else {
      setState(() => _localFilter = _localFilter.copyWith(query: value));
    }
  }

  void _toggleType(RecordType type) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).toggleType(type);
    } else {
      final next = {..._localFilter.types};
      var maint = _localFilter.maintenanceCategories;
      var expense = _localFilter.expenseCategories;
      if (!next.add(type)) {
        next.remove(type);
        if (type == RecordType.maintenance) maint = const {};
        if (type == RecordType.expense) expense = const {};
      }
      setState(
        () =>
            _localFilter = _localFilter.copyWith(types: next, maintenanceCategories: maint, expenseCategories: expense),
      );
    }
  }

  void _toggleMaintenanceCategory(VisitCategory category) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).toggleMaintenanceCategory(category);
    } else {
      final next = {..._localFilter.maintenanceCategories};
      final types = {..._localFilter.types};
      if (!next.add(category)) {
        next.remove(category);
      } else {
        types.add(RecordType.maintenance);
      }
      setState(() => _localFilter = _localFilter.copyWith(types: types, maintenanceCategories: next));
    }
  }

  void _toggleExpenseCategory(ExpenseCategory category) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).toggleExpenseCategory(category);
    } else {
      final next = {..._localFilter.expenseCategories};
      final types = {..._localFilter.types};
      if (!next.add(category)) {
        next.remove(category);
      } else {
        types.add(RecordType.expense);
      }
      setState(() => _localFilter = _localFilter.copyWith(types: types, expenseCategories: next));
    }
  }

  void _toggleTag(String tag) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).toggleTag(tag);
    } else {
      final next = {..._localFilter.tags};
      final existing = next.where((t) => t.toLowerCase() == tag.toLowerCase()).firstOrNull;
      if (existing != null) {
        next.remove(existing);
      } else {
        next.add(tag);
      }
      setState(() => _localFilter = _localFilter.copyWith(tags: next));
    }
  }

  void _setFuelGrade(String? grade) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).setFuelGrade(grade);
    } else {
      final clean = grade?.trim();
      final next = (clean == null || clean.isEmpty) ? null : clean;
      setState(
        () => _localFilter = _localFilter.copyWith(
          fuelGrade: () => _localFilter.fuelGrade?.toLowerCase() == next?.toLowerCase() ? null : next,
        ),
      );
    }
  }

  void _setDatePreset(HistoryDatePreset preset) {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).setDatePreset(preset);
    } else {
      setState(
        () => _localFilter = preset == HistoryDatePreset.custom
            ? _localFilter.copyWith(datePreset: HistoryDatePreset.custom)
            : _localFilter.copyWith(datePreset: preset, startDate: () => null, endDate: () => null),
      );
    }
  }

  void _setCustomDateRange({DateTime? start, DateTime? end, bool clearStart = false, bool clearEnd = false}) {
    if (widget.useSharedFilter) {
      ref
          .read(historyFilterProvider.notifier)
          .setCustomDateRange(start: start, end: end, clearStart: clearStart, clearEnd: clearEnd);
    } else {
      final nextStart = clearStart ? null : (start ?? _localFilter.startDate);
      final nextEnd = clearEnd ? null : (end ?? _localFilter.endDate);
      final hasAny = nextStart != null || nextEnd != null;
      setState(
        () => _localFilter = _localFilter.copyWith(
          datePreset: hasAny ? HistoryDatePreset.custom : HistoryDatePreset.all,
          startDate: () => nextStart,
          endDate: () => nextEnd,
        ),
      );
    }
  }

  void _clearVehicleOverride() {
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).setVehicle(null);
    }
  }

  void _clearAll() {
    if (_search.text.isNotEmpty) _search.clear();
    if (widget.useSharedFilter) {
      ref.read(historyFilterProvider.notifier).clear();
    } else {
      setState(() => _localFilter = const HistoryFilter());
    }
  }

  Future<void> _pickDate({required bool isStart, required DateTime now, DateTime? current}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now.toLocal(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    if (isStart) {
      _setCustomDateRange(start: picked);
    } else {
      _setCustomDateRange(end: picked);
    }
  }

  void _export(HistoryFilter filter) {
    if (!widget.useSharedFilter) ref.read(pageFilterProvider.notifier).hold(filter);
    final page = widget.useSharedFilter ? Routes.history : Routes.vehicleHistory(widget.vehicleId!);
    openSheet(context, Sheet.export, page);
  }

  Iterable<String> _extraSearchTerms(LocalRecord record, Strings strings) sync* {
    if (widget.names[record.vehicleId] case final name?) yield name;
    if (record.visit case final visit?) yield visitKind(visit.category, strings);
    if (record.expense case final expense?) yield expense.category.nameIn(strings);
    if (record.session case final session?) yield session.location.label(strings);
  }

  @override
  Widget build(BuildContext context) {
    final vehicleId = widget.vehicleId, gaps = widget.gaps, names = widget.names, explained = widget.explained;
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final timeline = ref.watch(timelineProvider);
    final now = ref.watch(clockProvider)();
    final account = ref.watch(accountIdProvider);
    final garageCurrency = account == null ? '' : (ref.watch(personalGarageProvider(account)).value?.currency ?? '');
    final filter = _filter;

    // Keep text field synced when filters are cleared or set programmatically (e.g. from Stats).
    if (_search.text != filter.query) {
      _search.value = TextEditingValue(
        text: filter.query,
        selection: TextSelection.collapsed(offset: filter.query.length),
      );
    }

    final scopedRecords = [
      for (final record in timeline.value ?? const <LocalRecord>[])
        if (vehicleId == null || record.vehicleId == vehicleId) record,
    ];
    final facets = extractHistoryFacets(scopedRecords);
    final hasVehicleOverride = widget.useSharedFilter && filter.vehicleId != null;
    final hasAnyFilters = filter.isActive || hasVehicleOverride;
    final showControls = scopedRecords.isNotEmpty || hasAnyFilters;

    final months = groupHistoryByMonth(
      records: scopedRecords,
      gaps: gaps,
      filter: filter,
      now: now,
      garageCurrency: garageCurrency,
      effectiveVehicleId: vehicleId,
      extraSearchTerms: (record) => _extraSearchTerms(record, strings),
    );

    final wide = MediaQuery.sizeOf(context).width >= railBreakpoint;
    final side = wide ? Space.xl : Space.lg;
    final maxWidth = wide ? 1040.0 : 592.0;
    final showVehicleColumn = names.isNotEmpty;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?widget.back,
        PageTitle(
          strings.history,
          // Nothing here may still mean that the server has something.
          action: showControls || gaps.isNotEmpty
              ? RoundButton(
                  icon: SignalIcons.save,
                  label: strings.exportHistory,
                  strong: true,
                  onPressed: () => _export(filter),
                )
              : null,
        ),
        ...widget.top,
        if (showControls) ...[
          const SizedBox(height: Space.md),
          _HistoryControls(
            searchController: _search,
            searchFocus: _searchFocus,
            filter: filter,
            facets: facets,
            filtersOpen: _filtersOpen,
            hasVehicleOverride: hasVehicleOverride,
            vehicleOverrideName: widget.vehicleOverrideName,
            wide: wide,
            formats: formats,
            onToggleFilters: () => setState(() => _filtersOpen = !_filtersOpen),
            onQueryChanged: _setQuery,
            onToggleType: _toggleType,
            onToggleMaintenanceCategory: _toggleMaintenanceCategory,
            onToggleExpenseCategory: _toggleExpenseCategory,
            onToggleTag: _toggleTag,
            onSelectFuelGrade: _setFuelGrade,
            onSelectDatePreset: _setDatePreset,
            onPickStartDate: () => _pickDate(isStart: true, now: now, current: filter.startDate),
            onPickEndDate: () => _pickDate(isStart: false, now: now, current: filter.endDate),
            onClearStartDate: () => _setCustomDateRange(clearStart: true),
            onClearEndDate: () => _setCustomDateRange(clearEnd: true),
            onClearVehicleOverride: _clearVehicleOverride,
            onClearAll: _clearAll,
          ),
        ],
      ],
    );

    final items = <Widget Function()>[() => header];

    if (months.isEmpty) {
      items.add(
        () => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: hasAnyFilters
              ? _EmptyFilterState(onClear: _clearAll)
              : !timeline.hasError && ref.watch(historyCompleteProvider(vehicleId))
              ? EmptyNote(icon: SignalIcons.history, heading: strings.historyEmptyTitle, text: strings.historyEmpty)
              : explained
              ? const SizedBox.shrink()
              : _WhyEmpty(timeline.error),
        ),
      );
    } else if (wide) {
      for (final month in months) {
        final currency = _monthCurrency(month, garageCurrency);
        items.add(() => _Month(month: month, formats: formats, currency: currency));
        items.add(() => _MonthTable(month: month, names: names, showVehicle: showVehicleColumn));
      }
    } else {
      for (final month in months) {
        final currency = _monthCurrency(month, garageCurrency);
        items.add(() => _Month(month: month, formats: formats, currency: currency));
        for (final record in month.records) {
          items.add(() => RecordRow(record, vehicleName: names[record.vehicleId]));
        }
        for (final gap in month.gaps) {
          items.add(() => _GapRow(gap, vehicleName: names[gap.vehicleId]));
        }
      }
    }

    return ListView.builder(
      key: PageStorageKey(widget.useSharedFilter ? 'history-timeline' : 'vehicle-history-${widget.vehicleId}'),
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(side, wide ? 20 : 0, side, MediaQuery.paddingOf(context).bottom + 28),
      itemCount: items.length,
      itemBuilder: (context, index) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(width: double.infinity, child: items[index]()),
        ),
      ),
    );
  }

  static String _monthCurrency(HistoryMonth month, String garageCurrency) {
    if (garageCurrency.isNotEmpty) return garageCurrency;
    for (final record in month.records) {
      if (record.currency.isNotEmpty) return record.currency;
    }
    return '';
  }
}

class _HistoryControls extends StatelessWidget {
  const _HistoryControls({
    required this.searchController,
    required this.searchFocus,
    required this.filter,
    required this.facets,
    required this.filtersOpen,
    required this.hasVehicleOverride,
    required this.vehicleOverrideName,
    required this.wide,
    required this.formats,
    required this.onToggleFilters,
    required this.onQueryChanged,
    required this.onToggleType,
    required this.onToggleMaintenanceCategory,
    required this.onToggleExpenseCategory,
    required this.onToggleTag,
    required this.onSelectFuelGrade,
    required this.onSelectDatePreset,
    required this.onPickStartDate,
    required this.onPickEndDate,
    required this.onClearStartDate,
    required this.onClearEndDate,
    required this.onClearVehicleOverride,
    required this.onClearAll,
  });

  final TextEditingController searchController;
  final FocusNode searchFocus;
  final HistoryFilter filter;
  final HistoryFacets facets;
  final bool filtersOpen;
  final bool hasVehicleOverride;
  final String? vehicleOverrideName;
  final bool wide;
  final Formats formats;
  final VoidCallback onToggleFilters;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<RecordType> onToggleType;
  final ValueChanged<VisitCategory> onToggleMaintenanceCategory;
  final ValueChanged<ExpenseCategory> onToggleExpenseCategory;
  final ValueChanged<String> onToggleTag;
  final ValueChanged<String?> onSelectFuelGrade;
  final ValueChanged<HistoryDatePreset> onSelectDatePreset;
  final VoidCallback onPickStartDate;
  final VoidCallback onPickEndDate;
  final VoidCallback onClearStartDate;
  final VoidCallback onClearEndDate;
  final VoidCallback onClearVehicleOverride;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final panelCount = filter.activePanelFilterCount + (hasVehicleOverride ? 1 : 0);
    final hasAnyFilters = filter.isActive || hasVehicleOverride;

    final searchField = Semantics(
      label: strings.historySearchLabel,
      child: TextField(
        controller: searchController,
        focusNode: searchFocus,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        onChanged: onQueryChanged,
        style: sans(16, height: 1.25, color: signal.ink),
        decoration: InputDecoration(
          filled: true,
          fillColor: signal.panel,
          hoverColor: const Color(0x00000000),
          hintText: strings.historySearchHint,
          hintStyle: sans(15, height: 1.25, color: signal.muted),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: Align(
              alignment: Alignment.center,
              widthFactor: 1,
              child: SignalIcon(SignalIcons.search, size: 19, color: signal.muted),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: touchTarget),
          suffixIconConstraints: const BoxConstraints(minWidth: touchTarget, minHeight: touchTarget),
          suffixIcon: filter.query.isNotEmpty
              ? RoundButton(
                  icon: SignalIcons.close,
                  label: strings.clearSearch,
                  onPressed: () {
                    searchController.clear();
                    onQueryChanged('');
                  },
                )
              : null,
          enabledBorder: OutlineInputBorder(
            borderRadius: Radii.control,
            borderSide: BorderSide(color: signal.muted),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: Radii.control,
            borderSide: BorderSide(color: signal.action, width: 2),
          ),
        ),
      ),
    );

    final filterButton = MergeSemantics(
      child: Semantics(
        expanded: filtersOpen,
        label: panelCount > 0 ? '${strings.filters}, ${strings.historyFilterCount(panelCount)}' : strings.filters,
        child: TextButton(
          onPressed: onToggleFilters,
          style: ButtonStyle(
            visualDensity: VisualDensity.standard,
            minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: Space.xs)),
            backgroundColor: WidgetStatePropertyAll(
              filtersOpen || panelCount > 0 ? signal.panel : const Color(0x00000000),
            ),
            foregroundColor: WidgetStatePropertyAll(filtersOpen || panelCount > 0 ? signal.action : signal.ink),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: Radii.control,
                side: states.contains(WidgetState.focused)
                    ? BorderSide(color: signal.ink, width: 2)
                    : BorderSide(color: filtersOpen || panelCount > 0 ? signal.action : signal.muted),
              ),
            ),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                SignalIcon(
                  SignalIcons.filter,
                  size: 18,
                  color: filtersOpen || panelCount > 0 ? signal.action : signal.ink,
                ),
                Flexible(
                  child: Text(strings.filters, style: sans(14, weight: FontWeight.w600, height: 1.2)),
                ),
                if (panelCount > 0)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: signal.action,
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      child: Text(
                        '$panelCount',
                        style: sans(12, weight: FontWeight.w600, height: 1.1, color: signal.onAction),
                      ),
                    ),
                  ),
                SignalIcon(
                  filtersOpen ? SignalIcons.up : SignalIcons.down,
                  size: 16,
                  color: filtersOpen || panelCount > 0 ? signal.action : signal.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final clearButton = TextButton(
      onPressed: onClearAll,
      style: ButtonStyle(
        visualDensity: VisualDensity.standard,
        minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: Space.xs)),
        foregroundColor: WidgetStatePropertyAll(signal.muted),
        overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: Radii.control,
            side: states.contains(WidgetState.focused)
                ? BorderSide(color: signal.ink, width: 2)
                : BorderSide(color: signal.line),
          ),
        ),
      ),
      child: Text(strings.clearFilters, style: sans(14, weight: FontWeight.w600, height: 1.2)),
    );

    final collapsedChips = <Widget>[
      if (hasVehicleOverride)
        _SignalChip(
          label: vehicleOverrideName ?? strings.unknownVehicle,
          selected: true,
          removable: true,
          onPressed: onClearVehicleOverride,
        ),
      for (final type in RecordType.values)
        if (filter.types.contains(type))
          _SignalChip(
            label: recordTypeLabel(type, strings),
            selected: true,
            removable: true,
            onPressed: () => onToggleType(type),
          ),
      for (final category in VisitCategory.values)
        if (filter.maintenanceCategories.contains(category))
          _SignalChip(
            label: visitKind(category, strings),
            selected: true,
            removable: true,
            onPressed: () => onToggleMaintenanceCategory(category),
          ),
      for (final category in ExpenseCategory.values)
        if (filter.expenseCategories.contains(category))
          _SignalChip(
            label: category.nameIn(strings),
            selected: true,
            removable: true,
            onPressed: () => onToggleExpenseCategory(category),
          ),
      for (final tag in filter.tags)
        _SignalChip(label: '#$tag', selected: true, removable: true, onPressed: () => onToggleTag(tag)),
      if (filter.hasDateFilter)
        _SignalChip(
          label: _dateFilterLabel(filter, strings, formats),
          selected: true,
          removable: true,
          onPressed: () => onSelectDatePreset(HistoryDatePreset.all),
        ),
      for (final grade in facets.fuelGrades)
        _SignalChip(
          label: grade,
          selected: filter.fuelGrade?.toLowerCase() == grade.toLowerCase(),
          onPressed: () => onSelectFuelGrade(grade),
        ),
      if (filter.hasFuelGrade && !facets.fuelGrades.any((g) => g.toLowerCase() == filter.fuelGrade!.toLowerCase()))
        _SignalChip(
          label: filter.fuelGrade!,
          selected: true,
          removable: true,
          onPressed: () => onSelectFuelGrade(null),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.sm,
      children: [
        if (wide) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.sm,
            children: [
              Expanded(child: searchField),
              filterButton,
              if (hasAnyFilters) clearButton,
            ],
          ),
          if (!filtersOpen && collapsedChips.isNotEmpty)
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: collapsedChips),
        ] else ...[
          searchField,
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [filterButton, if (hasAnyFilters) clearButton, if (!filtersOpen) ...collapsedChips],
          ),
        ],
        if (filtersOpen)
          _FilterPanel(
            filter: filter,
            facets: facets,
            formats: formats,
            onToggleType: onToggleType,
            onToggleMaintenanceCategory: onToggleMaintenanceCategory,
            onToggleExpenseCategory: onToggleExpenseCategory,
            onToggleTag: onToggleTag,
            onSelectFuelGrade: onSelectFuelGrade,
            onSelectDatePreset: onSelectDatePreset,
            onPickStartDate: onPickStartDate,
            onPickEndDate: onPickEndDate,
            onClearStartDate: onClearStartDate,
            onClearEndDate: onClearEndDate,
          ),
      ],
    );
  }
}

class _FilterPanel extends StatelessWidget {
  const _FilterPanel({
    required this.filter,
    required this.facets,
    required this.formats,
    required this.onToggleType,
    required this.onToggleMaintenanceCategory,
    required this.onToggleExpenseCategory,
    required this.onToggleTag,
    required this.onSelectFuelGrade,
    required this.onSelectDatePreset,
    required this.onPickStartDate,
    required this.onPickEndDate,
    required this.onClearStartDate,
    required this.onClearEndDate,
  });

  final HistoryFilter filter;
  final HistoryFacets facets;
  final Formats formats;
  final ValueChanged<RecordType> onToggleType;
  final ValueChanged<VisitCategory> onToggleMaintenanceCategory;
  final ValueChanged<ExpenseCategory> onToggleExpenseCategory;
  final ValueChanged<String> onToggleTag;
  final ValueChanged<String?> onSelectFuelGrade;
  final ValueChanged<HistoryDatePreset> onSelectDatePreset;
  final VoidCallback onPickStartDate;
  final VoidCallback onPickEndDate;
  final VoidCallback onClearStartDate;
  final VoidCallback onClearEndDate;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final showMaintenanceCats =
        filter.types.contains(RecordType.maintenance) || filter.maintenanceCategories.isNotEmpty;
    final showExpenseCats = filter.types.contains(RecordType.expense) || filter.expenseCategories.isNotEmpty;
    final allGrades = [
      ...facets.fuelGrades,
      if (filter.hasFuelGrade && !facets.fuelGrades.any((g) => g.toLowerCase() == filter.fuelGrade!.toLowerCase()))
        filter.fuelGrade!,
    ];
    final allTags = [
      ...facets.tags,
      for (final tag in filter.tags)
        if (!facets.tags.any((t) => t.toLowerCase() == tag.toLowerCase())) tag,
    ];

    Widget group(String title, Widget content) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.xs,
      children: [
        Text(
          title,
          style: sans(13, weight: FontWeight.w600, height: 1.2, color: signal.muted),
        ),
        content,
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.md,
          children: [
            group(
              strings.recordTypeFilter,
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final type in const [
                    RecordType.reading,
                    RecordType.fuel,
                    RecordType.charging,
                    RecordType.maintenance,
                    RecordType.expense,
                    RecordType.note,
                  ])
                    _SignalChip(
                      label: recordTypeLabel(type, strings),
                      selected: filter.types.contains(type),
                      onPressed: () => onToggleType(type),
                    ),
                ],
              ),
            ),
            if (showMaintenanceCats)
              group(
                strings.maintenanceCategoryFilter,
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final category in VisitCategory.values)
                      _SignalChip(
                        label: visitKind(category, strings),
                        selected: filter.maintenanceCategories.contains(category),
                        onPressed: () => onToggleMaintenanceCategory(category),
                      ),
                  ],
                ),
              ),
            if (showExpenseCats)
              group(
                strings.expenseCategoryFilter,
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final category in ExpenseCategory.values)
                      _SignalChip(
                        label: category.nameIn(strings),
                        selected: filter.expenseCategories.contains(category),
                        onPressed: () => onToggleExpenseCategory(category),
                      ),
                  ],
                ),
              ),
            if (allGrades.isNotEmpty)
              group(
                strings.fuelGradeFilter,
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final grade in allGrades)
                      _SignalChip(
                        label: grade,
                        selected: filter.fuelGrade?.toLowerCase() == grade.toLowerCase(),
                        onPressed: () => onSelectFuelGrade(grade),
                      ),
                  ],
                ),
              ),
            if (allTags.isNotEmpty)
              group(
                strings.tagsFilter,
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final tag in allTags)
                      _SignalChip(
                        label: '#$tag',
                        selected: filter.tags.any((t) => t.toLowerCase() == tag.toLowerCase()),
                        onPressed: () => onToggleTag(tag),
                      ),
                  ],
                ),
              ),
            group(
              strings.dateRangeFilter,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.sm,
                children: [
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final preset in HistoryDatePreset.values)
                        _SignalChip(
                          label: _datePresetLabel(preset, strings),
                          selected: filter.datePreset == preset,
                          onPressed: () => onSelectDatePreset(preset),
                        ),
                    ],
                  ),
                  if (filter.datePreset == HistoryDatePreset.custom)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final startField = DateField(
                          label: strings.startDate,
                          value: filter.startDate == null ? null : formats.date(isoDay(filter.startDate!)),
                          onPressed: onPickStartDate,
                          onClear: filter.startDate == null ? null : onClearStartDate,
                        );
                        final endField = DateField(
                          label: strings.endDate,
                          value: filter.endDate == null ? null : formats.date(isoDay(filter.endDate!)),
                          onPressed: onPickEndDate,
                          onClear: filter.endDate == null ? null : onClearEndDate,
                        );
                        if (constraints.maxWidth >= 420 * MediaQuery.textScalerOf(context).scale(1)) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: Space.md,
                            children: [
                              Expanded(child: startField),
                              Expanded(child: endField),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: Space.sm,
                          children: [startField, endField],
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A Signal orange filter chip with a full 48px touch target that wraps safely on narrow phones.
class _SignalChip extends StatelessWidget {
  const _SignalChip({required this.label, required this.selected, required this.onPressed, this.removable = false});

  final String label;
  final bool selected;
  final bool removable;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            visualDensity: VisualDensity.standard,
            minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: Space.xs)),
            backgroundColor: WidgetStatePropertyAll(selected ? signal.panel : signal.well),
            foregroundColor: WidgetStatePropertyAll(selected ? signal.ink : signal.muted),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => RoundedRectangleBorder(
                borderRadius: Radii.control,
                side: states.contains(WidgetState.focused)
                    ? BorderSide(color: signal.ink, width: 2)
                    : selected
                    ? BorderSide(color: signal.action, width: 1.5)
                    : BorderSide(color: signal.edge),
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Flexible(
                child: Text(label, style: sans(14, weight: selected ? FontWeight.w600 : FontWeight.w500, height: 1.2)),
              ),
              if (removable) SignalIcon(SignalIcons.close, size: 14, color: signal.action),
            ],
          ),
        ),
      ),
    );
  }
}

class _Month extends StatelessWidget {
  const _Month({required this.month, required this.formats, required this.currency});
  final HistoryMonth month;
  final Formats formats;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final strings = Strings.of(context);
    final Decimal? total = month.recordedTotal;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: MergeSemantics(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: Space.md,
          runSpacing: Space.xs,
          children: [
            SectionTitle(formats.month(month.monthDate)),
            if (total != null || month.isPartial)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.sm,
                  runSpacing: Space.xs,
                  children: [
                    if (total != null && currency.isNotEmpty)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          Text(strings.recordedSpending, style: sans(12, color: signal.muted)),
                          Text(formats.exactMoney(total, currency), style: reading(19, height: 1.1, color: signal.ink)),
                        ],
                      ),
                    if (month.isPartial) StatusTag(strings.partial, icon: SignalIcons.archive),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bordered dense monthly table rendered on wider screens (>= 720px).
class _MonthTable extends StatelessWidget {
  const _MonthTable({required this.month, required this.names, required this.showVehicle});
  final HistoryMonth month;
  final Map<String, String> names;
  final bool showVehicle;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: ClipRRect(
        borderRadius: Radii.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (month.records.isNotEmpty) HistoryTableHeader(showVehicle: showVehicle),
            for (var i = 0; i < month.records.length; i++)
              RecordRow(
                month.records[i],
                vehicleName: names[month.records[i].vehicleId],
                wide: true,
                showVehicle: showVehicle,
                firstInTable: i == 0,
              ),
            for (final gap in month.gaps)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
                child: _GapRow(gap, vehicleName: names[gap.vehicleId]),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFilterState extends StatelessWidget {
  const _EmptyFilterState({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.md,
      children: [
        EmptyNote(icon: SignalIcons.search, heading: strings.historyNoMatchesTitle, text: strings.historyNoMatches),
        ActionButton(label: strings.clearFilters, style: ActionStyle.outlined, onPressed: onClear),
      ],
    );
  }
}

String recordTypeLabel(RecordType type, Strings strings) => switch (type) {
  RecordType.reading => strings.odometer,
  RecordType.fuel => strings.fuel,
  RecordType.charging => strings.charging,
  RecordType.maintenance => strings.maintenance,
  RecordType.expense => strings.expense,
  RecordType.note => strings.note,
};

String _datePresetLabel(HistoryDatePreset preset, Strings strings) => switch (preset) {
  HistoryDatePreset.all => strings.dateRangeAll,
  HistoryDatePreset.thisMonth => strings.dateRangeThisMonth,
  HistoryDatePreset.lastMonth => strings.dateRangeLastMonth,
  HistoryDatePreset.last3Months => strings.dateRangeLast3Months,
  HistoryDatePreset.last6Months => strings.dateRangeLast6Months,
  HistoryDatePreset.last12Months => strings.dateRangeLast12Months,
  HistoryDatePreset.thisYear => strings.dateRangeThisYear,
  HistoryDatePreset.custom => strings.dateRangeCustom,
};

String _dateFilterLabel(HistoryFilter filter, Strings strings, Formats formats) {
  if (filter.datePreset != HistoryDatePreset.custom) {
    return _datePresetLabel(filter.datePreset, strings);
  }
  final start = filter.startDate == null ? null : formats.date(isoDay(filter.startDate!));
  final end = filter.endDate == null ? null : formats.date(isoDay(filter.endDate!));
  if (start != null && end != null) return strings.historyCustomRange(start, end);
  if (start != null) return strings.historyFromDate(start);
  if (end != null) return strings.historyUntilDate(end);
  return strings.dateRangeCustom;
}

/// Stands where records of one vehicle belong that are not on this device, and brings them in.
class _GapRow extends ConsumerWidget {
  const _GapRow(this.gap, {required this.vehicleName});
  final HistoryGap gap;
  final String? vehicleName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final busy = ref.watch(historyLoaderProvider(gap.vehicleId)).busy;
    final archived = ref.watch(archivedVehiclesProvider).any((vehicle) => vehicle.id == gap.vehicleId);
    return ActionRow(
      leading: SignalIcons.archive,
      title: busy ? strings.loading : strings.recordsAway(gap.records),
      subtitle: [?vehicleName, if (archived) strings.archived].join(' · '),
      trailing: busy ? null : SignalIcons.load,
      onPressed: ref.read(historyLoaderProvider(gap.vehicleId).notifier).load,
    );
  }
}

class _Aside extends StatelessWidget {
  const _Aside(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.xs),
    child: Text(text, style: sans(13, color: Signal.of(context).muted)),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.tone});
  final String text;
  final NoticeTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Notice(text, tone: tone),
  );
}

/// Never claims that nothing was logged before this device could know.
class _WhyEmpty extends ConsumerWidget {
  const _WhyEmpty(this.error);
  final Object? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final account = ref.watch(accountIdProvider);
    final problem = account == null ? null : ref.watch(syncProvider(account)).problem;
    final message = switch (error) {
      StorageUnavailable() => strings.storageUnavailable,
      OtherAppVersion() => strings.otherVersion,
      _? => strings.historyUnreadable,
      null => switch (problem) {
        SyncProblem.unreachable => strings.historyUnreachable,
        SyncProblem.storage => strings.historyUnreadable,
        SyncProblem.version => strings.otherVersion,
        null when ref.watch(vehicleListProvider).hasError => strings.historyUnreachable,
        null => null,
      },
    };
    return message == null
        ? Text(strings.openingRecords, style: sans(15, color: Signal.of(context).muted))
        : Notice(message, tone: NoticeTone.problem);
  }
}
