import 'package:uuid/uuid.dart';

class CycleEntry {
  CycleEntry({
    String? id,
    required this.planId,
    required this.scheduledDate,
    this.completed = false,
    this.reminderTime,
    this.reminderMessage = '',
    this.position = 0,
    this.planName,
    this.cycleName,
  }) : id = id ?? const Uuid().v4();

  final String id;
  final String planId;
  final DateTime scheduledDate;
  final bool completed;
  final String? reminderTime;
  final String reminderMessage;
  final int position;
  final String? planName;
  final String? cycleName;

  Map<String, Object?> toJson() => {
    'id': id,
    'plan_id': planId,
    'scheduled_date': _dateString(scheduledDate),
    'completed': completed,
    'reminder_time': reminderTime,
    'reminder_message': reminderMessage,
    'position': position,
    if (planName != null) 'plan_name': planName,
    if (cycleName != null) 'cycle_name': cycleName,
  };

  factory CycleEntry.fromJson(Map<String, dynamic> json) => CycleEntry(
    id: json['id'] as String,
    planId: json['plan_id'] as String,
    scheduledDate: DateTime.parse(json['scheduled_date'] as String),
    completed: json['completed'] == true || json['completed'] == 1,
    reminderTime: json['reminder_time'] as String?,
    reminderMessage: json['reminder_message'] as String? ?? '',
    position: json['position'] as int? ?? 0,
    planName: json['plan_name'] as String?,
    cycleName: json['cycle_name'] as String?,
  );
}

class TrainingCycle {
  TrainingCycle({
    String? id,
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.entries,
  }) : id = id ?? const Uuid().v4();

  final String id;
  final String name;
  final DateTime startsOn;
  final DateTime endsOn;
  final List<CycleEntry> entries;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'starts_on': _dateString(startsOn),
    'ends_on': _dateString(endsOn),
    'entries': entries.map((entry) => entry.toJson()).toList(),
  };

  factory TrainingCycle.fromJson(Map<String, dynamic> json) => TrainingCycle(
    id: json['id'] as String,
    name: json['name'] as String,
    startsOn: DateTime.parse(json['starts_on'] as String),
    endsOn: DateTime.parse(json['ends_on'] as String),
    entries: (json['entries'] as List<dynamic>? ?? const [])
        .map((entry) => CycleEntry.fromJson(entry as Map<String, dynamic>))
        .toList(growable: false),
  );
}

String _dateString(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
