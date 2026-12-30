import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';

import '../core/odoo/odoo_client.dart';
import '../data/crm_backend.dart';
import '../l10n/l10n.dart';
import '../data/models.dart';
import '../state/notification_center.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';

CrmBackend backendOf(BuildContext context) =>
    context.read<SessionController>().backend!;

// ------------------------------------------------------------------ formatting

final _money = NumberFormat.decimalPattern('en_US');

String formatMoney(num? value) =>
    value == null ? '-' : 'EGP ${_money.format(value.round())}';

/// Amount with its currency (EGP when Odoo gives none).

String formatMillions(num? value) => value == null
    ? '-'
    : 'EGP ${(value / 1000000).toStringAsFixed(value >= 10000000 ? 1 : 2)}M';

String formatDay(DateTime? value) =>
    value == null ? '-' : appDateFormat('d MMM yyyy').format(value);

String formatShortDay(DateTime? value) =>
    value == null ? '-' : appDateFormat('d MMM').format(value);

String formatTime(DateTime value) => appDateFormat('HH:mm').format(value);

String formatDateTime(DateTime value) =>
    appDateFormat('EEE d MMM · HH:mm').format(value);

String waitLabel(int days) {
  if (days <= 0) return tr('Today');
  if (days == 1) return tr('Waiting 1 day');
  return tr('Waiting {days} days', {'days': days});
}

/// An Odoo label for the screen: translated, and shouted words written as
/// titles ("CFO APPROVE" → "CFO Approve"); short words (CFO, HR, IT) stay
/// capitals, they are acronyms.
String niceLabel(String label) {
  final text = tr(label);
  return text.replaceAllMapped(
    RegExp(r'\b([A-Z])([A-Z]{3,})\b'),
    (m) => '${m[1]}${m[2]!.toLowerCase()}',
  );
}

/// The direction of a text: [rtl] when it is known (set by a file), else
/// by its first letters (Arabic: right to left, Latin: left to right), else
/// [fallback]. Texts of the users (messages, notes) are written in either
/// language, whatever the language of the app.
TextDirection textDirectionOf(String text, bool? rtl, TextDirection fallback) {
  if (rtl != null) return rtl ? TextDirection.rtl : TextDirection.ltr;
  for (final c in text.runes) {
    if ((c >= 0x0590 && c <= 0x08FF) ||
        (c >= 0xFB1D && c <= 0xFDFF) ||
        (c >= 0xFE70 && c <= 0xFEFF)) {
      return TextDirection.rtl;
    }
    if ((c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        (c >= 0xC0 && c <= 0x24F)) {
      return TextDirection.ltr;
    }
  }
  return fallback;
}

/// A text of a user, in its own direction (see [textDirectionOf]).
class UserText extends StatelessWidget {
  const UserText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.besideTheApps = false,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// On the side of the app's own texts, for a line among them.
  final bool besideTheApps;

  @override
  Widget build(BuildContext context) {
    final app = Directionality.of(context);
    final direction = textDirectionOf(text, null, app);
    return SizedBox(
      width: double.infinity,
      child: Text(
        text,
        textDirection: direction,
        textAlign: besideTheApps && direction != app
            ? TextAlign.end
            : TextAlign.start,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}

/// The section of a list a date falls in: Today, Yesterday, This week,
/// then by month ("October 2026").
String dateGroup(DateTime? date, {DateTime? now}) {
  if (date == null) return tr('No date');
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(date.toLocal());
  final days = today.difference(day).inDays;
  if (days <= 0) return tr('Today');
  if (days == 1) return tr('Yesterday');
  if (days < 7) return tr('This week');
  if (day.year == today.year && day.month == today.month) {
    return tr('Earlier this month');
  }
  return appDateFormat('MMMM y').format(day);
}

String sinceLabel(DateTime? date) {
  if (date == null) return tr('No action yet');
  final days = DateTime.now().difference(date).inDays;
  if (days <= 0) return tr('Today');
  if (days == 1) return tr('Yesterday');
  return tr('{days} days', {'days': days});
}

// ------------------------------------------------------------------ errors & actions

String errorText(Object error) =>
    error is OdooException ? error.message : '$error';

/// The page of a record tells that it is on the screen ([shown]: its data
/// came): the user's notifications about it are read.
void readNotifications(
  BuildContext context,
  String model,
  int id,
  Future<Object?> shown,
) {
  final center = context.read<NotificationCenter>();
  shown.then((_) => center.recordOpened(model, id), onError: (_) {});
}

void handleError(BuildContext context, Object error) {
  if (error is OdooException && error.isSessionExpired) {
    context.read<SessionController>().sessionExpired();
    return;
  }
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(errorText(error))));
}

/// Runs an action with a blocking progress dialog; shows Odoo's message on
/// failure. A sheet covers the messages of the page: on one, the refusal is a
/// dialog, unless the sheet shows it itself with [onError].
Future<bool> runAction(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
  ValueChanged<String>? onError,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        const Center(child: CircularProgressIndicator(color: AppColors.gold)),
  );
  try {
    await action();
    navigator.pop();
    if (success != null && context.mounted) {
      // the news of this action at once, not after the previous one's
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } catch (error) {
    navigator.pop();
    if (!context.mounted) return false;
    if (error is OdooException && error.isSessionExpired) {
      handleError(context, error);
    } else if (onError != null) {
      onError(errorText(error));
    } else if (ModalRoute.of(context) is ModalBottomSheetRoute) {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Not done')),
          content: Text(errorText(error)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('OK')),
            ),
          ],
        ),
      );
    } else {
      handleError(context, error);
    }
    return false;
  }
}

/// FutureBuilder with the app's loading, error and retry states.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.future,
    required this.builder,
    this.onRetry,
    this.loading,
  });

  final Future<T>? future;
  final Widget Function(BuildContext context, T data) builder;
  final VoidCallback? onRetry;

  /// Shown while loading (default: a spinner).
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error!;
          if (error is OdooException && error.isSessionExpired) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) {
                context.read<SessionController>().sessionExpired();
              }
            });
          }
          return ErrorState(message: errorText(error), onRetry: onRetry);
        }
        if (!snapshot.hasData) {
          if (loading != null) return loading!;
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(color: AppColors.gold),
            ),
          );
        }
        return builder(context, snapshot.data as T);
      },
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: AppColors.muted,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.body(14, color: AppColors.muted),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: 160,
                child: OutlinedButton(
                  onPressed: onRetry,
                  child: Text(tr('Try again')),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: AppColors.gold),
          const SizedBox(height: 12),
          Text(title, style: AppText.display(20), textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              style: AppText.body(14, color: AppColors.muted),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ building blocks

class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.padding,
    this.highlight = false,
  });

  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    // a Material (not a colored box) so list tiles and switches inside show their ink
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: highlight ? AppColors.gold : AppColors.line),
      ),
      child: Container(
        width: double.infinity,
        padding: padding ?? const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title!.toUpperCase(),
                        style: AppText.label(
                          color: highlight
                              ? AppColors.goldText
                              : AppColors.muted,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.last = false});

  final String label;
  final String? value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // the label takes at most ~40% of the row; the value fills the rest, right-aligned
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.4,
            ),
            child: Text(label, style: AppText.body(14, color: AppColors.muted)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value == null || value!.isEmpty ? '-' : value!,
              textAlign: TextAlign.end,
              style: AppText.body(14, weight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Selectable pill: dark when selected (or gold-soft with [soft]).
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.soft = false,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool soft;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final background = selected
        ? (soft ? AppColors.goldSoft : AppColors.espresso)
        : AppColors.surface;
    final foreground = selected
        ? (soft ? AppColors.goldText : AppColors.cream)
        : AppColors.ink;
    final border = selected
        ? (soft ? AppColors.gold : AppColors.espresso)
        : AppColors.line;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: background,
        shape: StadiumBorder(side: BorderSide(color: border)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body(
                        13,
                        color: foreground,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      trailing!,
                      style: AppText.body(
                        12,
                        color: selected && !soft
                            ? AppColors.gold
                            : AppColors.muted,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(
    this.text, {
    super.key,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  factory StatusBadge.late(String text) => StatusBadge(
    text,
    background: AppColors.redSoft,
    foreground: AppColors.red,
  );

  factory StatusBadge.ok(String text) => StatusBadge(
    text,
    background: AppColors.greenSoft,
    foreground: AppColors.green,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.body(12, color: foreground, weight: FontWeight.w600),
      ),
    );
  }
}

/// Badge colors by lead stage position.
(Color, Color) stageColors(String? stage) {
  final name = (stage ?? '').toLowerCase();
  if (name.contains('reserv') ||
      name.contains('contract') ||
      name.contains('won') ||
      name.contains('deal')) {
    return (AppColors.greenSoft, AppColors.green);
  }
  if (name.contains('negotiat')) return (AppColors.redSoft, AppColors.red);
  if (name.contains('meeting') || name.contains('visit')) {
    return (AppColors.goldSoft, AppColors.goldText);
  }
  if (name.contains('contact') || name.contains('follow')) {
    return (AppColors.amberSoft, AppColors.amber);
  }
  if (name.contains('not interest') || name.contains('lost')) {
    return (AppColors.greySoft, AppColors.grey);
  }
  return (AppColors.blueSoft, AppColors.blue);
}

(Color, Color, String) unitStatusStyle(UnitStatus status) => switch (status) {
  UnitStatus.free => (AppColors.greenSoft, AppColors.green, tr('Available')),
  UnitStatus.pending => (AppColors.amberSoft, AppColors.amber, tr('Pending')),
  UnitStatus.preReserved => (
    AppColors.redSoft,
    AppColors.red,
    tr('Pre-reserved'),
  ),
  UnitStatus.reserved => (AppColors.redSoft, AppColors.red, tr('Reserved')),
  UnitStatus.contracted => (
    AppColors.greySoft,
    AppColors.grey,
    tr('Contracted'),
  ),
  UnitStatus.sold => (AppColors.greySoft, AppColors.grey, tr('Sold')),
  UnitStatus.hold => (AppColors.blueSoft, AppColors.blue, tr('Hold')),
  UnitStatus.freeze => (AppColors.blueSoft, AppColors.blue, tr('Frozen')),
  UnitStatus.other => (AppColors.greySoft, AppColors.grey, tr('Other')),
};

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dark = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        foregroundColor: dark ? AppColors.cream : AppColors.espresso,
        backgroundColor: dark ? Colors.transparent : AppColors.surface,
        side: BorderSide(color: dark ? AppColors.espressoLine : AppColors.line),
      ),
    );
  }
}

/// Bottom sheet handle + title used by every sheet in the app.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 5,
            margin: const EdgeInsets.only(top: 10, bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFD8CDBE),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
        Text(title, style: AppText.display(22)),
        if (subtitle != null)
          Text(subtitle!, style: AppText.body(13, color: AppColors.muted)),
      ],
    );
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text.toUpperCase(), style: AppText.label()),
  );
}

/// Dropdown over Odoo records (id + name).
class ChoiceDropdown extends StatelessWidget {
  const ChoiceDropdown({
    super.key,
    required this.label,
    required this.choices,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<Choice> choices;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      initialValue: choices.any((c) => c.id == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final choice in choices)
          DropdownMenuItem(
            value: choice.id,
            child: Text(choice.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Grey cards in the shape of the records, while they load.
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.count = 4});

  final int count;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget _bar(double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: AppColors.line,
      borderRadius: BorderRadius.circular(6),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_pulse),
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          for (var i = 0; i < widget.count; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: AppColors.line,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _bar(120, 12),
                            const SizedBox(height: 8),
                            _bar(80, 10),
                          ],
                        ),
                      ),
                      _bar(64, 18),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _bar(double.infinity, 12),
                  const SizedBox(height: 12),
                  Row(children: [_bar(110, 10), const Spacer(), _bar(90, 14)]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
