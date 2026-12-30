import 'package:xml/xml.dart';

import 'view_buttons.dart';

/// A form view of Odoo as the app draws it: sections (groups, notebook
/// pages) of fields, with the conditions of each field, read from the form
/// arch Odoo sends to the user (fields of other groups already removed).
class FormLayout {
  const FormLayout({
    required this.model,
    required this.sections,
    required this.fieldNames,
    required this.fields,
    this.subFields = const {},
    this.buttons = const [],
    this.statusbarField,
    this.statusbarVisible = const [],
  });

  /// The field of the statusbar (the steps at the top of the form).
  final String? statusbarField;

  /// The steps it always shows (statusbar_visible); empty: all.
  final List<String> statusbarVisible;

  /// Header, smart (button box) and footer buttons of the form.
  final List<ViewButton> buttons;

  final String model;
  final List<FormSection> sections;

  /// Every field of the arch, shown or not (conditions read them).
  final Set<String> fieldNames;

  /// fields_get of the model (type, string, relation, selection...).
  final Map<String, Map<String, dynamic>> fields;

  /// fields_get of the models of x2many lines.
  final Map<String, Map<String, Map<String, dynamic>>> subFields;

  Iterable<OdooFormField> get allFields => sections.expand((s) => s.items);

  /// The lines of the x2many [field] as a form of their own: the columns of
  /// its list view, with the fields of their model.
  FormLayout linesOf(OdooFormField field) {
    final model = '${fields[field.name]?['relation'] ?? ''}';
    final sub = subFields[model] ?? const {};
    final columns = [
      for (final c in field.subview?.columns ?? const <OdooFormField>[])
        if (sub.containsKey(c.name)) c,
    ];
    return FormLayout(
      model: model,
      sections: [FormSection()..items.addAll(columns)],
      fieldNames: {for (final c in columns) c.name},
      fields: sub,
    );
  }
}

class FormSection {
  FormSection({
    this.title,
    this.invisible,
    this.isTitle = false,
    this.page,
    this.pageInvisible,
  });

  /// The notebook page the section belongs to (shown as a tab).
  final String? page;

  /// The condition hiding its page.
  final String? pageInvisible;
  bool get isPage => page != null;

  final String? title;

  /// Condition hiding the whole group / page.
  final String? invisible;

  /// The big title of the form (oe_title).
  final bool isTitle;
  final List<OdooFormField> items = [];
}

/// One field of the form with its conditions.
class OdooFormField {
  const OdooFormField({
    required this.name,
    this.label,
    this.widget,
    this.invisible,
    this.readonly,
    this.required,
    this.domain,
    this.placeholder,
    this.subview,
    this.onChange = false,
    this.forceSave = false,
  });

  /// Saved even when read-only (force_save="1").
  final bool forceSave;

  /// Odoo marks the fields with an onchange (on_change="1").
  final bool onChange;

  final String name;

  /// The label of the arch (string=""), else the field's own label.
  final String? label;
  final String? widget;
  final String? invisible;
  final String? readonly;
  final String? required;
  final String? domain;
  final String? placeholder;

  /// Lines of a one2many / many2many: their columns (inline list view).
  final FormSubview? subview;
}

class FormSubview {
  const FormSubview({required this.columns});

  final List<OdooFormField> columns;
}

const _skippedTags = {
  'header',
  'footer',
  'chatter',
  'button',
  'label',
  'widget',
  'templates',
  'searchpanel',
};

/// Parses a form arch. [fields] is the fields_get of the model.
FormLayout parseFormLayout(
  String model,
  String arch,
  Map<String, Map<String, dynamic>> fields, {
  Map<String, Map<String, Map<String, dynamic>>> subFields = const {},
}) {
  final document = XmlDocument.parse(arch);
  final root = document.rootElement;
  final sections = <FormSection>[];
  final names = <String>{};
  String? page;
  String? pageInvisible;
  FormSection section({
    String? title,
    String? invisible,
    bool isTitle = false,
  }) => FormSection(
    title: title,
    invisible: invisible,
    isTitle: isTitle,
    page: page,
    pageInvisible: pageInvisible,
  );
  var current = FormSection();
  sections.add(current);

  String? attr(XmlElement e, String name) {
    final value = e.getAttribute(name);
    return value == null || value.isEmpty ? null : value;
  }

  bool constantTrue(String? expression) =>
      expression != null &&
      const {'1', 'True', 'true'}.contains(expression.trim());

  OdooFormField field(XmlElement e) {
    final name = e.getAttribute('name')!;
    FormSubview? subview;
    for (final child in e.childElements) {
      final tag = child.name.local;
      if (tag == 'list' || tag == 'tree') {
        subview = FormSubview(
          columns: [
            for (final column in child.findAllElements('field'))
              if (column.getAttribute('name') != null &&
                  !constantTrue(attr(column, 'column_invisible')) &&
                  !constantTrue(attr(column, 'invisible')))
                OdooFormField(
                  name: column.getAttribute('name')!,
                  label: attr(column, 'string'),
                  widget: attr(column, 'widget'),
                  readonly: attr(column, 'readonly'),
                  required: attr(column, 'required'),
                  domain: attr(column, 'domain'),
                ),
          ],
        );
      }
    }
    return OdooFormField(
      name: name,
      label: attr(e, 'string'),
      widget: attr(e, 'widget'),
      invisible: attr(e, 'invisible'),
      readonly: attr(e, 'readonly'),
      required: attr(e, 'required'),
      domain: attr(e, 'domain'),
      placeholder: attr(e, 'placeholder'),
      subview: subview,
      onChange: constantTrue(attr(e, 'on_change')),
      forceSave: constantTrue(attr(e, 'force_save')),
    );
  }

  void walk(XmlElement node, {bool inTitle = false}) {
    for (final e in node.childElements) {
      final tag = e.name.local;
      final classes = e.getAttribute('class') ?? '';
      if (_skippedTags.contains(tag) ||
          classes.contains('oe_button_box') ||
          classes.contains('oe_chatter')) {
        continue;
      }
      switch (tag) {
        case 'field':
          final name = e.getAttribute('name');
          if (name == null) continue;
          names.add(name);
          // helper fields of the conditions: read, not shown
          if (constantTrue(attr(e, 'invisible'))) continue;
          if (attr(e, 'widget') == 'statusbar') continue;
          current.items.add(field(e));
        case 'notebook':
          walk(e);
        case 'page':
          page = attr(e, 'string') ?? '';
          pageInvisible = attr(e, 'invisible');
          current = section();
          sections.add(current);
          walk(e);
          page = null;
          pageInvisible = null;
          current = section();
          sections.add(current);
        case 'group':
          final title = attr(e, 'string');
          if (title != null) {
            final parent = current;
            current = section(title: title, invisible: attr(e, 'invisible'));
            sections.add(current);
            walk(e);
            current = section(title: parent.title);
            sections.add(current);
          } else {
            walk(e);
          }
        case 'separator':
          final title = attr(e, 'string');
          if (title != null) {
            current = section(title: title);
            sections.add(current);
          }
        default:
          if (classes.contains('oe_title')) {
            final previous = current;
            current = section(isTitle: true);
            sections.add(current);
            walk(e, inTitle: true);
            current = section(title: previous.title);
            sections.add(current);
          } else {
            walk(e, inTitle: inTitle);
          }
      }
    }
  }

  walk(root);
  String? statusbar;
  var visible = const <String>[];
  for (final f in root.findAllElements('field')) {
    if (f.getAttribute('widget') == 'statusbar' && statusbar == null) {
      statusbar = f.getAttribute('name');
      visible = [
        for (final s in (f.getAttribute('statusbar_visible') ?? '').split(','))
          if (s.trim().isNotEmpty) s.trim(),
      ];
    }
  }
  // names of the conditions' helper fields inside subviews are not needed:
  // lines are read with their columns
  for (final x in root.findAllElements('field')) {
    final name = x.getAttribute('name');
    // fields of x2many line views belong to the lines' model
    final insideSub = x.ancestorElements.any((a) => a.name.local == 'field');
    if (name != null && !insideSub) names.add(name);
  }
  return FormLayout(
    model: model,
    sections: [
      for (final s in sections)
        if (s.items.isNotEmpty) s,
    ],
    fieldNames: {
      for (final name in names)
        if (fields.containsKey(name)) name,
    },
    fields: fields,
    subFields: subFields,
    buttons: parseViewButtons(arch),
    statusbarField: statusbar,
    statusbarVisible: visible,
  );
}
