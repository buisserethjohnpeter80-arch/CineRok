import 'package:cinerok/widgets/cinerok_logo.dart';
import 'package:cinerok/widgets/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('SplashScreen shows the CR logo and the CineRok wordmark', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SplashScreen())),
    );

    expect(find.byType(CineRokLogo), findsOneWidget);
    expect(find.text('CineRok'), findsOneWidget);
  });
}
