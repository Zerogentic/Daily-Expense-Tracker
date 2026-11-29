import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Black and electric-blue palette shared across the app.
class AppColors {
  static const bg = Color(0xFF05070D);
  static const surface = Color(0xFF0D1322);
  static const surface2 = Color(0xFF141C2F);
  static const border = Color(0xFF1E2A44);
  static const accent = Color(0xFF2F7BFF);
  static const accent2 = Color(0xFF22D3EE);
  static const text = Color(0xFFF2F5FB);
  static const muted = Color(0xFF8A96B0);
  static const good = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFF87171);

  /// Warnings about money: over budget, you owe. Not for ordinary spending.
  static const spend = Color(0xFFFF6B81);

  /// Ordinary spending in charts and bars: the brand blue, a touch lighter
  /// so it shows on dark blue cards.
  static const spent = Color(0xFF5B9BFF);

  /// Money coming in.
  static const receive = Color(0xFF34D399);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: Colors.white,
    secondary: AppColors.accent2,
    onSecondary: AppColors.bg,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerLowest: AppColors.bg,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surface2,
    surfaceContainerHighest: AppColors.surface2,
    outline: AppColors.border,
    outlineVariant: AppColors.border,
    error: AppColors.bad,
  );
  // Equal-width digits so ₹ amounts line up in lists.
  const t = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
  const text = TextTheme(
    displayLarge: t,
    displayMedium: t,
    displaySmall: t,
    headlineLarge: t,
    headlineMedium: t,
    headlineSmall: t,
    titleLarge: t,
    titleMedium: t,
    titleSmall: t,
    bodyLarge: t,
    bodyMedium: t,
    bodySmall: t,
    labelLarge: t,
    labelMedium: t,
    labelSmall: t,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: AppColors.bg,
    dividerColor: AppColors.border,
  );
}

/// The Zero gentic blue gradient used on each page's headline card.
const heroDecoration = BoxDecoration(
  borderRadius: BorderRadius.all(Radius.circular(28)),
  border: Border.fromBorderSide(BorderSide(color: Color(0xFF233765))),
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A3A8F), Color(0xFF0F1C40), Color(0xFF0B1226)],
    stops: [0, 0.55, 1],
  ),
);

/// Soft text on [heroDecoration].
const heroSoft = Color(0xFFB7C4E6);

/// A friend's avatar colour, the same every time for the same name.
Color personColor(String name) {
  const palette = [
    Color(0xFF5B9BFF),
    Color(0xFF22D3EE),
    Color(0xFF34D399),
    Color(0xFFA78BFA),
    Color(0xFFFBBF24),
    Color(0xFFF472B6),
    Color(0xFFFB923C),
  ];
  final code = name.toLowerCase().codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff);
  return palette[code % palette.length];
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.radius = 20});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = personColor(name);
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.18),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: TextStyle(fontWeight: FontWeight.w800, color: color, fontSize: radius * 0.8)),
    );
  }
}

/// Small rounded label, e.g. "Refunded" next to an amount.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = AppColors.muted});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

/// Rounded card used for every section of the app.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding, this.onTap, this.color});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding ?? const EdgeInsets.all(16), child: child);
    // A Material (not a coloured box) so list rows and buttons inside show their tap ripple.
    return Material(
      color: color ?? AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.text)),
          ),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(action!,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.accent)),
            ),
        ],
      ),
    );
  }
}

InputDecoration fieldDecoration(String label, {String? hint, Widget? prefix}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: prefix,
    filled: true,
    fillColor: AppColors.surface2,
    labelStyle: const TextStyle(color: AppColors.muted),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
    focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.accent, width: 1.5)),
  );
}

/// Green under 80% of a limit, amber up to 100%, red above.
Color usageColor(double fraction) {
  if (fraction >= 1) return AppColors.bad;
  if (fraction >= 0.8) return AppColors.warn;
  return AppColors.good;
}
