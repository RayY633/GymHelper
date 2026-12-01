import 'package:uuid/uuid.dart';

class TrainingPlanExercise {
  TrainingPlanExercise({
    String? id,
    required this.name,
    required this.bodyParts,
    required this.sets,
    required this.reps,
    this.position = 0,
    this.weightKg,
    this.restSeconds,
  }) : id = id ?? const Uuid().v4();

  final String id;
  final String name;
  final List<String> bodyParts;
  final int sets;
  final int reps;
  final int position;
  final double? weightKg;
  final int? restSeconds;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'body_parts': bodyParts,
    'sets': sets,
    'reps': reps,
    'position': position,
    if (weightKg != null) 'weight_kg': weightKg,
    if (restSeconds != null) 'rest_seconds': restSeconds,
  };

  factory TrainingPlanExercise.fromJson(Map<String, dynamic> json) =>
      TrainingPlanExercise(
        id: json['id'] as String,
        name: json['name'] as String,
        bodyParts: List<String>.from(json['body_parts'] as List<dynamic>),
        sets: json['sets'] as int,
        reps: json['reps'] as int,
        position: json['position'] as int? ?? 0,
        weightKg: (json['weight_kg'] as num?)?.toDouble(),
        restSeconds: json['rest_seconds'] as int?,
      );
}

class TrainingPlan {
  TrainingPlan({String? id, required this.name, required this.exercises})
    : id = id ?? const Uuid().v4();

  final String id;
  final String name;
  final List<TrainingPlanExercise> exercises;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'exercises': exercises.map((exercise) => exercise.toJson()).toList(),
  };

  factory TrainingPlan.fromJson(Map<String, dynamic> json) => TrainingPlan(
    id: json['id'] as String,
    name: json['name'] as String,
    exercises: (json['exercises'] as List<dynamic>? ?? const [])
        .map(
          (exercise) =>
              TrainingPlanExercise.fromJson(exercise as Map<String, dynamic>),
        )
        .toList(growable: false),
  );
}
