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
      final labels = await txn.rawQuery('''
        SELECT body_parts FROM plan_exercises
        UNION SELECT body_parts FROM session_movements
      ''');
      final rows = await txn.rawQuery(
        '''
        SELECT m.session_id, m.body_parts, m.target_reps,
          COUNT(*) AS completed_sets
        FROM movement_sets s
        JOIN session_movements m ON m.id = s.movement_id
        WHERE s.ended_at IS NOT NULL
          AND julianday(s.ended_at) >= julianday(?)
          AND julianday(s.ended_at) < julianday(?)
        GROUP BY m.id, m.session_id, m.body_parts, m.target_reps
      ''',
        [
          range.start.toUtc().toIso8601String(),
          range.endExclusive.toUtc().toIso8601String(),
        ],
      );

      final total = _MetricsAccumulator();
      final muscles = <String, _MetricsAccumulator>{};
      for (final row in labels) {
        for (final muscle in _bodyParts(row['body_parts']! as String)) {
          muscles.putIfAbsent(muscle, _MetricsAccumulator.new);
        }
      }
      for (final row in rows) {
        final sets = row['completed_sets']! as int;
        final reps = sets * (row['target_reps']! as int);
        final sessionId = row['session_id']! as String;
        total.add(sets, reps, sessionId);
        for (final muscle in _bodyParts(row['body_parts']! as String)) {
          muscles
              .putIfAbsent(muscle, _MetricsAccumulator.new)
              .add(sets, reps, sessionId);
        }
      }
      final names = muscles.keys.toList()..sort();
      return TrainingAnalytics(
        total: total.metrics,
        byMuscle: {for (final name in names) name: muscles[name]!.metrics},
      );
    });
  }

  Set<String> _bodyParts(String encoded) => (jsonDecode(encoded) as List)
      .cast<String>()
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toSet();
}

class _MetricsAccumulator {
  int sets = 0;
  int reps = 0;
  final sessionIds = <String>{};

  void add(int completedSets, int targetReps, String sessionId) {
    sets += completedSets;
    reps += targetReps;
    sessionIds.add(sessionId);
  }

  TrainingMetrics get metrics => TrainingMetrics(
    completedSets: sets,
    targetReps: reps,
    sessions: sessionIds.length,
  );
}
