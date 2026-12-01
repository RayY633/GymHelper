class WorkoutExecution {
  const WorkoutExecution({
    required this.id,
    required this.cycleEntryId,
    required this.planId,
    required this.status,
    required this.startedAt,
    required this.movements,
    this.endedAt,
  });

  final String id;
  final String cycleEntryId;
  final String planId;
  final String status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final List<ExecutedMovement> movements;

  bool get isCompleted => status == 'completed';

  Map<String, Object?> toJson() => {
    'id': id,
    'cycle_entry_id': cycleEntryId,
    'plan_id': planId,
    'status': status,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt?.toUtc().toIso8601String(),
    'movements': movements.map((movement) => movement.toJson()).toList(),
  };

  factory WorkoutExecution.fromJson(Map<String, dynamic> json) =>
      WorkoutExecution(
        id: json['id'] as String,
        cycleEntryId: json['cycle_entry_id'] as String,
        planId: json['plan_id'] as String,
        status: json['status'] as String,
        startedAt: DateTime.parse(json['started_at'] as String),
        endedAt: json['ended_at'] == null
            ? null
            : DateTime.parse(json['ended_at'] as String),
        movements: (json['movements'] as List<dynamic>? ?? const [])
            .map(
              (movement) =>
                  ExecutedMovement.fromJson(movement as Map<String, dynamic>),
            )
            .toList(growable: false),
      );
}

class ExecutedMovement {
  const ExecutedMovement({
    required this.id,
    required this.planExerciseId,
    required this.name,
    required this.plannedSets,
    required this.targetReps,
    required this.position,
    required this.status,
    required this.sets,
    this.completedAt,
    this.bodyParts = const [],
    this.targetWeightKg,
    this.targetRestSeconds,
    this.workingWeightKg,
    this.restSeconds,
  });

  final String id;
  final String planExerciseId;
  final String name;
  final int plannedSets;
  final int targetReps;
  final int position;
  final String status;
  final DateTime? completedAt;
  final List<ExerciseSetRecord> sets;
  final List<String> bodyParts;
  final double? targetWeightKg;
  final int? targetRestSeconds;
  final double? workingWeightKg;
  final int? restSeconds;

  Map<String, Object?> toJson() => {
    'id': id,
    'plan_exercise_id': planExerciseId,
    'name': name,
    'planned_sets': plannedSets,
    'target_reps': targetReps,
    'position': position,
    'status': status,
    'completed_at': completedAt?.toUtc().toIso8601String(),
    'sets': sets.map((set) => set.toJson()).toList(),
    if (bodyParts.isNotEmpty) 'body_parts': bodyParts,
    if (targetWeightKg != null) 'target_weight_kg': targetWeightKg,
    if (targetRestSeconds != null) 'target_rest_seconds': targetRestSeconds,
    if (workingWeightKg != null) 'working_weight_kg': workingWeightKg,
    if (restSeconds != null) 'rest_seconds': restSeconds,
  };

  factory ExecutedMovement.fromJson(Map<String, dynamic> json) =>
      ExecutedMovement(
        id: json['id'] as String,
        planExerciseId: json['plan_exercise_id'] as String,
        name: json['name'] as String,
        plannedSets: json['planned_sets'] as int,
        targetReps: json['target_reps'] as int,
        position: json['position'] as int,
        status: json['status'] as String,
        completedAt: json['completed_at'] == null
            ? null
            : DateTime.parse(json['completed_at'] as String),
        bodyParts: List<String>.from(json['body_parts'] as List? ?? const []),
        targetWeightKg: (json['target_weight_kg'] as num?)?.toDouble(),
        targetRestSeconds: json['target_rest_seconds'] as int?,
        workingWeightKg: (json['working_weight_kg'] as num?)?.toDouble(),
        restSeconds: json['rest_seconds'] as int?,
        sets: (json['sets'] as List<dynamic>? ?? const [])
            .map(
              (set) => ExerciseSetRecord.fromJson(set as Map<String, dynamic>),
            )
            .toList(growable: false),
      );
}

class ExerciseSetRecord {
  const ExerciseSetRecord({
    required this.id,
    required this.setNumber,
    required this.startedAt,
    this.endedAt,
    this.restStartedAt,
    this.restEndedAt,
    this.weightKg,
    this.actualReps,
    this.rir,
    this.isWarmup = false,
  });

  final String id;
  final int setNumber;
  final DateTime startedAt;
  final DateTime? endedAt;
  final DateTime? restStartedAt;
  final DateTime? restEndedAt;
  final double? weightKg;
  final int? actualReps;
  final int? rir;
  final bool isWarmup;

  Duration? get restDuration {
    if (restStartedAt == null || restEndedAt == null) return null;
    final elapsed = restEndedAt!.difference(restStartedAt!);
    return elapsed.isNegative ? null : elapsed;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'set_number': setNumber,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt?.toUtc().toIso8601String(),
    'rest_started_at': restStartedAt?.toUtc().toIso8601String(),
    'rest_ended_at': restEndedAt?.toUtc().toIso8601String(),
    if (weightKg != null) 'weight_kg': weightKg,
    if (actualReps != null) 'actual_reps': actualReps,
    if (rir != null) 'rir': rir,
    if (isWarmup) 'is_warmup': true,
  };

  factory ExerciseSetRecord.fromJson(Map<String, dynamic> json) =>
      ExerciseSetRecord(
        id: json['id'] as String,
        setNumber: json['set_number'] as int,
        startedAt: DateTime.parse(json['started_at'] as String),
        endedAt: json['ended_at'] == null
            ? null
            : DateTime.parse(json['ended_at'] as String),
        restStartedAt: json['rest_started_at'] == null
            ? null
            : DateTime.parse(json['rest_started_at'] as String),
        restEndedAt: json['rest_ended_at'] == null
            ? null
            : DateTime.parse(json['rest_ended_at'] as String),
        weightKg: (json['weight_kg'] as num?)?.toDouble(),
        actualReps: json['actual_reps'] as int?,
        rir: json['rir'] as int?,
        isWarmup: json['is_warmup'] == true || json['is_warmup'] == 1,
      );
}

class MovementTrainingSettings {
  const MovementTrainingSettings({this.weightKg, this.restSeconds});
  final double? weightKg;
  final int? restSeconds;
}

class ExecutionTransition {
  const ExecutionTransition({
    required this.execution,
    required this.movementCompleted,
    required this.planCompleted,
    required this.movementId,
  });

  final WorkoutExecution execution;
  final bool movementCompleted;
  final bool planCompleted;
  final String movementId;
}
