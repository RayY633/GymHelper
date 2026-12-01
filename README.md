# GymHelper

Offline-first fitness logging for Android and iOS, built with Flutter, SQLite,
a Go REST API, and PostgreSQL. The interface supports English, Simplified Chinese,
and Traditional Chinese.

This is an early development project. Training plans, calendar cycles, local
reminders, and timed workout sessions are implemented. The API has no
authentication or user isolation and must remain private.

## Repository Layout

```text
mobile/       Flutter app, Android/iOS projects, and widget tests
server/       Go API, validation tests, and Dockerfile
compose.yaml  Local API and PostgreSQL services
```

## Requirements

- Flutter 3.44.0 or newer with Dart 3.13 or newer (matching pubspec.lock).
- Docker with Compose for the local backend.
- Go 1.23 or newer for backend development without Docker.
- Android SDK and JDK 17 for Android; macOS and Xcode for iOS.

Use `flutter doctor` to check the mobile toolchain. Application dependency
lockfiles (`mobile/pubspec.lock` and `server/go.sum`) are tracked.
CI uses Flutter 3.47.6, the version used to validate this repository.

## Start the Backend

From the repository root, create a local configuration:

```powershell
Copy-Item .env.example .env
```

Set a URL-safe `POSTGRES_PASSWORD` in `.env`, then start the services:

```sh
docker compose up --build
```

The API is available at `http://127.0.0.1:8080`; check `GET /healthz`.
The database is not published to a host port. The API binds to loopback by
default. `.env`, database files, signing keys, and build output are ignored
by Git. Only placeholder values belong in `.env.example`.

For physical-device testing on a trusted LAN, set `API_BIND_ADDRESS=0.0.0.0`
in `.env`, recreate the API container, and use the computer's LAN address
in the mobile configuration. Limit access with your firewall.

To run Go directly, set `DATABASE_URL` and optionally `PORT` before
`go run .` from `server/`. There is no embedded database password.
Compose supplies `DATABASE_URL` to the container automatically.
Changing `POSTGRES_PASSWORD` does not change the password in an existing
PostgreSQL volume; use PostgreSQL's password-management commands for that.

## Run the App

Android and iOS platform projects are included. From `mobile/`:

```sh
flutter pub get --enforce-lockfile

# Android emulator
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080

# iOS simulator (macOS)
flutter run --dart-define=API_BASE_URL=http://localhost:8080
```

For a physical device, supply the computer's LAN IP and allow only that
trusted network to reach the development API. Android debug builds permit
local HTTP; release builds require HTTPS. iOS permits local networking,
but production endpoints must use HTTPS. Configure production URLs with
`--dart-define=API_BASE_URL=https://your-api.example.com`.

The app saves changes locally. The cloud-upload action in the app bar
uploads pending changes in dependency order: plans, cycles, then sessions.
Edits made while an older snapshot is uploading remain queued until their
updated payload is acknowledged. A failed upload keeps pending records for
retry. Sync is upload-only: downloading remote changes, multi-device merges,
and conflict resolution are not implemented.

Android notification receivers and core library desugaring are configured.
The app requests notification permission when a reminder is saved and uses
inexact scheduling. Android may deliver a reminder later than requested.
The iOS notification delegate is configured for foreground delivery.

The generated application ID is `org.gymhelper.gymhelper`. Before store
distribution, choose your own identifiers, icons, and signing settings.
Android release builds currently use the Flutter template's debug signing
configuration; these are not store-ready artifacts.

## Web Testing

From `mobile/`, generate SQLite Web assets and run with a fixed port:

```sh
flutter pub get --enforce-lockfile
dart run sqflite_common_ffi_web:setup
flutter run -d chrome --web-port 8090
```

The browser stores its own SQLite data in IndexedDB, separate from phone data.
Use the same hostname and port to retain records between runs. Scheduled
reminders are mobile-only. Local browser workflows and analytics work without
the API; browser uploads require an API with an appropriate CORS policy or a
same-origin proxy. SQLite Web assets are generated and excluded from Git.
Regenerate them after upgrading the SQLite dependencies.

## API

| Method | Route | Purpose |
| --- | --- | --- |
| GET | /healthz | Database health |
| GET, POST | /api/v1/workouts | Read or save basic workout logs |
| GET, POST | /api/v1/plans | Read or save reusable training plans |
| GET, POST | /api/v1/cycles | Read or save cycles and calendar entries |
| GET | /api/v1/calendar?date=2026-10-05 | Plans scheduled for a date |
| POST | /api/v1/workout-sessions | Save a session snapshot |
| GET | /api/v1/workout-sessions?cycle_entry_id=UUID | Read a calendar entry's session |

Create plans before cycles and cycles before sessions. IDs are UUIDs; dates
use `YYYY-MM-DD`, reminder times use local `HH:mm`, and timestamps use
RFC 3339. POST operations upsert by ID.

A plan contains a name and ordered exercises with body-part labels, sets,
and target reps. A cycle contains an inclusive date range and entries
referencing saved plans. The source models in `mobile/lib/domain/` define
the complete payloads.

Sessions snapshot movement names and targets when training starts. Each set
records start/end times, with rest timestamps between sets. Only one movement
in a session may be active or resting. Completing all movements marks the
calendar entry complete. Entries with workout history cannot be removed or
reassigned.

## Calendar and Repeating Schedules

Create a cycle with an inclusive start/end date, then choose **Schedule plan**
under Plans (or from the empty training day on Home). Select a cycle and plan:

- **Select dates** lets you toggle multiple dates in the calendar. Dots mark
  dates that already have plans; different plans can share one day.
- **Every N days** generates dates between the selected start and end dates.
  An interval of 2 means the 1st, 3rd, 5th, and so on. Date arithmetic uses
  calendar days, including month boundaries and daylight-saving transitions.

Review the date preview and the new/skipped counts before saving. An existing
entry for the same cycle, plan and date is skipped, preserving its ID, completion
status and training history. This adds occurrences; deselecting a preview date
does not delete existing entries. Each cycle supports at most 500 entries across
all plans. Batches are validated and committed atomically against current data.

Repeat rules are expanded into ordinary calendar entries within the selected
range; they do not schedule beyond it. CSV exports and the existing API retain
all occurrence dates without a new schema or a background scheduling job.

## Languages

Choose **My → Language** (**我的 → 语言 / 語言**) to switch between **English**,
**简体中文**, and **繁體中文**. The choice is saved on this device and restored
at launch. On first launch, Chinese devices use their matching script; other
device languages use English. An explicit saved choice takes priority.

Navigation, forms, validation, charts, training timers, comparison screens, CSV
dialogs and the built-in date/time controls are localized. User-entered names,
notes and muscle tags are preserved. CSV field descriptions follow the chosen
language, while column names, record types, IDs and measurement data remain
compatible across languages. Language preferences are device settings and are
not included in training CSV exports.

Translations live in `mobile/lib/l10n/translations.dart`. Each Traditional Chinese
source message has Simplified Chinese and English equivalents. Preserve the
numbered `{0}` placeholders when editing them. The language tests check catalog
coverage, placeholder consistency, saved choices and cross-language CSV loading.

## Load and Export CSV

The app bar offers **載入資料** on the left and **匯出資料** on the right.
Export creates a single UTF-8 CSV of all local training data, with a localized
field dictionary, explicit units, original targets and actual set measurements.
Sets include readable context for spreadsheet tools and AI analysis.

Load a GymHelper CSV to review and merge it. Identical records are skipped;
conflicting records stop the entire import without overwriting local data.
Cloud upload remains available under **我的 → 同步資料**.
See [CSV format, field meanings and import behavior](docs/csv-format.md).

## Start Training and Compare Results

Open a scheduled plan from Home and choose **開始訓練**. Each exercise can
have an optional target weight and rest time in the plan. The start page lets
you adjust the working weight and rest target for this session.

Start and finish each set, then confirm the actual weight and repetitions.
The rest timer runs from finishing a set until starting the next set, including
time spent entering the set record. Leaving the page or refreshing does not
reset stored timestamps. The last set has no following rest interval.

Choose **計劃對比** during training, or **查看計劃對比** on a completed plan.
The comparison shows completed/planned sets, recorded weight × reps, and
per-set differences in weight, reps and rest. Original targets are snapshotted
when the session starts; later plan edits and session adjustments do not
rewrite them. Missing measurements and unset targets remain explicitly unknown.

SQLite schema version 7 adds optional planned and session settings. Older
set measurements are preserved; original weight/rest targets cannot be
reconstructed for historical sessions. The API accepts the same optional fields.

## Training Analytics

Trends can show **All plans** combined or one selected plan, with an independent
muscle-group filter. Several plans or sessions on the same day are added together;
rest days remain on the timeline. The plan summary includes completed/scheduled
entries, actual completed sets, distinct sessions with completed sets, known
weight × reps and measurement coverage. Missing measurements remain unknown.

Schedule completion counts use the planned calendar date. Actual sets and volume
use their set-completion timestamps, so a rescheduled or late workout can appear
in a different period from its original schedule. Muscle-filtered measurements
do not change the whole plan's scheduled-entry count.

Personal weekly limits apply to the combined load across all plans for the
selected muscle scope. Limit controls and warnings are available with All plans
selected. A single-plan chart omits the global threshold and explains how to
view it, rather than treating a per-plan subtotal as the combined training load.

The Trends tab now includes a stacked external-volume/load chart and completed
set chart, plus a default rolling-seven-day attention chart with a personal-limit
reference line and amber markers above it. A custom range of N inclusive calendar
days changes the curve to rolling N-day counts, including its captions and
tooltips. Weekly limits remain seven-day comparisons in the separate summary;
the curve shows the weekly reference line only for a seven-day range.
Points can be selected to inspect
their date and counts; unknown effort remains visible. After ending a set, users can confirm weight, actual reps, RIR, and
warmup status, or finish without measurements. High-effort sets (RIR 0-3) are an
operational reference, not a measured biological stimulus. Optional personal
weekly limits produce load reminders, not overtraining diagnoses. See the
[evidence and definitions](docs/training-load-research.md).

The analytics screen shows completed sets, target-rep totals, and distinct
training sessions for the last seven local calendar days (including today),
or an inclusive custom date range. Sets are assigned to the date they finish;
unfinished sets are excluded even if their session is in progress.

Muscle filters include labels from saved plans and historical session snapshots.
A completed set contributes in full to each muscle tagged on its movement.
Muscle totals therefore overlap and should not be added to obtain the overall
total. Multiple movements for a muscle in one session count as one session.
Target-rep totals are completed sets multiplied by their snapshotted target
reps, not actual reps or weight-based tonnage.

SQLite schema version 5 stores muscle labels when a session starts. Existing
version 4 sessions are backfilled from their currently available plan labels;
if their original exercise no longer exists, their sets contribute only to the
overall totals. Labels edited before this migration cannot be reconstructed.

## Checks

```sh
cd server
go test ./...
go vet ./...

cd ../mobile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

GitHub Actions checks formatting, analysis, tests, Go builds, Compose
configuration, and the API container build. Platform builds also require
their respective Android or Apple toolchains.

## Scope and Contributions

Authentication, user isolation, and production deployment are not implemented. Do not expose the
current API to the public internet.

See [CONTRIBUTING.md](CONTRIBUTING.md) for development guidelines and
[SECURITY.md](SECURITY.md) for security reporting. Licensed under the
[MIT License](LICENSE).
