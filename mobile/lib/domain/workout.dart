class Workout {
  const Workout({
    required this.id,
    required this.startedAt,
    this.endedAt,
    this.notes = '',
  });

  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String notes;

  Map<String, Object?> toJson() => {
    'id': id,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt?.toUtc().toIso8601String(),
    'notes': notes,
  };

  factory Workout.fromRow(Map<String, Object?> row) => Workout(
    id: row['id']! as String,
    startedAt: DateTime.parse(row['started_at']! as String),
    endedAt: row['ended_at'] == null
        ? null
        : DateTime.parse(row['ended_at']! as String),
    notes: row['notes']! as String,
  );
}
