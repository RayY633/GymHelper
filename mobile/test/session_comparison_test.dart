import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/domain/training_execution.dart';
import 'package:gymhelper/screens/session_comparison.dart';

void main() {
  testWidgets(
    'narrow comparison shows actual differences, coverage and unknowns',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final start = DateTime.utc(2026, 12, 1);
      final end = start.add(const Duration(seconds: 30));
      final execution = WorkoutExecution(
        id: 's',
        cycleEntryId: 'e',
        planId: 'p',
        status: 'completed',
        startedAt: start,
        movements: [
          ExecutedMovement(
            id: 'm',
            planExerciseId: 'x',
            name: '臥推',
            plannedSets: 2,
            targetReps: 8,
            position: 0,
            status: 'completed',
            targetWeightKg: 50,
            targetRestSeconds: 90,
            sets: [
              ExerciseSetRecord(
                id: '1',
                setNumber: 1,
                startedAt: start,
                endedAt: end,
                weightKg: 45,
                actualReps: 7,
                restStartedAt: end,
                restEndedAt: end.add(const Duration(seconds: 75)),
              ),
              ExerciseSetRecord(
                id: '2',
                setNumber: 2,
                startedAt: end.add(const Duration(seconds: 75)),
                endedAt: end.add(const Duration(seconds: 100)),
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: SessionComparison(execution: execution),
            ),
          ),
        ),
      );
      expect(find.text('-5 kg'), findsOneWidget);
      expect(find.text('-1 次'), findsOneWidget);
      expect(find.text('-15 秒'), findsOneWidget);
      expect(find.text('重量／次數完整 1/2 組'), findsOneWidget);
      expect(find.text('已記錄負荷量 315 kg·次'), findsOneWidget);
      expect(find.text('未記錄'), findsNWidgets(2));
      expect(find.text('不適用'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
