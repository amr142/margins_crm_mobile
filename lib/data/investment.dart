import 'dart:math' as math;

import 'models.dart';

/// Present value of one installment, day-based annual discounting: the same
/// formula as the ERP's payment plan NPV (vp_realestate `_discount_installment`).
double presentValueOf(
  double amount,
  DateTime due,
  DateTime valuation,
  double annualRatePercent,
) {
  final days = math.max(0, due.difference(valuation).inDays);
  final years = days / 365.0;
  final rate = math.max(annualRatePercent, 0) / 100.0;
  final factor = math.pow(1 + rate, years).toDouble();
  return factor == 0 ? amount : amount / factor;
}

class InvestmentInput {
  const InvestmentInput({
    required this.price,
    required this.lines,
    required this.start,
    this.discountRate = 0,
    this.growthRate = 0,
    this.rentYield = 0,
    this.deliveryYears = 3,
    this.holdYears = 5,
  });

  /// Unit price (the payment plan total).
  final double price;

  /// The payment plan lines (down payment, installments, batches,
  /// maintenance at delivery when its date is null).
  final List<InstallmentLine> lines;

  /// Valuation date: the down payment date.
  final DateTime start;

  /// Annual discount rate % (central bank rate) for the value today.
  final double discountRate;

  /// Expected price growth % per year.
  final double growthRate;

  /// Yearly rent as % of the unit value, from delivery.
  final double rentYield;
  final int deliveryYears;

  /// Years after which the unit is sold.
  final int holdYears;
}

class InvestmentYear {
  const InvestmentYear({
    required this.year,
    required this.paid,
    required this.rent,
    required this.value,
  });

  final int year;

  /// Installments paid during the year.
  final double paid;
  final double rent;

  /// Unit value at the end of the year.
  final double value;
}

class InvestmentResult {
  const InvestmentResult({
    required this.nominal,
    required this.presentValue,
    required this.paidUntilSale,
    required this.remainingAtSale,
    required this.saleValue,
    required this.totalRent,
    required this.profit,
    required this.roiPercent,
    required this.irrPercent,
    required this.years,
  });

  /// All the payment plan, as written.
  final double nominal;

  /// Its value today at the discount rate.
  final double presentValue;
  double get financingDiscount => nominal - presentValue;
  double get financingDiscountPercent =>
      nominal == 0 ? 0 : financingDiscount / nominal * 100;

  final double paidUntilSale;

  /// Installments due after the sale (taken over by the buyer).
  final double remainingAtSale;
  final double saleValue;
  final double totalRent;

  /// Sale value minus what is still due, plus rent, minus what was paid.
  final double profit;
  final double roiPercent;

  /// Yearly return of the cash flows (IRR); null when it has no solution.
  final double? irrPercent;
  final List<InvestmentYear> years;
}

DateTime _addYears(DateTime date, int years) =>
    DateTime(date.year + years, date.month, date.day);

InvestmentResult calculateInvestment(InvestmentInput input) {
  final delivery = _addYears(input.start, input.deliveryYears);
  final sale = _addYears(input.start, input.holdYears);
  final growth = input.growthRate / 100;

  // dated outflows (maintenance is paid at delivery)
  final payments = [
    for (final line in input.lines) (line.date ?? delivery, line.amount),
  ];
  final nominal = payments.fold<double>(0, (sum, p) => sum + p.$2);
  final presentValue = payments.fold<double>(
    0,
    (sum, p) =>
        sum + presentValueOf(p.$2, p.$1, input.start, input.discountRate),
  );
  double valueAt(double years) => input.price * math.pow(1 + growth, years);

  final flows = <(DateTime, double)>[];
  var paidUntilSale = 0.0;
  var remaining = 0.0;
  for (final (date, amount) in payments) {
    if (date.isAfter(sale)) {
      remaining += amount;
    } else {
      paidUntilSale += amount;
      flows.add((date, -amount));
    }
  }
  final years = <InvestmentYear>[];
  var totalRent = 0.0;
  for (var year = 1; year <= input.holdYears; year++) {
    final from = _addYears(input.start, year - 1);
    final to = _addYears(input.start, year);
    final paid = payments
        .where(
          (p) =>
              !p.$1.isBefore(from) && p.$1.isBefore(to) && !p.$1.isAfter(sale),
        )
        .fold<double>(0, (sum, p) => sum + p.$2);
    // rent of the year, once the unit is delivered
    final rent = year > input.deliveryYears
        ? valueAt(year - 1.0) * input.rentYield / 100
        : 0.0;
    if (rent > 0) flows.add((to, rent));
    totalRent += rent;
    years.add(
      InvestmentYear(
        year: year,
        paid: paid,
        rent: rent,
        value: valueAt(year * 1.0),
      ),
    );
  }
  final saleValue = valueAt(input.holdYears * 1.0);
  flows.add((sale, saleValue - remaining));
  final profit = saleValue - remaining + totalRent - paidUntilSale;
  return InvestmentResult(
    nominal: nominal,
    presentValue: presentValue,
    paidUntilSale: paidUntilSale,
    remainingAtSale: remaining,
    saleValue: saleValue,
    totalRent: totalRent,
    profit: profit,
    roiPercent: paidUntilSale == 0 ? 0 : profit / paidUntilSale * 100,
    irrPercent: _irr(flows, input.start),
    years: years,
  );
}

/// Annual rate where the dated cash flows are worth zero (bisection).
double? _irr(List<(DateTime, double)> flows, DateTime start) {
  if (!flows.any((f) => f.$2 < 0) || !flows.any((f) => f.$2 > 0)) return null;
  double npv(double rate) {
    var sum = 0.0;
    for (final (date, amount) in flows) {
      final years = date.difference(start).inDays / 365.0;
      sum += amount / math.pow(1 + rate, years);
    }
    return sum;
  }

  var low = -0.99;
  var high = 10.0;
  var npvLow = npv(low);
  final npvHigh = npv(high);
  if (npvLow.sign == npvHigh.sign) return null;
  for (var i = 0; i < 200; i++) {
    final mid = (low + high) / 2;
    final value = npv(mid);
    if (value.abs() < 0.01) return mid * 100;
    if (value.sign == npvLow.sign) {
      low = mid;
      npvLow = value;
    } else {
      high = mid;
    }
  }
  return (low + high) / 2 * 100;
}
