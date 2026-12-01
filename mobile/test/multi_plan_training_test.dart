import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/local_database.dart';
import 'package:gymhelper/data/training_cycle_repository.dart';
import 'package:gymhelper/data/training_execution_repository.dart';
import 'package:gymhelper/data/training_plan_repository.dart';
import 'package:gymhelper/data/training_analytics_repository.dart';
import 'package:gymhelper/data/training_load_repository.dart';
import 'package:gymhelper/data/data_transfer_repository.dart';
import 'package:gymhelper/data/training_csv.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:gymhelper/domain/training_schedule.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gymhelper/data/workout_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  sqfliteFfiInit();
  late LocalDatabase local;
  late Database db;
  late TrainingCycleRepository cycles;
  final a = TrainingPlan(
    id: 'a',
    name: 'Push',
    exercises: [
      TrainingPlanExercise(
        id: 'press',
        name: 'Press',
        bodyParts: ['chest', 'triceps'],
        sets: 1,
        reps: 8,
      ),
    ],
  );
  final b = TrainingPlan(
    id: 'b',
    name: 'Accessory',
    exercises: [
      TrainingPlanExercise(
        id: 'fly',
        name: 'Fly',
        bodyParts: ['chest'],
        sets: 1,
        reps: 12,
      ),
    ],
  );
  setUp(() async {
    local = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await local.database;
    await TrainingPlanRepository(localDatabase: local).save(a);
    await TrainingPlanRepository(localDatabase: local).save(b);
    await db.insert('training_cycles', {
      'id': 'c',
      'name': 'Week',
      'starts_on': '2026-12-01',
      'ends_on': '2026-12-07',
      'updated_at': '2026-12-01T00:00:00Z',
    });
    cycles = TrainingCycleRepository(localDatabase: local);
  });
  tearDown(() async => local.close());
  Future<TrainingScheduleResult> schedule(String plan, List<DateTime> dates) =>
      cycles.addScheduledDates(
        TrainingScheduleRequest(cycleId: 'c', planId: plan, dates: dates),
      );
  test(
    'concurrent batches use the latest cycle and cannot overwrite another plan',
    () async {
      final requests = await Future.wait([
        schedule('a', [DateTime(2026, 12, 1)]),
        schedule('b', [DateTime(2026, 12, 1)]),
      ]);
      expect(requests.map((r) => r.added), [1, 1]);
      expect(
        (await cycles.getForDate(DateTime(2026, 12, 1)))
            .map((e) => e.planId)
            .toSet(),
        {'a', 'b'},
      );
      final pending = await db.query(
        'sync_queue',
        where: 'operation = ?',
        whereArgs: ['upsert_cycle'],
      );
      expect(
        (jsonDecode(pending.single['payload']! as String)['entries'] as List)
            .length,
        2,
      );
    },
  );
  test(
    '500-entry capacity is enforced atomically including other plans',
    () async {
      await db.update('training_cycles', {'ends_on': '2028-12-31'});
      final dates = recurringTrainingDates(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 500),
        1,
      );
      expect((await schedule('a', dates)).added, 500);
      final queue = await db.query('sync_queue');
      await expectLater(
        schedule('b', [DateTime(2026, 12, 1)]),
        throwsArgumentError,
      );
      expect((await db.query('cycle_entries')).length, 500);
      expect(await db.query('sync_queue'), queue);
    },
  );
  Future<void> complete(
    CycleEntry entry,
    TrainingPlan plan,
    DateTime date, {
    double? weight,
    int? reps,
  }) async {
    var now = date;
    final execution = TrainingExecutionRepository(
      localDatabase: local,
      clock: () => now,
    );
    await execution.startSet(
      calendarEntry: entry,
      plan: plan,
      planExerciseId: plan.exercises.single.id,
    );
    now = now.add(const Duration(seconds: 30));
    await execution.finishCurrentSet(
      entry.id,
      weightKg: weight,
      actualReps: reps,
      rir: reps == null ? null : 2,
    );
  }

  test('manual and interval dates merge atomically, allow different plans on one day and skip duplicates', () async {
    expect(
      (await schedule('a', [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 3),
      ])).added,
      2,
    );
    await schedule(
      'b',
      recurringTrainingDates(DateTime(2026, 12, 1), DateTime(2026, 12, 7), 2),
    );
    final original = await cycles.getForDate(DateTime(2026, 12, 1));
    expect(original.map((e) => e.planId).toSet(), {'a', 'b'});
    await complete(
      original.firstWhere((entry) => entry.planId == 'a'),
      a,
      DateTime(2026, 12, 1, 10),
      weight: 50,
      reps: 8,
    );
    final before = await db.query('workout_sessions');
    final repeated = await schedule('a', [
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 3),
      DateTime(2026, 12, 5),
    ]);
    expect(repeated.added, 1);
    expect(repeated.skipped, 2);
    final after = await cycles.getForDate(DateTime(2026, 12, 1));
    expect(
      after.firstWhere((entry) => entry.planId == 'a').id,
      original.firstWhere((entry) => entry.planId == 'a').id,
    );
    expect(after.firstWhere((entry) => entry.planId == 'a').completed, isTrue);
    expect(await db.query('workout_sessions'), before);
    final all = (await cycles.getAll()).single.entries;
    expect(all.length, 7);
    expect(all.map((entry) => entry.position), List.generate(7, (i) => i));
    final pending = await db.query(
      'sync_queue',
      where: 'operation = ?',
      whereArgs: ['upsert_cycle'],
    );
    expect(pending.length, 1);
    final payload = jsonDecode(
      pending.single['payload']! as String,
    ) as Map<String, dynamic>;
    expect((payload['entries'] as List).length, 7);
    final csv = await DataTransferRepository(localDatabase: local).exportCsv();
    expect(TrainingCsv.decode(csv).tables['cycle_entries']!.length, 7);
  });
  test(
    'out-of-range batches and missing plans leave no partial schedule or queue',
    () async {
      final before = await db.query('sync_queue');
      await expectLater(
        schedule('a', [DateTime(2026, 12, 1), DateTime(2026, 12, 8)]),
        throwsArgumentError,
      );
      await expectLater(
        schedule('missing', [DateTime(2026, 12, 1)]),
        throwsArgumentError,
      );
      expect(await db.query('cycle_entries'), isEmpty);
      expect(await db.query('sync_queue'), before);
    },
  );
  test('same-day plans aggregate exactly once and filters preserve unknown measurements', () async {
    await schedule('a', [DateTime(2026, 12, 1), DateTime(2026, 12, 3)]);
    await schedule(
      'b',
      recurringTrainingDates(DateTime(2026, 12, 1), DateTime(2026, 12, 7), 2),
    );
    final first = await cycles.getForDate(DateTime(2026, 12, 1));
    await complete(
      first.firstWhere((e) => e.planId == 'a'),
      a,
      DateTime(2026, 12, 1, 10),
      weight: 50,
      reps: 8,
    );
    await complete(
      first.firstWhere((e) => e.planId == 'b'),
      b,
      DateTime(2026, 12, 1, 12),
      weight: 20,
      reps: 12,
    );
    final third = (await cycles.getForDate(DateTime(2026, 12, 3)))
        .firstWhere((e) => e.planId == 'a');
    await complete(third, a, DateTime(2026, 12, 3, 10));
    final range = TrainingDateRange(
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 7),
    );
    final report = await TrainingAnalyticsRepository(localDatabase: local)
        .getSummary(range);
    expect(report.total.completedSets, 3);
    expect(report.total.sessions, 3);
    expect(report.total.measuredSets, 2);
    expect(report.total.volume, 640);
    expect(report.byMuscle['chest']!.completedSets, 3);
    expect(report.byMuscle['chest']!.sessions, 3);
    expect(report.byPlan['a']!.total.volume, 400);
    expect(report.byPlan['a']!.total.completedSets, 2);
    expect(report.byPlan['a']!.scheduled, 2);
    expect(report.byPlan['a']!.completedScheduled, 2);
    expect(report.byPlan['b']!.scheduled, 4);
    expect(report.byPlan['b']!.completedScheduled, 1);
    final load = TrainingLoadRepository(localDatabase: local);
    await load.saveWeeklySetLimit(null, 1);
    final all = await load.getReport(range);
    expect(all.sets, 3);
    expect(all.volume, 640);
    expect(all.hardSets, 2);
    expect(all.limitExceeded, isTrue);
    expect(all.days.first.sets, 2);
    expect(all.days.first.volume, 640);
    final scoped = await load.getReport(range, planId: 'a', muscle: 'chest');
    expect(scoped.sets, 2);
    expect(scoped.volume, 400);
    expect(scoped.unknownSets, 1);
    expect(scoped.weeklySetLimit, isNull);
    final other = await load.getReport(range, planId: 'b', muscle: 'triceps');
    expect(other.sets, 0);
  });
  test(
    'schedule dates and actual set completion dates remain distinct',
    () async {
      await schedule('a', [DateTime(2026, 12, 1)]);
      final entry = (await cycles.getForDate(DateTime(2026, 12, 1))).single;
      await complete(entry, a, DateTime(2026, 12, 8, 10), weight: 50, reps: 8);
      final report = await TrainingAnalyticsRepository(localDatabase: local)
          .getSummary(
            TrainingDateRange(
              start: DateTime(2026, 12, 1),
              end: DateTime(2026, 12, 7),
            ),
          );
      expect(report.byPlan['a']!.scheduled, 1);
      expect(report.byPlan['a']!.completedScheduled, 1);
      expect(report.total.completedSets, 0);
      expect(report.byPlan['a']!.total.volume, 0);
    },
  );
  test('multi-plan completion uploads parent plans and cycle before older sessions', () async {
    await schedule('a', [DateTime(2026, 12, 1)]);
    await schedule('b', [DateTime(2026, 12, 1)]);
    final entries = await cycles.getForDate(DateTime(2026, 12, 1));
    await complete(
      entries.firstWhere((e) => e.planId == 'a'),
      a,
      DateTime(2026, 12, 1, 10),
      weight: 50,
      reps: 8,
    );
    await complete(
      entries.firstWhere((e) => e.planId == 'b'),
      b,
      DateTime(2026, 12, 1, 12),
      weight: 20,
      reps: 12,
    );
    final paths = <String>[];
    final serverPlans = <String>{}, serverEntries = <String>{};
    final repository = WorkoutRepository(
      baseUrl: 'https://example.test',
      localDatabase: local,
      client: MockClient((request) async {
        paths.add(request.url.path);
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        if (request.url.path.endsWith('/plans')) {
          serverPlans.add(payload['id'] as String);
        }
        if (request.url.path.endsWith('/cycles')) {
          for (final entry in payload['entries'] as List) {
            expect(serverPlans.contains(entry['plan_id']), isTrue);
            serverEntries.add(entry['id'] as String);
          }
        }
        if (request.url.path.endsWith('/workout-sessions')) {
          expect(serverEntries.contains(payload['cycle_entry_id']), isTrue);
        }
        return http.Response('{}', 200);
      }),
    );
    addTearDown(repository.close);
    expect(await repository.syncPending(), 5);
    expect(paths, [
      '/api/v1/plans',
      '/api/v1/plans',
      '/api/v1/cycles',
      '/api/v1/workout-sessions',
      '/api/v1/workout-sessions',
    ]);
    expect(await db.query('sync_queue'), isEmpty);
  });
  test('a schedule updated during upload remains queued until its new payload is acknowledged', () async {
    await schedule('a', [DateTime(2026, 12, 1)]);
    var edited = false;
    final uploadedNames = <String>[];
    final repository = WorkoutRepository(
      baseUrl: 'https://example.test',
      localDatabase: local,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/cycles')) {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          uploadedNames.add(payload['name'] as String);
          if (!edited) {
            edited = true;
            final updated = {...payload, 'name': 'Updated Week'};
            await db.update('training_cycles', {'name': 'Updated Week'});
            await db.update(
              'sync_queue',
              {'payload': jsonEncode(updated)},
              where: 'operation = ?',
              whereArgs: ['upsert_cycle'],
            );
          }
        }
        return http.Response('{}', 200);
      }),
    );
    addTearDown(repository.close);
    expect(await repository.syncPending(), 3);
    expect((await db.query('sync_queue')).single['operation'], 'upsert_cycle');
    expect(await repository.syncPending(), 1);
    expect(uploadedNames, ['Week', 'Updated Week']);
    expect(await db.query('sync_queue'), isEmpty);
  });
}
