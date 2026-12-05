import 'package:expensetracker/format.dart';
import 'package:expensetracker/models.dart';
import 'package:expensetracker/period.dart';
import 'package:expensetracker/services/insights.dart';
import 'package:expensetracker/services/categorizer.dart';
import 'package:expensetracker/services/db.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Builds a realistic month and checks every number the dashboard shows.
void main() {
  late AppState state;
  final now = DateTime.now();
  final month = DateTime(now.year, now.month);
  final lastMonth = DateTime(now.year, now.month - 1);
  DateTime day(int d) => DateTime(now.year, now.month, d, 10);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    state = AppState(await AppDb.open());
    await state.load();
    await state.clearAll();
  });

  Future<Txn> add(String payee, double amount, TxnType type, String category, DateTime date) async {
    await state.addTxn(Txn(amount: amount, type: type, category: category, merchant: payee, date: date));
    return state.txns.firstWhere((t) => t.merchant == payee && t.amount == amount && t.date == date);
  }

  test('Dashboard totals add up', () async {
    await add('Acme Ltd', 50000, TxnType.credit, 'salary', day(1));
    await add('Swiggy', 500, TxnType.debit, 'food', day(2));
    final amazon = await add('Amazon', 2000, TxnType.debit, 'shopping', day(2));
    final uber = await add('Uber', 400, TxnType.debit, 'transport', day(3));
    final friend = await add('Ravi', 300, TxnType.credit, 'misc_income', day(4));
    await add('ICCL SIP', 5000, TxnType.debit, 'investments', day(5));
    await add('Groww', 1000, TxnType.credit, 'redemption', day(5));
    final self = await add('Me HDFC', 10000, TxnType.debit, 'transfers', day(5));
    final lastMonthBuy = await add('Flipkart', 1000, TxnType.debit, 'shopping', DateTime(lastMonth.year, lastMonth.month, 20, 10));
    final flipkartRefund = await add('Flipkart', 1000, TxnType.credit, 'refund', day(3));

    await state.setExcluded(self, true); // transfer between own accounts
    await state.addManualRefund(amazon, amount: 2000, date: day(6)); // full refund, added by hand
    await state.linkRefund(uber, friend, 100); // partial: ₹100 of Ravi's ₹300 refunds the Uber ride
    await state.linkRefund(lastMonthBuy, flipkartRefund, 1000); // refund arrives the month after

    // Spent: Swiggy 500 + Amazon 0 (refunded) + Uber 300 (400 - 100). Not the SIP, not the self-transfer.
    expect(state.spentIn(month), 800);
    // Received: salary 50,000 + the ₹200 of Ravi's money that isn't a refund.
    // Not the Flipkart refund, the manual Amazon refund, or the Groww redemption.
    expect(state.receivedIn(month), 50200);
    expect(state.savedIn(month), 5000);
    expect(state.withdrawnIn(month), 1000);
    expect(state.netSavedIn(month), 4000);
    expect(state.savingsRate(month), closeTo(4000 / 50200, 1e-9));
    // Left over on the dashboard = received - spent - net invested.
    expect(state.receivedIn(month) - state.spentIn(month) - state.netSavedIn(month), 45400);

    // "Where it went" adds up to Spent, and fully refunded categories drop out.
    final byCategory = Map.fromEntries(state.spendByCategory(month));
    expect(byCategory, {'food': 500.0, 'transport': 300.0});
    expect(byCategory.values.fold<double>(0, (a, b) => a + b), state.spentIn(month));
    expect(state.spentInCategory(month, 'shopping'), 0);
    expect(state.biggestExpense(month)?.merchant, 'Swiggy');

    // The refund comes off the month of the purchase.
    expect(state.spentIn(lastMonth), 0);

    // What each transaction shows.
    expect(state.netAmount(amazon), 0);
    expect(state.netAmount(uber), 300);
    expect(state.netAmount(friend), 200);
  });

  test('Unlinking a refund puts the totals back', () async {
    final shoes = await add('Myntra', 3000, TxnType.debit, 'shopping', day(2));
    final back = await add('Myntra', 3000, TxnType.credit, 'refund', day(4));
    await state.linkRefund(shoes, back, 3000);
    expect(state.spentIn(month), 0);
    expect(state.receivedIn(month), 0);
    await state.unlinkRefund(state.refundsOf(shoes).single.$2);
    expect(state.spentIn(month), 3000);
    expect(state.receivedIn(month), 3000);
  });

  test('Investments that were switched off count once moved to a savings category', () async {
    final sip = await add('Zerodha Coin', 3000, TxnType.debit, 'other', day(2));
    await state.setExcluded(sip, true);
    expect(state.savedIn(month), 0);
    await state.setCategory(sip, 'investments');
    expect(state.savedIn(month), 3000);
    expect(state.spentIn(month), 0);
  });

  test('Each dashboard tab lists every category and adds up to its total', () async {
    await add('Acme Ltd', 60000, TxnType.credit, 'salary', day(1));
    await add('Ravi', 2000, TxnType.credit, 'misc_income', day(2));
    for (final c in ['food', 'groceries', 'transport', 'fuel', 'shopping', 'bills', 'rent', 'health']) {
      await add('Shop $c', 100, TxnType.debit, c, day(3));
    }
    await add('ICCL SIP', 5000, TxnType.debit, 'investments', day(5));
    await add('Bank FD', 10000, TxnType.debit, 'deposits', day(5));
    await add('Groww', 1500, TxnType.credit, 'redemption', day(6));

    final spent = state.breakdown(month, Segment.spent);
    expect(spent.length, 8); // all categories, not just the top six
    expect(spent.fold<double>(0, (s, e) => s + e.value), state.spentIn(month));

    final invested = Map.fromEntries(state.breakdown(month, Segment.invested));
    expect(invested, {'deposits': 10000.0, 'investments': 5000.0, 'redemption': -1500.0});
    expect(invested.values.fold<double>(0, (s, v) => s + v), state.netSavedIn(month));

    final income = state.breakdown(month, Segment.income);
    expect(income.map((e) => e.key), ['salary', 'misc_income']);
    expect(income.fold<double>(0, (s, e) => s + e.value), state.receivedIn(month));
  });

  test('Categories sit in three groups, and returns are income', () async {
    expect(categoryFor('investments').group, CategoryGroup.investment);
    expect(categoryFor('deposits').group, CategoryGroup.investment);
    expect(categoryFor('redemption').group, CategoryGroup.investment);
    expect(categoryFor('returns').group, CategoryGroup.income);
    expect(categoryFor('food').group, CategoryGroup.expense);
    expect(categoriesIn(CategoryGroup.expense).any((c) => c.saving), isFalse);

    await add('HDFC MF', 800, TxnType.credit, 'returns', day(2));
    await add('Groww', 20000, TxnType.credit, 'redemption', day(2));
    expect(state.receivedIn(month), 800); // the dividend is income, the redemption is not
    expect(state.withdrawnIn(month), 20000);
  });

  test('Month-end salary counts toward the next month', () async {
    Txn salary(DateTime d, {String note = ''}) =>
        Txn(amount: 90000, type: TxnType.credit, category: 'salary', merchant: 'Acme', note: note, date: d);
    expect(salary(DateTime(2026, 8, 30)).budgetMonth, DateTime(2026, 9)); // 'Aug salary' paid on 30 Aug
    expect(salary(DateTime(2026, 8, 27)).budgetMonth, DateTime(2026, 9));
    expect(salary(DateTime(2026, 2, 25)).budgetMonth, DateTime(2026, 3)); // last 5 days of a short month
    expect(salary(DateTime(2026, 8, 20)).budgetMonth, DateTime(2026, 8));
    expect(salary(DateTime(2026, 8, 20), note: 'Sep salary advance').budgetMonth, DateTime(2026, 9));
    expect(salary(DateTime(2026, 9, 1)).budgetMonth, DateTime(2026, 9));
    expect(salary(DateTime(2026, 12, 30)).budgetMonth, DateTime(2027, 1));
    // Rent paid or received at month end is for the next month too; other money stays.
    expect(Txn(amount: 500, type: TxnType.credit, category: 'misc_income', date: DateTime(2026, 8, 30)).budgetMonth,
        DateTime(2026, 8));
    expect(Txn(amount: 500, type: TxnType.debit, category: 'food', date: DateTime(2026, 8, 30)).budgetMonth,
        DateTime(2026, 8));
    expect(Txn(amount: 18000, type: TxnType.debit, category: 'rent', date: DateTime(2026, 11, 28)).budgetMonth,
        DateTime(2026, 12));
    expect(Txn(amount: 18000, type: TxnType.debit, category: 'rent', date: DateTime(2026, 11, 5)).budgetMonth,
        DateTime(2026, 11));
    expect(Txn(amount: 15000, type: TxnType.credit, category: 'rent_income', date: DateTime(2026, 11, 29)).budgetMonth,
        DateTime(2026, 12));
    expect(Txn(amount: 15000, type: TxnType.credit, category: 'rent_income', note: 'Dec rent', date: DateTime(2026, 11, 20)).budgetMonth,
        DateTime(2026, 12));
    expect(Categorizer.categorize(merchant: 'Suresh', text: 'Rent for Dec credited', type: TxnType.credit), 'rent_income');
    expect(Categorizer.categorize(merchant: 'Suresh', text: 'credited to current a/c', type: TxnType.credit), 'income');

    final aug = DateTime(2026, 8), sep = DateTime(2026, 9);
    final paid = await add('Acme Payroll', 90000, TxnType.credit, 'salary', DateTime(2026, 8, 30, 10));
    expect(state.receivedIn(aug), 0);
    expect(state.receivedIn(sep), 90000);
    // The user can keep it in August instead.
    await state.setCountMonth(paid, aug);
    expect(state.receivedIn(aug), 90000);
    expect(state.receivedIn(sep), 0);
  });

  test('Splitting: only your share counts; settle-ups are not income or spending', () async {
    expect(equalShares(1000, 3), [333.33, 333.33, 333.34]);

    final dinner = await add('Barbeque Nation', 3000, TxnType.debit, 'food', day(2));
    final ravi = await state.addPerson('Ravi');
    final anu = await state.addPerson('Anu');
    await state.splitExpense(dinner, {ravi.id!: 1000, anu.id!: 1000});
    expect(state.spentIn(month), 1000);
    expect(state.balanceOf(ravi), 1000);
    expect(state.netAmount(dinner), 1000);

    // Ravi pays back by UPI: that money isn't income.
    final upi = await add('Ravi Kumar', 1000, TxnType.credit, 'income', day(3));
    expect(state.settleCandidates(ravi, theyPaid: true).first.merchant, 'Ravi Kumar');
    await state.settle(ravi, 1000, theyPaid: true, via: upi);
    expect(state.balanceOf(ravi), 0);
    expect(state.receivedIn(month), 0);

    // Anu pays back in cash.
    await state.settle(anu, 1000, theyPaid: true);
    expect(state.balanceOf(anu), 0);

    // Anu pays for a movie; your share is your spending and you owe her.
    await state.friendPaid(person: anu, share: 400, merchant: 'Movie', category: 'entertainment', date: day(4));
    expect(state.balanceOf(anu), -400);
    expect(state.spentIn(month), 1400);

    // You pay Anu back: not spending again.
    final myUpi = await add('Anu', 400, TxnType.debit, 'other', day(5));
    await state.settle(anu, 400, theyPaid: false, via: myUpi);
    expect(state.balanceOf(anu), 0);
    expect(state.spentIn(month), 1400);

    // Removing the split makes the dinner fully yours again.
    await state.removeSplit(dinner);
    expect(state.netAmount(dinner), 3000);
    expect(state.reminderText(ravi), contains('Ravi'));
  });

  test('UPI payment requests', () async {
    await state.setMyUpi('rajesh@okhdfcbank', 'Rajesh Kumar');
    expect(state.upiLink(1170, 'Split: BigBasket'),
        'upi://pay?pa=rajesh@okhdfcbank&pn=Rajesh%20Kumar&am=1170.00&cu=INR&tn=Split%3A%20BigBasket');
    final ravi = await state.addPerson('Ravi');
    final text = state.requestText(ravi, amount: 1170, forWhat: 'BigBasket');
    expect(text, contains('₹1,170'));
    expect(text, contains('rajesh@okhdfcbank'));
    await state.setMyUpi('', '');
  });

  test('Requests carry a tappable pay link for the friend\'s WhatsApp', () async {
    await state.setMyUpi('rajesh@okhdfcbank', 'Rajesh Kumar');
    expect(state.payLink(450, 'Split: Dominos'),
        'https://zerogentic.github.io/Daily-Expense-Tracker/pay/?pa=rajesh@okhdfcbank&pn=Rajesh%20Kumar&am=450.00&cu=INR&tn=Split%3A%20Dominos');
    expect(AppState.waNumber('98765 43210'), '919876543210');
    expect(AppState.waNumber('+91 98765-43210'), '919876543210');
    expect(AppState.waNumber('09876543210'), '919876543210');
    expect(AppState.waNumber('12345'), isNull);
    expect(state.whatsAppLink('98765 43210', 'Hi'), 'https://wa.me/919876543210?text=Hi');
    expect(state.whatsAppLink('', 'Hi'), 'https://wa.me/?text=Hi');
    final ravi = await state.addPerson('Ravi');
    await state.updatePerson(ravi, phone: '98765 43210');
    expect(state.personById(ravi.id!)!.phone, '98765 43210');
    final text = state.requestText(state.personById(ravi.id!)!, amount: 450, forWhat: 'Dominos');
    expect(text, contains('https://zerogentic.github.io/Daily-Expense-Tracker/pay/?pa=rajesh@okhdfcbank'));
    expect(text, contains('tn=Split%3A%20Dominos'));
    await state.setMyUpi('', '');
  });

  test('Asking a friend is remembered until they pay', () async {
    final bill = await add('Dominos', 900, TxnType.debit, 'food', day(2));
    final ravi = await state.addPerson('Ravi');
    await state.splitExpense(bill, {ravi.id!: 450});
    await state.markRequested(ravi);
    expect(state.personById(ravi.id!)!.requestedAt, isNotNull);
    final again = AppState(await AppDb.open());
    await again.load();
    expect(again.personById(ravi.id!)!.requestedAt, isNotNull);
    await state.settle(state.personById(ravi.id!)!, 450, theyPaid: true);
    expect(state.personById(ravi.id!)!.requestedAt, isNull);
  });

  test('Need, Want and Regret: defaults, learning and totals', () async {
    final now = DateTime.now();
    // A bill, not rent: rent paid at month end counts in the next month.
    final rent = await add('Airtel', 18000, TxnType.debit, 'bills', now.subtract(const Duration(hours: 3)));
    final pizza = await add('Swiggy', 600, TxnType.debit, 'food', now.subtract(const Duration(hours: 2)));
    expect(state.labelOf(rent), SpendLabel.need);
    expect(state.labelOf(pizza), SpendLabel.want);
    expect(state.toReview.map((t) => t.id), containsAll([rent.id, pizza.id]));

    await state.setLabel(pizza, SpendLabel.regret);
    expect(state.toReview.map((t) => t.id), isNot(contains(pizza.id)));
    // The next Swiggy order is suggested as a regret too, but not yet chosen.
    final again = await add('Swiggy', 450, TxnType.debit, 'food', now.subtract(const Duration(hours: 1)));
    expect(state.labelOf(again), SpendLabel.regret);
    expect(state.chosenLabel(again), isNull);

    final totals = state.labelTotals(DateTime(now.year, now.month));
    expect(totals[SpendLabel.regret], 1050);
    expect(totals[SpendLabel.need], greaterThanOrEqualTo(18000));

    // ₹4,200 a month in a SIP at 12% for 10 years is about ₹9.76 lakh.
    expect(AppState.sipValue(4200, 10), closeTo(975800, 1000));
  });

  test('Month-end report: score, what changed and actions', () async {
    final oct = DateTime(2026, 10), sep = DateTime(2026, 9), nov = DateTime(2026, 11);
    for (final m in [sep, oct]) {
      await add('Acme', 100000, TxnType.credit, 'salary', DateTime(m.year, m.month, 2));
      await add('Swiggy', 3000, TxnType.debit, 'food', DateTime(m.year, m.month, 10));
      await add('Groww SIP', 10000, TxnType.debit, 'investments', DateTime(m.year, m.month, 5));
    }
    await add('Acme', 100000, TxnType.credit, 'salary', DateTime(2026, 11, 2));
    await add('Swiggy', 6000, TxnType.debit, 'food', DateTime(2026, 11, 10));
    await add('Zara', 30000, TxnType.debit, 'shopping', DateTime(2026, 11, 12));
    final r = MonthReport.build(state, nov);
    expect(r.spent, 36000);
    expect(r.invested, 0);
    expect(r.savedRate, closeTo(0.64, 0.001));
    expect(r.investedMonths, 2);
    // Food doubled against its usual ₹3,000; shopping is new.
    final food = r.changes.firstWhere((c) => c.category == 'food');
    expect(food.percent, 100);
    expect(r.changes.first.category, 'shopping');
    // Saving is full marks; nothing invested this month costs the investing part.
    expect(r.parts.first.points, 30);
    expect(r.parts[1].points, 0);
    expect(r.score, inInclusiveRange(40, 80));
    // Actions: a limit for food, and set aside to reach 15% invested.
    expect(r.actions.any((a) => a.kind == ActionKind.setLimit && a.category == 'food' && a.amount == 4000), isTrue);
    final aside = r.actions.firstWhere((a) => a.kind == ActionKind.setAside);
    expect(aside.amount, 15000);
    expect(r.actions.length, lessThanOrEqualTo(3));
  });

  test('Nudges: salary day, unusual spend, budget pace; dismissed ones go away', () async {
    final now = DateTime(2026, 11, 12, 20);
    await add('Acme', 90000, TxnType.credit, 'salary', DateTime(2026, 11, 10, 9));
    for (var i = 1; i <= 5; i++) {
      await add('Myntra', 1200, TxnType.debit, 'shopping', DateTime(2026, 10, i * 4));
    }
    final tv = await add('Croma', 8400, TxnType.debit, 'shopping', DateTime(2026, 11, 11, 18));
    await state.setBudget(AppState.totalBudgetKey, 12000);
    final list = nudges(state, now: now);
    expect(list.first.key, startsWith('salary-'));
    expect(list.first.amount, 18000);
    expect(list.any((n) => n.key == 'big-${tv.id}'), isTrue);
    expect(list.any((n) => n.key.startsWith('pace-')), isTrue); // 70% used by the 12th
    await state.dismissNudge(list.first.key);
    expect(nudges(state, now: now).first.key, isNot(startsWith('salary-')));
    await state.setSetAside(18000);
    expect(state.setAside, 18000);
  });

  test('Credit card: bill paid lowers what is free, card spends due next month add back', () async {
    final m = DateTime(2026, 12);
    await add('Acme', 85000, TxnType.credit, 'salary', DateTime(2026, 12, 1));
    final groceries = await add('BigBasket', 6000, TxnType.debit, 'groceries', DateTime(2026, 12, 3));
    await add('Rent', 18000, TxnType.debit, 'bills', DateTime(2026, 12, 4));
    await add('HDFC Credit Card', 15000, TxnType.debit, 'card_payment', DateTime(2026, 12, 2));
    expect(state.spentIn(m), 24000); // the bill isn't spending
    expect(state.cardBillsPaidIn(m), 15000);
    expect(state.freeCashIn(m), 85000 - 24000 - 15000);
    await state.setOnCard(groceries, true);
    expect(state.cardDueFrom(m), 6000);
    expect(state.freeCashIn(m), 85000 - 24000 - 15000 + 6000);
  });

  test('Periods: year, financial year, ranges and totals across months', () async {
    expect(Period.year(2026).label, '2026');
    final fy = Period.fiscalYear(DateTime(2026, 2));
    expect(fy.start, DateTime(2025, 4));
    expect(fy.end, DateTime(2026, 3));
    expect(fy.label, 'FY 2025–26');
    expect(Period.fiscalYear(DateTime(2026, 4)).start, DateTime(2026, 4));
    final r = Period.range(DateTime(2026, 6), DateTime(2026, 1));
    expect(r.count, 6);
    expect(r.label, 'Jan – Jun 2026');
    expect(Period.range(DateTime(2025, 11), DateTime(2026, 2)).label, 'Nov 2025 – Feb 2026');
    expect(Period.last12(DateTime(2026, 12)).start, DateTime(2026, 1));
    expect(Period.year(2025).shifted(1), Period.year(2026));

    await add('Acme', 50000, TxnType.credit, 'salary', DateTime(2025, 5, 2));
    await add('Swiggy', 400, TxnType.debit, 'food', DateTime(2025, 5, 9));
    await add('Swiggy', 600, TxnType.debit, 'food', DateTime(2026, 1, 9));
    // Salary on 30 March counts in April, the next financial year.
    await add('Acme', 50000, TxnType.credit, 'salary', DateTime(2026, 3, 30));
    final fy25 = Period.fiscalYear(DateTime(2025, 5));
    expect(state.sumOver(fy25, state.spentIn), 1000);
    expect(state.sumOver(fy25, state.receivedIn), 50000);
    expect(state.breakdownFor(fy25, Segment.spent).single.value, 1000);
    expect(state.sumOver(Period.year(2026), state.spentIn), 600);
    state.setPeriod(Period.year(2025));
    expect(state.isMonthView, isFalse);
    state.setPeriod(Period.month(DateTime(2026, 1)));
    expect(state.isMonthView, isTrue);
    expect(state.month, DateTime(2026, 1));
  });

  test('Unknown spends are not sorted until labelled; totals in whole rupees', () async {
    final now = DateTime.now();
    final m = DateTime(now.year, now.month);
    final t1 = await add('Ramesh', 2000.40, TxnType.debit, 'other', now.subtract(const Duration(hours: 2)));
    await add('Swiggy', 500, TxnType.debit, 'food', now.subtract(const Duration(hours: 1)));
    expect(state.unsortedIn(m), closeTo(2000.40, 0.001));
    expect(state.labelTotals(m)[SpendLabel.want], 500);
    await state.setLabel(t1, SpendLabel.need);
    expect(state.unsortedIn(m), 0);
    expect(state.labelTotals(m)[SpendLabel.need], closeTo(2000.40, 0.001));
    expect(moneyRound(1589662.50), '₹15,89,663');
  });
}
