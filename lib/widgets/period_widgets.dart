import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../period.dart';
import '../state.dart';
import '../theme.dart';
import 'txn_widgets.dart';

/// Choose what the Overview shows: a month, a year, a financial year, the last 12 months or a range.
Future<void> showPeriodPicker(BuildContext context) async {
  final state = AppScope.read(context);
  final latest = state.latestMonth;
  final current = state.period;
  final now = DateTime.now();
  final thisMonth = DateTime(now.year, now.month);
  final options = <(Period, String, String)>[
    (Period.month(state.isMonthView ? state.month : thisMonth), 'Month', 'One month at a time'),
    (Period.year(now.year), 'This year', 'Jan – Dec ${now.year}'),
    (Period.fiscalYear(thisMonth), 'Financial year', () {
      final fy = Period.fiscalYear(thisMonth);
      return '${monthShort(fy.start)} ${fy.start.year} – ${monthShort(fy.end)} ${fy.end.year}';
    }()),
    (Period.last12(latest.isAfter(thisMonth) ? thisMonth : latest), 'Last 12 months', 'Up to ${monthTitle(thisMonth)}'),
  ];
  const customKey = 'custom';
  final picked = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text('Show', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
          ),
          for (final (p, title, sub) in options)
            ListTile(
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(sub, style: const TextStyle(color: AppColors.muted)),
              trailing: current.kind == p.kind
                  ? const Icon(Icons.check_rounded, color: AppColors.accent)
                  : null,
              onTap: () => Navigator.pop(ctx, p),
            ),
          ListTile(
            title: const Text('Choose months…', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(current.kind == PeriodKind.custom ? current.label : 'From one month to another',
                style: const TextStyle(color: AppColors.muted)),
            trailing: current.kind == PeriodKind.custom
                ? const Icon(Icons.check_rounded, color: AppColors.accent)
                : const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            onTap: () => Navigator.pop(ctx, customKey),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked is Period) {
    state.setPeriod(picked);
    return;
  }
  final from = await pickMonth(context, 'From', current.start, latest);
  if (from == null || !context.mounted) return;
  final to = await pickMonth(context, 'To', current.end.isBefore(from) ? from : current.end, latest, first: from);
  if (to == null) return;
  state.setPeriod(Period.range(from, to));
}

/// A month grid with a year switcher. Months after [last] (or before [first]) can't be picked.
Future<DateTime?> pickMonth(BuildContext context, String title, DateTime initial, DateTime last,
    {DateTime? first}) {
  var year = (initial.isAfter(last) ? last : initial).year;
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous year',
                    onPressed: () => setDialog(() => year--),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: Text('$year',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.text)),
                  ),
                  IconButton(
                    tooltip: 'Next year',
                    onPressed: year >= last.year ? null : () => setDialog(() => year++),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.6,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var mo = 1; mo <= 12; mo++)
                    Builder(builder: (_) {
                      final m = DateTime(year, mo);
                      final ok = !m.isAfter(last) && (first == null || !m.isBefore(first));
                      final on = m.year == initial.year && m.month == initial.month;
                      return Material(
                        color: on ? AppColors.accent : AppColors.surface2,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: ok ? () => Navigator.pop(ctx, m) : null,
                          child: Center(
                            child: Text(monthShort(m),
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: !ok ? AppColors.border : (on ? Colors.white : AppColors.text))),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))],
      ),
    ),
  );
}

/// One category's transactions across a period of several months.
class PeriodTxnList extends StatelessWidget {
  const PeriodTxnList({super.key, required this.txns});

  final List<Txn> txns;

  @override
  Widget build(BuildContext context) {
    if (txns.isEmpty) {
      return const Center(child: Text('Nothing here.', style: TextStyle(color: AppColors.muted)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(children: [for (final t in txns) TxnTile(t)]),
        ),
      ],
    );
  }
}
