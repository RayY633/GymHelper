import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/training_analytics_repository.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:gymhelper/domain/training_load.dart';
import 'package:gymhelper/data/training_load_repository.dart';
import 'package:gymhelper/screens/analytics_screen.dart';

void main() {
  testWidgets(
    'plan selection scopes the chart, summaries and muscle totals together',
    (tester) async {
      final load = _ScopedLoadRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: AnalyticsScreen(
            repository: _MultiPlanAnalyticsRepository(),
            loadRepository: load,
            today: DateTime(2026, 10, 4),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(load.planIds.last, isNull);
      expect(find.text('設定週組數上限'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Push').last);
      await tester.pumpAndSettle();
      expect(load.planIds.last, 'a');
      expect(find.text('Push · 全部肌肉群負荷'), findsOneWidget);
      expect(find.text('設定週組數上限'), findsNothing);
      expect(find.text('週上限以全部計劃合計比較'), findsWidgets);
      expect(find.text('Pull'), findsNothing);
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('chest').last);
      await tester.pumpAndSettle();
      expect(load.muscles.last, 'chest');
      expect(load.planIds.last, 'a');
      expect(find.text('Push · chest負荷'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('已完成 1 組 · 1 場訓練'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('已完成 1 組 · 1 場訓練'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 1500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byType(DropdownButtonFormField<String>).first,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部計劃').last);
      await tester.pumpAndSettle();
      expect(load.planIds.last, isNull);
      expect(load.muscles.last, 'chest');
      expect(find.text('設定週組數上限'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'shows weekly totals and changes the selected muscle on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _AnalyticsRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: AnalyticsScreen(
            repository: repository,
            loadRepository: _LoadRepository(),
            today: DateTime(2026, 10, 4),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.ranges.single.start, DateTime(2026, 9, 28));
      expect(find.text('全部訓練負荷'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('chest').last);
      await tester.pumpAndSettle();
      expect(find.text('chest負荷'), findsOneWidget);

      await tester.ensureVisible(
        find.byType(DropdownButtonFormField<String>).last,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('triceps').last);
      await tester.pumpAndSettle();
      expect(find.text('triceps負荷'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('組數摘要'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('組數摘要'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('組數摘要'));
      await tester.pumpAndSettle();
      expect(find.text('2 組'), findsOneWidget);
      expect(find.text('20 次'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom date range opens a picker and applies the selected period',
    (tester) async {
      final repository = _AnalyticsRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: AnalyticsScreen(
            repository: repository,
            loadRepository: _LoadRepository(),
            today: DateTime(2026, 10, 4),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('自訂期間'));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.text('套用'));
      await tester.pumpAndSettle();
      expect(repository.ranges.length, 2);
      expect(find.byTooltip('選擇日期'), findsOneWidget);
      await tester.tap(find.text('最近七天'));
      await tester.pumpAndSettle();
      expect(repository.ranges.length, 3);
      expect(find.byTooltip('選擇日期'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed load can be retried', (tester) async {
    final repository = _AnalyticsRepository()..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: AnalyticsScreen(
          repository: repository,
          loadRepository: _LoadRepository(),
          today: DateTime(2026, 10, 4),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('無法載入訓練統計'), findsOneWidget);
    repository.fail = false;
    await tester.tap(find.byTooltip('重試'));
    await tester.pumpAndSettle();
    expect(find.text('全部訓練負荷'), findsOneWidget);
  });
}

class _MultiPlanAnalyticsRepository extends TrainingAnalyticsRepository {
  @override
  Future<TrainingAnalytics> getSummary(TrainingDateRange range) async =>
      const TrainingAnalytics(
        total: TrainingMetrics(completedSets: 3, sessions: 3),
        byMuscle: {
          'chest': TrainingMetrics(completedSets: 1, sessions: 1),
          'back': TrainingMetrics(completedSets: 2, sessions: 2),
        },
        byPlan: {
          'a': TrainingPlanAnalytics(
            id: 'a',
            name: 'Push',
            total: TrainingMetrics(
              completedSets: 1,
              sessions: 1,
              measuredSets: 1,
              volume: 100,
            ),
            byMuscle: {
              'chest': TrainingMetrics(
                completedSets: 1,
                sessions: 1,
                measuredSets: 1,
                volume: 100,
              ),
            },
            scheduled: 2,
            completedScheduled: 1,
          ),
          'b': TrainingPlanAnalytics(
            id: 'b',
            name: 'Pull',
            total: TrainingMetrics(completedSets: 2, sessions: 2),
            byMuscle: {'back': TrainingMetrics(completedSets: 2, sessions: 2)},
            scheduled: 3,
            completedScheduled: 2,
          ),
        },
      );
}

class _ScopedLoadRepository extends TrainingLoadRepository {
  final planIds = <String?>[];
  final muscles = <String?>[];
  @override
  Future<TrainingLoadReport> getReport(
    TrainingDateRange range, {
    String? muscle,
    String? planId,
  }) async {
    planIds.add(planId);
    muscles.add(muscle);
    return TrainingLoadReport(
      range: range,
      days: [
        TrainingLoadDay(
          date: range.end,
          sets: planId == null ? 3 : 1,
          hardSets: planId == null ? 3 : 1,
        ),
      ],
      weeklySetLimit: planId == null ? 2 : null,
    );
  }
}

class _AnalyticsRepository extends TrainingAnalyticsRepository {
  final ranges = <TrainingDateRange>[];
  bool fail = false;

  @override
  Future<TrainingAnalytics> getSummary(TrainingDateRange range) async {
    ranges.add(range);
    if (fail) throw StateError('Unavailable');
    return const TrainingAnalytics(
      total: TrainingMetrics(completedSets: 4, targetReps: 40, sessions: 2),
      byMuscle: {
        'chest': TrainingMetrics(completedSets: 3, targetReps: 32, sessions: 1),
        'triceps': TrainingMetrics(
          completedSets: 2,
          targetReps: 20,
          sessions: 1,
        ),
      },
    );
  }
}

class _LoadRepository extends TrainingLoadRepository {
  @override
  Future<TrainingLoadReport> getReport(
    TrainingDateRange range, {
    String? muscle,
    String? planId,
  }) async => TrainingLoadReport(range: range, days: const []);
}
