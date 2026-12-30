import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../history/domain/corrections.dart';
import '../domain/maintenance.dart';
import 'capture_draft.dart';

class _Task {
  _Task(String name) : description = TextEditingController(text: name);
  final TextEditingController description;
  final amount = TextEditingController();

  void dispose() {
    description.dispose();
    amount.dispose();
  }
}

/// Kinds of work to pick from instead of typing.
class TaskChoices extends StatelessWidget {
  const TaskChoices(this.tasks, {super.key, required this.onChosen});
  final List<String> tasks;
  final ValueChanged<String> onChosen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final task in tasks)
            // A long description may not push the next one out of reach.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: TextButton(
                onPressed: () => onChosen(task),
                child: Text(
                  task,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(15, color: Signal.of(context).action),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The visit fields share the form's vehicle, timestamp, reading, notes and files.
class VisitDraft {
  VisitDraft(this.currency);
  final String currency;
  final work = TextEditingController(), total = TextEditingController();
  final workshop = TextEditingController(), tags = TextEditingController();
  final _tasks = <_Task>[];
  VisitCategory category = VisitCategory.service;
  bool open = false;

  CaptureDraft? _capture;
  void bind(CaptureDraft draft) {
    _capture = draft;
    draft.bind({'work': work, 'total': total, 'workshop': workshop, 'tags': tags});
    if (draft.values['category'] case final String name) category = VisitCategory.values.asNameMap()[name] ?? category;
    for (final row in (draft.values['tasks'] as List<Object?>? ?? []).cast<Map<String, Object?>>()) {
      _addTask(row['description']! as String, row['amount']! as String);
    }
    open = _tasks.isNotEmpty || workshop.text.isNotEmpty || tags.text.isNotEmpty || draft.values.containsKey('notes');
  }

  void _addTask(String description, String amount) {
    final task = _Task(description)..amount.text = amount;
    _tasks.add(task);
    task.description.addListener(_saveTasks);
    task.amount.addListener(_saveTasks);
  }

  void _saveTasks() => _capture?.put('tasks', [
    for (final task in _tasks) {'description': task.description.text, 'amount': task.amount.text},
  ]);

  void restore(RecordEdit edit, Formats formats) {
    final record = edit.initial;
    final detail = record.visit!;
    category = detail.category;
    work.text = record.description;
    total.text = editNumber(formats, record.totalAmount);
    workshop.text = detail.workshop;
    tags.text = detail.tags?.join(', ') ?? '';
    for (final item in detail.items ?? const <WorkItem>[]) {
      _tasks.add(_Task(item.description)..amount.text = editNumber(formats, item.amount));
    }
    open = true;
  }

  void dispose() {
    for (final field in [work, total, workshop, tags]) {
      field.dispose();
    }
    for (final task in _tasks) {
      task.dispose();
    }
  }

  List<String> get labels =>
      tags.text.split(',').map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toSet().toList();

  /// Everything done, the description first, and the fields that say so.
  List<String> get tasks => [work.text, for (final task in _tasks) task.description.text];
  List<Listenable> get typing => [work, for (final task in _tasks) task.description];

  String? problem(Strings strings, Formats formats, String notes) {
    if (work.text.trim().isEmpty) return strings.visitMissing;
    if ([work, workshop, ..._tasks.map((task) => task.description)].any((field) => field.text.trim().length > 200) ||
        notes.trim().length > 5000 ||
        labels.any((tag) => tag.length > 100)) {
      return strings.visitLength;
    }
    if (_tasks.any((task) => task.description.text.trim().isEmpty)) return strings.visitInvalid;
    for (final field in [total, ..._tasks.map((task) => task.amount)]) {
      if (field.text.trim().isEmpty) continue;
      final amount = formats.read(field.text);
      if (amount == null || amount.scale > 3 || amount >= Decimal.parse('100000000000000')) return strings.visitInvalid;
    }
    return null;
  }

  Maintenance detail(Formats formats) => Maintenance(
    category: category,
    workshop: workshop.text.trim(),
    tags: labels,
    items: [
      for (final task in _tasks)
        WorkItem(description: task.description.text.trim(), amount: formats.read(task.amount.text)?.toStringAsFixed(3)),
    ],
  );

  String get amountCurrency =>
      total.text.trim().isNotEmpty || _tasks.any((task) => task.amount.text.trim().isNotEmpty) ? currency : '';

  static const _gap = SizedBox(height: Space.md);
  static const _numeric = TextInputType.numberWithOptions(decimal: true);

  List<Widget> primary(BuildContext context, List<String> suggestions, StateSetter update) {
    final s = Strings.of(context);
    final signal = Signal.of(context);
    return [
      SegmentedChoice(
        label: s.visitKind,
        options: {for (final kind in VisitCategory.values) kind: visitKind(kind, s)},
        selected: category,
        onSelected: (kind) => update(() {
          category = kind;
          _capture?.put('category', kind.name);
        }),
      ),
      _gap,
      LabelledField(label: s.visitWork, controller: work, capitalization: TextCapitalization.sentences),
      TaskChoices(
        suggestions,
        onChosen: (task) => update(() {
          if (work.text.trim().isEmpty) {
            work.text = task;
          } else if (work.text.trim() != task && !_tasks.any((row) => row.description.text.trim() == task)) {
            _addTask(task, '');
            _saveTasks();
            open = true;
          }
        }),
      ),
      LabelledField(label: s.inUnit(s.visitTotal, currency), controller: total, keyboard: _numeric),
      const SizedBox(height: 4),
      Text(s.visitPriceHint, style: sans(13, color: signal.muted)),
      _gap,
    ];
  }

  List<Widget> extra(Strings s, StateSetter update, Widget time, Widget notes) => [
    Disclosure(title: s.visitMore, hint: s.visitHint, open: open, onPressed: () => update(() => open = !open)),
    if (open) ...[
      _gap,
      time,
      _gap,
      LabelledField(label: s.visitWorkshop, controller: workshop, capitalization: TextCapitalization.words),
      for (final task in _tasks) ...[
        _gap,
        LabelledField(
          key: ObjectKey(task),
          label: s.visitTask,
          controller: task.description,
          capitalization: TextCapitalization.sentences,
        ),
        _gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: LabelledField(
                label: s.inUnit(s.visitAmount, currency),
                controller: task.amount,
                keyboard: _numeric,
              ),
            ),
            TextButton(
              onPressed: () => update(() {
                _tasks.remove(task);
                task.dispose();
                _saveTasks();
              }),
              child: Text(s.remove),
            ),
          ],
        ),
      ],
      TextButton(
        onPressed: () => update(() {
          _addTask('', '');
          _saveTasks();
        }),
        child: Text(s.visitAdd),
      ),
      LabelledField(label: s.visitTags, controller: tags),
      _gap,
      notes,
    ],
  ];
}
