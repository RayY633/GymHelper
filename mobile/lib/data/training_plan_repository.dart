import 'dart:convert';

import '../domain/training_plan.dart';
import 'local_database.dart';

class TrainingPlanRepository {
  TrainingPlanRepository({LocalDatabase? localDatabase})
    : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;

  Future<void> save(TrainingPlan plan) async {
    final normalized = _normalizeAndValidate(plan);
    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      await txn.delete(
        'plan_exercises',
        where: 'plan_id = ?',
        whereArgs: [normalized.id],
      );
      final planValues = {
        'name': normalized.name,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      final updatedPlans = await txn.update(
        'training_plans',
        planValues,
        where: 'id = ?',
        whereArgs: [normalized.id],
      );
      if (updatedPlans == 0) {
        await txn.insert('training_plans', {
          'id': normalized.id,
          ...planValues,
        });
      }
      for (var index = 0; index < normalized.exercises.length; index++) {
        final exercise = normalized.exercises[index];
        await txn.insert('plan_exercises', {
          'id': exercise.id,
          'plan_id': normalized.id,
          'name': exercise.name,
          'body_parts': jsonEncode(exercise.bodyParts),
          'sets': exercise.sets,
          'reps': exercise.reps,
          'weight_kg': exercise.weightKg,
          'rest_seconds': exercise.restSeconds,
          'position': index,
        });
      }
      await txn.delete(
        'sync_queue',
        where: 'entity_id = ? AND operation = ?',
        whereArgs: [normalized.id, 'upsert_plan'],
      );
      await txn.insert('sync_queue', {
        'entity_id': normalized.id,
        'operation': 'upsert_plan',
        'payload': jsonEncode(normalized.toJson()),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  TrainingPlan _normalizeAndValidate(TrainingPlan plan) {
    final name = plan.name.trim();
    if (name.isEmpty || name.length > 100 || plan.exercises.length > 50) {
      throw ArgumentError('Plan name or exercise count is invalid.');
    }

    final exerciseIds = <String>{};
    final exercises = <TrainingPlanExercise>[];
    for (var index = 0; index < plan.exercises.length; index++) {
      final exercise = plan.exercises[index];
      final exerciseName = exercise.name.trim();
      final bodyParts = exercise.bodyParts.map((part) => part.trim()).toList();
      if (exerciseName.isEmpty ||
          exerciseName.length > 100 ||
          exercise.sets < 1 ||
          exercise.sets > 100 ||
          exercise.reps < 1 ||
          exercise.reps > 1000 ||
          exercise.weightKg != null &&
              (!exercise.weightKg!.isFinite ||
                  exercise.weightKg! < 0 ||
                  exercise.weightKg! > 2000) ||
          exercise.restSeconds != null &&
              (exercise.restSeconds! < 0 || exercise.restSeconds! > 3600) ||
          bodyParts.isEmpty ||
          bodyParts.length > 8 ||
          bodyParts.any((part) => part.isEmpty || part.length > 40) ||
          !exerciseIds.add(exercise.id)) {
        throw ArgumentError('Plan exercise details are invalid.');
      }
      exercises.add(
        TrainingPlanExercise(
          id: exercise.id,
          name: exerciseName,
          bodyParts: bodyParts,
          sets: exercise.sets,
          reps: exercise.reps,
          position: index,
          weightKg: exercise.weightKg,
          restSeconds: exercise.restSeconds,
        ),
      );
    }
    return TrainingPlan(id: plan.id, name: name, exercises: exercises);
  }

  Future<List<TrainingPlan>> getAll() async {
    final db = await _localDatabase.database;
    final planRows = await db.query(
      'training_plans',
      orderBy: 'name COLLATE NOCASE',
    );
    final plans = <TrainingPlan>[];
    for (final row in planRows) {
      final exerciseRows = await db.query(
        'plan_exercises',
        where: 'plan_id = ?',
        whereArgs: [row['id']],
        orderBy: 'position',
      );
      final exercises = exerciseRows
          .map((exercise) {
            return {
              ...exercise,
              'body_parts': jsonDecode(exercise['body_parts']! as String),
            };
          })
          .toList(growable: false);
      plans.add(TrainingPlan.fromJson({...row, 'exercises': exercises}));
    }
    return plans;
  }
}
