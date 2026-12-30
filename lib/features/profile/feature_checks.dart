import '../../data/crm_backend.dart';
import '../../data/investment.dart';
import '../../data/models.dart';
import '../../data/payment_schedule.dart';
import '../../l10n/l10n.dart';

enum CheckResult { waiting, running, ok, failed, skipped }

/// A check that could not run (nothing to test with this account).
class CheckSkipped implements Exception {
  CheckSkipped(this.reason);

  final String reason;
}

class FeatureCheck {
  FeatureCheck(this.area, this.name, this.run);

  final String area;
  final String name;

  /// Returns a short detail (counts, names); throws when the feature fails.
  final Future<String> Function() run;
  CheckResult result = CheckResult.waiting;
  String detail = '';
}

/// Every feature of the app, run against the connected Odoo, reading only:
/// lists, details, buttons, wizard options (opened without saving), reports.
/// Nothing is created, approved or changed. Used by the Feature check screen
/// and by the live test against a test server.
class FeatureChecks {
  FeatureChecks(this.backend) {
    _build();
  }

  final CrmBackend backend;
  final checks = <FeatureCheck>[];

  // found while checking, used by the next checks
  LeadSummary? _lead;
  int? _projectId;
  Unit? _unit;
  RequestSummary? _request;

  String _count(List<Object?> list, String what) =>
      tr('{count} {what}', {'count': list.length, 'what': tr(what)});

  void _build() {
    final b = backend;
    void add(String area, String name, Future<String> Function() run) =>
        checks.add(FeatureCheck(area, name, run));

    add('Home', 'Your access (tabs and models of your Odoo rights)', () async {
      final access = await b.appAccess();
      final types = await b.availableRequestTypes();
      final tabs = [
        if (access.leads) 'Leads',
        if (access.units) 'Units',
        if (access.requests) 'Requests',
      ];
      return tr('Tabs: {tabs}. {count} models. New lead: {lead}', {
        'tabs': tabs.isEmpty ? '-' : tabs.map(tr).join(', '),
        'count': types.length,
        'lead': access.createLead ? tr('Yes') : tr('No'),
      });
    });
    add('Home', 'Home summary and today', () async {
      final home = await b.home();
      return tr('{count} actions today, {overdue} overdue', {
        'count': home.today.length,
        'overdue': home.overdue,
      });
    });
    add('Home', 'My tasks', () async {
      final groups = await b.tasks();
      return _count([for (final g in groups) ...g.items], 'items');
    });
    add('Home', 'Inbox (read, nothing marked)', () async {
      final unread = (await b.inboxNews()).unread;
      final history = await b.inbox(unread: false);
      return tr('{unread} unread, {read} read', {
        'unread': unread,
        'read': history.length,
      });
    });
    add('Leads', 'Lead list', () async {
      final leads = await b.leads(limit: 20, scope: LeadScope.all);
      _lead = leads.firstOrNull;
      return _count(leads, 'leads');
    });
    add('Leads', 'Lead filters and sorting', () async {
      for (final filter in LeadFilter.values) {
        await b.leads(filter: filter, limit: 5);
      }
      await b.leads(sort: LeadSort.oldestContact, limit: 5);
      return tr('All filters answer');
    });
    add(
      'Leads',
      'Pipeline stages',
      () async => _count(await b.stages(), 'stages'),
    );
    add('Leads', 'Lead page', () async {
      final lead = _needLead();
      final detail = await b.lead(lead.id);
      return detail.name;
    });
    add('Leads', 'Lead history', () async {
      return _count(await b.timeline(_needLead().id), 'entries');
    });
    add('Leads', 'Quotations, reservations, payments of the lead', () async {
      final deals = await b.deals(_needLead().id);
      return tr('{q} quotations, {r} reservations, {p} payments', {
        'q': deals.quotations.length,
        'r': deals.reservations.length,
        'p': deals.payments.length,
      });
    });
    add('Leads', 'Lead buttons of your groups', () async {
      final access = await b.leadAccess(_needLead().id);
      final allowed = [
        if (access.addAction) 'Add action',
        if (access.changeStage) 'Change stage',
        if (access.followUp) 'Follow up',
        if (access.reassign || access.assignSalesperson) 'Re-assign',
        if (access.markWon) 'Mark won',
        if (access.markLost) 'Mark lost',
        if (access.approveBroker) 'Approve broker lead',
        if (access.acceptDuplicate || access.skipDuplicate) 'Duplicates',
      ];
      return allowed.isEmpty
          ? tr('No lead action for your groups on this lead')
          : allowed.map(tr).join(', ');
    });
    add('Leads', 'Add action form (opened, not saved)', () async {
      final options = await b.addActionOptions(_needLead().id);
      return _count(options.activityTypes, 'action types');
    });
    add('Leads', 'Follow-up comments', () async {
      return _count(await b.followUpComments(), 'comments');
    });
    add('Leads', 'Re-assign form (opened, not saved)', () async {
      final options = await b.reassignOptions(_needLead().id);
      return _count(options.teams, 'teams');
    });
    add(
      'Leads',
      'Lost reasons',
      () async => _count(await b.lostReasons(), 'reasons'),
    );
    add('Leads', 'New lead form', () async {
      final options = await b.newLeadOptions();
      return tr('{p} projects, {s} sources', {
        'p': options.projects.length,
        's': options.sources.length,
      });
    });
    add('Units', 'Projects and your default project', () async {
      final projects = await b.projects();
      _projectId = await b.defaultProjectId() ?? projects.firstOrNull?.id;
      return _count(projects, 'projects');
    });
    add('Units', 'Buildings and units of the project', () async {
      final buildings = await b.buildings(projectId: _projectId);
      final units = await b.units(projectId: _projectId);
      _unit = units.firstOrNull;
      return tr('{b} buildings, {u} units', {
        'b': buildings.length,
        'u': units.length,
      });
    });
    add('Units', 'Unit page and diagram', () async {
      final unit = _unit;
      if (unit == null) throw CheckSkipped(tr('No unit in the project'));
      final detail = await b.unit(unit.id);
      final diagram = await b.unitDiagram(unit.id);
      return '${detail.code} · ${diagram == null ? tr('no diagram') : tr('diagram')}';
    });
    add('Units', 'Payment plans (installments)', () async {
      return _count(await b.paymentPlans(), 'plans');
    });
    add('Units', 'ERP investment calculator (calculated, not saved)', () async {
      final projects = await b.investmentProjects();
      if (projects == null) {
        throw CheckSkipped(tr('The investment calculator is not available'));
      }
      final project = projects.where((p) => p.unitTypes.isNotEmpty).firstOrNull;
      if (project == null) {
        throw CheckSkipped(tr('No project in the investment calculator'));
      }
      final type = project.unitTypes.first;
      final potential = await b.investmentPotential(project.id, type.id, 5);
      final plan = await b.investmentPlan(
        project.id,
        type.id,
        5,
        downPaymentPercent: 20,
        durationYears: 5,
        frequencyMonths: 3,
      );
      return '${project.name} · ${type.label}: ${potential.holdingRoi.toStringAsFixed(1)}% / 5y, ${plan.lines.length} plan lines';
    });
    add('Units', 'Investment calculator', () async {
      final rate = await b.discountRate();
      final plans = await b.paymentPlans();
      final price = _unit?.price ?? 1000000;
      if (plans.isEmpty) throw CheckSkipped(tr('No payment plan in Odoo.'));
      final result = calculateInvestment(
        InvestmentInput(
          price: price,
          lines: PaymentSchedule.build(price: price, plan: plans.first).lines,
          start: DateTime.now(),
          discountRate: rate ?? 0,
        ),
      );
      return tr('Rate {rate}, plan value today {value}', {
        'rate': rate == null ? '-' : '$rate%',
        'value': formatAmount(result.presentValue, null),
      });
    });
    add('Units', 'Unit search', () async {
      final code = _unit?.code;
      if (code == null) throw CheckSkipped(tr('No unit in the project'));
      final found = await b.findUnits(code);
      if (found.every((u) => u.id != _unit!.id)) {
        throw StateError('$code not found by search');
      }
      return _count(found, 'units');
    });
    add('Requests', 'Request types of this database', () async {
      final types = await b.availableRequestTypes();
      return types.map((t) => tr(t.label)).join(', ');
    });
    add('Requests', 'Waiting for me (buttons of your groups)', () async {
      final waiting = await b.requests();
      _request = waiting.firstOrNull;
      return _count(waiting, 'records');
    });
    add('Requests', 'My requests', () async {
      final mine = await b.requests(box: RequestBox.mine);
      _request ??= mine.firstOrNull;
      return _count(mine, 'records');
    });
    add('Requests', 'Request page and history', () async {
      final request = _request;
      if (request == null) throw CheckSkipped(tr('No request to open'));
      final detail = await b.request(request.model, request.id);
      return '${detail.summary.number} · ${_count(detail.history, 'entries')}';
    });
    add('Requests', 'Planned activities of the request (read)', () async {
      final request = _request;
      if (request == null) throw CheckSkipped(tr('No request to open'));
      final activities = await b.activities(request.model, request.id);
      if (activities == null) return tr('No activities on this model');
      final types = await b.activityTypes(request.model);
      return tr('{count} planned, {types} types', {
        'count': activities.items.length,
        'types': types.length,
      });
    });
    add('Requests', 'Followers of the request (read)', () async {
      final request = _request;
      if (request == null) throw CheckSkipped(tr('No request to open'));
      final followers = await b.followers(request.model, request.id);
      if (followers == null) return tr('No followers on this model');
      return tr('{count} followers, you follow it: {yes}', {
        'count': followers.people.length,
        'yes': followers.following ? tr('Yes') : tr('No'),
      });
    });
    add('Requests', 'Approval form of your step (opened, not saved)', () async {
      final request = _request;
      if (request == null || request.steps.isEmpty) {
        throw CheckSkipped(tr('No request waits for you'));
      }
      final form = await b.approvalForm(
        request.model,
        request.id,
        request.turnSteps.firstOrNull ?? request.steps.first,
      );
      if (form.needsOdoo) return tr('Finished on the website');
      return form.direct
          ? tr('Button of the record')
          : form.actionTypes.map((a) => tr(a.label)).join(', ');
    });
    add('Requests', 'Request search', () async {
      final number = _request?.number;
      if (number == null) throw CheckSkipped(tr('No request to open'));
      return _count(await b.findRequests(number), 'records');
    });
    add('Reports', 'Reports (mine and team)', () async {
      final mine = await b.reports();
      await b.reports(scope: LeadScope.all);
      return tr('{count} new leads this month', {'count': mine.newLeads});
    });
  }

  LeadSummary _needLead() {
    final lead = _lead;
    if (lead == null) throw CheckSkipped(tr('No lead to open'));
    return lead;
  }

  /// Runs one check and records its result.
  Future<void> runCheck(FeatureCheck check) async {
    check.result = CheckResult.running;
    try {
      check.detail = await check.run();
      check.result = CheckResult.ok;
    } on CheckSkipped catch (skip) {
      check.result = CheckResult.skipped;
      check.detail = skip.reason;
    } catch (error, stack) {
      check.result = CheckResult.failed;
      check.detail = describeError(error, stack);
    }
  }

  /// Plain-text report of all checks.
  String report(String title) => [
    title,
    for (final check in checks)
      '${switch (check.result) {
        CheckResult.ok => 'OK  ',
        CheckResult.failed => 'FAIL',
        CheckResult.skipped => 'SKIP',
        _ => '... ',
      }} ${check.area} / ${check.name}: ${check.detail}',
  ].join('\n');
}

/// Set by the app to its readable error text (session/server messages).
String Function(Object error, StackTrace stack) describeError = (error, _) =>
    '$error';
