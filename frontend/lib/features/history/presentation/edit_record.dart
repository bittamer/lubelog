import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/form_frame.dart';
import '../../../app/router.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../capture/presentation/expense_form_screen.dart';
import '../../capture/presentation/reading_form_screen.dart';
import '../../garage/data/garage_repository.dart';
import '../../sync/domain/conflicts.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/corrections.dart';
import '../domain/timeline.dart';

class EditRecord extends ConsumerStatefulWidget {
  const EditRecord({super.key, required this.state});
  final GoRouterState state;
  @override
  ConsumerState<EditRecord> createState() => _EditRecordState();
}

class _EditRecordState extends ConsumerState<EditRecord> {
  RecordEdit? _edit;
  String? _account;

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return const SizedBox.shrink();
    if (account != _account) {
      _edit = null;
      _account = account;
    }
    final state = widget.state;
    final query = state.uri.queryParameters;
    final timeline = ref.watch(timelineProvider);
    final current = timeline.value?.where((r) => r.clientId == query['record']).firstOrNull;
    final garage = ref.watch(personalGarageProvider(account)).value;
    final vehicles = ref.watch(vehiclesProvider);
    final allVehicles = ref.watch(vehicleListProvider).value ?? const <Vehicle>[];
    final s = Strings.of(context);
    final editable =
        current != null &&
        garage != null &&
        garage.role != GarageRole.viewer &&
        (vehicles.any((v) => v.id == current.vehicleId) ||
            (current.syncStatus == SyncStatus.failed &&
                (allVehicles.any((v) => v.id == current.vehicleId) ||
                    compatibleActiveVehicles(current, vehicles, garage.role).isNotEmpty)));
    if (_edit == null && editable) {
      if (!query.containsKey('review')) {
        _edit = RecordEdit(current, null);
      } else {
        final draft = ref.watch(correctionsProvider).value?[current.clientId];
        if (draft != null && query['review'] == '${current.version}') _edit = RecordEdit(current, draft);
      }
    }
    final edit = _edit;
    if (edit == null) {
      return FormFrame(
        title: s.editRecord,
        onClose: () => closeForm(context, state, Routes.history),
        children: [Text(timeline.isLoading ? s.openingRecords : s.recordGone)],
      );
    }
    final type = RecordType.fromJson(edit.original.recordType);
    return type == RecordType.expense
        ? ExpenseFormScreen(state: state, edit: edit)
        : ReadingFormScreen(
            state: state,
            edit: edit,
            note: type == RecordType.note,
            fuel: type == RecordType.fuel,
            charging: type == RecordType.charging,
            maintenance: type == RecordType.maintenance,
          );
  }
}
