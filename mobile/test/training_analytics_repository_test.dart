import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/local_database.dart';
import 'package:gymhelper/data/training_analytics_repository.dart';
import 'package:gymhelper/data/training_execution_repository.dart';
import 'package:gymhelper/data/training_plan_repository.dart';
import 'package:gymhelper/data/training_load_repository.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late LocalDatabase local;
  late Database db;
  late TrainingAnalyticsRepository repository;
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('gymhelper-analytics-');
    local = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${directory.path}/test.db',
    );
    db = await local.database;
    repository = TrainingAnalyticsRepository(localDatabase: local);
    await db.insert('training_plans', {
      'id': 'plan',
      'name': 'Upper body',
      'updated_at': '2026-10-01',
    });
    await db.insert('plan_exercises', {
      'id': 'exercise',
      'plan_id': 'plan',
      'name': 'Press',
      'body_parts': jsonEncode(['chest', 'triceps', 'legs']),
      'sets': 3,
      'reps': 10,
      'position': 0,
    });
    await db.insert('training_cycles', {
      'id': 'cycle',
      'name': 'Block',
      'starts_on': '2026-10-01',
      'ends_on': '2026-10-31',
      'updated_at': '2026-10-01',
    });
  });
  tearDown(() async {
    await local.close();
    await directory.delete(recursive: true);
  });

  Future<void> removeVersion7Columns() async {
    for (final column in ['weight_kg', 'rest_seconds']) {
      await db.execute('ALTER TABLE plan_exercises DROP COLUMN $column');
    }
    for (final column in [
      'target_weight_kg',
      'target_rest_seconds',
      'working_weight_kg',
      'rest_seconds',
    ]) {
      await db.execute('ALTER TABLE session_movements DROP COLUMN $column');
    }
  }

  Future<void> session(String id) async {
    await db.insert('cycle_entries', {
      'id': id,
      'cycle_id': 'cycle',
      'plan_id': 'plan',
      'scheduled_date': '2026-10-01',
      'position': id == 's1' ? 0 : 1,
    });
    await db.insert('workout_sessions', {
      'id': id,
      'cycle_entry_id': id,
      'plan_id': 'plan',
      'status': 'in_progress',
      'started_at': '2026-10-01T00:00:00Z',
      'updated_at': '2026-10-01T00:00:00Z',
    });
  }

  Future<void> movement(
    String id,
    String sessionId,
    List<String> muscles,
    int reps,
  ) async {
    await db.insert('session_movements', {
      'id': id,
      'session_id': sessionId,
      'plan_exercise_id': id,
      'name': id,
      'body_parts': jsonEncode(muscles),
      'planned_sets': 10,
      'target_reps': reps,
      'position': 0,
      'status': 'pending',
    });
  }

  Future<void> setRecord(String movementId, int number, DateTime? ended) async {
    await db.insert('movement_sets', {
      'id': '$movementId-$number',
      'movement_id': movementId,
      'set_number': number,
      'started_at': (ended ?? DateTime(2026, 10, 4)).toUtc().toIso8601String(),
      'ended_at': ended?.toUtc().toIso8601String(),
    });
  }

  test(
    'last seven days includes today and respects both date boundaries',
    () async {
      final range = TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4, 17));
      expect(range.start, DateTime(2026, 9, 28));
      expect(range.endExclusive, DateTime(2026, 10, 5));
      await session('s1');
      await movement('press', 's1', ['chest', ' chest ', 'triceps'], 10);
      await movement('fly', 's1', ['chest'], 12);
      await session('s2');
      await movement('row', 's2', ['back'], 8);
      await setRecord(
        'press',
        1,
        range.start.subtract(const Duration(milliseconds: 1)),
      );
      await setRecord('press', 2, range.start);
      await setRecord(
        'press',
        3,
        range.endExclusive.subtract(const Duration(milliseconds: 1)),
      );
      await setRecord('press', 4, range.endExclusive);
      await setRecord('press', 5, null);
      await setRecord('fly', 1, DateTime(2026, 10, 2));
      await setRecord('row', 1, DateTime(2026, 10, 3));

      final result = await repository.getSummary(range);
      expect(result.total.completedSets, 4);
      expect(result.total.targetReps, 40);
      expect(result.total.sessions, 2);
      expect(result.byMuscle['chest']!.completedSets, 3);
      expect(result.byMuscle['chest']!.targetReps, 32);
      expect(result.byMuscle['chest']!.sessions, 1);
      expect(result.byMuscle['triceps']!.completedSets, 2);
      expect(result.byMuscle['legs']!.completedSets, 0);
      expect(result.byMuscle['back']!.sessions, 1);
    },
  );

  test('custom range includes only completed sets on selected dates', () async {
    await session('s1');
    await movement('press', 's1', ['chest'], 10);
    await setRecord('press', 1, DateTime(2026, 10, 1, 23, 59));
    await setRecord('press', 2, DateTime(2026, 10, 2));
    await setRecord('press', 3, DateTime(2026, 10, 2, 23, 59));
    await setRecord('press', 4, DateTime(2026, 10, 3));
    final result = await repository.getSummary(
      TrainingDateRange(
        start: DateTime(2026, 10, 2),
        end: DateTime(2026, 10, 2),
      ),
    );
    expect(result.total.completedSets, 2);
    expect(result.total.targetReps, 20);
    expect(result.total.sessions, 1);
  });

  test('empty period keeps created muscle groups with zero metrics', () async {
    final result = await repository.getSummary(
      TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4)),
    );
    expect(result.total.completedSets, 0);
    expect(result.total.sessions, 0);
    expect(result.byMuscle.keys, ['chest', 'legs', 'triceps']);
  });

  test('training snapshots preserve muscle labels after plan edits', () async {
    await session('s1');
    final plan = TrainingPlan(
      id: 'plan',
      name: 'Upper body',
      exercises: [
        TrainingPlanExercise(
          id: 'exercise',
          name: 'Press',
          bodyParts: ['chest'],
          sets: 1,
          reps: 10,
          position: 0,
        ),
      ],
    );
    final execution = TrainingExecutionRepository(
      localDatabase: local,
      clock: () => DateTime(2026, 10, 2),
    );
    // startSet creates its own session snapshot for a new calendar entry.
    await db.delete('workout_sessions', where: 'id = ?', whereArgs: ['s1']);
    await execution.startSet(
      calendarEntry: CycleEntry(
        id: 's1',
        planId: 'plan',
        scheduledDate: DateTime(2026, 10, 1),
      ),
      plan: plan,
      planExerciseId: 'exercise',
    );
    await execution.finishCurrentSet('s1', weightKg: 50, actualReps: 8, rir: 2);
    await TrainingPlanRepository(localDatabase: local).save(
      TrainingPlan(
        id: 'plan',
        name: 'Updated',
        exercises: [
          TrainingPlanExercise(
            id: 'exercise',
            name: 'Press',
            bodyParts: ['shoulders'],
            sets: 1,
            reps: 10,
            position: 0,
          ),
        ],
      ),
    );
    final result = await repository.getSummary(
      TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4)),
    );
    expect(result.byMuscle['chest']!.completedSets, 1);
    expect(result.byMuscle['shoulders']!.completedSets, 0);
    final load = await TrainingLoadRepository(localDatabase: local).getReport(
      TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4)),
      muscle: 'chest',
    );
    expect(load.volume, 400);
    expect(load.hardSets, 1);
    final queued = await db.query(
      'sync_queue',
      where: 'operation = ?',
      whereArgs: ['upsert_session'],
    );
    final payload =
        jsonDecode(queued.single['payload']! as String) as Map<String, dynamic>;
    final set = payload['movements'][0]['sets'][0] as Map<String, dynamic>;
    expect(set['weight_kg'], 50);
    expect(set['actual_reps'], 8);
    expect(set['rir'], 2);
  });

  test(
    'version 4 migration backfills available muscle labels without losing sets',
    () async {
      await session('s1');
      await movement('press', 's1', ['chest'], 10);
      await db.update('session_movements', {'plan_exercise_id': 'exercise'});
      await setRecord('press', 1, DateTime(2026, 10, 2));
      await movement('deleted-exercise', 's1', ['back'], 8);
      await setRecord('deleted-exercise', 1, DateTime(2026, 10, 2));
      await db.execute('ALTER TABLE session_movements DROP COLUMN body_parts');
      for (final column in ['weight_kg', 'actual_reps', 'rir', 'is_warmup']) {
        await db.execute('ALTER TABLE movement_sets DROP COLUMN $column');
      }
      await db.execute('DROP TABLE training_load_limits');
      await removeVersion7Columns();
      await db.setVersion(4);
      await local.close();
      local = LocalDatabase(
        factory: databaseFactoryFfi,
        databasePath: '${directory.path}/test.db',
      );
      db = await local.database;
      final rows = await db.query('session_movements');
      final press = rows.singleWhere((row) => row['id'] == 'press');
      final orphan = rows.singleWhere((row) => row['id'] == 'deleted-exercise');
      expect(jsonDecode(press['body_parts']! as String), [
        'chest',
        'triceps',
        'legs',
      ]);
      expect(jsonDecode(orphan['body_parts']! as String), isEmpty);
      expect((await db.query('movement_sets')).length, 2);
      final result = await TrainingAnalyticsRepository(localDatabase: local)
          .getSummary(TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4)));
      expect(result.total.completedSets, 2);
      expect(result.byMuscle['chest']!.completedSets, 1);
    },
  );

  test(
    'version 5 migration preserves legacy sets as unknown measurements',
    () async {
      await session('s1');
      await movement('press', 's1', ['chest'], 10);
      await setRecord('press', 1, DateTime(2026, 10, 2));
      for (final column in ['weight_kg', 'actual_reps', 'rir', 'is_warmup']) {
        await db.execute('ALTER TABLE movement_sets DROP COLUMN $column');
      }
      await db.execute('DROP TABLE training_load_limits');
      await removeVersion7Columns();
      await db.setVersion(5);
      await local.close();
      local = LocalDatabase(
        factory: databaseFactoryFfi,
        databasePath: '${directory.path}/test.db',
      );
      db = await local.database;
      final set = (await db.query('movement_sets')).single;
      expect(set['weight_kg'], isNull);
      expect(set['actual_reps'], isNull);
      expect(set['rir'], isNull);
      final report = await TrainingLoadRepository(localDatabase: local)
          .getReport(TrainingDateRange.lastSevenDays(DateTime(2026, 10, 4)));
      expect(report.sets, 1);
      expect(report.unknownSets, 1);
      expect(report.measuredSets, 0);
      expect(report.volume, 0);
    },
  );
  test(
    'version 6 migration preserves measurements without inventing targets',
    () async {
      await session('s1');
      await movement('press', 's1', ['chest'], 10);
      await setRecord('press', 1, DateTime(2026, 10, 2));
      await db.update('movement_sets', {'weight_kg': 50.0, 'actual_reps': 8});
      await removeVersion7Columns();
      await db.setVersion(6);
      await local.close();
      local = LocalDatabase(
        factory: databaseFactoryFfi,
        databasePath: '${directory.path}/test.db',
      );
      db = await local.database;
      final movementRow = (await db.query('session_movements')).single;
      expect(movementRow['target_weight_kg'], isNull);
      expect(movementRow['target_rest_seconds'], isNull);
      final set = (await db.query('movement_sets')).single;
      expect(set['weight_kg'], 50);
      expect(set['actual_reps'], 8);
    },
  );
}
