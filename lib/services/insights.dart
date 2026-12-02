import 'dart:math' as math;

import '../format.dart';
import '../models.dart';
import '../state.dart';

/// A round monthly limit a little above typical spending: ₹1,170 → ₹1,500.
double suggestLimit(double typical) {
  final step = typical < 2000 ? 500.0 : (typical < 20000 ? 1000.0 : 5000.0);
  return ((typical * 1.1) / step).ceil() * step;
}

double _roundDown(double v, [double step = 500]) => (v / step).floor() * step;

/// What a one-tap action does.
enum ActionKind { setLimit, setAside, review, openCategory, openBudgets }

/// A suggestion with a button: "Food delivery is up 45%" → "Set a ₹4,000 limit".
class Insight {
  const Insight({
    required this.key,
    required this.title,
    required this.body,
    required this.kind,
    required this.button,
    this.category,
    this.amount,
    this.txnId,
  });

  /// Stable id, so a dismissed nudge stays dismissed.
  final String key;
  final String title;
  final String body;
  final ActionKind kind;
  final String button;
  final String? category;
  final double? amount;
  final int? txnId;
}

/// How one category moved against its 3-month average.
class CategoryChange {
  const CategoryChange(this.category, this.now, this.average);

  final String category;
  final double now;
  final double average;

  double get diff => now - average;

  /// Percent change, or null when there's no history to compare with.
  int? get percent => average <= 0 ? null : ((now - average) / average * 100).round();
}

/// One part of the money health score.
class ScorePart {
  const ScorePart(this.label, this.points, this.outOf, this.note);

  final String label;
  final int points;
  final int outOf;
  final String note;
}

/// Everything in the month-end report, worked out on the phone.
class MonthReport {
  MonthReport({
    required this.month,
    required this.spent,
    required this.received,
    required this.invested,
    required this.prevSpent,
    required this.prevSavedRate,
    required this.changes,
    required this.labels,
    required this.investedMonths,
    required this.leftovers,
    required this.parts,
    required this.actions,
  });

  final DateTime month;
  final double spent, received, invested, prevSpent;
  final double? prevSavedRate;
  final List<CategoryChange> changes;
  final Map<SpendLabel, double> labels;

  /// Of this month and the two before, how many had any investing.
  final int investedMonths;

  /// Money left over (in − spent − invested), this month first, then the two before.
  final List<double> leftovers;
  final List<ScorePart> parts;
  final List<Insight> actions;

  /// Share of income not spent (it was invested or is left over). Null with no income.
  double? get savedRate => received <= 0 ? null : (received - spent) / received;
  double? get investRate => received <= 0 ? null : invested / received;
  double get leftover => leftovers.first;
  int get score => parts.fold(0, (s, p) => s + p.points);

  static MonthReport build(AppState s, DateTime m) {
    DateTime back(int i) => DateTime(m.year, m.month - i);
    final spent = s.spentIn(m), received = s.receivedIn(m), invested = s.savedIn(m);
    final prev = back(1);
    final prevSpent = s.spentIn(prev), prevIn = s.receivedIn(prev);
    // What was really free: after card bills paid, before card spends still due.
    double left(DateTime x) => math.max(0, s.freeCashIn(x));

    // ---- What changed: categories that moved most against their 3-month average.
    final keys = <String>{
      for (final t in s.txnsIn(m)) if (t.countsAsSpend) t.category,
      for (var i = 1; i <= 3; i++)
        for (final t in s.txnsIn(back(i))) if (t.countsAsSpend) t.category,
    };
    final changes = <CategoryChange>[];
    for (final k in keys) {
      final past = [for (var i = 1; i <= 3; i++) s.spentInCategory(back(i), k)];
      final months = past.where((v) => v > 0).length;
      final avg = months == 0 ? 0.0 : past.fold<double>(0, (a, v) => a + v) / months;
      final now = s.spentInCategory(m, k);
      if ((now - avg).abs() >= 500) changes.add(CategoryChange(k, now, avg));
    }
    changes.sort((a, b) => b.diff.abs().compareTo(a.diff.abs()));

    final labels = s.labelTotals(m);
    final investedMonths = [for (var i = 0; i < 3; i++) s.savedIn(back(i)) > 0].where((x) => x).length;
    final leftovers = [for (var i = 0; i < 3; i++) left(back(i))];

    // ---- Money health score, out of 100.
    final parts = <ScorePart>[];
    final saved = received <= 0 ? null : (received - spent) / received;
    if (saved == null) {
      parts.add(const ScorePart('Saving', 15, 30, 'No income recorded this month'));
    } else {
      final p = (saved.clamp(0, 0.2) / 0.2 * 30).round();
      parts.add(ScorePart('Saving', p, 30, 'Kept ${(saved * 100).round()}% of income (aim for 20%)'));
    }
    final investRate = received <= 0 ? 0.0 : invested / received;
    final investPts = invested <= 0 ? 0 : 10 + (investRate.clamp(0, 0.15) / 0.15 * 15).round();
    parts.add(ScorePart(
      'Investing',
      investPts,
      25,
      invested <= 0 ? 'Nothing invested this month' : 'Invested ${(investRate * 100).round()}% of income (aim for 15%)',
    ));
    final budget = s.totalBudget;
    final overCats = s.budgets.entries
        .where((e) => e.key != AppState.totalBudgetKey && s.spentInCategory(m, e.key) > e.value)
        .length;
    int budgetPts;
    String budgetNote;
    if (budget == null) {
      budgetPts = 12;
      budgetNote = 'No monthly budget set';
    } else {
      final over = math.max(0, spent - budget) / budget;
      budgetPts = math.max(0, (25 * (1 - over * 2)).round() - overCats * 5);
      budgetNote = spent <= budget
          ? 'Within budget${overCats > 0 ? ', $overCats categor${overCats == 1 ? 'y' : 'ies'} over' : ''}'
          : '${((spent / budget - 1) * 100).round()}% over budget';
    }
    parts.add(ScorePart('Budget', budgetPts, 25, budgetNote));
    final regret = labels[SpendLabel.regret] ?? 0;
    final regretShare = spent <= 0 ? 0.0 : regret / spent;
    parts.add(ScorePart(
      'Regret',
      ((1 - regretShare.clamp(0, 0.15) / 0.15) * 20).round(),
      20,
      regret <= 0 ? 'No regrets marked' : '${(regretShare * 100).round()}% of spending marked regret',
    ));

    // ---- Up to 3 actions, most useful first.
    final actions = <Insight>[];
    final ym = '${m.year}${m.month}';
    for (final c in changes.where((c) => c.diff >= 1000 && (c.percent ?? 0) >= 30)) {
      if (actions.length >= 1) break;
      final cat = categoryFor(c.category);
      if (s.budgets.containsKey(c.category)) {
        actions.add(Insight(
          key: 'r-over-${c.category}-$ym',
          title: '${cat.label} went up ${c.percent}%',
          body: '${money(c.now)} against your usual ${money(c.average)}. Look at where it went.',
          kind: ActionKind.openCategory,
          button: 'See ${cat.label}',
          category: c.category,
        ));
      } else {
        final limit = suggestLimit(c.average);
        actions.add(Insight(
          key: 'r-limit-${c.category}-$ym',
          title: '${cat.label} went up ${c.percent}%',
          body: '${money(c.now)} against your usual ${money(c.average)}. A limit keeps it in check.',
          kind: ActionKind.setLimit,
          button: 'Set a ${money(limit)} limit',
          category: c.category,
          amount: limit,
        ));
      }
    }
    // Set aside on salary day: from regret, or to reach a 15% investing rate.
    if (received > 0) {
      final gap = math.max(0.0, received * 0.15 - invested);
      final fromLeftover = math.min(gap, leftovers.first);
      final fromRegret = regret >= 1000 ? regret : 0.0;
      final amount = _roundDown(math.max(fromLeftover, fromRegret));
      if (amount >= 500 && (s.setAside ?? 0) < amount) {
        final body = fromRegret >= fromLeftover
            ? '${money(regret)} went on things you regret. Put about that much aside the day salary arrives, before it gets spent.'
            : 'You invested ${(investRate * 100).round()}% of income. Reaching 15% means about ${money(amount)} more a month, and ${money(leftovers.first)} was left over anyway.';
        actions.add(Insight(
          key: 'r-aside-$ym',
          title: 'Pay yourself first',
          body: body,
          kind: ActionKind.setAside,
          button: 'Set aside ${money(amount)} on salary day',
          amount: amount,
        ));
      }
    }
    if (budget == null && spent > 0) {
      final typical = [for (var i = 0; i < 3; i++) s.spentIn(back(i))].where((v) => v > 0).toList();
      final avg = typical.fold<double>(0, (a, v) => a + v) / typical.length;
      final limit = suggestLimit(avg);
      actions.add(Insight(
        key: 'r-budget-$ym',
        title: 'Give the month a budget',
        body: 'You usually spend about ${money(avg)}. A monthly budget lets the app warn you early.',
        kind: ActionKind.setLimit,
        button: 'Set ${money(limit)} a month',
        category: AppState.totalBudgetKey,
        amount: limit,
      ));
    }
    final unlabelled = s.txnsIn(m).where((t) => s.labelable(t) && s.chosenLabel(t) == null).length;
    if (unlabelled >= 5) {
      actions.add(Insight(
        key: 'r-review-$ym',
        title: '$unlabelled spends not reviewed',
        body: 'Marking them Need, Want or Regret makes this report sharper.',
        kind: ActionKind.review,
        button: 'Review spends',
      ));
    }
    for (final c in changes.where((c) => c.diff >= 1000 && (c.percent ?? 0) >= 30).skip(1)) {
      final cat = categoryFor(c.category);
      if (s.budgets.containsKey(c.category)) continue;
      final limit = suggestLimit(c.average);
      actions.add(Insight(
        key: 'r-limit-${c.category}-$ym',
        title: '${cat.label} went up ${c.percent}%',
        body: '${money(c.now)} against your usual ${money(c.average)}.',
        kind: ActionKind.setLimit,
        button: 'Set a ${money(limit)} limit',
        category: c.category,
        amount: limit,
      ));
    }

    return MonthReport(
      month: m,
      spent: spent,
      received: received,
      invested: invested,
      prevSpent: prevSpent,
      prevSavedRate: prevIn <= 0 ? null : (prevIn - prevSpent) / prevIn,
      changes: changes.take(3).toList(),
      labels: labels,
      investedMonths: investedMonths,
      leftovers: leftovers,
      parts: parts,
      actions: actions.take(3).toList(),
    );
  }
}

/// Short nudges during the month, most important first. Dismissed ones are left out.
List<Insight> nudges(AppState s, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final m = DateTime(today.year, today.month);
  final ym = '${m.year}${m.month}';
  final out = <Insight>[];

  // Salary day: set aside before spending.
  for (final t in s.txns) {
    if (t.isExpense || t.category != 'salary' || t.excluded) continue;
    if (today.difference(t.date).inDays > 3 || t.date.isAfter(today)) continue;
    final aside = s.setAside;
    final suggested = _roundDown(t.amount * 0.2, 1000);
    out.add(aside != null && aside > 0
        ? Insight(
            key: 'salary-${t.id}',
            title: 'Salary\'s in: pay yourself first',
            body: 'Move ${money(aside)} to your SIP, RD or savings account today, before it gets spent.',
            kind: ActionKind.setAside,
            button: 'Done, I\'ve set it aside',
            amount: aside,
          )
        : Insight(
            key: 'salary-${t.id}',
            title: 'Salary\'s in',
            body: 'Set aside 20% (${money(suggested)}) before you spend? People who save first save far more.',
            kind: ActionKind.setAside,
            button: 'Set aside ${money(suggested)} each month',
            amount: suggested,
          ));
    break;
  }

  // Category limits reached.
  for (final e in s.budgets.entries) {
    if (e.key == AppState.totalBudgetKey || e.value <= 0) continue;
    final used = s.spentInCategory(m, e.key) / e.value;
    final cat = categoryFor(e.key);
    if (used >= 1) {
      out.add(Insight(
        key: 'cat100-${e.key}-$ym',
        title: '${cat.label} is over its limit',
        body: '${money(s.spentInCategory(m, e.key))} of ${money(e.value)} with ${_daysLeft(today)} days to go.',
        kind: ActionKind.openCategory,
        button: 'See ${cat.label}',
        category: e.key,
      ));
    }
  }

  // An unusually big spend in the last 3 days.
  final since = today.subtract(const Duration(days: 90));
  for (final t in s.txns) {
    if (!s.labelable(t) || today.difference(t.date).inDays > 3 || t.date.isAfter(today)) continue;
    final amount = s.counted(t);
    if (amount < 1000) continue;
    final history = s.txns
        .where((o) => o.id != t.id && o.category == t.category && s.labelable(o) && o.date.isAfter(since))
        .map(s.counted)
        .toList()
      ..sort();
    if (history.length < 4) continue;
    final median = history[history.length ~/ 2];
    if (median <= 0 || amount < median * 3) continue;
    final cat = categoryFor(t.category);
    out.add(Insight(
      key: 'big-${t.id}',
      title: '${money(amount)} at ${t.title}',
      body: 'That\'s ${(amount / median).round()}× your usual ${cat.label} spend. Worth it?',
      kind: ActionKind.review,
      button: 'Mark Need, Want or Regret',
      txnId: t.id,
    ));
  }

  // Spending pace against the monthly budget.
  final budget = s.totalBudget;
  if (budget != null && budget > 0) {
    final spent = s.spentIn(m);
    final days = DateTime(m.year, m.month + 1, 0).day;
    final expected = budget * today.day / days;
    final used = spent / budget;
    if (used >= 0.5 && used < 1 && spent > expected * 1.2) {
      out.add(Insight(
        key: 'pace-$ym-${today.day ~/ 7}',
        title: 'Spending is running ahead',
        body: 'It\'s the ${_ordinal(today.day)} and you\'ve used ${(used * 100).round()}% of your budget. '
            '${money(budget - spent)} has to last ${_daysLeft(today)} days.',
        kind: ActionKind.openBudgets,
        button: 'See budgets',
      ));
    } else if (used >= 1) {
      out.add(Insight(
        key: 'over-$ym',
        title: 'Monthly budget used up',
        body: '${money(spent - budget)} over with ${_daysLeft(today)} days to go.',
        kind: ActionKind.openBudgets,
        button: 'See budgets',
      ));
    }
  }

  // Categories at 80%.
  for (final e in s.budgets.entries) {
    if (e.key == AppState.totalBudgetKey || e.value <= 0) continue;
    final used = s.spentInCategory(m, e.key) / e.value;
    if (used < 0.8 || used >= 1) continue;
    final cat = categoryFor(e.key);
    out.add(Insight(
      key: 'cat80-${e.key}-$ym',
      title: '${cat.label} is at ${(used * 100).round()}% of its limit',
      body: '${money(e.value - s.spentInCategory(m, e.key))} left for ${_daysLeft(today)} days.',
      kind: ActionKind.openCategory,
      button: 'See ${cat.label}',
      category: e.key,
    ));
  }

  return out.where((n) => !s.dismissedNudges.contains(n.key)).toList();
}

int _daysLeft(DateTime d) => DateTime(d.year, d.month + 1, 0).day - d.day + 1;

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  return '$n${const {1: 'st', 2: 'nd', 3: 'rd'}[n % 10] ?? 'th'}';
}
