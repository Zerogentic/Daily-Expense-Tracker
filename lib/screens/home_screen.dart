import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/insight_widgets.dart';
import '../widgets/spend_labels.dart';
import '../widgets/txn_widgets.dart';
import 'activity_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSeeAll, required this.onOpenBudgets, required this.onOpenBills});

  final VoidCallback onSeeAll;
  final VoidCallback onOpenBudgets;
  final VoidCallback onOpenBills;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final m = state.month;
    final spent = state.spentIn(m);
    final received = state.receivedIn(m);
    final trend = state.spendTrend(6);
    final inTrend = state.receivedTrend(6);
    final recent = state.txnsIn(m).take(5).toList();
    final bills = state.isCurrentMonth ? state.unpaidBillsThisMonth.take(3).toList() : <Bill>[];

    return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
        children: [
          _Header(state: state),
          const SizedBox(height: 10),
          _HeroCard(state: state, spent: spent, received: received, onSetBudget: onOpenBudgets),
          const ReportCard(),
          const NudgeCard(),
          const SizedBox(height: 12),
          const SpendMixCard(),
          if (bills.isNotEmpty) ...[
            SectionTitle('Bills due', action: 'All bills', onAction: onOpenBills),
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [for (final b in bills) _BillRow(bill: b)]),
            ),
          ],
          const SectionTitle('By category'),
          _Breakdown(state: state),
          const SectionTitle('Cash flow'),
          Builder(builder: (context) {
            final spentT = trend.map((e) => e.value).toList();
            final savedT = state.savedTrend(6);
            // Start at the first month with any money, so new users don't see empty months.
            var first = 0;
            while (first < spentT.length - 1 && spentT[first] <= 0 && inTrend[first] <= 0 && savedT[first] <= 0) {
              first++;
            }
            final anySaved = savedT.skip(first).any((v) => v > 0);
            return Panel(
              key: ValueKey('flow-${state.month}'),
              child: FlowBars(
                spent: spentT.sublist(first),
                received: inTrend.sublist(first),
                saved: anySaved ? savedT.sublist(first) : null,
                labels: trend.skip(first).map((e) => monthShort(e.key)).toList(),
              ),
            );
          }),
          SectionTitle('Recent', action: 'See all', onAction: onSeeAll),
          if (recent.isEmpty)
            const Panel(child: _Empty(icon: Icons.add_card_rounded, text: 'Tap Add to record your first expense.'))
          else
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(children: [for (final t in recent) TxnTile(t)]),
            ),
        ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state});

  final AppState state;

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_greeting, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    _RoundIcon(
                      icon: Icons.chevron_left_rounded,
                      onTap: () => state.shiftMonth(-1),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        monthTitle(state.month),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text, letterSpacing: -0.3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _RoundIcon(
                      icon: Icons.chevron_right_rounded,
                      onTap: state.canGoForward ? () => state.shiftMonth(1) : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          _RoundIcon(
              icon: Icons.insights_rounded,
              size: 42,
              onTap: () => openReport(context, reportMonthFor(state)),
            ),
            const SizedBox(width: 8),
          _RoundIcon(
              icon: Icons.settings_rounded,
              size: 42,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, this.onTap, this.size = 30});

  final IconData icon;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: AppColors.surface,
      shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: size * 0.6, color: enabled ? AppColors.text : AppColors.border),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.state, required this.spent, required this.received, required this.onSetBudget});

  final AppState state;
  final double spent;
  final double received;
  final VoidCallback onSetBudget;

  @override
  Widget build(BuildContext context) {
    final b = state.totalBudget;
    final fraction = (b == null || b <= 0) ? 0.0 : spent / b;
    final m = state.month;
    final invested = state.netSavedIn(m);
    final net = received - spent - invested;

    return Container(
      decoration: heroDecoration,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: -50,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accent2.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total spent',
                    style: TextStyle(color: heroSoft, fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    money(spent),
                    style: const TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -1,
                      height: 1.05,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (b == null)
                  GestureDetector(
                    onTap: onSetBudget,
                    child: const Text('Set a monthly budget →',
                        style: TextStyle(color: AppColors.accent2, fontWeight: FontWeight.w600)),
                  )
                else ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: fraction.clamp(0.0, 1.0).toDouble(),
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.1),
                      color: usageColor(fraction),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          spent <= b ? '${money(b - spent)} left of ${money(b)}' : '${money(spent - b)} over budget',
                          style: TextStyle(
                            fontSize: 13,
                            color: spent <= b ? heroSoft : AppColors.spend,
                            fontWeight: spent <= b ? FontWeight.w500 : FontWeight.w700,
                          ),
                        ),
                      ),
                      Text('${(fraction * 100).round()}% used',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700, color: usageColor(fraction))),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
                const SizedBox(height: 14),
                _MoneySplit(
                  received: received,
                  spent: spent,
                  invested: invested,
                  left: net,
                  cardBills: state.cardBillsPaidIn(state.month),
                  cardDue: state.cardDueFrom(state.month),
                  free: state.freeCashIn(state.month),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the month's money went, as an equation that visibly adds up:
/// Received = Spent + Invested + Left over.
class _MoneySplit extends StatelessWidget {
  const _MoneySplit({
    required this.received,
    required this.spent,
    required this.invested,
    required this.left,
    this.cardBills = 0,
    this.cardDue = 0,
    this.free = 0,
  });

  /// Credit card bills paid this month, card spends due next month, and what's free after both.
  final double cardBills, cardDue, free;

  final double received;
  final double spent;

  /// Net of money taken back out of savings; negative when more came out than went in.
  final double invested;

  /// Received - spent - invested; negative when spending went past what came in.
  final double left;

  @override
  Widget build(BuildContext context) {
    const soft = heroSoft;
    final putIn = invested > 0 ? invested : 0.0;
    final scale = [received, spent + putIn].reduce((a, b) => a > b ? a : b);
    int flex(double v) => scale <= 0 || v <= 0 ? 0 : (v / scale * 1000).round().clamp(1, 1000).toInt();
    String share(double v) => received <= 0 || v <= 0 ? '' : '${(v / received * 100).round()}%';

    Widget row(Color color, String label, String value, {String note = '', bool strong = false}) {
      return Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: strong ? Colors.white : soft,
                      fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
            ),
            if (note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text(note, style: const TextStyle(fontSize: 12, color: soft)),
              ),
            Text(value,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: strong ? (color == AppColors.bad ? AppColors.bad : AppColors.receive) : Colors.white)),
          ],
        ),
      );
    }

    final bars = [
      if (flex(spent) > 0) Expanded(flex: flex(spent), child: Container(color: AppColors.spent)),
      if (flex(putIn) > 0) Expanded(flex: flex(putIn), child: Container(color: AppColors.accent2)),
      if (flex(left) > 0) Expanded(flex: flex(left), child: Container(color: AppColors.receive)),
    ];

    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.south_west_rounded, size: 15, color: AppColors.receive),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('Received this month',
                    style: TextStyle(fontSize: 13, color: soft, fontWeight: FontWeight.w600)),
              ),
              Text(money(received),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.receive)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Row(
                children: bars.isEmpty ? [Expanded(child: Container(color: Colors.white.withValues(alpha: 0.1)))] : bars,
              ),
            ),
          ),
          const SizedBox(height: 2),
          row(AppColors.spent, 'Spent', money(spent), note: share(spent)),
          if (invested >= 0)
            row(AppColors.accent2, 'Invested', money(invested), note: share(invested))
          else
            row(AppColors.accent2, 'Taken out of savings', '+${money(-invested)}'),
          if (left >= 0)
            row(AppColors.receive, 'Left over', money(left), note: share(left), strong: true)
          else
            row(AppColors.bad, 'Spent more than came in', money(-left), strong: true),
          if (cardBills > 0 || cardDue > 0) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
            if (cardBills > 0)
              row(const Color(0xFF818CF8), 'Card bills paid', '−${money(cardBills)}', note: 'last month\'s spends'),
            if (cardDue > 0)
              row(const Color(0xFF818CF8), 'Card spends to pay next month', '+${money(cardDue)}'),
            row(free >= 0 ? AppColors.receive : AppColors.bad, 'Free to save or invest',
                free >= 0 ? money(free) : '−${money(-free)}', strong: true),
          ],
        ],
    );
  }
}

/// All categories for the month, grouped into Spent, Invested and Income tabs.
class _Breakdown extends StatefulWidget {
  const _Breakdown({required this.state});

  final AppState state;

  @override
  State<_Breakdown> createState() => _BreakdownState();
}

class _BreakdownState extends State<_Breakdown> {
  Segment _segment = Segment.spent;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final m = state.month;
    final entries = state.breakdown(m, _segment);
    final positive = entries.where((e) => e.value > 0).toList();
    final positiveTotal = positive.fold<double>(0, (s, e) => s + e.value);

    Widget tab(Segment s, String label, double amount, Color color) {
      final selected = s == _segment;
      return Expanded(
        child: Material(
          color: selected ? color.withValues(alpha: 0.14) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? color : AppColors.border, width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _segment = s),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Column(
                children: [
                  Text(label,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: selected ? AppColors.text : AppColors.muted)),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${amount < 0 ? '−' : ''}${money(amount.abs())}',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800, color: selected ? color : AppColors.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final empty = switch (_segment) {
      Segment.spent => 'No spending recorded for this month yet.',
      Segment.invested => 'Nothing invested this month. SIPs, stocks, FDs and PPF show up here.',
      Segment.income => 'No income recorded for this month yet.',
    };

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              tab(Segment.spent, 'Spent', state.spentIn(m), AppColors.spent),
              const SizedBox(width: 8),
              tab(Segment.invested, 'Invested', state.netSavedIn(m), AppColors.accent2),
              const SizedBox(width: 8),
              tab(Segment.income, 'Income', state.receivedIn(m), AppColors.receive),
            ],
          ),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            _Empty(icon: Icons.donut_large_rounded, text: empty)
          else ...[
            if (positive.isNotEmpty) _DonutSummary(entries: positive, total: positiveTotal),
            const SizedBox(height: 12),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 6),
            for (final e in entries)
              _CategoryRow(
                category: categoryFor(e.key),
                amount: e.value,
                fraction: positiveTotal <= 0 || e.value <= 0 ? 0 : e.value / positiveTotal,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      backgroundColor: AppColors.bg,
                      surfaceTintColor: Colors.transparent,
                      title: Text(categoryFor(e.key).label),
                    ),
                    body: ActivityScreen(category: e.key, month: m),
                  ),
                )),
              ),
          ],
        ],
      ),
    );
  }
}

class _DonutSummary extends StatelessWidget {
  const _DonutSummary({required this.entries, required this.total});

  final List<MapEntry<String, double>> entries;
  final double total;

  @override
  Widget build(BuildContext context) {
    // The rows below name each colour, so the donut needs no legend of its own.
    final top = entries.take(6).toList();
    final rest = entries.skip(6).fold<double>(0, (s, e) => s + e.value);
    final values = [...top.map((e) => e.value), if (rest > 0) rest];
    final colors = [...top.map((e) => categoryFor(e.key).color), if (rest > 0) AppColors.muted];
    final lead = top.first;
    return Center(
      child: Donut(
        values: values,
        colors: colors,
        size: 150,
        stroke: 16,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(total <= 0 ? '' : '${(lead.value / total * 100).round()}%',
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.text)),
              Text(categoryFor(lead.key).label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final due = bill.dueDateIn(DateTime(now.year, now.month));
    final today = DateTime(now.year, now.month, now.day);
    final days = due.difference(today).inDays;
    final status = days < 0
        ? 'Overdue by ${-days} day${days == -1 ? '' : 's'}'
        : days == 0
            ? 'Due today'
            : 'Due ${dayMonth(due)}';
    final color = days < 0 ? AppColors.bad : (days <= 3 ? AppColors.warn : AppColors.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CategoryIcon(categoryFor(bill.category), size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(bill.name, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.text)),
                Text(status, style: TextStyle(fontSize: 12.5, color: color)),
              ],
            ),
          ),
          Text(money(bill.amount), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.amount, required this.fraction, required this.onTap});

  final Category category;
  final double amount;
  final double fraction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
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
                      Text('${amount < 0 ? '−' : ''}${money(amount.abs())}',
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  UsageBar(fraction: fraction, color: category.color),
                ],
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: AppColors.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Center(
        child: Column(
          children: [
            Icon(icon, color: AppColors.border, size: 36),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}
