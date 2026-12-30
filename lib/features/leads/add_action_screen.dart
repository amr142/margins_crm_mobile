import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../l10n/l10n.dart';

/// Odoo's "Add Action" (add.action.wizard): log or schedule an activity, move
/// the lead to an allowed next stage with a ready comment and, for a
/// pre-reserved stage, give the client details and the reservation payment.
class AddActionScreen extends StatefulWidget {
  const AddActionScreen({
    super.key,
    required this.lead,
    this.preferCall = false,
  });

  final LeadDetail lead;

  /// Pre-select the "Call" activity type (after calling the lead).
  final bool preferCall;

  @override
  State<AddActionScreen> createState() => _AddActionScreenState();
}

class _AddActionScreenState extends State<AddActionScreen> {
  late Future<AddActionOptions> _options;
  int? _typeId;
  Stage? _stage;
  int? _commentId;
  final _note = TextEditingController();
  DateTime _due = _defaultDue();
  final _client = ClientData();
  final _payment = ReservationPayment();
  final _amount = TextEditingController();
  final _cheque = TextEditingController();
  final _clientName = TextEditingController();
  final _clientMobile = TextEditingController();
  final _clientEmail = TextEditingController();
  final _clientJob = TextEditingController();
  final _clientStreet = TextEditingController();
  final _clientCity = TextEditingController();
  final _clientId = TextEditingController();
  final _emergency = TextEditingController();
  bool _initialized = false;

  static DateTime _defaultDue() {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 11);
  }

  @override
  void initState() {
    super.initState();
    _options = backendOf(context).addActionOptions(widget.lead.id);
  }

  @override
  void dispose() {
    for (final controller in [
      _note,
      _amount,
      _cheque,
      _clientName,
      _clientMobile,
      _clientEmail,
      _clientJob,
      _clientStreet,
      _clientCity,
      _clientId,
      _emergency,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _init(AddActionOptions options) {
    if (_initialized) return;
    _initialized = true;
    _stage =
        options.lockedStage ??
        (options.allowedStages.any((s) => s.id == options.currentStage.id)
            ? options.currentStage
            : null);
    _typeId = options.activityTypes.isEmpty
        ? null
        : options.activityTypes.first.id;
    if (widget.preferCall) {
      for (final type in options.activityTypes) {
        final name = type.name.toLowerCase();
        if (name.contains('call') ||
            name.contains('مكالم') ||
            name.contains('اتصال')) {
          _typeId = type.id;
          break;
        }
      }
    }
    _clientName.text = options.clientName ?? widget.lead.name;
    _clientMobile.text = options.clientMobile ?? widget.lead.phone ?? '';
    _clientEmail.text = options.clientEmail ?? widget.lead.email ?? '';
    if (options.paymentMethods.isNotEmpty) {
      _payment.method = options.paymentMethods.first.value;
    }
  }

  Future<void> _pickDue() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due),
    );
    if (!mounted) return;
    setState(
      () => _due = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _due.hour,
        time?.minute ?? _due.minute,
      ),
    );
  }

  Future<void> _pickPaymentDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _payment.date,
      firstDate: DateTime.now().subtract(const Duration(days: 60)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date != null) setState(() => _payment.date = date);
  }

  String? _validate(AddActionOptions options) {
    if (_typeId == null) return 'Choose what you did (activity type).';
    if (_stage == null) return 'Choose the next stage.';
    if (_stage!.needsClientData) {
      if (!options.hasPartner && _clientName.text.trim().isEmpty) {
        return 'Type the client name as on the ID.';
      }
      if ((double.tryParse(_amount.text.replaceAll(',', '')) ?? 0) <= 0) {
        return 'Type the reservation amount.';
      }
    }
    return null;
  }

  Future<void> _submit(AddActionOptions options, {required bool done}) async {
    final problem = _validate(options);
    if (problem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    if (!done && _due.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'You cannot schedule an activity in the past. Change the date or use "Log as done".',
            ),
          ),
        ),
      );
      return;
    }
    final needsClient = _stage!.needsClientData;
    final input = AddActionInput(
      leadId: widget.lead.id,
      activityTypeId: _typeId!,
      stageId: _stage!.id,
      dueDate: _due,
      commentId: _commentId,
      note: _note.text.trim(),
      done: done,
      client: needsClient && !options.hasPartner
          ? (_client
              ..name = _clientName.text.trim()
              ..mobile = _clientMobile.text.trim()
              ..email = _clientEmail.text.trim()
              ..job = _clientJob.text.trim()
              ..street = _clientStreet.text.trim()
              ..city = _clientCity.text.trim()
              ..idNumber = _clientId.text.trim()
              ..emergencyPhone = _emergency.text.trim())
          : null,
      payment: needsClient
          ? (_payment
              ..amount = double.tryParse(_amount.text.replaceAll(',', '')) ?? 0
              ..chequeNumber = _cheque.text.trim())
          : null,
    );
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.addAction(input),
      success: done ? tr('Action logged') : tr('Action scheduled'),
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Add action'), style: AppText.display(22)),
            Text(
              '${widget.lead.name} · ${widget.lead.stage?.name ?? ''}',
              style: AppText.body(13, color: AppColors.muted),
            ),
          ],
        ),
        leading: IconButton(
          tooltip: tr('Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: AsyncBody<AddActionOptions>(
        future: _options,
        onRetry: () => setState(() {
          _options = backendOf(context).addActionOptions(widget.lead.id);
        }),
        builder: (context, options) {
          _init(options);
          final comments = options.commentsFor(_stage?.id);
          final needsClient = _stage?.needsClientData ?? false;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    FieldLabel(tr('Activity type')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final type in options.activityTypes)
                          Pill(
                            label: type.name,
                            selected: _typeId == type.id,
                            onTap: () => setState(() => _typeId = type.id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FieldLabel(
                      options.lockedStage != null
                          ? tr('Next stage (set by the stage)')
                          : tr('Move to stage'),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final stage
                            in options.lockedStage != null
                                ? [options.lockedStage!]
                                : options.allowedStages)
                          Pill(
                            label: stage.id == options.currentStage.id
                                ? tr('Keep: {stage}', {'stage': stage.name})
                                : stage.name,
                            selected: _stage?.id == stage.id,
                            onTap: options.lockedStage != null
                                ? null
                                : () => setState(() {
                                    _stage = stage;
                                    _commentId = null;
                                  }),
                          ),
                      ],
                    ),
                    if (comments.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      FieldLabel(tr('Ready comment')),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final comment in comments)
                            Pill(
                              label: comment.name,
                              soft: true,
                              selected: _commentId == comment.id,
                              onTap: () => setState(() {
                                _commentId = _commentId == comment.id
                                    ? null
                                    : comment.id;
                                if (_commentId != null && _note.text.isEmpty) {
                                  _note.text = comment.name;
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    FieldLabel(tr('Note')),
                    TextField(
                      controller: _note,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: tr('What did the client say?'),
                        fillColor: AppColors.surface,
                      ),
                    ),
                    if (needsClient) ...[
                      const SizedBox(height: 20),
                      if (!options.hasPartner) _clientSection(options),
                      if (!options.hasPartner) const SizedBox(height: 12),
                      _paymentSection(options),
                    ],
                    const SizedBox(height: 20),
                    SectionCard(
                      title: tr('Activity date'),
                      children: [
                        InkWell(
                          onTap: _pickDue,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.line),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.event_outlined,
                                  color: AppColors.goldDark,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    formatDateTime(_due),
                                    style: AppText.body(
                                      15,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Text(
                                  'Change',
                                  style: AppText.body(
                                    13,
                                    color: AppColors.goldDark,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Open activities on this lead are closed automatically, as in Odoo.',
                          style: AppText.body(12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  12 + MediaQuery.paddingOf(context).bottom,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _submit(options, done: true),
                        child: Text(tr('Log as done')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _submit(options, done: false),
                        child: Text(tr('Schedule')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _clientSection(AddActionOptions options) {
    Widget field(
      TextEditingController controller,
      String label, {
      TextInputType? type,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: type,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return SectionCard(
      title: tr('Client details · required for {stage}', {
        'stage': _stage?.name,
      }),
      highlight: true,
      children: [
        field(_clientName, 'Full name (as on the ID)'),
        field(_clientMobile, 'Mobile', type: TextInputType.phone),
        field(_clientEmail, 'Email', type: TextInputType.emailAddress),
        field(_clientId, 'ID / passport number'),
        if (options.nationalities.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChoiceDropdown(
              label: tr('Nationality'),
              choices: options.nationalities,
              value: _client.nationalityId,
              onChanged: (value) =>
                  setState(() => _client.nationalityId = value),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _client.customerType,
                  decoration: InputDecoration(labelText: tr('Customer')),
                  items: [
                    DropdownMenuItem(value: 'local', child: Text(tr('Local'))),
                    DropdownMenuItem(
                      value: 'over_seas',
                      child: Text(tr('Overseas')),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _client.customerType = value ?? 'local'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _client.gender,
                  decoration: InputDecoration(labelText: tr('Gender')),
                  items: [
                    DropdownMenuItem(value: 'male', child: Text(tr('Male'))),
                    DropdownMenuItem(
                      value: 'female',
                      child: Text(tr('Female')),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _client.gender = value ?? 'male'),
                ),
              ),
            ],
          ),
        ),
        field(_clientJob, 'Job'),
        field(_clientStreet, 'Street'),
        field(_clientCity, 'City'),
        field(_emergency, tr('Emergency phone'), type: TextInputType.phone),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: AppColors.gold,
          title: Text(
            tr('Contract with another person'),
            style: AppText.body(14, weight: FontWeight.w500),
          ),
          value: _client.contractWithOther,
          onChanged: (value) =>
              setState(() => _client.contractWithOther = value),
        ),
      ],
    );
  }

  Widget _paymentSection(AddActionOptions options) {
    final isCheque = _payment.method == 'cheque';
    return SectionCard(
      title: tr('Reservation payment'),
      highlight: true,
      children: [
        if (options.quotations.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChoiceDropdown(
              label: tr('Quotation'),
              choices: options.quotations,
              value: _payment.quotationId,
              onChanged: (value) =>
                  setState(() => _payment.quotationId = value),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: tr('Amount (EGP)')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                onTap: _pickPaymentDate,
                child: InputDecorator(
                  decoration: InputDecoration(labelText: tr('Date')),
                  child: Text(
                    formatDay(_payment.date),
                    style: AppText.body(15),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final method in options.paymentMethods)
              Pill(
                label: method.label,
                selected: _payment.method == method.value,
                onTap: () => setState(() => _payment.method = method.value),
              ),
          ],
        ),
        if (isCheque) ...[
          const SizedBox(height: 12),
          if (options.banks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ChoiceDropdown(
                label: tr('Bank'),
                choices: options.banks,
                value: _payment.bankId,
                onChanged: (value) => setState(() => _payment.bankId = value),
              ),
            ),
          TextField(
            controller: _cheque,
            decoration: InputDecoration(labelText: tr('Cheque number')),
          ),
        ],
      ],
    );
  }
}
