import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/training_load_repository.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:gymhelper/domain/training_load.dart';
import 'package:gymhelper/screens/training_load_panel.dart';

void main() {
  testWidgets('missing measurements are not presented as zero real load', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TrainingLoadPanel(
              range: TrainingDateRange.lastSevenDays(DateTime(2026, 11, 30)),
              repository: _LoadRepository(unknown: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('負荷量'));
    await tester.pumpAndSettle();
    expect(find.text('負荷量待補'), findsOneWidget);
    expect(find.text('重量或實際次數未記錄'), findsOneWidget);
    expect(find.text('0 kg·次'), findsNothing);
  });
  testWidgets(
    'chart fits small screens and warns only about a personal limit',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: TrainingLoadPanel(
                  range: TrainingDateRange.lastSevenDays(
                    DateTime(2026, 11, 30),
                  ),
                  repository: _LoadRepository(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);
      final weekly = tester.widget<LineChart>(find.byType(LineChart));
      expect(weekly.data.extraLinesData.horizontalLines.single.y, 2);
      expect(
        weekly.data.rangeAnnotations.horizontalRangeAnnotations.single.y1,
        2,
      );
      expect(weekly.data.lineBarsData.length, 2);
      await tester.tap(find.text('負荷量'));
      await tester.pumpAndSettle();
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.text('1000 kg·次'), findsOneWidget);
      expect(find.text('超出自訂週組數上限'), findsOneWidget);
      expect(find.textContaining('無法由訓練量單獨判定'), findsOneWidget);
      await tester.tap(find.text('組數'));
      await tester.pumpAndSettle();
      expect(find.text('4 組'), findsOneWidget);
      await tester.tap(find.byTooltip('統計定義與研究'));
      await tester.pumpAndSettle();
      expect(find.text('負荷與有效量參考'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _LoadRepository extends TrainingLoadRepository {
  _LoadRepository({this.unknown = false});
  final bool unknown;
  @override
  Future<TrainingLoadReport> getReport(
    TrainingDateRange range, {
    String? muscle,
    String? planId,
  }) async => TrainingLoadReport(
    range: range,
    weeklySetLimit: 2,
    days: [
      if (unknown)
        TrainingLoadDay(date: range.end, sets: 4, unknownSets: 4)
      else
        TrainingLoadDay(
          date: range.end,
          sets: 4,
          measuredSets: 4,
          hardSets: 3,
          otherSets: 1,
          hardVolume: 800,
          otherVolume: 200,
        ),
    ],
  );
}
