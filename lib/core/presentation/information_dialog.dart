import 'package:flutter/material.dart';

/// Shared, scrollable guidance for both help buttons and contextual actions.
Future<void> showInformation(
  BuildContext context, {
  required String title,
  required String message,
  Widget? details,
  String closeLabel = 'Close',
}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(message), ?details],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(closeLabel),
      ),
    ],
  ),
);
