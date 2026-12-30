import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../../l10n/l10n.dart';

enum LeadActionResult { changed, showHistory, showDeals }

enum _Open { stage, followUp, lost, reassign }

/// The actions of the Odoo lead form, each shown only when the website shows
/// its button to this user on this lead ([LeadAccess]).
class LeadActionsSheet extends StatefulWidget {
  const LeadActionsSheet({
    super.key,
    required this.lead,
    this.access = const LeadAccess(),
  });

  final LeadDetail lead;
  final LeadAccess access;

  @override
  State<LeadActionsSheet> createState() => _LeadActionsSheetState();
}

class _LeadActionsSheetState extends State<LeadActionsSheet> {
  _Open? _open;

  void _toggle(_Open value) =>
      setState(() => _open = _open == value ? null : value);

  void _done() => Navigator.pop(context, LeadActionResult.changed);

  Future<void> _simple(Future<void> Function() action, String success) async {
    final ok = await runAction(context, action, success: success);
    if (ok && mounted) _done();
  }

  void _inOdoo(String what) {
    final backend = backendOf(context);
    openInOdoo(context, backend, 'crm.lead', widget.lead.id);
    if (!backend.isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('{what} opens on the lead in Odoo.', {'what': what}),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final backend = backendOf(context);
    final lead = widget.lead;
    final access = widget.access;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          SheetHeader(
            title: tr('Lead actions'),
            subtitle: '${lead.name} · ${lead.reference ?? ''}',
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Only the actions your Odoo groups allow on this lead are shown.',
            ),
            style: AppText.body(12, color: AppColors.muted),
          ),
          _Group('Progress', [
            if (access.changeStage)
              _Row(
                icon: Icons.arrow_forward_rounded,
                label: tr('Change stage'),
                hint: 'with comment',
                open: _open == _Open.stage,
                onTap: () => _toggle(_Open.stage),
              ),
            if (access.changeStage && _open == _Open.stage)
              _ChangeStageForm(lead: lead, onDone: _done),
            if (access.followUp)
              _Row(
                icon: Icons.forum_outlined,
                label: tr('Follow up'),
                open: _open == _Open.followUp,
                onTap: () => _toggle(_Open.followUp),
              ),
            if (access.followUp && _open == _Open.followUp)
              _FollowUpForm(lead: lead, onDone: _done),
            if (access.markWon)
              _Row(
                icon: Icons.emoji_events_outlined,
                iconColor: AppColors.green,
                label: tr('Mark won'),
                onTap: () => _simple(
                  () => backend.markWon(lead.id),
                  tr('Marked as won'),
                ),
              ),
            if (access.markLost)
              _Row(
                icon: Icons.highlight_off_rounded,
                iconColor: AppColors.red,
                label: tr('Mark lost'),
                hint: 'with reason',
                danger: true,
                open: _open == _Open.lost,
                onTap: () => _toggle(_Open.lost),
              ),
            if (access.markLost && _open == _Open.lost)
              _LostForm(lead: lead, onDone: _done),
          ]),
          _Group('Ownership', [
            if (access.reassign || access.assignSalesperson)
              _Row(
                icon: Icons.swap_horiz_rounded,
                label: tr('Re-assign / assign salesperson'),
                open: _open == _Open.reassign,
                onTap: () => _toggle(_Open.reassign),
              ),
            if ((access.reassign || access.assignSalesperson) &&
                _open == _Open.reassign)
              _ReassignForm(lead: lead, onDone: _done),
            _Row(
              icon: Icons.share_outlined,
              label: tr('Share lead'),
              hint: 'in Odoo',
              onTap: () => _inOdoo(tr('Share lead')),
            ),
            if (access.approveBroker)
              _Row(
                icon: Icons.verified_outlined,
                iconColor: AppColors.green,
                label: tr('Approve broker lead'),
                onTap: () => _simple(
                  () => backend.approveBrokerLead(lead.id),
                  tr('Broker lead approved'),
                ),
              ),
            if (access.merge)
              _Row(
                icon: Icons.merge_type_rounded,
                label: tr('Merge with the existing lead'),
                hint: 'in Odoo',
                onTap: () => _inOdoo(tr('Merge')),
              ),
          ]),
          _Group('Deals & payments', [
            _Row(
              icon: Icons.request_quote_outlined,
              label: tr('Quotations, reservations, payments'),
              onTap: () => Navigator.pop(context, LeadActionResult.showDeals),
            ),
            if (access.reservationRequest)
              _Row(
                icon: Icons.home_work_outlined,
                label: tr('Reservation request'),
                hint: 'in Odoo',
                onTap: () => _inOdoo(tr('Reservation request')),
              ),
            if (access.paymentActions)
              _Row(
                icon: Icons.payments_outlined,
                label: tr('Payment actions'),
                hint: 'in Odoo',
                onTap: () => _inOdoo(tr('Payment actions')),
              ),
          ]),
          _Group('History & files', [
            _Row(
              icon: Icons.history_rounded,
              label: tr('History'),
              hint: 'stages, actions, re-assign',
              onTap: () => Navigator.pop(context, LeadActionResult.showHistory),
            ),
            _Row(
              icon: Icons.attach_file_rounded,
              label: tr('Attachments, notes & messages'),
              hint: 'in Odoo',
              onTap: () => _inOdoo(tr('The chatter')),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.children);

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
          child: Text(title.toUpperCase(), style: AppText.label()),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0) const Divider(),
                child,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.open,
    this.danger = false,
    this.iconColor = AppColors.goldDark,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? hint;
  final bool? open;
  final bool danger;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      expanded: open,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, color: iconColor, size: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: AppText.body(
                      15,
                      weight: FontWeight.w500,
                      color: danger ? AppColors.red : AppColors.ink,
                    ),
                  ),
                ),
                if (hint != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: Text(
                        hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: AppText.body(12, color: AppColors.muted),
                      ),
                    ),
                  ),
                if (open != null)
                  Icon(
                    open!
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: AppColors.muted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FormBox extends StatelessWidget {
  const _FormBox({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFFFBF8F3),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _ChangeStageForm extends StatefulWidget {
  const _ChangeStageForm({required this.lead, required this.onDone});

  final LeadDetail lead;
  final VoidCallback onDone;

  @override
  State<_ChangeStageForm> createState() => _ChangeStageFormState();
}

class _ChangeStageFormState extends State<_ChangeStageForm> {
  late final Future<AddActionOptions> _options = backendOf(context)
      .addActionOptions(widget.lead.id);
  int? _stageId;
  int? _commentId;

  @override
  Widget build(BuildContext context) {
    return _FormBox(
      children: [
        AsyncBody<AddActionOptions>(
          future: _options,
          builder: (context, options) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChoiceDropdown(
                label: tr('New stage'),
                choices: [
                  for (final s in options.allowedStages) Choice(s.id, s.name),
                ],
                value: _stageId,
                onChanged: (value) => setState(() {
                  _stageId = value;
                  _commentId = null;
                }),
              ),
              const SizedBox(height: 10),
              ChoiceDropdown(
                label: tr('Ready comment'),
                choices: [
                  for (final c in options.commentsFor(_stageId))
                    Choice(c.id, c.name),
                ],
                value: _commentId,
                onChanged: (value) => setState(() => _commentId = value),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: _stageId == null
                    ? null
                    : () async {
                        final backend = backendOf(context);
                        final ok = await runAction(
                          context,
                          () => backend.changeStage(
                            widget.lead.id,
                            _stageId!,
                            commentId: _commentId,
                          ),
                          success: tr('Stage changed'),
                        );
                        if (ok) widget.onDone();
                      },
                child: Text(tr('Change stage')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FollowUpForm extends StatefulWidget {
  const _FollowUpForm({required this.lead, required this.onDone});

  final LeadDetail lead;
  final VoidCallback onDone;

  @override
  State<_FollowUpForm> createState() => _FollowUpFormState();
}

class _FollowUpFormState extends State<_FollowUpForm> {
  late final Future<List<Choice>> _comments = backendOf(context)
      .followUpComments();
  final _note = TextEditingController();
  int? _commentId;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _FormBox(
      children: [
        AsyncBody<List<Choice>>(
          future: _comments,
          builder: (context, comments) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (comments.isNotEmpty) ...[
                ChoiceDropdown(
                  label: tr('Ready comment'),
                  choices: comments,
                  value: _commentId,
                  onChanged: (v) => setState(() => _commentId = v),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: _note,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: tr('Free comment'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () async {
                  final backend = backendOf(context);
                  final ok = await runAction(
                    context,
                    () => backend.followUp(
                      widget.lead.id,
                      commentId: _commentId,
                      note: _note.text.trim(),
                    ),
                    success: tr('Follow-up added'),
                  );
                  if (ok) widget.onDone();
                },
                child: Text(tr('Send follow-up')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LostForm extends StatefulWidget {
  const _LostForm({required this.lead, required this.onDone});

  final LeadDetail lead;
  final VoidCallback onDone;

  @override
  State<_LostForm> createState() => _LostFormState();
}

class _LostFormState extends State<_LostForm> {
  late final Future<List<Choice>> _reasons = backendOf(context).lostReasons();
  final _note = TextEditingController();
  int? _reasonId;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _FormBox(
      children: [
        AsyncBody<List<Choice>>(
          future: _reasons,
          builder: (context, reasons) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChoiceDropdown(
                label: tr('Lost reason'),
                choices: reasons,
                value: _reasonId,
                onChanged: (v) => setState(() => _reasonId = v),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: tr('Note'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  backgroundColor: AppColors.red,
                ),
                onPressed: () async {
                  final backend = backendOf(context);
                  final ok = await runAction(
                    context,
                    () => backend.markLost(
                      widget.lead.id,
                      reasonId: _reasonId,
                      note: _note.text.trim(),
                    ),
                    success: tr('Marked as lost'),
                  );
                  if (ok) widget.onDone();
                },
                child: Text(tr('Mark as lost')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReassignForm extends StatefulWidget {
  const _ReassignForm({required this.lead, required this.onDone});

  final LeadDetail lead;
  final VoidCallback onDone;

  @override
  State<_ReassignForm> createState() => _ReassignFormState();
}

class _ReassignFormState extends State<_ReassignForm> {
  late final Future<ReassignOptions> _options = backendOf(context)
      .reassignOptions(widget.lead.id);
  Future<List<Choice>>? _members;
  int? _teamId;
  int? _userId;
  int? _reasonId;

  void _pickTeam(int? teamId) {
    setState(() {
      _teamId = teamId;
      _userId = null;
      _members = teamId == null ? null : backendOf(context).teamMembers(teamId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _FormBox(
      children: [
        AsyncBody<ReassignOptions>(
          future: _options,
          builder: (context, options) {
            if (_teamId == null &&
                options.defaultTeam != null &&
                _members == null) {
              _teamId = options.defaultTeam!.id;
              _members = backendOf(context).teamMembers(_teamId!);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceDropdown(
                  label: tr('Team'),
                  choices: options.teams,
                  value: _teamId,
                  onChanged: _pickTeam,
                ),
                const SizedBox(height: 10),
                if (_members != null)
                  FutureBuilder<List<Choice>>(
                    future: _members,
                    builder: (context, snapshot) => ChoiceDropdown(
                      label: tr('Salesperson'),
                      choices: snapshot.data ?? const [],
                      value: _userId,
                      onChanged: (v) => setState(() => _userId = v),
                    ),
                  ),
                const SizedBox(height: 10),
                ChoiceDropdown(
                  label: tr('Reason'),
                  choices: options.reasons,
                  value: _reasonId,
                  onChanged: (v) => setState(() => _reasonId = v),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: _teamId == null || _userId == null
                      ? null
                      : () async {
                          final backend = backendOf(context);
                          final ok = await runAction(
                            context,
                            () => backend.reassign(
                              widget.lead.id,
                              teamId: _teamId!,
                              userId: _userId!,
                              reasonId: _reasonId,
                            ),
                            success: tr('Lead re-assigned'),
                          );
                          if (ok) widget.onDone();
                        },
                  child: Text(tr('Re-assign lead')),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
