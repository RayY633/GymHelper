import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/domain/training_analytics.dart';
import 'package:gymhelper/domain/training_load.dart';
import 'package:gymhelper/screens/weekly_load_chart.dart';

void main() {
  test(
    'rolling calendar windows include rest days and discard expired sets',
    () {
      final report = TrainingLoadReport(
        range: TrainingDateRange(
          start: DateTime(2026, 11, 30),
          end: DateTime(2026, 12, 6),
        ),
        days: const [],
        lookbackDays: [
          TrainingLoadDay(date: DateTime(2026, 11, 29), hardSets: 5),
          TrainingLoadDay(date: DateTime(2026, 11, 20), hardSets: 100),
        ],
      );
      expect(report.rollingWeeks.map((point) => point.hardSets), [
        5,
        5,
        5,
        5,
        5,
        5,
        0,
      ]);
      expect(report.hardSets, 0);
      expect(report.peakSevenDayHardSets, 5);
    },
  );

  testWidgets(
    'single selected day uses a one-day window and keeps weekly threshold separate',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeeklyLoadChart(
              report: TrainingLoadReport(
                range: TrainingDateRange(
                  start: DateTime(2026, 11, 30),
                  end: DateTime(2026, 11, 30),
                ),
                days: [
                  TrainingLoadDay(
                    date: DateTime(2026, 11, 30),
                    hardSets: 1,
                    unknownSets: 1,
                  ),
                ],
                weeklySetLimit: 2,
                lookbackDays: [
                  TrainingLoadDay(
                    date: DateTime(2026, 11, 29),
                    hardSets: 3,
                    unknownSets: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('至少 1 組'), findsOneWidget);
      expect(find.text('超出個人上限 1 組'), findsNothing);
      expect(find.text('11/30 · 近 1 天高努力組'), findsOneWidget);
      expect(find.textContaining('此日期的近 1 天另有 1 組'), findsOneWidget);
      final chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.extraLinesData.horizontalLines, isEmpty);
      expect(find.byType(LineChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a date changes the displayed weekly value', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: WeeklyLoadChart(
              report: TrainingLoadReport(
                range: TrainingDateRange(
                  start: DateTime(2026, 11, 30),
                  end: DateTime(2026, 12, 2),
                ),
                days: [
                  TrainingLoadDay(date: DateTime(2026, 11, 30), hardSets: 1),
                  TrainingLoadDay(date: DateTime(2026, 12, 2), hardSets: 3),
                ],
                weeklySetLimit: 2,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4 組'), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final data = chart.data;
    final spot = TouchLineBarSpot(
      data.lineBarsData.first,
      0,
      data.lineBarsData.first.spots.first,
      0,
    );
    data.lineTouchData.touchCallback!(
      FlTapDownEvent(TapDownDetails()),
      LineTouchResponse(
        touchLocation: Offset.zero,
        touchChartCoordinate: Offset.zero,
        lineBarSpots: [spot],
      ),
    );
    await tester.pump();
    expect(find.text('1 組'), findsOneWidget);
    expect(find.text('11/30 · 近 3 天高努力組'), findsOneWidget);
  });

  test(
    '14-day period counts its full lookback independently of weekly limits',
    () {
      final report = TrainingLoadReport(
        range: TrainingDateRange(
          start: DateTime(2026, 11, 30),
          end: DateTime(2026, 12, 13),
        ),
        days: [TrainingLoadDay(date: DateTime(2026, 11, 30), hardSets: 2)],
        lookbackDays: [
          TrainingLoadDay(date: DateTime(2026, 11, 18), hardSets: 3),
          TrainingLoadDay(date: DateTime(2026, 11, 16), hardSets: 100),
        ],
        weeklySetLimit: 2,
      );
      expect(report.periodDays, 14);
      expect(report.rollingPeriod.map((point) => point.hardSets).take(3), [
        5,
        5,
        2,
      ]);
      expect(report.rollingPeriod.last.hardSets, 2);
      expect(report.peakSevenDayHardSets, 2);
      expect(report.limitExceeded, isFalse);
    },
  );

  testWidgets('changing range updates caption, labels and chart values', (
    tester,
  ) async {
    Future<void> mount(int length) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeeklyLoadChart(
            report: TrainingLoadReport(
              range: TrainingDateRange(
                start: DateTime(2026, 11, 30),
                end: DateTime(2026, 11, 30 + length - 1),
              ),
              days: const [],
              lookbackDays: [
                TrainingLoadDay(date: DateTime(2026, 11, 18), hardSets: 3),
              ],
            ),
          ),
        ),
      ),
    );
    await mount(7);
    await tester.pumpAndSettle();
    expect(find.text('各點為當日與前 6 天的已記錄高努力組數。'), findsOneWidget);
    await mount(14);
    await tester.pumpAndSettle();
    expect(find.text('各點為當日與前 13 天的已記錄高努力組數。'), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.first.spots.first.y, 3);
    expect(chart.data.lineBarsData.first.spots.length, 14);
    await mount(1);
    await tester.pumpAndSettle();
    expect(find.text('各點為當日的已記錄高努力組數。'), findsOneWidget);
    expect(find.text('11/30 · 近 1 天高努力組'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
