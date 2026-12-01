import 'dart:convert';

import '../domain/training_analytics.dart';
import 'local_database.dart';

class TrainingAnalyticsRepository {
  TrainingAnalyticsRepository({LocalDatabase? localDatabase})
    : _localDatabase = localDatabase ?? LocalDatabase.instance;

  final LocalDatabase _localDatabase;

  Future<TrainingAnalytics> getSummary(TrainingDateRange range) async {
    final db = await _localDatabase.database;
    return db.transaction((txn) async {
      final planRows = await txn.query(
        'training_plans',
        columns: ['id', 'name'],
        orderBy: 'name COLLATE NOCASE',
      );
      final labels = await txn.rawQuery('''
        SELECT plan_id, body_parts FROM plan_exercises
        UNION SELECT w.plan_id, m.body_parts FROM session_movements m
        JOIN workout_sessions w ON w.id = m.session_id
      ''');
      final rows = await txn.rawQuery(
        '''
        SELECT m.session_id, w.plan_id, m.body_parts, m.target_reps,
          COUNT(*) AS completed_sets,
          SUM(CASE WHEN s.weight_kg IS NOT NULL AND s.actual_reps IS NOT NULL THEN 1 ELSE 0 END) AS measured_sets,
          SUM(CASE WHEN s.weight_kg IS NOT NULL AND s.actual_reps IS NOT NULL THEN s.weight_kg * s.actual_reps ELSE 0 END) AS volume
        FROM movement_sets s
        JOIN session_movements m ON m.id = s.movement_id
        JOIN workout_sessions w ON w.id = m.session_id
        WHERE s.ended_at IS NOT NULL
          AND julianday(s.ended_at) >= julianday(?)
          AND julianday(s.ended_at) < julianday(?)
        GROUP BY m.id, m.session_id, w.plan_id, m.body_parts, m.target_reps
      ''',
        [
          range.start.toUtc().toIso8601String(),
          range.endExclusive.toUtc().toIso8601String(),
        ],
      );

      final total = _MetricsAccumulator();
      final muscles = <String, _MetricsAccumulator>{};
      final planTotals = {
        for (final row in planRows) row['id']! as String: _MetricsAccumulator(),
      };
      final planMuscles = {
        for (final row in planRows)
          row['id']! as String: <String, _MetricsAccumulator>{},
      };
      final schedules = await txn.rawQuery(
        '''
        SELECT plan_id, COUNT(*) AS scheduled, SUM(completed) AS completed
        FROM cycle_entries WHERE scheduled_date >= ? AND scheduled_date < ? GROUP BY plan_id
      ''',
        [_date(range.start), _date(range.endExclusive)],
      );
      final scheduleByPlan = {for (final row in schedules) row['plan_id']: row};
      for (final row in labels) {
        for (final muscle in _bodyParts(row['body_parts']! as String)) {
          muscles.putIfAbsent(muscle, _MetricsAccumulator.new);
          planMuscles[row['plan_id']]?.putIfAbsent(
            muscle,
            _MetricsAccumulator.new,
          );
        }
      }
      for (final row in rows) {
        final sets = row['completed_sets']! as int;
        final reps = sets * (row['target_reps']! as int);
        final sessionId = row['session_id']! as String;
        final measured = row['measured_sets']! as int;
        final volume = (row['volume']! as num).toDouble();
        total.add(sets, reps, sessionId, measured, volume);
        planTotals[row['plan_id']]?.add(
          sets,
          reps,
          sessionId,
          measured,
          volume,
        );
        for (final muscle in _bodyParts(row['body_parts']! as String)) {
          muscles
              .putIfAbsent(muscle, _MetricsAccumulator.new)
              .add(sets, reps, sessionId, measured, volume);
          planMuscles[row['plan_id']]
              ?.putIfAbsent(muscle, _MetricsAccumulator.new)
              .add(sets, reps, sessionId, measured, volume);
        }
      }
      final names = muscles.keys.toList()..sort();
      return TrainingAnalytics(
        total: total.metrics,
        byMuscle: {for (final name in names) name: muscles[name]!.metrics},
        byPlan: {
          for (final row in planRows)
            row['id']! as String: TrainingPlanAnalytics(
              id: row['id']! as String,
              name: row['name']! as String,
              total: planTotals[row['id']]!.metrics,
              byMuscle: {
                for (final entry in planMuscles[row['id']]!.entries)
                  entry.key: entry.value.metrics,
              },
              scheduled: scheduleByPlan[row['id']]?['scheduled'] as int? ?? 0,
              completedScheduled:
                  scheduleByPlan[row['id']]?['completed'] as int? ?? 0,
            ),
        },
      );
    });
  }

  String _date(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Set<String> _bodyParts(String encoded) => (jsonDecode(encoded) as List)
      .cast<String>()
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toSet();
}

class _MetricsAccumulator {
  int sets = 0;
  int reps = 0;
  int measuredSets = 0;
  double volume = 0;
  final sessionIds = <String>{};

  void add(
    int completedSets,
    int targetReps,
    String sessionId,
    int measured,
    double actualVolume,
  ) {
    sets += completedSets;
    reps += targetReps;
    sessionIds.add(sessionId);
    measuredSets += measured;
    volume += actualVolume;
  }

  TrainingMetrics get metrics => TrainingMetrics(
    completedSets: sets,
    targetReps: reps,
    sessions: sessionIds.length,
    measuredSets: measuredSets,
    volume: volume,
  );
}
