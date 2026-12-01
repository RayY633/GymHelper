import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../domain/workout.dart';
import 'local_database.dart';

class WorkoutRepository {
  WorkoutRepository({
    required this.baseUrl,
    http.Client? client,
    LocalDatabase? localDatabase,
  }) : _client = client ?? http.Client(),
       _localDatabase = localDatabase ?? LocalDatabase.instance;

  final String baseUrl;
  final http.Client _client;
  final LocalDatabase _localDatabase;

  void close() => _client.close();

  Future<Workout> recordWorkout({
    DateTime? startedAt,
    DateTime? endedAt,
    String notes = '',
  }) async {
    final workout = Workout(
      id: const Uuid().v4(),
      startedAt: startedAt ?? DateTime.now(),
      endedAt: endedAt,
      notes: notes,
    );
    final db = await _localDatabase.database;
    await db.transaction((txn) async {
      await txn.insert('workouts', _toRow(workout));
      await txn.insert('sync_queue', {
        'entity_id': workout.id,
        'operation': 'upsert',
        'payload': jsonEncode(workout.toJson()),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    return workout;
  }

  Future<List<Workout>> getWorkouts() async {
    final db = await _localDatabase.database;
    final rows = await db.query('workouts', orderBy: 'started_at DESC');
    return rows.map(Workout.fromRow).toList(growable: false);
  }

  Future<int> syncPending() async {
    final db = await _localDatabase.database;
    final pending = (await db.query('sync_queue', orderBy: 'id ASC')).toList();
    // Coalescing later edits can move a parent behind an older session.
    // Upload the latest plan/cycle snapshots before their dependent sessions.
    const priority = {
      'upsert_plan': 0,
      'upsert_cycle': 1,
      'upsert_session': 2,
      'upsert': 3,
    };
    pending.sort((a, b) {
      final rank = (priority[a['operation']] ?? 3).compareTo(
        priority[b['operation']] ?? 3,
      );
      return rank != 0 ? rank : (a['id']! as int).compareTo(b['id']! as int);
    });
    var synced = 0;

    for (final item in pending) {
      final operation = item['operation']! as String;
      final resource = switch (operation) {
        'upsert_plan' => 'plans',
        'upsert_cycle' => 'cycles',
        'upsert_session' => 'workout-sessions',
        _ => 'workouts',
      };
      final endpoint = Uri.parse('$baseUrl/api/v1/$resource');
      final response = await _client.post(
        endpoint,
        headers: {'Content-Type': 'application/json'},
        body: item['payload']! as String,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw http.ClientException(
          'Workout sync failed with HTTP ${response.statusCode}',
          endpoint,
        );
      }
      // A user may edit this pending snapshot while its previous payload is
      // uploading. Acknowledge only the exact version accepted by the server.
      await db.delete(
        'sync_queue',
        where: 'id = ? AND payload = ?',
        whereArgs: [item['id'], item['payload']],
      );
      synced++;
    }
    return synced;
  }

  Map<String, Object?> _toRow(Workout workout) => {
    'id': workout.id,
    'started_at': workout.startedAt.toUtc().toIso8601String(),
    'ended_at': workout.endedAt?.toUtc().toIso8601String(),
    'notes': workout.notes,
  };
}
