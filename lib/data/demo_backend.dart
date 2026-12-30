import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:pdf/widgets.dart' as pw;

import '../core/odoo/form_view.dart';
import '../core/odoo/odoo_client.dart';
import '../core/phone/phone_call_log.dart';
import '../core/odoo/view_buttons.dart';
import '../l10n/l10n.dart';
import 'crm_backend.dart';
import 'demo_files.dart';
import 'form_values.dart';
import 'models.dart';
import 'request_types.dart';

/// Sample data, kept in memory, to try the app without an Odoo server.
/// Actions really change the data (stage moves, timeline entries...) until
/// the app is closed.
class DemoBackend implements CrmBackend {
  DemoBackend() {
    _seed();
  }

  @override
  final AppUser user = const AppUser(
    id: 1,
    name: 'Ahmed Mostafa',
    login: 'demo',
    companyName: 'Margins',
  );

  @override
  String? get webUrl => null;

  @override
  bool get isDemo => true;

  final _stages = <Stage>[
    const Stage(id: 1, name: 'New', sequence: 1),
    const Stage(id: 2, name: 'Contacted', sequence: 2),
    const Stage(id: 3, name: 'Meeting', sequence: 3),
    const Stage(id: 4, name: 'Negotiation', sequence: 4),
    const Stage(id: 5, name: 'Pre-Reserved', sequence: 5, isPreReserved: true),
    const Stage(id: 6, name: 'Reserved', sequence: 6, isReserved: true),
    const Stage(id: 7, name: 'Not Interested', sequence: 7),
  ];

  final _leads = <int, LeadDetail>{};
  final _created = <int, DateTime>{};
  final _timeline = <int, List<TimelineEntry>>{};
  final _units = <Unit>[];

  Future<T> _later<T>(T value) =>
      Future.delayed(const Duration(milliseconds: 250), () => value);

  Stage _stage(int id) => _stages.firstWhere((s) => s.id == id);

  void _seed() {
    final now = DateTime.now();
    LeadDetail make(
      int id,
      String name,
      int stageId,
      String project,
      String type,
      String source,
      int daysAgo, {
      bool duplicate = false,
      String? feedback,
    }) {
      final stage = _stage(stageId);
      return LeadDetail(
        id: id,
        name: name,
        reference: 'L-0${4800 + id}',
        stage: Choice(stage.id, stage.name),
        stageIndex: _stages.indexOf(stage),
        stageTotal: _stages.length,
        salesperson: user.name,
        team: 'Team A',
        phone: '+20 10 ${1000 + id * 37} ${2000 + id * 91}',
        phone2: id == 1 ? '+20 12 4410 7781' : null,
        project: project,
        unitType: type,
        source: source,
        campaign: source == 'Facebook' ? 'November offices campaign' : null,
        isDuplicated: duplicate,
        duplicateOf: duplicate ? 'L-03977 · Karim F. · Team B' : null,
        canManageDuplicate: true,
        street: id == 1 ? 'El-Tagamoa El-Khames' : null,
        city: id == 1 ? 'New Cairo' : null,
        lastFeedback: feedback,
        lastActionDate: now.subtract(Duration(days: daysAgo)),
        totalPayments: id == 5 ? 100000 : 0,
      );
    }

    for (final lead in [
      make(
        1,
        'Omar Hassan',
        2,
        'Zia Business Complex',
        'Office',
        'Facebook',
        3,
        duplicate: true,
        feedback: 'No answer',
      ),
      make(
        2,
        'Nour Adel',
        3,
        'Zia Business Complex',
        'Retail',
        'Broker',
        0,
        feedback: 'Site visit booked',
      ),
      make(
        3,
        'Sara Mahmoud',
        4,
        'Zia Business Complex',
        'Clinic',
        'Walk-in',
        1,
        feedback: 'Asked for a discount',
      ),
      make(4, 'Karim Fathy', 1, 'Zia Business Complex', 'Office', 'Website', 0),
      make(
        5,
        'Mona Samir',
        6,
        'Zia Business Complex',
        'Office',
        'Referral',
        2,
        feedback: 'Down payment received',
      ),
      make(
        6,
        'Youssef Kamal',
        2,
        'Zia Business Complex',
        'Retail',
        'Facebook',
        5,
        feedback: 'Call back later',
      ),
    ]) {
      _leads[lead.id] = lead;
      // Karim came in today, the others over the past weeks
      _created[lead.id] = lead.id == 4
          ? now
          : now.subtract(Duration(days: 3 + lead.id * 4));
    }
    _timeline[1] = [
      TimelineEntry(
        kind: TimelineKind.action,
        title: 'Call · No answer',
        when: now.subtract(const Duration(days: 3)),
        note: 'Rang twice, sent the WhatsApp brochure.',
        user: user.name,
      ),
      TimelineEntry(
        kind: TimelineKind.followUp,
        title: 'Follow-up by Marwa E.',
        when: now.subtract(const Duration(days: 4)),
        note: 'Push for a site visit this week.',
      ),
      TimelineEntry(
        kind: TimelineKind.stage,
        title: 'Stage: New → Contacted',
        when: now.subtract(const Duration(days: 5)),
        note: 'Interested',
        user: user.name,
      ),
      TimelineEntry(
        kind: TimelineKind.action,
        title: 'Call · Interested',
        when: now.subtract(const Duration(days: 5)),
        note: 'Wants offices near the main gate, 8-year plan.',
        user: user.name,
      ),
      TimelineEntry(
        kind: TimelineKind.reassign,
        title: 'Re-assigned to ${user.name}',
        when: now.subtract(const Duration(days: 6)),
        note: 'From Team B',
      ),
    ];

    // (project id, project, building id, building, floors top to bottom, unit type, price per m2)
    final buildings = [
      (
        1,
        'Zia Business Complex',
        1,
        'Zia BC',
        ['4th floor', '3rd floor', '2nd floor', '1st floor'],
        'Office',
        52000.0,
      ),
      (
        1,
        'Zia Business Complex',
        2,
        'Zia Tower',
        ['3rd floor', '2nd floor', '1st floor', 'Ground floor'],
        'Clinic',
        58000.0,
      ),
      (
        2,
        'Margins Residence',
        3,
        'Building A',
        ['3rd floor', '2nd floor', '1st floor', 'Ground floor'],
        'Apartment',
        38000.0,
      ),
    ];
    const states = [
      ['free', 'free', 'pending', 'free', 'sold'],
      ['reserved', 'free', 'sold', 'sold', 'free'],
      ['sold', 'free', 'reserved', 'pending', 'sold'],
      ['sold', 'sold', 'reserved', 'sold', 'free'],
    ];
    const areas = [74.0, 92.0, 110.0, 88.0, 65.0];
    var id = 100;
    for (final (
          projectId,
          project,
          buildingId,
          building,
          floors,
          type,
          meterPrice,
        )
        in buildings) {
      final prefix = building == 'Zia BC'
          ? 'C'
          : (building == 'Zia Tower' ? 'T' : 'A');
      for (final (floorIndex, floor) in floors.indexed) {
        final rank = floorRank(floor);
        for (var i = 0; i < 5; i++) {
          final area = projectId == 2 ? areas[i] + 60 : areas[i];
          _units.add(
            Unit(
              id: ++id,
              code: '$prefix${rank}0${i + 1}${i.isOdd ? 'B' : 'A'}',
              status: unitStatusFrom(
                states[(floorIndex + buildingId - 1) % 4][i],
              ),
              area: area,
              meterPrice: meterPrice,
              price: area * meterPrice,
              floor: floor,
              floorSequence: rank,
              building: building,
              buildingId: buildingId,
              project: project,
              projectId: projectId,
              type: type,
            ),
          );
        }
      }
    }
  }

  @override
  Future<void> logout() async {}

  // ------------------------------------------------------------------ home & tasks

  @override
  Future<HomeSummary> home() {
    final today = DateTime.now();
    DateTime at(int hour, int minute) =>
        DateTime(today.year, today.month, today.day, hour, minute);
    return _later(
      HomeSummary(
        doneThisMonth: 37,
        openLeads: _leads.length,
        overdue: 1,
        today: [
          AgendaItem(
            title: 'Call · Omar Hassan',
            subtitle: 'Follow up on the office offer',
            when: at(10, 30),
            late: true,
            leadId: 1,
          ),
          AgendaItem(
            title: 'Site visit · Nour Adel',
            subtitle: 'Zia Business Complex · showroom',
            when: at(12, 0),
            leadId: 2,
          ),
          AgendaItem(
            title: 'Meeting · Sara Mahmoud',
            subtitle: 'Payment plan discussion',
            when: at(15, 0),
            leadId: 3,
          ),
        ],
      ),
    );
  }

  @override
  Future<List<TaskGroup>> tasks() => _later(const [
    TaskGroup(
      name: 'Quotations: 1st Approval',
      items: [
        TaskItem(
          kind: 'Quotation · 1st approval',
          title: 'SQ-2291 · Omar Hassan',
          detail: 'C202B · EGP 4.78M · 8 years',
          waitingDays: 3,
          late: true,
        ),
      ],
    ),
    TaskGroup(
      name: 'Reservations: Finance 1st Approval',
      items: [
        TaskItem(
          kind: 'Reservation · Finance 1st',
          title: 'RES-1187 · Mona Samir',
          detail: 'C305A · down payment received',
          waitingDays: 1,
        ),
      ],
    ),
    TaskGroup(
      name: 'Cancel Reservation Requests: Sales Director Approval',
      items: [
        TaskItem(
          kind: 'Cancel reservation request',
          title: 'RES-1102 · Hany Lotfy',
          detail: 'Client changed his mind',
          waitingDays: 4,
          late: true,
        ),
      ],
    ),
  ]);

  // ------------------------------------------------------------------ leads

  @override
  Future<List<Stage>> stages({LeadScope scope = LeadScope.mine}) {
    return _later([
      for (final stage in _stages)
        stage.copyWith(
          count: _leads.values.where((l) => l.stage?.id == stage.id).length,
        ),
    ]);
  }

  @override
  Future<List<LeadSummary>> leads({
    int? stageId,
    String search = '',
    LeadScope scope = LeadScope.mine,
    LeadFilter filter = LeadFilter.all,
    LeadSort sort = LeadSort.recent,
    int limit = 80,
  }) {
    final text = search.trim().toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    bool keep(LeadDetail l) => switch (filter) {
      LeadFilter.all => true,
      LeadFilter.followUp =>
        l.lastActionDate == null ||
            now.difference(l.lastActionDate!).inDays >= followUpAfterDays,
      LeadFilter.newToday => !(_created[l.id] ?? DateTime(2000)).isBefore(
        today,
      ),
      LeadFilter.duplicates => l.isDuplicated,
    };
    final rows = [
      for (final l in _leads.values)
        if ((stageId == null || l.stage?.id == stageId) &&
            (text.isEmpty ||
                l.name.toLowerCase().contains(text) ||
                (l.phone ?? '').contains(text)) &&
            keep(l))
          LeadSummary(
            id: l.id,
            name: l.name,
            stage: l.stage,
            project: l.project,
            unitType: l.unitType,
            source: l.source,
            phone: l.phone,
            lastActionDate: l.lastActionDate,
            lastFeedback: l.lastFeedback,
            isDuplicated: l.isDuplicated,
            salesperson: l.salesperson,
            createDate: _created[l.id],
          ),
    ];
    final old = DateTime(2000);
    rows.sort(switch (sort) {
      LeadSort.recent => (a, b) => (b.lastActionDate ?? old).compareTo(
        a.lastActionDate ?? old,
      ),
      LeadSort.oldestContact => (a, b) => (a.lastActionDate ?? old).compareTo(
        b.lastActionDate ?? old,
      ),
      LeadSort.newest => (a, b) => (b.createDate ?? old).compareTo(
        a.createDate ?? old,
      ),
      LeadSort.name => (a, b) => a.name.toLowerCase().compareTo(
        b.name.toLowerCase(),
      ),
    });
    return _later(rows);
  }

  @override
  Future<LeadDetail> lead(int id) => _later(_leads[id]!);

  @override
  Future<List<TimelineEntry>> timeline(int leadId) =>
      _later(List.of(_timeline[leadId] ?? const []));

  @override
  Future<LeadDeals> deals(int leadId) => _later(
    leadId == 1
        ? LeadDeals(
            quotations: const [
              QuotationInfo(
                id: 1,
                name: 'SQ-2291',
                state: 'Waiting Approval',
                unit: 'C202B',
                amount: 4784000,
              ),
              QuotationInfo(
                id: 2,
                name: 'SQ-2240',
                state: 'cancelled',
                unit: 'C305A',
                amount: 3900000,
              ),
            ],
            reservations: [
              ReservationInfo(
                id: 1,
                name: 'RES/2026/0112',
                state: 'OP 1st Approve',
                unit: 'C204B',
                date: DateTime.now().subtract(const Duration(days: 2)),
              ),
            ],
            payments: [
              PaymentInfo(
                id: 1,
                name: 'Cheque 000123',
                amount: 100000,
                state: 'Draft',
                date: DateTime.now().add(const Duration(days: 7)),
              ),
            ],
            totalPayments: 100000,
          )
        : const LeadDeals(),
  );

  // ------------------------------------------------------------------ lead actions

  void _log(int leadId, TimelineEntry entry) =>
      _timeline.putIfAbsent(leadId, () => []).insert(0, entry);

  void _moveStage(int leadId, int stageId, String? note) {
    final lead = _leads[leadId]!;
    final stage = _stage(stageId);
    if (lead.stage?.id != stageId) {
      _log(
        leadId,
        TimelineEntry(
          kind: TimelineKind.stage,
          title: 'Stage: ${lead.stage?.name} → ${stage.name}',
          when: DateTime.now(),
          note: note,
          user: user.name,
        ),
      );
    }
    _leads[leadId] = _copyLead(
      lead,
      stage: Choice(stage.id, stage.name),
      stageIndex: _stages.indexOf(stage),
      lastActionDate: DateTime.now(),
      lastFeedback: note,
    );
  }

  LeadDetail _copyLead(
    LeadDetail l, {
    Choice? stage,
    int? stageIndex,
    DateTime? lastActionDate,
    String? lastFeedback,
    bool? isDuplicated,
    String? salesperson,
  }) => LeadDetail(
    id: l.id,
    name: l.name,
    reference: l.reference,
    stage: stage ?? l.stage,
    stageIndex: stageIndex ?? l.stageIndex,
    stageTotal: l.stageTotal,
    salesperson: salesperson ?? l.salesperson,
    team: l.team,
    phone: l.phone,
    phone2: l.phone2,
    phone3: l.phone3,
    email: l.email,
    project: l.project,
    unitType: l.unitType,
    unit: l.unit,
    source: l.source,
    campaign: l.campaign,
    isBroker: l.isBroker,
    brokerCompany: l.brokerCompany,
    isDuplicated: isDuplicated ?? l.isDuplicated,
    duplicateOf: l.duplicateOf,
    canManageDuplicate: l.canManageDuplicate,
    street: l.street,
    city: l.city,
    lastFeedback: lastFeedback ?? l.lastFeedback,
    lastActionDate: lastActionDate ?? l.lastActionDate,
    totalPayments: l.totalPayments,
  );

  static const _comments = [
    StageComment(1, 'Interested', null),
    StageComment(2, 'Call back later', null),
    StageComment(3, 'No answer', null),
    StageComment(4, 'Not interested', null),
  ];

  @override
  Future<AddActionOptions> addActionOptions(int leadId) {
    final lead = _leads[leadId]!;
    final current = _stage(lead.stage!.id);
    return _later(
      AddActionOptions(
        currentStage: current,
        allowedStages: _stages
            .where((s) => s.sequence >= current.sequence)
            .toList(),
        comments: _comments,
        activityTypes: const [
          Choice(1, 'Call'),
          Choice(2, 'WhatsApp'),
          Choice(3, 'Meeting'),
          Choice(4, 'Site visit'),
        ],
        quotations: leadId == 1 ? const [Choice(1, 'SQ-2291')] : const [],
        banks: const [
          Choice(1, 'CIB'),
          Choice(2, 'National Bank of Egypt'),
          Choice(3, 'Banque Misr'),
        ],
        nationalities: const [
          Choice(1, 'Egyptian'),
          Choice(2, 'Saudi'),
          Choice(3, 'Emirati'),
        ],
        paymentMethods: const [
          SelectionOption('cash', 'Cash'),
          SelectionOption('cheque', 'Cheque'),
          SelectionOption('bank_transfer', 'Bank Transfer'),
          SelectionOption('visa', 'Visa'),
        ],
        clientName: lead.name,
        clientMobile: lead.phone,
      ),
    );
  }

  @override
  Future<void> addAction(AddActionInput input) async {
    final type =
        const {
          1: 'Call',
          2: 'WhatsApp',
          3: 'Meeting',
          4: 'Site visit',
        }[input.activityTypeId] ??
        'Action';
    final comment = _comments
        .where((c) => c.id == input.commentId)
        .map((c) => c.name)
        .firstOrNull;
    _log(
      input.leadId,
      TimelineEntry(
        kind: TimelineKind.action,
        title: comment == null ? type : '$type · $comment',
        when: DateTime.now(),
        note: input.note.isEmpty ? null : input.note,
        user: user.name,
        done: input.done,
      ),
    );
    _moveStage(input.leadId, input.stageId, comment ?? input.note);
    await _later(null);
  }

  @override
  Future<void> changeStage(int leadId, int stageId, {int? commentId}) async {
    _moveStage(
      leadId,
      stageId,
      _comments.where((c) => c.id == commentId).map((c) => c.name).firstOrNull,
    );
    await _later(null);
  }

  @override
  Future<List<Choice>> followUpComments() => _later(const [
    Choice(1, 'Push for a site visit'),
    Choice(2, 'Send the payment plan'),
    Choice(3, 'Call the client today'),
  ]);

  @override
  Future<void> followUp(int leadId, {int? commentId, String note = ''}) async {
    _log(
      leadId,
      TimelineEntry(
        kind: TimelineKind.followUp,
        title: 'Follow-up by ${user.name}',
        when: DateTime.now(),
        note: note,
      ),
    );
    await _later(null);
  }

  @override
  Future<ReassignOptions> reassignOptions(int leadId) => _later(
    const ReassignOptions(
      teams: [Choice(1, 'Team A'), Choice(2, 'Team B')],
      reasons: [
        Choice(1, 'No follow-up for 3 days'),
        Choice(2, 'Workload'),
        Choice(3, 'Client request'),
      ],
      defaultTeam: Choice(1, 'Team A'),
    ),
  );

  @override
  Future<List<Choice>> teamMembers(int teamId) => _later(
    teamId == 1
        ? const [Choice(1, 'Ahmed Mostafa'), Choice(2, 'Mai Salah')]
        : const [Choice(3, 'Karim Farouk'), Choice(4, 'Dina Hosny')],
  );

  @override
  Future<void> reassign(
    int leadId, {
    required int teamId,
    required int userId,
    int? reasonId,
  }) async {
    final name = (await teamMembers(teamId))
        .firstWhere((c) => c.id == userId)
        .name;
    _leads[leadId] = _copyLead(_leads[leadId]!, salesperson: name);
    _log(
      leadId,
      TimelineEntry(
        kind: TimelineKind.reassign,
        title: 'Re-assigned to $name',
        when: DateTime.now(),
        user: user.name,
      ),
    );
  }

  @override
  Future<List<Choice>> lostReasons() => _later(const [
    Choice(1, 'Too expensive'),
    Choice(2, 'Bought elsewhere'),
    Choice(3, 'Not reachable'),
  ]);

  @override
  Future<void> markLost(int leadId, {int? reasonId, String note = ''}) async =>
      changeStage(leadId, 7);

  @override
  Future<void> markWon(int leadId) async => changeStage(leadId, 6);

  @override
  Future<void> acceptDuplicate(int leadId) async {
    _leads[leadId] = _copyLead(_leads[leadId]!, isDuplicated: false);
    await _later(null);
  }

  @override
  Future<void> skipDuplicate(int leadId) => acceptDuplicate(leadId);

  @override
  Future<void> approveBrokerLead(int leadId) => _later(null);

  /// The demo user is a sales manager: no Operation buttons (approve broker
  /// leads, assign salesperson), like on the website for that role.
  @override
  Future<LeadAccess> leadAccess(int leadId) {
    final lead = _leads[leadId];
    return _later(
      LeadAccess(
        markWon: lead?.isOpportunity ?? false,
        approveBroker: false,
        assignSalesperson: false,
      ),
    );
  }

  // ------------------------------------------------------------------ new lead

  @override
  Future<NewLeadOptions> newLeadOptions() => _later(
    const NewLeadOptions(
      projects: [Choice(1, 'Zia Business Complex')],
      unitTypes: [
        Choice(1, 'Office'),
        Choice(2, 'Retail'),
        Choice(3, 'Clinic'),
      ],
      sources: [
        Choice(1, 'Walk-in'),
        Choice(2, 'Facebook'),
        Choice(3, 'Referral'),
        Choice(4, 'Broker'),
      ],
      teams: [Choice(1, 'Team A'), Choice(2, 'Team B')],
      brokers: [Choice(1, 'Nawy'), Choice(2, 'Coldwell Banker')],
    ),
  );

  @override
  Future<List<DuplicateMatch>> findDuplicates(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7) return _later(const []);
    final tail = digits.substring(digits.length - 7);
    return _later([
      for (final lead in _leads.values)
        if ((lead.phone ?? '').replaceAll(RegExp(r'\D'), '').endsWith(tail))
          DuplicateMatch(
            leadId: lead.id,
            name: lead.name,
            salesperson: lead.salesperson,
            team: lead.team,
            stage: lead.stage?.name,
          ),
    ]);
  }

  @override
  Future<int> createLead(NewLeadInput input) async {
    final id =
        (_leads.keys.isEmpty
            ? 0
            : _leads.keys.reduce((a, b) => a > b ? a : b)) +
        1;
    final stage = _stages.first;
    _created[id] = DateTime.now();
    _leads[id] = LeadDetail(
      id: id,
      name: input.name,
      reference: 'L-0${4800 + id}',
      stage: Choice(stage.id, stage.name),
      stageTotal: _stages.length,
      salesperson: user.name,
      phone: input.mobile,
      phone2: input.phone2.isEmpty ? null : input.phone2,
      email: input.email.isEmpty ? null : input.email,
      project: input.projectId == null ? null : 'Zia Business Complex',
      isBroker: input.isBroker,
      lastActionDate: DateTime.now(),
    );
    await _later(null);
    return id;
  }

  // ------------------------------------------------------------------ requests

  late final List<RequestSummary> _requests = () {
    final now = DateTime.now();
    // labels of the Odoo form buttons
    const ceo = ApprovalStep(
      label: 'CEO Action',
      action: 'payment_requests.ceo_payment_comment_wizard_action',
    );
    const head = ApprovalStep(
      label: 'Dep. Head Actions',
      action: 'payment_requests.dep_purchase_comment_wizard_action',
    );
    const cfo = ApprovalStep(
      label: 'CFO Actions',
      action: 'payment_requests.cfo_project_payment_comment_wizard_action',
    );
    return [
      RequestSummary(
        model: 'payment.request',
        id: 1,
        number: 'PR/2026/0418',
        status: 'CFO APPROVE',
        statusKey: 'cfo_approved',
        description: 'Facade cleaning contract, November',
        amount: 185000,
        currency: 'EGP',
        requester: 'Hany Lotfy',
        date: now.subtract(const Duration(days: 6)),
        waitingSince: now.subtract(const Duration(days: 3)),
        steps: [ceo],
      ),
      RequestSummary(
        model: 'purchase.request',
        id: 2,
        number: 'PUR/2026/0233',
        status: 'SUBMIT',
        statusKey: 'submitted',
        description: '12 laptops for the sales team',
        amount: 540000,
        currency: 'EGP',
        requester: 'Mai Salah',
        date: now.subtract(const Duration(days: 1)),
        waitingSince: now.subtract(const Duration(days: 1)),
        steps: [head],
      ),
      RequestSummary(
        model: 'project.request',
        id: 3,
        number: 'PRJ/2026/0091',
        status: 'FINANCE MANAGER APPROVE',
        statusKey: 'fin_manager_approved',
        description: 'Zia Tower lobby finishing, second payment',
        amount: 1250000,
        currency: 'EGP',
        requester: 'Eng. Tarek Nabil',
        date: now.subtract(const Duration(days: 9)),
        waitingSince: now.subtract(const Duration(days: 4)),
        steps: [cfo],
      ),
      RequestSummary(
        model: 'petty.cash.request',
        id: 4,
        number: 'PC/2026/0560',
        status: 'Dep. Head APPROVE',
        statusKey: 'dep',
        description: 'Showroom hospitality',
        amount: 6500,
        currency: 'EGP',
        requester: 'Dina Hosny',
        date: now,
        waitingSince: now,
      ),
      RequestSummary(
        model: 'payment.request',
        id: 5,
        number: 'PR/2026/0402',
        status: 'Dep. Head APPROVE',
        statusKey: 'dep',
        description: 'Broker commission, unit C305A',
        amount: 96000,
        currency: 'EGP',
        requester: user.name,
        date: now.subtract(const Duration(days: 2)),
        waitingSince: now.subtract(const Duration(days: 2)),
      ),
      RequestSummary(
        model: 'hr.leave',
        id: 1,
        number: 'Mai Salah',
        status: 'To Approve',
        statusKey: 'confirm',
        description: 'Annual leave',
        requester: 'Mai Salah',
        date: now.add(const Duration(days: 5)),
        waitingSince: now.subtract(const Duration(hours: 6)),
        steps: const [
          ApprovalStep(label: 'Approve', method: 'action_approve'),
          ApprovalStep(label: 'Refuse', method: 'action_refuse', isTurn: false),
        ],
      ),
      RequestSummary(
        model: 'supply.request',
        id: 1,
        number: 'SUP/2026/0017',
        status: 'Waiting for Approval',
        statusKey: 'submitted',
        description: _supplySummary(_supplyLines[1]!),
        requester: 'Dina Hosny',
        date: now,
        waitingSince: now.subtract(const Duration(hours: 5)),
        steps: _supplySteps('submitted', own: false),
      ),
      RequestSummary(
        model: 'supply.request',
        id: 2,
        number: 'SUP/2026/0014',
        status: 'Waiting for Approval',
        statusKey: 'submitted',
        description: _supplySummary(_supplyLines[2]!),
        requester: user.name,
        date: now.subtract(const Duration(days: 1)),
        waitingSince: now.subtract(const Duration(days: 1)),
        steps: _supplySteps('submitted', own: true),
      ),
      RequestSummary(
        model: 'fo.visit',
        id: 1,
        number: 'VIS/0042',
        status: 'Check In',
        statusKey: 'check_in',
        description: 'Contract signing appointment',
        requester: 'Reception',
        customer: 'Karim Fathy',
        date: now.subtract(const Duration(minutes: 40)),
        waitingSince: now.subtract(const Duration(minutes: 40)),
        steps: const [
          ApprovalStep(label: 'Check Out', method: 'action_check_out'),
          ApprovalStep(
            label: 'Notify Visiting Person',
            method: 'action_notify_visiting_person',
          ),
        ],
      ),
      RequestSummary(
        model: 'helpdesk.ticket',
        id: 1,
        number: 'TKT/01984',
        status: 'In Progress',
        statusKey: 'stage_12',
        description: 'Water leak in the kitchen',
        requester: 'Dina Hosny',
        customer: 'Karim Fathy',
        date: now.subtract(const Duration(days: 3)),
        waitingSince: now.subtract(const Duration(days: 1)),
      ),
      RequestSummary(
        model: 'helpdesk.ticket.internal',
        id: 1,
        number: 'IT/0310',
        status: 'In Progress',
        statusKey: 'stage_2',
        description: 'The printer on the 3rd floor is down',
        requester: 'Dina Hosny',
        date: now.subtract(const Duration(days: 1)),
        waitingSince: now.subtract(const Duration(days: 1)),
        assignedToMe: true,
      ),
      RequestSummary(
        model: 'sales.quotation',
        id: 1,
        number: 'SQ-2291',
        status: 'Waiting Approval',
        statusKey: 'waiting',
        amount: 4784000,
        requester: 'Mai Salah',
        customer: 'Omar Hassan',
        date: now.subtract(const Duration(days: 1)),
        waitingSince: now.subtract(const Duration(days: 1)),
        steps: const [ApprovalStep(label: 'Approve', method: 'action_approve')],
      ),
      RequestSummary(
        model: 'sales.quotation',
        id: 2,
        number: 'SQ-2240',
        status: 'cancelled',
        statusKey: 'cancelled',
        amount: 3900000,
        requester: user.name,
        customer: 'Omar Hassan',
        date: now.subtract(const Duration(days: 20)),
        waitingSince: now.subtract(const Duration(days: 20)),
      ),
      RequestSummary(
        model: 'unit.reservation',
        id: 1,
        number: 'RES/2026/0112',
        status: 'OP 1st Approve',
        statusKey: 'submit',
        amount: 6250000,
        requester: user.name,
        customer: 'Omar Hassan',
        date: now.subtract(const Duration(days: 2)),
        waitingSince: now.subtract(const Duration(days: 2)),
      ),
      RequestSummary(
        model: 'payment.request',
        id: 6,
        number: 'PR/2026/0431',
        status: 'Draft',
        statusKey: 'draft',
        description: 'Brochures for the Zia launch event',
        amount: 42000,
        currency: 'EGP',
        requester: user.name,
        date: now,
        waitingSince: now,
        steps: const [
          ApprovalStep(label: 'SUBMIT', method: 'action_submitted'),
        ],
      ),
    ];
  }();

  final _requestHistory = <String, List<TimelineEntry>>{};

  // -------------------------------------------- supplies (one approval)

  /// The lines of the supplies requests, by request.
  final _supplyLines = <int, List<Map<String, dynamic>>>{
    1: [
      _supplyLine(1, 1, 10, note: 'For the reception'),
      _supplyLine(2, 3, 5),
      _supplyLine(3, 6, 1),
    ],
    2: [_supplyLine(4, 2, 2), _supplyLine(5, 4, 3, note: 'A5, ruled')],
  };
  final _supplyNotes = <int, String>{1: 'We ran out this morning.'};
  final _supplyRejections = <int, String>{};

  static Map<String, dynamic> _supplyLine(
    int id,
    int product,
    int quantity, {
    String? note,
  }) {
    final name = _demoNames['supply.product']![product - 1];
    return {
      'id': id,
      'product_id': {'id': product, 'display_name': name},
      'quantity': quantity,
      'unit': name.substring(name.indexOf('(') + 1, name.length - 1),
      'note': note ?? false,
    };
  }

  /// "2 × Pen, blue; 1 × A4 paper", as the module writes it.
  static String _supplySummary(List<Map<String, dynamic>> lines) => [
    for (final line in lines)
      '${line['quantity']} × '
          '${'${(line['product_id'] as Map)['display_name']}'.split(' (').first}',
  ].join('; ');

  static const _supplyStates = {
    'draft': 'Draft',
    'submitted': 'Waiting for Approval',
    'approved': 'Approved',
    'rejected': 'Rejected',
    'cancelled': 'Cancelled',
  };

  /// The buttons of the form in a state, for its requester or its approver.
  static List<ApprovalStep> _supplySteps(String state, {required bool own}) =>
      switch (state) {
        'draft' when own => const [
          ApprovalStep(label: 'Submit', method: 'action_submit'),
          ApprovalStep(
            label: 'Cancel',
            method: 'action_cancel',
            isTurn: false,
            confirm: 'Cancel this supplies request?',
          ),
        ],
        'submitted' when own => const [
          ApprovalStep(
            label: 'Cancel',
            method: 'action_cancel',
            isTurn: false,
            confirm: 'Cancel this supplies request?',
          ),
        ],
        'submitted' => const [
          ApprovalStep(
            label: 'Approve or Reject',
            action: 'demo.supply_decision_action',
          ),
        ],
        'rejected' || 'cancelled' when own => const [
          ApprovalStep(
            label: 'Reset to Draft',
            method: 'action_reset_to_draft',
            isTurn: false,
          ),
        ],
        _ => const [],
      };

  /// The record as its form reads it.
  Map<String, dynamic> _supplyValues(RequestSummary summary) {
    final own = summary.requester == user.name;
    return {
      'id': summary.id,
      'name': summary.number,
      'state': summary.statusKey,
      'is_requester': own,
      'can_approve': !own && summary.statusKey == 'submitted',
      'user_id': {'id': own ? user.id : 4, 'display_name': summary.requester},
      'department_id': {'id': 1, 'display_name': 'Sales'},
      'request_date': OdooDates.date(summary.date ?? DateTime.now()),
      'approver_id': summary.statusKey == 'draft'
          ? false
          : {
              'id': own ? 3 : user.id,
              'display_name': own ? 'Hany Lotfy' : user.name,
            },
      'rejection_reason': _supplyRejections[summary.id] ?? false,
      'line_ids': _supplyLines[summary.id] ?? const [],
      'note': _supplyNotes[summary.id] ?? false,
    };
  }

  /// Creates or changes a supplies request; what Odoo refuses is refused.
  int _saveSupply(FormValues values) {
    final lines = [
      for (final (i, line)
          in (values.values['line_ids'] as List<FormLine>? ?? const []).indexed)
        if (line.values['product_id'] case final Choice product)
          _supplyLine(
            line.id ?? 100 + i,
            product.id,
            (line.values['quantity'] as num? ?? 0).toInt(),
            note: line.values['note'] as String?,
          ),
    ];
    for (final line in lines) {
      if ((line['quantity'] as int) < 1) {
        final product = (line['product_id'] as Map)['display_name'];
        throw OdooException(
          'The quantity of ${'$product'.split(' (').first} must be 1 or more.',
        );
      }
    }
    final id = values.id ?? _requests.map((r) => r.id).reduce(math.max) + 1;
    final index = _requests.indexWhere(
      (r) => r.model == 'supply.request' && r.id == id,
    );
    _supplyLines[id] = lines;
    if (values.values['note'] case final String note) _supplyNotes[id] = note;
    final now = DateTime.now();
    final summary = RequestSummary(
      model: 'supply.request',
      id: id,
      number: index < 0
          ? 'SUP/2026/${(20 + id).toString().padLeft(4, '0')}'
          : _requests[index].number,
      status: 'Draft',
      statusKey: 'draft',
      description: lines.isEmpty ? null : _supplySummary(lines),
      requester: user.name,
      date: now,
      waitingSince: now,
      steps: _supplySteps('draft', own: true),
    );
    index < 0 ? _requests.add(summary) : _requests[index] = summary;
    return id;
  }

  /// A button of a supplies request or of its approval wizard.
  void _runSupply(int id, String method, String comment) {
    final index = _requests.indexWhere(
      (r) => r.model == 'supply.request' && r.id == id,
    );
    final old = _requests[index];
    if (method == 'action_submit' && (_supplyLines[id] ?? const []).isEmpty) {
      throw OdooException('Add at least one product before you submit.');
    }
    if (method == 'action_reject') {
      if (comment.trim().isEmpty) {
        throw OdooException('Please write why the request is rejected.');
      }
      _supplyRejections[id] = comment.trim();
    }
    final state = switch (method) {
      'action_submit' => 'submitted',
      'action_approve' => 'approved',
      'action_reject' => 'rejected',
      'action_cancel' => 'cancelled',
      _ => 'draft',
    };
    _requests[index] = RequestSummary(
      model: old.model,
      id: old.id,
      number: old.number,
      status: _supplyStates[state]!,
      statusKey: state,
      description: old.description,
      requester: old.requester,
      date: old.date,
      waitingSince: DateTime.now(),
      steps: _supplySteps(state, own: old.requester == user.name),
    );
    _requestHistory
        .putIfAbsent('supply.request/$id', () => [])
        .insert(
          0,
          TimelineEntry(
            kind: TimelineKind.stage,
            title: tr('Status: {from} → {to}', {
              'from': tr(old.status),
              'to': tr(_supplyStates[state]!),
            }),
            when: DateTime.now(),
            user: user.name,
            note: comment.trim().isEmpty ? null : comment.trim(),
          ),
        );
  }

  // ------------------------------------------------------------------ forms
  // Demo form views written like Odoo's: the app draws them the same way.

  static const _demoArchs = {
    // the form of margins_supplies_request
    'supply.request': '''
<form>
  <header>
    <button name="action_submit" type="object" string="Submit" invisible="state != 'draft' or not is_requester"/>
    <button name="demo.supply_decision_action" type="action" string="Approve or Reject" invisible="not can_approve"/>
    <button name="action_cancel" type="object" string="Cancel" invisible="not id or state not in ('draft', 'submitted') or not is_requester" confirm="Cancel this supplies request?"/>
    <button name="action_reset_to_draft" type="object" string="Reset to Draft" invisible="state not in ('rejected', 'cancelled') or not is_requester"/>
    <field name="state" widget="statusbar" statusbar_visible="draft,submitted,approved"/>
  </header>
  <sheet>
    <field name="is_requester" invisible="1"/>
    <field name="can_approve" invisible="1"/>
    <div class="oe_title"><h1><field name="name" readonly="1"/></h1></div>
    <group>
      <group>
        <field name="user_id"/>
        <field name="department_id"/>
        <field name="request_date" readonly="state != 'draft'"/>
      </group>
      <group>
        <field name="approver_id" invisible="not approver_id"/>
        <field name="rejection_reason" invisible="not rejection_reason"/>
      </group>
    </group>
    <notebook>
      <page string="Products">
        <field name="line_ids" readonly="state != 'draft'" required="state == 'draft'">
          <list editable="bottom">
            <field name="product_id"/>
            <field name="quantity"/>
            <field name="note"/>
          </list>
        </field>
      </page>
    </notebook>
    <group>
      <field name="note" readonly="state != 'draft'" placeholder="Anything the approver should know"/>
    </group>
  </sheet>
  <chatter/>
</form>''',
    'request.info.wizard': '''
<form>
  <group>
    <field name="request_id" readonly="1"/>
    <field name="question" required="1"/>
  </group>
  <footer>
    <button name="action_send" type="object" string="Send" class="btn-primary"/>
    <button string="Cancel" special="cancel"/>
  </footer>
</form>''',
    'payment.request': '''
<form>
  <header>
    <button name="action_submitted" type="object" string="SUBMIT" invisible="status_id != 'draft'"/>
    <button name="demo.request_info_action" type="action" string="Request info"/>
    <button name="print_report" type="object" string="Print"/>
    <field name="status_id" widget="statusbar" statusbar_visible="draft,submitted,dep,cfo_approved,approved,payed"/>
  </header>
  <sheet>
    <div class="oe_button_box" name="button_box">
      <button name="action_view_lines" type="object" icon="fa-list">
        <field name="line_count" widget="statinfo" string="Lines"/>
      </button>
    </div>
    <div class="oe_title"><h1><field name="sequence_payment_request" readonly="1"/></h1></div>
    <group>
      <group string="Request">
        <field name="description" required="1"/>
        <field name="employee_id"/>
        <field name="department_id"/>
        <field name="request_date"/>
      </group>
      <group string="Payment">
        <field name="payment_amount" required="1"/>
        <field name="payment_type"/>
        <field name="cheque_number" invisible="payment_type != 'cheque'" required="payment_type == 'cheque'"/>
        <field name="priority_id"/>
      </group>
    </group>
    <notebook>
      <page string="Documents">
        <field name="request_document_ids">
          <list editable="bottom">
            <field name="name" string="Document"/>
            <field name="issue_date" string="Date"/>
            <field name="doc_attachment_id" widget="many2many_binary"/>
            <button name="preview_attachment" type="object" icon="fa-eye"/>
          </list>
        </field>
      </page>
      <page string="Lines">
        <field name="line_ids">
          <list editable="bottom">
            <field name="name"/>
            <field name="amount"/>
          </list>
        </field>
      </page>
      <page string="Internal Memo">
        <group>
          <field name="memo_header"/>
          <field name="description1"/>
        </group>
      </page>
    </notebook>
  </sheet>
  <chatter/>
</form>''',
    'hr.leave': '''
<form>
  <sheet>
    <group>
      <field name="employee_id"/>
      <field name="holiday_status_id" required="1"/>
      <field name="date_from" required="1"/>
      <field name="date_to" required="1"/>
      <field name="number_of_days" readonly="1"/>
      <field name="name" placeholder="Reason"/>
    </group>
  </sheet>
</form>''',
  };

  static const _demoFields = <String, Map<String, Map<String, dynamic>>>{
    'supply.request': {
      'name': {'type': 'char', 'string': 'Number', 'readonly': true},
      'state': {
        'type': 'selection',
        'string': 'Status',
        'readonly': true,
        'required': true,
        'selection': [
          ['draft', 'Draft'],
          ['submitted', 'Waiting for Approval'],
          ['approved', 'Approved'],
          ['rejected', 'Rejected'],
          ['cancelled', 'Cancelled'],
        ],
      },
      'is_requester': {'type': 'boolean', 'readonly': true},
      'can_approve': {'type': 'boolean', 'readonly': true},
      'user_id': {
        'type': 'many2one',
        'string': 'Requester',
        'relation': 'res.users',
        'readonly': true,
        'required': true,
      },
      'department_id': {
        'type': 'many2one',
        'string': 'Department',
        'relation': 'hr.department',
        'readonly': true,
      },
      'request_date': {
        'type': 'date',
        'string': 'Request Date',
        'required': true,
      },
      'approver_id': {
        'type': 'many2one',
        'string': 'Approver',
        'relation': 'res.users',
        'readonly': true,
      },
      'rejection_reason': {
        'type': 'text',
        'string': 'Rejection Reason',
        'readonly': true,
      },
      'line_ids': {
        'type': 'one2many',
        'string': 'Products',
        'relation': 'supply.request.line',
      },
      'note': {'type': 'text', 'string': 'Note'},
    },
    'supply.request.line': {
      'product_id': {
        'type': 'many2one',
        'string': 'Product',
        'relation': 'supply.product',
        'required': true,
      },
      'quantity': {'type': 'integer', 'string': 'Quantity', 'required': true},
      'unit': {'type': 'char', 'string': 'Unit', 'readonly': true},
      'note': {'type': 'char', 'string': 'Note'},
    },
    'payment.request': {
      'sequence_payment_request': {'type': 'char', 'string': 'Number'},
      'status_id': {
        'type': 'selection',
        'string': 'Status',
        'selection': [
          ['draft', 'Draft'],
          ['submitted', 'SUBMIT'],
          ['dep', 'Dep. Head APPROVE'],
          ['cfo_approved', 'CFO APPROVE'],
          ['approved', 'APPROVED'],
          ['payed', 'Paid'],
        ],
      },
      'request_document_ids': {
        'type': 'one2many',
        'string': 'Documents',
        'relation': 'payment.request.documents',
      },
      'memo_header': {'type': 'char', 'string': 'Memo subject'},
      'description1': {'type': 'html', 'string': 'Memo'},
      'description': {'type': 'char', 'string': 'Description'},
      'employee_id': {
        'type': 'many2one',
        'string': 'Employee',
        'relation': 'hr.employee',
      },
      'department_id': {
        'type': 'many2one',
        'string': 'Department',
        'relation': 'hr.department',
      },
      'request_date': {'type': 'date', 'string': 'Request date'},
      'payment_amount': {'type': 'monetary', 'string': 'Amount'},
      'payment_type': {
        'type': 'selection',
        'string': 'Payment type',
        'selection': [
          ['cash', 'Cash'],
          ['cheque', 'Cheque'],
          ['transfer', 'Bank transfer'],
        ],
      },
      'cheque_number': {'type': 'char', 'string': 'Cheque number'},
      'priority_id': {
        'type': 'selection',
        'string': 'Priority',
        'selection': [
          ['normal', 'Normal'],
          ['urgent', 'Urgent'],
        ],
      },
      'line_ids': {
        'type': 'one2many',
        'string': 'Lines',
        'relation': 'payment.request.line',
      },
      'line_count': {'type': 'integer', 'string': 'Lines'},
    },
    'request.info.wizard': {
      'request_id': {
        'type': 'many2one',
        'string': 'Request',
        'relation': 'payment.request',
      },
      'question': {'type': 'text', 'string': 'Question'},
    },
    'payment.request.documents': {
      'name': {'type': 'char', 'string': 'Document'},
      'issue_date': {'type': 'date', 'string': 'Date'},
      'doc_attachment_id': {
        'type': 'many2many',
        'string': 'Attachment',
        'relation': 'ir.attachment',
      },
    },
    'payment.request.line': {
      'name': {'type': 'char', 'string': 'Description'},
      'amount': {'type': 'float', 'string': 'Amount'},
    },
    'hr.leave': {
      'employee_id': {
        'type': 'many2one',
        'string': 'Employee',
        'relation': 'hr.employee',
      },
      'holiday_status_id': {
        'type': 'many2one',
        'string': 'Time off type',
        'relation': 'hr.leave.type',
      },
      'date_from': {'type': 'date', 'string': 'From'},
      'date_to': {'type': 'date', 'string': 'To'},
      'number_of_days': {'type': 'float', 'string': 'Days'},
      'name': {'type': 'char', 'string': 'Description'},
    },
  };

  static const _demoNames = {
    'supply.product': [
      'Pen, blue (Piece)',
      'Pen, black (Box of 12)',
      'A4 paper (Ream)',
      'Notebook (Piece)',
      'Sticky notes (Pack)',
      'Stapler (Piece)',
      'Printer toner, black (Piece)',
    ],
    'hr.employee': ['Ahmed Mostafa', 'Mai Salah', 'Hany Lotfy', 'Dina Hosny'],
    'hr.department': ['Sales', 'Finance', 'Operations', 'Marketing'],
    'hr.leave.type': ['Annual leave', 'Sick leave', 'Unpaid leave'],
    'res.users': ['Ahmed Mostafa', 'Mai Salah', 'Hany Lotfy', 'Dina Hosny'],
    'res.partner': [
      'Ahmed Mostafa',
      'Mona Adel',
      'Hany Lotfy',
      'Mai Salah',
      'Dina Hosny',
    ],
  };

  final _formRecords = <String, Map<String, dynamic>>{};

  @override
  Future<FormLayout?> formLayout(String model, {int? viewId}) async {
    final arch = _demoArchs[model];
    if (arch == null) return null;
    return parseFormLayout(
      model,
      arch,
      _demoFields[model]!,
      subFields: {
        for (final e in _demoFields.entries)
          if (e.key != model) e.key: e.value,
      },
    );
  }

  @override
  Future<Map<String, dynamic>> formDefaults(
    FormLayout layout, {
    Map<String, dynamic> context = const {},
  }) => _later({
    if (layout.model == 'supply.request') ...{
      'state': 'draft',
      'is_requester': true,
      'user_id': {'id': user.id, 'display_name': user.name},
      'department_id': {'id': 1, 'display_name': 'Sales'},
    },
    if (layout.model == 'supply.request.line') 'quantity': 1,
    if (layout.model == 'request.info.wizard')
      'request_id': {'id': context['active_id'], 'display_name': 'PR'},
    if (layout.fields.containsKey('employee_id'))
      'employee_id': {'id': 1, 'display_name': user.name},
    if (layout.fields.containsKey('request_date'))
      'request_date': OdooDates.date(DateTime.now()),
    if (layout.fields.containsKey('status_id')) 'status_id': 'draft',
    if (layout.fields.containsKey('payment_type')) 'payment_type': 'cash',
  });

  @override
  Future<Map<String, dynamic>> formOnchange(
    FormLayout layout,
    FormValues values,
    String field, {
    Map<String, dynamic> context = const {},
  }) {
    // like hr.leave: the days follow the dates
    if (layout.model == 'hr.leave' &&
        (field == 'date_from' || field == 'date_to')) {
      final from = DateTime.tryParse('${values.values['date_from']}');
      final to = DateTime.tryParse('${values.values['date_to']}');
      if (from != null && to != null && !to.isBefore(from)) {
        return _later({'number_of_days': to.difference(from).inDays + 1.0});
      }
    }
    return _later(const {});
  }

  @override
  Future<Map<String, dynamic>> formRead(FormLayout layout, int id) {
    final saved = _formRecords['${layout.model}/$id'];
    if (saved != null) return _later(saved);
    final summary = _requests.firstWhere(
      (r) => r.model == layout.model && r.id == id,
    );
    if (layout.model == 'supply.request') return _later(_supplyValues(summary));
    return _later({
      'id': id,
      if (layout.model == 'payment.request') ...{
        'sequence_payment_request': summary.number,
        'status_id': summary.statusKey,
        'request_document_ids': [
          {
            'id': 1,
            'name': 'Supplier invoice',
            'issue_date': '2026-11-02',
            'doc_attachment_id': [
              {'id': 1, 'display_name': 'Invoice 2291.pdf'},
            ],
          },
          {
            'id': 2,
            'name': 'Site photo',
            'issue_date': '2026-11-03',
            'doc_attachment_id': [
              {'id': 2, 'display_name': 'Facade.png'},
            ],
          },
        ],
        'memo_header': 'Facade cleaning, November',
        'description1': '<p>Approved by the operations committee.</p>',
        'description': summary.description,
        'employee_id': {'id': 3, 'display_name': summary.requester},
        'department_id': {'id': 2, 'display_name': 'Finance'},
        'payment_amount': summary.amount,
        'payment_type': 'cheque',
        'cheque_number': '000731',
        'line_count': 2,
        'priority_id': 'normal',
        'request_date': summary.date == null
            ? false
            : OdooDates.date(summary.date!),
        'line_ids': [
          {'id': 1, 'name': 'Services', 'amount': (summary.amount ?? 0) * 0.8},
          {'id': 2, 'name': 'VAT', 'amount': (summary.amount ?? 0) * 0.2},
        ],
      },
      if (layout.model == 'hr.leave') ...{
        'employee_id': {'id': 2, 'display_name': summary.requester},
        'holiday_status_id': {'id': 1, 'display_name': summary.description},
        'date_from': OdooDates.date(summary.date ?? DateTime.now()),
        'date_to': OdooDates.date(
          (summary.date ?? DateTime.now()).add(const Duration(days: 4)),
        ),
        'number_of_days': 5.0,
        'name': 'Family trip',
      },
    });
  }

  @override
  Future<int> formSave(
    FormLayout layout,
    FormValues values, {
    Map<String, dynamic> context = const {},
  }) async {
    final model = layout.model;
    if (model == 'request.info.wizard') {
      _wizardQuestion = values.values['question'] as String?;
      await _later(null);
      return 1;
    }
    if (model == 'supply.request') {
      await _later(null);
      return _saveSupply(values);
    }
    final server = values.toServer();
    String? name(String field) => (values.values[field] as Choice?)?.name;
    final id = values.id ?? _requests.map((r) => r.id).reduce(math.max) + 1;
    final now = DateTime.now();
    final index = _requests.indexWhere((r) => r.model == model && r.id == id);
    final old = index < 0 ? null : _requests[index];
    final description = model == 'hr.leave'
        ? name('holiday_status_id')
        : server['description'] as String?;
    final summary = RequestSummary(
      model: model,
      id: id,
      number:
          old?.number ??
          (model == 'payment.request'
              ? 'PR/2026/${(500 + id).toString().padLeft(4, '0')}'
              : name('employee_id') ?? user.name),
      status: old?.status ?? (model == 'hr.leave' ? 'To Approve' : 'Draft'),
      statusKey: old?.statusKey ?? (model == 'hr.leave' ? 'confirm' : 'draft'),
      description: description,
      amount: (server['payment_amount'] as num?)?.toDouble() ?? old?.amount,
      currency: model == 'payment.request' ? 'EGP' : null,
      requester: name('employee_id') ?? user.name,
      date: now,
      waitingSince: now,
      steps:
          old?.steps ??
          (model == 'payment.request'
              ? const [
                  ApprovalStep(label: 'SUBMIT', method: 'action_submitted'),
                ]
              : const []),
    );
    if (index < 0) {
      _requests.add(summary);
    } else {
      _requests[index] = summary;
    }
    // what the form shows next time
    _formRecords['$model/$id'] = {
      ...await formRead(layout, id).catchError((_) => <String, dynamic>{}),
      for (final field in values.values.keys)
        field: switch (values.values[field]) {
          Choice c => {'id': c.id, 'display_name': c.name},
          List<FormLine> lines => [
            for (final (i, l) in lines.indexed)
              {'id': l.id ?? 100 + i, ...l.values},
          ],
          final other => other ?? false,
        },
      if (model == 'payment.request')
        'sequence_payment_request': summary.number,
    };
    await _later(null);
    return id;
  }

  @override
  Future<List<Choice>> nameSearch(
    String model,
    String text, {
    List<dynamic> domain = const [],
  }) {
    final query = text.trim().toLowerCase();
    return _later([
      for (final (index, name) in (_demoNames[model] ?? const []).indexed)
        if (query.isEmpty || name.toLowerCase().contains(query))
          Choice(index + 1, name),
    ]);
  }

  @override
  Future<bool> canWrite(String model) => _later(true);

  // ------------------------------------------------------------- inbox

  late final List<(InboxMessage, bool)> _inbox = () {
    final now = DateTime.now();
    return [
      (
        InboxMessage(
          noticeId: 11,
          notice: NoticeKind.assigned,
          title: 'New lead assigned to you',
          date: now.subtract(const Duration(minutes: 4)),
          author: 'Hany Lotfy',
          body: 'Karim Fathy',
          model: 'crm.lead',
          resId: 4,
        ),
        true,
      ),
      (
        InboxMessage(
          noticeId: 12,
          notice: NoticeKind.assigned,
          title: 'Ticket TKT/01984 assigned to you',
          date: now.subtract(const Duration(minutes: 12)),
          author: 'Dina Hosny',
          body: 'Water leak in the kitchen · Karim Fathy',
          model: 'helpdesk.ticket',
          resId: 1,
        ),
        true,
      ),
      (
        InboxMessage(
          noticeId: 13,
          notice: NoticeKind.approval,
          title: 'PUR/2026/0233 waits for your approval',
          date: now.subtract(const Duration(minutes: 18)),
          author: 'Mai Salah',
          body: '12 laptops for the sales team · 540,000 EGP',
          model: 'purchase.request',
          resId: 2,
        ),
        true,
      ),
      (
        InboxMessage(
          id: 901,
          noticeId: 14,
          notice: NoticeKind.message,
          title: 'PR/2026/0418',
          date: now.subtract(const Duration(minutes: 25)),
          author: 'Mona Adel',
          body:
              '@Ahmed Mostafa please check the cheque number before the CFO '
              'approves.',
          model: 'payment.request',
          resId: 1,
        ),
        true,
      ),
      (
        InboxMessage(
          noticeId: 15,
          notice: NoticeKind.activity,
          title: 'Call planned for today',
          date: now.subtract(const Duration(hours: 3)),
          author: 'Mai Salah',
          body: 'Omar Hassan · discuss the offer',
          model: 'crm.lead',
          resId: 1,
        ),
        true,
      ),
      (
        InboxMessage(
          id: 904,
          noticeId: 10,
          notice: NoticeKind.message,
          title: 'Budget 2027',
          date: now.subtract(const Duration(days: 3)),
          author: 'Dina Hosny',
          body: 'The board approved the 2027 budget.',
        ),
        false,
      ),
    ];
  }();

  /// A notification arrives (the server's part, for the tests).
  void receive(InboxMessage message) => _inbox.insert(0, (message, true));

  int get _unread => _inbox.where((m) => m.$2).length;

  void _read(bool Function(InboxMessage message) which) {
    for (var i = 0; i < _inbox.length; i++) {
      if (which(_inbox[i].$1)) _inbox[i] = (_inbox[i].$1, false);
    }
  }

  @override
  Future<List<InboxMessage>> inbox({bool unread = true}) => _later([
    for (final (message, isUnread) in _inbox)
      if (isUnread == unread) message,
  ]);

  @override
  Future<InboxNews> inboxNews() => _later(
    InboxNews(
      unread: _unread,
      newest: [
        for (final (message, isUnread) in _inbox)
          if (isUnread) message,
      ].take(10).toList(),
    ),
  );

  @override
  Future<int?> markRead(List<InboxMessage> messages) async {
    await _later(null);
    final keys = {for (final m in messages) m.key};
    _read((m) => keys.contains(m.key));
    return _unread;
  }

  @override
  Future<void> markAllRead() async {
    await _later(null);
    _read((_) => true);
  }

  @override
  Future<int?> markRecordRead(String model, int id) async {
    await _later(null);
    _read((m) => m.model == model && m.resId == id);
    return _unread;
  }

  // -------------------------------------------------------- activities

  static const _activityTypes = [
    ActivityType(id: 1, name: 'Email', icon: 'fa-envelope'),
    ActivityType(id: 2, name: 'Call', delay: 2, icon: 'fa-phone'),
    ActivityType(id: 3, name: 'Meeting', icon: 'fa-users'),
    ActivityType(id: 4, name: 'To-Do', delay: 5, icon: 'fa-check'),
    ActivityType(
      id: 5,
      name: 'Upload document',
      summary: 'Upload the signed copy',
      icon: 'fa-upload',
    ),
  ];

  late final Map<String, List<RecordActivity>> _activities = () {
    final today = DateTime.now();
    return {
      'payment.request/1': [
        RecordActivity(
          id: 501,
          type: 'Upload document',
          deadline: today.subtract(const Duration(days: 2)),
          summary: 'Signed invoice copy',
          user: user.name,
          icon: 'fa-upload',
          category: 'upload_file',
          canWrite: true,
        ),
        RecordActivity(
          id: 502,
          type: 'Call',
          deadline: today,
          summary: 'Confirm the cheque number with the supplier',
          note: 'Supplier contact: accounts department.',
          user: 'Hany Lotfy',
          icon: 'fa-phone',
          category: 'phonecall',
          canWrite: true,
        ),
      ],
    };
  }();

  @override
  Future<RecordActivities?> activities(String model, int id) => _later(
    RecordActivities(
      List.of(_activities['$model/$id'] ?? const <RecordActivity>[])
        ..sort((a, b) => a.deadline.compareTo(b.deadline)),
      canSchedule: true,
    ),
  );

  @override
  Future<List<ActivityType>> activityTypes(String model) =>
      _later(_activityTypes);

  @override
  Future<void> scheduleActivity(
    String model,
    int id, {
    required int typeId,
    required DateTime deadline,
    String summary = '',
    String note = '',
    int? userId,
  }) async {
    await _later(null);
    final type = _activityTypes.firstWhere((t) => t.id == typeId);
    final users = _demoNames['res.users']!;
    final all = _activities.values.expand((list) => list);
    _activities
        .putIfAbsent('$model/$id', () => [])
        .add(
          RecordActivity(
            id: all.isEmpty ? 600 : all.map((a) => a.id).reduce(math.max) + 1,
            type: type.name,
            deadline: deadline,
            summary: summary.trim().isEmpty ? type.summary : summary.trim(),
            note: note.trim().isEmpty ? null : note.trim(),
            user: userId == null ? user.name : users[userId - 1],
            icon: type.icon,
            canWrite: true,
          ),
        );
  }

  @override
  Future<void> markActivityDone(int activityId, {String feedback = ''}) async {
    await _later(null);
    for (final entry in _activities.entries) {
      final done = entry.value.where((a) => a.id == activityId).firstOrNull;
      if (done == null) continue;
      entry.value.remove(done);
      final key = entry.key;
      _requestHistory
          .putIfAbsent(key, () => [])
          .insert(
            0,
            TimelineEntry(
              kind: TimelineKind.action,
              title: user.name,
              when: DateTime.now(),
              note: [
                tr('{type} done', {'type': done.type}),
                ?done.summary,
                if (feedback.trim().isNotEmpty) feedback.trim(),
              ].join(' · '),
            ),
          );
    }
  }

  // --------------------------------------------------- followers, messages

  /// The demo user's partner.
  static const _me = Choice(1, 'Ahmed Mostafa');

  /// Partners of the demo users, for "notify" (res.partner name search).
  static const _colleagues = [
    _me,
    Choice(2, 'Mona Adel'),
    Choice(3, 'Hany Lotfy'),
    Choice(4, 'Mai Salah'),
    Choice(5, 'Dina Hosny'),
  ];

  final _followers = <String, List<Choice>>{
    'payment.request/1': [_me, const Choice(2, 'Mona Adel')],
  };

  @override
  Future<RecordFollowers?> followers(String model, int id) {
    final people = _followers['$model/$id'] ?? const <Choice>[];
    return _later(
      RecordFollowers(
        List.of(people),
        following: people.any((p) => p.id == _me.id),
        canPost: true,
      ),
    );
  }

  @override
  Future<void> follow(String model, int id, {required bool on}) async {
    await _later(null);
    final people = _followers.putIfAbsent('$model/$id', () => []);
    people.removeWhere((p) => p.id == _me.id);
    if (on) people.add(_me);
  }

  @override
  Future<void> sendMessage(
    String model,
    int id,
    String text, {
    List<int> notify = const [],
  }) async {
    await _later(null);
    final names = [
      for (final c in _colleagues)
        if (notify.contains(c.id)) c.name,
    ];
    _requestHistory
        .putIfAbsent('$model/$id', () => [])
        .insert(
          0,
          TimelineEntry(
            kind: TimelineKind.action,
            title: user.name,
            when: DateTime.now(),
            note: names.isEmpty ? text : '$text → ${names.join(', ')}',
          ),
        );
  }

  String? _wizardQuestion;

  @override
  Future<Map<String, dynamic>?> runButton(
    String model,
    int id,
    ViewButton button,
    Map<String, Object?> values, {
    Map<String, dynamic>? context,
  }) async {
    await _later(null);
    switch (button.name) {
      case 'print_report':
        return {
          'type': 'ir.actions.report',
          'report_name': 'demo.payment_request',
          'name': 'Payment request',
          'context': {
            'active_ids': [id],
          },
        };
      case 'action_view_lines':
        return {
          'type': 'ir.actions.act_window',
          'name': 'Lines',
          'res_model': 'payment.request.line',
          'domain': [
            ['request_id', '=', id],
          ],
          'target': 'current',
        };
      case 'demo.request_info_action':
        return {
          'type': 'ir.actions.act_window',
          'name': 'Request info',
          'res_model': 'request.info.wizard',
          'target': 'new',
          'context': {
            'active_id': id,
            'active_ids': [id],
            'active_model': model,
          },
        };
      case 'action_send':
        final request = context?['active_id'];
        if (request is int) {
          _requestHistory
              .putIfAbsent('payment.request/$request', () => [])
              .insert(
                0,
                TimelineEntry(
                  kind: TimelineKind.action,
                  title: user.name,
                  when: DateTime.now(),
                  note: _wizardQuestion,
                ),
              );
        }
        return {
          'type': 'ir.actions.client',
          'tag': 'display_notification',
          'params': {'message': 'Question sent'},
        };
    }
    // a step of the record (SUBMIT, Approve...): like its approval
    if (button.isObject &&
        _requests.any((r) => r.model == model && r.id == id)) {
      await runApproval(
        model,
        id,
        ApprovalForm(
          wizardModel: '',
          commentField: null,
          direct: true,
          methods: {'': button.name},
        ),
        actionType: '',
      );
    }
    return null;
  }

  /// A tiny photo for the demo attachments (PNG).
  static final _demoPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  Future<void> postNote(String model, int id, String text) async {
    await _later(null);
    _requestHistory
        .putIfAbsent('$model/$id', () => [])
        .insert(
          0,
          TimelineEntry(
            kind: TimelineKind.action,
            title: user.name,
            when: DateTime.now(),
            note: text,
          ),
        );
  }

  late final _calls = <LoggedCall>[
    LoggedCall(
      model: 'helpdesk.ticket',
      recordId: 1,
      number: '01001234567',
      start: DateTime.now().subtract(const Duration(days: 1, hours: 2)),
      seconds: 0,
      answered: false,
      reference: 'demo-1',
      user: 'Dina Hosny',
    ),
  ];

  @override
  Future<CustomerCalls> customerCalls(String model, int id) {
    final calls = [
      for (final call in _calls)
        if (call.model == model && call.recordId == id) call,
    ]..sort((a, b) => b.start.compareTo(a.start));
    final lead = model == 'crm.lead' ? _leads[id] : null;
    return _later(
      CustomerCalls(
        numbers: lead == null
            ? const [
                (NumberKind.ticket, '01001234567'),
                (NumberKind.mobile, '+201112345678'),
              ]
            : [
                for (final (kind, text) in [
                  (NumberKind.lead, lead.phone),
                  (NumberKind.phone2, lead.phone2),
                  (NumberKind.phone3, lead.phone3),
                ])
                  for (final number in dialableNumbers(text)) (kind, number),
              ],
        calls: calls,
        count: calls.length,
        totalSeconds: calls.fold(0, (sum, call) => sum + call.seconds),
      ),
    );
  }

  @override
  Future<void> logCalls(String model, int id, List<LoggedCall> calls) async {
    await _later(null);
    for (final call in calls) {
      if (_calls.any((c) => c.reference == call.reference)) continue;
      _calls.add(
        LoggedCall(
          model: model,
          recordId: id,
          number: call.number,
          start: call.start,
          seconds: call.seconds,
          answered: call.answered,
          manual: call.manual,
          reference: call.reference,
          user: user.name,
        ),
      );
    }
  }

  @override
  Future<List<Attachment>> recordAttachments(String model, int id) => _later(
    model == 'payment.request'
        ? const [
            Attachment(
              id: 3,
              name: 'Signed contract.pdf',
              mimetype: 'application/pdf',
              size: 48211,
            ),
            Attachment(
              id: 4,
              name: 'Budget 2027.xlsx',
              mimetype: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              size: 9214,
            ),
            Attachment(
              id: 5,
              name: 'Board memo.docx',
              mimetype: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              size: 12873,
            ),
          ]
        : const [],
  );

  @override
  Future<OdooFile> attachmentFile(int id) async {
    if (id == 4 || id == 5) {
      await _later(null);
      return id == 4
          ? OdooFile(
              bytes: demoWorkbookFile(),
              contentType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              name: 'Budget 2027.xlsx',
            )
          : OdooFile(
              bytes: demoWordFile(),
              contentType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              name: 'Board memo.docx',
            );
    }
    if (id == 2) {
      await _later(null);
      return OdooFile(
        bytes: _demoPng,
        contentType: 'image/png',
        name: 'Facade.png',
      );
    }
    final document = pw.Document()
      ..addPage(
        pw.Page(build: (_) => pw.Center(child: pw.Text('Demo document #$id'))),
      );
    return OdooFile(
      bytes: await document.save(),
      contentType: 'application/pdf',
      name: id == 1 ? 'Invoice 2291.pdf' : 'Signed contract.pdf',
    );
  }

  @override
  Future<List<Choice>> actionRecords(Map<String, dynamic> action) =>
      _later(const [Choice(1, 'Services'), Choice(2, 'VAT')]);

  @override
  Future<List<int>> reportPdf(Map<String, dynamic> action, int id) async {
    final document = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Center(child: pw.Text('Payment request #$id')),
        ),
      );
    return document.save();
  }

  @override
  Future<AppAccess> appAccess() => _later(AppAccess.all);

  @override
  Future<bool> canCreate(String model) => _later(true);

  @override
  Future<List<RequestType>> availableRequestTypes() => _later(requestTypes);

  @override
  Future<List<RequestSummary>> requests({
    RequestBox box = RequestBox.waiting,
    String? model,
    String search = '',
  }) {
    final query = search.trim().toLowerCase();
    return _later([
      for (final r in _requests)
        if ((model == null || r.model == model) &&
            switch (box) {
              RequestBox.waiting => r.turnSteps.isNotEmpty || r.assignedToMe,
              RequestBox.mine => r.requester == user.name,
              RequestBox.all => true,
            } &&
            (query.isEmpty ||
                '${r.number} ${r.description ?? ''} ${r.customer ?? ''}'
                    .toLowerCase()
                    .contains(query)))
          r,
    ]);
  }

  @override
  Future<List<RequestSummary>> findRequests(String text) {
    final query = text.trim().toLowerCase();
    return _later([
      if (query.isNotEmpty)
        for (final r in _requests)
          if (r.number.toLowerCase().contains(query) ||
              (r.description ?? '').toLowerCase().contains(query))
            r,
    ]);
  }

  @override
  Future<RequestDetail> request(String model, int id) {
    final summary = _requests.firstWhere((r) => r.model == model && r.id == id);
    final now = DateTime.now();
    final type = requestTypeOf(model)!;
    if (type.family != RequestFamily.sales &&
        type.family != RequestFamily.finance) {
      return _later(
        RequestDetail(
          summary: summary,
          facts: [
            (tr(type.ownerLabel), summary.requester ?? '-'),
            if (summary.customer != null) (tr('Customer'), summary.customer!),
            if (model == 'supply.request') ...[
              (tr('Department'), 'Sales'),
              if (summary.statusKey != 'draft')
                (
                  tr('Approver'),
                  summary.requester == user.name ? 'Hany Lotfy' : user.name,
                ),
              if (_supplyNotes[id] case final String note) (tr('Note'), note),
            ],
            if (summary.date != null)
              (
                tr(type.dateLabel),
                appDateFormat('d MMM y, HH:mm').format(summary.date!),
              ),
          ],
          history: [...?_requestHistory['$model/$id']],
        ),
      );
    }
    if (type.family == RequestFamily.sales) {
      final unitCode = model == 'unit.reservation' ? 'C204B' : 'C202B';
      return _later(
        RequestDetail(
          summary: summary,
          facts: [
            (tr(type.ownerLabel), summary.requester ?? '-'),
            (tr('Lead'), summary.customer ?? '-'),
            (tr('Unit'), unitCode),
            (tr('Project'), 'Zia Business Complex'),
            if (summary.date != null)
              (
                tr(type.dateLabel),
                appDateFormat('d MMM y').format(summary.date!),
              ),
          ],
          history: [...?_requestHistory['$model/$id']],
          leadId: 1,
          unitId: _units.where((u) => u.code == unitCode).firstOrNull?.id,
        ),
      );
    }
    return _later(
      RequestDetail(
        summary: summary,
        facts: [
          (tr('Requester'), summary.requester ?? '-'),
          (tr('Subject'), 'Operations'),
          (tr('Beneficiary'), 'Clean Pro Services'),
          (tr('Payment type'), tr('Cheque')),
          (tr('Cost center'), 'Zia Business Complex'),
        ],
        history: [
          ...?_requestHistory['$model/$id'],
          TimelineEntry(
            kind: TimelineKind.stage,
            title: tr('Status: {from} → {to}', {
              'from': 'FINANCE MANAGER APPROVE',
              'to': summary.status,
            }),
            when: summary.waitingSince ?? now,
            user: 'Ahmed Fouad',
          ),
          TimelineEntry(
            kind: TimelineKind.action,
            title: 'Ahmed Fouad',
            when: summary.waitingSince ?? now,
            note: 'Approved, within the monthly budget.',
          ),
        ],
      ),
    );
  }

  @override
  Future<ApprovalForm> approvalForm(String model, int id, ApprovalStep step) =>
      _later(
        !step.isWizard
            ? ApprovalForm(
                wizardModel: '',
                commentField: null,
                direct: true,
                confirm: step.confirm,
                methods: {'': step.method!},
              )
            : model == 'supply.request'
            // one approval; a reason is needed to reject
            ? const ApprovalForm(
                wizardModel: 'supply.request.decision',
                commentField: 'comment',
                commentRequiredFor: {'reject'},
                methods: {
                  'approve': 'action_approve',
                  'reject': 'action_reject',
                },
                actionTypes: [
                  SelectionOption('approve', 'Approve'),
                  SelectionOption('reject', 'Reject'),
                ],
              )
            : step.label == 'Pay'
            ? const ApprovalForm(
                wizardModel: 'demo.pay',
                commentField: 'payment_comment',
                methods: {'': 'save_comment'},
              )
            : const ApprovalForm(
                wizardModel: 'demo.approve',
                commentField: 'comment',
                commentRequired: true,
                methods: {
                  'approve': 'save_comment',
                  'reject': 'reject_payment_action',
                  'send_back': 'send_back_action',
                  'cancel': 'cancel_payment_action',
                },
                actionTypes: [
                  SelectionOption('approve', 'Approve'),
                  SelectionOption('cancel', 'Cancel'),
                  SelectionOption('reject', 'Reject'),
                  SelectionOption('send_back', 'Send Back'),
                ],
                sendBackOptions: [
                  SelectionOption('requester', 'Requester'),
                  SelectionOption('dep', 'Dep. Head'),
                  SelectionOption('accountant', 'Accountant'),
                ],
              ),
      );

  @override
  Future<bool> runApproval(
    String model,
    int id,
    ApprovalForm form, {
    required String actionType,
    String comment = '',
    String? sendBackTo,
  }) async {
    if (model == 'supply.request') {
      await _later(null);
      _runSupply(id, form.methods[actionType] ?? form.methods['']!, comment);
      return true;
    }
    final index = _requests.indexWhere((r) => r.model == model && r.id == id);
    final old = _requests[index];
    final status = form.direct
        ? (form.methods[''] == 'action_submitted'
              ? ('SUBMIT', 'submitted')
              : ('APPROVED', 'approved'))
        : switch (actionType) {
            'reject' => ('REJECT', 'reject'),
            'cancel' => ('CANCEL', 'cancel'),
            'send_back' => ('SENT BACK', 'draft'),
            _ => ('APPROVED', 'approved'),
          };
    _requests[index] = RequestSummary(
      model: old.model,
      id: old.id,
      number: old.number,
      status: status.$1,
      statusKey: status.$2,
      description: old.description,
      amount: old.amount,
      currency: old.currency,
      requester: old.requester,
      customer: old.customer,
      date: old.date,
      waitingSince: DateTime.now(),
    );
    _requestHistory
        .putIfAbsent('$model/$id', () => [])
        .insert(
          0,
          TimelineEntry(
            kind: TimelineKind.action,
            title: user.name,
            when: DateTime.now(),
            note: comment.isEmpty ? null : comment,
          ),
        );
    await _later(null);
    return true;
  }

  // ------------------------------------------------------------------ reports

  @override
  Future<ReportData> reports({
    ReportPeriod period = ReportPeriod.month,
    LeadScope scope = LeadScope.mine,
  }) {
    final start = reportStart(period);
    final factor = switch (period) {
      ReportPeriod.month => 1,
      ReportPeriod.last30 => 1,
      ReportPeriod.year => 9,
    };
    final team = scope == LeadScope.all ? 4 : 1;
    final pipeline = [
      for (final stage in _stages)
        ReportBar(
          stage.name,
          _leads.values.where((l) => l.stage?.id == stage.id).length * team,
        ),
    ];
    final created = _leads.values
        .where((l) => !(_created[l.id] ?? DateTime(2000)).isBefore(start))
        .toList();
    final bySource = <String, int>{};
    for (final lead in created) {
      bySource[lead.source ?? tr('Not set')] =
          (bySource[lead.source ?? tr('Not set')] ?? 0) + team * factor;
    }
    final unitStates = <UnitStatus, int>{};
    for (final unit in _units) {
      unitStates[unit.status] = (unitStates[unit.status] ?? 0) + 1;
    }
    const stateKeys = {
      UnitStatus.free: ('free', 'Available'),
      UnitStatus.pending: ('pending', 'Pending'),
      UnitStatus.reserved: ('reserved', 'Reserved'),
      UnitStatus.sold: ('sold', 'Sold'),
    };
    final activities = [
      ReportBar(tr('Call'), 21 * factor * team),
      ReportBar(tr('WhatsApp'), 9 * factor * team),
      ReportBar(tr('Meeting'), 5 * factor * team),
      ReportBar(tr('Site visit'), 2 * factor * team),
    ];
    return _later(
      ReportData(
        newLeads: bySource.values.fold(0, (sum, v) => sum + v),
        doneActivities: activities.fold(0, (sum, bar) => sum + bar.value),
        reservations: 3 * factor * team,
        pipeline: pipeline,
        activitiesByType: activities,
        leadsBySource: [
          for (final e in bySource.entries) ReportBar(e.key, e.value),
        ]..sort((a, b) => b.value.compareTo(a.value)),
        leadsBySalesperson: scope == LeadScope.all
            ? [
                ReportBar(user.name, 6 * factor),
                ReportBar('Mai Salah', 5 * factor),
                ReportBar('Karim Farouk', 3 * factor),
                ReportBar('Dina Hosny', 2 * factor),
              ]
            : const [],
        unitsByStatus: [
          for (final entry in stateKeys.entries)
            ReportBar(
              tr(entry.value.$2),
              unitStates[entry.key] ?? 0,
              key: entry.value.$1,
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ units

  @override
  Future<List<Choice>> projects() => _later(const [
    Choice(2, 'Margins Residence'),
    Choice(1, 'Zia Business Complex'),
  ]);

  @override
  Future<int?> defaultProjectId() => _later(1);

  @override
  Future<List<Choice>> buildings({int? projectId}) {
    final seen = <int, Choice>{};
    for (final unit in _units) {
      if (projectId == null || unit.projectId == projectId) {
        seen[unit.buildingId!] = Choice(unit.buildingId!, unit.building!);
      }
    }
    return _later(seen.values.toList());
  }

  @override
  Future<List<Unit>> units({int? projectId, int? buildingId}) => _later([
    for (final unit in _units)
      if ((buildingId == null || unit.buildingId == buildingId) &&
          (projectId == null || unit.projectId == projectId))
        unit,
  ]);

  @override
  Future<List<Unit>> findUnits(String text) {
    final query = text.trim().toLowerCase();
    return _later(
      [
        if (query.isNotEmpty)
          for (final unit in _units)
            if (unit.code.toLowerCase().contains(query)) unit,
      ].take(15).toList(),
    );
  }

  @override
  Future<Unit> unit(int id) => _later(_units.firstWhere((u) => u.id == id));

  @override
  Future<String?> unitDiagram(int id) => _later(null);

  // ------------------------------------------------- ERP investment calculator
  // Same formulas as investment_calculator (calculate_investment_potential,
  // preview_investment_payment_plan), with the module's default settings.

  static const _calcProjects = [
    InvestmentProject(
      id: 1,
      name: 'Zia Business Complex',
      location: 'New Capital, CBD',
      currency: 'EGP',
      unitTypes: [
        InvestmentUnitType(
          id: 11,
          label: 'Office',
          count: 18,
          minArea: 48,
          maxArea: 120,
          averagePrice: 4200000,
          grossYield: 6.8,
        ),
        InvestmentUnitType(
          id: 12,
          label: 'Retail',
          count: 6,
          minArea: 35,
          maxArea: 90,
          averagePrice: 8500000,
          grossYield: 6.8,
        ),
      ],
    ),
    InvestmentProject(
      id: 2,
      name: 'Lusail Residence',
      location: 'New Cairo',
      currency: 'EGP',
      unitTypes: [
        InvestmentUnitType(
          id: 21,
          label: 'Apartment',
          count: 40,
          minArea: 110,
          maxArea: 210,
          averagePrice: 3100000,
          grossYield: 6.8,
        ),
      ],
    ),
  ];

  @override
  Future<List<InvestmentProject>?> investmentProjects() =>
      _later(_calcProjects);

  @override
  Future<InvestmentPotential> investmentPotential(
    int projectId,
    int unitTypeId,
    int horizon,
  ) {
    final type = [for (final p in _calcProjects) ...p.unitTypes]
        .firstWhere((t) => t.id == unitTypeId);
    const appreciation = 7.0, expenseRatio = 20.0, delay = 3, delivery = 24;
    final price = type.averagePrice;
    final netYield = type.grossYield * (1 - expenseRatio / 100);
    final projected = price * math.pow(1 + appreciation / 100, horizon);
    const rentalStart = delivery + delay;
    final rentalMonths = math.max(0, horizon * 12 - rentalStart);
    final rent = price * (netYield / 100) * (rentalMonths / 12);
    final total = projected - price + rent;
    return _later(
      InvestmentPotential(
        horizon: horizon,
        averagePrice: price,
        grossYield: type.grossYield,
        netYield: netYield,
        appreciationRate: appreciation,
        projectedValue: projected,
        cumulativeRent: rent,
        capitalAppreciation: projected - price,
        totalReturn: total,
        holdingRoi: total / price * 100,
        annualReturn:
            (math.pow((projected + rent) / price, 1 / horizon) - 1) * 100,
        deliveryMonths: delivery,
        rentalStartMonths: rentalStart,
        currency: 'EGP',
      ),
    );
  }

  @override
  Future<InvestmentPlanPreview> investmentPlan(
    int projectId,
    int unitTypeId,
    int horizon, {
    required double downPaymentPercent,
    required int durationYears,
    required int frequencyMonths,
  }) async {
    final potential = await investmentPotential(projectId, unitTypeId, horizon);
    final price = potential.averagePrice.roundToDouble();
    final down = (price * downPaymentPercent / 100).roundToDouble();
    final balance = price - down;
    final count = balance > 0 ? durationYears * 12 ~/ frequencyMonths : 0;
    final today = DateTime.now();
    final regular = count == 0 ? 0 : balance ~/ count;
    return InvestmentPlanPreview(
      price: price,
      downPayment: down,
      installmentCount: count,
      lines: [
        if (down > 0)
          InstallmentLine(
            kind: InstallmentKind.downPayment,
            name: 'Down payment',
            amount: down,
            date: today,
          ),
        for (var n = 1; n <= count; n++)
          InstallmentLine(
            kind: InstallmentKind.installment,
            name: 'Installment $n',
            amount: n == count
                ? balance - regular * (count - 1)
                : regular.toDouble(),
            date: DateTime(
              today.year,
              today.month + n * frequencyMonths,
              today.day,
            ),
          ),
      ],
    );
  }

  @override
  Future<int?> createInvestmentRequest(InvestmentRequestInput input) async {
    final id = _leads.keys.reduce(math.max) + 1;
    _leads[id] = LeadDetail(
      id: id,
      name: input.contactName,
      phone: input.phone.isEmpty ? null : input.phone,
      email: input.email.isEmpty ? null : input.email,
      stage: Choice(_stages.first.id, _stages.first.name),
      salesperson: user.name,
    );
    await _later(null);
    return id;
  }

  @override
  Future<double?> discountRate() => _later(21.0);

  @override
  Future<List<PaymentPlan>> paymentPlans() => _later(const [
    PaymentPlan(
      id: 1,
      name: 'Cash',
      downPaymentPercent: 100,
      maintenanceValue: 8,
    ),
    PaymentPlan(
      id: 2,
      name: '5 years',
      downPaymentPercent: 10,
      months: 60,
      everyMonths: 3,
      maintenanceValue: 8,
    ),
    PaymentPlan(
      id: 3,
      name: '8 years',
      downPaymentPercent: 10,
      months: 96,
      everyMonths: 3,
      firstInstallmentAfter: 3,
      yearlyBatches: [
        YearlyBatch(months: 12, value: 5),
        YearlyBatch(months: 24, value: 5),
      ],
      maintenanceValue: 8,
    ),
  ]);
}
