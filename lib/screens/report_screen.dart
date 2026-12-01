import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../services/insights.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/insight_widgets.dart';
import '../widgets/txn_widgets.dart';

/// The month-end report: score, what changed, Need/Want vs 50/30/20,
/// investing habit, and up to 3 actions for next month.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = MonthReport.build(state, month);
    final prev = MonthReport.build(state, DateTime(month.year, month.month - 1));
    final hasPrev = state.txnsIn(DateTime(month.year, month.month - 1)).isNotEmpty;
    final name = monthTitle(month).split(' ').first;
    final nextName = monthTitle(DateTime(month.year, month.month + 1)).split(' ').first;
    final prevName = monthTitle(DateTime(month.year, month.month - 1)).split(' ').first;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        title: Text('$name report'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          // ---- Score
          Container(
            decoration: heroDecoration,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text('Money health', style: TextStyle(color: heroSoft, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                ScoreRing(score: r.score, size: 120),
                const SizedBox(height: 10),
                if (hasPrev)
                  Text(
                    r.score == prev.score
                        ? 'Same as $prevName'
                        : '${r.score > prev.score ? 'Up' : 'Down'} ${(r.score - prev.score).abs()} from $prevName',
                    style: TextStyle(
                        color: r.score >= prev.score ? AppColors.good : AppColors.spend, fontWeight: FontWeight.w700),
                  ),
                const SizedBox(height: 14),
                Text(
                  [
                    'Spent ${money(r.spent)}',
                    if (r.invested > 0) 'invested ${money(r.invested)}',
                    if (r.savedRate != null) 'kept ${(r.savedRate! * 100).round()}% of income',
                  ].join(' · '),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
                ),
                if (r.prevSpent > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    r.spent <= r.prevSpent
                        ? '${money(r.prevSpent - r.spent)} less spent than $prevName'
                        : '${money(r.spent - r.prevSpent)} more spent than $prevName',
                    style: const TextStyle(color: heroSoft, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                for (final p in r.parts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(p.label,
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                            ),
                            Text('${p.points}/${p.outOf}',
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: p.points / p.outOf,
                            minHeight: 6,
                            backgroundColor: AppColors.surface2,
                            color: scoreColor((p.points / p.outOf * 100).round()),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(p.note, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // ---- Actions
          if (r.actions.isNotEmpty) ...[
            SectionTitle('Your actions for $nextName'),
            for (final a in r.actions) _ActionCard(insight: a, done: state.dismissedNudges.contains(a.key)),
          ],

          // ---- What changed
          if (r.changes.isNotEmpty) ...[
            const SectionTitle('What changed'),
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  for (final c in r.changes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          CategoryIcon(categoryFor(c.category), size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(categoryFor(c.category).label,
                                    style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.text)),
                                Text(
                                  c.average <= 0 ? 'New this month' : 'Usually ${money(c.average)}',
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(money(c.now),
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (c.percent != null)
                                    Icon(c.diff > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                                        size: 13, color: c.diff > 0 ? AppColors.warn : AppColors.good),
                                  Text(
                                    c.percent == null ? 'new' : '${c.percent!.abs()}%',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: c.diff > 0 ? AppColors.warn : AppColors.good),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],

          // ---- 50/30/20
          if (r.received > 0) ...[
            const SectionTitle('Needs · Wants · Saved'),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Share of income, against the 50/30/20 rule of thumb.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 12),
                  _RuleRow(
                    label: 'Needs',
                    share: (r.labels[SpendLabel.need] ?? 0) / r.received,
                    target: 0.5,
                    color: SpendLabel.need.color,
                    goodBelow: true,
                  ),
                  _RuleRow(
                    label: 'Wants',
                    share: ((r.labels[SpendLabel.want] ?? 0) + (r.labels[SpendLabel.regret] ?? 0)) / r.received,
                    target: 0.3,
                    color: SpendLabel.want.color,
                    goodBelow: true,
                  ),
                  _RuleRow(
                    label: 'Saved',
                    share: (r.savedRate ?? 0).clamp(0, 1).toDouble(),
                    target: 0.2,
                    color: AppColors.good,
                    goodBelow: false,
                  ),
                ],
              ),
            ),
          ],

          // ---- Investing habit
          const SectionTitle('Investing habit'),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (var i = 2; i >= 0; i--) ...[
                      Expanded(
                        child: Builder(builder: (context) {
                          final m = DateTime(month.year, month.month - i);
                          final v = state.savedIn(m);
                          return Column(
                            children: [
                              Icon(v > 0 ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                  color: v > 0 ? AppColors.good : AppColors.border, size: 26),
                              const SizedBox(height: 4),
                              Text(monthShort(m), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                              Text(v > 0 ? moneyShort(v) : '—',
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                            ],
                          );
                        }),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  r.investedMonths == 3
                      ? 'You invested every month. Consistency matters more than amount.'
                      : 'You invested in ${r.investedMonths} of the last 3 months. A fixed SIP or RD on salary day makes it automatic.',
                  style: const TextStyle(color: AppColors.text, height: 1.4),
                ),
                if (r.leftover >= 1000) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${money(r.leftover)} was left over in $name without being invested. '
                    'Money sitting in a savings account usually earns 2.5–3.5% a year.',
                    style: const TextStyle(color: AppColors.muted, height: 1.4, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Worked out on your phone from your own numbers. These are general tips, not financial advice.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.insight, required this.done});

  final Insight insight;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(insight.title,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.text)),
            const SizedBox(height: 4),
            Text(insight.body, style: const TextStyle(color: AppColors.muted, height: 1.4, fontSize: 13.5)),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: done
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle_rounded, color: AppColors.good, size: 18),
                          SizedBox(width: 6),
                          Text('Done', style: TextStyle(color: AppColors.good, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    )
                  : TextButton(
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                      onPressed: () => runInsight(context, insight),
                      child: Text(insight.button, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleRow extends StatelessWidget {
  const _RuleRow({
    required this.label,
    required this.share,
    required this.target,
    required this.color,
    required this.goodBelow,
  });

  final String label;
  final double share, target;
  final Color color;

  /// Under the target is good (needs, wants); for savings, over is good.
  final bool goodBelow;

  @override
  Widget build(BuildContext context) {
    final ok = goodBelow ? share <= target : share >= target;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.text))),
              Text('${(share * 100).round()}%',
                  style: TextStyle(fontWeight: FontWeight.w800, color: ok ? AppColors.text : AppColors.warn)),
              Text('  /  aim ${goodBelow ? '≤' : '≥'} ${(target * 100).round()}%',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, box) {
            return Stack(
              children: [
                Container(
                  height: 8,
                  decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(4)),
                ),
                Container(
                  height: 8,
                  width: box.maxWidth * share.clamp(0, 1),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                ),
                Positioned(
                  left: (box.maxWidth * target - 1).clamp(0, box.maxWidth - 2),
                  child: Container(width: 2, height: 8, color: Colors.white),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }
}
