import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/request_types.dart';
import '../leads/lead_detail_screen.dart';
import '../requests/request_detail_screen.dart';
import '../shell.dart';
import 'record_view_screen.dart';

/// Opens a record of any model in the app: a lead on its lead page, a
/// request on its approval page, any other record in its Odoo form.
Future<void> openRecord(
  BuildContext context,
  String model,
  int id, {
  String title = '',
}) {
  final leads = context.read<ShellTabs>().access?.leads ?? true;
  final Widget page = model == 'crm.lead' && leads
      ? LeadDetailScreen(leadId: id)
      : requestTypeOf(model) != null
      ? RequestDetailScreen(model: model, id: id)
      : RecordViewScreen(model: model, id: id, title: title);
  return Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => page));
}
