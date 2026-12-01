import 'package:cinerok/features/media_library/media_library_screen.dart';
import 'package:cinerok/models/media_asset.dart';
import 'package:cinerok/models/project.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final createdAt = DateTime(2026, 12, 1);
  final projects = [
    Project(
      id: 'project-one',
      name: 'Beach Cut',
      createdAt: createdAt,
      updatedAt: createdAt,
      media: const [
        MediaAsset(
          id: 'video-one',
          projectId: 'project-one',
          path: '/media/beach.mp4',
          name: 'beach.mp4',
          type: MediaType.video,
          order: 0,
        ),
        MediaAsset(
          id: 'photo-one',
          projectId: 'project-one',
          path: '/media/cover.jpg',
          name: 'cover.jpg',
          type: MediaType.image,
          order: 1,
        ),
      ],
    ),
    Project(
      id: 'project-two',
      name: 'Night Edit',
      createdAt: createdAt,
      updatedAt: createdAt,
      media: const [
        MediaAsset(
          id: 'audio-two',
          projectId: 'project-two',
          path: '/media/score.mp3',
          name: 'score.mp3',
          type: MediaType.audio,
          order: 0,
        ),
        MediaAsset(
          id: 'video-two',
          projectId: 'project-two',
          path: '/media/night.mp4',
          name: 'night.mp4',
          type: MediaType.video,
          order: 1,
        ),
      ],
    ),
  ];

  Widget buildScreen() => MaterialApp(
    home: Scaffold(
      body: MediaLibraryScreen(
        projects: projects,
        isLoading: false,
        onRetry: () {},
        onImport: () {},
      ),
    ),
  );

  testWidgets('shows all media and filters by project and type', (
    tester,
  ) async {
    await tester.pumpWidget(buildScreen());

    expect(find.text('beach.mp4'), findsOneWidget);
    expect(find.text('cover.jpg'), findsOneWidget);
    expect(find.text('score.mp3'), findsOneWidget);
    expect(find.text('night.mp4'), findsOneWidget);
    expect(find.text('All  4'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Night Edit').last);
    await tester.pumpAndSettle();

    expect(find.text('score.mp3'), findsOneWidget);
    expect(find.text('night.mp4'), findsOneWidget);
    expect(find.text('beach.mp4'), findsNothing);
    expect(find.text('Videos  1'), findsOneWidget);

    await tester.tap(find.text('Videos  1'));
    await tester.pumpAndSettle();

    expect(find.text('night.mp4'), findsOneWidget);
    expect(find.text('score.mp3'), findsNothing);
    expect(find.text('beach.mp4'), findsNothing);
  });
}
