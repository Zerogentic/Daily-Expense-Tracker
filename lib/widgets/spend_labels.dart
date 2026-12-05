import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../screens/review_screen.dart';
import '../state.dart';
import '../theme.dart';
import 'txn_widgets.dart';

/// Overview card: how the month's spending splits into Need, Want and Regret,
/// and what the Regret part would grow to if saved instead.
class SpendMixCard extends StatelessWidget {
  const SpendMixCard({super.key});

  static const _unsortedColor = Color(0xFF6B7280);

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = state.period;
    final totals = state.labelTotalsFor(p);
    final unsorted = state.sumOver(p, state.unsortedIn);
    final total = totals.values.fold<double>(0, (s, v) => s + v) + unsorted;
    if (total <= 0) return const SizedBox.shrink();
    final waiting = state.toReview.length;
    final months = state.isMonthView ? 1 : state.monthsSoFar(p);
    final regretPerMonth = (totals[SpendLabel.regret] ?? 0) / months;
    int flex(double v) => (v / total * 1000).round();

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Need · Want · Regret',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.text)),
              ),
              if (waiting > 0)
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: AppColors.accent.withValues(alpha: 0.16),
                    foregroundColor: AppColors.accent,
                  ),
                  onPressed: () => openReview(context),
                  icon: const Icon(Icons.checklist_rounded, size: 18),
                  label: Text('Review $waiting', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Row(
                children: [
                  for (final l in SpendLabel.values)
                    if (flex(totals[l] ?? 0) > 0) Expanded(flex: flex(totals[l]!), child: Container(color: l.color)),
                  if (flex(unsorted) > 0) Expanded(flex: flex(unsorted), child: Container(color: _unsortedColor)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final l in SpendLabel.values)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                              width: 8, height: 8, decoration: BoxDecoration(color: l.color, shape: BoxShape.circle)),
                          const SizedBox(width: 6),
                          Text(l.label, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                        ],
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(moneyRound(totals[l] ?? 0),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.text)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (unsorted > 0) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => openUnsorted(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(color: _unsortedColor, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${moneyRound(unsorted)} not sorted (Unknown category)',
                        style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                      ),
                    ),
                    const Text('Sort',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.accent)),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.accent),
                  ],
                ),
              ),
            ),
          ],
          if (regretPerMonth >= 1) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.35),
                children: [
                  TextSpan(
                      text: months > 1
                          ? '${moneyRound(regretPerMonth)} a month of regret, invested instead: '
                          : 'Regret invested instead: '),
                  TextSpan(
                      text: '${moneyShort(AppState.sipValue(regretPerMonth, 10))} in 10 years',
                      style: const TextStyle(color: AppColors.good, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The Unknown spends of the period, to give each a category or a label.
void openUnsorted(BuildContext context) {
  final state = AppScope.read(context);
  final list = state.txnsInPeriod(state.period).where(state.isUnsorted).toList()
    ..sort((a, b) => b.amount.compareTo(a.amount));
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('Not sorted'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Text(
              'Biggest first. Tap one to give it a category or mark it Need, Want or Regret. '
              'The app learns the payee for next time.',
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(children: [for (final t in list) TxnTile(t)]),
          ),
        ],
      ),
    ),
  ));
}

/// "₹4,200 of regret is ₹50,400 a year, about ₹9.8L in 10 years in a SIP."
class RegretCost extends StatelessWidget {
  const RegretCost({super.key, required this.regret});

  final double regret;

  @override
  Widget build(BuildContext context) {
    if (regret <= 0) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.good.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          children: [
            Icon(Icons.emoji_events_rounded, color: AppColors.good, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text('No regrets this month so far. Keep it going!',
                  style: TextStyle(color: AppColors.text, fontSize: 13.5)),
            ),
          ],
        ),
      );
    }
    final grown = AppState.sipValue(regret, 10);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: SpendLabel.regret.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SpendLabel.regret.color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.trending_up_rounded, color: SpendLabel.regret.color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: const TextStyle(color: AppColors.text, fontSize: 13.5, height: 1.4),
                children: [
                  TextSpan(text: money(regret), style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: ' of regret a month is ${money(regret * 12)} a year. Put into a SIP instead, it could grow to about '),
                  TextSpan(
                      text: moneyShort(grown),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.good)),
                  const TextSpan(text: ' in 10 years.'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Need / Want / Regret chips for one expense.
class SpendLabelChips extends StatelessWidget {
  const SpendLabelChips({super.key, required this.txn});

  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final current = state.labelOf(txn);
    final chosen = state.chosenLabel(txn) != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(chosen ? 'Was it worth it?' : 'Was it worth it? (suggested)',
              style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final l in SpendLabel.values) ...[
                Expanded(
                  child: _LabelChip(
                    label: l,
                    on: current == l,
                    soft: !chosen,
                    onTap: () => state.setLabel(txn, l),
                  ),
                ),
                if (l != SpendLabel.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.label, required this.on, required this.soft, required this.onTap});

  final SpendLabel label;
  final bool on;

  /// A suggestion, not yet chosen: outlined instead of filled.
  final bool soft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = label.color;
    return Material(
      color: on && !soft ? c.withValues(alpha: 0.18) : AppColors.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: on ? c : AppColors.border, width: on ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Icon(label.icon, color: on ? c : AppColors.muted, size: 20),
              const SizedBox(height: 4),
              Text(label.label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13, color: on ? AppColors.text : AppColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

void openReview(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReviewScreen()));
