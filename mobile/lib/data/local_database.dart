import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

class LocalDatabase {
  LocalDatabase({this.factory, this.databasePath});

  static final LocalDatabase instance = LocalDatabase();
  final DatabaseFactory? factory;
  final String? databasePath;
  Database? _database;

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  Future<Database> get database async {
    final existing = _database;
    if (existing != null) return existing;

    final resolvedFactory =
        factory ?? (kIsWeb ? databaseFactoryFfiWeb : databaseFactory);
    final resolvedPath =
        databasePath ??
        path.join(await resolvedFactory.getDatabasesPath(), 'gymhelper.db');
    final opened = await resolvedFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 7,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await db.execute('''
          CREATE TABLE workouts (
            id TEXT PRIMARY KEY,
            started_at TEXT NOT NULL,
            ended_at TEXT,
            notes TEXT NOT NULL DEFAULT ''
          )
        ''');
          await db.execute('''
          CREATE TABLE sync_queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entity_id TEXT NOT NULL,
            operation TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
          await db.execute(
            'CREATE INDEX sync_queue_created_at_idx ON sync_queue(created_at)',
          );
          await _createPlanTables(db);
          await _createCycleTables(db);
          await _createExecutionTables(db);
          await _createLoadLimits(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createPlanTables(db);
          if (oldVersion < 3) await _createCycleTables(db);
          if (oldVersion < 4) await _createExecutionTables(db);
          if (oldVersion < 5) {
            if (oldVersion >= 4) {
              await db.execute(
                "ALTER TABLE session_movements ADD COLUMN body_parts TEXT NOT NULL DEFAULT '[]'",
              );
            }
            // Older sessions only have the current plan's muscle labels available.
            await db.execute('''
            UPDATE session_movements
            SET body_parts = COALESCE(
              (SELECT body_parts FROM plan_exercises
               WHERE plan_exercises.id = session_movements.plan_exercise_id),
              '[]'
            )
          ''');
          }
          if (oldVersion < 6) {
            if (oldVersion >= 4) {
              await db.execute(
                'ALTER TABLE movement_sets ADD COLUMN weight_kg REAL CHECK (weight_kg BETWEEN 0 AND 2000)',
              );
              await db.execute(
                'ALTER TABLE movement_sets ADD COLUMN actual_reps INTEGER CHECK (actual_reps BETWEEN 0 AND 1000)',
              );
              await db.execute(
                'ALTER TABLE movement_sets ADD COLUMN rir INTEGER CHECK (rir BETWEEN 0 AND 10)',
              );
              await db.execute(
                'ALTER TABLE movement_sets ADD COLUMN is_warmup INTEGER NOT NULL DEFAULT 0 CHECK (is_warmup IN (0, 1))',
              );
            }
            await _createLoadLimits(db);
          }
          if (oldVersion < 7) {
            if (oldVersion >= 2) {
              await db.execute(
                'ALTER TABLE plan_exercises ADD COLUMN weight_kg REAL CHECK (weight_kg BETWEEN 0 AND 2000)',
              );
              await db.execute(
                'ALTER TABLE plan_exercises ADD COLUMN rest_seconds INTEGER CHECK (rest_seconds BETWEEN 0 AND 3600)',
              );
            }
            if (oldVersion >= 4) {
              await db.execute(
                'ALTER TABLE session_movements ADD COLUMN target_weight_kg REAL CHECK (target_weight_kg BETWEEN 0 AND 2000)',
              );
              await db.execute(
                'ALTER TABLE session_movements ADD COLUMN target_rest_seconds INTEGER CHECK (target_rest_seconds BETWEEN 0 AND 3600)',
              );
              await db.execute(
                'ALTER TABLE session_movements ADD COLUMN working_weight_kg REAL CHECK (working_weight_kg BETWEEN 0 AND 2000)',
              );
              await db.execute(
                'ALTER TABLE session_movements ADD COLUMN rest_seconds INTEGER CHECK (rest_seconds BETWEEN 0 AND 3600)',
              );
            }
          }
        },
      ),
    );
    _database = opened;
    return opened;
  }
}

Future<void> _createPlanTables(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE training_plans (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE plan_exercises (
      id TEXT PRIMARY KEY,
      plan_id TEXT NOT NULL REFERENCES training_plans(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      body_parts TEXT NOT NULL,
      sets INTEGER NOT NULL CHECK (sets BETWEEN 1 AND 100),
      reps INTEGER NOT NULL CHECK (reps BETWEEN 1 AND 1000),
      weight_kg REAL CHECK (weight_kg BETWEEN 0 AND 2000),
      rest_seconds INTEGER CHECK (rest_seconds BETWEEN 0 AND 3600),
      position INTEGER NOT NULL,
      UNIQUE (plan_id, position)
    )
  ''');
  await db.execute(
    'CREATE INDEX plan_exercises_plan_position_idx ON plan_exercises(plan_id, position)',
  );
}

Future<void> _createCycleTables(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE training_cycles (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      starts_on TEXT NOT NULL,
      ends_on TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      CHECK (ends_on >= starts_on)
    )
  ''');
  await db.execute('''
    CREATE TABLE cycle_entries (
      id TEXT PRIMARY KEY,
      cycle_id TEXT NOT NULL REFERENCES training_cycles(id) ON DELETE CASCADE,
      plan_id TEXT NOT NULL REFERENCES training_plans(id),
      scheduled_date TEXT NOT NULL,
      completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1)),
      reminder_time TEXT,
      reminder_message TEXT NOT NULL DEFAULT '',
      position INTEGER NOT NULL,
      UNIQUE (cycle_id, position)
    )
  ''');
  await db.execute(
    'CREATE INDEX cycle_entries_date_idx ON cycle_entries(scheduled_date)',
  );
}

Future<void> _createExecutionTables(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE workout_sessions (
      id TEXT PRIMARY KEY,
      cycle_entry_id TEXT NOT NULL UNIQUE REFERENCES cycle_entries(id),
      plan_id TEXT NOT NULL REFERENCES training_plans(id),
      status TEXT NOT NULL CHECK (status IN ('in_progress', 'completed')),
      started_at TEXT NOT NULL,
      ended_at TEXT,
      updated_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE TABLE session_movements (
      id TEXT PRIMARY KEY,
      session_id TEXT NOT NULL REFERENCES workout_sessions(id) ON DELETE CASCADE,
      plan_exercise_id TEXT NOT NULL,
      name TEXT NOT NULL,
      planned_sets INTEGER NOT NULL CHECK (planned_sets > 0),
      body_parts TEXT NOT NULL DEFAULT '[]',
      target_reps INTEGER NOT NULL CHECK (target_reps > 0),
      target_weight_kg REAL CHECK (target_weight_kg BETWEEN 0 AND 2000),
      target_rest_seconds INTEGER CHECK (target_rest_seconds BETWEEN 0 AND 3600),
      working_weight_kg REAL CHECK (working_weight_kg BETWEEN 0 AND 2000),
      rest_seconds INTEGER CHECK (rest_seconds BETWEEN 0 AND 3600),
      position INTEGER NOT NULL,
      status TEXT NOT NULL CHECK (status IN ('pending', 'active', 'resting', 'completed')),
      completed_at TEXT,
      UNIQUE (session_id, plan_exercise_id)
    )
  ''');
  await db.execute('''
    CREATE TABLE movement_sets (
      id TEXT PRIMARY KEY,
      movement_id TEXT NOT NULL REFERENCES session_movements(id) ON DELETE CASCADE,
      set_number INTEGER NOT NULL CHECK (set_number > 0),
      started_at TEXT NOT NULL,
      ended_at TEXT,
      rest_started_at TEXT,
      rest_ended_at TEXT,
      weight_kg REAL CHECK (weight_kg BETWEEN 0 AND 2000),
      actual_reps INTEGER CHECK (actual_reps BETWEEN 0 AND 1000),
      rir INTEGER CHECK (rir BETWEEN 0 AND 10),
      is_warmup INTEGER NOT NULL DEFAULT 0 CHECK (is_warmup IN (0, 1)),
      UNIQUE (movement_id, set_number)
    )
  ''');
  await db.execute(
    'CREATE INDEX session_movements_session_position_idx ON session_movements(session_id, position)',
  );
  await db.execute(
    'CREATE INDEX movement_sets_movement_number_idx ON movement_sets(movement_id, set_number)',
  );
}

Future<void> _createLoadLimits(DatabaseExecutor db) => db.execute('''
  CREATE TABLE training_load_limits (
    scope TEXT PRIMARY KEY,
    weekly_sets INTEGER NOT NULL CHECK (weekly_sets BETWEEN 1 AND 100)
  )
''');
