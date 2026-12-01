import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../data/training_load_repository.dart';
import '../domain/training_analytics.dart';
import '../domain/training_load.dart';
import 'weekly_load_chart.dart';

enum _LoadUnit { volume, sets, weekly }

class TrainingLoadPanel extends StatefulWidget {
  const TrainingLoadPanel({
    required this.range,
    this.muscle,
    this.planId,
    this.planName,
    this.repository,
    super.key,
  });
  final TrainingDateRange range;
  final String? muscle;
  final String? planId;
  final String? planName;
  final TrainingLoadRepository? repository;

  @override
  State<TrainingLoadPanel> createState() => _TrainingLoadPanelState();
}

class _TrainingLoadPanelState extends State<TrainingLoadPanel> {
  late final _repository = widget.repository ?? TrainingLoadRepository();
  TrainingLoadReport? _report;
  _LoadUnit _unit = _LoadUnit.weekly;
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TrainingLoadPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range ||
        oldWidget.muscle != widget.muscle ||
        oldWidget.planId != widget.planId) {
      _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await _repository.getReport(
        widget.range,
        muscle: widget.muscle,
        planId: widget.planId,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = tr("無法載入負荷圖表");
        _loading = false;
      });
    }
  }

  Future<void> _editLimit() async {
    var input = _report?.weeklySetLimit?.toString() ?? '';
    final form = GlobalKey<FormState>();
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("{0}組數上限", [widget.muscle ?? tr("全部訓練")])),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: input,
            onChanged: (value) => input = value,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr("每 7 天高努力工作組")),
            validator: (text) {
              final value = int.tryParse(text ?? '');
              return value == null || value < 1 || value > 100
                  ? tr("請填寫 1 至 100 組")
                  : null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 0),
            child: Text(tr("移除上限")),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr("取消")),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, int.parse(input));
              }
            },
            child: Text(tr("儲存")),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      await _repository.saveWeeklySetLimit(
        widget.muscle,
        result == 0 ? null : result,
      );
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("無法儲存組數上限"))));
      }
    }
  }

  void _showDefinitions() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr("負荷與有效量參考")),
      content: SingleChildScrollView(
        child: Text(
          tr(
            "負荷量 = 每組外加重量 × 實際次數的合計，並非力學作功或肌肉張力。不同動作、器械與動作幅度不宜直接比較。\n\n高努力工作組：已記錄實際次數大於 0、非熱身且 RIR 0–3 的組。本圖使用此分類作為有效量參考；這不是精確的增肌劑量，RIR 大於 3 也不代表無效。未記錄的數據不會自動補成計劃值。\n\n每組對標記的肌肉群各計入一次；主動肌與協同肌未區分，肌肉群數字不能相加當成總量。\n\n週上限由你設定，不是研究訂出的安全界線。圖表無法診斷過度訓練，也不能證明恢復充分。若疲勞、疼痛或表現下降持續，應調整訓練並尋求合資格專業人士評估。\n\n研究：ACSM 2026（10.1249/MSS.0000000000003897）；Robinson 2024（10.1007/s40279-024-02069-2）；Refalo 2024（10.1080/02640414.2024.2321021）；Meeusen 2013（10.1249/MSS.0b013e318279a10a）。",
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr("關閉")),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.planName == null
                    ? tr("{0}負荷", [widget.muscle ?? tr("全部訓練")])
                    : tr('{0} · {1}負荷', [
                        widget.planName,
                        widget.muscle ?? tr('全部肌肉群'),
                      ]),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: tr("統計定義與研究"),
              onPressed: _showDefinitions,
              icon: const Icon(Icons.info_outline, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.planId == null)
          FilledButton(
            onPressed: report == null || _loading ? null : _editLimit,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFBCDF75),
              foregroundColor: const Color(0xFF191D21),
              minimumSize: const Size.fromHeight(56),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(tr("設定週組數上限")),
          )
        else
          Text(
            tr('個人週上限以全部計劃的合計判斷；請切換至全部計劃查看。'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 16),
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (_error != null)
          Row(
            children: [
              Expanded(child: Text(_error!)),
              IconButton(
                tooltip: tr("重試負荷圖表"),
                onPressed: _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          )
        else if (report != null) ...[
          SegmentedButton<_LoadUnit>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: _LoadUnit.volume, label: Text(tr("負荷量"))),
              ButtonSegment(value: _LoadUnit.sets, label: Text(tr("組數"))),
              ButtonSegment(
                value: _LoadUnit.weekly,
                label: Text(report.periodDays == 7 ? tr("週負荷") : tr("期間負荷")),
              ),
            ],
            selected: {_unit},
            onSelectionChanged: (value) => setState(() => _unit = value.single),
          ),
          const SizedBox(height: 16),
          if (_unit == _LoadUnit.weekly)
            WeeklyLoadChart(
              report: report,
              limitNotice: widget.planId == null ? null : tr('週上限以全部計劃合計比較'),
            )
          else ...[
            Text(
              _unit == _LoadUnit.volume
                  ? report.measuredSets == 0 && report.sets > 0
                        ? tr("負荷量待補")
                        : tr("{0} kg·次", [report.volume.toStringAsFixed(0)])
                  : tr("{0} 組", [report.sets]),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              tr("重量／實際次數完整 {0}/{1} 組", [report.measuredSets, report.sets]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (report.sets == 0)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text(tr("此期間沒有已完成組"))),
              )
            else if (_unit == _LoadUnit.volume && report.measuredSets == 0)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text(tr("重量或實際次數未記錄"))),
              )
            else
              _LoadChart(report: report, unit: _unit),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _Legend(color: Color(0xFFBCDF75), text: tr("高努力工作組")),
                _Legend(color: Color(0xFF78C9DB), text: tr("其他已記錄")),
                _Legend(color: Color(0xFF8B919A), text: tr("努力程度未知")),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr("有效量參考"),
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(tr("{0} 高努力組", [report.hardSets])),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr("所選期間 · 非熱身 · 實際次數 > 0 · RIR 0–3；{0} 組努力程度未知", [
              report.unknownSets,
            ]),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.planId != null
                      ? tr('週上限以全部計劃合計比較')
                      : report.limitExceeded
                      ? tr("超出自訂週組數上限")
                      : report.weeklySetLimit == null
                      ? tr("尚未設定週組數上限")
                      : report.hasIncompleteWeeks
                      ? tr("紀錄不完整，暫無法完整比較")
                      : tr("已記錄組數未超出自訂上限"),
                  style: TextStyle(
                    color: report.limitExceeded
                        ? const Color(0xFFF0C663)
                        : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Text(
            tr("區間內最高連續 7 天：{0} 高努力組{1}", [
              report.peakSevenDayHardSets,
              report.weeklySetLimit == null
                  ? ''
                  : tr(" / 上限 {0} 組", [report.weeklySetLimit]),
            ]),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            tr("過度訓練無法由訓練量單獨判定；未超出上限不代表恢復充分。"),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, color: color),
      const SizedBox(width: 6),
      Text(text, style: const TextStyle(fontSize: 11)),
    ],
  );
}

class _LoadChart extends StatelessWidget {
  const _LoadChart({required this.report, required this.unit});
  final TrainingLoadReport report;
  final _LoadUnit unit;

  @override
  Widget build(BuildContext context) {
    final count =
        calendarDayIndex(report.range.end) -
        calendarDayIndex(report.range.start) +
        1;
    final groupSize = (count / 14).ceil();
    final buckets = List.generate(
      (count / groupSize).ceil(),
      (index) => _Bucket(
        DateTime(
          report.range.start.year,
          report.range.start.month,
          report.range.start.day + index * groupSize,
        ),
      ),
    );
    for (final day in report.days) {
      final index =
          (calendarDayIndex(day.date) - calendarDayIndex(report.range.start)) ~/
          groupSize;
      if (index < 0 || index >= buckets.length) continue;
      final bucket = buckets[index];
      bucket.values[0] += unit == _LoadUnit.volume
          ? day.hardVolume
          : day.hardSets;
      bucket.values[1] += unit == _LoadUnit.volume
          ? day.otherVolume
          : day.otherSets;
      bucket.values[2] += unit == _LoadUnit.volume
          ? day.unknownVolume
          : day.unknownSets;
    }
    final rawMax = math.max(
      1.0,
      buckets.map((bucket) => bucket.total).reduce(math.max) * 1.25,
    );
    final maxY = unit == _LoadUnit.sets ? rawMax.ceilToDouble() : rawMax;
    final countInterval = unit == _LoadUnit.sets
        ? math.max(1.0, (maxY / 4).ceilToDouble())
        : null;
    return Semantics(
      label: tr("{0}{1}，共 {2} 組", [
        groupSize == 1 ? tr("每日") : tr("每 {0} 日", [groupSize]),
        unit == _LoadUnit.volume ? tr("外加負荷量") : tr("已完成組數"),
        report.sets,
      ]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (groupSize > 1)
            Text(
              tr("每 {0} 日合計", [groupSize]),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          SizedBox(
            height: 230,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: maxY,
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: countInterval,
                  getDrawingHorizontalLine: (_) =>
                      const FlLine(color: Color(0x223F454C), strokeWidth: 1),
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
                      reservedSize: 42,
                      interval: countInterval,
                      maxIncluded: unit == _LoadUnit.sets,
                      getTitlesWidget: (value, meta) => Text(
                        value >= 1000
                            ? '${(value / 1000).toStringAsFixed(1)}k'
                            : value.toStringAsFixed(
                                value == value.roundToDouble() ? 0 : 1,
                              ),
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      getTitlesWidget: (value, meta) {
                        final index = value.toInt();
                        if (index < 0 ||
                            index >= buckets.length ||
                            buckets.length > 7 && index.isOdd) {
                          return const SizedBox.shrink();
                        }
                        final date = buckets[index].date;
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
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final bucket = buckets[group.x];
                      final last = DateTime(
                        bucket.date.year,
                        bucket.date.month,
                        bucket.date.day + groupSize - 1,
                      );
                      final end = last.isAfter(report.range.end)
                          ? report.range.end
                          : last;
                      return BarTooltipItem(
                        tr("{0}/{1}{2}\n{3} {4}\n高努力 {5} {6}", [
                          bucket.date.month,
                          bucket.date.day,
                          groupSize == 1 ? '' : '–${end.month}/${end.day}',
                          bucket.total.toStringAsFixed(
                            unit == _LoadUnit.volume ? 1 : 0,
                          ),
                          unit == _LoadUnit.volume ? tr("kg·次") : tr("組"),
                          bucket.values[0].toStringAsFixed(0),
                          unit == _LoadUnit.volume ? tr("kg·次") : tr("組"),
                        ]),
                        const TextStyle(fontSize: 12, color: Colors.white),
                      );
                    },
                  ),
                ),
                barGroups: List.generate(buckets.length, (index) {
                  final bucket = buckets[index];
                  var from = 0.0;
                  const colors = [
                    Color(0xFFBCDF75),
                    Color(0xFF78C9DB),
                    Color(0xFF8B919A),
                  ];
                  final stacks = List.generate(3, (part) {
                    final start = from;
                    from += bucket.values[part];
                    return BarChartRodStackItem(start, from, colors[part]);
                  });
                  return BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: bucket.total,
                        rodStackItems: stacks,
                        width: buckets.length > 10 ? 9 : 18,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ],
                  );
                }),
              ),
              duration: Duration.zero,
            ),
          ),
        ],
      ),
    );
  }
}

class _Bucket {
  _Bucket(this.date);
  final DateTime date;
  final values = [0.0, 0.0, 0.0];
  double get total => values.reduce((a, b) => a + b);
}
