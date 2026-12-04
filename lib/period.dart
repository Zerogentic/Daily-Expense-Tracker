import 'format.dart';

/// What the Overview shows: one month, a year, a financial year, the last 12 months, or a range of months.
enum PeriodKind { month, year, fiscalYear, last12, custom }

/// A run of whole months. Whole months keep totals the same as the monthly view
/// (month-end salary and rent count in the month they're for).
class Period {
  const Period(this.kind, this.start, this.count);

  factory Period.month(DateTime m) => Period(PeriodKind.month, DateTime(m.year, m.month), 1);

  /// January to December of [year].
  factory Period.year(int year) => Period(PeriodKind.year, DateTime(year, 1), 12);

  /// India's financial year, April to March, holding [m].
  factory Period.fiscalYear(DateTime m) =>
      Period(PeriodKind.fiscalYear, DateTime(m.month >= 4 ? m.year : m.year - 1, 4), 12);

  /// The 12 months ending with [last].
  factory Period.last12(DateTime last) => Period(PeriodKind.last12, DateTime(last.year, last.month - 11), 12);

  /// From [from] to [to], both included.
  factory Period.range(DateTime from, DateTime to) {
    var a = DateTime(from.year, from.month), b = DateTime(to.year, to.month);
    if (b.isBefore(a)) (a, b) = (b, a);
    final count = (b.year - a.year) * 12 + b.month - a.month + 1;
    return Period(PeriodKind.custom, a, count);
  }

  final PeriodKind kind;
  final DateTime start;

  /// Number of months.
  final int count;

  bool get isMonth => count == 1;
  DateTime get end => DateTime(start.year, start.month + count - 1);
  List<DateTime> get months => [for (var i = 0; i < count; i++) DateTime(start.year, start.month + i)];

  String get label => switch (kind) {
        PeriodKind.month => monthTitle(start),
        PeriodKind.year => '${start.year}',
        PeriodKind.fiscalYear => 'FY ${start.year}–${((start.year + 1) % 100).toString().padLeft(2, '0')}',
        PeriodKind.last12 => 'Last 12 months',
        PeriodKind.custom => start.year == end.year
            ? '${monthShort(start)} – ${monthShort(end)} ${end.year}'
            : '${monthShort(start)} ${start.year} – ${monthShort(end)} ${end.year}',
      };

  /// Short enough for the Overview header: "Nov 2026" for a month.
  String get shortLabel => kind == PeriodKind.month ? '${monthShort(start)} ${start.year}' : label;

  /// The same kind of period before (-1) or after (+1).
  Period shifted(int dir) => Period(kind == PeriodKind.last12 ? PeriodKind.custom : kind,
      DateTime(start.year, start.month + dir * count), count);

  @override
  bool operator ==(Object other) =>
      other is Period && other.kind == kind && other.start == start && other.count == count;

  @override
  int get hashCode => Object.hash(kind, start, count);
}
