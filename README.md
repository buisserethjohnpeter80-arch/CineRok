# CineRok

CineRok v0.2.0 is a local-first, mobile video project manager and editor foundation built with Flutter.
It follows the supplied dark, orange-accented mobile editor reference and starts
with Android while retaining Flutter's iOS target.

## What works in v0.2.0

- Create a project by selecting multiple videos, images, and audio files from
  the native file picker. The picker result order is saved as the project's
  media order.
- Record a video with the device camera and start a project from that recording.
- Keep project metadata in SQLite and copy imported media into app-private
  documents storage so projects remain available after restarting the app.
- Open projects, rename them, duplicate them, and delete them with their
  imported files.
- View project media and enter an editor foundation that shows the saved media
  with real video preview, play/pause/seek controls, aspect ratios, and a
  persistent interactive timeline.
- Open projects with a timeline sequence, preview video and image clips, and
  move compatible clips with timeline snapping.

Cancelling the picker or recording flow does not create a project. No sample
projects, user accounts, cloud services, editing engine, or export implementation
are included.

## Structure

- `lib/core`: app composition and navigation.
- `lib/theme`: CineRok colors and typography.
- `lib/models`: project and imported media records.
- `lib/services`: SQLite repository and project/media file lifecycle.
- `lib/features/project_manager`: project list, project actions, profile, settings.
- `lib/features/media_selector`: native file and camera selection.
- `lib/features/media_library`: local imported media list.
- `lib/features/video_editor` and `lib/features/timeline`: editor foundation.
- `lib/features/export_manager`: reserved for a later export implementation.
- `lib/native_bridge`: boundary reserved for future native integrations; no
  C++ engine is connected in this release.

## Run locally

Use Flutter 3.47.7 with Dart 3.13.5. Dependency versions are pinned in
`pubspec.yaml`, and `pubspec.lock` records the resolved transitive dependencies.

```sh
flutter pub get
flutter analyze lib test
flutter test
flutter run
```

Build a release APK:

```sh
flutter build apk --release
```

GitHub Actions runs dependency resolution, analysis, tests, and an Android
release build on pushes and pull requests to `main`. The APK is uploaded as the
`cinerok-android-apk` workflow artifact.
