import 'training_analytics.dart';

class TrainingLoadDay {
  const TrainingLoadDay({
    required this.date,
    this.sets = 0,
    this.measuredSets = 0,
    this.hardSets = 0,
    this.otherSets = 0,
    this.unknownSets = 0,
    this.hardVolume = 0,
    this.otherVolume = 0,
    this.unknownVolume = 0,
  });

  final DateTime date;
  final int sets;
  final int measuredSets;
  final int hardSets;
  final int otherSets;
  final int unknownSets;
  final double hardVolume;
  final double otherVolume;
  final double unknownVolume;

  double get volume => hardVolume + otherVolume + unknownVolume;
}

class TrainingLoadReport {
  const TrainingLoadReport({
    required this.range,
    required this.days,
    this.lookbackDays = const [],
    this.weeklySetLimit,
  });
  final TrainingDateRange range;
  final List<TrainingLoadDay> days;
  final List<TrainingLoadDay> lookbackDays;
  final int? weeklySetLimit;

  int get sets => days.fold(0, (sum, day) => sum + day.sets);
  int get measuredSets => days.fold(0, (sum, day) => sum + day.measuredSets);
  int get hardSets => days.fold(0, (sum, day) => sum + day.hardSets);
  int get unknownSets => days.fold(0, (sum, day) => sum + day.unknownSets);
  double get volume => days.fold(0.0, (sum, day) => sum + day.volume);

  int get periodDays =>
      calendarDayIndex(range.end) - calendarDayIndex(range.start) + 1;

  List<TrainingLoadWeekPoint> get rollingPeriod => _rollingPoints(periodDays);

  List<TrainingLoadWeekPoint> get rollingWeeks => _rollingPoints(7);

  List<TrainingLoadWeekPoint> _rollingPoints(int windowDays) {
    final start = calendarDayIndex(range.start);
    final end = calendarDayIndex(range.end);
    final hardByDay = <int, int>{};
    final unknownByDay = <int, int>{};
    for (final day in [...lookbackDays, ...days]) {
      final index = calendarDayIndex(day.date);
      if (index < start - (windowDays - 1) || index > end) continue;
      hardByDay[index] = (hardByDay[index] ?? 0) + day.hardSets;
      unknownByDay[index] = (unknownByDay[index] ?? 0) + day.unknownSets;
    }
    var hard = 0;
    var unknown = 0;
    final result = <TrainingLoadWeekPoint>[];
    for (var day = start - (windowDays - 1); day <= end; day++) {
      hard += (hardByDay[day] ?? 0) - (hardByDay[day - windowDays] ?? 0);
      unknown +=
          (unknownByDay[day] ?? 0) - (unknownByDay[day - windowDays] ?? 0);
      if (day >= start) {
        result.add(
          TrainingLoadWeekPoint(
            date: DateTime(
              range.start.year,
              range.start.month,
              range.start.day + day - start,
            ),
            hardSets: hard,
            unknownSets: unknown,
          ),
        );
      }
    }
    return result;
  }

  int get peakSevenDayHardSets => rollingWeeks.fold(
    0,
    (peak, point) => point.hardSets > peak ? point.hardSets : peak,
  );

  bool get hasIncompleteWeeks =>
      rollingWeeks.any((point) => point.unknownSets > 0);

  bool get limitExceeded =>
      weeklySetLimit != null && peakSevenDayHardSets > weeklySetLimit!;
}

class TrainingLoadWeekPoint {
  const TrainingLoadWeekPoint({
    required this.date,
    required this.hardSets,
    required this.unknownSets,
  });
  final DateTime date;
  final int hardSets;
  final int unknownSets;
}

int calendarDayIndex(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;
