import 'package:material_ui/material_ui.dart';

import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../domain/expense.dart';

/// What a payment is for.
class CategoryField extends StatelessWidget {
  const CategoryField(this.category, {super.key, required this.onChanged});
  final ExpenseCategory category;
  final ValueChanged<ExpenseCategory> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), signal = Signal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.expenseCategory, style: sans(15, color: signal.ink)),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: signal.panel,
            borderRadius: Radii.control,
            border: Border.all(color: signal.muted),
          ),
          child: DropdownButton<ExpenseCategory>(
            isExpanded: true,
            value: category,
            itemHeight: null,
            underline: const SizedBox.shrink(),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            dropdownColor: signal.panel,
            style: sans(17, color: signal.ink),
            items: [
              for (final category in ExpenseCategory.values)
                DropdownMenuItem(value: category, child: Text(category.nameIn(s))),
            ],
            onChanged: (category) => onChanged(category!),
          ),
        ),
      ],
    );
  }
}
