import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../sync/domain/sync_controller.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/corrections.dart';
import '../domain/timeline.dart';
import 'record_row.dart';

/// Saved records by month, newest first, for the chosen vehicle or all of them.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final chosen = ref.watch(chosenVehicleProvider);
    final names = {
      for (final vehicle in ref.watch(vehicleListProvider).value ?? const <Vehicle>[]) vehicle.id: vehicle.name,
    };
    final gaps = _gapsOf(ref, chosen?.id);
    final failed = {
      for (final gap in gaps)
        if (ref.watch(historyLoaderProvider(gap.vehicleId)).failed) names[gap.vehicleId]!,
    };
    final counted = ref.watch(historySummaryProvider).value?.asOf;
    return _Timeline(
      vehicleId: chosen?.id,
      gaps: gaps,
      names: chosen == null ? names : const {},
      top: [
        PageTitle(strings.history),
        for (final draft in ref.watch(correctionsProvider).value?.values ?? const <LocalRecord>[])
          if (chosen == null || draft.vehicleId == chosen.id)
            ActionButton(
              label: [
                strings.reviewEdit,
                ?names[draft.vehicleId],
                ref.watch(formatsProvider).moment(draft.occurredAt),
              ].join(' · '),
              style: ActionStyle.outlined,
              onPressed: () => openRecord(context, draft.clientId),
            ),
        if (gaps.isNotEmpty && counted != null)
          _Aside('${strings.archivedOnDemand} ${strings.counted(ref.watch(formatsProvider).moment(counted))}'),
        for (final name in failed) _Message(strings.archivedLoadFailed(name), tone: NoticeTone.problem),
        if (chosen == null && ref.watch(historyUncountedProvider))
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
      explained: loading.failed && lacking,
      gaps: gaps,
      names: const {},
      top: [
        BackLink(widget.vehicle.name, onPressed: () => context.go(Routes.vehicle(_id))),
        PageTitle(strings.history),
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
    required this.gaps,
    required this.names,
    required this.top,
    this.explained = false,
  });

  /// Null for the whole garage.
  final String? vehicleId;
  final List<HistoryGap> gaps;

  /// Vehicle names for the rows. Empty when they all belong to one.
  final Map<String, String> names;
  final List<Widget> top;

  /// Whether [top] already says why nothing is here.
  final bool explained;

  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends ConsumerState<_Timeline> {
  String? _grade;

  @override
  Widget build(BuildContext context) {
    final vehicleId = widget.vehicleId, gaps = widget.gaps, names = widget.names, explained = widget.explained;
    final strings = Strings.of(context);
    final formats = ref.watch(formatsProvider);
    final timeline = ref.watch(timelineProvider);
    final months = <String, (List<LocalRecord>, List<HistoryGap>)>{};
    (List<LocalRecord>, List<HistoryGap>) month(String key) => months[key] ??= ([], []);
    final records = (timeline.value ?? const <LocalRecord>[]).where(
      (record) => vehicleId == null || record.vehicleId == vehicleId,
    );
    final grades = {
      for (final record in records)
        if (record.fuel?.grade case final grade? when grade.isNotEmpty) grade,
    };
    final selected = grades.contains(_grade) ? _grade : null;
    final top = [
      ...widget.top,
      if (grades.isNotEmpty)
        Wrap(
          spacing: Space.sm,
          children: [
            for (final grade in grades)
              FilterChip(
                label: Text(grade),
                selected: selected == grade,
                onSelected: (enabled) => setState(() => _grade = enabled ? grade : null),
              ),
          ],
        ),
    ];
    for (final record in records) {
      if (selected == null || record.fuel?.grade == selected) month(monthKey(record.occurredAt)).$1.add(record);
    }
    for (final gap in gaps) {
      month(gap.month).$2.add(gap);
    }

    if (months.isEmpty) {
      return PageBody(
        children: [
          ...top,
          const SizedBox(height: 20),
          if (!timeline.hasError && ref.watch(historyCompleteProvider(vehicleId)))
            EmptyNote(icon: SignalIcons.history, heading: strings.historyEmptyTitle, text: strings.historyEmpty)
          else if (!explained)
            _WhyEmpty(timeline.error),
        ],
      );
    }

    final rows = <Widget Function()>[
      () => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
      for (final key in months.keys.toList()..sort((a, b) => b.compareTo(a))) ...[
        () => _Month(formats.month(DateTime.parse('$key-01')), partial: months[key]!.$2.isNotEmpty),
        for (final record in months[key]!.$1) () => RecordRow(record, vehicleName: names[record.vehicleId]),
        for (final gap in months[key]!.$2) () => _GapRow(gap, vehicleName: names[gap.vehicleId]),
      ],
    ];
    return PageList(itemCount: rows.length, itemBuilder: (context, index) => rows[index]());
  }
}

class _Month extends StatelessWidget {
  const _Month(this.name, {required this.partial});
  final String name;
  final bool partial;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.sm),
    child: MergeSemantics(
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: Space.md,
        children: [
          SectionTitle(name),
          if (partial) StatusTag(Strings.of(context).partial, icon: SignalIcons.archive),
        ],
      ),
    ),
  );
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
      _? => strings.historyUnreadable,
      null => switch (problem) {
        SyncProblem.unreachable => strings.historyUnreachable,
        SyncProblem.storage => strings.historyUnreadable,
        null when ref.watch(vehicleListProvider).hasError => strings.historyUnreachable,
        null => null,
      },
    };
    return message == null
        ? Text(strings.openingRecords, style: sans(15, color: Signal.of(context).muted))
        : Notice(message, tone: NoticeTone.problem);
  }
}
