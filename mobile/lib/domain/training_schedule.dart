import '../l10n/app_language.dart';

DateTime calendarDate(DateTime date) =>
    DateTime(date.year, date.month, date.day);

/// Calendar arithmetic keeps local midnight across daylight-saving changes.
List<DateTime> recurringTrainingDates(
  DateTime start,
  DateTime end,
  int everyDays,
) {
  final first = calendarDate(start), last = calendarDate(end);
  if (everyDays < 1 || everyDays > 365) throw ArgumentError(tr('間隔需為 1–365 天'));
  if (last.isBefore(first)) throw ArgumentError(tr('結束日期不可早於開始日期'));
  final distance = DateTime.utc(
    last.year,
    last.month,
    last.day,
  ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
  final count = distance ~/ everyDays + 1;
  if (count > 500) throw ArgumentError(tr('每個週期最多可安排 500 筆'));
  return [
    for (var i = 0; i < count; i++)
      DateTime(first.year, first.month, first.day + i * everyDays),
  ];
}

class TrainingScheduleRequest {
  const TrainingScheduleRequest({
    required this.cycleId,
    required this.planId,
    required this.dates,
    this.reminderTime,
    this.reminderMessage = '',
  });
  final String cycleId, planId;
  final List<DateTime> dates;
  final String? reminderTime;
  final String reminderMessage;
}

class TrainingScheduleResult {
  const TrainingScheduleResult({
    required this.added,
    required this.skipped,
    this.failedReminders = 0,
  });
  final int added, skipped, failedReminders;
}
