import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../screens/activity_screen.dart';
import '../screens/budgets_screen.dart';
import '../screens/report_screen.dart';
import '../services/insights.dart';
import '../state.dart';
import '../theme.dart';
import 'spend_labels.dart';
import 'txn_widgets.dart';

/// Does what an insight's button says, then marks it done.
Future<void> runInsight(BuildContext context, Insight i) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  switch (i.kind) {
    case ActionKind.setLimit:
      await state.setBudget(i.category!, i.amount!);
      final what = i.category == AppState.totalBudgetKey ? 'Monthly budget' : '${categoryFor(i.category!).label} limit';
      messenger.showSnackBar(SnackBar(content: Text('$what set to ${money(i.amount!)} a month.')));
    case ActionKind.setAside:
      if (state.setAside != i.amount) {
        await state.setSetAside(i.amount!);
        messenger.showSnackBar(SnackBar(
            content: Text('We\'ll remind you to set aside ${money(i.amount!)} when salary arrives.')));
      }
    case ActionKind.review:
      final t = i.txnId == null ? null : state.txnById(i.txnId!);
      if (t != null) {
        await showTxnDetails(context, t);
      } else {
        openReview(context);
      }
    case ActionKind.openCategory:
      await nav.push(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.bg,
            surfaceTintColor: Colors.transparent,
            title: Text(categoryFor(i.category!).label),
          ),
          body: ActivityScreen(category: i.category, month: DateTime(DateTime.now().year, DateTime.now().month)),
        ),
      ));
    case ActionKind.openBudgets:
      await nav.push(MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            backgroundColor: AppColors.bg,
            surfaceTintColor: Colors.transparent,
            title: const Text('Budgets'),
          ),
          body: const BudgetsScreen(),
        ),
      ));
  }
  await state.dismissNudge(i.key);
}

/// One card on the Overview for what matters most right now: a nudge,
/// else last month's report during the first week.
class AttentionCard extends StatelessWidget {
  const AttentionCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = DateTime.now();
    if (!state.isMonthView) return const SizedBox.shrink();
    final current = state.month.year == now.year && state.month.month == now.month;
    if (current && nudges(state).isNotEmpty) return const NudgeCard();
    return const ReportCard();
  }
}

/// The one nudge that matters most right now, on the Overview.
class NudgeCard extends StatelessWidget {
  const NudgeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = DateTime.now();
    if (state.month.year != now.year || state.month.month != now.month) return const SizedBox.shrink();
    final list = nudges(state);
    if (list.isEmpty) return const SizedBox.shrink();
    final n = list.first;
    final (icon, color) = _look(n);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(n.title,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.text)),
                      const SizedBox(height: 3),
                      Text(n.body, style: const TextStyle(color: AppColors.muted, fontSize: 13, height: 1.35)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => state.dismissNudge(n.key),
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted, size: 18),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 40),
              child: TextButton(
                onPressed: () => runInsight(context, n),
                child: Text(n.button, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  (IconData, Color) _look(Insight n) {
    if (n.key.startsWith('salary')) return (Icons.savings_rounded, AppColors.good);
    if (n.key.startsWith('big')) return (Icons.priority_high_rounded, AppColors.warn);
    if (n.key.startsWith('cat100') || n.key.startsWith('over')) return (Icons.error_outline_rounded, AppColors.spend);
    return (Icons.speed_rounded, AppColors.warn);
  }
}

/// "Your November report is ready", on the Overview in the first week of a month
/// (and for any past month you look at).
class ReportCard extends StatelessWidget {
  const ReportCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = DateTime.now();
    final current = state.month.year == now.year && state.month.month == now.month;
    // Only in the first week; any other time the report button at the top opens it.
    if (!current || now.day > 7) return const SizedBox.shrink();
    final m = DateTime(now.year, now.month - 1);
    if (state.txnsIn(m).isEmpty) return const SizedBox.shrink();
    final report = MonthReport.build(state, m);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: heroDecoration,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () => openReport(context, m),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
              child: Row(
                children: [
                  ScoreRing(score: report.score, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your ${monthTitle(m).split(' ').first} report',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(
                          report.actions.isEmpty
                              ? 'Money health score and what changed'
                              : 'Score ${report.score}/100 · ${report.actions.length} action${report.actions.length == 1 ? '' : 's'} for ${monthTitle(DateTime(m.year, m.month + 1)).split(' ').first}',
                          style: const TextStyle(color: heroSoft, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: heroSoft),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void openReport(BuildContext context, DateTime month) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReportScreen(month: month)));

/// The month to report on from the Overview: last month while this one is running.
DateTime reportMonthFor(AppState state) {
  final now = DateTime.now();
  final current = state.month.year == now.year && state.month.month == now.month;
  return current ? DateTime(now.year, now.month - 1) : state.month;
}

Color scoreColor(int score) => score >= 70 ? AppColors.good : (score >= 45 ? AppColors.warn : AppColors.spend);

/// The money health score in a ring.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.score, this.size = 120});

  final int score;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              value: score / 100,
              strokeWidth: size / 10,
              strokeCap: StrokeCap.round,
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              color: scoreColor(score),
            ),
          ),
          Text('$score',
              style: TextStyle(fontSize: size * 0.34, fontWeight: FontWeight.w800, color: Colors.white)),
        ],
      ),
    );
  }
}
