import 'models.dart';

/// Installment schedule of a unit price with an Odoo payment plan, built with
/// the rules of sales.quotation.compute_installments (estate_custom):
/// - down payment: % of the price (or the plan's fixed amount), rounded;
/// - yearly batches: % of the price (or an amount), N months after the first installment date;
/// - regular installments: (price - down payment - batches) / (plan count - batch count),
///   every `everyMonths` months from the first installment date;
/// - amounts truncated to whole pounds, the rounding residual on the first regular installment;
/// - maintenance deposit (% of the price or an amount) at delivery.
/// The quotation in Odoo stays the reference (price list, discounts, exact dates).
class PaymentSchedule {
  PaymentSchedule._(
    this.price,
    this.plan,
    this.lines,
    this.firstInstallmentDate,
  );

  final double price;
  final PaymentPlan plan;
  final List<InstallmentLine> lines;
  final DateTime firstInstallmentDate;

  factory PaymentSchedule.build({
    required double price,
    required PaymentPlan plan,
    DateTime? start,
  }) {
    final downDate = _day(start ?? DateTime.now());
    final firstDate = firstInstallmentDateFor(downDate, plan);
    final lines = <InstallmentLine>[];

    final down =
        (plan.downPaymentAmount ?? price * plan.downPaymentPercent / 100)
            .roundToDouble();
    lines.add(
      InstallmentLine(
        kind: InstallmentKind.downPayment,
        name: 'Down payment',
        amount: down,
        date: downDate,
      ),
    );

    final batches = <InstallmentLine>[];
    for (final (index, batch) in plan.yearlyBatches.indexed) {
      batches.add(
        InstallmentLine(
          kind: InstallmentKind.yearlyBatch,
          name: 'Yearly batch ${index + 1}',
          amount: batch.isPercent ? price * batch.value / 100 : batch.value,
          date: _addMonths(firstDate, batch.months),
        ),
      );
    }
    final batchTotal = batches.fold<double>(
      0,
      (sum, line) => sum + line.amount,
    );

    final regularCount = plan.installments - batches.length;
    final remaining = price - down - batchTotal;
    final regular = <InstallmentLine>[];
    if (regularCount > 0 && remaining > 0) {
      final each = remaining / regularCount;
      for (var i = 0; i < regularCount; i++) {
        regular.add(
          InstallmentLine(
            kind: InstallmentKind.installment,
            name: 'Installment ${i + 1}',
            amount: each,
            date: _addMonths(firstDate, plan.everyMonths * i),
          ),
        );
      }
    }

    // Odoo truncates every line and puts the residual on the first regular installment
    var schedule = [...lines, ...batches, ...regular];
    final rawTotal = schedule.fold<double>(0, (sum, line) => sum + line.amount);
    schedule = [
      for (final line in schedule)
        _withAmount(line, line.amount.truncateToDouble()),
    ];
    final residual =
        rawTotal.roundToDouble() -
        schedule.fold<double>(0, (sum, line) => sum + line.amount);
    final firstRegular = schedule.indexWhere(
      (line) => line.kind == InstallmentKind.installment,
    );
    if (firstRegular >= 0 && residual != 0) {
      schedule[firstRegular] = _withAmount(
        schedule[firstRegular],
        schedule[firstRegular].amount + residual,
      );
    }
    schedule.sort((a, b) => a.date!.compareTo(b.date!));

    if (plan.maintenanceValue > 0) {
      schedule.add(
        InstallmentLine(
          kind: InstallmentKind.maintenance,
          name: 'Maintenance deposit',
          amount:
              (plan.maintenanceIsPercent
                      ? price * plan.maintenanceValue / 100
                      : plan.maintenanceValue)
                  .truncateToDouble(),
        ),
      );
    }
    return PaymentSchedule._(price, plan, schedule, firstDate);
  }

  double get downPayment => lines
      .where((l) => l.kind == InstallmentKind.downPayment)
      .fold(0, (sum, l) => sum + l.amount);

  List<InstallmentLine> get installments =>
      lines.where((l) => l.kind == InstallmentKind.installment).toList();

  List<InstallmentLine> get yearlyBatches =>
      lines.where((l) => l.kind == InstallmentKind.yearlyBatch).toList();

  double get maintenance => lines
      .where((l) => l.kind == InstallmentKind.maintenance)
      .fold(0, (sum, l) => sum + l.amount);

  /// Total of the unit price (maintenance excluded); equals the price.
  double get unitTotal => lines
      .where((l) => l.kind != InstallmentKind.maintenance)
      .fold(0, (sum, l) => sum + l.amount);

  DateTime? get lastDate {
    final dated = lines.where((l) => l.date != null).toList();
    return dated.isEmpty ? null : dated.last.date;
  }

  /// First installment: the plan's delay (else one period) after the down
  /// payment, on the next 1st, 10th or 20th (the days Odoo accepts).
  static DateTime firstInstallmentDateFor(DateTime downDate, PaymentPlan plan) {
    final delay = plan.firstInstallmentAfter > 0
        ? plan.firstInstallmentAfter
        : plan.everyMonths;
    final raw = _addMonths(_day(downDate), delay);
    for (final day in const [1, 10, 20]) {
      if (raw.day <= day) return DateTime(raw.year, raw.month, day);
    }
    return DateTime(raw.year, raw.month + 1, 1);
  }

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime _addMonths(DateTime date, int months) {
    final target = DateTime(date.year, date.month + months, 1);
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    return DateTime(
      target.year,
      target.month,
      date.day > lastDay ? lastDay : date.day,
    );
  }

  static InstallmentLine _withAmount(InstallmentLine line, double amount) =>
      InstallmentLine(
        kind: line.kind,
        name: line.name,
        amount: amount,
        date: line.date,
      );
}
