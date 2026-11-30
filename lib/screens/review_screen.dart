import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/spend_labels.dart';
import '../widgets/txn_widgets.dart';

/// The daily 30-second review: one recent spend at a time, tap Need, Want or Regret.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  List<Txn>? _queue;
  int _i = 0;
  double _regretNow = 0;
  bool _remindNote = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _queue ??= AppScope.read(context).toReview;
  }

  Future<void> _pick(SpendLabel l) async {
    final state = AppScope.read(context);
    final t = _queue![_i];
    await state.setLabel(t, l);
    if (l == SpendLabel.regret) _regretNow += state.counted(t);
    setState(() => _i++);
    if (_i >= _queue!.length) await _finished();
  }

  Future<void> _finished() async {
    final state = AppScope.read(context);
    // After the first review, turn on the 9 pm reminder (it can be turned off in Settings).
    if (!state.reviewReminderAsked) {
      await state.setReviewReminder(true);
      if (mounted) setState(() => _remindNote = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final queue = _queue!;
    final done = _i >= queue.length;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        title: const Text('Review spends'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: done ? _done(state, queue.isEmpty) : _card(state, queue[_i], queue.length),
      ),
    );
  }

  Widget _card(AppState state, Txn t, int total) {
    final cat = categoryFor(t.category);
    final suggested = state.labelOf(t);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Row(
          children: [
            Text('${_i + 1} of $total', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: _i / total,
                  minHeight: 6,
                  backgroundColor: AppColors.surface2,
                  color: AppColors.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Container(
            key: ValueKey(t.id),
            width: double.infinity,
            decoration: heroDecoration,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(
              children: [
                CategoryIcon(cat, size: 56),
                const SizedBox(height: 14),
                Text(displayTitle(t),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 4),
                Text('${cat.label} · ${dayHeader(t.date)}, ${timeOfDay(t.date)}',
                    textAlign: TextAlign.center, style: const TextStyle(color: heroSoft, fontSize: 13)),
                const SizedBox(height: 14),
                Text(money(state.counted(t)),
                    style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Colors.white)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text('Was it worth it?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text)),
        const SizedBox(height: 12),
        for (final l in SpendLabel.values) ...[
          _Choice(label: l, suggested: l == suggested, onTap: () => _pick(l)),
          const SizedBox(height: 10),
        ],
        TextButton(
          onPressed: () {
            setState(() => _i++);
            if (_i >= _queue!.length) _finished();
          },
          child: const Text('Skip for now'),
        ),
      ],
    );
  }

  Widget _done(AppState state, bool nothing) {
    final monthRegret = state.labelTotals(state.month)[SpendLabel.regret] ?? 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
      children: [
        const Icon(Icons.check_circle_rounded, color: AppColors.good, size: 64),
        const SizedBox(height: 14),
        Text(nothing ? 'Nothing to review' : 'All caught up',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
        const SizedBox(height: 6),
        Text(
          nothing
              ? 'New spends from the last 7 days show up here.'
              : (_regretNow > 0
                  ? 'You marked ${money(_regretNow)} as regret. Seeing it is the first step to skipping it next time.'
                  : 'No regrets in this batch. Nice!'),
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 22),
        Text('This month', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        RegretCost(regret: monthRegret),
        if (_remindNote) ...[
          const SizedBox(height: 16),
          const Text("We'll remind you at 9 pm each day. You can turn this off in Settings.",
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.suggested, required this.onTap});

  final SpendLabel label;
  final bool suggested;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = label.color;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: suggested ? c : AppColors.border, width: suggested ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                child: Icon(label.icon, color: c),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.label,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text)),
                    Text(label.hint, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                  ],
                ),
              ),
              if (suggested) Tag('Suggested', color: c),
            ],
          ),
        ),
      ),
    );
  }
}
