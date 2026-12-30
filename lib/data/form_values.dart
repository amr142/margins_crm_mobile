import '../core/odoo/form_view.dart';
import '../core/odoo/py_expr.dart';
import 'models.dart';

/// A line of a one2many field in a form: an existing record (id) or a new
/// one, with its values in the form's representation.
class FormLine {
  FormLine({this.id, Map<String, dynamic>? values}) : values = values ?? {};

  final int? id;
  final Map<String, dynamic> values;
  bool changed = false;
}

/// The values of a record in a form, as the app edits them:
/// many2one as [Choice] (or null), many2many as a list of [Choice],
/// one2many as a list of [FormLine], the rest as Odoo sends them.
class FormValues {
  FormValues(this.layout, {this.id});

  final FormLayout layout;
  final int? id;
  final Map<String, dynamic> values = {};

  /// Fields changed by the user or by onchange since the last save.
  final Set<String> dirty = {};

  /// one2many lines removed by the user, per field.
  final Map<String, List<int>> removedLines = {};

  String? typeOf(String field) => layout.fields[field]?['type'] as String?;

  /// Applies values from Odoo (onchange "value", web_read record).
  void apply(Map<String, dynamic> raw, {bool markDirty = false}) {
    raw.forEach((field, value) {
      if (field == 'id') return;
      final description = layout.fields[field];
      if (description == null) return;
      values[field] = fromServer(
        description,
        value,
        values[field],
        subFields: layout.subFields[description['relation']] ?? const {},
      );
      if (markDirty) dirty.add(field);
    });
  }

  void set(String field, dynamic value) {
    values[field] = value;
    dirty.add(field);
  }

  /// The fields the web client sends on save: not read-only for the
  /// record (its conditions), unless the view forces them (force_save).
  Set<String> savableFields(int uid, Iterable<String> candidates) {
    final context = evalContext(uid);
    final shown = {for (final f in layout.allFields) f.name: f};
    return {
      for (final name in candidates)
        if (_savable(shown[name], layout.fields[name], context)) name,
    };
  }

  bool _savable(
    OdooFormField? field,
    Map<String, dynamic>? description,
    Map<String, Object?> context,
  ) {
    if (description == null) return false;
    if (isFileField(description)) return false;
    // hidden helper fields (defaults: company, type...) are sent like the
    // website does, unless read-only
    if (field == null) return description['readonly'] != true;
    if (field.forceSave) return true;
    final readonly = field.readonly != null
        ? formCondition(field.readonly, context)
        : description['readonly'] == true;
    return !readonly;
  }

  /// Values for the conditions of the arch (invisible, readonly, required)
  /// as the web client evaluates them.
  Map<String, Object?> evalContext(int uid) => {
    for (final entry in values.entries)
      entry.key: switch (entry.value) {
        Choice c => c.id,
        List<Choice> list => [for (final c in list) c.id],
        List<FormLine> lines => [for (final l in lines) l.id ?? 0],
        final other => other,
      },
    'id': id ?? false,
    'uid': uid,
  };

  /// All values in Odoo's format (onchange, create).
  /// The fields of the record but its files (see [isFileField]).
  Set<String> get fieldsWithoutFiles => {
    for (final name in values.keys)
      if (!isFileField(layout.fields[name])) name,
  };

  Map<String, dynamic> toServer({Set<String>? only}) => {
    for (final field in only ?? values.keys)
      if (layout.fields.containsKey(field))
        field: toServerValue(
          layout.fields[field]!,
          values[field],
          removed: removedLines[field] ?? const [],
          subFields:
              layout.subFields[layout.fields[field]!['relation']] ?? const {},
        ),
  };
}

/// A value of Odoo (onchange, web_read) in the form's representation.
dynamic fromServer(
  Map<String, dynamic> description,
  dynamic value,
  dynamic previous, {
  Map<String, Map<String, dynamic>> subFields = const {},
}) {
  switch (description['type']) {
    case 'many2one':
      return choiceOf(value);
    case 'many2many':
      if (value is! List) return <Choice>[];
      final result = <Choice>[...(previous is List<Choice> ? previous : [])];
      for (final item in value) {
        final choice = choiceOf(item);
        if (choice != null) {
          result.add(choice);
        } else if (item is List && item.isNotEmpty) {
          // commands: 5 clear, 6 replace, 3 unlink, 4 link
          switch (item[0]) {
            case 5:
              result.clear();
            case 6:
              result
                ..clear()
                ..addAll([
                  for (final id in item[2] as List)
                    Choice((id as num).toInt(), '#$id'),
                ]);
            case 3 || 2:
              result.removeWhere((c) => c.id == item[1]);
            case 4:
              result.add(Choice((item[1] as num).toInt(), '#${item[1]}'));
          }
        }
      }
      return result;
    case 'one2many':
      if (value is! List) return <FormLine>[];
      final lines = <FormLine>[
        ...(previous is List<FormLine> ? previous : const <FormLine>[]),
      ];
      FormLine lineOf(int? id, Map raw) {
        final line = FormLine(id: id);
        raw.forEach((key, v) {
          final sub = subFields[key];
          if (sub != null) line.values['$key'] = fromServer(sub, v, null);
        });
        return line;
      }

      for (final item in value) {
        if (item is Map) {
          // web_read: the records
          lines.add(lineOf((item['id'] as num?)?.toInt(), item));
        } else if (item is List && item.isNotEmpty) {
          switch (item[0]) {
            case 0:
              lines.add(
                lineOf(
                  null,
                  item.length > 2 && item[2] is Map ? item[2] as Map : {},
                )..changed = true,
              );
            case 1:
              final id = (item[1] as num).toInt();
              final index = lines.indexWhere((l) => l.id == id);
              final updated = lineOf(id, item[2] as Map? ?? {});
              if (index >= 0) {
                lines[index].values.addAll(updated.values);
              } else {
                lines.add(updated);
              }
            case 2 || 3:
              lines.removeWhere((l) => l.id == item[1]);
            case 5:
              lines.clear();
          }
        }
      }
      return lines;
    case 'boolean':
      return value == true;
    case 'integer':
    case 'float':
    case 'monetary':
      return value is num ? value : null;
    default:
      return value == false ? null : value;
  }
}

Choice? choiceOf(dynamic value) {
  if (value is Map && value['id'] is num) {
    return Choice(
      (value['id'] as num).toInt(),
      '${value['display_name'] ?? value['name'] ?? '#${value['id']}'}',
    );
  }
  if (value is List && value.length >= 2 && value[0] is num) {
    return Choice((value[0] as num).toInt(), '${value[1]}');
  }
  if (value is num) return Choice(value.toInt(), '#$value');
  return null;
}

/// A form value in Odoo's format (ids, x2many commands).
dynamic toServerValue(
  Map<String, dynamic> description,
  dynamic value, {
  List<int> removed = const [],
  Map<String, Map<String, dynamic>> subFields = const {},
}) {
  switch (description['type']) {
    case 'many2one':
      return value is Choice ? value.id : false;
    case 'many2many':
      final ids = value is List<Choice>
          ? [for (final c in value) c.id]
          : <int>[];
      return [
        [6, 0, ids],
      ];
    case 'one2many':
      final lines = value is List<FormLine> ? value : const <FormLine>[];
      return [
        for (final id in removed) [2, id, false],
        for (final line in lines)
          if (line.id == null)
            [0, 0, _lineValues(line, subFields)]
          else if (line.changed)
            [1, line.id, _lineValues(line, subFields)]
          else
            [4, line.id, false],
      ];
    case 'boolean':
      return value == true;
    case 'integer':
      return value is num ? value.toInt() : 0;
    case 'float':
    case 'monetary':
      return value is num ? value.toDouble() : 0.0;
    default:
      if (value == null || (value is String && value.trim().isEmpty)) {
        return false;
      }
      return value;
  }
}

/// A file field (binary, image). The app reads files as their size
/// (bin_size, like the web client) and never sends them back: a size
/// written as the content would destroy the file.
bool isFileField(Map<String, dynamic>? description) =>
    description != null &&
    (description['type'] == 'binary' || description['type'] == 'image');

Map<String, dynamic> _lineValues(
  FormLine line,
  Map<String, Map<String, dynamic>> subFields,
) => {
  for (final entry in line.values.entries)
    // computed read-only columns (subtotals...) are left to Odoo, files too
    if (subFields.containsKey(entry.key) &&
        subFields[entry.key]!['readonly'] != true &&
        !isFileField(subFields[entry.key]))
      entry.key: toServerValue(subFields[entry.key]!, entry.value),
};

/// The fields specification of web_read / onchange / web_save for a layout:
/// many2one and x2many with their display names, lines with their columns.
Map<String, dynamic> formSpec(FormLayout layout) {
  Map<String, dynamic> specOf(
    Map<String, dynamic> description,
    FormSubview? subview,
    Map<String, Map<String, dynamic>> subFields,
  ) {
    switch (description['type']) {
      case 'many2one':
      case 'many2many':
        return {
          'fields': {'display_name': {}},
        };
      case 'one2many':
        if (subview == null) {
          return {
            'fields': {'display_name': {}},
          };
        }
        return {
          'fields': {
            for (final column in subview.columns)
              if (subFields.containsKey(column.name))
                column.name: specOf(subFields[column.name]!, null, const {}),
          },
        };
      default:
        return {};
    }
  }

  final subviews = {
    for (final f in layout.allFields)
      if (f.subview != null) f.name: f.subview,
  };
  return {
    for (final name in layout.fieldNames)
      name: specOf(
        layout.fields[name]!,
        subviews[name],
        layout.subFields[layout.fields[name]!['relation']] ?? const {},
      ),
  };
}

/// Evaluates a condition of the arch; an expression the app cannot read
/// gives [fallback] (fields are shown and editable rather than lost).
bool formCondition(
  String? expression,
  Map<String, Object?> values, {
  bool fallback = false,
}) {
  if (expression == null || expression.trim().isEmpty) return false;
  try {
    return evalModifier(expression, values);
  } on PyExprException {
    return fallback;
  } on RangeError {
    return fallback;
  }
}

/// The domain of a relational field, evaluated with the form's values
/// (empty when the app cannot read it: Odoo checks again on save).
List<dynamic> formDomain(String? expression, Map<String, Object?> values) {
  if (expression == null || expression.trim().isEmpty) return const [];
  try {
    final domain = evalPy(expression, values);
    return domain is List ? domain : const [];
  } on PyExprException {
    return const [];
  }
}

/// Odoo's date / datetime strings ("2026-11-12", "2026-11-12 08:30:00" UTC).
abstract final class OdooDates {
  static String _two(int v) => v.toString().padLeft(2, '0');

  static String date(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  /// A local date and time as Odoo stores it (UTC).
  static String datetime(DateTime local) {
    final d = local.toUtc();
    return '${date(d)} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
  }

  /// A date, or a UTC datetime shown in local time.
  static DateTime? parse(dynamic value) {
    if (value is! String || value.isEmpty) return null;
    if (value.length <= 10) return DateTime.tryParse(value);
    return DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z')?.toLocal();
  }
}

/// A context written in python (buttons, actions), evaluated with [names];
/// a map when it is one already; empty when the app cannot read it.
Map<String, dynamic> evalContextValue(
  dynamic context,
  Map<String, Object?> names,
) {
  if (context is Map) {
    return {for (final e in context.entries) '${e.key}': e.value};
  }
  if (context is! String || context.trim().isEmpty) return {};
  try {
    final value = evalPy(context, names);
    return value is Map
        ? {for (final e in value.entries) '${e.key}': e.value}
        : {};
  } on PyExprException {
    return {};
  }
}

/// An action's domain (list, or python with the action's names).
List<dynamic> evalDomainValue(dynamic domain, Map<String, Object?> names) {
  if (domain is List) return domain;
  if (domain is! String) return const [];
  return formDomain(domain, names);
}
