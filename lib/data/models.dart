/// Plain data objects used by the screens. The Odoo and demo backends both
/// produce them, so screens never deal with raw RPC maps.
library;

class Choice {
  const Choice(this.id, this.name);

  final int id;
  final String name;

  /// Odoo many2one value `[id, "name"]` or false.
  static Choice? fromMany2one(dynamic value) {
    if (value is List && value.length >= 2 && value[0] is num) {
      return Choice((value[0] as num).toInt(), '${value[1]}');
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is Choice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// One value of an Odoo selection field.
class SelectionOption {
  const SelectionOption(this.value, this.label);

  final String value;
  final String label;
}

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.login,
    this.companyName,
  });

  final int id;
  final String name;
  final String login;
  final String? companyName;

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  String get firstName => name.trim().split(RegExp(r'\s+')).first;
}

class Stage {
  const Stage({
    required this.id,
    required this.name,
    this.sequence = 0,
    this.isPreReserved = false,
    this.isReserved = false,
    this.count = 0,
  });

  final int id;
  final String name;
  final int sequence;
  final bool isPreReserved;
  final bool isReserved;
  final int count;

  /// Odoo's Add Action creates the customer and the reservation only when
  /// moving to a pre-reserved stage (add.action.wizard.make_reservation_activity).
  bool get needsClientData => isPreReserved;

  Stage copyWith({int? count}) => Stage(
    id: id,
    name: name,
    sequence: sequence,
    isPreReserved: isPreReserved,
    isReserved: isReserved,
    count: count ?? this.count,
  );
}

class LeadSummary {
  const LeadSummary({
    required this.id,
    required this.name,
    this.stage,
    this.project,
    this.unitType,
    this.source,
    this.phone,
    this.lastActionDate,
    this.lastFeedback,
    this.isDuplicated = false,
    this.salesperson,
    this.createDate,
  });

  final int id;
  final String name;
  final Choice? stage;
  final String? project;
  final String? unitType;
  final String? source;
  final String? phone;
  final DateTime? lastActionDate;
  final String? lastFeedback;
  final bool isDuplicated;
  final String? salesperson;
  final DateTime? createDate;

  int? get daysSinceAction => lastActionDate == null
      ? null
      : DateTime.now().difference(lastActionDate!).inDays;
}

class LeadDetail {
  const LeadDetail({
    required this.id,
    required this.name,
    this.reference,
    this.stage,
    this.stageIndex = 0,
    this.stageTotal = 1,
    this.salesperson,
    this.team,
    this.phone,
    this.phone2,
    this.phone3,
    this.email,
    this.project,
    this.unitType,
    this.unit,
    this.expectedRevenue,
    this.source,
    this.campaign,
    this.isBroker = false,
    this.brokerCompany,
    this.brokerSalesName,
    this.brokerSalesMobile,
    this.cilDate,
    this.isDuplicated = false,
    this.duplicateOf,
    this.canManageDuplicate = false,
    this.street,
    this.city,
    this.lastFeedback,
    this.lastActionDate,
    this.isOpportunity = true,
    this.partnerId,
    this.totalPayments = 0,
    this.confirmedPayments = 0,
  });

  final int id;
  final String name;
  final String? reference;
  final Choice? stage;
  final int stageIndex;
  final int stageTotal;
  final String? salesperson;
  final String? team;
  final String? phone;
  final String? phone2;
  final String? phone3;
  final String? email;
  final String? project;
  final String? unitType;
  final String? unit;
  final double? expectedRevenue;
  final String? source;
  final String? campaign;
  final bool isBroker;
  final String? brokerCompany;
  final String? brokerSalesName;
  final String? brokerSalesMobile;
  final DateTime? cilDate;
  final bool isDuplicated;
  final String? duplicateOf;
  final bool canManageDuplicate;
  final String? street;
  final String? city;
  final String? lastFeedback;
  final DateTime? lastActionDate;
  final bool isOpportunity;
  final int? partnerId;
  final double totalPayments;
  final double confirmedPayments;

  String get address =>
      [street, city].where((p) => p != null && p.isNotEmpty).join(', ');
}

enum TimelineKind { action, stage, reassign, followUp }

class TimelineEntry {
  const TimelineEntry({
    required this.kind,
    required this.title,
    required this.when,
    this.note,
    this.user,
    this.done = true,
  });

  final TimelineKind kind;
  final String title;
  final DateTime when;
  final String? note;
  final String? user;
  final bool done;
}

class QuotationInfo {
  const QuotationInfo({
    required this.id,
    required this.name,
    required this.state,
    this.unit,
    this.amount,
  });

  final int id;
  final String name;
  final String state;
  final String? unit;
  final double? amount;
}

class ReservationInfo {
  const ReservationInfo({
    required this.id,
    required this.name,
    required this.state,
    this.unit,
    this.date,
  });

  final int id;
  final String name;
  final String state;
  final String? unit;
  final DateTime? date;
}

class PaymentInfo {
  const PaymentInfo({
    required this.id,
    required this.name,
    required this.amount,
    required this.state,
    this.date,
  });

  final int id;
  final String name;
  final double amount;
  final String state;
  final DateTime? date;
}

class LeadDeals {
  const LeadDeals({
    this.quotations = const [],
    this.reservations = const [],
    this.payments = const [],
    this.totalPayments = 0,
    this.confirmedPayments = 0,
  });

  final List<QuotationInfo> quotations;
  final List<ReservationInfo> reservations;
  final List<PaymentInfo> payments;
  final double totalPayments;
  final double confirmedPayments;

  int get count => quotations.length + reservations.length;
}

class StageComment {
  const StageComment(this.id, this.name, this.stageId);

  final int id;
  final String name;
  final int? stageId;
}

/// Everything the Add action form needs, read from Odoo's add.action.wizard.
class AddActionOptions {
  const AddActionOptions({
    required this.currentStage,
    required this.allowedStages,
    required this.comments,
    required this.activityTypes,
    this.lockedStage,
    this.quotations = const [],
    this.banks = const [],
    this.nationalities = const [],
    this.paymentMethods = const [],
    this.hasPartner = false,
    this.clientName,
    this.clientMobile,
    this.clientEmail,
  });

  /// Reservation payment types offered by Odoo (cash, cheque, bank transfer...).
  final List<SelectionOption> paymentMethods;

  final Stage currentStage;
  final List<Stage> allowedStages;
  final List<StageComment> comments;
  final List<Choice> activityTypes;

  /// Set when the current stage forces its next stage (default next stage in Odoo).
  final Stage? lockedStage;
  final List<Choice> quotations;
  final List<Choice> banks;
  final List<Choice> nationalities;
  final bool hasPartner;
  final String? clientName;
  final String? clientMobile;
  final String? clientEmail;

  List<StageComment> commentsFor(int? stageId) =>
      comments.where((c) => c.stageId == null || c.stageId == stageId).toList();
}

class ClientData {
  ClientData({
    this.name = '',
    this.mobile = '',
    this.email = '',
    this.job = '',
    this.street = '',
    this.city = '',
    this.idNumber = '',
    this.emergencyPhone = '',
    this.customerType = 'local',
    this.gender = 'male',
    this.nationalityId,
    this.contractWithOther = false,
  });

  String name;
  String mobile;
  String email;
  String job;
  String street;
  String city;
  String idNumber;
  String emergencyPhone;
  String customerType;
  String gender;
  int? nationalityId;
  bool contractWithOther;
}

class ReservationPayment {
  ReservationPayment({
    this.amount = 0,
    DateTime? date,
    this.method = 'cash',
    this.bankId,
    this.chequeNumber = '',
    this.quotationId,
  }) : date = date ?? DateTime.now();

  double amount;
  DateTime date;
  String method;
  int? bankId;
  String chequeNumber;
  int? quotationId;
}

class AddActionInput {
  AddActionInput({
    required this.leadId,
    required this.activityTypeId,
    required this.stageId,
    required this.dueDate,
    this.commentId,
    this.note = '',
    this.done = false,
    this.client,
    this.payment,
  });

  final int leadId;
  final int activityTypeId;
  final int stageId;
  final DateTime dueDate;
  final int? commentId;
  final String note;

  /// true: log the action as done; false: schedule it for [dueDate].
  final bool done;
  final ClientData? client;
  final ReservationPayment? payment;
}

class ReassignOptions {
  const ReassignOptions({
    required this.teams,
    required this.reasons,
    this.defaultTeam,
    this.isTeamLeader = false,
  });

  final List<Choice> teams;
  final List<Choice> reasons;
  final Choice? defaultTeam;
  final bool isTeamLeader;
}

class NewLeadInput {
  NewLeadInput({
    required this.name,
    required this.mobile,
    this.phone2 = '',
    this.phone3 = '',
    this.email = '',
    this.job = '',
    this.projectId,
    this.unitTypeId,
    this.sourceId,
    this.teamId,
    this.isBroker = false,
    this.brokerCompanyId,
    this.cilDate,
    this.brokerSalesName = '',
    this.brokerSalesMobile = '',
  });

  final String name;
  final String mobile;
  final String phone2;
  final String phone3;
  final String email;
  final String job;
  final int? projectId;
  final int? unitTypeId;
  final int? sourceId;
  final int? teamId;
  final bool isBroker;
  final int? brokerCompanyId;
  final DateTime? cilDate;
  final String brokerSalesName;
  final String brokerSalesMobile;
}

class NewLeadOptions {
  const NewLeadOptions({
    this.projects = const [],
    this.unitTypes = const [],
    this.sources = const [],
    this.teams = const [],
    this.brokers = const [],
  });

  final List<Choice> projects;
  final List<Choice> unitTypes;
  final List<Choice> sources;
  final List<Choice> teams;
  final List<Choice> brokers;
}

class DuplicateMatch {
  const DuplicateMatch({
    required this.leadId,
    required this.name,
    this.salesperson,
    this.team,
    this.stage,
  });

  final int leadId;
  final String name;
  final String? salesperson;
  final String? team;
  final String? stage;
}

enum UnitStatus {
  free,
  pending,
  preReserved,
  reserved,
  contracted,
  sold,
  hold,
  freeze,
  other,
}

UnitStatus unitStatusFrom(String? value) {
  switch (value) {
    case 'free':
      return UnitStatus.free;
    case 'pending':
      return UnitStatus.pending;
    case 'pre_reserved':
      return UnitStatus.preReserved;
    case 'reserved':
      return UnitStatus.reserved;
    case 'contracted':
      return UnitStatus.contracted;
    case 'sold':
      return UnitStatus.sold;
    case 'hold':
      return UnitStatus.hold;
    case 'freeze':
    case 'blocked':
      return UnitStatus.freeze;
    default:
      return UnitStatus.other;
  }
}

class Unit {
  const Unit({
    required this.id,
    required this.code,
    required this.status,
    this.area,
    this.price,
    this.meterPrice,
    this.floor,
    this.floorSequence = 0,
    this.building,
    this.buildingId,
    this.project,
    this.projectId,
    this.type,
  });

  final int id;
  final String code;
  final UnitStatus status;
  final double? area;
  final double? price;
  final double? meterPrice;
  final String? floor;

  /// Order of the floor in the building: higher = upper floor.
  final int floorSequence;
  final String? building;
  final int? buildingId;
  final String? project;
  final int? projectId;
  final String? type;
}

/// One extra payment of a plan, N months after the first installment date.
class YearlyBatch {
  const YearlyBatch({
    required this.months,
    required this.value,
    this.isPercent = true,
  });

  final int months;
  final double value;
  final bool isPercent;
}

/// An Odoo installment.template (payment plan) with the rules used by the
/// quotation to build its installments (sales.quotation.compute_installments).
class PaymentPlan {
  const PaymentPlan({
    required this.id,
    required this.name,
    this.downPaymentPercent = 0,
    this.downPaymentAmount,
    this.months = 0,
    this.everyMonths = 3,
    this.firstInstallmentAfter = 0,
    this.yearlyBatches = const [],
    this.maintenanceValue = 0,
    this.maintenanceIsPercent = true,
    this.projectId,
  });

  final int id;
  final String name;
  final double downPaymentPercent;

  /// Fixed down payment, when the plan's down payment type is amount.
  final double? downPaymentAmount;
  final int months;
  final int everyMonths;
  final int firstInstallmentAfter;
  final List<YearlyBatch> yearlyBatches;
  final double maintenanceValue;
  final bool maintenanceIsPercent;
  final int? projectId;

  /// Installment count of the plan (yearly batches included), as Odoo computes it.
  int get installments => everyMonths <= 0 ? 0 : (months / everyMonths).floor();

  String get frequencyLabel => switch (everyMonths) {
    1 => 'monthly',
    3 => 'quarterly',
    6 => 'semi-annual',
    12 => 'yearly',
    _ => 'every $everyMonths months',
  };
}

enum InstallmentKind { downPayment, yearlyBatch, installment, maintenance }

class InstallmentLine {
  const InstallmentLine({
    required this.kind,
    required this.name,
    required this.amount,
    this.date,
  });

  final InstallmentKind kind;
  final String name;
  final double amount;

  /// null: paid at delivery (maintenance).
  final DateTime? date;
}

class HomeSummary {
  const HomeSummary({
    this.doneThisMonth = 0,
    this.openLeads = 0,
    this.overdue = 0,
    this.today = const [],
  });

  final int doneThisMonth;
  final int openLeads;
  final int overdue;
  final List<AgendaItem> today;
}

class AgendaItem {
  const AgendaItem({
    required this.title,
    required this.when,
    this.subtitle,
    this.leadId,
    this.late = false,
    this.model,
    this.resId,
  });

  final String title;
  final String? subtitle;
  final DateTime when;
  final int? leadId;
  final bool late;
  final String? model;
  final int? resId;
}

class TaskGroup {
  const TaskGroup({required this.name, required this.items, this.icon});

  final String name;
  final String? icon;
  final List<TaskItem> items;
}

class TaskItem {
  const TaskItem({
    required this.kind,
    required this.title,
    this.detail,
    this.waitingDays = 0,
    this.late = false,
    this.model,
    this.resId,
  });

  final String kind;
  final String title;
  final String? detail;
  final int waitingDays;
  final bool late;
  final String? model;
  final int? resId;
}

/// Position of a floor from its name, for a top-to-bottom stack plan:
/// "Roof" > "12th" > "2" > "Ground" > "Basement 1" > "Basement 2".
int floorRank(String? name) {
  final text = (name ?? '').toLowerCase().trim();
  final number = int.tryParse(RegExp(r'\d+').firstMatch(text)?.group(0) ?? '');
  if (text.contains('roof') || text.contains('سطح')) return 1000;
  if (text.contains('basement') ||
      text.contains('بدروم') ||
      RegExp(r'^b\d').hasMatch(text)) {
    return -(number ?? 1);
  }
  if (text.contains('ground') ||
      text.contains('أرضي') ||
      text.contains('ارضي') ||
      text == 'g' ||
      text == 'gf') {
    return 0;
  }
  if (number != null) return number;
  const ordinals = {
    'first': 1,
    'second': 2,
    'third': 3,
    'fourth': 4,
    'fifth': 5,
    'sixth': 6,
    'seventh': 7,
  };
  for (final entry in ordinals.entries) {
    if (text.contains(entry.key)) return entry.value;
  }
  return 0;
}

enum ReportPeriod { month, last30, year }

/// One bar of a report: a label, a count and an optional key (e.g. a unit state).
class ReportBar {
  const ReportBar(this.label, this.value, {this.key});

  final String label;
  final int value;
  final String? key;
}

class ReportData {
  const ReportData({
    this.newLeads = 0,
    this.doneActivities = 0,
    this.reservations = 0,
    this.pipeline = const [],
    this.activitiesByType = const [],
    this.leadsBySource = const [],
    this.leadsBySalesperson = const [],
    this.unitsByStatus = const [],
  });

  final int newLeads;
  final int doneActivities;
  final int reservations;
  final List<ReportBar> pipeline;
  final List<ReportBar> activitiesByType;
  final List<ReportBar> leadsBySource;
  final List<ReportBar> leadsBySalesperson;
  final List<ReportBar> unitsByStatus;
}

/// First day of a report period.
DateTime reportStart(ReportPeriod period, [DateTime? now]) {
  final today = now ?? DateTime.now();
  return switch (period) {
    ReportPeriod.month => DateTime(today.year, today.month),
    ReportPeriod.last30 => DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(const Duration(days: 30)),
    ReportPeriod.year => DateTime(today.year),
  };
}

/// One approval button of a request form: shown when [flag] is true for the
/// user (and the request is in [stage], when set); it opens [action], the
/// role's comment wizard in Odoo.
/// An approval button the user has on a request, read from the Odoo form
/// as the website shows it to him: a role wizard (type action) or a
/// button of the request itself (type object, e.g. SUBMIT).
class ApprovalStep {
  const ApprovalStep({
    required this.label,
    this.action,
    this.method,
    this.confirm,
    this.isTurn = true,
  });

  final String label;

  /// The button marks the user's turn (a state step or an approval flag):
  /// the record waits for him. Other buttons (cancel, reset) are only offered.
  final bool isTurn;

  /// Window action (id or xml id) of the wizard.
  final String? action;

  /// Method of the request called directly.
  final String? method;

  /// Confirmation text of the button, if any.
  final String? confirm;

  bool get isWizard => action != null;
}

enum RequestFamily {
  finance,
  sales,
  frontDesk,
  support,
  hr,
  brokers,
  collections,
  marketing,
}

extension RequestFamilyLabel on RequestFamily {
  String get label => switch (this) {
    RequestFamily.finance => 'Finance',
    RequestFamily.sales => 'Sales',
    RequestFamily.frontDesk => 'Front desk',
    RequestFamily.support => 'Tickets',
    RequestFamily.hr => 'HR',
    RequestFamily.brokers => 'Brokers',
    RequestFamily.collections => 'Collections',
    RequestFamily.marketing => 'Marketing',
  };
}

/// A model whose records wait for approvals: the requests of the
/// payment_requests suite, reservations and quotations. The fields tell the
/// app what to show; the buttons come from the record's Odoo form.
class RequestType {
  const RequestType({
    required this.model,
    required this.label,
    required this.sequenceField,
    this.icon = 'payments',
    this.family = RequestFamily.finance,
    this.stateField = 'status_id',
    this.closedStates = const [
      'draft',
      'payed',
      'reject',
      'cancel',
      'final_approved',
    ],
    this.descriptionField = 'description',
    this.amountField = 'payment_amount',
    this.currencyField = 'currency_id',
    this.ownerField = 'employee_id',
    this.ownerUserPath = 'employee_id.user_id',
    this.ownerLabel = 'Requester',
    this.dateField = 'request_date',
    this.dateLabel = 'Request date',
    this.customerField,
    this.customerLabel = 'Customer',
    this.unitField,
    this.leadField,
    this.detailFields = const [],
    this.canCreate = true,
    this.openDomain,
    this.assigneeField,
    this.turnField,
    this.candidateLimit = 150,
    this.customerCalls = false,
  });

  final String model;
  final String label;

  /// Field shown as the record number.
  final String sequenceField;
  final String icon;
  final RequestFamily family;
  final String stateField;

  /// States in which nobody acts any more (drafts: only their owner).
  final List<String> closedStates;
  final String? descriptionField;
  final String? amountField;
  final String? currencyField;
  final String ownerField;

  /// Path from the record to its owner's user, for "My requests".
  final String ownerUserPath;
  final String ownerLabel;
  final String? dateField;
  final String dateLabel;
  final String? customerField;
  final String customerLabel;
  final String? unitField;
  final String? leadField;

  /// More fields shown on the record page: (field, label).
  final List<(String, String)> detailFields;

  /// Created from the app's "New request" (in Odoo); reservations and
  /// quotations are made from a lead.
  final bool canCreate;

  /// Domain of the records still in progress, for stage-based models
  /// (tickets: stage not closed); otherwise the state is not closed.
  final List<dynamic>? openDomain;

  /// Records assigned to the user (tickets) wait for him even without a
  /// button of his turn.
  final String? assigneeField;

  /// Field the turn buttons test (default: [stateField]), e.g. the stage name.
  final String? turnField;

  /// How many records in progress are checked for the user's buttons.
  final int candidateLimit;

  /// The page shows the customer's numbers and logs the calls made to them
  /// (margins_ticket_calls).
  final bool customerCalls;
}

/// Waiting for the user (his turn), his own records, or all he can see.
enum RequestBox { waiting, mine, all }

class RequestSummary {
  const RequestSummary({
    required this.model,
    required this.id,
    required this.number,
    required this.status,
    required this.statusKey,
    this.description,
    this.amount,
    this.currency,
    this.requester,
    this.date,
    this.waitingSince,
    this.customer,
    this.steps = const [],
    this.assignedToMe = false,
  });

  final String model;
  final int id;
  final String number;
  final String status;
  final String statusKey;
  final String? description;
  final double? amount;
  final String? currency;
  final String? requester;
  final DateTime? date;

  /// Last change of the request (to show how long it waits).
  final DateTime? waitingSince;

  /// Client of a reservation or quotation.
  final String? customer;

  /// Assigned to the user (a ticket): it waits for him.
  final bool assignedToMe;

  /// Approval buttons the user has on this request now.
  final List<ApprovalStep> steps;

  /// The steps that make the record wait for the user.
  List<ApprovalStep> get turnSteps => [
    for (final step in steps)
      if (step.isTurn) step,
  ];

  int get waitingDays => waitingSince == null
      ? 0
      : DateTime.now().difference(waitingSince!).inDays;
}

class RequestDetail {
  const RequestDetail({
    required this.summary,
    this.facts = const [],
    this.history = const [],
    this.leadId,
    this.unitId,
  });

  final RequestSummary summary;

  /// Lead and unit of a reservation or quotation, to open them.
  final int? leadId;
  final int? unitId;

  /// Label / value pairs shown on the request page.
  final List<(String, String)> facts;
  final List<TimelineEntry> history;
}

/// Choices of a role's comment wizard, read from its form in Odoo.
class ApprovalForm {
  const ApprovalForm({
    required this.wizardModel,
    required this.commentField,
    required this.methods,
    this.actionTypes = const [],
    this.sendBackOptions = const [],
    this.commentRequired = false,
    this.commentRequiredFor = const {},
    this.direct = false,
    this.confirm,
    this.needsOdoo = false,
  });

  final String wizardModel;
  final String? commentField;

  /// Button method per action type ('approve', 'reject', ...); key '' when the wizard has no action type.
  final Map<String, String> methods;
  final List<SelectionOption> actionTypes;
  final List<SelectionOption> sendBackOptions;
  final bool commentRequired;

  /// The decisions that need a comment (required="action_type == 'reject'").
  final Set<String> commentRequiredFor;

  bool needsComment(String? action) =>
      commentRequired || commentRequiredFor.contains(action);

  /// A button of the request itself: no wizard, no comment.
  final bool direct;
  final String? confirm;

  /// The wizard asks for more than the app shows (required fields without
  /// defaults): the step is finished on the website.
  final bool needsOdoo;
}

/// Which lead actions the website shows this user on a lead: the buttons of
/// the Odoo views (already limited to his groups) whose conditions hold, and
/// the Action menu entries of his groups.
class LeadAccess {
  const LeadAccess({
    this.addAction = true,
    this.changeStage = true,
    this.followUp = true,
    this.reassign = true,
    this.assignSalesperson = true,
    this.markWon = true,
    this.markLost = true,
    this.approveBroker = true,
    this.acceptDuplicate = true,
    this.skipDuplicate = true,
    this.merge = true,
    this.reservationRequest = true,
    this.paymentActions = true,
  });

  /// Nothing allowed (Odoo could not tell).
  static const none = LeadAccess(
    addAction: false,
    changeStage: false,
    followUp: false,
    reassign: false,
    assignSalesperson: false,
    markWon: false,
    markLost: false,
    approveBroker: false,
    acceptDuplicate: false,
    skipDuplicate: false,
    merge: false,
    reservationRequest: false,
    paymentActions: false,
  );

  final bool addAction;
  final bool changeStage;
  final bool followUp;
  final bool reassign;
  final bool assignSalesperson;
  final bool markWon;
  final bool markLost;
  final bool approveBroker;
  final bool acceptDuplicate;
  final bool skipDuplicate;
  final bool merge;
  final bool reservationRequest;
  final bool paymentActions;
}

/// A project of the ERP investment calculator (investment_calculator module).
class InvestmentProject {
  const InvestmentProject({
    required this.id,
    required this.name,
    this.location,
    this.currency,
    this.unitTypes = const [],
  });

  final int id;
  final String name;
  final String? location;
  final String? currency;
  final List<InvestmentUnitType> unitTypes;
}

class InvestmentUnitType {
  const InvestmentUnitType({
    required this.id,
    required this.label,
    this.count = 0,
    this.minArea = 0,
    this.maxArea = 0,
    this.averagePrice = 0,
    this.grossYield = 0,
  });

  final int id;
  final String label;

  /// Available units of this type.
  final int count;
  final double minArea;
  final double maxArea;
  final double averagePrice;
  final double grossYield;
}

/// The result of the ERP calculator (calculate_investment_potential).
class InvestmentPotential {
  const InvestmentPotential({
    required this.horizon,
    required this.averagePrice,
    required this.grossYield,
    required this.netYield,
    required this.appreciationRate,
    required this.projectedValue,
    required this.cumulativeRent,
    required this.capitalAppreciation,
    required this.totalReturn,
    required this.holdingRoi,
    required this.annualReturn,
    required this.deliveryMonths,
    required this.rentalStartMonths,
    this.currency,
  });

  final int horizon;
  final double averagePrice;
  final double grossYield;
  final double netYield;
  final double appreciationRate;
  final double projectedValue;
  final double cumulativeRent;
  final double capitalAppreciation;
  final double totalReturn;
  final double holdingRoi;
  final double annualReturn;
  final int deliveryMonths;
  final int rentalStartMonths;
  final String? currency;
}

/// A payment plan proposed by the ERP calculator.
class InvestmentPlanPreview {
  const InvestmentPlanPreview({
    required this.price,
    required this.downPayment,
    required this.installmentCount,
    required this.lines,
  });

  final double price;
  final double downPayment;
  final int installmentCount;
  final List<InstallmentLine> lines;
}

class InvestmentRequestInput {
  const InvestmentRequestInput({
    required this.contactName,
    required this.projectId,
    required this.unitTypeId,
    required this.horizon,
    required this.downPaymentPercent,
    required this.durationYears,
    required this.frequencyMonths,
    this.phone = '',
    this.email = '',
  });

  final String contactName;
  final String phone;
  final String email;
  final int projectId;
  final int unitTypeId;
  final int horizon;
  final double downPaymentPercent;
  final int durationYears;
  final int frequencyMonths;
}

/// What the user may open in the app, from his Odoo access rights and menus.
class AppAccess {
  const AppAccess({
    this.leads = true,
    this.createLead = true,
    this.units = true,
    this.requests = true,
  });

  static const all = AppAccess();

  final bool leads;
  final bool createLead;
  final bool units;

  /// At least one model with approvals is open to the user.
  final bool requests;
}

/// A file of Odoo (ir.attachment).
class Attachment {
  const Attachment({
    required this.id,
    required this.name,
    this.mimetype,
    this.size,
    this.source,
  });

  final int id;
  final String name;
  final String? mimetype;
  final int? size;

  /// Where it comes from on the record (a field, a document line).
  final String? source;
}

/// Why the user is notified (margins_app_notifications).
enum NoticeKind {
  /// A lead or a ticket is now his.
  assigned,

  /// A request waits for his approval.
  approval,

  /// An activity was planned for him.
  activity,

  /// A mention, or a message on a document he follows.
  message;

  static NoticeKind of(String? name) =>
      values.asNameMap()[name] ?? NoticeKind.message;
}

/// A message of the user's inbox: a notification of margins_app_notifications,
/// or on a server without it a message of his Odoo inbox (Discuss).
class InboxMessage {
  const InboxMessage({
    this.id,
    this.noticeId,
    this.notice,
    this.title,
    required this.date,
    this.author,
    this.body = '',
    this.subject,
    this.model,
    this.resId,
    this.recordName,
    this.kind = 'comment',
    this.attachments = 0,
  });

  /// The Odoo message (`mail.message`), when there is one.
  final int? id;

  /// The notification (`margins.app.notification`), when there is one.
  final int? noticeId;

  /// Null on a server without margins_app_notifications.
  final NoticeKind? notice;

  /// "New lead assigned to you": the first line of a notification.
  final String? title;
  final DateTime date;
  final String? author;

  /// Tells two messages apart. A notification stays the same one when Odoo
  /// adds a message to it.
  Object get key => noticeId == null ? 'message $id' : 'notice $noticeId';

  /// Its text, without HTML.
  final String body;
  final String? subject;

  /// The record it is about, when there is one.
  final String? model;
  final int? resId;
  final String? recordName;

  /// Odoo's message type: comment, notification, email, user_notification.
  final String kind;
  final int attachments;
}

/// What a look at the inbox finds: how many messages are not read, and the
/// newest of them ([newest] is empty on a server that only counts).
class InboxNews {
  const InboxNews({required this.unread, this.newest = const []});

  final int unread;
  final List<InboxMessage> newest;
}

/// A planned activity of a record (Odoo's "Planned activities").
class RecordActivity {
  const RecordActivity({
    required this.id,
    required this.type,
    required this.deadline,
    this.summary,
    this.note,
    this.user,
    this.icon,
    this.category,
    this.canWrite = false,
  });

  final int id;

  /// Its type's name (Call, Email, To-Do, Meeting...).
  final String type;
  final DateTime deadline;
  final String? summary;

  /// Its note, without HTML.
  final String? note;

  /// The user it is assigned to.
  final String? user;

  /// The type's Font Awesome icon (fa-phone) and category (phonecall,
  /// meeting, upload_file, default).
  final String? icon;
  final String? category;

  /// The user may mark it done (Odoo's can_write).
  final bool canWrite;

  /// Days until its deadline: negative when late, 0 today.
  int daysLeft([DateTime? now]) {
    final today = now ?? DateTime.now();
    return DateTime(
      deadline.year,
      deadline.month,
      deadline.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
  }
}

/// A type of activity the user may schedule on a record.
class ActivityType {
  const ActivityType({
    required this.id,
    required this.name,
    this.summary,
    this.delay = 0,
    this.delayUnit = 'days',
    this.icon,
  });

  final int id;
  final String name;

  /// Its default summary.
  final String? summary;

  /// Its default due date: [delay] [delayUnit] (days, weeks, months) from
  /// today.
  final int delay;
  final String delayUnit;
  final String? icon;

  DateTime dueFrom(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    return switch (delayUnit) {
      'weeks' => day.add(Duration(days: 7 * delay)),
      'months' => DateTime(day.year, day.month + delay, day.day),
      _ => day.add(Duration(days: delay)),
    };
  }
}

/// The planned activities of a record, and whether the user may schedule
/// more (Odoo asks for the right to change the record).
class RecordActivities {
  const RecordActivities(this.items, {this.canSchedule = false});

  final List<RecordActivity> items;
  final bool canSchedule;
}

/// Who follows a record (its messages reach their inbox), whether the user
/// does, and whether he may write to them (Odoo asks for the right to
/// change the record).
class RecordFollowers {
  const RecordFollowers(
    this.people, {
    this.following = false,
    this.canPost = false,
  });

  /// The followers: partner id and name.
  final List<Choice> people;
  final bool following;
  final bool canPost;
}

/// A phone call to the customer of a ticket: found in the phone's call log,
/// or confirmed by the user ([manual]).
class LoggedCall {
  const LoggedCall({
    required this.model,
    required this.recordId,
    required this.number,
    required this.start,
    required this.seconds,
    required this.answered,
    required this.reference,
    this.manual = false,
    this.user,
  });

  final String model;
  final int recordId;
  final String number;
  final DateTime start;

  /// Talk time.
  final int seconds;
  final bool answered;
  final bool manual;

  /// Identifies the call on this phone: Odoo logs it once.
  final String reference;

  /// Who called (calls read from Odoo).
  final String? user;

  Map<String, dynamic> toJson() => {
    'model': model,
    'id': recordId,
    'number': number,
    'start': start.millisecondsSinceEpoch,
    'seconds': seconds,
    'answered': answered,
    'manual': manual,
    'reference': reference,
  };

  static LoggedCall? fromJson(Object? json) {
    if (json is! Map) return null;
    final model = json['model'], id = json['id'], number = json['number'];
    final start = json['start'], seconds = json['seconds'];
    final reference = json['reference'];
    if (model is! String ||
        id is! int ||
        number is! String ||
        start is! int ||
        seconds is! int ||
        reference is! String) {
      return null;
    }
    return LoggedCall(
      model: model,
      recordId: id,
      number: number,
      start: DateTime.fromMillisecondsSinceEpoch(start),
      seconds: seconds,
      answered: json['answered'] == true,
      manual: json['manual'] == true,
      reference: reference,
    );
  }
}

/// Where a customer's number comes from; the names are those Odoo sends
/// (`get_phone_calls`).
enum NumberKind { ticket, lead, phone2, phone3, mobile, phone }

/// The numbers of the customer of a ticket or a lead, and the calls logged
/// on it.
class CustomerCalls {
  const CustomerCalls({
    this.numbers = const [],
    this.calls = const [],
    this.count = 0,
    this.totalSeconds = 0,
  });

  final List<(NumberKind, String)> numbers;

  /// The last calls, newest first.
  final List<LoggedCall> calls;
  final int count;
  final int totalSeconds;
}
