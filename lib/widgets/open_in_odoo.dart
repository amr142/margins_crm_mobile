import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_info.dart';
import '../data/crm_backend.dart';
import '../l10n/l10n.dart';

/// Opens a record in the Odoo web client (for documents the app does not edit itself).
Future<void> openInOdoo(
  BuildContext context,
  CrmBackend backend,
  String? model,
  int? id,
) async {
  final base = backend.webUrl;
  if (base == null || model == null || id == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          backend.isDemo
              ? 'In the demo, documents open in Odoo once connected.'
              : 'Nothing to open.',
        ),
      ),
    );
    return;
  }
  final uri = Uri.parse('$base/web#id=$id&model=$model&view_type=form');
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
      context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Cannot open the browser.'))));
  }
}

/// Opens an empty form of [model] in the Odoo web client.
Future<void> openNewInOdoo(
  BuildContext context,
  CrmBackend backend,
  String model,
) async {
  final base = backend.webUrl;
  if (base == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('In the demo, documents open in Odoo once connected.'),
        ),
      ),
    );
    return;
  }
  final uri = Uri.parse('$base/web#model=$model&view_type=form');
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
      context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('Cannot open the browser.'))));
  }
}

/// Opens the dialer; false when it could not.
Future<bool> callNumber(BuildContext context, String? phone) =>
    _launch(context, phone, (p) => Uri(scheme: 'tel', path: p));

Future<void> openWhatsApp(BuildContext context, String? phone) =>
    _launch(context, phone, (p) {
      final digits = p.replaceAll(RegExp(r'\D'), '');
      // local Egyptian mobile 01xxxxxxxxx -> 201xxxxxxxxx
      final international = digits.startsWith('0') && digits.length == 11
          ? '2$digits'
          : digits;
      return Uri.parse('https://wa.me/$international');
    });

/// Opens WhatsApp to send [text] to a contact the user picks.
Future<void> shareOnWhatsApp(BuildContext context, String text) =>
    _launch(context, text, (t) => Uri.https('wa.me', '/', {'text': t}));

Future<void> openInMaps(BuildContext context, String address) => _launch(
  context,
  address,
  (a) => Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': a}),
);

Future<void> openPrivacyPolicy(BuildContext context) =>
    _launch(context, privacyPolicyUrl, Uri.parse);

Future<void> sendEmail(BuildContext context, String? email) =>
    _launch(context, email, (e) => Uri(scheme: 'mailto', path: e));

Future<bool> _launch(
  BuildContext context,
  String? value,
  Uri Function(String value) build,
) async {
  if (value == null || value.trim().isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('No number or address on this lead.'))),
    );
    return false;
  }
  final ok = await launchUrl(
    build(value.trim()),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('No app can open this.'))));
  }
  return ok;
}
