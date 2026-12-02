import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../format.dart';
import '../theme.dart';

/// Circular progress ring with content in the middle.
class RingProgress extends StatelessWidget {
  const RingProgress({
    super.key,
    required this.value,
    required this.color,
    this.size = 120,
    this.stroke = 12,
    this.child,
  });

  final double value;
  final Color color;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(value.clamp(0.0, 1.0).toDouble(), color, stroke),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.stroke);

  final double value;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final track = Paint()
      ..color = AppColors.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);
    if (value <= 0) return;
    final arc = Paint()
      ..shader = SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [color.withValues(alpha: 0.6), color],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * value, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

/// Simple monthly bar chart; the last bar is highlighted.
class TrendBars extends StatelessWidget {
  const TrendBars({super.key, required this.values, required this.labels, this.height = 140});

  final List<double> values;
  final List<String> labels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final maxV = values.fold<double>(0, math.max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    values[i] > 0 ? moneyShort(values[i]) : '',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: i == values.length - 1 ? AppColors.text : AppColors.muted,
                      fontWeight: i == values.length - 1 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 22,
                    height: maxV <= 0 ? 4 : math.max(4, (height - 44) * values[i] / maxV),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      gradient: i == values.length - 1
                          ? const LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [AppColors.accent, AppColors.accent2],
                            )
                          : null,
                      color: i == values.length - 1 ? null : AppColors.surface2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(labels[i], style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Thin rounded progress bar.
class UsageBar extends StatelessWidget {
  const UsageBar({super.key, required this.fraction, required this.color, this.height = 6});

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Container(color: AppColors.surface2),
            FractionallySizedBox(
              widthFactor: fraction.clamp(0.0, 1.0).toDouble(),
              child: Container(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Donut chart of parts of a whole, with a gap between segments.
class Donut extends StatelessWidget {
  const Donut({
    super.key,
    required this.values,
    required this.colors,
    this.size = 132,
    this.stroke = 16,
    this.child,
  });

  final List<double> values;
  final List<Color> colors;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DonutPainter(values, colors, stroke),
        child: Center(child: child),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.colors, this.stroke);

  final List<double> values;
  final List<Color> colors;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final total = values.fold<double>(0, (s, v) => s + v);
    final track = Paint()
      ..color = AppColors.surface2
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (total <= 0) return;
    final gap = values.where((v) => v > 0).length > 1 ? 0.045 : 0.0;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = math.pi * 2 * values[i] / total;
      if (sweep <= 0) continue;
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, start + gap / 2, math.max(0.001, sweep - gap), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.values != values || old.colors != colors;
}

/// Money out vs money in per month, as paired bars. Tap a month to see its amounts
/// (the current month's are already at the top of the Overview).
class FlowBars extends StatefulWidget {
  const FlowBars({
    super.key,
    required this.spent,
    required this.received,
    this.saved,
    required this.labels,
    this.height = 170,
  });

  final List<double> spent;
  final List<double> received;

  /// Money put into savings per month, drawn as a third bar.
  final List<double>? saved;
  final List<String> labels;
  final double height;

  @override
  State<FlowBars> createState() => _FlowBarsState();
}

class _FlowBarsState extends State<FlowBars> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final spent = widget.spent, received = widget.received, saved = widget.saved;
    final n = spent.length;
    final picked = _picked == null ? null : _picked!.clamp(0, n - 1).toInt();
    final maxV = [...spent, ...received, ...?saved].fold<double>(0, math.max);
    const labelSpace = 40.0;
    final barArea = widget.height - labelSpace;
    double h(double v) => maxV <= 0 || v <= 0 ? 0 : math.max(4, barArea * v / maxV);
    final barWidth = n <= 2 ? 22.0 : (n <= 4 ? 16.0 : 12.0);

    Widget series(int i) {
      final on = picked == null || i == picked;
      Widget bar(double v, Color c) => Container(
            width: barWidth,
            height: h(v),
            decoration: BoxDecoration(
              color: on ? c : c.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(barWidth / 2.2),
            ),
          );
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          bar(spent[i], AppColors.spent),
          const SizedBox(width: 4),
          bar(received[i], AppColors.receive),
          if (saved != null) ...[
            const SizedBox(width: 4),
            bar(saved[i], AppColors.accent2),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A legend until a month is tapped, then that month's numbers.
        if (picked == null)
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              const LegendDot(color: AppColors.spent, label: 'Spent'),
              const LegendDot(color: AppColors.receive, label: 'Received'),
              if (saved != null) const LegendDot(color: AppColors.accent2, label: 'Invested'),
              const Text('Tap a month for amounts', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          )
        else
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _Figure(label: 'Spent', value: spent[picked], color: AppColors.spent),
              _Figure(label: 'Received', value: received[picked], color: AppColors.receive),
              if (saved != null) _Figure(label: 'Invested', value: saved[picked], color: AppColors.accent2),
            ],
          ),
        const SizedBox(height: 14),
        SizedBox(
          height: widget.height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _picked = _picked == i ? null : i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        series(i),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: i == picked ? AppColors.surface2 : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            widget.labels[i],
                            style: TextStyle(
                              fontSize: 11.5,
                              color: i == picked ? AppColors.text : AppColors.muted,
                              fontWeight: i == picked ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.color});

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        ),
        const SizedBox(height: 2),
        Text(moneyShort(value),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.text)),
      ],
    );
  }
}

/// Small coloured dot + label, for chart legends.
class LegendDot extends StatelessWidget {
  const LegendDot({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      ],
    );
  }
}
