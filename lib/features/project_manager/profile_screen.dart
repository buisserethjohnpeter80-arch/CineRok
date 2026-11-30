import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/empty_state.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
      children: const [
        Text(
          'Profile',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 8),
        Text(
          'CineRok works locally on this device.',
          style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
        ),
        EmptyState(
          icon: Icons.person_outline,
          title: 'No account required',
          message:
              'Your projects stay on this device. '
              'Online profiles are not part of this version.',
        ),
      ],
    );
  }
}
