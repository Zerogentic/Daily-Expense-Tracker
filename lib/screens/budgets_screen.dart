import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/txn_widgets.dart';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final m = state.month;
    final spent = state.spentIn(m);
    final total = state.totalBudget;

    final cats = expenseCategories.where((c) => !c.saving).toList();
    final limited = cats.where((c) => state.budgets.containsKey(c.key)).toList()
      ..sort((a, b) {
        final fa = state.spentInCategory(m, a.key) / state.budgets[a.key]!;
        final fb = state.spentInCategory(m, b.key) / state.budgets[b.key]!;
        return fb.compareTo(fa);
      });

    // Categories without a limit that you actually spend on, with a suggestion
    // from the last three months.
    final suggestions = <(Category, double, double)>[];
    for (final c in cats.where((c) => !state.budgets.containsKey(c.key))) {
      final past = [for (var i = 1; i <= 3; i++) state.spentInCategory(DateTime(m.year, m.month - i), c.key)];
      final months = past.where((v) => v > 0).length;
      final avg = months == 0 ? 0.0 : past.fold<double>(0, (s, v) => s + v) / months;
      final now = state.spentInCategory(m, c.key);
      final base = avg > 0 ? avg : now;
      if (base <= 0) continue;
      suggestions.add((c, now, suggestLimit(base)));
    }
    suggestions.sort((a, b) => b.$3.compareTo(a.$3));

    final attention = limited.where((c) => state.spentInCategory(m, c.key) >= state.budgets[c.key]! * 0.8).length;
    final left = total == null ? 0.0 : total - spent;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: heroDecoration,
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () => _editBudget(context, AppState.totalBudgetKey, 'Monthly budget', total),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    RingProgress(
                      value: total == null ? 0 : spent / total,
                      color: total == null ? AppColors.accent : usageColor(spent / total),
                      size: 84,
                      stroke: 9,
                      child: Text(total == null ? '—' : '${(spent / total * 100).round()}%',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Monthly budget · ${monthShort(m)}',
                              style: const TextStyle(color: heroSoft, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text(total == null ? 'Not set' : money(total),
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                          const SizedBox(height: 4),
                          Text(
                            total == null
                                ? 'Tap to set a limit for the whole month'
                                : (left >= 0 ? '${money(left)} left · ${money(spent)} spent' : '${money(-left)} over budget'),
                            style: TextStyle(color: left >= 0 ? heroSoft : AppColors.spend, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.edit_rounded, color: heroSoft, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (attention > 0) ...[
          const SizedBox(height: 12),
          Panel(
            color: AppColors.warn.withValues(alpha: 0.08),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: AppColors.warn),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$attention budget${attention == 1 ? ' is' : 's are'} at 80% or more this month.',
                    style: const TextStyle(color: AppColors.text),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SectionTitle('Category limits'),
        if (limited.isEmpty)
          const Panel(
            child: Text('No category limits yet. Pick one below to keep an eye on it.',
                style: TextStyle(color: AppColors.muted)),
          )
        else
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final c in limited)
                  _BudgetRow(
                    category: c,
                    spent: state.spentInCategory(m, c.key),
                    limit: state.budgets[c.key],
                    onTap: () => _editBudget(context, c.key, c.label, state.budgets[c.key]),
                  ),
              ],
            ),
          ),
        if (suggestions.isNotEmpty) ...[
          const SectionTitle('Set limits'),
          const Padding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, 10),
            child: Text('Suggested from your average over the last 3 months. Tap to set or change it.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final (c, now, suggested) in suggestions)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _editBudget(context, c.key, c.label, null, suggested: suggested),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          CategoryIcon(c, size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.label, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.text)),
                                Text('${money(now)} this month',
                                    style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('Set ${money(suggested)}',
                                style: const TextStyle(
                                    fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.accent)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: () async {
              final key = await pickCategory(context, income: false);
              if (key == null || !context.mounted) return;
              final c = categoryFor(key);
              await _editBudget(context, key, c.label, state.budgets[key]);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Limit another category'),
          ),
        ),
      ],
    );
  }

  Future<void> _editBudget(BuildContext context, String key, String label, double? current, {double? suggested}) async {
    final start = current ?? suggested;
    final controller = TextEditingController(text: start == null ? '' : start.toStringAsFixed(0));
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(label),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: fieldDecoration('Monthly limit', hint: 'e.g. 5000').copyWith(prefixText: '₹ '),
        ),
        actions: [
          if (current != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: const Text('Remove')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text) ?? 0),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result != null && context.mounted) {
      await AppScope.read(context).setBudget(key, result);
    }
  }
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({required this.category, required this.spent, required this.limit, required this.onTap});

  final Category category;
  final double spent;
  final double? limit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = limit;
    final fraction = l == null || l <= 0 ? 0.0 : spent / l;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            CategoryIcon(category, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(category.label,
                            style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.text)),
                      ),
                      Text(
                        l == null ? money(spent) : '${money(spent)} / ${money(l)}',
                        style: const TextStyle(fontSize: 13, color: AppColors.text, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  UsageBar(fraction: fraction, color: usageColor(fraction)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round monthly limit a little above typical spending: ₹1,170 → ₹1,500.
double suggestLimit(double typical) {
  final step = typical < 2000 ? 500.0 : (typical < 20000 ? 1000.0 : 5000.0);
  return ((typical * 1.1) / step).ceil() * step;
}
