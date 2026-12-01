import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/local_database.dart';
import 'package:gymhelper/data/training_load_repository.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late LocalDatabase local;
  late Database db;
  late TrainingLoadRepository repository;
  final range = TrainingDateRange.lastSevenDays(DateTime(2026, 11, 30));
  var sequence = 0;

  setUp(() async {
    sequence = 0;
    local = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await local.database;
    repository = TrainingLoadRepository(localDatabase: local);
    await db.insert('training_plans', {
      'id': 'p',
      'name': 'Plan',
      'updated_at': '2026-11-01',
    });
    await db.insert('training_cycles', {
      'id': 'c',
      'name': 'Cycle',
      'starts_on': '2026-11-01',
      'ends_on': '2026-12-31',
      'updated_at': '2026-11-01',
    });
    await db.insert('cycle_entries', {
      'id': 'e',
      'cycle_id': 'c',
      'plan_id': 'p',
      'scheduled_date': '2026-11-30',
      'position': 0,
    });
    await db.insert('workout_sessions', {
      'id': 's',
      'cycle_entry_id': 'e',
      'plan_id': 'p',
      'status': 'in_progress',
      'started_at': '2026-11-01',
      'updated_at': '2026-11-01',
    });
    await db.insert('session_movements', {
      'id': 'm',
      'session_id': 's',
      'plan_exercise_id': 'x',
      'name': 'Press',
      'body_parts': jsonEncode(['chest', 'chest', 'triceps']),
      'planned_sets': 20,
      'target_reps': 10,
      'position': 0,
      'status': 'active',
    });
  });
  tearDown(() => local.close());

  Future<void> add({
    double? weight,
    int? reps,
    int? rir,
    bool warmup = false,
    DateTime? date,
    bool finished = true,
  }) async {
    sequence++;
    final ended = date ?? DateTime(2026, 11, 30, 12);
    await db.insert('movement_sets', {
      'id': 'set-$sequence',
      'movement_id': 'm',
      'set_number': sequence,
      'started_at': ended
          .subtract(const Duration(seconds: 30))
          .toUtc()
          .toIso8601String(),
      'ended_at': finished ? ended.toUtc().toIso8601String() : null,
      'weight_kg': weight,
      'actual_reps': reps,
      'rir': rir,
      'is_warmup': warmup ? 1 : 0,
    });
  }

  test(
    'volume and high-effort sets use actual measurements and preserve unknowns',
    () async {
      await add(weight: 50, reps: 8, rir: 2);
      await add(weight: 60, reps: 6, rir: 0);
      await add(weight: 20, reps: 10, rir: 1, warmup: true);
      await add(weight: 30, reps: 12, rir: 5);
      await add(weight: 40, reps: 10);
      await add();
      await add(weight: 0, reps: 12, rir: 3);
      await add(weight: 50, reps: 0, rir: 0);
      await add(weight: 70, reps: 5, rir: 2, finished: false);
      final report = await repository.getReport(range);
      expect(report.sets, 8);
      expect(report.measuredSets, 7);
      expect(report.volume, 1720);
      expect(report.hardSets, 3);
      expect(report.unknownSets, 2);
      expect(report.days.single.hardVolume, 760);
      expect(report.days.single.otherVolume, 560);
      expect(report.days.single.unknownVolume, 400);
      final chest = await repository.getReport(range, muscle: 'chest');
      expect(chest.sets, 8);
      expect((await repository.getReport(range, muscle: 'legs')).sets, 0);
    },
  );

  test(
    'custom limits compare rolling seven-day sets, not the whole date range',
    () async {
      for (final date in [
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 24),
        DateTime(2026, 11, 30),
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 1),
      ]) {
        await add(reps: 8, rir: 2, date: date);
      }
      final custom = TrainingDateRange(
        start: DateTime(2026, 11, 23),
        end: DateTime(2026, 12, 1),
      );
      await repository.saveWeeklySetLimit(null, 2);
      final report = await repository.getReport(custom);
      expect(report.hardSets, 6);
      expect(report.peakSevenDayHardSets, 3);
      expect(report.limitExceeded, isTrue);
      expect(
        (await repository.getReport(custom, muscle: 'chest')).weeklySetLimit,
        isNull,
      );
      await repository.saveWeeklySetLimit('chest', 4);
      expect(
        (await repository.getReport(custom, muscle: 'chest')).limitExceeded,
        isFalse,
      );
      await repository.saveWeeklySetLimit(null, null);
      expect((await repository.getReport(custom)).weeklySetLimit, isNull);
      await expectLater(
        repository.saveWeeklySetLimit(null, 0),
        throwsArgumentError,
      );
    },
  );

  test(
    'local inclusive dates exclude unfinished sets and the next midnight',
    () async {
      await add(
        weight: 50,
        reps: 8,
        rir: 2,
        date: range.start.subtract(const Duration(milliseconds: 1)),
      );
      await add(weight: 50, reps: 8, rir: 2, date: range.start);
      await add(
        weight: 50,
        reps: 8,
        rir: 2,
        date: range.endExclusive.subtract(const Duration(milliseconds: 1)),
      );
      await add(weight: 50, reps: 8, rir: 2, date: range.endExclusive);
      expect((await repository.getReport(range)).sets, 2);
    },
  );

  test('custom period retrieves more than six lookback days', () async {
    await add(reps: 8, rir: 2, date: DateTime(2026, 11, 18));
    await add(reps: 8, rir: 2, date: DateTime(2026, 11, 16));
    final report = await repository.getReport(
      TrainingDateRange(
        start: DateTime(2026, 11, 30),
        end: DateTime(2026, 12, 13),
      ),
    );
    expect(report.sets, 0);
    expect(report.lookbackDays.length, 1);
    expect(report.rollingPeriod.first.hardSets, 1);
    expect(report.rollingPeriod[2].hardSets, 0);
    expect(report.peakSevenDayHardSets, 0);
  });

  test(
    'weekly curve uses six-day lookback without adding it to selected totals',
    () async {
      await add(reps: 8, rir: 2, date: DateTime(2026, 11, 23));
      await add(reps: 8, rir: 2, date: DateTime(2026, 11, 24));
      await add(reps: 8, date: DateTime(2026, 11, 25));
      await add(reps: 8, rir: 2, date: DateTime(2026, 11, 30));
      final short = TrainingDateRange(
        start: DateTime(2026, 11, 30),
        end: DateTime(2026, 12, 1),
      );
      final report = await repository.getReport(short);
      expect(report.sets, 1);
      expect(report.hardSets, 1);
      expect(report.lookbackDays.length, 2);
      expect(report.rollingWeeks.map((point) => point.hardSets), [2, 1]);
      expect(report.rollingWeeks.map((point) => point.unknownSets), [1, 1]);
      expect(report.hasIncompleteWeeks, isTrue);
    },
  );
}
