import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/training_execution_repository.dart';
import 'package:gymhelper/domain/training_cycle.dart';
import 'package:gymhelper/domain/training_execution.dart';
import 'package:gymhelper/domain/training_plan.dart';
import 'package:gymhelper/screens/training_session_screen.dart';

class _Repository extends TrainingExecutionRepository {
  WorkoutExecution? execution;
  bool failLoad = false;
  Map<String, MovementTrainingSettings>? saved;
  @override
  Future<WorkoutExecution?> getForCalendarEntry(String cycleEntryId) async {
    if (failLoad) throw StateError('offline database unavailable');
    return execution;
  }

  @override
  Future<WorkoutExecution> prepareSession({
    required CycleEntry calendarEntry,
    required TrainingPlan plan,
    Map<String, MovementTrainingSettings> settings = const {},
  }) async {
    saved = settings;
    return execution = WorkoutExecution(
      id: 's',
      cycleEntryId: calendarEntry.id,
      planId: plan.id,
      status: 'in_progress',
      startedAt: DateTime(2026, 12, 1),
      movements: [
        for (final exercise in plan.exercises)
          ExecutedMovement(
            id: exercise.id,
            planExerciseId: exercise.id,
            name: exercise.name,
            plannedSets: exercise.sets,
            targetReps: exercise.reps,
            position: 0,
            status: 'pending',
            sets: const [],
            targetWeightKg: exercise.weightKg,
            targetRestSeconds: exercise.restSeconds,
            workingWeightKg: settings[exercise.id]?.weightKg,
            restSeconds: settings[exercise.id]?.restSeconds,
          ),
      ],
    );
  }
}

void main() {
  final plan = TrainingPlan(
    id: 'p',
    name: '力量訓練',
    exercises: [
      TrainingPlanExercise(
        id: 'press',
        name: '臥推',
        bodyParts: ['胸'],
        sets: 2,
        reps: 8,
        weightKg: 50,
        restSeconds: 90,
      ),
    ],
  );
  Future<void> mount(WidgetTester tester, _Repository repository) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TrainingSessionScreen(
          calendarEntry: CycleEntry(
            id: 'e',
            planId: 'p',
            scheduledDate: DateTime(2026, 12, 1),
          ),
          plan: plan,
          repository: repository,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'validates settings and passes session weight to timer without rewriting targets',
    (tester) async {
      final repository = _Repository();
      await mount(tester, repository);
      await tester.enterText(find.byType(TextFormField).at(1), '-1');
      await tester.tap(find.widgetWithText(FilledButton, '開始訓練'));
      await tester.pumpAndSettle();
      expect(repository.saved, isNull);
      expect(find.text('請填寫 0–3600 秒，或留空'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), '45');
      await tester.enterText(find.byType(TextFormField).at(1), '60');
      await tester.tap(find.widgetWithText(FilledButton, '開始訓練'));
      await tester.pumpAndSettle();
      expect(repository.saved!['press']!.weightKg, 45);
      expect(repository.saved!['press']!.restSeconds, 60);
      expect(repository.execution!.movements.single.targetWeightKg, 50);
      expect(find.text('開始第 1 組'), findsOneWidget);
      expect(find.textContaining('本次重量：45.0 kg'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('計劃對比'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed loading has a working retry without missing-controller errors',
    (tester) async {
      final repository = _Repository()..failLoad = true;
      await mount(tester, repository);
      expect(find.text('重試'), findsOneWidget);
      expect(tester.takeException(), isNull);
      repository.failLoad = false;
      await tester.tap(find.text('重試'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
