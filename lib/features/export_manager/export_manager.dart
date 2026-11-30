import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class ExportManager {
  const ExportManager();

  bool get isAvailable => false;
}

class ExportUnavailableMessage extends StatelessWidget {
  const ExportUnavailableMessage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Export is not available in this version.',
      style: TextStyle(color: AppColors.secondaryText),
    );
  }
}
