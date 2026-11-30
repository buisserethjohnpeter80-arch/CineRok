import 'package:cinerok/widgets/cinerok_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CineRokLogo builds and paints the CR monogram', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: CineRokLogo())),
      ),
    );

    expect(find.byType(CineRokLogo), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
