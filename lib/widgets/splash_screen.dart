import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'cinerok_logo.dart';

/// Branded launch screen: the CR monogram with the CineRok wordmark,
/// shown while the app opens.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      alignment: Alignment.center,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CineRokLogo(height: 110),
          SizedBox(height: 20),
          Text(
            'CineRok',
            style: TextStyle(
              color: AppColors.primaryText,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }
}
