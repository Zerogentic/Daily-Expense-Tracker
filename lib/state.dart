import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/widgets.dart';

import 'format.dart';
import 'models.dart';
import 'period.dart';
import 'services/categorizer.dart';
import 'services/db.dart';
import 'services/reminders.dart';

/// The three groups money is shown in on the dashboard.
enum Segment { spent, invested, income }

class AppState extends ChangeNotifier {
  AppState(this._db);

  final AppDb _db;

  List<Txn> txns = [];
  Map<String, double> budgets = {};
  List<Bill> bills = [];

  /// Categories the user picked per payee; used to suggest a category when adding.
  Map<String, String> rules = {};
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  static const totalBudgetKey = '_total';

  Future<void> load() async {
    await _loadCategories();
    txns = await _db.allTxns();
    myUpi = await _db.getSetting('my_upi') ?? '';
    setAside = double.tryParse(await _db.getSetting('set_aside') ?? '');
    try {
      dismissedNudges = {...(jsonDecode(await _db.getSetting('dismissed_nudges') ?? '[]') as List).cast<String>()};
    } catch (_) {
      dismissedNudges = {};
    }
    Reminders.scheduleMonthlyReport();
    _labels = {for (final e in (await _db.spendLabels()).entries) e.key: SpendLabel.values[e.value]};
    _cardFlags = await _db.cardFlags();
    _learnLabels();
    reviewReminderAsked = await _db.getSetting('review_reminder') != null;
    reviewReminder = await _db.getSetting('review_reminder') == '1';
    if (reviewReminder) Reminders.scheduleDailyReview(ask: false);
    myUpiName = await _db.getSetting('my_upi_name') ?? '';
    autoRequest = (await _db.getSetting('auto_request') ?? '1') == '1';
    await _loadRefunds();
    await _loadPeople();
    if (await _db.getSetting('returns_fix_v1') != '1') {
      await _moveReturnsToIncome();
      await _db.setSetting('returns_fix_v1', '1');
    }
    if (await _db.getSetting('savings_fix_v1') != '1') {
      await _repairSavings();
      await _db.setSetting('savings_fix_v1', '1');
    }
    budgets = await _db.budgets();
    bills = await _db.bills();
    rules = await _db.rules();
    notifyListeners();
  }

  /// Renames a payee on this transaction, or on every transaction with the same payee.
  Future<void> renamePayee(Txn t, String name, {required bool all}) async {
    final oldKey = t.merchant.toLowerCase().trim();
    final newName = name.trim();
    if (newName.isEmpty) return;
    for (var i = 0; i < txns.length; i++) {
      final x = txns[i];
      final match = x.id == t.id || (all && oldKey.isNotEmpty && x.merchant.toLowerCase().trim() == oldKey);
      if (!match || x.merchant == newName) continue;
      final updated = x.copyWith(merchant: newName);
      await _db.updateTxn(updated);
      txns[i] = updated;
    }
    final rule = rules[oldKey];
    if (all && rule != null) await rememberCategory(newName, rule);
    notifyListeners();
  }

  // ---------- Month navigation ----------
  /// The furthest month there is anything to show: this month, or next
  /// month once a month-end salary counts toward it.
  DateTime get latestMonth {
    final now = DateTime.now();
    var latest = DateTime(now.year, now.month);
    for (final t in txns) {
      final m = t.budgetMonth;
      if (m.isAfter(latest)) latest = m;
    }
    return latest;
  }

  bool get canGoForward => month.isBefore(latestMonth);

  /// Moves a salary to count in [m] (or back to its automatic month when null).
  Future<void> setCountMonth(Txn t, DateTime? m) async {
    final i = txns.indexWhere((x) => x.id == t.id);
    if (i < 0) return;
    final updated = m == null
        ? txns[i].copyWith(clearCountMonth: true)
        : txns[i].copyWith(countMonth: m.year * 100 + m.month);
    await _db.updateTxn(updated);
    txns[i] = updated;
    notifyListeners();
  }

  // ---------- Periods: a month, a year, a financial year or a range ----------

  /// Null while showing one month at a time.
  Period? _period;

  Period get period => _period ?? Period.month(month);
  bool get isMonthView => _period == null;

  void setPeriod(Period p) {
    if (p.isMonth) {
      month = p.start;
      _period = null;
    } else {
      _period = p;
    }
    notifyListeners();
  }

  /// The previous or next period of the same kind.
  void shiftPeriod(int dir) {
    if (_period == null) return shiftMonth(dir);
    final next = _period!.shifted(dir);
    if (next.start.isAfter(latestMonth)) return;
    _period = next;
    notifyListeners();
  }

  bool get canGoForwardPeriod => _period == null ? canGoForward : !_period!.shifted(1).start.isAfter(latestMonth);

  /// Adds up a monthly figure over the months of [p].
  double sumOver(Period p, double Function(DateTime) monthly) => p.months.fold(0.0, (s, m) => s + monthly(m));

  /// Months of [p] with data so far (from your first transaction), for averages. At least 1.
  int monthsSoFar(Period p) {
    final first = txns.isEmpty
        ? latestMonth
        : txns.map((t) => DateTime(t.date.year, t.date.month)).reduce((a, b) => a.isBefore(b) ? a : b);
    return p.months.where((m) => !m.isAfter(latestMonth) && !m.isBefore(first)).length.clamp(1, p.count).toInt();
  }

  /// The period's transactions, newest month first.
  List<Txn> txnsInPeriod(Period p) => [for (final m in p.months.reversed) ...txnsIn(m)];

  List<MapEntry<String, double>> breakdownFor(Period p, Segment segment) {
    final totals = <String, double>{};
    for (final m in p.months) {
      for (final e in breakdown(m, segment)) {
        totals[e.key] = (totals[e.key] ?? 0) + e.value;
      }
    }
    return totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  Map<SpendLabel, double> labelTotalsFor(Period p) {
    final out = {for (final l in SpendLabel.values) l: 0.0};
    for (final m in p.months) {
      labelTotals(m).forEach((l, v) => out[l] = out[l]! + v);
    }
    return out;
  }

  bool get isCurrentMonth {
    final now = DateTime.now();
    return month.year == now.year && month.month == now.month;
  }

  void shiftMonth(int delta) {
    final next = DateTime(month.year, month.month + delta);
    final now = DateTime.now();
    if (next.isAfter(latestMonth)) return;
    month = next;
    notifyListeners();
  }

  /// Dividends and interest were filed as investment withdrawals or Unknown
  /// before 'Dividends & interest' existed; they are income you earned.
  Future<void> _moveReturnsToIncome() async {
    final earned = RegExp(r'(?<![a-z])(dividend|interest|int\.? ?pd|int\.? ?paid|int\.? ?cr)', caseSensitive: false);
    for (var i = 0; i < txns.length; i++) {
      final t = txns[i];
      if (t.isExpense || (t.category != 'redemption' && t.category != 'income')) continue;
      if (!earned.hasMatch('${t.merchant} ${t.note} ${t.raw ?? ''}')) continue;
      final moved = t.copyWith(category: 'returns');
      await _db.updateTxn(moved);
      txns[i] = moved;
    }
  }

  /// Earlier builds advised switching investments off, and categories made
  /// before savings existed weren't marked as savings. This puts both right.
  Future<void> _repairSavings() async {
    final looksLikeSaving = RegExp(
        r'(?<![a-z])(invest\w*|sip|sips|mutual\s*funds?|mf|stocks?|shares?|equity|demat|fd|fds|'
        r'fixed\s*deposits?|rd|recurring\s*deposits?|ppf|nps|savings?)(?![a-z])',
        caseSensitive: false);
    for (final c in List<Category>.from(customCategories)) {
      if (c.income || c.saving || !looksLikeSaving.hasMatch(c.label)) continue;
      final icon = categoryIconChoices.indexOf(c.icon);
      final color = categoryColorChoices.indexOf(c.color);
      await _db.saveCategory(c.key, c.label, icon < 0 ? 0 : icon, color < 0 ? 0 : color, c.income, saving: true);
    }
    await _loadCategories();
    for (var i = 0; i < txns.length; i++) {
      final t = txns[i];
      if (!t.excluded || !t.isSaving) continue;
      final fixed = t.copyWith(excluded: _excludedAfterMove(t, t.category));
      if (fixed.excluded == t.excluded) continue;
      await _db.updateTxn(fixed);
      txns[i] = fixed;
    }
  }

  // ---------- Splitting with friends ----------
  List<Person> people = [];
  List<LedgerEntry> ledger = [];
  final Map<int, double> _notMineOf = {};

  Future<void> _loadPeople() async {
    people = await _db.people();
    ledger = await _db.ledger();
    _indexLedger();
  }

  void _indexLedger() {
    _notMineOf.clear();
    for (final e in ledger) {
      final id = e.txnId;
      if (id == null || e.kind == LedgerKind.paidForMe) continue;
      _notMineOf[id] = (_notMineOf[id] ?? 0) + e.amount.abs();
    }
    // Paid up: forget the request and its reminder.
    for (var i = 0; i < people.length; i++) {
      final p = people[i];
      if (p.requestedAt == null || balanceOf(p) > 0.005) continue;
      people[i] = p.copyWith(clearRequested: true);
      _db.updatePerson(people[i]);
      Reminders.cancel(p.id!);
    }
  }

  /// The part of a transaction that isn't yours: friends' shares of a split
  /// expense, or money that only paid back a debt.
  double notMine(Txn t) => t.id == null ? 0 : (_notMineOf[t.id] ?? 0);

  Person? personById(int id) {
    for (final p in people) {
      if (p.id == id) return p;
    }
    return null;
  }

  Txn? txnById(int id) => _txnById(id);

  /// Positive: they owe you. Negative: you owe them.
  double balanceOf(Person p) => ledger.where((e) => e.personId == p.id).fold(0.0, (s, e) => s + e.amount);

  List<LedgerEntry> entriesOf(Person p) =>
      ledger.where((e) => e.personId == p.id).toList()..sort((a, b) => b.date.compareTo(a.date));

  List<LedgerEntry> ledgerFor(Txn t) => t.id == null ? const [] : ledger.where((e) => e.txnId == t.id).toList();

  Future<Person> addPerson(String name) async {
    for (final p in people) {
      if (p.name.toLowerCase() == name.toLowerCase()) return p;
    }
    final id = await _db.addPerson(name);
    final p = Person(id: id, name: name);
    people.add(p);
    people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    notifyListeners();
    return p;
  }

  Future<void> deletePerson(Person p) async {
    await _db.deletePerson(p.id!);
    people.removeWhere((x) => x.id == p.id);
    ledger.removeWhere((e) => e.personId == p.id);
    _indexLedger();
    notifyListeners();
  }

  Future<void> _addEntry(LedgerEntry e) async {
    final id = await _db.addEntry(e);
    ledger.add(e.withId(id));
  }

  /// Friends' shares of an expense you paid, by person id. Replaces any earlier split.
  Future<void> splitExpense(Txn t, Map<int, double> shares) async {
    if (t.id == null) return;
    await _db.deleteSplitsFor(t.id!);
    ledger.removeWhere((e) => e.txnId == t.id && e.kind == LedgerKind.split);
    for (final s in shares.entries) {
      if (s.value <= 0) continue;
      await _addEntry(LedgerEntry(
          personId: s.key, amount: s.value, txnId: t.id, kind: LedgerKind.split, date: t.date, note: t.title));
    }
    _indexLedger();
    notifyListeners();
  }

  Future<void> removeSplit(Txn t) => splitExpense(t, const {});

  /// A friend paid; your [share] counts as your spending and you owe it to them.
  Future<Txn> friendPaid({
    required Person person,
    required double share,
    required String merchant,
    required String category,
    required DateTime date,
  }) async {
    final t = Txn(
        amount: share,
        type: TxnType.debit,
        category: category,
        merchant: merchant,
        note: 'Paid by ${person.name}',
        date: date);
    final id = await _db.insertTxn(t);
    final saved = t.copyWith(id: id);
    txns.add(saved);
    txns.sort((a, b) => b.date.compareTo(a.date));
    await _addEntry(LedgerEntry(
        personId: person.id!, amount: -share, txnId: id, kind: LedgerKind.paidForMe, date: date, note: merchant));
    _indexLedger();
    notifyListeners();
    return saved;
  }

  /// Money that pays back what's owed. [theyPaid]: they paid you (pass the money
  /// in as [via]); otherwise you paid them (the money out). No [via] = cash.
  Future<void> settle(Person p, double amount, {required bool theyPaid, Txn? via}) async {
    await _addEntry(LedgerEntry(
      personId: p.id!,
      amount: theyPaid ? -amount : amount,
      txnId: via?.id,
      kind: LedgerKind.settle,
      date: via?.date ?? DateTime.now(),
      note: via == null ? 'Cash or other' : via.title,
    ));
    _indexLedger();
    notifyListeners();
  }

  Future<void> deleteEntry(LedgerEntry e) async {
    if (e.id != null) await _db.deleteEntry(e.id!);
    ledger.removeWhere((x) => x.id == e.id);
    _indexLedger();
    notifyListeners();
  }

  /// Recent payments that could be a settle-up with [p]: money in if they're
  /// paying you, money out if you're paying them. Their name first.
  List<Txn> settleCandidates(Person p, {required bool theyPaid}) {
    final since = DateTime.now().subtract(const Duration(days: 120));
    final first = p.name.toLowerCase().split(' ').first;
    final list = txns
        .where((t) =>
            t.id != null &&
            t.isExpense != theyPaid &&
            !t.excluded &&
            !t.isSaving &&
            !t.date.isBefore(since) &&
            netAmount(t) > 0.005 &&
            ledgerFor(t).isEmpty)
        .toList();
    int rank(Txn t) => first.length >= 3 && t.merchant.toLowerCase().contains(first) ? 0 : 1;
    list.sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : b.date.compareTo(a.date);
    });
    return list;
  }

  /// The web page friends open from a request. It turns the link into
  /// "Pay ₹450" buttons for their UPI apps and stores nothing.
  static const payPage = 'https://zerogentic.github.io/Daily-Expense-Tracker/pay/';

  /// Open WhatsApp with a request as soon as a bill is split.
  bool autoRequest = true;

  Future<void> setAutoRequest(bool on) async {
    autoRequest = on;
    await _db.setSetting('auto_request', on ? '1' : '0');
    notifyListeners();
  }

  String requestNote(String? forWhat) => forWhat == null ? 'Split settle-up' : 'Split: $forWhat';

  /// A link friends can tap in WhatsApp (UPI links themselves aren't tappable there).
  String payLink(double amount, String note) => '$payPage?${upiLink(amount, note).split('?').last}';

  /// A phone number as WhatsApp wants it (91 and 10 digits), or null if it isn't one.
  static String? waNumber(String phone) {
    var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
    if (d.length == 10) return '91$d';
    if (d.length == 12 && d.startsWith('91')) return d;
    if (d.length > 10 && d.length <= 15 && phone.trim().startsWith('+')) return d;
    return null;
  }

  /// Opens their WhatsApp chat (or lets you pick one) with [text] typed in.
  String whatsAppLink(String phone, String text) =>
      'https://wa.me/${waNumber(phone) ?? ''}?text=${Uri.encodeComponent(text)}';

  String smsLink(String phone, String text) {
    final n = waNumber(phone);
    return 'sms:${n == null ? '' : '+$n'}${Platform.isIOS ? '&' : '?'}body=${Uri.encodeComponent(text)}';
  }

  Future<void> updatePerson(Person p, {String? name, String? phone}) async {
    final i = people.indexWhere((x) => x.id == p.id);
    if (i < 0) return;
    people[i] = people[i].copyWith(name: name, phone: phone?.trim());
    await _db.updatePerson(people[i]);
    people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    notifyListeners();
  }

  /// Remembers that you asked [p] to pay, and reminds you in a few days if they haven't.
  Future<void> markRequested(Person p) async {
    final i = people.indexWhere((x) => x.id == p.id);
    if (i < 0) return;
    final now = DateTime.now();
    people[i] = people[i].copyWith(requestedAt: now);
    await _db.updatePerson(people[i]);
    notifyListeners();
    await Reminders.schedule(
      personId: p.id!,
      title: '${p.name} hasn\'t paid you back yet',
      body: '${money(balanceOf(p))} is still due. Tap to send a reminder.',
      at: DateTime(now.year, now.month, now.day + Reminders.afterDays, 10),
    );
  }

  // ---------- Credit cards: spend now, pay next month ----------

  Map<int, bool> _cardFlags = {};

  /// Bought on a credit card: counted as spending now, paid with next month's bill.
  bool onCard(Txn t) {
    if (!t.isExpense || t.isCardBill || t.isSaving) return false;
    final own = t.id == null ? null : _cardFlags[t.id];
    return own ?? (false);
  }

  Future<void> setOnCard(Txn t, bool on) async {
    if (t.id == null) return;
    _cardFlags[t.id!] = on;
    await _db.setCardFlag(t.id!, on);
    notifyListeners();
  }

  bool _inCalendarMonth(Txn t, DateTime m) => t.date.year == m.year && t.date.month == m.month;

  /// Credit card bills paid in [m] (for earlier card spends).
  double cardBillsPaidIn(DateTime m) =>
      txns.where((t) => t.isCardBill && _inCalendarMonth(t, m)).fold(0, (s, t) => s + t.amount);

  /// Card spends counted in [m] that are paid with next month's bill.
  double cardDueFrom(DateTime m) => txnsIn(m).where((t) => t.countsAsSpend && onCard(t)).fold(0, (s, t) => s + counted(t));

  /// What's really free after card bills: left over, minus card bills paid this
  /// month, plus this month's card spends (counted, but not paid yet).
  double freeCashIn(DateTime m) => receivedIn(m) - spentIn(m) - savedIn(m) - cardBillsPaidIn(m) + cardDueFrom(m);

  // ---------- Insights ----------

  /// "Pay yourself first": what you plan to set aside when salary arrives.
  double? setAside;

  /// Nudges and report actions you dismissed or did.
  Set<String> dismissedNudges = {};

  Future<void> setSetAside(double amount) async {
    setAside = amount;
    await _db.setSetting('set_aside', amount.toStringAsFixed(0));
    notifyListeners();
  }

  Future<void> dismissNudge(String key) async {
    if (!dismissedNudges.add(key)) return;
    // Keep the list short: only this year's keys matter.
    final keep = dismissedNudges.toList();
    if (keep.length > 300) dismissedNudges = keep.sublist(keep.length - 300).toSet();
    await _db.setSetting('dismissed_nudges', jsonEncode(dismissedNudges.toList()));
    notifyListeners();
  }

  // ---------- Need / Want / Regret ----------

  /// Labels you chose, by transaction id.
  Map<int, SpendLabel> _labels = {};

  /// Your latest label for each payee, used to suggest the next one.
  Map<String, SpendLabel> _learnedLabels = {};

  /// Categories that are usually a need. Everything else starts as a want;
  /// nothing is called a regret until you say so.
  static const needCategories = {'rent', 'bills', 'groceries', 'health', 'education', 'emi', 'fuel', 'transport'};

  bool reviewReminder = false;
  bool reviewReminderAsked = false;

  void _learnLabels() {
    final learned = <String, SpendLabel>{};
    final byDate = txns.where((t) => t.id != null && _labels.containsKey(t.id) && t.merchant.isNotEmpty).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    for (final t in byDate) {
      learned[t.merchant.toLowerCase().trim()] = _labels[t.id]!;
    }
    _learnedLabels = learned;
  }

  /// Spending that can be labelled: counted, not savings.
  bool labelable(Txn t) => t.countsAsSpend && counted(t) > 0;

  /// The label you chose, or null if it's still a suggestion.
  SpendLabel? chosenLabel(Txn t) => t.id == null ? null : _labels[t.id];

  /// Your label; else what you chose last time for this payee; else the category's usual one.
  SpendLabel labelOf(Txn t) {
    final own = chosenLabel(t);
    if (own != null) return own;
    final learned = _learnedLabels[t.merchant.toLowerCase().trim()];
    if (learned != null) return learned;
    return needCategories.contains(t.category) ? SpendLabel.need : SpendLabel.want;
  }

  Future<void> setLabel(Txn t, SpendLabel label) async {
    if (t.id == null) return;
    _labels[t.id!] = label;
    await _db.setSpendLabel(t.id!, label.index);
    _learnLabels();
    notifyListeners();
  }

  /// An Unknown spend you haven't labelled: we can't guess Need or Want for it.
  bool isUnsorted(Txn t) =>
      labelable(t) &&
      t.category == 'other' &&
      chosenLabel(t) == null &&
      !_learnedLabels.containsKey(t.merchant.toLowerCase().trim());

  /// Unknown spends not yet labelled, in [m].
  double unsortedIn(DateTime m) => txnsIn(m).where(isUnsorted).fold(0.0, (s, t) => s + counted(t));

  Map<SpendLabel, double> labelTotals(DateTime m) {
    final out = {for (final l in SpendLabel.values) l: 0.0};
    for (final t in txnsIn(m)) {
      if (!labelable(t) || isUnsorted(t)) continue;
      final l = labelOf(t);
      out[l] = out[l]! + counted(t);
    }
    return out;
  }

  /// Spends from the last 7 days you haven't labelled yet, oldest first.
  List<Txn> get toReview {
    final since = DateTime.now().subtract(const Duration(days: 7));
    return txns.where((t) => labelable(t) && chosenLabel(t) == null && t.date.isAfter(since)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  /// What [monthly] put into a SIP grows to in [years] at [yearlyRate] a year.
  static double sipValue(double monthly, int years, {double yearlyRate = 0.12}) {
    final r = yearlyRate / 12;
    final n = years * 12;
    var growth = 1.0;
    for (var i = 0; i < n; i++) {
      growth *= 1 + r;
    }
    return monthly * ((growth - 1) / r) * (1 + r);
  }

  Future<void> setReviewReminder(bool on) async {
    reviewReminder = on;
    reviewReminderAsked = true;
    await _db.setSetting('review_reminder', on ? '1' : '0');
    notifyListeners();
    if (on) {
      await Reminders.scheduleDailyReview();
    } else {
      await Reminders.cancelDailyReview();
    }
  }

  /// Your UPI ID and the name shown with it, for payment requests.
  String myUpi = '';
  String myUpiName = '';

  Future<void> setMyUpi(String id, String name) async {
    myUpi = id.trim();
    myUpiName = name.trim();
    await _db.setSetting('my_upi', myUpi);
    await _db.setSetting('my_upi_name', myUpiName);
    notifyListeners();
  }

  /// A UPI payment link (also what the QR code holds) for [amount] to you.
  String upiLink(double amount, String note) {
    final parts = [
      'pa=$myUpi',
      if (myUpiName.isNotEmpty) 'pn=${Uri.encodeComponent(myUpiName)}',
      'am=${amount.toStringAsFixed(2)}',
      'cu=INR',
      'tn=${Uri.encodeComponent(note)}',
    ];
    return 'upi://pay?${parts.join('&')}';
  }

  /// The message sent with a payment request.
  String requestText(Person p, {required double amount, String? forWhat}) {
    final items = forWhat != null
        ? <String>[]
        : [
            for (final e in entriesOf(p).where((e) => e.kind == LedgerKind.split).take(5))
              '• ${e.note} (${dayMonth(e.date)}): ${money(e.amount)}',
          ];
    return [
      forWhat == null
          ? 'Hi ${p.name}, you owe me ${money(amount)}.'
          : 'Hi ${p.name}, your share for $forWhat is ${money(amount)}.',
      if (items.isNotEmpty) '',
      ...items,
      '',
      'Tap to pay by UPI: ${payLink(amount, requestNote(forWhat))}',
      'UPI ID: $myUpi${myUpiName.isEmpty ? '' : ' ($myUpiName)'}',
      'Thanks!',
    ].join('\n');
  }

  /// A friendly message listing what [p] owes.
  String reminderText(Person p) {
    final owed = balanceOf(p);
    final items = entriesOf(p).where((e) => e.kind == LedgerKind.split).take(5).toList();
    return [
      'Hi ${p.name}, a quick reminder that you owe me ${money(owed)}.',
      if (items.isNotEmpty) '',
      for (final e in items) '• ${e.note} (${dayMonth(e.date)}): ${money(e.amount)}',
      '',
      'Thanks!',
    ].join('\n');
  }

  // ---------- Refunds ----------
  List<RefundLink> refundLinks = [];
  final Map<int, double> _refundedOf = {};
  final Map<int, double> _usedOf = {};

  Future<void> _loadRefunds() async {
    refundLinks = await _db.refunds();
    _indexRefunds();
  }

  void _indexRefunds() {
    _refundedOf.clear();
    _usedOf.clear();
    final ids = {for (final t in txns) if (t.id != null) t.id!};
    for (final r in refundLinks) {
      if (!ids.contains(r.expenseId) || !ids.contains(r.incomeId)) continue;
      _refundedOf[r.expenseId] = (_refundedOf[r.expenseId] ?? 0) + r.amount;
      _usedOf[r.incomeId] = (_usedOf[r.incomeId] ?? 0) + r.amount;
    }
  }

  /// Total refunded on an expense.
  double refundedFor(Txn t) => t.id == null ? 0 : (_refundedOf[t.id] ?? 0);

  /// How much of an income is counted as refunds.
  double usedAsRefund(Txn t) => t.id == null ? 0 : (_usedOf[t.id] ?? 0);

  /// What a transaction adds to totals. Refunds come off the expense, in the
  /// expense's month, and the refunded part of an income stops counting as income.
  double counted(Txn t) {
    if (t.excluded) return 0;
    final v = (t.isExpense ? t.amount - refundedFor(t) : t.amount - usedAsRefund(t)) - notMine(t);
    return v < 0.005 ? 0 : v;
  }

  /// The amount after refunds: what was really spent, or what still counts as income.
  /// Unlike [counted], it ignores the "Count as an expense" switch.
  double netAmount(Txn t) {
    final v = (t.isExpense ? t.amount - refundedFor(t) : t.amount - usedAsRefund(t)) - notMine(t);
    return v < 0.005 ? 0 : v;
  }

  double remainingToRefund(Txn expense) {
    final v = expense.amount - refundedFor(expense) - notMine(expense);
    return v < 0.005 ? 0 : v;
  }

  double availableToLink(Txn income) {
    final v = income.amount - usedAsRefund(income) - notMine(income);
    return v < 0.005 ? 0 : v;
  }

  Txn? _txnById(int id) {
    for (final t in txns) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Refunds linked to [expense], each with the income it came from.
  List<(Txn, RefundLink)> refundsOf(Txn expense) {
    final out = <(Txn, RefundLink)>[];
    for (final r in refundLinks) {
      if (r.expenseId != expense.id) continue;
      final income = _txnById(r.incomeId);
      if (income != null) out.add((income, r));
    }
    return out;
  }

  /// Expenses that [income] is a refund for.
  List<(Txn, RefundLink)> refundedExpensesOf(Txn income) {
    final out = <(Txn, RefundLink)>[];
    for (final r in refundLinks) {
      if (r.incomeId != income.id) continue;
      final expense = _txnById(r.expenseId);
      if (expense != null) out.add((expense, r));
    }
    return out;
  }

  /// Money received from the expense date up to 90 days later that could be
  /// its refund: counted, not already used up, not already linked to it.
  /// Same payee first, then closest in time.
  List<Txn> refundCandidates(Txn expense) {
    final from = DateTime(expense.date.year, expense.date.month, expense.date.day);
    final to = expense.date.add(const Duration(days: 90));
    final payee = expense.merchant.toLowerCase().trim();
    final linked = {for (final r in refundLinks) if (r.expenseId == expense.id) r.incomeId};
    final list = txns
        .where((t) =>
            !t.isExpense &&
            !t.excluded &&
            t.id != null &&
            !linked.contains(t.id) &&
            !t.date.isBefore(from) &&
            !t.date.isAfter(to) &&
            availableToLink(t) > 0)
        .toList();
    int rank(Txn t) => payee.isNotEmpty && t.merchant.toLowerCase().trim() == payee ? 0 : 1;
    list.sort((a, b) {
      final r = rank(a) - rank(b);
      if (r != 0) return r;
      return a.date.difference(expense.date).abs().compareTo(b.date.difference(expense.date).abs());
    });
    return list;
  }

  Future<void> linkRefund(Txn expense, Txn income, double amount) async {
    if (expense.id == null || income.id == null || amount <= 0) return;
    final link = RefundLink(expenseId: expense.id!, incomeId: income.id!, amount: amount);
    final id = await _db.addRefund(link);
    refundLinks.add(RefundLink(id: id, expenseId: link.expenseId, incomeId: link.incomeId, amount: amount));
    _indexRefunds();
    notifyListeners();
  }

  /// Records a refund that has no matching income: adds it as a refund
  /// income transaction and links it to [expense].
  Future<void> addManualRefund(Txn expense, {required double amount, required DateTime date, String note = ''}) async {
    final income = Txn(
      amount: amount,
      type: TxnType.credit,
      category: 'refund',
      merchant: expense.merchant,
      note: note.trim().isEmpty ? 'Refund for ${expense.title}' : note.trim(),
      date: date,
    );
    final id = await _db.insertTxn(income);
    final saved = income.copyWith(id: id);
    txns.add(saved);
    txns.sort((a, b) => b.date.compareTo(a.date));
    await linkRefund(expense, saved, amount);
  }

  Future<void> unlinkRefund(RefundLink r) async {
    if (r.id != null) await _db.deleteRefund(r.id!);
    refundLinks.removeWhere((x) => x.id == r.id);
    _indexRefunds();
    notifyListeners();
  }

  // ---------- Queries ----------
  List<Txn> txnsIn(DateTime m) =>
      txns.where((t) => t.budgetMonth.year == m.year && t.budgetMonth.month == m.month).toList();

  double spentIn(DateTime m) =>
      txnsIn(m).where((t) => t.countsAsSpend).fold(0.0, (sum, t) => sum + counted(t));

  double receivedIn(DateTime m) =>
      txnsIn(m).where((t) => t.countsAsIncome).fold(0.0, (sum, t) => sum + counted(t));

  double spentInCategory(DateTime m, String category) => txnsIn(m)
      .where((t) => t.countsAsSpend && t.category == category)
      .fold(0.0, (sum, t) => sum + counted(t));

  /// Expense categories for the month, largest first.
  List<MapEntry<String, double>> spendByCategory(DateTime m) {
    final totals = <String, double>{};
    for (final t in txnsIn(m)) {
      if (!t.countsAsSpend || counted(t) <= 0) continue;
      totals[t.category] = (totals[t.category] ?? 0) + counted(t);
    }
    final list = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }

  /// Spending for the [count] months ending at the selected month.
  List<MapEntry<DateTime, double>> spendTrend(int count) {
    return [
      for (var i = count - 1; i >= 0; i--)
        MapEntry(DateTime(month.year, month.month - i), spentIn(DateTime(month.year, month.month - i))),
    ];
  }

  /// Money received for the [count] months ending at the selected month.
  List<double> receivedTrend(int count) => [
        for (var i = count - 1; i >= 0; i--) receivedIn(DateTime(month.year, month.month - i)),
      ];

  /// Largest single expense in the month, if any.
  Txn? biggestExpense(DateTime m) {
    Txn? best;
    for (final t in txnsIn(m)) {
      if (t.countsAsSpend && counted(t) > 0 && (best == null || counted(t) > counted(best))) best = t;
    }
    return best;
  }

  /// Every category in one group for the month, largest first. Under
  /// Invested, money taken back out of savings shows as a negative amount.
  List<MapEntry<String, double>> breakdown(DateTime m, Segment segment) {
    final totals = <String, double>{};
    for (final t in txnsIn(m)) {
      final v = counted(t);
      if (v <= 0) continue;
      double? add;
      switch (segment) {
        case Segment.spent:
          if (t.countsAsSpend) add = v;
        case Segment.invested:
          if (t.countsAsSaving) {
            add = v;
          } else if (t.countsAsWithdrawal) {
            add = -v;
          }
        case Segment.income:
          if (t.countsAsIncome) add = v;
      }
      if (add != null) totals[t.category] = (totals[t.category] ?? 0) + add;
    }
    return totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  /// Money put into savings and investments in the month.
  double savedIn(DateTime m) => txnsIn(m).where((t) => t.countsAsSaving).fold(0.0, (sum, t) => sum + counted(t));

  /// Money taken back out of savings in the month (redemptions, matured deposits).
  double withdrawnIn(DateTime m) =>
      txnsIn(m).where((t) => t.countsAsWithdrawal).fold(0.0, (sum, t) => sum + counted(t));

  /// Saved minus withdrawn.
  double netSavedIn(DateTime m) => savedIn(m) - withdrawnIn(m);

  /// Share of the month's income that went into savings, or null with no income.
  double? savingsRate(DateTime m) {
    final income = receivedIn(m);
    if (income <= 0) return null;
    return netSavedIn(m) / income;
  }

  /// Money saved for the [count] months ending at the selected month.
  List<double> savedTrend(int count) => [
        for (var i = count - 1; i >= 0; i--) savedIn(DateTime(month.year, month.month - i)),
      ];

  /// Spending divided by days so far (current month) or days in the month.
  double dailyAverage(DateTime m) {
    final now = DateTime.now();
    final days = (m.year == now.year && m.month == now.month) ? now.day : DateTime(m.year, m.month + 1, 0).day;
    return spentIn(m) / days;
  }

  List<MapEntry<String, double>> topMerchants(DateTime m, {int limit = 5}) {
    final totals = <String, double>{};
    for (final t in txnsIn(m)) {
      if (!t.countsAsSpend || t.merchant.isEmpty) continue;
      totals[t.merchant] = (totals[t.merchant] ?? 0) + counted(t);
    }
    final list = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return list.take(limit).toList();
  }

  double? get totalBudget => budgets[totalBudgetKey];

  /// Bills not yet paid this calendar month, soonest first.
  List<Bill> get unpaidBillsThisMonth {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final list = bills.where((b) => !b.isPaidFor(thisMonth)).toList()
      ..sort((a, b) => a.dueDateIn(thisMonth).compareTo(b.dueDateIn(thisMonth)));
    return list;
  }

  // ---------- Transactions ----------
  Future<void> addTxn(Txn t) async {
    final id = await _db.insertTxn(t);
    txns.insert(0, t.copyWith(id: id));
    txns.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
  }

  Future<void> updateTxn(Txn t) async {
    await _db.updateTxn(t);
    final i = txns.indexWhere((x) => x.id == t.id);
    if (i >= 0) txns[i] = t;
    txns.sort((a, b) => b.date.compareTo(a.date));
    notifyListeners();
  }

  /// Changes the category of one transaction only.
  Future<void> setCategory(Txn t, String category) async {
    final i = txns.indexWhere((x) => x.id == t.id);
    final current = i >= 0 ? txns[i] : t;
    await updateTxn(current.copyWith(category: category, excluded: _excludedAfterMove(current, category)));
  }

  /// Savings are tracked, not hidden: a transaction moved into a savings
  /// category counts again, unless it's a hidden duplicate alert.
  bool _excludedAfterMove(Txn t, String category) {
    if (!t.excluded) return false;
    final keepHidden = false;
    return categoryFor(category).saving && !keepHidden ? false : t.excluded;
  }

  /// Other transactions from the same merchant and in the same direction.
  List<Txn> similarTxns(Txn t) {
    final key = t.merchant.toLowerCase().trim();
    if (key.isEmpty) return const [];
    return txns
        .where((o) => o.id != t.id && o.type == t.type && o.merchant.toLowerCase().trim() == key)
        .toList();
  }

  /// Other transactions with the same payee name, money in or out.
  List<Txn> similarTxnsAnyDirection(Txn t) {
    final key = t.merchant.toLowerCase().trim();
    if (key.isEmpty) return const [];
    return txns.where((o) => o.id != t.id && o.merchant.toLowerCase().trim() == key).toList();
  }

  /// Moves several transactions to [category] in one go.
  Future<void> applyCategory(List<Txn> list, String category) async {
    final ids = {for (final t in list) t.id};
    for (var i = 0; i < txns.length; i++) {
      final t = txns[i];
      if (!ids.contains(t.id) || t.category == category) continue;
      final updated = t.copyWith(category: category, excluded: _excludedAfterMove(t, category));
      await _db.updateTxn(updated);
      txns[i] = updated;
    }
    notifyListeners();
  }

  /// For each payee, the category used most often in past transactions
  /// (money out or money in separately). Ties go to the most recent one.
  /// Catch-all and not-counted transactions don't vote.
  Map<String, String> learnedCategories(TxnType type) {
    final counts = <String, Map<String, int>>{};
    final latest = <String, Map<String, DateTime>>{};
    for (final t in txns) {
      if (t.type != type || t.excluded || t.merchant.isEmpty) continue;
      if (t.category == 'other' || t.category == 'income') continue;
      final k = t.merchant.toLowerCase().trim();
      final c = counts.putIfAbsent(k, () => {});
      c[t.category] = (c[t.category] ?? 0) + 1;
      final l = latest.putIfAbsent(k, () => {});
      final seen = l[t.category];
      if (seen == null || t.date.isAfter(seen)) l[t.category] = t.date;
    }
    final result = <String, String>{};
    counts.forEach((payee, byCategory) {
      String? best;
      for (final e in byCategory.entries) {
        if (best == null) {
          best = e.key;
          continue;
        }
        final diff = e.value - byCategory[best]!;
        if (diff > 0 || (diff == 0 && latest[payee]![e.key]!.isAfter(latest[payee]![best]!))) best = e.key;
      }
      if (best != null) result[payee] = best;
    });
    return result;
  }

  /// The best category for a new transaction from [merchant].
  String suggestCategory({required String merchant, required TxnType type, String text = '', Map<String, String>? history}) =>
      Categorizer.categorize(
        merchant: merchant,
        text: text,
        type: type,
        rules: rules,
        history: history ?? learnedCategories(type),
      );

  /// New transactions for [merchant] will be suggested [category].
  Future<void> rememberCategory(String merchant, String category) async {
    final key = merchant.toLowerCase().trim();
    if (key.isEmpty) return;
    rules[key] = category;
    await _db.setRule(key, category);
  }

  /// Marks a transaction as "not an expense" (or not income) so totals skip it.
  Future<void> setExcluded(Txn t, bool excluded) => updateTxn(t.copyWith(excluded: excluded));

  // ---------- Categories ----------
  /// Creates a category and returns its key.
  Future<String> addCategory(String label,
      {required bool income, required int iconIndex, required int colorIndex, bool saving = false}) async {
    final key = 'c_${DateTime.now().millisecondsSinceEpoch}';
    await _db.addCategory(key, label, iconIndex, colorIndex, income, saving: saving);
    await _loadCategories();
    notifyListeners();
    return key;
  }

  Future<void> _loadCategories() async {
    final rows = await _db.customCategories();
    customCategories
      ..clear()
      ..addAll(rows.where((c) => c.custom));
    categoryOverrides
      ..clear()
      ..addEntries(rows.where((c) => !c.custom).map((c) => MapEntry(c.key, c)));
  }

  /// Renames or restyles any category, built-in or custom.
  Future<void> updateCategory(Category c,
      {required String label, required int iconIndex, required int colorIndex, bool? saving}) async {
    await _db.saveCategory(c.key, label, iconIndex, colorIndex, c.income, saving: saving ?? c.saving);
    await _loadCategories();
    notifyListeners();
  }

  /// Puts a built-in category back to its original name, icon and colour.
  Future<void> resetCategory(Category c) async {
    await _db.resetCategory(c.key);
    await _loadCategories();
    notifyListeners();
  }

  Future<void> deleteCategory(Category c) async {
    final fallback = c.income ? 'income' : 'other';
    await _db.deleteCategory(c.key, fallback);
    customCategories.removeWhere((x) => x.key == c.key);
    rules.removeWhere((_, v) => v == c.key);
    budgets.remove(c.key);
    txns = await _db.allTxns();
    bills = await _db.bills();
    notifyListeners();
  }

  Future<void> deleteTxn(Txn t) async {
    if (t.id == null) return;
    await _db.deleteTxn(t.id!);
    await _db.deleteRefundsFor(t.id!);
    await _db.deleteLedgerFor(t.id!);
    ledger.removeWhere((e) => e.txnId == t.id);
    _indexLedger();
    refundLinks.removeWhere((r) => r.expenseId == t.id || r.incomeId == t.id);
    txns.removeWhere((x) => x.id == t.id);
    _indexRefunds();
    notifyListeners();
  }

  // ---------- Budgets ----------
  Future<void> setBudget(String category, double amount) async {
    await _db.setBudget(category, amount);
    if (amount <= 0) {
      budgets.remove(category);
    } else {
      budgets[category] = amount;
    }
    notifyListeners();
  }

  // ---------- Bills ----------
  Future<void> saveBill(Bill b) async {
    await _db.saveBill(b);
    bills = await _db.bills();
    notifyListeners();
  }

  Future<void> deleteBill(Bill b) async {
    if (b.id == null) return;
    await _db.deleteBill(b.id!);
    bills.removeWhere((x) => x.id == b.id);
    notifyListeners();
  }

  Future<void> markBillPaid(Bill b, {bool addExpense = true}) async {
    final now = DateTime.now();
    await saveBill(b.copyWith(lastPaid: now));
    if (addExpense) {
      await addTxn(Txn(
        amount: b.amount,
        type: TxnType.debit,
        category: b.category,
        merchant: b.name,
        note: 'Bill payment',
        date: now,
      ));
    }
  }

  Future<void> clearAll() async {
    await _db.clearAll();
    // Your UPI ID describes you, not your data: keep it.
    await _db.setSetting('my_upi', myUpi);
    await _db.setSetting('my_upi_name', myUpiName);
    await _db.setSetting('auto_request', autoRequest ? '1' : '0');
    if (reviewReminderAsked) await _db.setSetting('review_reminder', reviewReminder ? '1' : '0');
    _labels = {};
    _learnedLabels = {};
    _cardFlags = {};
    setAside = null;
    dismissedNudges = {};
    txns = [];
    budgets = {};
    bills = [];
    rules = {};
    customCategories.clear();
    categoryOverrides.clear();
    refundLinks = [];
    people = [];
    ledger = [];
    _indexLedger();
    _indexRefunds();
    notifyListeners();
  }
}

/// Makes [AppState] available to every screen.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
