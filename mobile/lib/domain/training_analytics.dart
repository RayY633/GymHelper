class TrainingDateRange {
  TrainingDateRange({required DateTime start, required DateTime end})
    : start = DateTime(start.year, start.month, start.day),
      end = DateTime(end.year, end.month, end.day) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('The end date must not precede the start date.');
    }
  }

  factory TrainingDateRange.lastSevenDays(DateTime now) => TrainingDateRange(
    start: DateTime(now.year, now.month, now.day - 6),
    end: now,
  );

  final DateTime start;
  final DateTime end;

  DateTime get endExclusive => DateTime(end.year, end.month, end.day + 1);
}

class TrainingMetrics {
  const TrainingMetrics({
    this.completedSets = 0,
    this.targetReps = 0,
    this.sessions = 0,
  });

  final int completedSets;
  final int targetReps;
  final int sessions;
}

class TrainingAnalytics {
  const TrainingAnalytics({required this.total, required this.byMuscle});

  final TrainingMetrics total;
  final Map<String, TrainingMetrics> byMuscle;
}
