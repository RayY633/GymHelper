import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/data_transfer_repository.dart';
import 'package:gymhelper/data/local_database.dart';
import 'package:gymhelper/data/training_csv.dart';
import 'package:gymhelper/data/training_execution_repository.dart';
import 'package:gymhelper/data/training_plan_repository.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late LocalDatabase source, target;
  late DataTransferRepository exporter, importer;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('gymhelper-csv-');
    source = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${directory.path}/source.db',
    );
    target = LocalDatabase(
      factory: databaseFactoryFfi,
      databasePath: '${directory.path}/target.db',
    );
    exporter = DataTransferRepository(localDatabase: source);
    importer = DataTransferRepository(localDatabase: target);
    final plan = TrainingPlan(
      id: 'plan',
      name: '力量,"訓練"\n計劃',
      exercises: [
        TrainingPlanExercise(
          id: 'press',
          name: '臥推',
          bodyParts: ['胸', '三頭肌'],
          sets: 3,
          reps: 8,
          weightKg: 50,
          restSeconds: 90,
        ),
      ],
    );
    await TrainingPlanRepository(localDatabase: source).save(plan);
    final db = await source.database;
    await db.insert('training_cycles', {
      'id': 'cycle',
      'name': '週期',
      'starts_on': '2026-12-01',
      'ends_on': '2026-12-31',
      'updated_at': '2026-12-01T00:00:00Z',
    });
    await db.insert('cycle_entries', {
      'id': 'entry',
      'cycle_id': 'cycle',
      'plan_id': 'plan',
      'scheduled_date': '2026-12-01',
      'reminder_time': '09:30',
      'reminder_message': '記得訓練',
      'position': 0,
    });
    final entry = CycleEntry(
      id: 'entry',
      planId: 'plan',
      scheduledDate: DateTime(2026, 12, 1),
    );
    var now = DateTime.utc(2026, 12, 1, 1);
    final execution = TrainingExecutionRepository(
      localDatabase: source,
      clock: () => now,
    );
    for (var i = 0; i < 3; i++) {
      await execution.startSet(
        calendarEntry: entry,
        plan: plan,
        planExerciseId: 'press',
      );
      now = now.add(const Duration(seconds: 30));
      await execution.finishCurrentSet(
        entry.id,
        weightKg: i == 0
            ? 45
            : i == 1
            ? 0
            : null,
        actualReps: i == 0
            ? 7
            : i == 1
            ? 0
            : null,
        rir: i == 0 ? 2 : null,
      );
      now = now.add(const Duration(seconds: 75));
    }
    await db.insert('training_load_limits', {
      'scope': 'null',
      'weekly_sets': 12,
    });
    await db.insert('training_load_limits', {
      'scope': jsonEncode('胸'),
      'weekly_sets': 8,
    });
    await db.insert('workouts', {
      'id': 'workout',
      'started_at': '2026-12-01T01:00:00Z',
      'notes': '=SUM(A1:A2)\n"中文",備註',
    });
    await db.insert('workouts', {
      'id': 'quote',
      'started_at': '2026-12-01T01:00:00Z',
      'notes': "'原始單引號",
    });
  });
  tearDown(() async {
    await source.close();
    await target.close();
    await directory.delete(recursive: true);
  });

  test('all entities round-trip with clear per-set context, nulls, zeros and CSV escaping', () async {
    final csv = await exporter.exportCsv();
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('field_definition'));
    expect(csv, contains("'=SUM(A1:A2)"));
    final document = TrainingCsv.decode(csv);
    expect(document.tables['movement_sets']!.length, 3);
    final contexts = document.setContexts.values.toList();
    expect(contexts.any((r) => r['actual_rest_seconds'] == '75'), isTrue);
    expect(contexts.any((r) => r['actual_volume_kg_reps'] == '315.0'), isTrue);
    expect(
      contexts.every((r) => r['context_target_weight_kg'] == '50.0'),
      isTrue,
    );
    final first = await importer.importCsv(document);
    expect(first.inserted, document.count);
    expect(first.skipped, 0);
    expect(await importer.exportCsv(), csv);
    final db = await target.database;
    final sets = await db.query('movement_sets', orderBy: 'set_number');
    expect(sets[1]['weight_kg'], 0);
    expect(sets[1]['actual_reps'], 0);
    expect(sets[2]['weight_kg'], isNull);
    expect(sets[2]['actual_reps'], isNull);
    final notes = await db.query(
      'workouts',
      where: 'id = ?',
      whereArgs: ['workout'],
    );
    expect(notes.single['notes'], '=SUM(A1:A2)\n"中文",備註');
    final queued = await db.query('sync_queue', orderBy: 'id');
    expect(queued.map((r) => r['operation']), [
      'upsert_plan',
      'upsert_cycle',
      'upsert_session',
      'upsert',
      'upsert',
    ]);
    final session =
        jsonDecode(queued[2]['payload']! as String) as Map<String, dynamic>;
    expect(session.keys, containsAll(['id', 'cycle_entry_id', 'movements']));
    expect(session.containsKey('updated_at'), isFalse);
    expect(session['movements'][0].containsKey('session_id'), isFalse);
    expect(
      session['movements'][0]['sets'][0].containsKey('movement_id'),
      isFalse,
    );
    final second = await importer.importCsv(document);
    expect(second.inserted, 0);
    expect(second.skipped, document.count);
    expect((await db.query('sync_queue')).length, 5);
  });

  test('conflict aborts the whole import without changing existing records or queue', () async {
    final db = await target.database;
    await db.insert('training_plans', {
      'id': 'plan',
      'name': '本機的新內容',
      'updated_at': '2026-12-01T00:00:00Z',
    });
    await expectLater(
      importer.importCsv(TrainingCsv.decode(await exporter.exportCsv())),
      throwsFormatException,
    );
    expect((await db.query('training_plans')).single['name'], '本機的新內容');
    expect(await db.query('cycle_entries'), isEmpty);
    expect(await db.query('sync_queue'), isEmpty);
  });

  test(
    'invalid relationships and edited derived context roll back every row',
    () async {
      final valid = TrainingCsv.decode(await exporter.exportCsv());
      valid.tables['cycle_entries']!.single['plan_id'] = 'missing';
      await expectLater(importer.importCsv(valid), throwsA(anything));
      final db = await target.database;
      expect(await db.query('training_plans'), isEmpty);
      expect(await db.query('sync_queue'), isEmpty);
      final context = TrainingCsv.decode(await exporter.exportCsv());
      context.setContexts.values.first['context_target_weight_kg'] = '999';
      await expectLater(importer.importCsv(context), throwsFormatException);
      expect(await db.query('training_plans'), isEmpty);
      expect(await db.query('movement_sets'), isEmpty);
      expect(await db.query('sync_queue'), isEmpty);
    },
  );

  test('malformed files, unsupported versions and invalid numeric fields are rejected', () async {
    final csv = await exporter.exportCsv();
    expect(
      () => TrainingCsv.decode(
        csv.replaceAll(TrainingCsv.version, 'future_version'),
      ),
      throwsFormatException,
    );
    expect(() => TrainingCsv.decode('"not closed'), throwsFormatException);
    expect(() => TrainingCsv.decode('a,b\r\n1,2'), throwsFormatException);
    final doc = TrainingCsv.decode(csv);
    doc.tables['movement_sets']!.first['weight_kg'] = double.nan;
    expect(
      () => TrainingCsv.decode(TrainingCsv.encode(doc.tables)),
      throwsFormatException,
    );
  });
}
