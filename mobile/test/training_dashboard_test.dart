import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:gymhelper/screens/training_dashboard.dart';

void main() {
  final monday = DateTime(2026, 11, 30);
  final plan = TrainingPlan(
    id: 'plan',
    name: '上肢力量與肩背穩定訓練的較長計劃名稱',
    exercises: [],
  );
  final entries = [
    CycleEntry(id: 'a', planId: 'plan', scheduledDate: monday, completed: true),
    CycleEntry(id: 'b', planId: 'plan', scheduledDate: monday),
    CycleEntry(
      id: 'c',
      planId: 'plan',
      scheduledDate: DateTime(2026, 12, 1),
      completed: true,
    ),
  ];

  Future<void> mount(
    WidgetTester tester,
    List<CycleEntry> scheduled, {
    ValueChanged<DateTime>? onDate,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: TrainingDashboard(
                date: monday,
                plans: [plan],
                entries: scheduled,
                cycles: [
                  TrainingCycle(
                    name: '週期',
                    startsOn: monday,
                    endsOn: DateTime(2026, 12, 6),
                    entries: entries,
                  ),
                ],
                trainingContent: const Text('今日訓練'),
                onDateSelected: onDate ?? (_) {},
                onPlans: () {},
                onProfile: () {},
                onTrends: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'plan ring is incomplete until every scheduled occurrence is complete',
    (tester) async {
      await mount(tester, entries.take(2).toList());
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.text('未完成'), findsOneWidget);
      expect(find.text('1 / 7 天'), findsOneWidget);
      await mount(tester, [entries.first]);
      expect(find.text('已完成'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing);
    },
  );

  testWidgets(
    'small viewport fits rings and seven days and supports date navigation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DateTime? selected;
      await mount(tester, [], onDate: (date) => selected = date);
      expect(find.text('未安排'), findsOneWidget);
      expect(find.text('週日'), findsOneWidget);
      await tester.tap(find.byTooltip('後一天'));
      expect(selected, DateTime(2026, 12, 1));
      expect(tester.takeException(), isNull);
    },
  );
}
