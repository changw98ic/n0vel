# writing_assistant

AI-powered writing assistant for novel authors. This is a Flutter desktop app with a GetX-based UI layer, Drift-backed storage, and multiple AI service integrations.

## Toolchain

The project requires:

- Flutter `3.41.7` or newer
- Dart `^3.11.4`

The minimum supported Flutter version is declared in [pubspec.yaml](./pubspec.yaml). If your local `flutter` is older, `flutter pub get` will fail before dependency resolution.

## Setup

```bash
flutter --version
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

## Verification

```bash
flutter analyze
flutter test
```

## Code Generation

Run `build_runner` after changes to:

- Drift tables under `lib/core/database/tables/`
- `freezed` models
- `json_serializable` models
- generated provider declarations

Files with generated parts must keep their corresponding `part '...g.dart';` and `part '...freezed.dart';` declarations in sync.
