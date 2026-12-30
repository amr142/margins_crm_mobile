import 'package:xml/xml.dart';

import 'py_expr.dart';

/// A `<button>` of an Odoo view as Odoo sends it to the signed-in user:
/// buttons of groups he is not in are already removed by Odoo
/// (ir.ui.view._postprocess_access_rights), like on the website.
class ViewButton {
  const ViewButton({
    required this.name,
    required this.type,
    required this.label,
    this.invisible,
    this.confirm,
    this.inHeader = false,
    this.inButtonBox = false,
    this.inFooter = false,
    this.countField,
    this.context,
    this.icon,
  });

  /// A smart button (oe_button_box): opens related records, often with a
  /// count ([countField], widget statinfo).
  final bool inButtonBox;

  /// A button of a wizard's footer.
  final bool inFooter;
  final String? countField;

  /// The button's context (python dict, evaluated with the record).
  final String? context;

  /// Font Awesome name of the button (fa-...).
  final String? icon;

  /// Method name (type object) or window action id (type action).
  final String name;
  final String type;
  final String label;
  final String? invisible;
  final String? confirm;
  final bool inHeader;

  bool get isAction => type == 'action';
  bool get isObject => type == 'object';

  /// Whether the button shows for a record with these values. An expression
  /// the app cannot evaluate hides the button: the app must never offer a
  /// button that Odoo would not show.
  bool visibleFor(Map<String, Object?> values) {
    try {
      return !evalModifier(invisible, values);
    } on PyExprException {
      return false;
    } on RangeError {
      return false;
    }
  }
}

/// The buttons of a view arch, without the ones of embedded sub-views
/// (one2many lists of attachments, lines...).
List<ViewButton> parseViewButtons(String arch) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(arch);
  } on XmlException {
    return const [];
  }
  final buttons = <ViewButton>[];
  for (final element in document.descendantElements) {
    if (element.name.local != 'button') continue;
    final name = element.getAttribute('name');
    final type = element.getAttribute('type');
    if (name == null ||
        name.isEmpty ||
        (type != 'object' && type != 'action')) {
      continue;
    }
    if (element.getAttribute('special') != null) continue;
    var inHeader = false;
    var inSubView = false;
    var inBox = false;
    var inFooter = false;
    for (final ancestor in element.ancestorElements) {
      final tag = ancestor.name.local;
      if (tag == 'header') inHeader = true;
      if (tag == 'footer') inFooter = true;
      if (tag == 'field') inSubView = true;
      if ((ancestor.getAttribute('class') ?? '').contains('oe_button_box') ||
          ancestor.getAttribute('name') == 'button_box') {
        inBox = true;
      }
    }
    if (inSubView) continue;
    // smart buttons show a counter field (widget statinfo) and its label
    XmlElement? counter;
    for (final child in element.descendantElements) {
      if (child.name.local == 'field') {
        counter = child;
        break;
      }
    }
    final label =
        (element.getAttribute('string') ??
                counter?.getAttribute('string') ??
                element.innerText)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    buttons.add(
      ViewButton(
        name: name,
        type: type!,
        label: label.isEmpty ? (element.getAttribute('title') ?? name) : label,
        invisible: element.getAttribute('invisible'),
        confirm: element.getAttribute('confirm'),
        inButtonBox: inBox,
        inFooter: inFooter,
        countField: counter?.getAttribute('name'),
        context: element.getAttribute('context'),
        icon: element.getAttribute('icon'),
        inHeader: inHeader,
      ),
    );
  }
  return buttons;
}

/// Field names the buttons' conditions read.
Set<String> buttonFields(Iterable<ViewButton> buttons) => {
  for (final button in buttons)
    if (button.invisible != null)
      ...() {
        try {
          return pyNames(button.invisible!);
        } on PyExprException {
          return const <String>{};
        }
      }(),
};

/// Record values as the web client evaluates them: many2one as its id (or
/// false), the rest unchanged.
Map<String, Object?> evalValues(
  Map<String, dynamic> row, {
  required int uid,
  Map<String, dynamic> fieldTypes = const {},
}) {
  final values = <String, Object?>{'uid': uid};
  row.forEach((key, value) {
    final type = (fieldTypes[key] as Map?)?['type'];
    if (type == 'many2one' ||
        (value is List &&
            value.length == 2 &&
            value[1] is String &&
            value[0] is int)) {
      values[key] = value is List && value.isNotEmpty ? value[0] : false;
    } else {
      values[key] = value;
    }
  });
  values.putIfAbsent('id', () => row['id']);
  return values;
}

/// A view as the user gets it: its buttons and the models its Action menu
/// entries open (both already limited to his groups by Odoo).
class OdooView {
  const OdooView({
    required this.buttons,
    this.toolbarModels = const {},
    this.toolbarActions = const [],
    this.arch = '',
    this.fieldsByModel = const {},
  });

  /// The arch as Odoo sends it to the user.
  final String arch;

  /// Field descriptions of the view's model and of its lines' models.
  final Map<String, Map<String, Map<String, dynamic>>> fieldsByModel;

  final List<ViewButton> buttons;

  /// Models of the Action menu entries when Odoo sends them.
  final Set<String> toolbarModels;

  /// Ids of the Action menu entries (Odoo 18 sends them without their model).
  final List<String> toolbarActions;
}
