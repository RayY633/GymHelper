import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../l10n/app_language.dart';
import '../domain/training_plan.dart';
import '../domain/training_cycle.dart';
import '../domain/training_execution.dart';
import 'local_database.dart';
import 'training_csv.dart';

class CsvImportResult {
  const CsvImportResult(this.inserted, this.skipped);
  final int inserted, skipped;
}

class DataTransferRepository {
  DataTransferRepository({LocalDatabase? localDatabase})
    : _local = localDatabase ?? LocalDatabase.instance;
  final LocalDatabase _local;

  Future<String> exportCsv() async {
    final db = await _local.database;
    return db.transaction(
      (txn) async => TrainingCsv.encode(await _readTables(txn)),
    );
  }

  Future<CsvImportResult> importCsv(CsvDocument document) async {
    if (document.count == 0) throw FormatException(tr("CSV 沒有可載入的訓練資料"));
    final db = await _local.database;
    return db.transaction((txn) async {
      var inserted = 0, skipped = 0;
      final added = {
        for (final spec in specs) spec.table: <Map<String, Object?>>[],
      };
      for (final spec in specs) {
        for (final row in document.tables[spec.table]!) {
          final id = row[spec.key];
          final existing = await txn.query(
            spec.table,
            where: '${spec.key} = ?',
            whereArgs: [id],
          );
          if (existing.isNotEmpty) {
            if (!_same(spec, row, existing.single)) {
              throw FormatException(
                tr("{0} ID {1} 與本機內容不同；未載入任何資料", [tr(spec.label), id]),
              );
            }
            skipped++;
          } else {
            await txn.insert(spec.table, row);
            added[spec.table]!.add(row);
            inserted++;
          }
        }
      }
      final tables = await _readTables(txn);
      _validateRelations(tables);
      final setSpec = specs.singleWhere((s) => s.type == 'set');
      final byId = {for (final row in tables['movement_sets']!) row['id']: row};
      final indexes = TrainingCsv.indexTables(tables);
      for (final entry in document.setContexts.entries) {
        final derived = TrainingCsv.flatten(
          setSpec,
          byId[entry.key]!,
          tables,
          indexes,
        );
        for (final field in entry.value.entries) {
          final expected = derived[field.key]?.toString() ?? '';
          final numeric =
              field.key.startsWith('context_target_') ||
              field.key.startsWith('actual_');
          final equal =
              field.value == expected ||
              numeric &&
                  field.value.isNotEmpty &&
                  expected.isNotEmpty &&
                  num.tryParse(field.value) == num.tryParse(expected);
          if (!equal) {
            throw FormatException(
              tr("set {0} 的 {1} 與關聯紀錄不符；未載入任何資料", [entry.key, field.key]),
            );
          }
        }
      }
      await _queueAdded(txn, tables, added);
      return CsvImportResult(inserted, skipped);
    });
  }

  Future<Map<String, List<Map<String, Object?>>>> _readTables(
    DatabaseExecutor db,
  ) async => {
    for (final spec in specs)
      spec.table: await db.query(spec.table, orderBy: spec.key),
  };

  bool _same(
    CsvTableSpec spec,
    Map<String, Object?> incoming,
    Map<String, Object?> existing,
  ) {
    for (final field in spec.fields.values) {
      if (field.normalize(incoming[field.column]) !=
          field.normalize(existing[field.column])) {
        return false;
      }
    }
    return incoming[spec.key] == existing[spec.key];
  }

  void _validateRelations(Map<String, List<Map<String, Object?>>> tables) {
    final plans = {for (final r in tables['training_plans']!) r['id']: r};
    final cycles = {for (final r in tables['training_cycles']!) r['id']: r};
    final entries = {for (final r in tables['cycle_entries']!) r['id']: r};
    final sessions = {for (final r in tables['workout_sessions']!) r['id']: r};
    final movements = {
      for (final r in tables['session_movements']!) r['id']: r,
    };
    void require(bool condition, String message) {
      if (!condition) throw FormatException(tr("{0}；未載入任何資料", [message]));
    }

    bool timeOrdered(Object? first, Object? last) =>
        first == null ||
        last == null ||
        !DateTime.parse(last as String)
            .isBefore(DateTime.parse(first as String));
    for (final row in tables['training_load_limits']!) {
      const CsvField(
        'scope',
        '',
        kind: 'scope',
        required: true,
      ).parse(row['scope']! as String);
    }
    for (final row in tables['plan_exercises']!) {
      require(plans.containsKey(row['plan_id']), tr("計劃動作找不到所屬計劃"));
      require(
        (jsonDecode(row['body_parts']! as String) as List).isNotEmpty,
        tr("計劃動作必須設定肌肉群"),
      );
    }
    for (final plan in plans.values) {
      require(
        tables['plan_exercises']!
                .where((r) => r['plan_id'] == plan['id'])
                .length <=
            50,
        tr("每個計劃不可超過 50 個動作"),
      );
    }
    for (final cycle in cycles.values) {
      require(
        tables['cycle_entries']!
                .where((r) => r['cycle_id'] == cycle['id'])
                .length <=
            500,
        tr("每個週期不可超過 500 筆排程"),
      );
      require(
        (cycle['starts_on']! as String).compareTo(
              cycle['ends_on']! as String,
            ) <=
            0,
        tr("週期起日不可晚於迄日"),
      );
    }
    for (final row in entries.values) {
      final cycle = cycles[row['cycle_id']];
      final date = row['scheduled_date']! as String;
      require(
        cycle != null && plans.containsKey(row['plan_id']),
        tr("排程找不到週期或計劃"),
      );
      require(
        date.compareTo(cycle!['starts_on']! as String) >= 0 &&
            date.compareTo(cycle['ends_on']! as String) <= 0,
        tr("排程日期超出週期範圍"),
      );
    }
    for (final row in sessions.values) {
      final children = movements.values
          .where((m) => m['session_id'] == row['id'])
          .toList();
      require(
        children.isNotEmpty && children.length <= 50,
        tr("每次訓練必須包含 1–50 個動作"),
      );
      require(
        children.map((m) => m['plan_exercise_id']).toSet().length ==
            children.length,
        tr("訓練快照不可重複相同計劃動作"),
      );
      require(
        entries[row['cycle_entry_id']]?['plan_id'] == row['plan_id'],
        tr("訓練計劃與排程不符"),
      );
      require(timeOrdered(row['started_at'], row['ended_at']), tr("訓練結束早於開始"));
      if (row['status'] == 'completed') {
        require(
          row['ended_at'] != null &&
              entries[row['cycle_entry_id']]?['completed'] == 1,
          tr("完成訓練缺少完成時間或排程狀態"),
        );
      }
    }
    final setsByMovement = <Object?, List<Map<String, Object?>>>{};
    for (final row in tables['movement_sets']!) {
      final movement = movements[row['movement_id']];
      require(movement != null, tr("逐組紀錄找不到所屬動作"));
      require(
        (row['set_number']! as int) <= (movement!['planned_sets']! as int),
        tr("組序號超過快照目標組數"),
      );
      require(timeOrdered(row['started_at'], row['ended_at']), tr("本組結束早於開始"));
      require(
        row['rest_started_at'] == null || row['ended_at'] != null,
        tr("未完成組不可開始休息"),
      );
      require(
        row['rest_ended_at'] == null || row['rest_started_at'] != null,
        tr("休息結束缺少開始時間"),
      );
      require(
        timeOrdered(row['ended_at'], row['rest_started_at']) &&
            timeOrdered(row['rest_started_at'], row['rest_ended_at']),
        tr("休息時間順序錯誤"),
      );
      setsByMovement.putIfAbsent(row['movement_id'], () => []).add(row);
    }
    final busySessions = <Object?>{};
    for (final row in movements.values) {
      final session = sessions[row['session_id']];
      require(session != null, tr("動作快照找不到所屬訓練"));
      final sets = setsByMovement[row['id']] ?? [];
      sets.sort(
        (a, b) => (a['set_number']! as int).compareTo(b['set_number']! as int),
      );
      for (var i = 0; i < sets.length; i++) {
        require(sets[i]['set_number'] == i + 1, tr("組序號必須由 1 連續排列"));
        if (i > 0) {
          require(
            sets[i - 1]['ended_at'] != null &&
                sets[i - 1]['rest_ended_at'] != null &&
                DateTime.parse(sets[i - 1]['rest_ended_at']! as String)
                    .isAtSameMomentAs(
                      DateTime.parse(sets[i]['started_at']! as String),
                    ),
            tr("相鄰組的休息與開始時間不符"),
          );
        }
      }
      final status = row['status'];
      if (status == 'active' || status == 'resting') {
        require(
          busySessions.add(row['session_id']) &&
              session!['status'] == 'in_progress',
          tr("同一訓練只能有一個進行中或休息中的動作"),
        );
      }
      switch (status) {
        case 'pending':
          require(sets.isEmpty, tr("未開始動作不可包含組紀錄"));
        case 'active':
          require(
            sets.isNotEmpty &&
                sets.last['ended_at'] == null &&
                sets.take(sets.length - 1).every((s) => s['ended_at'] != null),
            tr("進行中動作必須有一個未結束組"),
          );
        case 'resting':
          require(
            sets.isNotEmpty &&
                sets.last['ended_at'] != null &&
                sets.last['rest_started_at'] != null &&
                sets.last['rest_ended_at'] == null &&
                sets.length < (row['planned_sets']! as int),
            tr("休息中動作狀態與組紀錄不符"),
          );
        case 'completed':
          require(
            row['completed_at'] != null &&
                sets.length == row['planned_sets'] &&
                sets.every((s) => s['ended_at'] != null),
            tr("完成動作的組紀錄不完整"),
          );
      }
      if (session!['status'] == 'completed') {
        require(status == 'completed', tr("完成訓練包含未完成動作"));
      }
    }
    for (final row in tables['workouts']!) {
      require(
        timeOrdered(row['started_at'], row['ended_at']),
        tr("一般運動結束早於開始"),
      );
    }
  }

  Future<void> _queueAdded(
    DatabaseExecutor txn,
    Map<String, List<Map<String, Object?>>> tables,
    Map<String, List<Map<String, Object?>>> added,
  ) async {
    final planIds = {
      ...added['training_plans']!.map((r) => r['id']),
      ...added['plan_exercises']!.map((r) => r['plan_id']),
    };
    final cycleIds = {
      ...added['training_cycles']!.map((r) => r['id']),
      ...added['cycle_entries']!.map((r) => r['cycle_id']),
    };
    final movementById = {
      for (final r in tables['session_movements']!) r['id']: r,
    };
    final sessionIds = {
      ...added['workout_sessions']!.map((r) => r['id']),
      ...added['session_movements']!.map((r) => r['session_id']),
      ...added['movement_sets']!.map(
        (r) => movementById[r['movement_id']]!['session_id'],
      ),
    };
    List<Map<String, Object?>> children(String table, String key, Object? id) {
      final rows = tables[table]!.where((r) => r[key] == id).toList();
      if (rows.isNotEmpty && rows.first.containsKey('position')) {
        rows.sort(
          (a, b) => (a['position']! as int).compareTo(b['position']! as int),
        );
      }
      if (table == 'movement_sets') {
        rows.sort(
          (a, b) =>
              (a['set_number']! as int).compareTo(b['set_number']! as int),
        );
      }
      return rows;
    }

    Future<void> queue(
      Object? id,
      String operation,
      Map<String, Object?> payload,
    ) async {
      final existing = await txn.query(
        'sync_queue',
        where: 'entity_id = ? AND operation = ?',
        whereArgs: [id, operation],
      );
      if (existing.isNotEmpty) {
        await txn.update(
          'sync_queue',
          {'payload': jsonEncode(payload)},
          where: 'entity_id = ? AND operation = ?',
          whereArgs: [id, operation],
        );
      } else {
        await txn.insert('sync_queue', {
          'entity_id': id,
          'operation': operation,
          'payload': jsonEncode(payload),
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    }

    for (final plan in tables['training_plans']!.where(
      (p) => planIds.contains(p['id']),
    )) {
      await queue(
        plan['id'],
        'upsert_plan',
        TrainingPlan.fromJson({
          'id': plan['id'],
          'name': plan['name'],
          'exercises': [
            for (final r in children('plan_exercises', 'plan_id', plan['id']))
              {...r, 'body_parts': jsonDecode(r['body_parts']! as String)},
          ],
        }).toJson(),
      );
    }
    for (final cycle in tables['training_cycles']!.where(
      (c) => cycleIds.contains(c['id']),
    )) {
      await queue(
        cycle['id'],
        'upsert_cycle',
        TrainingCycle.fromJson({
          ...cycle,
          'entries': [
            for (final r in children('cycle_entries', 'cycle_id', cycle['id']))
              {...r, 'completed': r['completed'] == 1},
          ],
        }).toJson(),
      );
    }
    for (final session in tables['workout_sessions']!.where(
      (s) => sessionIds.contains(s['id']),
    )) {
      await queue(
        session['id'],
        'upsert_session',
        WorkoutExecution.fromJson({
          ...session,
          'movements': [
            for (final movement in children(
              'session_movements',
              'session_id',
              session['id'],
            ))
              {
                ...movement,
                'body_parts': jsonDecode(movement['body_parts']! as String),
                'sets': [
                  for (final set in children(
                    'movement_sets',
                    'movement_id',
                    movement['id'],
                  ))
                    {...set, 'is_warmup': set['is_warmup'] == 1},
                ],
              },
          ],
        }).toJson(),
      );
    }
    for (final workout in added['workouts']!) {
      await queue(workout['id'], 'upsert', workout);
    }
  }
}
