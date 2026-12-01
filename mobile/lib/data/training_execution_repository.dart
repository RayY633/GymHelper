import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../domain/training_cycle.dart';
import '../domain/training_execution.dart';
import '../domain/training_plan.dart';
import 'local_database.dart';

class TrainingExecutionRepository {
  TrainingExecutionRepository({
    LocalDatabase? localDatabase,
    DateTime Function()? clock,
  }) : _localDatabase = localDatabase ?? LocalDatabase.instance,
       _clock = clock ?? DateTime.now;

  final LocalDatabase _localDatabase;
  final DateTime Function() _clock;

  Future<WorkoutExecution?> getForCalendarEntry(String cycleEntryId) async {
    final db = await _localDatabase.database;
    final rows = await db.query(
      'workout_sessions',
      where: 'cycle_entry_id = ?',
      whereArgs: [cycleEntryId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _loadExecution(db, rows.single);
  }

  Future<WorkoutExecution> prepareSession({
    required CycleEntry calendarEntry,
    required TrainingPlan plan,
    Map<String, MovementTrainingSettings> settings = const {},
  }) async {
    final db = await _localDatabase.database;
    return db.transaction((txn) async {
      final session = await _ensureSession(txn, calendarEntry, plan);
      final sessionId = session['id']! as String;
      if (settings.isNotEmpty && session['status'] == 'completed') {
        throw StateError('Completed training cannot be reconfigured.');
      }
      for (final entry in settings.entries) {
        _validateSettings(entry.value.weightKg, entry.value.restSeconds);
        final rows = await txn.query(
          'session_movements',
          where: 'session_id = ? AND plan_exercise_id = ?',
          whereArgs: [sessionId, entry.key],
        );
        if (rows.isEmpty || rows.single['status'] == 'completed') {
          throw StateError('Movement cannot be configured.');
        }
        await txn.update(
          'session_movements',
          {
            'working_weight_kg': entry.value.weightKg,
            'rest_seconds': entry.value.restSeconds,
          },
          where: 'id = ?',
          whereArgs: [rows.single['id']],
        );
      }
      if (session['status'] != 'completed') {
        await txn.update(
          'workout_sessions',
          {'updated_at': _timestamp(_clock())},
          where: 'id = ?',
          whereArgs: [sessionId],
        );
        await _queueSession(txn, sessionId);
      }
      final updated = await txn.query(
        'workout_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
      );
      return _loadExecution(txn, updated.single);
    });
  }

  Future<Map<String, Object?>> _ensureSession(
    DatabaseExecutor txn,
    CycleEntry entry,
    TrainingPlan plan,
  ) async {
    if (entry.planId != plan.id) {
      throw StateError('The calendar plan does not match.');
    }
    final sessions = await txn.query(
      'workout_sessions',
      where: 'cycle_entry_id = ?',
      whereArgs: [entry.id],
      limit: 1,
    );
    if (sessions.isNotEmpty) {
      if (sessions.single['plan_id'] != plan.id) {
        throw StateError('The session plan does not match.');
      }
      return sessions.single;
    }
    final storedEntries = await txn.query(
      'cycle_entries',
      where: 'id = ?',
      whereArgs: [entry.id],
      limit: 1,
    );
    if (entry.completed ||
        storedEntries.isEmpty ||
        storedEntries.single['completed'] == 1 ||
        storedEntries.single['plan_id'] != plan.id ||
        plan.exercises.isEmpty) {
      throw StateError('This calendar plan cannot be started.');
    }
    final sessionId = const Uuid().v4();
    final now = _timestamp(_clock());
    final values = <String, Object?>{
      'id': sessionId,
      'cycle_entry_id': entry.id,
      'plan_id': plan.id,
      'status': 'in_progress',
      'started_at': now,
      'ended_at': null,
      'updated_at': now,
    };
    await txn.insert('workout_sessions', values);
    for (var index = 0; index < plan.exercises.length; index++) {
      final exercise = plan.exercises[index];
      _validateSettings(exercise.weightKg, exercise.restSeconds);
      await txn.insert('session_movements', {
        'id': const Uuid().v4(),
        'session_id': sessionId,
        'plan_exercise_id': exercise.id,
        'name': exercise.name,
        'body_parts': jsonEncode(exercise.bodyParts),
        'planned_sets': exercise.sets,
        'target_reps': exercise.reps,
        'target_weight_kg': exercise.weightKg,
        'target_rest_seconds': exercise.restSeconds,
        'working_weight_kg': exercise.weightKg,
        'rest_seconds': exercise.restSeconds,
        'position': index,
        'status': 'pending',
        'completed_at': null,
      });
    }
    return values;
  }

  void _validateSettings(double? weight, int? restSeconds) {
    if (weight != null && (!weight.isFinite || weight < 0 || weight > 2000) ||
        restSeconds != null && (restSeconds < 0 || restSeconds > 3600)) {
      throw ArgumentError('Invalid working weight or rest time.');
    }
  }

  Future<WorkoutExecution> startSet({
    required CycleEntry calendarEntry,
    required TrainingPlan plan,
    required String planExerciseId,
  }) async {
    if (calendarEntry.planId != plan.id) {
      throw StateError('This calendar plan cannot be started.');
    }

    final db = await _localDatabase.database;
    return db.transaction((txn) async {
      final session = await _ensureSession(txn, calendarEntry, plan);
      if (session['status'] == 'completed') {
        throw StateError('This session is complete.');
      }
      final sessionId = session['id']! as String;

      final movementRows = await txn.query(
        'session_movements',
        where: 'session_id = ? AND plan_exercise_id = ?',
        whereArgs: [sessionId, planExerciseId],
        limit: 1,
      );
      if (movementRows.isEmpty) {
        throw StateError('The selected movement is not part of this session.');
      }
      final movement = movementRows.single;
      final movementId = movement['id']! as String;
      final activeRows = await txn.query(
        'session_movements',
        columns: ['id', 'status'],
        where: "session_id = ? AND status IN ('active', 'resting')",
        whereArgs: [sessionId],
        limit: 1,
      );
      if (activeRows.isNotEmpty) {
        final active = activeRows.single;
        if (active['id'] != movementId) {
          throw StateError(
            'Finish the current movement before starting another.',
          );
        }
        if (active['status'] == 'active') {
          throw StateError('This set is already running.');
        }
      }
      if (movement['status'] == 'completed') {
        throw StateError('This movement is already complete.');
      }

      final completedSets = await txn.query(
        'movement_sets',
        columns: ['set_number', 'id', 'rest_started_at'],
        where: 'movement_id = ?',
        whereArgs: [movementId],
        orderBy: 'set_number DESC',
        limit: 1,
      );
      final nextSetNumber = completedSets.isEmpty
          ? 1
          : (completedSets.single['set_number']! as int) + 1;
      if (nextSetNumber > (movement['planned_sets']! as int)) {
        throw StateError('All planned sets for this movement are complete.');
      }

      final now = _timestamp(_clock());
      if (movement['status'] == 'resting' && completedSets.isEmpty) {
        throw StateError('The resting set could not be found.');
      }
      if (movement['status'] == 'resting' && completedSets.isNotEmpty) {
        final restStarted = completedSets.single['rest_started_at'] as String?;
        if (restStarted == null ||
            DateTime.parse(now).isBefore(DateTime.parse(restStarted))) {
          throw StateError('Invalid rest interval.');
        }
        await txn.update(
          'movement_sets',
          {'rest_ended_at': now},
          where: 'id = ?',
          whereArgs: [completedSets.single['id']],
        );
      }
      await txn.insert('movement_sets', {
        'id': const Uuid().v4(),
        'movement_id': movementId,
        'set_number': nextSetNumber,
        'started_at': now,
        'ended_at': null,
        'rest_started_at': null,
        'rest_ended_at': null,
      });
      await txn.update(
        'session_movements',
        {'status': 'active'},
        where: 'id = ?',
        whereArgs: [movementId],
      );
      await txn.update(
        'workout_sessions',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [sessionId],
      );
      await _queueSession(txn, sessionId);
      final rows = await txn.query(
        'workout_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
        limit: 1,
      );
      return _loadExecution(txn, rows.single);
    });
  }

  Future<ExecutionTransition> finishCurrentSet(
    String cycleEntryId, {
    double? weightKg,
    int? actualReps,
    int? rir,
    bool isWarmup = false,
    DateTime? finishedAt,
  }) async {
    if (weightKg != null &&
            (!weightKg.isFinite || weightKg < 0 || weightKg > 2000) ||
        actualReps != null && (actualReps < 0 || actualReps > 1000) ||
        rir != null && (rir < 0 || rir > 10)) {
      throw ArgumentError('Invalid set measurements.');
    }
    final db = await _localDatabase.database;
    return db.transaction((txn) async {
      final sessions = await txn.query(
        'workout_sessions',
        where: 'cycle_entry_id = ?',
        whereArgs: [cycleEntryId],
        limit: 1,
      );
      if (sessions.isEmpty || sessions.single['status'] != 'in_progress') {
        throw StateError('There is no active training session.');
      }
      final session = sessions.single;
      final sessionId = session['id']! as String;
      final activeMovements = await txn.query(
        'session_movements',
        where: "session_id = ? AND status = 'active'",
        whereArgs: [sessionId],
        limit: 1,
      );
      if (activeMovements.isEmpty) {
        throw StateError('There is no running set to finish.');
      }

      final movement = activeMovements.single;
      final movementId = movement['id']! as String;
      final activeSets = await txn.query(
        'movement_sets',
        where: 'movement_id = ? AND ended_at IS NULL',
        whereArgs: [movementId],
        orderBy: 'set_number DESC',
        limit: 1,
      );
      if (activeSets.isEmpty) {
        throw StateError('The running set could not be found.');
      }

      final activeSet = activeSets.single;
      final ended = finishedAt ?? _clock();
      if (ended.isBefore(DateTime.parse(activeSet['started_at']! as String))) {
        throw ArgumentError('A set cannot end before it starts.');
      }
      final now = _timestamp(ended);
      final setNumber = activeSet['set_number']! as int;
      final movementCompleted = setNumber >= (movement['planned_sets']! as int);
      await txn.update(
        'movement_sets',
        {
          'ended_at': now,
          if (!movementCompleted) 'rest_started_at': now,
          'weight_kg': weightKg,
          'actual_reps': actualReps,
          'rir': rir,
          'is_warmup': isWarmup ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [activeSet['id']],
      );
      await txn.update(
        'session_movements',
        {
          'status': movementCompleted ? 'completed' : 'resting',
          if (weightKg != null) 'working_weight_kg': weightKg,
          if (movementCompleted) 'completed_at': now,
        },
        where: 'id = ?',
        whereArgs: [movementId],
      );

      final remainingMovements = await txn.rawQuery(
        '''
        SELECT COUNT(*) AS remaining
        FROM session_movements
        WHERE session_id = ? AND status != 'completed'
      ''',
        [sessionId],
      );
      final planCompleted =
          movementCompleted &&
          (remainingMovements.single['remaining']! as int) == 0;
      if (planCompleted) {
        await txn.update(
          'workout_sessions',
          {'status': 'completed', 'ended_at': now, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [sessionId],
        );
        await txn.update(
          'cycle_entries',
          {'completed': 1},
          where: 'id = ?',
          whereArgs: [cycleEntryId],
        );
        final cycleRows = await txn.query(
          'cycle_entries',
          columns: ['cycle_id'],
          where: 'id = ?',
          whereArgs: [cycleEntryId],
          limit: 1,
        );
        await _queueCycle(txn, cycleRows.single['cycle_id']! as String);
      } else {
        await txn.update(
          'workout_sessions',
          {'updated_at': now},
          where: 'id = ?',
          whereArgs: [sessionId],
        );
      }
      await _queueSession(txn, sessionId);
      final updatedSessions = await txn.query(
        'workout_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
        limit: 1,
      );
      final execution = await _loadExecution(txn, updatedSessions.single);
      return ExecutionTransition(
        execution: execution,
        movementCompleted: movementCompleted,
        planCompleted: planCompleted,
        movementId: movement['plan_exercise_id']! as String,
      );
    });
  }

  Future<WorkoutExecution> _loadExecution(
    DatabaseExecutor executor,
    Map<String, Object?> session,
  ) async {
    final sessionId = session['id']! as String;
    final movementRows = await executor.query(
      'session_movements',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'position',
    );
    final movements = <ExecutedMovement>[];
    for (final movement in movementRows) {
      final setRows = await executor.query(
        'movement_sets',
        where: 'movement_id = ?',
        whereArgs: [movement['id']],
        orderBy: 'set_number',
      );
      movements.add(
        ExecutedMovement.fromJson({
          ...movement,
          'body_parts': jsonDecode(movement['body_parts']! as String),
          'plan_exercise_id': movement['plan_exercise_id'],
          'planned_sets': movement['planned_sets'],
          'target_reps': movement['target_reps'],
          'completed_at': movement['completed_at'],
          'sets': setRows
              .map((set) => {...set, 'set_number': set['set_number']})
              .toList(),
        }),
      );
    }
    return WorkoutExecution.fromJson({
      ...session,
      'cycle_entry_id': session['cycle_entry_id'],
      'plan_id': session['plan_id'],
      'started_at': session['started_at'],
      'ended_at': session['ended_at'],
      'movements': movements.map((movement) => movement.toJson()).toList(),
    });
  }

  Future<void> _queueSession(DatabaseExecutor txn, String sessionId) async {
    final rows = await txn.query(
      'workout_sessions',
      where: 'id = ?',
      whereArgs: [sessionId],
      limit: 1,
    );
    final execution = await _loadExecution(txn, rows.single);
    await txn.delete(
      'sync_queue',
      where: 'entity_id = ? AND operation = ?',
      whereArgs: [sessionId, 'upsert_session'],
    );
    await txn.insert('sync_queue', {
      'entity_id': sessionId,
      'operation': 'upsert_session',
      'payload': jsonEncode(execution.toJson()),
      'created_at': _timestamp(_clock()),
    });
  }

  Future<void> _queueCycle(DatabaseExecutor txn, String cycleId) async {
    final cycles = await txn.query(
      'training_cycles',
      where: 'id = ?',
      whereArgs: [cycleId],
      limit: 1,
    );
    final cycle = cycles.single;
    final entries = await txn.rawQuery(
      '''
      SELECT id, plan_id, scheduled_date, completed, reminder_time,
        reminder_message, position
      FROM cycle_entries WHERE cycle_id = ? ORDER BY position
    ''',
      [cycleId],
    );
    final payload = {
      'id': cycleId,
      'name': cycle['name'],
      'starts_on': cycle['starts_on'],
      'ends_on': cycle['ends_on'],
      'entries': entries
          .map(
            (entry) => {
              ...entry,
              'scheduled_date': entry['scheduled_date'],
              'completed': entry['completed'] == 1,
            },
          )
          .toList(),
    };
    await txn.delete(
      'sync_queue',
      where: 'entity_id = ? AND operation = ?',
      whereArgs: [cycleId, 'upsert_cycle'],
    );
    await txn.insert('sync_queue', {
      'entity_id': cycleId,
      'operation': 'upsert_cycle',
      'payload': jsonEncode(payload),
      'created_at': _timestamp(_clock()),
    });
  }

  String _timestamp(DateTime dateTime) => dateTime.toUtc().toIso8601String();
}
