import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/domain/expense.dart';
import 'timeline.dart';

String relatedLabel(LocalRecord row, Strings strings, Formats formats) {
  final title = switch (RecordType.fromJson(row.recordType)) {
    RecordType.note => row.notes,
    RecordType.maintenance => row.description,
    RecordType.expense => row.expense!.title(strings),
    RecordType.fuel => strings.fuel,
    RecordType.charging => strings.charging,
    RecordType.reading => formats.odometerText(row.odometer(formats)!),
  };
  return '${formats.moment(row.occurredAt)} · $title';
}
