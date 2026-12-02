import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../models.dart';
import '../screens/add_txn_screen.dart';
import '../state.dart';
import '../theme.dart';
import 'spend_labels.dart';
import 'split_widgets.dart';

class CategoryIcon extends StatelessWidget {
  const CategoryIcon(this.category, {super.key, this.size = 42});

  final Category category;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: category.color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(category.icon, color: category.color, size: size * 0.5),
    );
  }
}

class TxnTile extends StatelessWidget {
  const TxnTile(this.txn, {super.key});

  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final cat = categoryFor(txn.category);
    final state = AppScope.of(context);
    final refunded = txn.isExpense ? state.refundedFor(txn) : 0.0;
    final shifted = txn.budgetMonth.year != txn.date.year || txn.budgetMonth.month != txn.date.month;
    final subtitle = [
      if (shifted) 'Counts in ${monthShort(txn.budgetMonth)}',
      if (state.ledgerFor(txn).any((e) => e.kind == LedgerKind.split)) 'Split',
      if (state.ledgerFor(txn).any((e) => e.kind == LedgerKind.paidForMe)) 'Paid by a friend',
      if (state.ledgerFor(txn).any((e) => e.kind == LedgerKind.settle)) 'Settle-up',
      if (refunded > 0)
        refunded >= txn.amount - 0.005 ? 'Fully refunded' : 'Refunded ${money(refunded)}',
      if (!txn.isExpense && state.usedAsRefund(txn) > 0 && txn.category != 'refund') 'Refund',
      if (txn.excluded) 'Not counted',
      cat.label,
      if (txn.account.isNotEmpty) txn.account,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showTxnDetails(context, txn),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            CategoryIcon(cat),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(displayTitle(txn),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Builder(builder: (context) {
              final net = state.netAmount(txn);
              final reduced = net < txn.amount - 0.005;
              final gone = txn.excluded || net <= 0 || txn.isCardBill;
              final sign = txn.isExpense ? '−' : '+';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$sign${money(gone ? txn.amount : net)}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: gone ? AppColors.muted : amountColor(txn),
                    ),
                  ),
                  if (gone)
                    Padding(padding: const EdgeInsets.only(top: 3), child: _statusTag(state, txn))
                  else if (state.labelable(txn) && state.labelOf(txn) == SpendLabel.regret)
                    Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Tag('Regret', color: SpendLabel.regret.color))
                  else if (reduced)
                    Text('of ${money(txn.amount)}', style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// Spending in plain text colour, money in green, investments in blue.
/// Red is kept for warnings.
Color amountColor(Txn t) => t.isSaving ? AppColors.accent2 : (t.isExpense ? AppColors.text : AppColors.receive);

/// Why an amount isn't counted, as a small tag (instead of striking it out).
Widget _statusTag(AppState state, Txn t) {
  if (t.isCardBill) {
    return Tag('Card bill · for ${monthShort(DateTime(t.date.year, t.date.month - 1))}', color: const Color(0xFF818CF8));
  }
  if (!t.excluded && t.isExpense) return const Tag('Refunded', color: AppColors.receive);
  if (!t.excluded) return const Tag('Refund', color: AppColors.receive);
  return const Tag('Not counted');
}

final _phoneTitle = RegExp(r'^\+?[\d\s-]{10,16}$');

/// The transaction's name, with bare phone numbers shown as "UPI to 98765 43210".
String displayTitle(Txn t) {
  final title = t.title.trim();
  if (!_phoneTitle.hasMatch(title)) return title;
  final digits = title.replaceAll(RegExp(r'[^0-9]'), '');
  final last = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  final pretty = last.length == 10 ? '${last.substring(0, 5)} ${last.substring(5)}' : last;
  return t.isExpense ? 'UPI to $pretty' : 'UPI from $pretty';
}

/// Grid of categories in a bottom sheet; returns the chosen key.
Future<String?> pickCategory(BuildContext context, {required bool income, String? selected}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
    builder: (ctx) {
      Future<void> addNew() async {
        final key = await createCategory(ctx, income: income);
        if (key != null && ctx.mounted) Navigator.pop(ctx, key);
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Choose a category',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                  ),
                  IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: AppColors.muted)),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                child: CategorySections(
                  income: income,
                  selected: selected,
                  onSelected: (key) => Navigator.pop(ctx, key),
                  onAdd: addNew,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Categories for one direction of money, under group headings:
/// Expenses + Investments for money out, Income + Investments for money in.
class CategorySections extends StatelessWidget {
  const CategorySections({super.key, required this.income, required this.onSelected, this.selected, this.onAdd});

  final bool income;
  final ValueChanged<String> onSelected;
  final String? selected;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final main = categoriesIn(income ? CategoryGroup.income : CategoryGroup.expense);
    final invest = categoriesIn(CategoryGroup.investment).where((c) => c.income == income).toList();
    Widget heading(String text, String? note) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: text.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 11.5, letterSpacing: 0.8, fontWeight: FontWeight.w700, color: AppColors.muted)),
              if (note != null)
                TextSpan(text: '  ·  $note', style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ]),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(income ? 'Income' : 'Expenses', null),
        CategoryGrid(categories: main, selected: selected, onSelected: onSelected, onAdd: onAdd),
        if (invest.isNotEmpty) ...[
          const SizedBox(height: 22),
          heading('Investments', income ? 'money back, not income' : 'not counted as spending'),
          CategoryGrid(categories: invest, selected: selected, onSelected: onSelected),
        ],
      ],
    );
  }
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.categories, required this.onSelected, this.selected, this.onAdd});

  final List<Category> categories;
  final ValueChanged<String> onSelected;
  final String? selected;

  /// Shows a "New category" tile that creates a category.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    // Two columns of icon + name rows, so long names fit on one or two lines.
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 10) / 2;
      Widget tile({required Widget icon, required String label, required bool on, required Color color, required VoidCallback onTap}) {
        return SizedBox(
          width: w,
          child: Material(
            color: on ? color.withValues(alpha: 0.14) : AppColors.surface2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: on ? color : Colors.transparent, width: 1.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
                child: Row(
                  children: [
                    icon,
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.2,
                          color: on ? AppColors.text : const Color(0xFFD5DCEB),
                          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final c in categories)
            tile(
              icon: CategoryIcon(c, size: 36),
              label: c.label,
              on: selected == c.key,
              color: c.color,
              onTap: () => onSelected(c.key),
            ),
          if (onAdd != null)
            tile(
              icon: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.6), width: 1.5),
                ),
                child: const Icon(Icons.add_rounded, color: AppColors.accent, size: 20),
              ),
              label: 'New category',
              on: false,
              color: AppColors.accent,
              onTap: onAdd!,
            ),
        ],
      );
    });
  }
}

/// Sheet for creating a category, or editing [existing]; returns its key, or null if cancelled.
Future<String?> createCategory(BuildContext context,
    {required bool income, Category? existing, bool asInvestment = false}) async {
  final name = TextEditingController(text: existing?.label ?? '');
  var iconIndex = existing == null ? 0 : categoryIconChoices.indexOf(existing.icon);
  var colorIndex = existing == null ? 0 : categoryColorChoices.indexOf(existing.color);
  if (iconIndex < 0) iconIndex = 0;
  if (colorIndex < 0) colorIndex = 0;
  var reset = false;
  var saving = existing?.saving ?? asInvestment;
  final canReset = existing != null && !existing.custom && categoryOverrides.containsKey(existing.key);
  final state = AppScope.read(context);

  final created = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final color = categoryColorChoices[colorIndex];
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                          existing != null ? 'Edit category' : (income ? 'New income category' : 'New expense category'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                    ),
                    IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: AppColors.muted)),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(categoryIconChoices[iconIndex], color: color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: name,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        decoration: fieldDecoration('Name', hint: income ? 'e.g. Freelance' : 'e.g. Pets, Gym, Gifts'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Icon', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < categoryIconChoices.length; i++)
                      GestureDetector(
                        onTap: () => setSheet(() => iconIndex = i),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: i == iconIndex ? color.withValues(alpha: 0.2) : AppColors.surface2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: i == iconIndex ? color : Colors.transparent, width: 1.5),
                          ),
                          child: Icon(categoryIconChoices[i],
                              size: 22, color: i == iconIndex ? color : AppColors.muted),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Colour', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < categoryColorChoices.length; i++)
                      GestureDetector(
                        onTap: () => setSheet(() => colorIndex = i),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: categoryColorChoices[i],
                            shape: BoxShape.circle,
                            border: Border.all(color: i == colorIndex ? AppColors.text : Colors.transparent, width: 2.5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Material(
                  color: AppColors.surface2,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    value: saving,
                    activeThumbColor: AppColors.accent,
                    title: Text(income ? 'Money back from savings' : 'Counts as savings'),
                    subtitle: Text(
                      income
                          ? 'Redemptions, matured deposits. Not counted as income.'
                          : 'Investments, deposits. Not counted as spending or in budgets.',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    onChanged: (v) => setSheet(() => saving = v),
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                  onPressed: () {
                    if (name.text.trim().isEmpty) return;
                    Navigator.pop(ctx, true);
                  },
                  child: Text(existing != null ? 'Save changes' : 'Create category'),
                ),
                if (canReset) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      reset = true;
                      Navigator.pop(ctx, false);
                    },
                    child: const Text('Reset to original name and icon'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
  if (reset && existing != null) {
    await state.resetCategory(existing);
    return existing.key;
  }
  if (created != true) return null;
  if (existing != null) {
    await state.updateCategory(existing,
        label: name.text.trim(), iconIndex: iconIndex, colorIndex: colorIndex, saving: saving);
    return existing.key;
  }
  return state.addCategory(name.text.trim(),
      income: income, iconIndex: iconIndex, colorIndex: colorIndex, saving: saving);
}

Future<void> showTxnDetails(BuildContext context, Txn txn) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        title: Text(txn.isExpense ? 'Expense' : 'Money received'),
      ),
      body: _TxnDetails(txnId: txn.id),
    ),
  ));
}

class _TxnDetails extends StatelessWidget {
  const _TxnDetails({required this.txnId});

  final int? txnId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final found = state.txns.where((t) => t.id == txnId);
    if (found.isEmpty) return const SizedBox(height: 120);
    final txn = found.first;
    final cat = categoryFor(txn.category);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryIcon(cat, size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(displayTitle(txn),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                      const SizedBox(height: 2),
                      Text('${dayHeader(txn.date)}, ${timeOfDay(txn.date)}',
                          style: const TextStyle(color: AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Builder(builder: (context) {
              final net = state.netAmount(txn);
              final gone = net <= 0 || txn.isCardBill;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      '${txn.isExpense ? '−' : '+'}${money(gone ? txn.amount : net)}',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: gone ? AppColors.muted : amountColor(txn),
                      ),
                    ),
                  ),
                  if (gone) ...[const SizedBox(width: 10), _statusTag(state, txn)],
                ],
              );
            }),
            if (state.netAmount(txn) < txn.amount - 0.005)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  txn.isExpense
                      ? 'Paid ${money(txn.amount)} · ${money(state.refundedFor(txn))} refunded'
                      : 'Received ${money(txn.amount)} · ${money(state.usedAsRefund(txn))} counted as refund',
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ),
            const SizedBox(height: 16),
            _row(txn.isExpense ? 'Paid to' : 'From', txn.merchant.isEmpty ? 'Add a name' : txn.merchant,
                onTap: () => renamePayee(context, txn)),
            _row('Amount', '${money(txn.amount)} · ${dayMonth(txn.date)}, ${timeOfDay(txn.date)}',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(existing: txn)))),
            if (txn.isExpense && !txn.isCardBill && !txn.isSaving) ...[
              Material(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  value: state.onCard(txn),
                  activeThumbColor: AppColors.accent,
                  secondary: const Icon(Icons.credit_card_rounded, color: Color(0xFF818CF8)),
                  title: const Text('Paid by credit card'),
                  subtitle: const Text('Counted now, paid with next month\'s card bill',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  onChanged: (on) => state.setOnCard(txn, on),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (txn.isCardBill)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'A credit card bill: the purchases were counted when you made them, so this isn\'t counted again. '
                  'It does lower what\'s free to save this month.',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4),
                ),
              ),
            if (movesToNextMonth(txn)) ...[
              Material(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: Builder(builder: (context) {
                  final next = DateTime(txn.date.year, txn.date.month + 1);
                  final inNext = txn.budgetMonth.year == next.year && txn.budgetMonth.month == next.month;
                  return SwitchListTile(
                    value: inNext,
                    activeThumbColor: AppColors.accent,
                    secondary: const Icon(Icons.event_repeat_rounded, color: AppColors.accent),
                    title: Text('Count in ${monthTitle(next)}'),
                    subtitle: Text(
                      inNext
                          ? 'Paid ${dayMonth(txn.date)}, for ${monthTitle(next)}'
                          : 'Counts in ${monthTitle(txn.date)}, when it was paid',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    onChanged: (on) => state.setCountMonth(txn, on ? next : DateTime(txn.date.year, txn.date.month)),
                  );
                }),
              ),
              const SizedBox(height: 8),
            ],
            _row('Category', cat.label, onTap: () async {
              final key = await pickCategory(context, income: !txn.isExpense, selected: txn.category);
              if (key != null && key != txn.category && context.mounted) {
                await changeCategory(context, txn, key);
              }
            }),
            if (state.labelable(txn)) SpendLabelChips(txn: txn),
            if (txn.account.isNotEmpty) _row('Account', txn.account),
            const SizedBox(height: 4),
            Material(
              color: AppColors.surface2,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                value: !txn.excluded,
                activeThumbColor: AppColors.accent,
                title: Text(txn.isSaving
                    ? (txn.isExpense ? 'Count as savings' : 'Count as money back from savings')
                    : (txn.isExpense ? 'Count as an expense' : 'Count as income')),
                subtitle: Text(
                  txn.excluded
                      ? 'Left out of totals and budgets'
                      : (txn.isSaving
                          ? 'Included in your invested total'
                          : 'Turn off for transfers between your own accounts and similar'),
                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
                onChanged: (on) => state.setExcluded(txn, !on),
              ),
            ),
            const SizedBox(height: 4),
            _row('Note', txn.note.isEmpty ? 'Add a note' : txn.note,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AddTxnScreen(existing: txn)))),
            PeopleSection(txn: txn),
            if (txn.isExpense) _RefundsSection(txn: txn),
            if (!txn.isExpense && state.refundedExpensesOf(txn).isNotEmpty) _RefundOfSection(txn: txn),
            const SizedBox(height: 24),
            Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.bad),
                onPressed: () async {
                  final ok = await confirm(context, 'Delete this transaction?', 'This cannot be undone.');
                  if (ok) {
                    await state.deleteTxn(txn);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Delete transaction'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A label and value; tappable rows (with a chevron) edit that value.
  Widget _row(String label, String value, {VoidCallback? onTap}) {
    final empty = value.startsWith('Add ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 2),
        child: Row(
          children: [
            SizedBox(width: 90, child: Text(label, style: const TextStyle(color: AppColors.muted))),
            Expanded(
              child: Text(value,
                  style: TextStyle(
                      color: empty ? AppColors.accent : AppColors.text,
                      fontWeight: empty ? FontWeight.w500 : FontWeight.w600)),
            ),
            if (onTap != null) const Icon(Icons.chevron_right_rounded, color: AppColors.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Delete'}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.bad),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Changes a transaction's category, then offers to move other transactions
/// from the same merchant too, and remembers the choice for next time.
Future<void> changeCategory(BuildContext context, Txn txn, String category) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final label = categoryFor(category).label;
  await state.setCategory(txn, category);
  if (txn.merchant.isEmpty) return;

  final similar = state.similarTxns(txn).where((t) => t.category != category).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  if (similar.isEmpty) {
    await state.rememberCategory(txn.merchant, category);
    messenger.showSnackBar(SnackBar(content: Text('Got it. ${txn.merchant} will be $label from now on.')));
    return;
  }
  if (!context.mounted) return;

  final total = similar.fold<double>(0, (s, t) => s + t.amount);
  final applyAll = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Update similar transactions?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Found ${similar.length} other transaction${similar.length == 1 ? '' : 's'} from ${txn.merchant} '
            '(${money(total)} in total). Move ${similar.length == 1 ? 'it' : 'them'} to $label too?',
            style: const TextStyle(color: AppColors.text, height: 1.4),
          ),
          const SizedBox(height: 14),
          for (final t in similar.take(4))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CategoryIcon(categoryFor(t.category), size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${dayMonth(t.date)} · ${categoryFor(t.category).label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  ),
                  Text(money(t.amount),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: amountColor(t))),
                ],
              ),
            ),
          if (similar.length > 4)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('and ${similar.length - 4} more',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Just this one')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text('Update all ${similar.length + 1}'),
        ),
      ],
    ),
  );

  if (applyAll == true) {
    await state.applyCategory(similar, category);
    await state.rememberCategory(txn.merchant, category);
    messenger.showSnackBar(SnackBar(
      content: Text('Moved ${similar.length + 1} transactions to $label. New ${txn.merchant} payments will go there too.'),
    ));
  }
}

/// Asks for a payee name, then offers to use it for every transaction with
/// the same payee.
Future<void> renamePayee(BuildContext context, Txn txn) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final controller = TextEditingController(text: txn.merchant);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(txn.isExpense ? 'Who did you pay?' : 'Who paid you?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: fieldDecoration('Name', hint: 'e.g. Raju (plumber), Landlord, Milk'),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
      ],
    ),
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;

  final others = txn.merchant.isEmpty ? <Txn>[] : state.similarTxnsAnyDirection(txn);
  var all = false;
  if (others.isNotEmpty) {
    all = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppColors.surface,
            title: const Text('Rename the others too?'),
            content: Text(
              '${others.length} other transaction${others.length == 1 ? '' : 's'} also show "${txn.merchant}". '
              'Rename ${others.length == 1 ? 'it' : 'them'} to "${name.trim()}" as well?',
              style: const TextStyle(color: AppColors.text, height: 1.4),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Just this one')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Rename all ${others.length + 1}')),
            ],
          ),
        ) ??
        false;
  } else if (txn.merchant.isNotEmpty) {
    all = true;
  }
  await state.renamePayee(txn, name, all: all);
  messenger.showSnackBar(SnackBar(content: Text('Saved as ${name.trim()}.')));
}

// ---------------- Refunds ----------------

class _RefundsSection extends StatelessWidget {
  const _RefundsSection({required this.txn});

  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final links = state.refundsOf(txn);
    final refunded = state.refundedFor(txn);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
        decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.replay_rounded, size: 18, color: AppColors.receive),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Refunds', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                ),
                if (refunded > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text('You paid ${money(state.remainingToRefund(txn))}',
                        style: const TextStyle(fontSize: 12.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
            if (links.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6, right: 8),
                child: Text('Got money back for this? Link the refund so it comes off your spending.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ),
            for (final (income, link) in links)
              Row(
                children: [
                  Expanded(
                    child: Text('${dayMonth(income.date)} · ${income.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.text)),
                  ),
                  Text('+${money(link.amount)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.receive)),
                  IconButton(
                    tooltip: 'Unlink',
                    icon: const Icon(Icons.link_off_rounded, size: 18, color: AppColors.muted),
                    onPressed: () => state.unlinkRefund(link),
                  ),
                ],
              ),
            if (state.remainingToRefund(txn) > 0)
              TextButton.icon(
                onPressed: () => linkRefundFlow(context, txn),
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: Text(links.isEmpty ? 'Link a refund' : 'Link another refund'),
              ),
          ],
        ),
      ),
    );
  }
}

/// On an income: which expenses it refunds, and how much still counts as income.
class _RefundOfSection extends StatelessWidget {
  const _RefundOfSection({required this.txn});

  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final links = state.refundedExpensesOf(txn);
    final left = state.availableToLink(txn);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
        decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.replay_rounded, size: 18, color: AppColors.receive),
                SizedBox(width: 8),
                Text('Refund for', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
              ],
            ),
            for (final (expense, link) in links)
              Row(
                children: [
                  Expanded(
                    child: Text('${dayMonth(expense.date)} · ${expense.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.text)),
                  ),
                  Text(money(link.amount),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text)),
                  IconButton(
                    tooltip: 'Unlink',
                    icon: const Icon(Icons.link_off_rounded, size: 18, color: AppColors.muted),
                    onPressed: () => state.unlinkRefund(link),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 8, 8),
              child: Text(
                left > 0 ? '${money(left)} of this still counts as income.' : 'None of this counts as income.',
                style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the user pick income from the 90 days after [expense] (or add one by
/// hand) and link it, fully or partly, as a refund.
Future<void> linkRefundFlow(BuildContext context, Txn expense) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final candidates = state.refundCandidates(expense);
  final until = expense.date.add(const Duration(days: 90));

  final picked = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Link a refund',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                ),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: AppColors.muted)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'Money you received from ${dayMonth(expense.date)} to ${dayMonth(until)}. '
              'Pick the one that refunded ${expense.title} (${money(expense.amount)}).',
              style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
            ),
          ),
          if (candidates.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Text('No money received in that period is available to link.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final c in candidates)
                    ListTile(
                      leading: CategoryIcon(categoryFor(c.category), size: 36),
                      title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        [
                          dayHeader(c.date),
                          if (state.usedAsRefund(c) > 0) '${money(state.availableToLink(c))} available',
                        ].join(' · '),
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                      trailing: Text('+${money(c.amount)}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.receive)),
                      onTap: () => Navigator.pop(ctx, c),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: const BorderSide(color: AppColors.border),
              ),
              onPressed: () => Navigator.pop(ctx, 'manual'),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Add a refund manually'),
            ),
          ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;

  final remaining = state.remainingToRefund(expense);
  if (picked is Txn) {
    final available = state.availableToLink(picked);
    final max = available < remaining ? available : remaining;
    final result = await _refundDialog(context,
        max: max,
        intro: '${picked.title} sent you ${money(picked.amount)} on ${dayMonth(picked.date)}. '
            'How much of it was a refund for ${expense.title}?');
    if (result == null) return;
    await state.linkRefund(expense, picked, result.amount);
    messenger.showSnackBar(SnackBar(content: Text('Linked a ${money(result.amount)} refund.')));
  } else {
    final result = await _refundDialog(context,
        max: remaining,
        manual: true,
        firstDate: expense.date,
        intro: 'Record money you got back for ${expense.title}. It is added to Activity as a refund.');
    if (result == null) return;
    await state.addManualRefund(expense, amount: result.amount, date: result.date, note: result.note);
    messenger.showSnackBar(SnackBar(content: Text('Added a ${money(result.amount)} refund.')));
  }
}

/// Amount (and for a manual refund, date and note) of a refund.
Future<({double amount, DateTime date, String note})?> _refundDialog(
  BuildContext context, {
  required double max,
  required String intro,
  bool manual = false,
  DateTime? firstDate,
}) {
  String fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  final amount = TextEditingController(text: fmt(max));
  final note = TextEditingController();
  final now = DateTime.now();
  var date = now;
  String? error;

  return showDialog<({double amount, DateTime date, String note})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(manual ? 'Add a refund' : 'Refund amount'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(intro, style: const TextStyle(color: AppColors.muted, height: 1.4)),
              const SizedBox(height: 14),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: fieldDecoration('Refund amount').copyWith(
                  prefixText: '₹ ',
                  helperText: 'Up to ${money(max)}. Lower it for a partial refund.',
                  errorText: error,
                ),
              ),
              if (manual) ...[
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final first = firstDate ?? DateTime(2015);
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date.isBefore(first) ? first : date,
                      firstDate: DateTime(first.year, first.month, first.day),
                      lastDate: now,
                    );
                    if (picked != null) setDialog(() => date = DateTime(picked.year, picked.month, picked.day, 12));
                  },
                  child: InputDecorator(
                    decoration: fieldDecoration('Date received'),
                    child: Text(dayHeader(date), style: const TextStyle(color: AppColors.text)),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: fieldDecoration('Note (optional)', hint: 'e.g. Cash back from shop'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(amount.text.trim());
              if (v == null || v <= 0) {
                setDialog(() => error = 'Enter an amount');
                return;
              }
              if (v > max + 0.005) {
                setDialog(() => error = 'Can be at most ${money(max)}');
                return;
              }
              Navigator.pop(ctx, (amount: v, date: date, note: note.text));
            },
            child: Text(manual ? 'Add refund' : 'Link refund'),
          ),
        ],
      ),
    ),
  );
}
