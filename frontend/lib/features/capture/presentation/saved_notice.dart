import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../history/domain/timeline.dart';

/// Confirm a record that is in storage, over whichever page comes next.
void confirmSaved(ScaffoldMessengerState messenger, String clientId) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: _Saved(clientId)));

/// Says where the record is: on this device, and once the server confirms it simply saved.
class _Saved extends ConsumerWidget {
  const _Saved(this.clientId);
  final String clientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = Strings.of(context);
    final record = ref.watch(timelineProvider).value?.where((record) => record.clientId == clientId).firstOrNull;
    return Row(
      spacing: 11,
      children: [
        SignalIcon(SignalIcons.check, color: Signal.of(context).action),
        Expanded(child: Text(record?.syncStatus == SyncStatus.synced ? strings.saved : strings.savedHere)),
      ],
    );
  }
}
