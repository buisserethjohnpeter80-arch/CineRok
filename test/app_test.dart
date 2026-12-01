import 'package:cinerok/core/app.dart';
import 'package:cinerok/models/project.dart';
import 'package:cinerok/models/media_asset.dart';
import 'package:cinerok/services/project_repository.dart';
import 'package:cinerok/services/project_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyProjectRepository implements ProjectRepository {
  @override
  Future<void> deleteProject(String id) async {}

  @override
  Future<Project?> getProject(String id) async => null;

  @override
  Future<List<Project>> getProjects() async => [];

  @override
  Future<void> saveProject(Project project) async {}

  @override
  Future<void> addMediaAssets(
    String projectId,
    List<MediaAsset> assets,
    DateTime updatedAt,
  ) async {}

  @override
  Future<void> updateProjectName(
    String id,
    String name,
    DateTime updatedAt,
  ) async {}
}

void main() {
  testWidgets('shows an honest empty project library and bottom navigation', (
    tester,
  ) async {
    await tester.pumpWidget(
      CineRokApp(projectService: ProjectService(_EmptyProjectRepository())),
    );
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();

    expect(find.text('CineRok'), findsOneWidget);
    expect(find.text('My Projects'), findsOneWidget);
    expect(find.text('No projects yet'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Media'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Travel Vlog'), findsNothing);
  });
}
