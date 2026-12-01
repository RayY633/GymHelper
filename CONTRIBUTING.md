# Contributing

Use an issue to report a reproducible bug or discuss a larger change. Include
tool versions, steps to reproduce, and expected and actual behavior. Remove
credentials, personal training data, and device identifiers from logs.

## Development

Follow the setup in README.md. Keep changes focused and add regression tests
for behavior changes. Commit server/go.sum and mobile/pubspec.lock when
dependencies change. Android/iOS platform projects are tracked; local signing
files and machine-specific settings must remain ignored. Use Flutter 3.44.0
or newer (Dart 3.13 or newer) to match the checked-in dependency lockfile.

Run these checks before opening a pull request:

```sh
cd server
gofmt -w *.go
go test ./...
go vet ./...
cd ../mobile
flutter pub get
dart format lib test
flutter analyze
flutter test
```

Describe the problem, resulting behavior, and validation in your pull request.
Contributions are distributed under the project's MIT license.
