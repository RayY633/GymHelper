import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../domain/training_load.dart';

class WeeklyLoadChart extends StatefulWidget {
  const WeeklyLoadChart({required this.report, this.limitNotice, super.key});
  final TrainingLoadReport report;
  final String? limitNotice;

  @override
  State<WeeklyLoadChart> createState() => _WeeklyLoadChartState();
}

class _WeeklyLoadChartState extends State<WeeklyLoadChart> {
  int? _selected;
  static const _green = Color(0xFFBCDF75);
  static const _yellow = Color(0xFFF0C663);
  static const _gray = Color(0xFF979DA5);

  @override
  void didUpdateWidget(covariant WeeklyLoadChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final windowDays = report.periodDays;
    final points = report.rollingPeriod;
    final hasIncompletePoints = points.any((point) => point.unknownSets > 0);
    final selected = points[_selected ?? points.length - 1];
    final limit = windowDays == 7 ? report.weeklySetLimit : null;
    final exceeded = limit != null && selected.hardSets > limit;
    final color = exceeded
        ? _yellow
        : selected.unknownSets > 0
        ? _gray
        : _green;
    final peak = points.fold(
      0,
      (maximum, point) => math.max(maximum, point.hardSets),
    );
    final maxY = math.max(
      4.0,
      (math.max(peak, limit ?? 0) * 1.25).ceilToDouble(),
    );
    final interval = math.max(1.0, (maxY / 4).ceilToDouble());
    final spots = [
      for (var index = 0; index < points.length; index++)
        FlSpot(index.toDouble(), points[index].hardSets.toDouble()),
    ];
    final warningSpots = limit == null
        ? <FlSpot>[]
        : _aboveLimit(spots, limit.toDouble());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr("{0}/{1} · 近 {2} 天高努力組", [
                      selected.date.month,
                      selected.date.day,
                      windowDays,
                    ]),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr("{0}{1} 組", [
                      selected.unknownSets > 0 ? tr("至少 ") : '',
                      selected.hardSets,
                    ]),
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            Icon(
              exceeded ? Icons.warning_amber_rounded : Icons.insights_outlined,
              color: color,
              size: 28,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          widget.limitNotice ??
              (exceeded
                  ? tr("超出個人上限 {0} 組", [selected.hardSets - limit])
                  : windowDays != 7
                  ? tr("依所選 {0} 天統計；週上限另以 7 天比較", [windowDays])
                  : limit == null
                  ? tr("未設定個人上限")
                  : tr("個人上限 {0} 組", [limit])),
          style: TextStyle(color: exceeded ? _yellow : _gray, fontSize: 12),
        ),
        const SizedBox(height: 18),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: tr("近 {0} 天高努力組數曲線；最高 {1} 組{2}。{3}", [
            windowDays,
            peak,
            limit == null ? '' : tr("，自訂週上限 {0} 組", [limit]),
            hasIncompletePoints ? tr("含努力程度未知紀錄。") : '',
          ]),
          child: SizedBox(
            height: 240,
            child: LineChart(
              LineChartData(
                minX: points.length == 1 ? -0.5 : 0,
                maxX: points.length == 1 ? 0.5 : points.length - 1.0,
                minY: 0,
                maxY: maxY,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: interval,
                  getDrawingHorizontalLine: (_) =>
                      const FlLine(color: Color(0x223F454C), strokeWidth: 1),
                ),
                rangeAnnotations: RangeAnnotations(
                  horizontalRangeAnnotations: [
                    if (limit != null)
                      HorizontalRangeAnnotation(
                        y1: limit.toDouble(),
                        y2: maxY,
                        color: _yellow.withValues(alpha: 0.07),
                      ),
                  ],
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (limit != null)
                      HorizontalLine(
                        y: limit.toDouble(),
                        color: _yellow.withValues(alpha: 0.8),
                        strokeWidth: 1.5,
                        dashArray: [5, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topLeft,
                          style: const TextStyle(color: _yellow, fontSize: 10),
                          labelResolver: (_) => tr("自訂上限 {0} 組", [limit]),
                        ),
                      ),
                  ],
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: interval,
                      reservedSize: 32,
                      getTitlesWidget: (value, meta) => Text(
                        value.toStringAsFixed(0),
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      minIncluded: points.length != 1,
                      maxIncluded: points.length != 1,
                      interval: math.max(
                        1.0,
                        ((points.length - 1) / 5).ceilToDouble(),
                      ),
                      reservedSize: 30,
                      getTitlesWidget: (value, meta) {
                        if (value != value.roundToDouble() ||
                            value < 0 ||
                            value >= points.length) {
                          return const SizedBox.shrink();
                        }
                        final date = points[value.toInt()].date;
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            '${date.month}/${date.day}',
                            style: const TextStyle(fontSize: 10),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchCallback: (event, response) {
                    if (!event.isInterestedForInteractions ||
                        response?.lineBarSpots == null) {
                      return;
                    }
                    final primary = response!.lineBarSpots!
                        .where((spot) => spot.barIndex == 0)
                        .firstOrNull;
                    if (primary != null && _selected != primary.spotIndex) {
                      setState(() => _selected = primary.spotIndex);
                    }
                  },
                  touchTooltipData: LineTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    maxContentWidth: 180,
                    getTooltipItems: (spots) => spots.map((spot) {
                      if (spot.barIndex != 0) return null;
                      final point = points[spot.spotIndex];
                      final over = limit != null && point.hardSets > limit;
                      return LineTooltipItem(
                        tr("{0}/{1}\n近 {2} 天 {3}{4} 高努力組{5}{6}", [
                          point.date.month,
                          point.date.day,
                          windowDays,
                          point.unknownSets > 0 ? tr("至少 ") : '',
                          point.hardSets,
                          point.unknownSets == 0
                              ? ''
                              : tr("\n{0} 組努力程度未知", [point.unknownSets]),
                          over
                              ? tr("\n超出自訂上限 {0} 組", [point.hardSets - limit])
                              : '',
                        ]),
                        TextStyle(
                          color: over ? _yellow : Colors.white,
                          fontSize: 12,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    color: _green,
                    barWidth: 2.5,
                    isCurved: false,
                    belowBarData: BarAreaData(
                      show: true,
                      color: _green.withValues(alpha: 0.06),
                    ),
                    dotData: FlDotData(
                      show: points.length <= 31,
                      getDotPainter: (spot, percent, bar, index) =>
                          FlDotCirclePainter(
                            radius:
                                _selected == index ||
                                    (limit != null && spot.y > limit)
                                ? 4.5
                                : 3,
                            color: limit != null && spot.y > limit
                                ? _yellow
                                : points[index].unknownSets > 0
                                ? _gray
                                : _green,
                            strokeWidth: 1.5,
                            strokeColor: const Color(0xFF191C21),
                          ),
                    ),
                  ),
                  if (warningSpots.isNotEmpty)
                    LineChartBarData(
                      spots: warningSpots,
                      color: _yellow,
                      barWidth: 3,
                      dotData: const FlDotData(show: false),
                      isCurved: false,
                    ),
                ],
              ),
              duration: Duration.zero,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _key(_green, tr("已記錄高努力組")),
            if (limit != null) _key(_yellow, tr("超出自訂上限")),
            if (hasIncompletePoints) _key(_gray, tr("含待補紀錄")),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          selected.unknownSets > 0
              ? tr("此日期的近 {0} 天另有 {1} 組努力程度未知，曲線為已知組數下限。", [
                  windowDays,
                  selected.unknownSets,
                ])
              : windowDays == 1
              ? tr("各點為當日的已記錄高努力組數。")
              : tr("各點為當日與前 {0} 天的已記錄高努力組數。", [windowDays - 1]),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _key(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, color: color),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );

  List<FlSpot> _aboveLimit(List<FlSpot> spots, double limit) {
    final result = <FlSpot>[];
    if (spots.first.y > limit) result.add(spots.first);
    for (var index = 1; index < spots.length; index++) {
      final before = spots[index - 1];
      final after = spots[index];
      final beforeOver = before.y > limit;
      final afterOver = after.y > limit;
      if (beforeOver != afterOver) {
        final x =
            before.x +
            (limit - before.y) / (after.y - before.y) * (after.x - before.x);
        result.add(FlSpot(x, limit));
      }
      if (afterOver) {
        result.add(after);
      } else if (beforeOver) {
        result.add(FlSpot.nullSpot);
      }
    }
    if (result.isNotEmpty && result.last.isNull()) result.removeLast();
    return result;
  }
}
