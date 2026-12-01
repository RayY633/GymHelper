import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:gymhelper/domain/training_schedule.dart';
import 'package:gymhelper/screens/training_schedule_screen.dart';

void main() {
  test('intervals are inclusive calendar days across months, leap years and DST dates', () {
    expect(
      recurringTrainingDates(
        DateTime(2026, 12, 1, 20),
        DateTime(2026, 12, 7, 23),
        2,
      ),
      [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 5),
        DateTime(2026, 12, 7),
      ],
    );
    expect(
      recurringTrainingDates(DateTime(2028, 2, 28), DateTime(2028, 3, 2), 1),
      [
        DateTime(2028, 2, 28),
        DateTime(2028, 2, 29),
        DateTime(2028, 3, 1),
        DateTime(2028, 3, 2),
      ],
    );
    expect(
      recurringTrainingDates(
        DateTime(2026, 10, 3),
        DateTime(2026, 10, 6),
        1,
      ).map((d) => d.hour),
      [0, 0, 0, 0],
    );
    expect(
      recurringTrainingDates(DateTime(2026, 12, 1), DateTime(2026, 12, 1), 365),
      [DateTime(2026, 12, 1)],
    );
    for (final interval in [0, -1, 366]) {
      expect(
        () => recurringTrainingDates(DateTime(2026), DateTime(2027), interval),
        throwsArgumentError,
      );
    }
    expect(
      () => recurringTrainingDates(DateTime(2027), DateTime(2026), 2),
      throwsArgumentError,
    );
    expect(
      () => recurringTrainingDates(DateTime(2026), DateTime(2028), 1),
      throwsArgumentError,
    );
  });

  final plans = [TrainingPlan(id: 'p', name: 'Push', exercises: [])];
  final cycle = TrainingCycle(
    id: 'c',
    name: 'Week',
    startsOn: DateTime(2026, 12, 1),
    endsOn: DateTime(2026, 12, 7),
    entries: [],
  );
  Future<void> mount(
    WidgetTester tester,
    ValueChanged<TrainingScheduleRequest?> result,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result(
                  await Navigator.push<TrainingScheduleRequest>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TrainingScheduleScreen(
                        plans: plans,
                        cycles: [cycle],
                        initialDate: DateTime(2026, 12, 1),
                      ),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'select multiple calendar dates and return the exact selection at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TrainingScheduleRequest? result;
      await mount(tester, (value) => result = value);
      final day3 = find.byKey(const ValueKey('schedule-day-2026-12-3'));
      await tester.ensureVisible(day3);
      await tester.tap(day3);
      await tester.pumpAndSettle();
      final day4 = find.byKey(const ValueKey('schedule-day-2026-12-4'));
      await tester.tap(day4);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, '加入日曆');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(result!.dates, [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 4),
      ]);
      expect(result!.planId, 'p');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'repeat mode previews every N days and rejects invalid intervals',
    (tester) async {
      TrainingScheduleRequest? result;
      await mount(tester, (value) => result = value);
      await tester.tap(find.text('每隔幾天'));
      await tester.pumpAndSettle();
      final interval = find.byType(TextField).first;
      await tester.enterText(interval, '0');
      await tester.pumpAndSettle();
      expect(find.text('間隔需為 1–365 天'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '加入日曆'))
            .onPressed,
        isNull,
      );
      await tester.enterText(interval, '3');
      await tester.pumpAndSettle();
      expect(find.text('將新增 3 筆，略過 0 筆已有安排'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, '加入日曆');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(result!.dates, [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 4),
        DateTime(2026, 12, 7),
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
