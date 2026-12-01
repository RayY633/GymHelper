import 'dart:convert';
import 'dart:math' as math;

import '../domain/training_analytics.dart';
import '../domain/training_load.dart';
import 'local_database.dart';

class TrainingLoadRepository {
  TrainingLoadRepository({LocalDatabase? localDatabase})
    : _localDatabase = localDatabase ?? LocalDatabase.instance;
  final LocalDatabase _localDatabase;

  Future<TrainingLoadReport> getReport(
    TrainingDateRange range, {
    String? muscle,
    String? planId,
  }) async {
    final db = await _localDatabase.database;
    return db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT s.ended_at, s.weight_kg, s.actual_reps, s.rir, s.is_warmup, m.body_parts
        FROM movement_sets s JOIN session_movements m ON m.id = s.movement_id
        JOIN workout_sessions w ON w.id = m.session_id
        WHERE s.ended_at IS NOT NULL
          AND julianday(s.ended_at) >= julianday(?)
          AND julianday(s.ended_at) < julianday(?)
          AND (? IS NULL OR w.plan_id = ?)
        ORDER BY julianday(s.ended_at)
      ''',
        [
          DateTime(
            range.start.year,
            range.start.month,
            range.start.day -
                math.max(
                  6,
                  calendarDayIndex(range.end) - calendarDayIndex(range.start),
                ),
          ).toUtc().toIso8601String(),
          range.endExclusive.toUtc().toIso8601String(),
          planId,
          planId,
        ],
      );
      final limits = await txn.query(
        'training_load_limits',
        where: 'scope = ?',
        whereArgs: [_scope(muscle)],
      );
      final days = <int, _DayAccumulator>{};
      for (final row in rows) {
        final parts = (jsonDecode(row['body_parts']! as String) as List)
            .cast<String>()
            .map((part) => part.trim())
            .toSet();
        if (muscle != null && !parts.contains(muscle)) continue;
        final ended = DateTime.parse(row['ended_at']! as String).toLocal();
        final date = DateTime(ended.year, ended.month, ended.day);
        final day = days.putIfAbsent(
          calendarDayIndex(date),
          () => _DayAccumulator(date),
        );
        day.add(row);
      }
      final keys = days.keys.toList()..sort();
      return TrainingLoadReport(
        range: range,
        days: [
          for (final key in keys)
            if (key >= calendarDayIndex(range.start)) days[key]!.result,
        ],
        lookbackDays: [
          for (final key in keys)
            if (key < calendarDayIndex(range.start)) days[key]!.result,
        ],
        weeklySetLimit: planId != null || limits.isEmpty
            ? null
            : limits.single['weekly_sets']! as int,
      );
    });
  }

  Future<void> saveWeeklySetLimit(String? muscle, int? limit) async {
    if (limit != null && (limit < 1 || limit > 100)) {
      throw ArgumentError('Invalid weekly set limit.');
    }
    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      await txn.delete(
        'training_load_limits',
        where: 'scope = ?',
        whereArgs: [_scope(muscle)],
      );
      if (limit != null) {
        await txn.insert('training_load_limits', {
          'scope': _scope(muscle),
          'weekly_sets': limit,
        });
      }
    });
  }

  String _scope(String? muscle) => jsonEncode(muscle);
}

class _DayAccumulator {
  _DayAccumulator(this.date);
  final DateTime date;
  int sets = 0, measured = 0, hard = 0, other = 0, unknown = 0;
  double hardVolume = 0, otherVolume = 0, unknownVolume = 0;

  void add(Map<String, Object?> row) {
    sets++;
    final weight = (row['weight_kg'] as num?)?.toDouble();
    final reps = row['actual_reps'] as int?;
    final rir = row['rir'] as int?;
    final warmup = row['is_warmup'] == 1;
    final volume = weight != null && reps != null ? weight * reps : 0.0;
    if (weight != null && reps != null) measured++;
    if (warmup || reps == 0 || rir != null && rir > 3 && reps != null) {
      other++;
      otherVolume += volume;
    } else if (rir != null && rir <= 3 && reps != null && reps > 0) {
      hard++;
      hardVolume += volume;
    } else {
      unknown++;
      unknownVolume += volume;
    }
  }

  TrainingLoadDay get result => TrainingLoadDay(
    date: date,
    sets: sets,
    measuredSets: measured,
    hardSets: hard,
    otherSets: other,
    unknownSets: unknown,
    hardVolume: hardVolume,
    otherVolume: otherVolume,
    unknownVolume: unknownVolume,
  );
}
