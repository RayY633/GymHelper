import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/local_database.dart';
import 'package:gymhelper/data/training_execution_repository.dart';
import 'package:gymhelper/data/training_plan_repository.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_execution.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late LocalDatabase local;
  late Database db;
  late TrainingExecutionRepository repository;
  late DateTime now;
  final plan = TrainingPlan(
    id: 'plan',
    name: '力量訓練',
    exercises: [
      TrainingPlanExercise(
        id: 'press',
        name: '臥推',
        bodyParts: ['胸'],
        sets: 2,
        reps: 8,
        weightKg: 50,
        restSeconds: 90,
      ),
    ],
  );
  final entry = CycleEntry(
    id: 'entry',
    planId: 'plan',
    scheduledDate: DateTime(2026, 12, 1),
  );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('gymhelper-session-');
    local = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${directory.path}/test.db',
    );
    db = await local.database;
    await TrainingPlanRepository(localDatabase: local).save(plan);
    await db.insert('training_cycles', {
      'id': 'cycle',
      'name': '週期',
      'starts_on': '2026-12-01',
      'ends_on': '2026-12-31',
      'updated_at': '2026-12-01',
    });
    await db.insert('cycle_entries', {
      'id': 'entry',
      'cycle_id': 'cycle',
      'plan_id': 'plan',
      'scheduled_date': '2026-12-01',
      'position': 0,
    });
    now = DateTime.utc(2026, 12, 1, 1);
    repository = TrainingExecutionRepository(
      localDatabase: local,
      clock: () => now,
    );
  });
  tearDown(() async {
    await local.close();
    await directory.delete(recursive: true);
  });

  test('snapshot targets stay immutable while settings, actual sets and rest persist', () async {
    var result = await repository.prepareSession(
      calendarEntry: entry,
      plan: plan,
      settings: {
        'press': const MovementTrainingSettings(weightKg: 45, restSeconds: 60),
      },
    );
    expect(result.movements.single.sets, isEmpty);
    expect(result.movements.single.targetWeightKg, 50);
    expect(result.movements.single.targetRestSeconds, 90);
    expect(result.movements.single.workingWeightKg, 45);
    expect(result.movements.single.restSeconds, 60);
    final storedPlan = (await TrainingPlanRepository(
      localDatabase: local,
    ).getAll()).single;
    expect(storedPlan.exercises.single.weightKg, 50);
    expect(storedPlan.exercises.single.restSeconds, 90);
    // Removing the original exercise must not prevent resuming its snapshot.
    final edited = TrainingPlan(
      id: 'plan',
      name: 'Edited',
      exercises: [
        TrainingPlanExercise(
          id: 'row',
          name: '划船',
          bodyParts: ['背'],
          sets: 1,
          reps: 12,
        ),
      ],
    );
    await TrainingPlanRepository(localDatabase: local).save(edited);
    await repository.startSet(
      calendarEntry: entry,
      plan: edited,
      planExerciseId: 'press',
    );
    now = now.add(const Duration(seconds: 30));
    await repository.finishCurrentSet(entry.id, weightKg: 45, actualReps: 7);
    await local.close();
    local = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${directory.path}/test.db',
    );
    repository = TrainingExecutionRepository(
      localDatabase: local,
      clock: () => now,
    );
    result = (await repository.getForCalendarEntry(entry.id))!;
    expect(result.movements.single.status, 'resting');
    expect(result.movements.single.sets.single.restDuration, isNull);
    now = now.add(const Duration(seconds: 75));
    await repository.startSet(
      calendarEntry: entry,
      plan: edited,
      planExerciseId: 'press',
    );
    now = now.add(const Duration(seconds: 25));
    final transition = await repository.finishCurrentSet(
      entry.id,
      weightKg: 47.5,
      actualReps: 8,
    );
    expect(transition.planCompleted, isTrue);
    final movement = transition.execution.movements.single;
    expect(movement.targetWeightKg, 50);
    expect(movement.targetRestSeconds, 90);
    expect(movement.bodyParts, ['胸']);
    expect(movement.sets.first.restDuration, const Duration(seconds: 75));
    expect(movement.sets.last.restDuration, isNull);
    expect(movement.workingWeightKg, 47.5);
    db = await local.database;
    expect((await db.query('cycle_entries')).single['completed'], 1);
    final queue = await db.query(
      'sync_queue',
      where: 'operation = ?',
      whereArgs: ['upsert_session'],
    );
    final payload =
        jsonDecode(queue.single['payload']! as String) as Map<String, dynamic>;
    final snapshot = WorkoutExecution.fromJson(payload).movements.single;
    expect(snapshot.targetWeightKg, 50);
    expect(snapshot.sets.first.actualReps, 7);
    expect(snapshot.sets.first.restDuration, const Duration(seconds: 75));
    await expectLater(
      repository.prepareSession(
        calendarEntry: entry,
        plan: edited,
        settings: {'press': const MovementTrainingSettings(weightKg: 60)},
      ),
      throwsStateError,
    );
  });

  test('invalid configuration rolls back session creation', () async {
    for (final setting in [
      const MovementTrainingSettings(weightKg: -1),
      const MovementTrainingSettings(weightKg: double.nan),
      const MovementTrainingSettings(restSeconds: 3601),
    ]) {
      await expectLater(
        repository.prepareSession(
          calendarEntry: entry,
          plan: plan,
          settings: {'press': setting},
        ),
        throwsArgumentError,
      );
      expect(await repository.getForCalendarEntry(entry.id), isNull);
    }
    await expectLater(
      repository.prepareSession(
        calendarEntry: entry,
        plan: plan,
        settings: {'missing': const MovementTrainingSettings()},
      ),
      throwsStateError,
    );
    expect(await repository.getForCalendarEntry(entry.id), isNull);
  });
}
