import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../l10n/l10n.dart';

/// New lead, with a live duplicate check on the mobile number. Odoo still
/// runs its own duplicate rules when the lead is saved.
class NewLeadScreen extends StatefulWidget {
  const NewLeadScreen({super.key});

  @override
  State<NewLeadScreen> createState() => _NewLeadScreenState();
}

class _NewLeadScreenState extends State<NewLeadScreen> {
  final _form = GlobalKey<FormState>();
  late final Future<NewLeadOptions> _options = backendOf(context)
      .newLeadOptions();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _phone2 = TextEditingController();
  final _phone3 = TextEditingController();
  final _email = TextEditingController();
  final _job = TextEditingController();
  final _brokerSalesName = TextEditingController();
  final _brokerSalesMobile = TextEditingController();
  int? _projectId;
  int? _unitTypeId;
  int? _sourceId;
  int? _teamId;
  int? _brokerId;
  bool _isBroker = false;
  DateTime _cilDate = DateTime.now();
  Timer? _debounce;
  List<DuplicateMatch> _duplicates = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    for (final controller in [
      _name,
      _mobile,
      _phone2,
      _phone3,
      _email,
      _job,
      _brokerSalesName,
      _brokerSalesMobile,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _checkDuplicates(String phone) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        final matches = await backendOf(context).findDuplicates(phone);
        if (mounted) setState(() => _duplicates = matches);
      } catch (_) {
        // the check is a hint only; Odoo checks again on save
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final input = NewLeadInput(
      name: _name.text.trim(),
      mobile: _mobile.text.trim(),
      phone2: _phone2.text.trim(),
      phone3: _phone3.text.trim(),
      email: _email.text.trim(),
      job: _job.text.trim(),
      projectId: _projectId,
      unitTypeId: _unitTypeId,
      sourceId: _sourceId,
      teamId: _teamId,
      isBroker: _isBroker,
      brokerCompanyId: _brokerId,
      cilDate: _isBroker ? _cilDate : null,
      brokerSalesName: _brokerSalesName.text.trim(),
      brokerSalesMobile: _brokerSalesMobile.text.trim(),
    );
    final backend = backendOf(context);
    int? id;
    final ok = await runAction(
      context,
      () async => id = await backend.createLead(input),
      success: tr('Lead created'),
    );
    if (ok && mounted) Navigator.pop(context, id);
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? tr('Required') : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New lead')),
        leading: IconButton(
          tooltip: tr('Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: AsyncBody<NewLeadOptions>(
        future: _options,
        builder: (context, options) => Form(
          key: _form,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    SectionCard(
                      title: tr('Client'),
                      children: [
                        TextFormField(
                          controller: _name,
                          decoration: InputDecoration(labelText: tr('Name')),
                          validator: _required,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _mobile,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: tr('Mobile'),
                            enabledBorder: _duplicates.isEmpty
                                ? null
                                : OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFE5A98E),
                                    ),
                                  ),
                          ),
                          validator: _required,
                          onChanged: _checkDuplicates,
                        ),
                        if (_duplicates.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.redSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('This mobile already exists'),
                                  style: AppText.body(
                                    13,
                                    color: AppColors.red,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                for (final match in _duplicates)
                                  Text(
                                    [
                                      match.name,
                                      match.salesperson,
                                      match.team,
                                      match.stage,
                                    ].whereType<String>().join(' · '),
                                    style: AppText.body(
                                      13,
                                      color: const Color(0xFF6B3A26),
                                    ),
                                  ),
                                const SizedBox(height: 4),
                                Text(
                                  'If you save, Odoo marks the lead as duplicate and a manager accepts, merges or skips it.',
                                  style: AppText.body(
                                    12,
                                    color: const Color(0xFF6B3A26),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _phone2,
                                keyboardType: TextInputType.phone,
                                decoration: InputDecoration(
                                  labelText: tr('Phone 2'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _phone3,
                                keyboardType: TextInputType.phone,
                                decoration: InputDecoration(
                                  labelText: tr('Phone 3'),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(labelText: tr('Email')),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _job,
                          decoration: InputDecoration(labelText: tr('Job')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      title: tr('Interest & source'),
                      children: [
                        ChoiceDropdown(
                          label: tr('Project'),
                          choices: options.projects,
                          value: _projectId,
                          onChanged: (v) => setState(() => _projectId = v),
                        ),
                        const SizedBox(height: 10),
                        ChoiceDropdown(
                          label: tr('Unit type'),
                          choices: options.unitTypes,
                          value: _unitTypeId,
                          onChanged: (v) => setState(() => _unitTypeId = v),
                        ),
                        const SizedBox(height: 10),
                        ChoiceDropdown(
                          label: tr('Source'),
                          choices: options.sources,
                          value: _sourceId,
                          onChanged: (v) => setState(() => _sourceId = v),
                        ),
                        const SizedBox(height: 10),
                        ChoiceDropdown(
                          label: tr('Sales team'),
                          choices: options.teams,
                          value: _teamId,
                          onChanged: (v) => setState(() => _teamId = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SectionCard(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: AppColors.gold,
                          activeTrackColor: AppColors.espresso,
                          title: Text(
                            tr('Broker lead'),
                            style: AppText.body(15, weight: FontWeight.w600),
                          ),
                          value: _isBroker,
                          onChanged: (value) =>
                              setState(() => _isBroker = value),
                        ),
                        if (_isBroker) ...[
                          ChoiceDropdown(
                            label: tr('Broker company'),
                            choices: options.brokers,
                            value: _brokerId,
                            onChanged: (v) => setState(() => _brokerId = v),
                          ),
                          const SizedBox(height: 10),
                          InkWell(
                            onTap: () async {
                              final date = await showDatePicker(
                                context: context,
                                initialDate: _cilDate,
                                firstDate: DateTime.now().subtract(
                                  const Duration(days: 365),
                                ),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 30),
                                ),
                              );
                              if (date != null) setState(() => _cilDate = date);
                            },
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: tr('CIL date'),
                              ),
                              child: Text(formatDay(_cilDate)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _brokerSalesName,
                            decoration: InputDecoration(
                              labelText: tr('Broker sales name'),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: _brokerSalesMobile,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: tr('Broker sales mobile'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Broker leads wait for Sales Operation approval.',
                            style: AppText.body(12, color: AppColors.muted),
                          ),
                        ],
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
                child: FilledButton(
                  onPressed: _save,
                  child: Text(tr('Save lead')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
