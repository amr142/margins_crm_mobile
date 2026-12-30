import '../core/odoo/form_view.dart';
import '../core/odoo/odoo_client.dart';
import '../core/odoo/view_buttons.dart';
import 'form_values.dart';
import 'models.dart';

enum LeadScope { mine, all }

/// Quick filters of the lead list.
enum LeadFilter { all, followUp, newToday, duplicates }

/// Sort orders of the lead list.
enum LeadSort { recent, oldestContact, newest, name }

/// Days without action after which a lead needs a follow-up.
const followUpAfterDays = 2;

/// Everything the screens need from the CRM. [OdooBackend] talks to Odoo;
/// [DemoBackend] serves sample data so the app can be tried without a server.
abstract class CrmBackend {
  AppUser get user;

  /// Base address of the Odoo web client, to open records the app does not edit itself.
  String? get webUrl;

  bool get isDemo;

  Future<void> logout();

  // home & tasks
  Future<HomeSummary> home();
  Future<List<TaskGroup>> tasks();

  // leads
  Future<List<Stage>> stages({LeadScope scope = LeadScope.mine});
  Future<List<LeadSummary>> leads({
    int? stageId,
    String search = '',
    LeadScope scope = LeadScope.mine,
    LeadFilter filter = LeadFilter.all,
    LeadSort sort = LeadSort.recent,
    int limit = 80,
  });
  Future<LeadDetail> lead(int id);
  Future<List<TimelineEntry>> timeline(int leadId);
  Future<LeadDeals> deals(int leadId);

  // lead actions (the same wizards as the Odoo lead form)
  Future<AddActionOptions> addActionOptions(int leadId);
  Future<void> addAction(AddActionInput input);
  Future<void> changeStage(int leadId, int stageId, {int? commentId});
  Future<List<Choice>> followUpComments();
  Future<void> followUp(int leadId, {int? commentId, String note = ''});
  Future<ReassignOptions> reassignOptions(int leadId);
  Future<List<Choice>> teamMembers(int teamId);
  Future<void> reassign(
    int leadId, {
    required int teamId,
    required int userId,
    int? reasonId,
  });
  Future<List<Choice>> lostReasons();
  Future<void> markLost(int leadId, {int? reasonId, String note = ''});
  Future<void> markWon(int leadId);
  Future<void> acceptDuplicate(int leadId);
  Future<void> skipDuplicate(int leadId);
  Future<void> approveBrokerLead(int leadId);

  /// The lead actions the website shows this user on the lead.
  Future<LeadAccess> leadAccess(int leadId);

  // new lead
  Future<NewLeadOptions> newLeadOptions();
  Future<List<DuplicateMatch>> findDuplicates(String phone);
  Future<int> createLead(NewLeadInput input);

  // requests (payment_requests suite): lists, detail and the role approval wizards
  /// The parts of the app the user's Odoo rights and menus open.
  Future<AppAccess> appAccess();

  /// Whether the user may create records of [model] (New request).
  Future<bool> canCreate(String model);

  Future<List<RequestType>> availableRequestTypes();

  /// Records of the approval models: waiting for the user, his own, or all
  /// he can see (Odoo's record rules), optionally searched (mine / all).
  Future<List<RequestSummary>> requests({
    RequestBox box = RequestBox.waiting,
    String? model,
    String search = '',
  });
  Future<RequestDetail> request(String model, int id);

  /// Requests the user can see whose number or description matches (search).
  Future<List<RequestSummary>> findRequests(String text);
  Future<ApprovalForm> approvalForm(String model, int id, ApprovalStep step);

  /// Runs the step; false when the button opened something to finish in Odoo.
  Future<bool> runApproval(
    String model,
    int id,
    ApprovalForm form, {
    required String actionType,
    String comment = '',
    String? sendBackTo,
  });

  // reports (Odoo grouped counts, so each user sees what his rights allow)
  Future<ReportData> reports({
    ReportPeriod period = ReportPeriod.month,
    LeadScope scope = LeadScope.mine,
  });

  // units
  Future<List<Choice>> projects();

  /// The user's default project in Odoo (Preferences), if any.
  Future<int?> defaultProjectId();
  Future<List<Choice>> buildings({int? projectId});
  Future<List<Unit>> units({int? projectId, int? buildingId});
  Future<Unit> unit(int id);

  /// Units of any project whose code or name matches (search).
  Future<List<Unit>> findUnits(String text);

  /// Unit diagram image (base64) or null.
  Future<String?> unitDiagram(int id);
  Future<List<PaymentPlan>> paymentPlans();

  /// The latest Central Bank discount rate (%) configured in Odoo, if any.
  Future<double?> discountRate();

  /// The ERP investment calculator: its projects and unit types, or null
  /// when the module is not installed or the user may not use it.
  Future<List<InvestmentProject>?> investmentProjects();
  Future<InvestmentPotential> investmentPotential(
    int projectId,
    int unitTypeId,
    int horizon,
  );
  Future<InvestmentPlanPreview> investmentPlan(
    int projectId,
    int unitTypeId,
    int horizon, {
    required double downPaymentPercent,
    required int durationYears,
    required int frequencyMonths,
  });

  /// Saves an investment request in Odoo (it creates a lead); its lead id.
  Future<int?> createInvestmentRequest(InvestmentRequestInput input);

  // forms (the Odoo form view of a model, drawn by the app)

  /// The form view of [model] as Odoo sends it to the user; null when the
  /// app cannot draw it.
  Future<FormLayout?> formLayout(String model, {int? viewId});

  /// Default values of a new record (onchange, like the website).
  Future<Map<String, dynamic>> formDefaults(
    FormLayout layout, {
    Map<String, dynamic> context = const {},
  });

  /// Values Odoo changes when [field] changes (onchange).
  Future<Map<String, dynamic>> formOnchange(
    FormLayout layout,
    FormValues values,
    String field, {
    Map<String, dynamic> context = const {},
  });

  /// The record's values for the form (web_read).
  Future<Map<String, dynamic>> formRead(FormLayout layout, int id);

  /// Creates (id null) or updates the record; its id (web_save).
  Future<int> formSave(
    FormLayout layout,
    FormValues values, {
    Map<String, dynamic> context = const {},
  });

  /// Runs a button of a record (header, smart button, wizard footer) like
  /// the website; the action Odoo returns next (null: nothing to show).
  /// [context] replaces the record's own (a wizard keeps its record).
  Future<Map<String, dynamic>?> runButton(
    String model,
    int id,
    ViewButton button,
    Map<String, Object?> values, {
    Map<String, dynamic>? context,
  });

  /// The records a window action opens (smart buttons): id and name.
  Future<List<Choice>> actionRecords(Map<String, dynamic> action);

  /// Logs an internal note in the record's chatter (only the staff sees
  /// it, nobody is notified), like "Log note" in Odoo.
  Future<void> postNote(String model, int id, String text);

  /// The customer's numbers of a ticket or a lead, and the phone calls logged
  /// on it.
  Future<CustomerCalls> customerCalls(String model, int id);

  /// Logs phone calls made from the app on a ticket or a lead, with their time
  /// and duration. A call sent again (its reference) is logged once.
  Future<void> logCalls(String model, int id, List<LoggedCall> calls);

  /// The files attached to a record (its chatter): id, file name.
  Future<List<Attachment>> recordAttachments(String model, int id);

  /// The content of an attachment, to view it in the app.
  Future<OdooFile> attachmentFile(int id);

  /// The PDF of a report action.
  Future<List<int>> reportPdf(Map<String, dynamic> action, int id);

  /// Records of [model] for a many2one / many2many field (name_search).
  Future<List<Choice>> nameSearch(
    String model,
    String text, {
    List<dynamic> domain = const [],
  });

  /// Whether the user may change records of [model].
  Future<bool> canWrite(String model);

  // ------------------------------------------------------------- inbox

  /// The user's inbox: the unread notifications (assignments, requests waiting
  /// for his approval, mentions, messages on the documents he follows), or
  /// with [unread] false the ones already read. Newest first.
  Future<List<InboxMessage>> inbox({bool unread = true});

  /// How many are not read, and the newest of them. One light call: the app
  /// asks every minute.
  Future<InboxNews> inboxNews();

  /// Marks messages of the inbox as read, like Odoo's check mark. The new
  /// unread count, when the server tells it.
  Future<int?> markRead(List<InboxMessage> messages);

  /// Marks every message of the inbox as read.
  Future<void> markAllRead();

  /// The user has the record on the screen: its notifications are read. The
  /// new unread count; null when the server has no margins_app_notifications
  /// (nothing is marked, as in Odoo's own inbox).
  Future<int?> markRecordRead(String model, int id);

  // -------------------------------------------------------- activities

  /// The planned activities of a record, soonest first; null when [model]
  /// has no activities.
  Future<RecordActivities?> activities(String model, int id);

  /// The activity types that can be scheduled on [model].
  Future<List<ActivityType>> activityTypes(String model);

  /// Schedules an activity on a record (its assignee is notified by Odoo).
  /// [userId] null: the current user.
  Future<void> scheduleActivity(
    String model,
    int id, {
    required int typeId,
    required DateTime deadline,
    String summary = '',
    String note = '',
    int? userId,
  });

  /// Marks an activity done, with an optional feedback logged on the
  /// record, like "Mark Done" in Odoo.
  Future<void> markActivityDone(int activityId, {String feedback = ''});

  // --------------------------------------------------- followers, messages

  /// The followers of a record; null when [model] has none (no chatter).
  Future<RecordFollowers?> followers(String model, int id);

  /// Follows a record ([on]) or stops following it: its messages reach the
  /// user's inbox, like "Follow" in Odoo.
  Future<void> follow(String model, int id, {required bool on});

  /// Sends a message on a record, like "Send message" in Odoo: its followers
  /// are notified, and the partners of [notify] too (a mention).
  Future<void> sendMessage(
    String model,
    int id,
    String text, {
    List<int> notify = const [],
  });
}
