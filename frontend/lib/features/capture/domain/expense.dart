import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';

extension CategoryName on ExpenseCategory {
  String nameIn(Strings s) => switch (this) {
    ExpenseCategory.insurance => s.expenseInsurance,
    ExpenseCategory.registrationTax => s.expenseRegistrationTax,
    ExpenseCategory.parking => s.expenseParking,
    ExpenseCategory.tolls => s.expenseTolls,
    ExpenseCategory.washingDetailing => s.expenseWashing,
    ExpenseCategory.accessories => s.expenseAccessories,
    ExpenseCategory.fines => s.expenseFines,
    ExpenseCategory.other => s.expenseOther,
  };
}

extension Payment on Expense {
  String title(Strings s) => [category.nameIn(s), if (label.isNotEmpty) label].join(' · ');
}

extension PaidAmount on LocalRecord {
  String paid(Formats formats) {
    final amount = Decimal.parse(totalAmount!);
    return formats.exactMoney(amount, currency);
  }
}

/// Use the vehicle's actual payments, including pending ones. The timeline is newest first.
List<Expense> frequentExpenses(Iterable<LocalRecord> records, String vehicle) {
  final counts = <(ExpenseCategory, String), int>{};
  for (final record in records) {
    if (record.vehicleId != vehicle || record.syncStatus == SyncStatus.failed) continue;
    if (record.expense case final payment?) {
      counts.update((payment.category, payment.label), (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final ranked = <Expense>[];
  while (counts.isNotEmpty && ranked.length < 3) {
    final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    ranked.add(Expense(category: best.$1, label: best.$2));
    counts.remove(best);
  }
  return ranked;
}

/// The last payment on this vehicle for the same thing. One the server refused may never have
/// happened.
LocalRecord? lastPaymentFor(ExpenseCategory category, String label, String vehicle, Iterable<LocalRecord> records) {
  final wanted = label.trim().toLowerCase();
  return records
      .where(
        (record) =>
            record.vehicleId == vehicle &&
            record.syncStatus != SyncStatus.failed &&
            record.expense?.category == category &&
            record.expense?.label.trim().toLowerCase() == wanted,
      )
      .firstOrNull;
}
