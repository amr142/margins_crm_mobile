import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/odoo/form_view.dart';
import '../../data/form_values.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'attachment_viewer.dart';

/// The label of a field: the arch's, else Odoo's own.
String fieldLabel(FormLayout layout, OdooFormField field) =>
    field.label ?? '${layout.fields[field.name]?['string'] ?? field.name}';

String _plain(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .trim();

/// A value as text, for the read-only form.
String? displayValue(
  Map<String, dynamic> description,
  dynamic value, {
  String field = '',
}) {
  switch (description['type']) {
    case 'many2one':
      return value is Choice ? value.name : null;
    case 'many2many':
      return value is List<Choice> && value.isNotEmpty
          ? value.map((c) => c.name).join(', ')
          : null;
    case 'one2many':
      return value is List<FormLine> && value.isNotEmpty
          ? tr('{count} lines', {'count': value.length})
          : null;
    case 'boolean':
      return value == true ? tr('Yes') : tr('No');
    case 'selection':
      final options = description['selection'] as List? ?? const [];
      for (final option in options) {
        if (option is List && option.first == value) return '${option[1]}';
      }
      return value is String ? value : null;
    case 'date':
      final date = OdooDates.parse(value);
      return date == null ? null : appDateFormat('d MMM y').format(date);
    case 'datetime':
      final date = OdooDates.parse(value);
      return date == null ? null : appDateFormat('d MMM y, HH:mm').format(date);
    case 'monetary':
      return value is num && value != 0 ? formatAmount(value, null) : null;
    case 'float':
      if (value is! num || value == 0) return null;
      // amounts in float fields (amount, price, total...)
      if (RegExp(r'amount|price|total|cost|payment').hasMatch(field)) {
        return formatAmount(value, null);
      }
      return value == value.roundToDouble()
          ? value.toStringAsFixed(0)
          : value.toStringAsFixed(2);
    case 'integer':
      return value is num && value != 0 ? '$value' : null;
    case 'html':
      final text = value is String ? _plain(value) : '';
      return text.isEmpty ? null : text;
    case 'binary':
    case 'image':
      return value != null && value != false ? tr('File attached') : null;
    default:
      final text = value is String ? value.trim() : null;
      return text == null || text.isEmpty ? null : text;
  }
}

/// The form of a record read-only: its sections, fields and lines, as the
/// Odoo form shows them to the user (same conditions).
class FormDetailsView extends StatefulWidget {
  const FormDetailsView({
    super.key,
    required this.values,
    required this.uid,
    this.afterStatusbar,
  });

  final FormValues values;
  final int uid;

  /// Shown right under the statusbar (the record's files).
  final Widget? afterStatusbar;

  @override
  State<FormDetailsView> createState() => _FormDetailsViewState();
}

class _FormDetailsViewState extends State<FormDetailsView> {
  String? _page;

  bool _isFiles(Map<String, dynamic>? d) =>
      d != null && d['type'] == 'many2many' && d['relation'] == 'ir.attachment';

  /// The rows of a section; empty when nothing to show.
  List<Widget> _rows(FormSection section, Map<String, Object?> context0) {
    final layout = widget.values.layout;
    final rows = <Widget>[];
    for (final field in section.items) {
      if (formCondition(field.invisible, context0)) continue;
      final description = layout.fields[field.name];
      if (description == null) continue;
      final value = widget.values.values[field.name];
      final label = fieldLabel(layout, field);
      if (description['type'] == 'one2many' && value is List<FormLine>) {
        if (value.isEmpty) continue;
        rows.add(
          _LinesTable(layout: layout, field: field, lines: value, title: label),
        );
        continue;
      }
      if (_isFiles(description) && value is List<Choice>) {
        if (value.isEmpty) continue;
        rows.add(_FileChips(label: label, files: value));
        continue;
      }
      final text = displayValue(description, value, field: field.name);
      if (text == null) continue;
      rows.add(_Row(label: label, value: text));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final layout = values.layout;
    final context0 = values.evalContext(widget.uid);
    final children = <Widget>[];
    children.add(_Statusbar(values: values));
    if (widget.afterStatusbar != null) children.add(widget.afterStatusbar!);

    // groups outside the notebook: cards
    for (final section in layout.sections) {
      if (section.isTitle || section.isPage) continue;
      if (formCondition(section.invisible, context0)) continue;
      final rows = _rows(section, context0);
      if (rows.isEmpty) continue;
      children
        ..add(
          SectionCard(title: section.title ?? tr('Details'), children: rows),
        )
        ..add(const SizedBox(height: 12));
    }

    // the notebook: one tab per page that has something to show
    final pages = <String, List<Widget>>{};
    for (final section in layout.sections) {
      if (!section.isPage) continue;
      if (formCondition(section.pageInvisible, context0)) continue;
      if (formCondition(section.invisible, context0)) continue;
      final rows = _rows(section, context0);
      if (rows.isEmpty) continue;
      final page = pages.putIfAbsent(section.page!, () => []);
      if (section.title != null && section.title != section.page) {
        page.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text(section.title!.toUpperCase(), style: AppText.label()),
          ),
        );
      }
      page.addAll(rows);
    }
    if (pages.isNotEmpty) {
      final selected = pages.containsKey(_page) ? _page! : pages.keys.first;
      children
        ..add(
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final name in pages.keys) ...[
                  Pill(
                    label: name.isEmpty ? tr('Details') : name,
                    soft: true,
                    selected: name == selected,
                    onTap: () => setState(() => _page = name),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        )
        ..add(const SizedBox(height: 8))
        ..add(SectionCard(children: pages[selected]!))
        ..add(const SizedBox(height: 12));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// The statusbar of the form: the steps, the current one highlighted and
/// scrolled into view, with "step 3 of 7" above.
class _Statusbar extends StatefulWidget {
  const _Statusbar({required this.values});

  final FormValues values;

  @override
  State<_Statusbar> createState() => _StatusbarState();
}

class _StatusbarState extends State<_Statusbar> {
  final _current = GlobalKey();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // the current step in the middle of the bar (only the bar scrolls)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _current.currentContext?.findRenderObject();
      if (box == null || !_scroll.hasClients) return;
      final offset = RenderAbstractViewport.maybeOf(box)
          ?.getOffsetToReveal(box, 0.5)
          .offset;
      if (offset == null) return;
      _scroll.jumpTo(
        offset.clamp(0.0, _scroll.position.maxScrollExtent).toDouble(),
      );
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.values;
    final layout = values.layout;
    final field = layout.statusbarField;
    if (field == null) return const SizedBox.shrink();
    final description = layout.fields[field];
    final current = values.values[field];
    final options = [
      for (final o in description?['selection'] as List? ?? const [])
        if (o is List) ('${o[0]}', '${o[1]}'),
    ];
    if (options.isEmpty || current == null) return const SizedBox.shrink();
    final currentIndex = options.indexWhere((o) => o.$1 == current);
    // the steps Odoo always shows, plus the current one
    final shown = [
      for (final (i, o) in options.indexed)
        if (layout.statusbarVisible.isEmpty ||
            layout.statusbarVisible.contains(o.$1) ||
            i == currentIndex)
          (i, o),
    ];
    final position = shown.indexWhere((s) => s.$1 == currentIndex);
    // rejected or cancelled: it left the steps, those before it in the list
    // (Approved...) were not all done
    final stopped = RegExp('reject|refus|cancel').hasMatch('$current');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (position >= 0 && shown.length > 1 && !stopped) ...[
            Row(
              children: [
                Text(
                  tr('Step {n} of {total}', {
                    'n': position + 1,
                    'total': shown.length,
                  }),
                  style: AppText.body(
                    12,
                    color: AppColors.muted,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: (position + 1) / shown.length,
                      minHeight: 5,
                      color: AppColors.gold,
                      backgroundColor: AppColors.line,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            height: 34,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (index, (i, (_, label))) in shown.indexed) ...[
                    if (index > 0)
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppColors.muted,
                      ),
                    _step(
                      niceLabel(label),
                      done: !stopped && currentIndex >= 0 && i < currentIndex,
                      now: i == currentIndex,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(String label, {required bool done, required bool now}) {
    return Container(
      key: now ? _current : null,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: now
            ? AppColors.espresso
            : (done ? AppColors.goldSoft : AppColors.surface),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: now ? AppColors.espresso : AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (done) ...[
            const Icon(
              Icons.check_rounded,
              size: 14,
              color: AppColors.goldText,
            ),
            const SizedBox(width: 4),
          ],
          if (now) ...[
            const Icon(
              Icons.radio_button_checked_rounded,
              size: 14,
              color: AppColors.gold,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: AppText.body(
              12,
              color: now
                  ? AppColors.cream
                  : (done ? AppColors.goldText : AppColors.muted),
              weight: now ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Files of an attachment field: each opens in the app.
class _FileChips extends StatelessWidget {
  const _FileChips({required this.label, required this.files});

  final String? label;
  final List<Choice> files;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(label!, style: AppText.body(13, color: AppColors.muted)),
          const SizedBox(height: 6),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final file in files)
              ActionChip(
                avatar: Icon(
                  fileIcon(file.name),
                  size: 18,
                  color: AppColors.goldDark,
                ),
                label: Text(file.name, overflow: TextOverflow.ellipsis),
                onPressed: () => openAttachment(
                  context,
                  Attachment(id: file.id, name: file.name),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(label, style: AppText.body(13, color: AppColors.muted)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppText.body(14, weight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}

class _LinesTable extends StatelessWidget {
  const _LinesTable({
    required this.layout,
    required this.field,
    required this.lines,
    required this.title,
  });

  final FormLayout layout;
  final OdooFormField field;
  final List<FormLine> lines;
  final String title;

  static bool _isFiles(Map<String, dynamic>? d) =>
      d != null && d['type'] == 'many2many' && d['relation'] == 'ir.attachment';

  static bool _isText(Map<String, dynamic>? d) =>
      d != null && (d['type'] == 'char' || d['type'] == 'text');

  @override
  Widget build(BuildContext context) {
    final relation = layout.fields[field.name]?['relation'];
    final sub = layout.subFields[relation] ?? const {};
    final all = [
      for (final c in field.subview?.columns ?? const <OdooFormField>[])
        if (sub.containsKey(c.name) && c.widget != 'handle') c,
    ];
    // three columns in the row, the words of the others (notes) and the
    // files (documents) under it
    final plain = [
      for (final c in all)
        if (!_isFiles(sub[c.name])) c,
    ];
    final columns = plain.take(3).toList();
    final notes = [
      for (final c in plain.skip(3))
        if (_isText(sub[c.name])) c,
    ];
    final fileColumns = [
      for (final c in all)
        if (_isFiles(sub[c.name])) c,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppText.body(13, color: AppColors.muted)),
          const SizedBox(height: 6),
          for (final line in lines)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (columns.isEmpty)
                    Text('#${line.id ?? '-'}')
                  else
                    Row(
                      children: [
                        for (final (i, c) in columns.indexed)
                          Expanded(
                            flex: i == 0 ? 3 : 2,
                            child: Text(
                              displayValue(
                                    sub[c.name]!,
                                    line.values[c.name],
                                    field: c.name,
                                  ) ??
                                  '-',
                              textAlign: i == 0
                                  ? TextAlign.start
                                  : TextAlign.end,
                              style: AppText.body(
                                13,
                                weight: i == 0
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                      ],
                    ),
                  for (final c in notes)
                    if (displayValue(sub[c.name]!, line.values[c.name])
                        case final String text)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          text,
                          style: AppText.body(12.5, color: AppColors.muted),
                        ),
                      ),
                  for (final c in fileColumns)
                    if (line.values[c.name] is List<Choice> &&
                        (line.values[c.name] as List<Choice>).isNotEmpty)
                      _FileChips(
                        label: null,
                        files: line.values[c.name] as List<Choice>,
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- editors

/// The editor of one field, by its Odoo type.
class FieldEditor extends StatelessWidget {
  const FieldEditor({
    super.key,
    required this.label,
    required this.description,
    required this.value,
    required this.onChanged,
    this.required = false,
    this.readonly = false,
    this.error,
    this.placeholder,
    this.relationSearch,
    this.onTextDone,
  });

  final String label;
  final Map<String, dynamic> description;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;
  final bool required;
  final bool readonly;
  final String? error;
  final String? placeholder;

  /// Records of a many2one / many2many field.
  final Future<List<Choice>> Function(String text)? relationSearch;

  /// A text field lost the focus (to run Odoo's onchange once).
  final VoidCallback? onTextDone;

  String get _label => required ? '$label *' : label;

  @override
  Widget build(BuildContext context) {
    final type = description['type'];
    if (readonly) {
      return _ReadonlyField(
        label: label,
        text: displayValue(description, value) ?? '-',
      );
    }
    switch (type) {
      case 'char':
      case 'text':
      case 'html':
        return _TextEditor(
          label: _label,
          value: type == 'html' && value is String ? _plain(value) : value,
          multiline: type != 'char',
          error: error,
          placeholder: placeholder,
          onChanged: onChanged,
          onDone: onTextDone,
        );
      case 'integer':
      case 'float':
      case 'monetary':
        return _TextEditor(
          label: _label,
          value: value is num
              ? (value == value.roundToDouble()
                    ? value.toStringAsFixed(0)
                    : '$value')
              : null,
          number: true,
          error: error,
          onChanged: (text) {
            final parsed = num.tryParse('$text'.replaceAll(',', ''));
            onChanged(type == 'integer' ? parsed?.toInt() : parsed?.toDouble());
          },
          onDone: onTextDone,
        );
      case 'boolean':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: value == true,
          activeThumbColor: AppColors.gold,
          title: Text(label, style: AppText.body(14)),
          onChanged: onChanged,
        );
      case 'selection':
        final options = [
          for (final o in description['selection'] as List? ?? const [])
            if (o is List) (o[0], '${o[1]}'),
        ];
        return DropdownButtonFormField<Object?>(
          key: ValueKey('$label$value'),
          initialValue: options.any((o) => o.$1 == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: _label, errorText: error),
          items: [
            if (!required)
              const DropdownMenuItem<Object?>(value: null, child: Text('-')),
            for (final (key, text) in options)
              DropdownMenuItem<Object?>(value: key, child: Text(text)),
          ],
          onChanged: onChanged,
        );
      case 'date':
      case 'datetime':
        return _DateEditor(
          label: _label,
          value: value,
          withTime: type == 'datetime',
          error: error,
          onChanged: onChanged,
        );
      case 'many2one':
        return _PickerTile(
          label: _label,
          text: value is Choice ? value.name : null,
          error: error,
          onClear: value != null && !required ? () => onChanged(null) : null,
          onTap: relationSearch == null
              ? null
              : () async {
                  final picked = await pickRecord(
                    context,
                    title: label,
                    search: relationSearch!,
                  );
                  if (picked != null) onChanged(picked);
                },
        );
      case 'many2many':
        final chosen = value is List<Choice> ? value : const <Choice>[];
        return _TagsEditor(
          label: _label,
          values: chosen,
          error: error,
          onChanged: onChanged,
          search: relationSearch,
        );
      default:
        return _ReadonlyField(
          label: label,
          text: displayValue(description, value) ?? tr('Edit in Odoo'),
        );
    }
  }
}

class _ReadonlyField extends StatelessWidget {
  const _ReadonlyField({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      enabled: false,
      suffixIcon: const Icon(Icons.lock_outline_rounded, size: 16),
    ),
    child: Text(text, style: AppText.body(15, color: AppColors.muted)),
  );
}

class _TextEditor extends StatefulWidget {
  const _TextEditor({
    required this.label,
    required this.value,
    required this.onChanged,
    this.multiline = false,
    this.number = false,
    this.error,
    this.placeholder,
    this.onDone,
  });

  final String label;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;
  final bool multiline;
  final bool number;
  final String? error;
  final String? placeholder;
  final VoidCallback? onDone;

  @override
  State<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<_TextEditor> {
  late final _controller = TextEditingController(
    text: widget.value == null || widget.value == false
        ? ''
        : '${widget.value}',
  );
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        widget.onDone?.call();
      } else if (widget.number) {
        _selectNumber();
      }
    });
  }

  /// Entering a number selects it, like on the website: typing 5 on a
  /// quantity of 1 gives 5, not 15. A second tap places the cursor.
  void _selectNumber() {
    // after the tap itself placed the cursor
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focus.hasFocus) return;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  @override
  void didUpdateWidget(covariant _TextEditor old) {
    super.didUpdateWidget(old);
    // a value set by Odoo (onchange) while the user is not typing here
    final text = widget.value == null || widget.value == false
        ? ''
        : '${widget.value}';
    if (!_focus.hasFocus && text != _controller.text) _controller.text = text;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    minLines: widget.multiline ? 2 : 1,
    maxLines: widget.multiline ? 6 : 1,
    keyboardType: widget.number
        ? const TextInputType.numberWithOptions(decimal: true, signed: true)
        : (widget.multiline ? TextInputType.multiline : TextInputType.text),
    inputFormatters: widget.number
        ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]'))]
        : null,
    onChanged: widget.onChanged,
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.placeholder,
      errorText: widget.error,
    ),
  );
}

class _DateEditor extends StatelessWidget {
  const _DateEditor({
    required this.label,
    required this.value,
    required this.withTime,
    required this.onChanged,
    this.error,
  });

  final String label;
  final dynamic value;
  final bool withTime;
  final ValueChanged<dynamic> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final current = OdooDates.parse(value);
    return _PickerTile(
      label: label,
      icon: Icons.event_outlined,
      text: current == null
          ? null
          : appDateFormat(withTime ? 'd MMM y, HH:mm' : 'd MMM y')
                .format(current),
      error: error,
      onClear: current == null ? null : () => onChanged(null),
      onTap: () async {
        final now = DateTime.now();
        final day = await showDatePicker(
          context: context,
          initialDate: current ?? now,
          firstDate: DateTime(now.year - 20),
          lastDate: DateTime(now.year + 30),
        );
        if (day == null || !context.mounted) return;
        if (!withTime) {
          onChanged(OdooDates.date(day));
          return;
        }
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(current ?? now),
        );
        if (time == null) return;
        onChanged(
          OdooDates.datetime(
            DateTime(day.year, day.month, day.day, time.hour, time.minute),
          ),
        );
      },
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.label,
    required this.text,
    required this.onTap,
    this.onClear,
    this.error,
    this.icon = Icons.expand_more_rounded,
  });

  final String label;
  final String? text;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final String? error;
  final IconData icon;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: InputDecorator(
      isEmpty: text == null,
      decoration: InputDecoration(
        labelText: label,
        errorText: error,
        suffixIcon: onClear != null
            ? IconButton(
                tooltip: tr('Clear'),
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: onClear,
              )
            : Icon(icon, color: AppColors.muted),
      ),
      child: Text(text ?? '', style: AppText.body(15)),
    ),
  );
}

class _TagsEditor extends StatelessWidget {
  const _TagsEditor({
    required this.label,
    required this.values,
    required this.onChanged,
    this.search,
    this.error,
  });

  final String label;
  final List<Choice> values;
  final ValueChanged<dynamic> onChanged;
  final Future<List<Choice>> Function(String text)? search;
  final String? error;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(labelText: label, errorText: error),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final c in values)
          InputChip(
            label: Text(c.name),
            onDeleted: () => onChanged([
              for (final v in values)
                if (v.id != c.id) v,
            ]),
          ),
        if (search != null)
          ActionChip(
            avatar: const Icon(Icons.add_rounded, size: 18),
            label: Text(tr('Add')),
            onPressed: () async {
              final picked = await pickRecord(
                context,
                title: label,
                search: search!,
              );
              if (picked != null && values.every((v) => v.id != picked.id)) {
                onChanged([...values, picked]);
              }
            },
          ),
      ],
    ),
  );
}

/// A search sheet over the records of a relational field.
Future<Choice?> pickRecord(
  BuildContext context, {
  required String title,
  required Future<List<Choice>> Function(String text) search,
}) => showModalBottomSheet<Choice>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppColors.cream,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (_) => _PickSheet(title: title, search: search),
);

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.title, required this.search});

  final String title;
  final Future<List<Choice>> Function(String text) search;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  late Future<List<Choice>> _results = widget.search('');
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title: widget.title),
              const SizedBox(height: 10),
              TextField(
                onChanged: (text) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), () {
                    if (mounted) {
                      setState(() {
                        _results = widget.search(text);
                      });
                    }
                  });
                },
                decoration: InputDecoration(
                  hintText: tr('Search'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  fillColor: AppColors.surface,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: AsyncBody<List<Choice>>(
                  future: _results,
                  builder: (context, results) => results.isEmpty
                      ? Center(
                          child: Text(
                            tr('Nothing found'),
                            style: AppText.body(14, color: AppColors.muted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: results.length,
                          separatorBuilder: (_, _) =>
                              const Divider(height: 1, color: AppColors.line),
                          itemBuilder: (context, index) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(results[index].name),
                            onTap: () => Navigator.pop(context, results[index]),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
