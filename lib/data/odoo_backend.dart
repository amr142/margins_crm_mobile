import 'dart:convert';

import '../core/odoo/odoo_client.dart';
import '../core/odoo/form_view.dart';
import '../core/odoo/view_buttons.dart';
import '../core/phone/phone_call_log.dart';
import 'form_values.dart';
import '../l10n/l10n.dart';
import 'crm_backend.dart';
import 'models.dart';
import 'request_types.dart';

/// CRM backed by a live Odoo 18 database. Lead actions call the same wizards
/// and methods as the buttons of the Odoo lead form (add.action.wizard,
/// change.stage.wizard, re.assign.wizard, crm.lead.lost...), so Odoo's own
/// rules, validations, WhatsApp notifications and histories all still apply.
class OdooBackend implements CrmBackend {
  OdooBackend(this.client, this.user);

  final OdooClient client;

  @override
  final AppUser user;

  @override
  bool get isDemo => false;

  @override
  String get webUrl =>
      client.baseUrl.toString().replaceFirst(RegExp(r'/$'), '');

  Map<String, dynamic> _leadContext(int leadId) => {
    'active_id': leadId,
    'active_ids': [leadId],
    'active_model': 'crm.lead',
  };

  @override
  Future<void> logout() => client.logout();

  // ------------------------------------------------------------------ helpers

  static String? _s(dynamic value) =>
      value is String && value.trim().isNotEmpty ? value : null;

  static double? _d(dynamic value) => value is num ? value.toDouble() : null;

  static int? _id(dynamic value) =>
      value is num ? value.toInt() : Choice.fromMany2one(value)?.id;

  static List<int> _ids(dynamic value) => value is List
      ? value.whereType<num>().map((e) => e.toInt()).toList()
      : const [];

  Future<String> _selectionLabel(
    String model,
    String field,
    dynamic value,
  ) async {
    if (value is! String) return '';
    final definition = (await client.fieldsOf(model))[field];
    final selection = definition is Map ? definition['selection'] : null;
    if (selection is List) {
      for (final option in selection) {
        if (option is List && option.isNotEmpty && option[0] == value) {
          return '${option[1]}';
        }
      }
    }
    return value;
  }

  Future<List<SelectionOption>> _selection(String model, String field) async {
    final definition = (await client.fieldsOf(model))[field];
    final selection = definition is Map ? definition['selection'] : null;
    if (selection is! List) return const [];
    return [
      for (final option in selection)
        if (option is List && option.length >= 2)
          SelectionOption('${option[0]}', '${option[1]}'),
    ];
  }

  Future<List<Choice>> _choices(
    String model, {
    List<dynamic> domain = const [],
    String field = 'name',
    int limit = 300,
    String? order,
  }) async {
    if (!await client.hasModel(model)) return const [];
    final rows = await client.searchRead(
      model,
      domain: domain,
      fields: [field],
      limit: limit,
      order: order,
    );
    return [
      for (final row in rows)
        Choice(
          (row['id'] as num).toInt(),
          '${row[field] ?? row['display_name'] ?? ''}',
        ),
    ];
  }

  Future<Map<String, dynamic>> _onlyExisting(
    String model,
    Map<String, dynamic> values,
  ) async {
    final fields = await client.fieldsOf(model);
    if (fields.isEmpty) return values;
    return {
      for (final entry in values.entries)
        if (fields.containsKey(entry.key)) entry.key: entry.value,
    };
  }

  /// Creates a wizard record in the context of the lead and runs one of its buttons.
  Future<void> _runWizard(
    int leadId,
    String model,
    Map<String, dynamic> values,
    String method,
  ) async {
    final context = _leadContext(leadId);
    final wizardId = await client.create(
      model,
      await _onlyExisting(model, values),
      context: context,
    );
    await client.callKw(
      model,
      method,
      args: [
        [wizardId],
      ],
      context: context,
    );
  }

  String _today() => OdooClient.toOdooDate(DateTime.now());

  // ------------------------------------------------------------------ home & tasks

  @override
  Future<HomeSummary> home() async {
    final uid = user.id;
    final today = _today();
    final activities = await client.searchRead(
      'mail.activity',
      domain: [
        ['user_id', '=', uid],
        ['date_deadline', '<=', today],
      ],
      fields: [
        'res_model',
        'res_id',
        'res_name',
        'activity_type_id',
        'summary',
        'date_deadline',
      ],
      order: 'date_deadline asc',
      limit: 30,
    );
    final todayDate = DateTime.now();
    final agenda = [
      for (final row in activities)
        AgendaItem(
          title: [
            Choice.fromMany2one(row['activity_type_id'])?.name,
            _s(row['res_name']),
          ].whereType<String>().join(' · '),
          subtitle: _s(row['summary']),
          when: OdooClient.parseDateTime(row['date_deadline']) ?? todayDate,
          late: '${row['date_deadline']}'.compareTo(today) < 0,
          leadId: row['res_model'] == 'crm.lead' ? _id(row['res_id']) : null,
          model: _s(row['res_model']),
          resId: _id(row['res_id']),
        ),
    ];
    final overdue = agenda.where((item) => item.late).length;
    final openLeads = await client.searchCount('crm.lead', [
      ['user_id', '=', uid],
      ['probability', '<', 100],
    ]);
    var doneThisMonth = 0;
    if (await client.hasModel('crm.activity.history')) {
      final first = DateTime(todayDate.year, todayDate.month);
      doneThisMonth = await client.searchCount('crm.activity.history', [
        ['user_id', '=', uid],
        ['is_done', '=', true],
        ['done_date', '>=', OdooClient.toOdooDateTime(first)],
      ]);
    }
    return HomeSummary(
      doneThisMonth: doneThisMonth,
      openLeads: openLeads,
      overdue: overdue,
      today: agenda,
    );
  }

  @override
  Future<List<TaskGroup>> tasks() async {
    if (await client.hasModel('task.dashboard.rule')) {
      final data = await client.callKw(
        'task.dashboard.rule',
        'get_dashboard_data',
      ) as Map;
      final groups = <TaskGroup>[];
      for (final category in (data['categories'] as List? ?? const [])) {
        for (final tile in ((category as Map)['tiles'] as List? ?? const [])) {
          final t = tile as Map;
          if ((t['count'] as num? ?? 0) == 0) continue;
          final lines = (t['lines'] as List? ?? const []).cast<Map>();
          groups.add(
            TaskGroup(
              name: '${t['name']}',
              icon: _s(t['icon']),
              items: [
                for (final line in lines)
                  TaskItem(
                    kind: '${t['name']}',
                    title: '${line['name']}',
                    detail: _s(t['stage']) ?? _s(t['model_label']),
                    waitingDays: (line['days'] as num? ?? 0).toInt(),
                    late: line['late'] == true,
                    model: _s(t['model']),
                    resId: _id(line['id']),
                  ),
              ],
            ),
          );
        }
      }
      return groups;
    }
    // without the My Tasks module: the user's open activities
    final rows = await client.searchRead(
      'mail.activity',
      domain: [
        ['user_id', '=', user.id],
      ],
      fields: [
        'res_model',
        'res_id',
        'res_name',
        'activity_type_id',
        'summary',
        'date_deadline',
      ],
      order: 'date_deadline asc',
      limit: 100,
    );
    final today = DateTime.now();
    final items = [
      for (final row in rows)
        TaskItem(
          kind:
              Choice.fromMany2one(row['activity_type_id'])?.name ??
              tr('Activity'),
          title: '${row['res_name'] ?? ''}',
          detail: _s(row['summary']),
          waitingDays: () {
            final due = OdooClient.parseDateTime(row['date_deadline']);
            return due == null
                ? 0
                : today.difference(due).inDays.clamp(0, 9999);
          }(),
          late: '${row['date_deadline']}'.compareTo(_today()) < 0,
          model: _s(row['res_model']),
          resId: _id(row['res_id']),
        ),
    ];
    return items.isEmpty
        ? const []
        : [TaskGroup(name: tr('My activities'), items: items)];
  }

  // ------------------------------------------------------------------ leads

  List<dynamic> _scopeDomain(LeadScope scope) => scope == LeadScope.mine
      ? [
          ['user_id', '=', user.id],
        ]
      : [];

  @override
  Future<List<Stage>> stages({LeadScope scope = LeadScope.mine}) async {
    final rows = await client.searchRead(
      'crm.stage',
      fields: ['name', 'sequence', 'is_pre_reserved', 'is_reserved', 'fold'],
      order: 'sequence, id',
    );
    final groups = await client.callKw(
      'crm.lead',
      'read_group',
      kwargs: {
        'domain': _scopeDomain(scope),
        'fields': ['stage_id'],
        'groupby': ['stage_id'],
        'lazy': true,
      },
    );
    final counts = <int, int>{};
    for (final group in (groups as List)) {
      final stage = Choice.fromMany2one((group as Map)['stage_id']);
      if (stage != null) {
        counts[stage.id] =
            ((group['stage_id_count'] ?? group['__count'] ?? 0) as num).toInt();
      }
    }
    return [
      for (final row in rows)
        Stage(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          sequence: (row['sequence'] as num? ?? 0).toInt(),
          isPreReserved: row['is_pre_reserved'] == true,
          isReserved: row['is_reserved'] == true,
          count: counts[(row['id'] as num).toInt()] ?? 0,
        ),
    ];
  }

  static const _leadListFields = [
    'name',
    'stage_id',
    'project_ids',
    'unit_type_ids',
    'source_id',
    'phone',
    'last_action_date',
    'last_feedback',
    'is_duplicated',
    'user_id',
    'create_date',
  ];

  @override
  Future<List<LeadSummary>> leads({
    int? stageId,
    String search = '',
    LeadScope scope = LeadScope.mine,
    LeadFilter filter = LeadFilter.all,
    LeadSort sort = LeadSort.recent,
    int limit = 80,
  }) async {
    final domain = <dynamic>[..._scopeDomain(scope)];
    if (stageId != null) domain.add(['stage_id', '=', stageId]);
    final now = DateTime.now();
    switch (filter) {
      case LeadFilter.followUp:
        domain.addAll([
          '|',
          ['last_action_date', '=', false],
          [
            'last_action_date',
            '<',
            OdooClient.toOdooDateTime(
              now.subtract(const Duration(days: followUpAfterDays)),
            ),
          ],
        ]);
      case LeadFilter.newToday:
        domain.add([
          'create_date',
          '>=',
          OdooClient.toOdooDateTime(DateTime(now.year, now.month, now.day)),
        ]);
      case LeadFilter.duplicates:
        domain.add(['is_duplicated', '=', true]);
      case LeadFilter.all:
        break;
    }
    final text = search.trim();
    if (text.isNotEmpty) {
      domain.addAll([
        '|',
        '|',
        '|',
        ['name', 'ilike', text],
        ['phone', 'ilike', text],
        ['partner_name', 'ilike', text],
        ['email_from', 'ilike', text],
      ]);
    }
    final rows = await client.searchRead(
      'crm.lead',
      domain: domain,
      fields: _leadListFields,
      limit: limit,
      order: switch (sort) {
        LeadSort.recent => 'last_action_date desc, id desc',
        LeadSort.oldestContact => 'last_action_date asc, id asc',
        LeadSort.newest => 'create_date desc, id desc',
        LeadSort.name => 'name asc, id asc',
      },
    );
    return [
      for (final row in rows)
        LeadSummary(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          stage: Choice.fromMany2one(row['stage_id']),
          project: Choice.fromMany2one(row['project_ids'])?.name,
          unitType: Choice.fromMany2one(row['unit_type_ids'])?.name,
          source: Choice.fromMany2one(row['source_id'])?.name,
          phone: _s(row['phone']),
          lastActionDate: OdooClient.parseDateTime(row['last_action_date']),
          lastFeedback: _s(row['last_feedback']),
          isDuplicated: row['is_duplicated'] == true,
          salesperson: Choice.fromMany2one(row['user_id'])?.name,
          createDate: OdooClient.parseDateTime(row['create_date']),
        ),
    ];
  }

  @override
  Future<LeadDetail> lead(int id) async {
    final rows = await client.read(
      'crm.lead',
      [id],
      [
        'name',
        'stage_id',
        'user_id',
        'team_id',
        'phone',
        'phone2',
        'phone3',
        'email_from',
        'project_ids',
        'unit_type_ids',
        'unit_ids',
        'expected_revenue',
        'source_id',
        'campaign_id',
        'is_broker',
        'broker_company',
        'sales_name',
        'sales_mobile',
        'cil_date',
        'is_duplicated',
        'duplicated',
        'allow_manage_duplicate',
        'street',
        'city',
        'last_feedback',
        'last_action_date',
        'type',
        'partner_id',
        'total_payments',
        'total_payments_confirmed',
      ],
    );
    if (rows.isEmpty) {
      throw OdooException(
        tr('This lead does not exist or you cannot open it.'),
        type: OdooErrorType.notFound,
      );
    }
    final row = rows.first;
    final stage = Choice.fromMany2one(row['stage_id']);
    final stageRows = await client.searchRead(
      'crm.stage',
      fields: ['name'],
      order: 'sequence, id',
    );
    final stageIndex = stage == null
        ? 0
        : stageRows.indexWhere((s) => s['id'] == stage.id);
    return LeadDetail(
      id: id,
      name: '${row['name']}',
      reference: 'L-$id',
      stage: stage,
      stageIndex: stageIndex < 0 ? 0 : stageIndex,
      stageTotal: stageRows.isEmpty ? 1 : stageRows.length,
      salesperson: Choice.fromMany2one(row['user_id'])?.name,
      team: Choice.fromMany2one(row['team_id'])?.name,
      phone: _s(row['phone']),
      phone2: _s(row['phone2']),
      phone3: _s(row['phone3']),
      email: _s(row['email_from']),
      project: Choice.fromMany2one(row['project_ids'])?.name,
      unitType: Choice.fromMany2one(row['unit_type_ids'])?.name,
      unit: Choice.fromMany2one(row['unit_ids'])?.name,
      expectedRevenue: _d(row['expected_revenue']),
      source: Choice.fromMany2one(row['source_id'])?.name,
      campaign: Choice.fromMany2one(row['campaign_id'])?.name,
      isBroker: row['is_broker'] == true,
      brokerCompany: Choice.fromMany2one(row['broker_company'])?.name,
      brokerSalesName: _s(row['sales_name']),
      brokerSalesMobile: _s(row['sales_mobile']),
      cilDate: OdooClient.parseDateTime(row['cil_date']),
      isDuplicated: row['is_duplicated'] == true,
      duplicateOf: _s(row['duplicated']),
      canManageDuplicate: row['allow_manage_duplicate'] == true,
      street: _s(row['street']),
      city: _s(row['city']),
      lastFeedback: _s(row['last_feedback']),
      lastActionDate: OdooClient.parseDateTime(row['last_action_date']),
      isOpportunity: row['type'] != 'lead',
      partnerId: _id(row['partner_id']),
      totalPayments: _d(row['total_payments']) ?? 0,
      confirmedPayments: _d(row['total_payments_confirmed']) ?? 0,
    );
  }

  @override
  Future<List<TimelineEntry>> timeline(int leadId) async {
    final entries = <TimelineEntry>[];
    if (await client.hasModel('crm.activity.history')) {
      final rows = await client.searchRead(
        'crm.activity.history',
        domain: [
          ['link_id', '=', leadId],
        ],
        fields: [
          'activity_type_id',
          'date_deadline',
          'done_date',
          'note',
          'is_done',
          'default_comment',
          'user_id',
          'create_date',
        ],
        limit: 100,
      );
      for (final row in rows) {
        final type =
            Choice.fromMany2one(row['activity_type_id'])?.name ?? tr('Action');
        final comment = Choice.fromMany2one(row['default_comment'])?.name;
        final done = row['is_done'] == true;
        entries.add(
          TimelineEntry(
            kind: TimelineKind.action,
            title: comment == null ? type : '$type · $comment',
            when:
                OdooClient.parseDateTime(row['done_date']) ??
                OdooClient.parseDateTime(row['date_deadline']) ??
                OdooClient.parseDateTime(row['create_date']) ??
                DateTime.now(),
            note: _s(row['note']),
            user: Choice.fromMany2one(row['user_id'])?.name,
            done: done,
          ),
        );
      }
    }
    if (await client.hasModel('crm.stage.history')) {
      final rows = await client.searchRead(
        'crm.stage.history',
        domain: [
          ['link_id', '=', leadId],
        ],
        fields: [
          'current_stage_id',
          'stage_id',
          'default_comment',
          'action_date',
          'note',
          'create_uid',
          'create_date',
        ],
        limit: 100,
      );
      for (final row in rows) {
        final from = Choice.fromMany2one(row['current_stage_id'])?.name;
        final to = Choice.fromMany2one(row['stage_id'])?.name;
        if (from == to) continue;
        entries.add(
          TimelineEntry(
            kind: TimelineKind.stage,
            title: tr('Stage: {from} → {to}', {
              'from': from ?? '-',
              'to': to ?? '-',
            }),
            when:
                OdooClient.parseDateTime(row['action_date']) ??
                OdooClient.parseDateTime(row['create_date']) ??
                DateTime.now(),
            note:
                _s(row['note']) ??
                Choice.fromMany2one(row['default_comment'])?.name,
            user: Choice.fromMany2one(row['create_uid'])?.name,
          ),
        );
      }
    }
    if (await client.hasModel('crm.re.assign.line')) {
      final rows = await client.searchRead(
        'crm.re.assign.line',
        domain: [
          ['crm_lead_id', '=', leadId],
        ],
        fields: [
          'salesperson_re_assign_from_id',
          'salesperson_re_assign_id',
          'team_re_assign_id',
          'date',
          'created_by',
        ],
        limit: 50,
      );
      for (final row in rows) {
        final to =
            Choice.fromMany2one(row['salesperson_re_assign_id'])?.name ?? '-';
        final from = Choice.fromMany2one(row['salesperson_re_assign_from_id'])
            ?.name;
        final team = Choice.fromMany2one(row['team_re_assign_id'])?.name;
        entries.add(
          TimelineEntry(
            kind: TimelineKind.reassign,
            title: tr('Re-assigned to {name}', {'name': to}),
            when: OdooClient.parseDateTime(row['date']) ?? DateTime.now(),
            note: [
              if (from != null) tr('From {name}', {'name': from}),
              ?team,
            ].join(' · '),
            user: Choice.fromMany2one(row['created_by'])?.name,
          ),
        );
      }
    }
    if (await client.hasModel('crm.follow.up')) {
      final rows = await client.searchRead(
        'crm.follow.up',
        domain: [
          ['cus_crm_lead_id', '=', leadId],
        ],
        fields: ['default_comment', 'free_comment', 'create_date', 'create_by'],
        limit: 50,
      );
      for (final row in rows) {
        final by = Choice.fromMany2one(row['create_by'])?.name;
        entries.add(
          TimelineEntry(
            kind: TimelineKind.followUp,
            title: by == null
                ? tr('Follow-up')
                : tr('Follow-up by {name}', {'name': by}),
            when:
                OdooClient.parseDateTime(row['create_date']) ?? DateTime.now(),
            note: [
              Choice.fromMany2one(row['default_comment'])?.name,
              _s(row['free_comment']),
            ].whereType<String>().join(' — '),
          ),
        );
      }
    }
    entries.sort((a, b) => b.when.compareTo(a.when));
    return entries;
  }

  @override
  Future<LeadDeals> deals(int leadId) async {
    final quotations = <QuotationInfo>[];
    if (await client.hasModel('sales.quotation')) {
      final rows = await client.searchRead(
        'sales.quotation',
        domain: [
          ['lead_ids', '=', leadId],
        ],
        fields: [
          'name_seq',
          'state',
          'available_units_lines',
          'pricing_after_discount',
          'pricing',
        ],
        order: 'id desc',
        limit: 30,
      );
      for (final row in rows) {
        quotations.add(
          QuotationInfo(
            id: (row['id'] as num).toInt(),
            name:
                _s(row['name_seq']) ?? tr('Quotation {id}', {'id': row['id']}),
            state: await _selectionLabel(
              'sales.quotation',
              'state',
              row['state'],
            ),
            unit: Choice.fromMany2one(row['available_units_lines'])?.name,
            amount: _d(row['pricing_after_discount']) ?? _d(row['pricing']),
          ),
        );
      }
    }
    final leadRows = await client.read(
      'crm.lead',
      [leadId],
      [
        'reservation_details_ids',
        'payment_entry',
        'total_payments',
        'total_payments_confirmed',
      ],
    );
    final leadRow = leadRows.isEmpty
        ? const <String, dynamic>{}
        : leadRows.first;
    final reservations = <ReservationInfo>[];
    for (final row in await client.read(
      'unit.reservation',
      _ids(leadRow['reservation_details_ids']),
      ['name', 'state', 'building_unit', 'date'],
    )) {
      reservations.add(
        ReservationInfo(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          state: await _selectionLabel(
            'unit.reservation',
            'state',
            row['state'],
          ),
          unit: Choice.fromMany2one(row['building_unit'])?.name,
          date: OdooClient.parseDateTime(row['date']),
        ),
      );
    }
    final payments = <PaymentInfo>[];
    for (final row in await client.read(
      'account.payment',
      _ids(leadRow['payment_entry']),
      ['name', 'amount', 'state', 'date'],
    )) {
      payments.add(
        PaymentInfo(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          amount: _d(row['amount']) ?? 0,
          state: await _selectionLabel(
            'account.payment',
            'state',
            row['state'],
          ),
          date: OdooClient.parseDateTime(row['date']),
        ),
      );
    }
    return LeadDeals(
      quotations: quotations,
      reservations: reservations,
      payments: payments,
      totalPayments: _d(leadRow['total_payments']) ?? 0,
      confirmedPayments: _d(leadRow['total_payments_confirmed']) ?? 0,
    );
  }

  // ------------------------------------------------------------------ lead actions

  Future<List<Stage>> _readStages(List<int> ids) async {
    final rows = await client.read('crm.stage', ids, [
      'name',
      'sequence',
      'is_pre_reserved',
      'is_reserved',
    ]);
    final stages = [
      for (final row in rows)
        Stage(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          sequence: (row['sequence'] as num? ?? 0).toInt(),
          isPreReserved: row['is_pre_reserved'] == true,
          isReserved: row['is_reserved'] == true,
        ),
    ];
    stages.sort((a, b) => a.sequence.compareTo(b.sequence));
    return stages;
  }

  @override
  Future<AddActionOptions> addActionOptions(int leadId) async {
    const wizard = 'add.action.wizard';
    final context = _leadContext(leadId);
    final wizardId = await client.create(wizard, {}, context: context);
    final wizardRow = (await client.read(
      wizard,
      [wizardId],
      [
        'allowed_next_stage_ids',
        'stage_id2',
        'client_name',
        'mobile',
        'email',
        'partner_id',
      ],
    )).first;
    final currentId = _id(wizardRow['stage_id2']);
    final currentRows = currentId == null
        ? <Map<String, dynamic>>[]
        : await client.read(
            'crm.stage',
            [currentId],
            [
              'name',
              'sequence',
              'is_pre_reserved',
              'is_reserved',
              'default_next_stage_id',
            ],
          );
    final current = currentRows.isEmpty
        ? const Stage(id: 0, name: '-')
        : (await _readStages([currentId!])).first;
    final allowed = await _readStages(
      _ids(wizardRow['allowed_next_stage_ids']),
    );
    final lockedId = currentRows.isEmpty
        ? null
        : _id(currentRows.first['default_next_stage_id']);
    Stage? locked;
    for (final stage in allowed) {
      if (stage.id == lockedId) locked = stage;
    }
    final stageIds = {...allowed.map((s) => s.id), ?currentId};
    final comments = <StageComment>[];
    if (await client.hasModel('crm.stage.default.comment')) {
      for (final row in await client.searchRead(
        'crm.stage.default.comment',
        domain: [
          ['stage_id', 'in', stageIds.toList()],
        ],
        fields: ['name', 'stage_id'],
        limit: 500,
      )) {
        comments.add(
          StageComment(
            (row['id'] as num).toInt(),
            '${row['name']}',
            _id(row['stage_id']),
          ),
        );
      }
    }
    return AddActionOptions(
      currentStage: current,
      allowedStages: allowed,
      lockedStage: locked,
      comments: comments,
      activityTypes: await _choices(
        'mail.activity.type',
        domain: [
          '|',
          ['res_model', '=', false],
          ['res_model', '=', 'crm.lead'],
        ],
        order: 'sequence, id',
      ),
      quotations: await _choices(
        'sales.quotation',
        domain: [
          ['lead_ids', '=', leadId],
        ],
        field: 'name_seq',
      ),
      banks: await _choices('res.bank', limit: 200),
      nationalities: await _choices('hr.gs.nationality', limit: 400),
      paymentMethods: await _selection(wizard, 'reservation_payment_type'),
      hasPartner: _id(wizardRow['partner_id']) != null,
      clientName: _s(wizardRow['client_name']),
      clientMobile: _s(wizardRow['mobile']),
      clientEmail: _s(wizardRow['email']),
    );
  }

  @override
  Future<void> addAction(AddActionInput input) async {
    final values = <String, dynamic>{
      'stage_id': input.stageId,
      'activity_type_id': input.activityTypeId,
      'due_date': OdooClient.toOdooDateTime(input.dueDate),
      'action_date': OdooClient.toOdooDateTime(DateTime.now()),
      'note': input.note,
      'default_comment': input.commentId ?? false,
    };
    final client_ = input.client;
    if (client_ != null) {
      values.addAll({
        'client_name': client_.name,
        'mobile': client_.mobile,
        'email': client_.email,
        'job_position': client_.job,
        'street': client_.street,
        'city': client_.city,
        'customer_ID': client_.idNumber,
        'emergency_phone': client_.emergencyPhone,
        'customer_type': client_.customerType,
        'customer_gender': client_.gender,
        'nationality_id': client_.nationalityId ?? false,
        'contract_with_other_person': client_.contractWithOther,
      });
    }
    final payment = input.payment;
    if (payment != null) {
      values.addAll({
        'reservation_amount': payment.amount,
        'reservation_date': OdooClient.toOdooDateTime(payment.date),
        'reservation_payment_type': payment.method,
        'payment_type': payment.method,
        'bank_id': payment.bankId ?? false,
        'cheque_number': payment.chequeNumber,
        'sales_quotations_ids': payment.quotationId ?? false,
      });
    }
    await _runWizard(
      input.leadId,
      'add.action.wizard',
      values,
      input.done ? 'add_done_activity' : 'add_schedule_activity',
    );
  }

  @override
  Future<void> changeStage(int leadId, int stageId, {int? commentId}) =>
      _runWizard(leadId, 'change.stage.wizard', {
        'crm_stage_id': stageId,
        'default_comment_ids': commentId ?? false,
      }, 'action_change_stage');

  @override
  Future<List<Choice>> followUpComments() => _choices('comment');

  @override
  Future<void> followUp(int leadId, {int? commentId, String note = ''}) async {
    await client.create(
      'crm.follow.up',
      await _onlyExisting('crm.follow.up', {
        'cus_crm_lead_id': leadId,
        'default_comment': commentId ?? false,
        'free_comment': note,
        'create_by': user.id,
      }),
    );
  }

  @override
  Future<ReassignOptions> reassignOptions(int leadId) async {
    const wizard = 're.assign.wizard';
    final wizardId = await client.create(
      wizard,
      {},
      context: _leadContext(leadId),
    );
    final row = (await client.read(
      wizard,
      [wizardId],
      ['crm_team', 'is_team_leader'],
    )).first;
    return ReassignOptions(
      teams: await _choices('crm.team'),
      reasons: await _choices('crm.reassign.reason'),
      defaultTeam: Choice.fromMany2one(row['crm_team']),
      isTeamLeader: row['is_team_leader'] == true,
    );
  }

  @override
  Future<List<Choice>> teamMembers(int teamId) async {
    final teams = await client.read('crm.team', [teamId], ['member_ids']);
    if (teams.isEmpty) return const [];
    final users = await client.read(
      'res.users',
      _ids(teams.first['member_ids']),
      ['name'],
    );
    return [
      for (final u in users) Choice((u['id'] as num).toInt(), '${u['name']}'),
    ];
  }

  @override
  Future<void> reassign(
    int leadId, {
    required int teamId,
    required int userId,
    int? reasonId,
  }) => _runWizard(leadId, 're.assign.wizard', {
    'crm_team': teamId,
    'assign_to_all': userId,
    'assign_to': userId,
    'reassign_reason_ids': reasonId ?? false,
  }, 'create_assign');

  @override
  Future<List<Choice>> lostReasons() => _choices('crm.lost.reason');

  @override
  Future<void> markLost(int leadId, {int? reasonId, String note = ''}) =>
      _runWizard(leadId, 'crm.lead.lost', {
        'lost_reason_id': reasonId ?? false,
        'lost_feedback': note,
      }, 'action_lost_reason_apply');

  Future<void> _leadMethod(int leadId, String method) => client.callKw(
    'crm.lead',
    method,
    args: [
      [leadId],
    ],
  );

  @override
  Future<void> markWon(int leadId) =>
      _leadMethod(leadId, 'action_set_won_rainbowman');

  @override
  Future<void> acceptDuplicate(int leadId) =>
      _leadMethod(leadId, 'accept_duplicated_lead');

  @override
  Future<void> skipDuplicate(int leadId) =>
      _leadMethod(leadId, 'skip_duplicated_lead');

  @override
  Future<void> approveBrokerLead(int leadId) =>
      _leadMethod(leadId, 'approve_created_lead');

  @override
  Future<LeadAccess> leadAccess(int leadId) async {
    // form buttons and Action menu, plus the re-assign button of the
    // pipeline (kanban / list), as Odoo sends them to this user
    final views = [await view('crm.lead', 'form')];
    for (final type in ['kanban', 'list']) {
      try {
        views.add(await view('crm.lead', type));
      } on OdooException catch (error) {
        if (error.isSessionExpired) rethrow;
      }
    }
    final buttons = [for (final v in views) ...v.buttons];
    final fields = await client.existingFields(
      'crm.lead',
      buttonFields(buttons).toList(),
    );
    final rows = await client.read('crm.lead', [leadId], fields);
    if (rows.isEmpty) return LeadAccess.none;
    final values = evalValues(
      rows.first,
      uid: user.id,
      fieldTypes: await client.fieldsOf('crm.lead'),
    );
    final methods = <String>{};
    final wizards = <String>{...views.first.toolbarModels};
    // the Action menu of the form, as the website shows it to this user
    for (final action in views.first.toolbarActions) {
      final model = await _actionModel(action);
      if (model != null) wizards.add(model);
    }
    for (final button in buttons) {
      if (!button.visibleFor(values)) continue;
      if (button.isObject) {
        methods.add(button.name);
      } else {
        final model = await _actionModel(button.name);
        if (model != null) wizards.add(model);
      }
    }
    return LeadAccess(
      addAction: wizards.contains('add.action.wizard'),
      changeStage: wizards.contains('change.stage.wizard'),
      followUp: wizards.contains('crm.follow.up'),
      reassign:
          methods.contains('open_reassign') ||
          wizards.contains('re.assign.wizard'),
      assignSalesperson: methods.contains('action_assign_sales_person'),
      markWon:
          methods.contains('action_set_won_rainbowman') ||
          methods.contains('action_set_won'),
      markLost:
          wizards.contains('crm.lead.lost') ||
          methods.contains('action_set_lost'),
      approveBroker: methods.contains('approve_created_lead'),
      acceptDuplicate: methods.contains('accept_duplicated_lead'),
      skipDuplicate: methods.contains('skip_duplicated_lead'),
      merge: wizards.contains('crm.merge.opportunity'),
      reservationRequest: methods.contains('action_open_lead_payment_wizard'),
      paymentActions: wizards.contains('lead.payment.actions.wizard'),
    );
  }

  // ------------------------------------------------------------------ new lead

  @override
  Future<NewLeadOptions> newLeadOptions() async => NewLeadOptions(
    projects: await _choices('project.interest'),
    unitTypes: await _choices('building.type'),
    sources: await _choices('utm.source'),
    teams: await _choices('crm.team'),
    brokers: await _choices('broker.profile'),
  );

  @override
  Future<List<DuplicateMatch>> findDuplicates(String phone) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7) return const [];
    final tail = digits.substring(
      digits.length - 9 < 0 ? 0 : digits.length - 9,
    );
    final rows = await client.searchRead(
      'crm.lead',
      domain: [
        '|',
        '|',
        ['phone', 'ilike', tail],
        ['phone2', 'ilike', tail],
        ['phone3', 'ilike', tail],
      ],
      fields: ['name', 'user_id', 'team_id', 'stage_id'],
      limit: 5,
      context: {'active_test': false},
    );
    return [
      for (final row in rows)
        DuplicateMatch(
          leadId: (row['id'] as num).toInt(),
          name: '${row['name']}',
          salesperson: Choice.fromMany2one(row['user_id'])?.name,
          team: Choice.fromMany2one(row['team_id'])?.name,
          stage: Choice.fromMany2one(row['stage_id'])?.name,
        ),
    ];
  }

  @override
  Future<int> createLead(NewLeadInput input) async {
    final values = await _onlyExisting('crm.lead', {
      'name': input.name,
      'type': 'opportunity',
      'phone': input.mobile,
      'phone2': input.phone2,
      'phone3': input.phone3,
      'email_from': input.email,
      'function': input.job,
      'project_ids': input.projectId ?? false,
      'unit_type_ids': input.unitTypeId ?? false,
      'source_id': input.sourceId ?? false,
      'team_id': input.teamId ?? false,
      'user_id': user.id,
      'is_broker': input.isBroker,
      'broker_company': input.isBroker
          ? (input.brokerCompanyId ?? false)
          : false,
      'cil_date': input.isBroker && input.cilDate != null
          ? OdooClient.toOdooDate(input.cilDate!)
          : false,
      'sales_name': input.isBroker ? input.brokerSalesName : false,
      'sales_mobile': input.isBroker ? input.brokerSalesMobile : false,
    });
    return client.create('crm.lead', values);
  }

  // ------------------------------------------------------------------ requests

  @override
  Future<List<RequestType>> availableRequestTypes() =>
      _typesFuture ??= () async {
        try {
          // checked at the same time; Odoo answers each model's access
          final seen = await Future.wait([
            for (final type in requestTypes) _sees(type.model),
          ]);
          return [
            for (final (index, type) in requestTypes.indexed)
              if (seen[index]) type,
          ];
        } catch (_) {
          _typesFuture = null;
          rethrow;
        }
      }();

  Future<List<RequestType>>? _typesFuture;

  final Map<String, Future<bool>> _accessCache = {};

  Future<bool> _canRead(String model) => _can(model, 'read');

  /// The user's access right to a model in Odoo (read, create, write,
  /// unlink): models he cannot open on the website are not shown in the app.
  Future<bool> _can(String model, String operation) =>
      _accessCache['$model/$operation'] ??= () async {
        try {
          return await client.callKw(
                model,
                'has_access',
                args: [<int>[], operation],
              ) ==
              true;
        } on OdooException catch (error) {
          if (error.isSessionExpired || error.type == OdooErrorType.network) {
            _accessCache.remove('$model/$operation');
            rethrow;
          }
          // Odoo before 18
          try {
            return await client.callKw(
                  model,
                  'check_access_rights',
                  args: [operation],
                  kwargs: {'raise_exception': false},
                ) ==
                true;
          } on OdooException {
            return true;
          }
        }
      }();

  Future<Set<String>?>? _menuModelsFuture;

  /// The models the user's menus open (Odoo only lists the menus of his
  /// groups); null when the menus cannot be read, then menus are not checked.
  Future<Set<String>?> _menuModels() => _menuModelsFuture ??= () async {
    try {
      final menus = await client.searchRead(
        'ir.ui.menu',
        domain: [
          ['action', '!=', false],
        ],
        fields: ['action'],
        limit: 5000,
      );
      final actionIds = <int>{};
      for (final menu in menus) {
        final action = '${menu['action']}';
        if (action.startsWith('ir.actions.act_window,')) {
          final id = int.tryParse(action.split(',').last);
          if (id != null) actionIds.add(id);
        }
      }
      final models = <String>{};
      final ids = actionIds.toList();
      for (var i = 0; i < ids.length; i += 200) {
        final end = i + 200 > ids.length ? ids.length : i + 200;
        for (final row in await client.read(
          'ir.actions.act_window',
          ids.sublist(i, end),
          ['res_model'],
        )) {
          if (row['res_model'] is String) {
            models.add(row['res_model'] as String);
          }
        }
      }
      return models.isEmpty ? null : models;
    } catch (error) {
      if (error is OdooException && error.isSessionExpired) rethrow;
      // menus not readable: only the access rights are checked
      _menuModelsFuture = null;
      return null;
    }
  }();

  /// Whether the user sees [model] on the website: he may read it and one
  /// of his menus opens it.
  Future<bool> _sees(String model) async {
    if (!await client.hasModel(model) || !await _canRead(model)) return false;
    final menus = await _menuModels();
    return menus == null || menus.contains(model);
  }

  @override
  Future<bool> canCreate(String model) async =>
      await _sees(model) && await _can(model, 'create');

  @override
  Future<AppAccess> appAccess() async {
    final leads = await _sees('crm.lead');
    final types = await availableRequestTypes();
    return AppAccess(
      leads: leads,
      createLead: leads && await _can('crm.lead', 'create'),
      // units are opened from the real-estate menus or from a lead
      units:
          await client.hasModel('product.template') &&
          await _canRead('product.template'),
      requests: types.isNotEmpty,
    );
  }

  final Map<String, Future<OdooView>> _views = {};

  /// A view of [model] as Odoo sends it to this user (default view of the
  /// type, the one the website menus open), with its Action menu.
  Future<OdooView> view(String model, String type) {
    final key = '$model/$type';
    return _views[key] ??= () async {
      try {
        final result = await client.callKw(
          model,
          'get_views',
          kwargs: {
            'views': [
              [false, type],
            ],
            'options': {'toolbar': type == 'form'},
          },
        );
        final view = ((result as Map)['views'] as Map)[type] as Map;
        final toolbar = view['toolbar'] is Map
            ? (view['toolbar'] as Map)['action'] as List? ?? const []
            : const [];
        return OdooView(
          buttons: parseViewButtons('${view['arch']}'),
          toolbarModels: {
            for (final action in toolbar)
              if (action is Map && action['res_model'] is String)
                action['res_model'] as String,
          },
          toolbarActions: [
            for (final action in toolbar)
              if (action is Map && action['id'] != null) '${action['id']}',
          ],
          arch: '${view['arch']}',
          fieldsByModel: _fieldsByModel((result)['models']),
        );
      } catch (error) {
        _views.remove(key);
        rethrow;
      }
    }();
  }

  /// The "models" of get_views: {model: {fields: {...}}} (or {model: fields}).
  static Map<String, Map<String, Map<String, dynamic>>> _fieldsByModel(
    dynamic models,
  ) {
    if (models is! Map) return const {};
    final result = <String, Map<String, Map<String, dynamic>>>{};
    models.forEach((model, value) {
      final fields = value is Map && value['fields'] is Map
          ? value['fields'] as Map
          : value;
      if (fields is! Map) return;
      result['$model'] = {
        for (final entry in fields.entries)
          if (entry.value is Map)
            '${entry.key}': Map<String, dynamic>.from(entry.value as Map),
      };
    });
    return result;
  }

  final Map<String, Future<String?>> _actionModels = {};

  /// Model a window action opens (to know which wizard a button starts).
  Future<String?> _actionModel(String action) =>
      _actionModels[action] ??= client
          .loadAction(action)
          .then((a) => a['res_model'] as String?)
          .catchError((_) => null);

  /// Header buttons of a form that act on the record (not prints, e-mails,
  /// attachments or ledgers: they do not move the record).
  static bool _isApprovalButton(ViewButton button) =>
      button.inHeader &&
      !RegExp(
        r'print|report|download|preview|attach|document_view|mail|whatsapp|ledger|appendix',
        caseSensitive: false,
      ).hasMatch(button.name) &&
      !RegExp(
        r'print|report|e-?mail|whatsapp|attach|download|preview|ledger|appendix',
        caseSensitive: false,
      ).hasMatch(button.label);

  /// A button that is the user's turn: shown only in given states
  /// (state != 'x', state not in [...]) or only for an approver flag
  /// (not cfo_can_approve, not is_current_user_ceo...). Buttons shown in
  /// most states (cancel) or always (compute, copy) do not make a record wait.
  static bool _isTurnButton(ViewButton button, String stateField) {
    // resetting, cancelling or refreshing data (load installments, latest
    // rate, compute) is offered, it is not the user's turn
    final tool = RegExp(
      r'reset|cancel|load|refresh|compute|latest',
      caseSensitive: false,
    );
    if (tool.hasMatch(button.name) || tool.hasMatch(button.label)) {
      return false;
    }
    final condition = button.invisible ?? '';
    final shownInStates = RegExp(
      r'\b' + RegExp.escape(stateField) + r'\s*(!=|not\s+in\b)',
    );
    if (shownInStates.hasMatch(condition)) return true;
    return RegExp(
      r'\bnot\s+(\w*can_approve\w*|is_current_user_\w+|is_department_manager)\b',
    ).hasMatch(condition);
  }

  Future<List<ViewButton>> _approvalButtons(String model) async => [
    for (final button in (await view(model, 'form')).buttons)
      if (_isApprovalButton(button)) button,
  ];

  /// The fields shown for a record of [type] (those of this database).
  Future<List<String>> _shownFields(RequestType type) =>
      client.existingFields(type.model, [
        type.sequenceField,
        type.stateField,
        type.ownerField,
        'write_date',
        ?type.turnField,
        ?type.assigneeField,
        ?type.descriptionField,
        ?type.amountField,
        ?type.currencyField,
        ?type.dateField,
        ?type.customerField,
        ?type.unitField,
        ?type.leadField,
      ]);

  /// Fields to read for a list: the shown ones and the ones the buttons'
  /// conditions use.
  Future<List<String>> _requestReadFields(RequestType type) async {
    final used = buttonFields(await _approvalButtons(type.model));
    return {
      ...await _shownFields(type),
      ...await client.existingFields(type.model, used.toList()),
    }.toList();
  }

  /// The approval buttons the website shows this user on the record.
  Future<List<ApprovalStep>> _stepsFor(
    RequestType type,
    Map<String, dynamic> row,
  ) async {
    final values = evalValues(
      row,
      uid: user.id,
      fieldTypes: await client.fieldsOf(type.model),
    );
    return [
      for (final button in await _approvalButtons(type.model))
        if (button.visibleFor(values))
          ApprovalStep(
            label: button.label,
            action: button.isAction ? button.name : null,
            method: button.isObject ? button.name : null,
            confirm: button.confirm,
            isTurn: _isTurnButton(button, type.turnField ?? type.stateField),
          ),
    ];
  }

  Future<RequestSummary> _requestSummary(
    RequestType type,
    Map<String, dynamic> row, {
    bool withSteps = false,
  }) async {
    String? m2o(String? field) =>
        field == null ? null : Choice.fromMany2one(row[field])?.name;
    final state = row[type.stateField];
    // a stage (many2one) or a state (selection)
    final stage = Choice.fromMany2one(state);
    final number = row[type.sequenceField];
    final description = type.descriptionField == null
        ? null
        : row[type.descriptionField];
    return RequestSummary(
      model: type.model,
      id: (row['id'] as num).toInt(),
      number:
          Choice.fromMany2one(number)?.name ??
          _s(number) ??
          '${tr(type.label)} ${row['id']}',
      status:
          stage?.name ??
          await _selectionLabel(type.model, type.stateField, state),
      statusKey: stage == null ? '${state ?? ''}' : 'stage_${stage.id}',
      description: description is String && description.contains('<')
          ? _s(_plainText(description))
          : (Choice.fromMany2one(description)?.name ?? _s(description)),
      assignedToMe:
          type.assigneeField != null &&
          Choice.fromMany2one(row[type.assigneeField])?.id == user.id,
      amount: type.amountField == null ? null : _d(row[type.amountField]),
      currency: m2o(type.currencyField),
      requester: m2o(type.ownerField),
      customer: m2o(type.customerField),
      date: type.dateField == null
          ? null
          : OdooClient.parseDateTime(row[type.dateField]),
      waitingSince: OdooClient.parseDateTime(row['write_date']),
      steps: withSteps ? await _stepsFor(type, row) : const [],
    );
  }

  /// Reads records with the fields their buttons need.
  /// Small batches: one failing record must not hide the others.
  Future<List<Map<String, dynamic>>> _readWithFlags(
    RequestType type,
    List<int> ids,
  ) async {
    final fields = await _requestReadFields(type);
    final rows = <Map<String, dynamic>>[];
    // small batches: approval flags are computed by Odoo for each record
    const batch = 20;
    for (var i = 0; i < ids.length; i += batch) {
      final end = i + batch > ids.length ? ids.length : i + batch;
      final chunk = ids.sublist(i, end);
      try {
        rows.addAll(await client.read(type.model, chunk, fields));
      } on OdooException catch (error) {
        // a slow or unreachable server: retrying record by record would only
        // make it slower
        if (error.isSessionExpired || error.type == OdooErrorType.network) {
          rethrow;
        }
        for (final id in chunk) {
          try {
            rows.addAll(await client.read(type.model, [id], fields));
          } on OdooException catch (inner) {
            if (inner.isSessionExpired) rethrow;
          }
        }
      }
    }
    return rows;
  }

  @override
  Future<List<RequestSummary>> requests({
    RequestBox box = RequestBox.waiting,
    String? model,
    String search = '',
  }) async {
    final types = [
      for (final type in await availableRequestTypes())
        if (model == null || type.model == model) type,
    ];
    final result = <RequestSummary>[];
    // the models are read at the same time
    final lists = await Future.wait([
      for (final type in types)
        _requestsOf(type, box, search).catchError((Object error) {
          // a model the user cannot read is left out, the others still show
          if (error is! OdooException ||
              error.isSessionExpired ||
              model != null) {
            throw error;
          }
          return <RequestSummary>[];
        }),
    ]);
    for (final list in lists) {
      result.addAll(list);
    }
    result.sort(
      (a, b) => box == RequestBox.waiting
          ? (a.waitingSince ?? DateTime(2000)).compareTo(
              b.waitingSince ?? DateTime(2000),
            )
          : (b.date ?? DateTime(2000)).compareTo(a.date ?? DateTime(2000)),
    );
    return result;
  }

  Future<List<RequestSummary>> _requestsOf(
    RequestType type,
    RequestBox box, [
    String search = '',
  ]) async {
    if (box != RequestBox.waiting) {
      final query = search.trim();
      final searchable = query.isEmpty
          ? const <String>[]
          : await client.existingFields(type.model, [
              type.sequenceField,
              ?type.descriptionField,
              ?type.customerField,
            ]);
      final rows = await client.searchRead(
        type.model,
        domain: [
          if (box == RequestBox.mine) [type.ownerUserPath, '=', user.id],
          // every record the user can see: Odoo's record rules decide
          for (var i = 1; i < searchable.length; i++) '|',
          for (final field in searchable) [field, 'ilike', query],
        ],
        fields: await _shownFields(type),
        order: 'write_date desc, id desc',
        limit: box == RequestBox.all ? 80 : 60,
      );
      return [for (final row in rows) await _requestSummary(type, row)];
    }
    // no button of the user's turn on this form (his groups): only the
    // records assigned to him can wait for him
    final turnField = type.turnField ?? type.stateField;
    final hasTurn = (await _approvalButtons(type.model))
        .any((b) => _isTurnButton(b, turnField));
    if (!hasTurn && type.assigneeField == null) return const [];
    final open =
        type.openDomain ??
        [
          // open records, and the user's own drafts (SUBMIT)
          '|',
          [type.stateField, 'not in', type.closedStates],
          '&',
          [type.stateField, '=', 'draft'],
          [type.ownerUserPath, '=', user.id],
        ];
    final ids = await client.callKw(
      type.model,
      'search',
      args: [
        hasTurn
            ? open
            : [
                ...open,
                [type.assigneeField, '=', user.id],
              ],
      ],
      // the most recent ones; the list is shown oldest first
      kwargs: {'limit': type.candidateLimit, 'order': 'write_date desc'},
    );
    final rows = await _readWithFlags(
      type,
      (ids as List).map((e) => (e as num).toInt()).toList(),
    );
    final result = <RequestSummary>[];
    for (final row in rows) {
      final summary = await _requestSummary(type, row, withSteps: true);
      if (summary.turnSteps.isNotEmpty || summary.assignedToMe) {
        result.add(summary);
      }
    }
    return result;
  }

  @override
  Future<List<RequestSummary>> findRequests(String text) async {
    final query = text.trim();
    if (query.isEmpty) return const [];
    final result = <RequestSummary>[];
    for (final type in await availableRequestTypes()) {
      try {
        final searchable = await client.existingFields(type.model, [
          type.sequenceField,
          ?type.descriptionField,
          ?type.customerField,
        ]);
        if (searchable.isEmpty) continue;
        final rows = await client.searchRead(
          type.model,
          domain: [
            for (var i = 1; i < searchable.length; i++) '|',
            for (final field in searchable) [field, 'ilike', query],
          ],
          fields: await _shownFields(type),
          order: 'id desc',
          limit: 8,
        );
        for (final row in rows) {
          result.add(await _requestSummary(type, row));
        }
      } on OdooException catch (error) {
        // a model the user cannot read is left out
        if (error.isSessionExpired) rethrow;
      }
    }
    result.sort(
      (a, b) => (b.date ?? DateTime(2000)).compareTo(a.date ?? DateTime(2000)),
    );
    return result;
  }

  static String _plainText(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .trim();

  /// A field value as text, by its Odoo type; null when empty.
  Future<String?> _factValue(
    String model,
    String field,
    Map<String, dynamic> row,
    Map<String, dynamic> types, {
    String? currency,
  }) async {
    final value = row[field];
    if (value == null || value == false) return null;
    switch ((types[field] as Map?)?['type']) {
      case 'many2one':
        return Choice.fromMany2one(value)?.name;
      case 'selection':
        return _selectionLabel(model, field, value);
      case 'date':
      case 'datetime':
        final date = OdooClient.parseDateTime(value);
        return date == null ? null : OdooClient.toOdooDate(date);
      case 'float':
      case 'monetary':
        if (value is! num || value == 0) return null;
        // rates and percentages are not amounts
        if (RegExp(r'percent|rate|ratio').hasMatch(field)) {
          return '${value.toStringAsFixed(2)}%';
        }
        // money, or a plain number (days, results...)
        final money =
            (types[field] as Map?)?['type'] == 'monetary' ||
            RegExp(r'amount|price|pricing|cost|total|value|payment')
                .hasMatch(field);
        if (money) return formatAmount(value, currency);
        return value == value.roundToDouble()
            ? value.toStringAsFixed(0)
            : value.toStringAsFixed(2);
      case 'integer':
        return value is num && value != 0 ? '$value' : null;
      case 'boolean':
        return value == true ? tr('Yes') : null;
      case 'many2many':
      case 'one2many':
        return null;
    }
    final text = _s(value);
    return text;
  }

  @override
  Future<RequestDetail> request(String model, int id) async {
    final type = requestTypeOf(model);
    if (type == null) throw OdooException('Unknown request type $model');
    final extra = [for (final (field, _) in type.detailFields) field];
    final fields = {
      ...await _requestReadFields(type),
      ...await client.existingFields(model, extra),
    }.toList();
    final rows = await client.read(model, [id], fields);
    if (rows.isEmpty) {
      throw OdooException(
        tr('This request does not exist or you cannot open it.'),
      );
    }
    final row = rows.first;
    final types = await client.fieldsOf(model);
    final summary = await _requestSummary(type, row, withSteps: true);
    String? m2o(String? field) =>
        field == null ? null : Choice.fromMany2one(row[field])?.name;
    final facts = <(String, String)>[];
    void add(String label, String? value) {
      if (value == null || value.isEmpty) return;
      // one row per label (beneficiary profile or partner)
      if (facts.any((f) => f.$1 == label)) return;
      facts.add((label, value));
    }

    add(tr(type.ownerLabel), summary.requester);
    if (type.customerField != type.leadField) {
      add(tr(type.customerLabel), summary.customer);
    }
    add(tr('Lead'), m2o(type.leadField));
    add(tr('Unit'), m2o(type.unitField));
    for (final (field, label) in type.detailFields) {
      if (!row.containsKey(field)) continue;
      add(
        tr(label),
        await _factValue(model, field, row, types, currency: summary.currency),
      );
    }
    if (summary.date != null) {
      add(tr(type.dateLabel), OdooClient.toOdooDate(summary.date!));
    }
    return RequestDetail(
      summary: summary,
      facts: facts,
      history: await _history(model, id),
      leadId: type.leadField == null
          ? null
          : Choice.fromMany2one(row[type.leadField])?.id,
      unitId: type.unitField == null
          ? null
          : Choice.fromMany2one(row[type.unitField])?.id,
    );
  }

  /// The request's chatter: comments of each approval step and status changes.
  Future<List<TimelineEntry>> _history(String model, int id) async {
    final List<Map<String, dynamic>> messages;
    try {
      messages = await client.searchRead(
        'mail.message',
        domain: [
          ['model', '=', model],
          ['res_id', '=', id],
          [
            'message_type',
            'in',
            ['comment', 'notification'],
          ],
        ],
        fields: ['body', 'author_id', 'date', 'tracking_value_ids'],
        order: 'date desc, id desc',
        limit: 40,
      );
    } on OdooException catch (error) {
      if (error.isSessionExpired) rethrow;
      return const [];
    }
    final trackingIds = [
      for (final m in messages) ..._ids(m['tracking_value_ids']),
    ];
    final tracking = <int, Map<String, dynamic>>{};
    if (trackingIds.isNotEmpty) {
      try {
        for (final row in await client.read(
          'mail.tracking.value',
          trackingIds,
          ['field_id', 'old_value_char', 'new_value_char'],
        )) {
          tracking[(row['id'] as num).toInt()] = row;
        }
      } on OdooException catch (error) {
        if (error.isSessionExpired) rethrow;
      }
    }
    final entries = <TimelineEntry>[];
    for (final message in messages) {
      final when = OdooClient.parseDateTime(message['date']) ?? DateTime.now();
      final author = Choice.fromMany2one(message['author_id'])?.name;
      for (final trackingId in _ids(message['tracking_value_ids'])) {
        final change = tracking[trackingId];
        if (change == null) continue;
        final field = Choice.fromMany2one(change['field_id'])?.name ?? '';
        if (!field.toLowerCase().contains('status')) continue;
        entries.add(
          TimelineEntry(
            kind: TimelineKind.stage,
            title: tr('Status: {from} → {to}', {
              'from': _s(change['old_value_char']) ?? '-',
              'to': _s(change['new_value_char']) ?? '-',
            }),
            when: when,
            user: author,
          ),
        );
      }
      final body = _plainText('${message['body'] ?? ''}');
      if (body.isNotEmpty) {
        entries.add(
          TimelineEntry(
            kind: TimelineKind.action,
            title: author ?? tr('Note'),
            when: when,
            note: body,
          ),
        );
      }
    }
    return entries;
  }

  @override
  Future<ApprovalForm> approvalForm(
    String model,
    int id,
    ApprovalStep step,
  ) async {
    if (!step.isWizard) {
      return ApprovalForm(
        wizardModel: '',
        commentField: null,
        direct: true,
        confirm: step.confirm,
        methods: {'': step.method!},
      );
    }
    final action = await client.loadAction(step.action!);
    final wizard = '${action['res_model']}';
    final viewId = (action['views'] as List? ?? const [])
        .whereType<List>()
        .where((v) => v.length > 1 && v[1] == 'form')
        .map((v) => v[0])
        .firstOrNull;
    final views = await client.callKw(
      wizard,
      'get_views',
      kwargs: {
        'views': [
          [viewId is num ? viewId : false, 'form'],
        ],
      },
    );
    final arch = '${((views as Map)['views'] as Map)['form']['arch']}';
    final fields = await client.fieldsOf(wizard);

    final methods = <String, String>{};
    for (final match in RegExp(r'<button\b([^>]*)>').allMatches(arch)) {
      final attrs = match.group(1)!;
      String? attr(String name) =>
          RegExp('$name="([^"]*)"').firstMatch(attrs)?.group(1);
      if (attr('type') != 'object' || attr('name') == null) continue;
      final key =
          RegExp(r"action_type\s*!=\s*'(\w+)'")
              .firstMatch(attr('invisible') ?? '')
              ?.group(1) ??
          '';
      methods.putIfAbsent(key, () => attr('name')!);
    }

    String? commentField;
    for (final entry in fields.entries) {
      final type = (entry.value as Map)['type'];
      if (type == 'text' &&
          (commentField == null || entry.key.contains('comment'))) {
        commentField = entry.key;
      }
    }
    // always ("1"), or for a decision ("action_type == 'reject'")
    final commentRule = commentField == null
        ? null
        : RegExp('<field name="$commentField"[^>]*required="([^"]*)"')
              .firstMatch(arch)
              ?.group(1);
    final commentRequired = const {'1', 'True', 'true'}.contains(commentRule);

    final actionTypes = fields.containsKey('action_type')
        ? (await _selection(
            wizard,
            'action_type',
          )).where((o) => methods.containsKey(o.value)).toList()
        : const <SelectionOption>[];

    // required fields of the wizard the app does not ask for: if Odoo gives
    // them no default, the step is finished on the website
    final handled = {?commentField, 'action_type', 'send_back_to'};
    final required = <String>{};
    for (final match in RegExp(r'<field\b([^>]*?)/?>').allMatches(arch)) {
      final attrs = match.group(1)!;
      final name = RegExp(r'name="(\w+)"').firstMatch(attrs)?.group(1);
      if (name == null || handled.contains(name)) continue;
      bool flag(String attr) => RegExp('$attr="(1|True|true)"').hasMatch(attrs);
      if (flag('invisible') || flag('readonly')) continue;
      if (flag('required') || (fields[name] as Map?)?['required'] == true) {
        required.add(name);
      }
    }
    var needsOdoo = false;
    if (required.isNotEmpty) {
      try {
        final defaults = await client.callKw(
          wizard,
          'default_get',
          args: [required.toList()],
          context: {
            'active_id': id,
            'active_ids': [id],
            'active_model': model,
          },
        );
        needsOdoo = required.any((field) {
          final value = (defaults as Map)[field];
          return value == null || value == false || value == '';
        });
      } on OdooException catch (error) {
        if (error.isSessionExpired) rethrow;
        needsOdoo = true;
      }
    }
    return ApprovalForm(
      needsOdoo: needsOdoo,
      wizardModel: wizard,
      commentField: commentField,
      methods: methods,
      actionTypes: actionTypes,
      sendBackOptions: fields.containsKey('send_back_to')
          ? await _selection(wizard, 'send_back_to')
          : const [],
      commentRequired: commentRequired,
      commentRequiredFor: {
        for (final option in actionTypes)
          if (formCondition(commentRule, {'action_type': option.value}))
            option.value,
      },
    );
  }

  @override
  Future<bool> runApproval(
    String model,
    int id,
    ApprovalForm form, {
    required String actionType,
    String comment = '',
    String? sendBackTo,
  }) async {
    final method = form.methods[actionType] ?? form.methods[''];
    if (method == null) {
      throw OdooException(tr('This action is not available.'));
    }
    if (form.direct) {
      final result = await client.callKw(
        model,
        method,
        args: [
          [id],
        ],
      );
      // the button opened something (a wizard, a report): finish it in Odoo
      return !(result is Map &&
          result['type'] is String &&
          result['type'] != 'ir.actions.act_window_close' &&
          result['tag'] != 'reload');
    }
    final context = {
      'active_id': id,
      'active_ids': [id],
      'active_model': model,
    };
    final values = <String, dynamic>{
      if (form.commentField != null) form.commentField!: comment,
      if (form.actionTypes.isNotEmpty) 'action_type': actionType,
      if (sendBackTo != null && form.sendBackOptions.isNotEmpty)
        'send_back_to': sendBackTo,
    };
    final wizardId = await client.create(
      form.wizardModel,
      values,
      context: context,
    );
    await client.callKw(
      form.wizardModel,
      method,
      args: [
        [wizardId],
      ],
      context: context,
    );
    return true;
  }

  // ------------------------------------------------------------------ reports

  /// Counts of [model] records grouped by [field] (many2one or selection).
  /// Like [_group]; when Odoo fails to group (a custom field breaks
  /// read_group on some databases), counts each selection value instead.
  Future<List<ReportBar>> _groupOrCount(
    String model,
    List<dynamic> domain,
    String field,
  ) async {
    try {
      return await _group(model, domain, field);
    } on OdooException catch (error) {
      if (error.isSessionExpired || error.type == OdooErrorType.network) {
        rethrow;
      }
      final bars = <ReportBar>[];
      for (final option in await _selection(model, field)) {
        final count = await client.searchCount(model, [
          ...domain,
          [field, '=', option.value],
        ]);
        if (count > 0) {
          bars.add(ReportBar(option.label, count, key: option.value));
        }
      }
      return bars;
    }
  }

  Future<List<ReportBar>> _group(
    String model,
    List<dynamic> domain,
    String field, {
    bool byCount = false,
  }) async {
    final fields = await client.fieldsOf(model);
    if (fields.isEmpty || !fields.containsKey(field)) return const [];
    final groups = await client.callKw(
      model,
      'read_group',
      kwargs: {
        'domain': domain,
        'fields': [field],
        'groupby': [field],
        'lazy': true,
      },
    );
    final bars = <ReportBar>[];
    for (final raw in (groups as List)) {
      final group = raw as Map;
      final count = ((group['${field}_count'] ?? group['__count'] ?? 0) as num)
          .toInt();
      final value = group[field];
      final choice = Choice.fromMany2one(value);
      final label =
          choice?.name ??
          (value is String
              ? await _selectionLabel(model, field, value)
              : tr('Not set'));
      bars.add(
        ReportBar(
          label,
          count,
          key: value is String ? value : choice?.id.toString(),
        ),
      );
    }
    if (byCount) bars.sort((a, b) => b.value.compareTo(a.value));
    return bars;
  }

  @override
  Future<ReportData> reports({
    ReportPeriod period = ReportPeriod.month,
    LeadScope scope = LeadScope.mine,
  }) async {
    final start = OdooClient.toOdooDateTime(reportStart(period));
    final leadScope = _scopeDomain(scope);
    final pipeline = await _group('crm.lead', [...leadScope], 'stage_id');
    final created = [
      ...leadScope,
      ['create_date', '>=', start],
    ];
    final bySource = await _group(
      'crm.lead',
      created,
      'source_id',
      byCount: true,
    );
    final bySalesperson = scope == LeadScope.all
        ? (await _group(
            'crm.lead',
            created,
            'user_id',
            byCount: true,
          )).take(10).toList()
        : const <ReportBar>[];
    final activities = await _group(
      'crm.activity.history',
      [
        ['is_done', '=', true],
        ['done_date', '>=', start],
        if (scope == LeadScope.mine) ['user_id', '=', user.id],
      ],
      'activity_type_id',
      byCount: true,
    );
    final units = await _groupOrCount('product.template', [
      ['is_property', '=', true],
    ], 'state');
    var reservations = 0;
    final reservationFields = await client.fieldsOf('unit.reservation');
    if (reservationFields.containsKey('date')) {
      reservations = await client.searchCount('unit.reservation', [
        ['date', '>=', OdooClient.toOdooDate(reportStart(period))],
        if (scope == LeadScope.mine && reservationFields.containsKey('user_id'))
          ['user_id', '=', user.id],
      ]);
    }
    return ReportData(
      newLeads: bySource.fold(0, (sum, bar) => sum + bar.value),
      doneActivities: activities.fold(0, (sum, bar) => sum + bar.value),
      reservations: reservations,
      pipeline: pipeline,
      activitiesByType: activities,
      leadsBySource: bySource,
      leadsBySalesperson: bySalesperson,
      unitsByStatus: units,
    );
  }

  // ------------------------------------------------------------------ units

  static const _unitFields = [
    'name',
    'code',
    'state',
    'building_area',
    'pricing',
    'meter_price',
    'floor_id',
    'floor',
    'building_id',
    'project_id',
    'ptype',
  ];

  Unit _unit(Map<String, dynamic> row) {
    final floor = Choice.fromMany2one(row['floor_id']);
    return Unit(
      id: (row['id'] as num).toInt(),
      code: _s(row['code']) ?? '${row['name']}',
      status: unitStatusFrom(row['state'] as String?),
      area: _d(row['building_area']),
      price: _d(row['pricing']),
      meterPrice: _d(row['meter_price']),
      floor: floor?.name ?? _s(row['floor']),
      floorSequence: floorRank(floor?.name ?? _s(row['floor'])),
      building: Choice.fromMany2one(row['building_id'])?.name,
      buildingId: Choice.fromMany2one(row['building_id'])?.id,
      project: Choice.fromMany2one(row['project_id'])?.name,
      projectId: Choice.fromMany2one(row['project_id'])?.id,
      type: Choice.fromMany2one(row['ptype'])?.name,
    );
  }

  @override
  Future<List<Choice>> projects() =>
      _choices('project.interest', order: 'name');

  @override
  Future<int?> defaultProjectId() async {
    final rows = await client.read('res.users', [user.id], ['project_id']);
    return rows.isEmpty
        ? null
        : Choice.fromMany2one(rows.first['project_id'])?.id;
  }

  @override
  Future<List<Choice>> buildings({int? projectId}) => _choices(
    'building',
    domain: [
      if (projectId != null) ['project_id', '=', projectId],
    ],
    order: 'name',
  );

  @override
  Future<List<Unit>> units({int? projectId, int? buildingId}) async {
    final rows = await client.searchRead(
      'product.template',
      domain: [
        ['is_property', '=', true],
        // the unit's project is the project of its building (related, not stored)
        if (buildingId != null) ['building_id', '=', buildingId],
        if (buildingId == null && projectId != null)
          ['building_id.project_id', '=', projectId],
      ],
      fields: _unitFields,
      order: 'code',
      limit: 1000,
    );
    return rows.map(_unit).toList();
  }

  @override
  Future<List<Unit>> findUnits(String text) async {
    final query = text.trim();
    if (query.isEmpty) return const [];
    final rows = await client.searchRead(
      'product.template',
      domain: [
        ['is_property', '=', true],
        '|',
        ['code', 'ilike', query],
        ['name', 'ilike', query],
      ],
      fields: _unitFields,
      order: 'code',
      limit: 15,
    );
    return rows.map(_unit).toList();
  }

  @override
  Future<Unit> unit(int id) async {
    final rows = await client.read('product.template', [id], _unitFields);
    if (rows.isEmpty) {
      throw OdooException(
        tr('This unit does not exist.'),
        type: OdooErrorType.notFound,
      );
    }
    return _unit(rows.first);
  }

  @override
  Future<String?> unitDiagram(int id) async {
    final rows = await client.read('product.template', [id], ['unit_diagram']);
    return rows.isEmpty ? null : _s(rows.first['unit_diagram']);
  }

  // ------------------------------------------------------------------ forms

  final Map<String, Future<FormLayout?>> _formLayouts = {};

  @override
  Future<FormLayout?> formLayout(String model, {int? viewId}) =>
      _formLayouts['$model/$viewId'] ??= () async {
        try {
          final v = viewId == null
              ? await view(model, 'form')
              : await _viewById(model, viewId);
          if (v.arch.isEmpty) return null;
          final fields =
              v.fieldsByModel[model] ??
              {
                for (final e in (await client.fieldsOf(model)).entries)
                  e.key: Map<String, dynamic>.from(e.value as Map),
              };
          return parseFormLayout(
            model,
            v.arch,
            fields,
            subFields: {
              for (final e in v.fieldsByModel.entries)
                if (e.key != model) e.key: e.value,
            },
          );
        } on OdooException catch (error) {
          _formLayouts.remove('$model/$viewId');
          if (error.isSessionExpired || error.type == OdooErrorType.network) {
            rethrow;
          }
          return null;
        }
      }();

  /// A form view by its id (wizards open their own form).
  Future<OdooView> _viewById(String model, int viewId) async {
    final result = await client.callKw(
      model,
      'get_views',
      kwargs: {
        'views': [
          [viewId, 'form'],
        ],
      },
    );
    final view = ((result as Map)['views'] as Map)['form'] as Map;
    return OdooView(
      buttons: parseViewButtons('${view['arch']}'),
      arch: '${view['arch']}',
      fieldsByModel: _fieldsByModel(result['models']),
    );
  }

  Future<Map<String, dynamic>> _onchange(
    FormLayout layout,
    List<int> ids,
    Map<String, dynamic> values,
    List<String> changed, [
    Map<String, dynamic> context = const {},
  ]) async {
    final result = await client.callKw(
      layout.model,
      'onchange',
      args: [ids, values, changed, formSpec(layout)],
      // files as their size, like the web client: not their content
      context: {'bin_size': true, ...context},
    );
    final value = result is Map ? result['value'] : null;
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  @override
  Future<Map<String, dynamic>> formDefaults(
    FormLayout layout, {
    Map<String, dynamic> context = const {},
  }) => _onchange(layout, const [], const {}, const [], context);

  @override
  Future<Map<String, dynamic>> formOnchange(
    FormLayout layout,
    FormValues values,
    String field, {
    Map<String, dynamic> context = const {},
  }) => _onchange(
    layout,
    [?values.id],
    values.toServer(only: values.fieldsWithoutFiles),
    [field],
    context,
  );

  @override
  Future<Map<String, dynamic>> formRead(FormLayout layout, int id) async {
    final rows = await client.callKw(
      layout.model,
      'web_read',
      args: [
        [id],
        formSpec(layout),
      ],
      // files as their size, like the web client: a form with videos or
      // scans opens at once instead of downloading them all
      context: const {'bin_size': true},
    );
    if (rows is! List || rows.isEmpty) {
      throw OdooException(
        tr('This record does not exist or you cannot open it.'),
      );
    }
    return Map<String, dynamic>.from(rows.first as Map);
  }

  @override
  Future<int> formSave(
    FormLayout layout,
    FormValues values, {
    Map<String, dynamic> context = const {},
  }) async {
    // a new record sends all its values, an existing one what changed;
    // fields the form shows read-only are left to Odoo
    final vals = values.toServer(
      only: values.savableFields(
        user.id,
        values.id == null ? values.values.keys : values.dirty,
      ),
    );
    final result = await client.callKw(
      layout.model,
      'web_save',
      args: [
        [?values.id],
        vals,
        <String, dynamic>{},
      ],
      context: context.isEmpty ? null : context,
    );
    if (result is List && result.isNotEmpty && result.first is Map) {
      return ((result.first as Map)['id'] as num).toInt();
    }
    if (values.id != null) return values.id!;
    throw OdooException(tr('Odoo did not return the new record.'));
  }

  @override
  Future<List<Choice>> nameSearch(
    String model,
    String text, {
    List<dynamic> domain = const [],
  }) async {
    final result = await client.callKw(
      model,
      'name_search',
      // by position: the domain is called "args" in Odoo 18, "domain" in 19
      args: [text, domain],
      kwargs: {'limit': 40},
    );
    return [
      for (final row in result as List? ?? const [])
        if (Choice.fromMany2one(row) != null) Choice.fromMany2one(row)!,
    ];
  }

  /// The names a button's or an action's python reads.
  Map<String, Object?> _actionNames(
    String model,
    int id,
    Map<String, Object?> values,
    Map<String, dynamic> context,
  ) => {
    ...values,
    'active_id': context['active_id'] ?? id,
    'active_ids': context['active_ids'] ?? [id],
    'active_model': context['active_model'] ?? model,
    'uid': user.id,
    'context': context,
  };

  /// An action with its context and domain evaluated (they are often python).
  Map<String, dynamic> _normalizedAction(
    Map<String, dynamic> action,
    Map<String, Object?> names,
    Map<String, dynamic> context,
  ) => {
    ...action,
    'context': {...context, ...evalContextValue(action['context'], names)},
    'domain': evalDomainValue(action['domain'], names),
  };

  @override
  Future<Map<String, dynamic>?> runButton(
    String model,
    int id,
    ViewButton button,
    Map<String, Object?> values, {
    Map<String, dynamic>? context,
  }) async {
    final base =
        context ??
        {
          'active_id': id,
          'active_ids': [id],
          'active_model': model,
        };
    final names = _actionNames(model, id, values, base);
    final ctx = {...base, ...evalContextValue(button.context, names)};
    if (button.isObject) {
      final result = await client.callKw(
        model,
        button.name,
        args: [
          [id],
        ],
        context: ctx,
      );
      return result is Map && result['type'] is String
          ? _normalizedAction(Map<String, dynamic>.from(result), names, ctx)
          : null;
    }
    final action = await client.loadAction(button.name);
    return _normalizedAction(action, names, ctx);
  }

  @override
  Future<List<Choice>> actionRecords(Map<String, dynamic> action) async {
    final model = action['res_model'];
    if (model is! String) return const [];
    final rows = await client.searchRead(
      model,
      domain: action['domain'] as List? ?? const [],
      fields: ['display_name'],
      limit: 80,
    );
    return [
      for (final row in rows)
        Choice((row['id'] as num).toInt(), '${row['display_name']}'),
    ];
  }

  @override
  Future<void> postNote(String model, int id, String text) =>
      _note(model, id, text, type: 'comment');

  Future<void> _note(
    String model,
    int id,
    String text, {
    required String type,
  }) async {
    await client.callKw(
      model,
      'message_post',
      args: [
        [id],
      ],
      kwargs: {
        'body': text,
        'message_type': type,
        'subtype_xmlid': 'mail.mt_note',
      },
    );
  }

  // ----------------------------------- phone calls of a ticket or a lead

  /// The calls of each model: margins_ticket_calls, margins_lead_calls.
  static const _callModels = {
    'helpdesk.ticket': 'helpdesk.ticket.call',
    'crm.lead': 'crm.lead.call',
  };

  /// The call log of this model is installed.
  Future<bool> _hasCallLog(String model) async {
    final calls = _callModels[model];
    return calls != null && await client.hasModel(calls);
  }

  @override
  Future<CustomerCalls> customerCalls(String model, int id) async {
    if (!await _hasCallLog(model)) {
      return CustomerCalls(numbers: await _customerNumbers(model, id));
    }
    final result = await client.callKw(
      model,
      'get_phone_calls',
      args: [
        [id],
      ],
    );
    if (result is! Map) return const CustomerCalls();
    final kinds = NumberKind.values.asNameMap();
    return CustomerCalls(
      numbers: [
        for (final n in result['numbers'] as List? ?? const [])
          if (n is Map)
            for (final number in dialableNumbers('${n['number']}'))
              (kinds[n['kind']] ?? NumberKind.phone, number),
      ],
      count: (result['count'] as num?)?.toInt() ?? 0,
      totalSeconds: (result['total_duration'] as num?)?.toInt() ?? 0,
      calls: [
        for (final c in result['calls'] as List? ?? const [])
          if (c is Map)
            LoggedCall(
              model: model,
              recordId: id,
              number: '${c['phone']}',
              start:
                  OdooClient.parseDateTime(c['start_date']) ?? DateTime.now(),
              seconds: (c['duration'] as num?)?.toInt() ?? 0,
              answered: c['result'] == 'answered',
              manual: c['source'] == 'manual',
              reference: 'odoo-${c['id']}',
              user: _s(c['user']),
            ),
      ],
    );
  }

  /// Without the module: the record's numbers, then its customer's.
  Future<List<(NumberKind, String)>> _customerNumbers(
    String model,
    int id,
  ) async {
    final isLead = model == 'crm.lead';
    final rows = await client.read(
      model,
      [id],
      [
        'phone',
        if (isLead) ...['phone2', 'phone3', 'mobile'],
        'partner_id',
      ],
    );
    if (rows.isEmpty) return const [];
    final partnerId = Choice.fromMany2one(rows.first['partner_id'])?.id;
    var partner = const <String, dynamic>{};
    if (partnerId != null) {
      try {
        final partners = await client.read(
          'res.partner',
          [partnerId],
          ['mobile', 'phone'],
        );
        if (partners.isNotEmpty) partner = partners.first;
      } on OdooException catch (error) {
        // no right on the contact: the record's own numbers only
        if (error.isSessionExpired) rethrow;
      }
    }
    final numbers = <(NumberKind, String)>[];
    final seen = <String>{};
    void add(NumberKind kind, Object? text) {
      for (final number in dialableNumbers(_s(text))) {
        final digits = number.replaceAll('+', '');
        final key = digits.length > 10
            ? digits.substring(digits.length - 10)
            : digits;
        if (seen.add(key)) numbers.add((kind, number));
      }
    }

    final row = rows.first;
    add(isLead ? NumberKind.lead : NumberKind.ticket, row['phone']);
    if (isLead) {
      add(NumberKind.phone2, row['phone2']);
      add(NumberKind.phone3, row['phone3']);
      add(NumberKind.mobile, row['mobile']);
    }
    add(NumberKind.mobile, partner['mobile']);
    add(NumberKind.phone, partner['phone']);
    return numbers;
  }

  @override
  Future<void> logCalls(String model, int id, List<LoggedCall> calls) async {
    if (!await _hasCallLog(model)) {
      // the module is not on this server yet: a note in the chatter
      for (final call in calls) {
        final values = {
          'phone': call.number,
          'when': appDateFormat('d MMM y, HH:mm').format(call.start),
          'duration': formatCallTime(call.seconds),
        };
        // not a comment: Odoo keeps a salesperson's last comment on a lead as
        // its feedback (crm_lead_custom)
        await _note(
          model,
          id,
          call.answered
              ? tr(
                  'Phone call to {phone} on {when}, duration {duration}.',
                  values,
                )
              : tr('Phone call to {phone} on {when}, no answer.', values),
          type: 'notification',
        );
      }
      return;
    }
    await client.callKw(
      model,
      'log_phone_calls',
      args: [
        [id],
        [
          for (final call in calls)
            {
              'phone': call.number,
              'start_date': OdooClient.toOdooDateTime(call.start),
              'duration': call.seconds,
              'answered': call.answered,
              'source': call.manual ? 'manual' : 'phone',
              'client_ref': call.reference,
            },
        ],
      ],
      kwargs: {'device_now': OdooClient.toOdooDateTime(DateTime.now())},
    );
  }

  @override
  Future<List<Attachment>> recordAttachments(String model, int id) async {
    final rows = await client.searchRead(
      'ir.attachment',
      domain: [
        ['res_model', '=', model],
        ['res_id', '=', id],
      ],
      fields: ['name', 'mimetype', 'file_size'],
      order: 'id desc',
      limit: 100,
    );
    return [
      for (final row in rows)
        Attachment(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          mimetype: _s(row['mimetype']),
          size: (row['file_size'] as num?)?.toInt(),
        ),
    ];
  }

  @override
  Future<OdooFile> attachmentFile(int id) =>
      client.downloadFile('/web/content/$id');

  @override
  Future<List<int>> reportPdf(Map<String, dynamic> action, int id) {
    final context = action['context'];
    final ids = context is Map && context['active_ids'] is List
        ? context['active_ids'] as List
        : [id];
    return client.download(
      '/report/pdf/${action['report_name']}/${ids.join(',')}',
    );
  }

  @override
  Future<bool> canWrite(String model) async =>
      await _sees(model) && await _can(model, 'write');

  // ------------------------------------------------------------- inbox

  /// The phone notifications of the user, kept by margins_app_notifications.
  /// Without the module the inbox is the one of Discuss (`mail.message`), which
  /// stays empty for the users Odoo notifies by email.
  static const _notices = 'margins.app.notification';

  Future<Map<String, dynamic>> _appList({
    required bool unread,
    required int limit,
  }) async => Map<String, dynamic>.from(
    await client.callKw(
      _notices,
      'app_list',
      kwargs: {'unread': unread, 'limit': limit},
    ) as Map,
  );

  /// The notifications of a list that are read, or not read yet.
  List<InboxMessage> _noticesOf(
    Map<String, dynamic> list, {
    bool read = false,
  }) => [
    for (final item in (list['items'] as List).cast<Map>())
      if ((item['is_read'] == true) == read)
        InboxMessage(
          id: _id(item['message_id']),
          noticeId: _id(item['id']),
          notice: NoticeKind.of(_s(item['kind'])),
          title: _s(item['title']),
          body: _s(item['body']) ?? '',
          model: _s(item['model']),
          resId: _id(item['res_id']),
          date: OdooClient.parseDateTime(item['date']) ?? DateTime.now(),
          author: _s(item['author']),
        ),
  ];

  static int? _countOf(dynamic result) => result is num ? result.toInt() : null;

  @override
  Future<List<InboxMessage>> inbox({bool unread = true}) async {
    if (await client.hasModel(_notices)) {
      return _noticesOf(
        await _appList(unread: unread, limit: 60),
        read: !unread,
      );
    }
    // needaction: the user's notifications not read yet; false: the read
    // ones (Odoo's History)
    final rows = await client.searchRead(
      'mail.message',
      domain: [
        ['needaction', '=', unread],
      ],
      fields: [
        'body',
        'author_id',
        'date',
        'model',
        'res_id',
        'record_name',
        'subject',
        'message_type',
        'attachment_ids',
        'subtype_id',
      ],
      order: 'id desc',
      limit: 60,
    );
    return [
      for (final row in rows)
        InboxMessage(
          id: (row['id'] as num).toInt(),
          date: OdooClient.parseDateTime(row['date']) ?? DateTime.now(),
          author: Choice.fromMany2one(row['author_id'])?.name,
          body: () {
            final text = _plainText('${row['body'] ?? ''}');
            // a notice without text: its kind (Stage changed, Note...)
            return text.isNotEmpty
                ? text
                : Choice.fromMany2one(row['subtype_id'])?.name ?? '';
          }(),
          subject: _s(row['subject']),
          model: _s(row['model']),
          resId: _id(row['res_id']),
          recordName: _s(row['record_name']),
          kind: _s(row['message_type']) ?? 'comment',
          attachments: _ids(row['attachment_ids']).length,
        ),
    ];
  }

  @override
  Future<InboxNews> inboxNews() async {
    if (await client.hasModel(_notices)) {
      // the count and the newest ones in one call
      final list = await _appList(unread: true, limit: 10);
      return InboxNews(
        unread: _countOf(list['unread_count']) ?? 0,
        newest: _noticesOf(list),
      );
    }
    return InboxNews(
      unread: await client.searchCount('mail.message', [
        ['needaction', '=', true],
      ]),
    );
  }

  @override
  Future<int?> markRead(List<InboxMessage> messages) async {
    final messageIds = [for (final m in messages) ?m.id];
    if (await client.hasModel(_notices)) {
      return _countOf(
        await client.callKw(
          _notices,
          'app_mark_read',
          kwargs: {
            'ids': [for (final m in messages) ?m.noticeId],
            'message_ids': messageIds,
          },
        ),
      );
    }
    if (messageIds.isNotEmpty) {
      await client.callKw(
        'mail.message',
        'set_message_done',
        args: [messageIds],
      );
    }
    return null;
  }

  @override
  Future<void> markAllRead() async {
    if (await client.hasModel(_notices)) {
      await client.callKw(_notices, 'app_mark_all_read');
    } else {
      await client.callKw('mail.message', 'mark_all_as_read');
    }
  }

  @override
  Future<int?> markRecordRead(String model, int id) async {
    if (!await client.hasModel(_notices)) return null;
    return _countOf(
      await client.callKw(_notices, 'app_mark_record_read', args: [model, id]),
    );
  }

  // -------------------------------------------------------- activities

  @override
  Future<RecordActivities?> activities(String model, int id) async {
    // only models with activities (mail.activity.mixin) have them
    if (!(await client.fieldsOf(model)).containsKey('activity_ids')) {
      return null;
    }
    final rows = await client.searchRead(
      'mail.activity',
      domain: [
        ['res_model', '=', model],
        ['res_id', '=', id],
      ],
      fields: [
        'activity_type_id',
        'summary',
        'note',
        'date_deadline',
        'user_id',
        'icon',
        'activity_category',
        'can_write',
      ],
      order: 'date_deadline asc, id asc',
    );
    // Odoo lets the users who may change the record schedule on it
    final canSchedule = await _can(model, 'write').catchError((_) => false);
    return RecordActivities([
      for (final row in rows)
        RecordActivity(
          id: (row['id'] as num).toInt(),
          type:
              Choice.fromMany2one(row['activity_type_id'])?.name ??
              tr('Activity'),
          deadline:
              OdooClient.parseDateTime(row['date_deadline']) ?? DateTime.now(),
          summary: _s(row['summary']),
          note: () {
            final text = _plainText('${row['note'] ?? ''}');
            return text.isEmpty ? null : text;
          }(),
          user: Choice.fromMany2one(row['user_id'])?.name,
          icon: _s(row['icon']),
          category: _s(row['activity_category']),
          canWrite: row['can_write'] == true,
        ),
    ], canSchedule: canSchedule);
  }

  @override
  Future<List<ActivityType>> activityTypes(String model) async {
    final rows = await client.searchRead(
      'mail.activity.type',
      domain: [
        '|',
        ['res_model', '=', false],
        ['res_model', '=', model],
      ],
      fields: ['name', 'summary', 'delay_count', 'delay_unit', 'icon'],
      order: 'sequence asc, id asc',
    );
    // types of the same name look the same to the user: the first one
    final names = <String>{};
    return [
      for (final row in rows)
        if (names.add('${row['name']}'.trim().toLowerCase()))
          ActivityType(
            id: (row['id'] as num).toInt(),
            name: '${row['name']}',
            summary: _s(row['summary']),
            delay: (row['delay_count'] as num? ?? 0).toInt(),
            delayUnit: _s(row['delay_unit']) ?? 'days',
            icon: _s(row['icon']),
          ),
    ];
  }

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
    // like the web client's form: not an automated activity; Odoo tells
    // the assignee when it is someone else
    await client.callKw(
      model,
      'activity_schedule',
      args: [
        [id],
      ],
      kwargs: {
        'activity_type_id': typeId,
        'date_deadline': OdooClient.toOdooDate(deadline),
        'summary': summary.trim(),
        'note': note.trim().isEmpty ? '' : _html(note.trim()),
        'user_id': ?userId,
        'automated': false,
      },
    );
  }

  @override
  Future<void> markActivityDone(int activityId, {String feedback = ''}) async {
    await client.callKw(
      'mail.activity',
      'action_feedback',
      args: [
        [activityId],
      ],
      kwargs: {
        if (feedback.trim().isNotEmpty) 'feedback': _html(feedback.trim()),
      },
    );
  }

  /// Plain text as Odoo HTML: escaped, its lines kept.
  static String _html(String text) =>
      '<p>${const HtmlEscape().convert(text).replaceAll('\n', '<br>')}</p>';

  // --------------------------------------------------- followers, messages

  /// The partner of the user (followers are partners), read once.
  late final Future<int> _partnerId = () async {
    final rows = await client.read('res.users', [user.id], ['partner_id']);
    final id = rows.isEmpty ? null : _id(rows.first['partner_id']);
    if (id == null) throw OdooException(tr('Your Odoo contact was not found.'));
    return id;
  }();

  @override
  Future<RecordFollowers?> followers(String model, int id) async {
    // only models with a chatter have followers
    if (!(await client.fieldsOf(model)).containsKey('message_follower_ids')) {
      return null;
    }
    final rows = await client.searchRead(
      'mail.followers',
      domain: [
        ['res_model', '=', model],
        ['res_id', '=', id],
      ],
      fields: ['partner_id', 'name'],
      order: 'id asc',
    );
    final me = await _partnerId;
    final people = [
      for (final row in rows)
        if (_id(row['partner_id']) case final partner?)
          Choice(
            partner,
            _s(row['name']) ??
                Choice.fromMany2one(row['partner_id'])?.name ??
                '#$partner',
          ),
    ];
    // Odoo lets the users who may change the record post on it
    final canPost = await _can(model, 'write').catchError((_) => false);
    return RecordFollowers(
      people,
      following: people.any((p) => p.id == me),
      canPost: canPost,
    );
  }

  @override
  Future<void> follow(String model, int id, {required bool on}) async {
    // the user himself: reading the record is enough, like in Odoo
    final result = await client.callKw(
      model,
      on ? 'message_subscribe' : 'message_unsubscribe',
      args: [
        [id],
      ],
      kwargs: {
        'partner_ids': [await _partnerId],
      },
    );
    if (on && result == false) {
      throw OdooException(tr('Odoo did not let you follow this record.'));
    }
  }

  @override
  Future<void> sendMessage(
    String model,
    int id,
    String text, {
    List<int> notify = const [],
  }) async {
    await client.callKw(
      model,
      'message_post',
      args: [
        [id],
      ],
      kwargs: {
        'body': text,
        'message_type': 'comment',
        'subtype_xmlid': 'mail.mt_comment',
        if (notify.isNotEmpty) 'partner_ids': notify,
      },
    );
  }

  // ------------------------------------------------- ERP investment calculator

  @override
  Future<List<InvestmentProject>?> investmentProjects() async {
    if (!await client.hasModel('investment.calculator.request') ||
        !await _canRead('investment.calculator.request')) {
      return null;
    }
    final Object? result;
    try {
      result = await client.callKw(
        'project.interest',
        'get_investment_calculator_projects',
      );
    } on OdooException catch (error) {
      if (error.isSessionExpired || error.type == OdooErrorType.network) {
        rethrow;
      }
      return null;
    }
    final projects = result is Map ? result['projects'] as List? : null;
    return [
      for (final p in projects ?? const [])
        if (p is Map)
          InvestmentProject(
            id: (p['id'] as num).toInt(),
            name: '${p['name']}',
            location: _s(p['location']),
            currency: _s(p['currency_code']),
            unitTypes: [
              for (final t in p['unit_types'] as List? ?? const [])
                if (t is Map)
                  InvestmentUnitType(
                    id: (t['id'] as num).toInt(),
                    label: '${t['label']}',
                    count: (t['count'] as num? ?? 0).toInt(),
                    minArea: _d(t['min_area']) ?? 0,
                    maxArea: _d(t['max_area']) ?? 0,
                    averagePrice: _d(t['average_price']) ?? 0,
                    grossYield: _d(t['gross_yield']) ?? 0,
                  ),
            ],
          ),
    ];
  }

  @override
  Future<InvestmentPotential> investmentPotential(
    int projectId,
    int unitTypeId,
    int horizon,
  ) async {
    final r = await client.callKw(
      'project.interest',
      'calculate_investment_potential',
      args: [projectId, unitTypeId, horizon],
    ) as Map;
    double d(String key) => _d(r[key]) ?? 0;
    return InvestmentPotential(
      horizon: (r['horizon'] as num? ?? horizon).toInt(),
      averagePrice: d('average_price'),
      grossYield: d('gross_yield'),
      netYield: d('net_yield'),
      appreciationRate: d('annual_appreciation_rate'),
      projectedValue: d('projected_value'),
      cumulativeRent: d('cumulative_rent'),
      capitalAppreciation: d('capital_appreciation'),
      totalReturn: d('total_return'),
      holdingRoi: d('holding_roi'),
      annualReturn: d('annual_return'),
      deliveryMonths: (r['delivery_months'] as num? ?? 0).toInt(),
      rentalStartMonths: (r['rental_start_months'] as num? ?? 0).toInt(),
      currency: _s(r['currency_code']),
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
    final r = await client.callKw(
      'project.interest',
      'preview_investment_payment_plan',
      args: [
        projectId,
        unitTypeId,
        horizon,
        downPaymentPercent,
        durationYears,
        frequencyMonths,
      ],
    ) as Map;
    return InvestmentPlanPreview(
      price: _d(r['price']) ?? 0,
      downPayment: _d(r['down_payment_amount']) ?? 0,
      installmentCount: (r['installment_count'] as num? ?? 0).toInt(),
      lines: [
        for (final line in r['lines'] as List? ?? const [])
          if (line is Map)
            InstallmentLine(
              kind: line['sequence'] == 0
                  ? InstallmentKind.downPayment
                  : InstallmentKind.installment,
              name: '${line['name']}',
              amount: _d(line['amount']) ?? 0,
              date: OdooClient.parseDateTime(line['due_date']),
            ),
      ],
    );
  }

  @override
  Future<int?> createInvestmentRequest(InvestmentRequestInput input) async {
    final result = await client.callKw(
      'project.interest',
      'create_investment_request',
      args: [
        {
          'contact_name': input.contactName,
          'phone': input.phone,
          'email': input.email,
          'project_id': input.projectId,
          'unit_type_id': input.unitTypeId,
          'horizon': input.horizon,
          'down_payment_percent': input.downPaymentPercent,
          'duration_years': input.durationYears,
          'frequency_months': input.frequencyMonths,
        },
      ],
    );
    return result is Map && result['res_id'] is num
        ? (result['res_id'] as num).toInt()
        : null;
  }

  @override
  Future<double?> discountRate() async {
    const model = 'vp.realestate.central.bank.rate';
    if (!await client.hasModel(model) || !await _canRead(model)) return null;
    final rows = await client.searchRead(
      model,
      domain: [],
      fields: ['rate', 'rate_date'],
      order: 'rate_date desc, id desc',
      limit: 1,
    );
    return rows.isEmpty ? null : _d(rows.first['rate']);
  }

  @override
  Future<List<PaymentPlan>> paymentPlans() async {
    if (!await client.hasModel('installment.template')) return const [];
    final rows = await client.searchRead(
      'installment.template',
      fields: [
        'name',
        'duration_year',
        'duration_month',
        'repetition_rate',
        'adv_payment_rate',
        'down_payment_payment_type',
        'down_payment_amount',
        'first_installment_after',
        'yearly_batches_ids',
        'maintenance_deposit_type',
        'maintenance_deposit_amount',
        'project_id',
      ],
      order: 'name',
      limit: 200,
    );
    final batchRows = await client.read(
      'installment.template.yearly.batches',
      [for (final row in rows) ..._ids(row['yearly_batches_ids'])],
      ['link_id', 'months', 'pay_type', 'amount'],
    );
    final batches = <int, List<YearlyBatch>>{};
    for (final row in batchRows) {
      final templateId = _id(row['link_id']);
      if (templateId == null) continue;
      batches
          .putIfAbsent(templateId, () => [])
          .add(
            YearlyBatch(
              months: (row['months'] as num? ?? 0).toInt(),
              value: _d(row['amount']) ?? 0,
              isPercent: row['pay_type'] != 'amount',
            ),
          );
    }
    return [
      for (final row in rows)
        PaymentPlan(
          id: (row['id'] as num).toInt(),
          name: '${row['name']}',
          downPaymentPercent: _d(row['adv_payment_rate']) ?? 0,
          downPaymentAmount: row['down_payment_payment_type'] == 'amount'
              ? _d(row['down_payment_amount'])
              : null,
          // like the quotation: the years when set, else the months
          months: (row['duration_year'] as num? ?? 0) > 0
              ? ((row['duration_year'] as num) * 12).toInt()
              : (row['duration_month'] as num? ?? 0).toInt(),
          everyMonths: (row['repetition_rate'] as num? ?? 1).toInt().clamp(
            1,
            120,
          ),
          firstInstallmentAfter: (row['first_installment_after'] as num? ?? 0)
              .toInt(),
          yearlyBatches: [...?batches[(row['id'] as num).toInt()]]
            ..sort((a, b) => a.months.compareTo(b.months)),
          maintenanceValue: _d(row['maintenance_deposit_amount']) ?? 0,
          maintenanceIsPercent: row['maintenance_deposit_type'] != 'amount',
          projectId: Choice.fromMany2one(row['project_id'])?.id,
        ),
    ];
  }
}
