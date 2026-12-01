import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/training_cycle.dart';
import 'local_database.dart';
import 'local_reminder_service.dart';

class TrainingCycleRepository {
  TrainingCycleRepository({
    LocalDatabase? localDatabase,
    LocalReminderService? reminderService,
  }) : _localDatabase = localDatabase ?? LocalDatabase.instance,
       _reminderService = reminderService ?? LocalReminderService.instance;

  final LocalDatabase _localDatabase;
  final LocalReminderService _reminderService;

  Future<void> save(TrainingCycle cycle) async {
    final db = await _localDatabase.database;
    final normalized = await _normalizeAndValidate(cycle, db);
    final oldEntries = await db.query(
      'cycle_entries',
      columns: ['id'],
      where: 'cycle_id = ?',
      whereArgs: [normalized.id],
    );

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'cycle_entries',
        columns: ['id', 'plan_id', 'scheduled_date', 'completed'],
        where: 'cycle_id = ?',
        whereArgs: [normalized.id],
      );
      final incomingById = {
        for (final entry in normalized.entries) entry.id: entry,
      };
      for (final existing in existingRows) {
        final id = existing['id']! as String;
        final incoming = incomingById[id];
        final sessions = await txn.query(
          'workout_sessions',
          columns: ['id'],
          where: 'cycle_entry_id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (sessions.isNotEmpty &&
            (incoming == null ||
                incoming.planId != existing['plan_id'] ||
                _dateString(incoming.scheduledDate) !=
                    existing['scheduled_date'])) {
          throw StateError(
            'A calendar entry with workout history cannot be removed or reassigned.',
          );
        }
      }

      final cycleValues = {
        'name': normalized.name,
        'starts_on': _dateString(normalized.startsOn),
        'ends_on': _dateString(normalized.endsOn),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      final updatedCycles = await txn.update(
        'training_cycles',
        cycleValues,
        where: 'id = ?',
        whereArgs: [normalized.id],
      );
      if (updatedCycles == 0) {
        await txn.insert('training_cycles', {
          'id': normalized.id,
          ...cycleValues,
        });
      }
      await txn.rawUpdate(
        'UPDATE cycle_entries SET position = position + 10000 WHERE cycle_id = ?',
        [normalized.id],
      );
      for (var index = 0; index < normalized.entries.length; index++) {
        final entry = normalized.entries[index];
        final existing = await txn.query(
          'cycle_entries',
          columns: ['completed'],
          where: 'id = ?',
          whereArgs: [entry.id],
          limit: 1,
        );
        final entryValues = {
          'cycle_id': normalized.id,
          'plan_id': entry.planId,
          'scheduled_date': _dateString(entry.scheduledDate),
          'completed':
              entry.completed ||
                  (existing.isNotEmpty && existing.single['completed'] == 1)
              ? 1
              : 0,
          'reminder_time': entry.reminderTime,
          'reminder_message': entry.reminderMessage,
          'position': index,
        };
        if (existing.isEmpty) {
          await txn.insert('cycle_entries', {'id': entry.id, ...entryValues});
        } else {
          await txn.update(
            'cycle_entries',
            entryValues,
            where: 'id = ?',
            whereArgs: [entry.id],
          );
        }
      }
      for (final existing in existingRows) {
        final id = existing['id']! as String;
        if (!incomingById.containsKey(id)) {
          await txn.delete('cycle_entries', where: 'id = ?', whereArgs: [id]);
        }
      }
      final persistedEntries = await _getEntries(txn, normalized.id);
      final payload = TrainingCycle(
        id: normalized.id,
        name: normalized.name,
        startsOn: normalized.startsOn,
        endsOn: normalized.endsOn,
        entries: persistedEntries,
      );
      await txn.delete(
        'sync_queue',
        where: 'entity_id = ? AND operation = ?',
        whereArgs: [normalized.id, 'upsert_cycle'],
      );
      await txn.insert('sync_queue', {
        'entity_id': normalized.id,
        'operation': 'upsert_cycle',
        'payload': jsonEncode(payload.toJson()),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });

    final currentEntryIds = normalized.entries.map((entry) => entry.id).toSet();
    for (final oldEntry in oldEntries) {
      final oldId = oldEntry['id']! as String;
      if (!currentEntryIds.contains(oldId)) {
        await _reminderService.cancel(oldId);
      }
    }
    for (final entry in normalized.entries) {
      await _reminderService.apply(entry);
    }
  }

  Future<List<TrainingCycle>> getAll() async {
    final db = await _localDatabase.database;
    final cycleRows = await db.query(
      'training_cycles',
      orderBy: 'starts_on DESC, name COLLATE NOCASE',
    );
    final cycles = <TrainingCycle>[];
    for (final row in cycleRows) {
      final entries = await _getEntries(db, row['id']! as String);
      cycles.add(
        TrainingCycle.fromJson({
          ...row,
          'entries': entries.map((entry) => entry.toJson()).toList(),
        }),
      );
    }
    return cycles;
  }

  Future<List<CycleEntry>> getForDate(DateTime date) async {
    final db = await _localDatabase.database;
    final rows = await db.rawQuery(
      '''
      SELECT e.*, p.name AS plan_name, c.name AS cycle_name
      FROM cycle_entries e
      JOIN training_plans p ON p.id = e.plan_id
      JOIN training_cycles c ON c.id = e.cycle_id
      WHERE e.scheduled_date = ?
      ORDER BY c.name COLLATE NOCASE, e.position
    ''',
      [_dateString(date)],
    );
    return rows.map(_entryFromRow).toList(growable: false);
  }

  Future<List<CycleEntry>> _getEntries(
    DatabaseExecutor db,
    String cycleId,
  ) async {
    final rows = await db.rawQuery(
      '''
      SELECT e.*, p.name AS plan_name, c.name AS cycle_name
      FROM cycle_entries e
      JOIN training_plans p ON p.id = e.plan_id
      JOIN training_cycles c ON c.id = e.cycle_id
      WHERE e.cycle_id = ?
      ORDER BY e.position
    ''',
      [cycleId],
    );
    return rows.map(_entryFromRow).toList(growable: false);
  }

  Future<TrainingCycle> _normalizeAndValidate(
    TrainingCycle cycle,
    Database db,
  ) async {
    final name = cycle.name.trim();
    final startsOn = _dateOnly(cycle.startsOn);
    final endsOn = _dateOnly(cycle.endsOn);
    if (name.isEmpty ||
        name.length > 100 ||
        endsOn.isBefore(startsOn) ||
        cycle.entries.length > 500) {
      throw ArgumentError('Cycle name, dates, or entry count is invalid.');
    }

    final planRows = await db.query('training_plans', columns: ['id']);
    final planIds = planRows.map((row) => row['id']! as String).toSet();
    final entryIds = <String>{};
    final entries = <CycleEntry>[];
    for (var index = 0; index < cycle.entries.length; index++) {
      final entry = cycle.entries[index];
      final date = _dateOnly(entry.scheduledDate);
      final message = entry.reminderMessage.trim();
      if (!planIds.contains(entry.planId) ||
          !entryIds.add(entry.id) ||
          date.isBefore(startsOn) ||
          date.isAfter(endsOn)) {
        throw ArgumentError('Calendar entry plan, ID, or date is invalid.');
      }
      if (entry.reminderTime != null) {
        if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$')
                .hasMatch(entry.reminderTime!) ||
            message.isEmpty ||
            message.length > 200) {
          throw ArgumentError('Reminder time or message is invalid.');
        }
      } else if (message.isNotEmpty) {
        throw ArgumentError('A reminder message requires a reminder time.');
      }
      entries.add(
        CycleEntry(
          id: entry.id,
          planId: entry.planId,
          scheduledDate: date,
          completed: entry.completed,
          reminderTime: entry.reminderTime,
          reminderMessage: entry.reminderTime == null ? '' : message,
          position: index,
        ),
      );
    }
    return TrainingCycle(
      id: cycle.id,
      name: name,
      startsOn: startsOn,
      endsOn: endsOn,
      entries: entries,
    );
  }

  CycleEntry _entryFromRow(Map<String, Object?> row) =>
      CycleEntry.fromJson({...row, 'completed': row['completed'] == 1});

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  String _dateString(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
