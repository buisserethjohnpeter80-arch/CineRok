# CineRok

CineRok se yon baz aplikasyon mobil Flutter pou kreye pwojè videyo. App la gen yon premye ekran akèy an kreyòl ayisyen, epi yon pake C++ separe pou efè imaj ki mande plis pèfòmans.

## Teknoloji

- Flutter ak Dart pou koòdone mobil la.
- C++17 ak Dart FFI pou tretman imaj natif la (`packages/cinerok_effects`).
- GitHub Actions pou build Android ak iOS.

## Kòmanse lokalman

```sh
flutter pub get
flutter run
```

Pou konstwi Android:

```sh
flutter build apk --release
```

Workflow GitHub Actions lan lanse sou push oswa pull request pou branch `main`, epi li disponib tou nan `workflow_dispatch`. Li mete APK Android ak build iOS san siyati kòm artifacts.

## Efè natif

`packages/cinerok_effects` gen yon premye efè C++ ki aplike yon ton cho dirèkteman sou yon buffer RGBA. Pou gwo imaj oswa kad videyo, rele fonksyon sa a sou yon worker isolate pou pwosesis la pa bloke koòdone a.

Ekran aktyèl la se baz UI a. Enpòtasyon videyo, preview videyo, timeline, efè vizyèl sou klip, ak ekspòtasyon videyo poko konekte.
