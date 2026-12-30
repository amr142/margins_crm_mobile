import 'package:flutter/material.dart';

import '../../core/odoo/form_view.dart';
import '../../core/odoo/view_buttons.dart';
import '../../data/crm_backend.dart';
import '../../data/form_values.dart';
import '../../data/models.dart';
import '../../l10n/l10n.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'action_runner.dart';
import 'form_widgets.dart';

/// Creates ([id] null) or edits a record with its Odoo form view, drawn by
/// the app: the same sections, fields, conditions (invisible, read-only,
/// required), defaults and onchange as the website. Pops the record's id.
class RecordFormScreen extends StatefulWidget {
  const RecordFormScreen({
    super.key,
    required this.model,
    required this.title,
    this.id,
    this.viewId,
    this.context = const {},
    this.wizard = false,
  });

  /// A specific form view (wizards open their own).
  final int? viewId;

  /// The context of the action (wizards: their record, defaults).
  final Map<String, dynamic> context;

  /// A wizard: its footer buttons instead of Save; pops a [WizardResult].
  final bool wizard;

  final String model;
  final String title;
  final int? id;

  @override
  State<RecordFormScreen> createState() => _RecordFormScreenState();
}

class _RecordFormScreenState extends State<RecordFormScreen> {
  late final CrmBackend _backend = backendOf(context);
  late final Future<FormValues?> _load = () async {
    final layout = await _backend.formLayout(
      widget.model,
      viewId: widget.viewId,
    );
    if (layout == null) return null;
    final values = FormValues(layout, id: widget.id);
    values.apply(
      widget.id == null
          ? await _backend.formDefaults(layout, context: widget.context)
          : await _backend.formRead(layout, widget.id!),
    );
    values.dirty.clear();
    return values;
  }();

  final Map<String, String> _errors = {};
  bool _saving = false;
  int _onchanges = 0;

  /// Odoo marks the fields that have an onchange; with no mark at all (older
  /// views) every field but plain text triggers it.
  bool _hasOnchange(FormLayout layout, OdooFormField field) {
    final marked = layout.allFields.any((f) => f.onChange);
    if (marked) return field.onChange;
    final type = layout.fields[field.name]?['type'];
    return type != 'char' && type != 'text' && type != 'html';
  }

  Future<void> _change(
    FormValues values,
    OdooFormField field,
    dynamic value,
  ) async {
    setState(() {
      values.set(field.name, value);
      _errors.remove(field.name);
    });
    if (_hasOnchange(values.layout, field)) await _onchange(values, field.name);
  }

  Future<void> _onchange(FormValues values, String field) async {
    final ticket = ++_onchanges;
    try {
      final changes = await _backend.formOnchange(
        values.layout,
        values,
        field,
        context: widget.context,
      );
      if (!mounted || ticket != _onchanges) return;
      setState(() => values.apply(changes, markDirty: true));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    }
  }

  /// Saves the wizard, then runs its footer button with the action's
  /// context (the record it was opened on); pops what Odoo returns.
  Future<void> _runFooter(FormValues values, ViewButton button) async {
    if (!_validate(values)) return;
    setState(() => _saving = true);
    try {
      final id = await _backend.formSave(
        values.layout,
        values,
        context: widget.context,
      );
      final action = await _backend.runButton(
        widget.model,
        id,
        button,
        values.evalContext(_backend.user.id),
        context: widget.context,
      );
      if (mounted) Navigator.pop(context, WizardResult(action));
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(error);
    }
  }

  void _showError(Object error) {
    // Odoo's own message (constraints, access)
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Not saved')),
        content: Text(errorText(error)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('OK')),
          ),
        ],
      ),
    );
  }

  /// Required fields filled (the visible ones, by their conditions).
  bool _validate(FormValues values) {
    final layout = values.layout;
    final context0 = values.evalContext(_backend.user.id);
    _errors.clear();
    for (final field in layout.allFields) {
      final description = layout.fields[field.name];
      if (description == null) continue;
      if (formCondition(field.invisible, context0)) continue;
      final required =
          formCondition(field.required, context0) ||
          (field.required == null && description['required'] == true);
      if (required && _isEmpty(values.values[field.name])) {
        _errors[field.name] = tr('Required');
      }
    }
    if (_errors.isNotEmpty) {
      setState(() {});
      // above the bottom bar: its buttons stay usable
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Fill in the required fields.')),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            90 + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      );
      return false;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    return true;
  }

  Future<void> _save(FormValues values) async {
    if (!_validate(values)) return;
    setState(() => _saving = true);
    try {
      final id = await _backend.formSave(values.layout, values);
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.wizard
              ? widget.title
              : widget.id == null
              ? tr('New {what}', {'what': widget.title})
              : tr('Edit {what}', {'what': widget.title}),
        ),
        leading: IconButton(
          tooltip: tr('Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: AsyncBody<FormValues?>(
        future: _load,
        builder: (context, values) {
          if (values == null) {
            return EmptyState(
              icon: Icons.edit_off_outlined,
              title: tr('This form is not available in the app'),
              message: tr('Your account has no form view for it in Odoo.'),
            );
          }
          return Column(
            children: [
              Expanded(child: _form(values)),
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
                child: widget.wizard
                    ? _footer(values)
                    : FilledButton(
                        onPressed: _saving ? null : () => _save(values),
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.espresso,
                                ),
                              )
                            : Text(tr('Save')),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The wizard's footer buttons the user sees (Odoo's own).
  Widget _footer(FormValues values) {
    final context0 = values.evalContext(_backend.user.id);
    final buttons = [
      for (final b in values.layout.buttons)
        if (b.inFooter && b.visibleFor(context0)) b,
    ];
    if (_saving) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.gold),
      );
    }
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cancel')),
          ),
        ),
        for (final b in buttons) ...[
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: () => _runFooter(values, b),
              child: Text(b.label, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ],
    );
  }

  Widget _form(FormValues values) {
    final layout = values.layout;
    final context0 = values.evalContext(_backend.user.id);
    final cards = <Widget>[];
    String? page;
    for (final section in layout.sections) {
      if (formCondition(section.invisible, context0)) continue;
      if (section.isPage && formCondition(section.pageInvisible, context0)) {
        continue;
      }
      final fields = <Widget>[];
      for (final field in section.items) {
        final description = layout.fields[field.name];
        if (description == null) continue;
        // a condition the app cannot read shows the field, editable
        if (formCondition(field.invisible, context0)) continue;
        final readonly =
            formCondition(field.readonly, context0) ||
            (field.readonly == null && description['readonly'] == true);
        final required =
            formCondition(field.required, context0) ||
            (field.required == null && description['required'] == true);
        // a new record: what the server fills in later (its number…) is
        // not shown empty, as Odoo writes "New"
        if (values.id == null &&
            readonly &&
            _isEmpty(values.values[field.name])) {
          continue;
        }
        final label = fieldLabel(layout, field);
        if (description['type'] == 'one2many') {
          fields.add(
            _LinesEditor(
              layout: layout,
              field: field,
              label: label,
              // under a page of the same name: the name once
              showLabel: label != section.page,
              lines: values.values[field.name] as List<FormLine>? ?? [],
              readonly: readonly,
              error: _errors[field.name],
              backend: _backend,
              onChanged: (lines, removed) {
                if (removed != null) {
                  values.removedLines
                      .putIfAbsent(field.name, () => [])
                      .add(removed);
                }
                _change(values, field, lines);
              },
            ),
          );
        } else {
          fields.add(
            FieldEditor(
              key: ValueKey('${field.name}-${values.id}'),
              label: label,
              description: description,
              value: values.values[field.name],
              required: required,
              readonly: readonly,
              error: _errors[field.name],
              placeholder: field.placeholder,
              relationSearch: description['relation'] is String
                  ? (text) => _backend.nameSearch(
                      description['relation'] as String,
                      text,
                      domain: formDomain(field.domain, context0),
                    )
                  : null,
              onChanged: (value) => _change(values, field, value),
              onTextDone: _hasOnchange(layout, field)
                  ? () => _onchange(values, field.name)
                  : null,
            ),
          );
        }
        fields.add(const SizedBox(height: 12));
      }
      if (fields.isEmpty) continue;
      // the notebook's pages one after the other, each under its name
      final pageName = section.isPage ? section.page : null;
      if (pageName != null && pageName != page && pageName.isNotEmpty) {
        cards.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.bookmark_border_rounded,
                  size: 18,
                  color: AppColors.goldDark,
                ),
                const SizedBox(width: 6),
                Text(
                  pageName,
                  style: AppText.body(15, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
        );
      }
      page = pageName;
      cards
        ..add(
          SectionCard(
            title: section.isTitle ? null : section.title,
            children: fields,
          ),
        )
        ..add(const SizedBox(height: 12));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: cards,
    );
  }
}

bool _isEmpty(dynamic value) =>
    value == null ||
    value == false ||
    (value is String && value.trim().isEmpty) ||
    (value is List && value.isEmpty);

/// The lines of a one2many field: add, change, remove, with the columns of
/// its list view in Odoo.
class _LinesEditor extends StatelessWidget {
  const _LinesEditor({
    required this.layout,
    required this.field,
    required this.label,
    required this.lines,
    required this.readonly,
    required this.backend,
    required this.onChanged,
    this.error,
    this.showLabel = true,
  });

  final FormLayout layout;
  final OdooFormField field;
  final String label;
  final bool showLabel;
  final List<FormLine> lines;
  final bool readonly;
  final CrmBackend backend;
  final String? error;
  final void Function(List<FormLine> lines, int? removedId) onChanged;

  Map<String, Map<String, dynamic>> get _sub =>
      layout.subFields[layout.fields[field.name]?['relation']] ?? const {};

  List<OdooFormField> get _columns => [
    for (final c in field.subview?.columns ?? const <OdooFormField>[])
      // the handle orders the lines by dragging, it is not a value
      if (_sub.containsKey(c.name) && c.widget != 'handle') c,
  ];

  /// A column of the line's card; a number says what it counts.
  String? _cardText(OdooFormField column, FormLine line) {
    final description = _sub[column.name]!;
    final text = displayValue(
      description,
      line.values[column.name],
      field: column.name,
    );
    return text == null || description['type'] != 'integer'
        ? text
        : '${column.label ?? description['string']}: $text';
  }

  /// The sheet of a line; a new one is given back with [onAdd], as many
  /// times as the user adds another.
  Future<void> _edit(BuildContext context, FormLine? line) async {
    final next = [...lines];
    void add(FormLine added) {
      added.changed = true;
      next.add(added);
      onChanged([...next], null);
    }

    final edited = await showModalBottomSheet<FormLine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _LineSheet(
        title: label,
        columns: _columns,
        layout: layout.linesOf(field),
        backend: backend,
        line: line == null
            ? null
            : FormLine(id: line.id, values: {...line.values}),
        onAdd: add,
      ),
    );
    final index = line == null ? -1 : lines.indexOf(line);
    if (edited == null || index < 0) return;
    edited.changed = true;
    next[index] = edited;
    onChanged(next, null);
  }

  @override
  Widget build(BuildContext context) {
    final columns = _columns;
    final editable = !readonly && columns.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: showLabel
                  ? Text(
                      label,
                      style: AppText.body(14, weight: FontWeight.w600),
                    )
                  : const SizedBox.shrink(),
            ),
            if (lines.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.goldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${lines.length}',
                  style: AppText.body(
                    12,
                    color: AppColors.goldText,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        if (showLabel || lines.isNotEmpty) const SizedBox(height: 8),
        if (lines.isEmpty && !editable)
          Text(
            tr('No lines yet.'),
            style: AppText.body(13, color: AppColors.muted),
          ),
        for (final line in lines)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            elevation: 0,
            color: AppColors.cream,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              dense: true,
              onTap: editable ? () => _edit(context, line) : null,
              title: Text(
                columns.isEmpty
                    ? '#${line.id ?? '-'}'
                    : displayValue(
                            _sub[columns.first.name]!,
                            line.values[columns.first.name],
                          ) ??
                          '-',
                style: AppText.body(14, weight: FontWeight.w500),
              ),
              subtitle: columns.length < 2
                  ? null
                  : Text(
                      [
                        for (final c in columns.skip(1).take(3))
                          _cardText(c, line),
                      ].whereType<String>().join(' · '),
                    ),
              trailing: editable
                  ? IconButton(
                      tooltip: tr('Remove'),
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => onChanged([
                        for (final l in lines)
                          if (!identical(l, line)) l,
                      ], line.id),
                    )
                  : null,
            ),
          ),
        if (editable)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.goldDark,
              side: const BorderSide(color: AppColors.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(context, null),
            label: Text(tr('Add a line')),
          ),
        if (error != null)
          Text(error!, style: AppText.body(12, color: AppColors.red)),
      ],
    );
  }
}

/// One line: its columns, each with its editor. A new line starts with the
/// defaults of Odoo (quantity 1...), and another can follow at once.
class _LineSheet extends StatefulWidget {
  const _LineSheet({
    required this.title,
    required this.columns,
    required this.layout,
    required this.backend,
    required this.line,
    required this.onAdd,
  });

  final String title;
  final List<OdooFormField> columns;
  final FormLayout layout;
  final CrmBackend backend;

  /// The line to change; null: new ones.
  final FormLine? line;
  final ValueChanged<FormLine> onAdd;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late FormLine _line = widget.line ?? FormLine();
  late final Future<Map<String, dynamic>> _defaults = _loadDefaults();
  final Map<String, String> _errors = {};

  /// The lines added since the sheet opened.
  int _added = 0;

  /// The user filled in something on this line.
  bool _touched = false;

  bool get _isNew => widget.line == null;

  @override
  void initState() {
    super.initState();
    if (_isNew) _applyDefaults();
  }

  /// What Odoo fills in on a new line, like "Add a line" on the website.
  /// Only real values: an empty one is left to Odoo when it saves.
  Future<Map<String, dynamic>> _loadDefaults() async {
    try {
      final values = FormValues(widget.layout)
        ..apply(await widget.backend.formDefaults(widget.layout));
      final empty = _contextOf(FormLine());
      return {
        for (final c in widget.columns)
          if (!_isReadonly(c, empty) &&
              !_isEmpty(values.values[c.name]) &&
              values.values[c.name] != 0)
            c.name: values.values[c.name],
      };
    } catch (_) {
      // the user fills the line in
      return const {};
    }
  }

  Future<void> _applyDefaults() async {
    final line = _line;
    final defaults = await _defaults;
    if (!mounted || line != _line) return;
    setState(() {
      defaults.forEach((name, value) {
        line.values.putIfAbsent(name, () => value);
      });
    });
  }

  Map<String, Object?> _contextOf(FormLine line) => (FormValues(
    widget.layout,
    id: line.id,
  )..values.addAll(line.values)).evalContext(widget.backend.user.id);

  bool _isReadonly(OdooFormField column, Map<String, Object?> context0) =>
      column.readonly != null
      ? formCondition(column.readonly, context0)
      : widget.layout.fields[column.name]!['readonly'] == true;

  bool _isRequired(OdooFormField column, Map<String, Object?> context0) =>
      column.required != null
      ? formCondition(column.required, context0)
      : widget.layout.fields[column.name]!['required'] == true;

  Future<List<Choice>> Function(String)? _search(OdooFormField column) {
    final relation = widget.layout.fields[column.name]!['relation'];
    return relation is! String
        ? null
        : (text) => widget.backend.nameSearch(
            relation,
            text,
            domain: formDomain(column.domain, _contextOf(_line)),
          );
  }

  String _labelOf(OdooFormField column) => fieldLabel(widget.layout, column);

  void _set(String name, dynamic value) => setState(() {
    _line.values[name] = value;
    _errors.remove(name);
    _touched = true;
  });

  bool _validate() {
    final context0 = _contextOf(_line);
    setState(() {
      _errors
        ..clear()
        ..addAll({
          for (final c in widget.columns)
            if (_isRequired(c, context0) &&
                !_isReadonly(c, context0) &&
                !isFileField(widget.layout.fields[c.name]) &&
                _isEmpty(_line.values[c.name]))
              c.name: tr('Required'),
        });
    });
    return _errors.isEmpty;
  }

  Future<void> _done() async {
    if (_isNew) await _defaults;
    if (!mounted) return;
    // after others, a line left empty is not one
    if (_isNew && _added > 0 && !_touched) return Navigator.pop(context);
    if (!_validate()) return;
    if (_isNew) widget.onAdd(_line);
    Navigator.pop(context, _line);
  }

  /// Keeps the line and starts the next one, at the choice of its first
  /// column (the product...).
  Future<void> _addAnother() async {
    await _defaults;
    if (!mounted || !_validate()) return;
    widget.onAdd(_line);
    setState(() {
      _line = FormLine();
      _touched = false;
      _added++;
    });
    await _applyDefaults();
    final first = widget.columns.first;
    final search = _search(first);
    if (!mounted ||
        search == null ||
        widget.layout.fields[first.name]!['type'] != 'many2one' ||
        _isReadonly(first, _contextOf(_line))) {
      return;
    }
    final picked = await pickRecord(
      context,
      title: _labelOf(first),
      search: search,
    );
    if (picked != null && mounted) _set(first.name, picked);
  }

  @override
  Widget build(BuildContext context) {
    final context0 = _contextOf(_line);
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
                title: widget.title,
                subtitle: _added == 0
                    ? null
                    : tr('{count} added', {'count': _added}),
              ),
              const SizedBox(height: 12),
              for (final c in widget.columns)
                // what Odoo fills in later is not shown empty on a new line
                if (!_isNew ||
                    !_isReadonly(c, context0) ||
                    !_isEmpty(_line.values[c.name])) ...[
                  FieldEditor(
                    key: ValueKey('${c.name}-$_added'),
                    label: _labelOf(c),
                    description: widget.layout.fields[c.name]!,
                    value: _line.values[c.name],
                    readonly: _isReadonly(c, context0),
                    required: _isRequired(c, context0),
                    error: _errors[c.name],
                    placeholder: c.placeholder,
                    relationSearch: _search(c),
                    onChanged: (value) => _set(c.name, value),
                  ),
                  const SizedBox(height: 12),
                ],
              Row(
                children: [
                  if (_isNew) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _addAnother,
                        child: Text(tr('Add another')),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: _done,
                      child: Text(tr('Done')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
