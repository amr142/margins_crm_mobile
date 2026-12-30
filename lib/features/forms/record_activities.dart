import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'form_widgets.dart';

/// The icon of an activity, by its type's Font Awesome icon or category.
IconData activityIcon(String? icon, [String? category]) => switch (icon) {
  'fa-phone' || 'fa-phone-square' || 'fa-mobile' => Icons.phone_outlined,
  'fa-envelope' || 'fa-envelope-o' || 'fa-at' => Icons.mail_outline_rounded,
  'fa-users' || 'fa-calendar' || 'fa-handshake-o' => Icons.groups_outlined,
  'fa-upload' ||
  'fa-file' ||
  'fa-file-o' ||
  'fa-file-text-o' ||
  'fa-paperclip' => Icons.upload_file_outlined,
  'fa-check' ||
  'fa-tasks' ||
  'fa-check-square-o' ||
  'fa-check-circle' => Icons.task_alt_rounded,
  'fa-whatsapp' || 'fa-comments' => Icons.chat_outlined,
  _ => switch (category) {
    'phonecall' => Icons.phone_outlined,
    'meeting' => Icons.groups_outlined,
    'upload_file' => Icons.upload_file_outlined,
    _ => Icons.event_note_outlined,
  },
};

/// When an activity is due: "Today", "Tomorrow", "Due in 3 days", "2 days
/// late".
String dueLabel(int daysLeft) {
  if (daysLeft < -1) return tr('{days} days late', {'days': -daysLeft});
  if (daysLeft == -1) return tr('1 day late');
  if (daysLeft == 0) return tr('Today');
  if (daysLeft == 1) return tr('Tomorrow');
  return tr('Due in {days} days', {'days': daysLeft});
}

/// The planned activities of a record, like the chatter of Odoo: what is
/// due and by whom; mark one done, schedule another. Nothing is shown for
/// models without activities.
class RecordActivitiesCard extends StatefulWidget {
  const RecordActivitiesCard({
    super.key,
    required this.model,
    required this.id,
    this.onChanged,
  });

  final String model;
  final int id;

  /// After an activity is done or scheduled (the page reloads its history).
  final VoidCallback? onChanged;

  @override
  State<RecordActivitiesCard> createState() => _RecordActivitiesCardState();
}

class _RecordActivitiesCardState extends State<RecordActivitiesCard> {
  late Future<RecordActivities?> _activities = _load();

  Future<RecordActivities?> _load() =>
      backendOf(context)
          .activities(widget.model, widget.id)
          .then<RecordActivities?>((value) => value, onError: (_) => null);

  void _reload() {
    setState(() {
      _activities = _load();
    });
  }

  Future<void> _done(RecordActivity activity) async {
    final feedback = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      builder: (_) => _DoneSheet(activity: activity),
    );
    if (feedback == null || !mounted) return;
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.markActivityDone(activity.id, feedback: feedback),
      success: tr('Activity done'),
    );
    if (ok && mounted) {
      _reload();
      widget.onChanged?.call();
    }
  }

  Future<void> _schedule() async {
    final input = await showModalBottomSheet<_NewActivity>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      builder: (_) => _ScheduleSheet(model: widget.model),
    );
    if (input == null || !mounted) return;
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.scheduleActivity(
        widget.model,
        widget.id,
        typeId: input.type.id,
        deadline: input.deadline,
        summary: input.summary,
        note: input.note,
        userId: input.user?.id,
      ),
      success: tr('Activity scheduled'),
    );
    if (ok && mounted) {
      _reload();
      widget.onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RecordActivities?>(
      future: _activities,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null || (data.items.isEmpty && !data.canSchedule)) {
          return const SizedBox.shrink();
        }
        final items = data.items;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SectionCard(
            title: items.isEmpty
                ? tr('Planned activities')
                : tr('Planned activities · {count}', {'count': items.length}),
            trailing: data.canSchedule
                ? TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.goldDark,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.more_time_rounded, size: 18),
                    onPressed: _schedule,
                    label: Text(tr('Schedule')),
                  )
                : null,
            children: [
              if (items.isEmpty)
                Text(
                  tr('Nothing planned.'),
                  style: AppText.body(13, color: AppColors.muted),
                ),
              for (final (index, activity) in items.indexed)
                _ActivityTile(
                  activity: activity,
                  last: index == items.length - 1,
                  onDone: activity.canWrite ? () => _done(activity) : null,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.activity,
    required this.last,
    this.onDone,
  });

  final RecordActivity activity;
  final bool last;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final days = activity.daysLeft();
    final (color, soft) = days < 0
        ? (AppColors.red, AppColors.redSoft)
        : days == 0
        ? (AppColors.amber, AppColors.amberSoft)
        : (AppColors.green, AppColors.greenSoft);
    final summary = activity.summary;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
            child: Icon(
              activityIcon(activity.icon, activity.category),
              color: color,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UserText(
                  summary == null
                      ? activity.type
                      : '${activity.type}: $summary',
                  style: AppText.body(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  [dueLabel(days), ?activity.user].join(' · '),
                  style: AppText.body(
                    12.5,
                    color: color,
                    weight: FontWeight.w500,
                  ),
                ),
                if (activity.note != null) ...[
                  const SizedBox(height: 4),
                  UserText(
                    activity.note!,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(
                      13,
                      color: AppColors.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onDone != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.green,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: onDone,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(tr('Done')),
            ),
        ],
      ),
    );
  }
}

/// "Mark done": an optional feedback, logged on the record by Odoo.
class _DoneSheet extends StatefulWidget {
  const _DoneSheet({required this.activity});

  final RecordActivity activity;

  @override
  State<_DoneSheet> createState() => _DoneSheetState();
}

class _DoneSheetState extends State<_DoneSheet> {
  final _feedback = TextEditingController();

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activity = widget.activity;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: tr('Mark as done'),
                subtitle: activity.summary == null
                    ? activity.type
                    : '${activity.type}: ${activity.summary}',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _feedback,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('Feedback (optional)'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 18),
                onPressed: () => Navigator.pop(context, _feedback.text),
                label: Text(tr('Mark as done')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewActivity {
  const _NewActivity({
    required this.type,
    required this.deadline,
    this.summary = '',
    this.note = '',
    this.user,
  });

  final ActivityType type;
  final DateTime deadline;
  final String summary;
  final String note;

  /// Null: the current user.
  final Choice? user;
}

/// "Schedule activity": its type, summary, due date, assignee and note,
/// like Odoo's activity form.
class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.model});

  final String model;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late final Future<List<ActivityType>> _types = backendOf(context)
      .activityTypes(widget.model);
  final _summary = TextEditingController();
  final _note = TextEditingController();
  ActivityType? _type;
  DateTime? _deadline;

  /// The due date was picked: a new type does not change it.
  bool _datePicked = false;
  Choice? _user;

  @override
  void dispose() {
    _summary.dispose();
    _note.dispose();
    super.dispose();
  }

  void _pickType(ActivityType type) {
    setState(() {
      _type = type;
      if (!_datePicked) _deadline = type.dueFrom(DateTime.now());
    });
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 3 * 365)),
    );
    if (picked == null) return;
    setState(() {
      _deadline = picked;
      _datePicked = true;
    });
  }

  Future<void> _pickUser() async {
    final backend = backendOf(context);
    final user = await pickRecord(
      context,
      title: tr('Assigned to'),
      search: (text) => backend.nameSearch(
        'res.users',
        text,
        domain: [
          ['share', '=', false],
        ],
      ),
    );
    if (user != null) setState(() => _user = user);
  }

  @override
  Widget build(BuildContext context) {
    final me = backendOf(context).user.name;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: tr('Schedule activity'),
                subtitle: tr('Odoo tells the assignee.'),
              ),
              const SizedBox(height: 12),
              FieldLabel(tr('Activity type')),
              FutureBuilder<List<ActivityType>>(
                future: _types,
                builder: (context, snapshot) {
                  final types = snapshot.data;
                  if (snapshot.hasError) {
                    return Text(
                      errorText(snapshot.error!),
                      style: AppText.body(13, color: AppColors.red),
                    );
                  }
                  if (types == null) {
                    return const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(
                        child: CircularProgressIndicator(color: AppColors.gold),
                      ),
                    );
                  }
                  if (_type == null && types.isNotEmpty) {
                    // Odoo's first type, like its form
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _type == null) _pickType(types.first);
                    });
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in types)
                        ChoiceChip(
                          avatar: Icon(activityIcon(type.icon), size: 18),
                          label: Text(type.name),
                          selected: _type?.id == type.id,
                          showCheckmark: false,
                          selectedColor: AppColors.goldSoft,
                          onSelected: (_) => _pickType(type),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              FieldLabel(tr('Summary')),
              TextField(
                controller: _summary,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: _type?.summary ?? tr('e.g. Discuss the offer'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _SheetTile(
                      label: tr('Due date'),
                      value: _deadline == null ? '—' : formatDay(_deadline),
                      icon: Icons.event_outlined,
                      onTap: _pickDate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SheetTile(
                      label: tr('Assigned to'),
                      value: _user?.name ?? me,
                      icon: Icons.person_outline_rounded,
                      onTap: _pickUser,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FieldLabel(tr('Note')),
              TextField(
                controller: _note,
                minLines: 2,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('Details for the assignee (optional)'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.more_time_rounded, size: 18),
                onPressed: _type == null || _deadline == null
                    ? null
                    : () => Navigator.pop(
                        context,
                        _NewActivity(
                          type: _type!,
                          deadline: _deadline!,
                          summary: _summary.text,
                          note: _note.text,
                          user: _user,
                        ),
                      ),
                label: Text(tr('Schedule')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetTile extends StatelessWidget {
  const _SheetTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.goldDark),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppText.body(11.5, color: AppColors.muted),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(14, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
