import 'package:flutter/material.dart';

import 'information_dialog.dart';

class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.title,
    required this.message,
    this.details,
  });

  final String title;
  final String message;
  final Widget? details;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: message,
    icon: Icon(Icons.info_outline, semanticLabel: title),
    onPressed: () => showInformation(
      context,
      title: title,
      message: message,
      details: details,
    ),
  );
}
