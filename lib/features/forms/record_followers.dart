import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'form_widgets.dart';

/// The followers of a record, like the chatter of Odoo: follow it (its
/// messages reach the inbox), see who follows it, send them a message.
/// Nothing is shown for models without a chatter.
class RecordFollowersCard extends StatefulWidget {
  const RecordFollowersCard({
    super.key,
    required this.model,
    required this.id,
    this.onPosted,
  });

  final String model;
  final int id;

  /// After a message is sent (the page reloads its history).
  final VoidCallback? onPosted;

  @override
  State<RecordFollowersCard> createState() => _RecordFollowersCardState();
}

class _RecordFollowersCardState extends State<RecordFollowersCard> {
  late Future<RecordFollowers?> _followers = _load();

  Future<RecordFollowers?> _load() =>
      backendOf(context)
          .followers(widget.model, widget.id)
          .then<RecordFollowers?>((value) => value, onError: (_) => null);

  void _reload() {
    setState(() {
      _followers = _load();
    });
  }

  Future<void> _follow(bool on) async {
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.follow(widget.model, widget.id, on: on),
      success: on
          ? tr('You follow it: its messages reach your inbox.')
          : tr('You no longer follow it.'),
    );
    if (ok && mounted) _reload();
  }

  Future<void> _send() async {
    final message = await showModalBottomSheet<(String, List<Choice>)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      builder: (_) => const _MessageSheet(),
    );
    if (message == null || !mounted) return;
    final (text, notify) = message;
    final backend = backendOf(context);
    final ok = await runAction(
      context,
      () => backend.sendMessage(
        widget.model,
        widget.id,
        text.trim(),
        notify: [for (final c in notify) c.id],
      ),
      success: tr('Message sent'),
    );
    if (ok && mounted) {
      _reload();
      widget.onPosted?.call();
    }
  }

  void _showAll(List<Choice> people) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.cream,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: tr('Followers · {count}', {'count': people.length}),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final person in people)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _Avatar(name: person.name),
                        title: Text(
                          person.name,
                          style: AppText.body(15, weight: FontWeight.w500),
                        ),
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RecordFollowers?>(
      future: _followers,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return const SizedBox.shrink();
        final people = data.people;
        const shown = 6;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SectionCard(
            title: tr('Followers · {count}', {'count': people.length}),
            trailing: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: data.following
                    ? AppColors.green
                    : AppColors.goldDark,
                visualDensity: VisualDensity.compact,
              ),
              icon: Icon(
                data.following
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                size: 18,
              ),
              onPressed: () => _follow(!data.following),
              label: Text(data.following ? tr('Following') : tr('Follow')),
            ),
            children: [
              if (people.isEmpty)
                Text(
                  tr('Nobody follows it yet.'),
                  style: AppText.body(13, color: AppColors.muted),
                )
              else
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showAll(people),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        for (final person in people.take(shown))
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: Tooltip(
                              message: person.name,
                              child: _Avatar(name: person.name),
                            ),
                          ),
                        if (people.length > shown)
                          Text(
                            '+${people.length - shown}',
                            style: AppText.body(
                              13,
                              color: AppColors.muted,
                              weight: FontWeight.w600,
                            ),
                          ),
                        const Spacer(),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              if (data.canPost) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.send_rounded, size: 18),
                  onPressed: _send,
                  label: Text(tr('Send message')),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final words = name.trim().split(RegExp(r'\s+'));
    final initials = [
      for (final w in words.take(2))
        if (w.isNotEmpty) w.characters.first,
    ].join().toUpperCase();
    return CircleAvatar(
      radius: 16,
      backgroundColor: AppColors.goldSoft,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: AppText.body(
          11.5,
          color: AppColors.goldText,
          weight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// "Send message": the text, and the people to notify besides the
/// followers (a mention).
class _MessageSheet extends StatefulWidget {
  const _MessageSheet();

  @override
  State<_MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<_MessageSheet> {
  final _text = TextEditingController();
  final _notify = <Choice>[];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _addPerson() async {
    final backend = backendOf(context);
    final person = await pickRecord(
      context,
      title: tr('Notify'),
      // the partners of the internal users
      search: (text) => backend.nameSearch(
        'res.partner',
        text,
        domain: [
          ['user_ids.share', '=', false],
        ],
      ),
    );
    if (person == null || _notify.any((p) => p.id == person.id)) return;
    setState(() => _notify.add(person));
  }

  @override
  Widget build(BuildContext context) {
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
                title: tr('Send message'),
                subtitle: tr('Its followers are notified by Odoo.'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr('Write a message'),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final person in _notify)
                    InputChip(
                      avatar: const Icon(
                        Icons.alternate_email_rounded,
                        size: 16,
                      ),
                      label: Text(person.name),
                      onDeleted: () => setState(() => _notify.remove(person)),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.person_add_alt_rounded, size: 18),
                    label: Text(tr('Notify someone')),
                    onPressed: _addPerson,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.send_rounded, size: 18),
                onPressed: _text.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, (
                        _text.text,
                        List.of(_notify),
                      )),
                label: Text(tr('Send')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
