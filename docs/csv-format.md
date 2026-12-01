# GymHelper CSV v1

Use **載入資料** (left) to select a GymHelper CSV and review its contents before
merging it into this device. Use **匯出資料** (right) to save all local training
data as one `.csv` file. On Web, the browser downloads the file. On mobile,
the system file picker chooses the location. Cloud sync remains under **我的**.

The export is UTF-8 with a BOM for Chinese text in spreadsheet applications,
comma-separated, with a header, CRLF record separators, quoted cells, and
doubled embedded quotation marks. Embedded newlines are valid CSV. Read it
with a CSV parser rather than splitting lines or commas manually.

Every row has `format_version=gymhelper_csv_v1` and a `record_type`. The file
contains a data dictionary in the selected interface language in
`field_definition` rows and a `file_info`
row explaining units, missing values, and interpretation. These rows are
documentation, not workout observations. Column names, record types, IDs and
measurements are language-independent; files exported in one language can be
loaded while another language is selected. User-entered text is not translated.
`record_id` identifies an entity
within its record type. Preserve IDs to restore relationships.

| record_type | Meaning | Parent relationship |
| --- | --- | --- |
| plan | Current training plan | — |
| plan_exercise | Current planned exercise, sets, reps, weight and rest | plan_id → plan |
| cycle | Training calendar cycle | — |
| calendar_entry | Scheduled date, completion and reminder settings | cycle_id → cycle; plan_id → plan |
| session | Actual training session, possibly still in progress | calendar_entry_id → calendar_entry; plan_id → plan |
| movement | Immutable original targets and adjustable session settings | session_id → session |
| set | One performed or running set | movement_id → movement |
| workout | Standalone legacy workout and notes | — |
| weekly_limit | Local personal limit per muscle or all training | record_id is JSON null for all training, or a JSON muscle-name string |

Multi-date selections and every-N-day schedules are exported as ordinary
`calendar_entry` rows, one per scheduled occurrence. Several different plans
can share a date. Keep their distinct IDs; do not deduplicate by date alone.

For AI analysis or a spreadsheet, filter `record_type=set`. Each set includes
readable `context_*` columns for the plan, date, movement, muscles and original
targets. These are derived from the related entities; the importer checks their
consistency. Do not edit them independently of their source entities.

## Measurement rules

- `*_kg` is external weight in kilograms. Zero means a recorded zero external
  load, including bodyweight exercise; an empty cell means unknown or unset.
- `actual_reps` is measured repetitions, including a valid zero. It is never
  filled from `planned_reps_per_set` or `snapshot_target_reps_per_set`.
- `*_seconds` is seconds. `actual_rest_seconds` is the interval after this set
  until the next set starts. An unfinished interval or the last set is empty.
- `*_at_utc` is an ISO 8601 UTC timestamp ending in `Z`.
- `*_date_local` is a calendar date `YYYY-MM-DD`. `reminder_time_local_hhmm` is
  a local 24-hour time `HH:mm`. These are not UTC instants.
- `is_warmup` and `calendar_completed` use `1=true`, `0=false`.
- `muscle_groups_json` is a JSON array. Muscle tags overlap; do not sum muscle
  subtotals to obtain the overall total.
- A completed set has a nonempty `set_ended_at_utc`. Exclude running sets from
  completed-set totals. `actual_volume_kg_reps` is populated only for completed
  sets with known weight and reps. It is weight × reps, not mechanical work.
- High-effort working sets in this app have a completed set, actual reps > 0,
  `is_warmup=0`, and recorded RIR between 0 and 3 inclusive. Missing RIR does
  not mean ineffective training. Weekly limits are personal preferences.
- `planned_*` describes the current plan. `snapshot_*` and `context_target_*`
  describe original targets at session creation. `session_*` weight/rest fields
  are adjustable working settings, not per-set measurements.

Strings that could be interpreted as spreadsheet formulas, or originally start
with an apostrophe, receive one leading apostrophe. GymHelper removes exactly
that protection prefix on import. External readers should also remove that one
prefix from escaped text when reconstructing original text. Numeric cells are
numeric strings without this prefix.

## Loading and integrity

Only this versioned GymHelper format can be loaded; arbitrary CSV exports from
other apps need an explicit field conversion. Files are limited to 10 MiB and
100,000 CSV records, including dictionary rows. Canceling the picker or preview
does not change data.

Loading merges new IDs. Identical records are skipped. If an existing ID has
different contents, loading stops rather than overwriting the local record.
Invalid relationships, dates, numbers, state transitions, or derived context
abort the transaction; no partial records or sync operations are retained.
Existing records not mentioned by the file are kept. This is an additive merge,
not a replace-all restore or a multi-device conflict resolver.

New imported entities enter the normal upload queue in dependency order.
The export excludes that operational queue and credentials. Reminder settings
are restored as data; importing does not request notification permission or
activate OS notifications. Re-save the calendar reminder to activate it.

Python example for reading the export without third-party packages:

```python
import csv

with open('gymhelper_all_data.csv', encoding='utf-8-sig', newline='') as f:
    sets = [r for r in csv.DictReader(f)
            if r['record_type'] == 'set' and r['set_ended_at_utc']]

print('Completed sets:', len(sets))
known_volume = [float(r['actual_volume_kg_reps']) for r in sets
                if r['actual_volume_kg_reps'] != '']
print('Recorded external volume (kg·reps):', sum(known_volume))
print('Weight/repetition coverage:', len(known_volume), '/', len(sets))
```
