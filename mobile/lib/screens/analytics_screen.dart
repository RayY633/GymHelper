import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/training_analytics_repository.dart';
import '../data/training_load_repository.dart';
import '../domain/training_analytics.dart';
import 'training_load_panel.dart';

enum _Period { week, custom }

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({
    this.repository,
    this.loadRepository,
    this.today,
    super.key,
  });

  final TrainingAnalyticsRepository? repository;
  final TrainingLoadRepository? loadRepository;
  final DateTime? today;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  late final _repository = widget.repository ?? TrainingAnalyticsRepository();
  late final _today = widget.today ?? DateTime.now();
  late TrainingDateRange _range = TrainingDateRange.lastSevenDays(_today);
  TrainingDateRange? _customRange;
  _Period _period = _Period.week;
  TrainingAnalytics? _analytics;
  String? _muscle;
  String? _error;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final analytics = await _repository.getSummary(_range);
      if (!mounted || request != _request) return;
      setState(() {
        _analytics = analytics;
        if (!analytics.byMuscle.containsKey(_muscle)) {
          _muscle = null;
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = '無法載入訓練統計';
        _loading = false;
      });
    }
  }

  Future<void> _pickRange() async {
    final previous = _customRange ?? _range;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: previous.start.isBefore(DateTime(2000))
          ? previous.start
          : DateTime(2000),
      lastDate: DateTime(_today.year, _today.month, _today.day),
      initialDateRange: DateTimeRange(start: previous.start, end: previous.end),
      helpText: '選擇訓練期間',
      saveText: '套用',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _period = _Period.custom;
      _range = TrainingDateRange(start: picked.start, end: picked.end);
      _customRange = _range;
    });
    await _load();
  }

  Future<void> _selectPeriod(Set<_Period> selection) async {
    final period = selection.single;
    if (period == _Period.custom) {
      if (_customRange == null) {
        await _pickRange();
        return;
      }
      setState(() {
        _period = period;
        _range = _customRange!;
      });
    } else {
      setState(() {
        _period = period;
        _range = TrainingDateRange.lastSevenDays(_today);
      });
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final analytics = _analytics;
    final horizontalPadding = math.max(
      20.0,
      (MediaQuery.sizeOf(context).width - 680) / 2,
    );
    final muscleMetrics = analytics?.byMuscle[_muscle];
    return Scaffold(
      appBar: AppBar(
        title: const Text('訓練統計'),
        actions: [
          IconButton(
            tooltip: '重新載入',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            16,
            horizontalPadding,
            32,
          ),
          children: [
            SegmentedButton<_Period>(
              segments: const [
                ButtonSegment(value: _Period.week, label: Text('最近七天')),
                ButtonSegment(value: _Period.custom, label: Text('自訂期間')),
              ],
              selected: {_period},
              onSelectionChanged: _selectPeriod,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_formatDate(_range.start)} ~ ${_formatDate(_range.end)}',
                  ),
                ),
                if (_period == _Period.custom)
                  IconButton(
                    tooltip: '選擇日期',
                    onPressed: _pickRange,
                    icon: const Icon(Icons.date_range_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Column(
                children: [
                  Text(_error!),
                  IconButton(
                    tooltip: '重試',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              )
            else if (analytics != null) ...[
              DropdownButtonFormField<String>(
                key: ValueKey(_muscle),
                initialValue: _muscle,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '肌肉群'),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('全部訓練'),
                  ),
                  ...analytics.byMuscle.keys.map(
                    (name) => DropdownMenuItem(
                      value: name,
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() => _muscle = value),
              ),
              const SizedBox(height: 16),
              TrainingLoadPanel(
                range: _range,
                muscle: _muscle,
                repository: widget.loadRepository,
              ),
              const SizedBox(height: 24),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('組數摘要'),
                children: [
                  Text(
                    _muscle ?? '全部訓練',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  _MetricsList(metrics: muscleMetrics ?? analytics.total),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) =>
      '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
}

class _MetricsList extends StatelessWidget {
  const _MetricsList({required this.metrics});

  final TrainingMetrics metrics;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _MetricRow(label: '已完成組數', value: '${metrics.completedSets} 組'),
      _MetricRow(label: '計劃次數合計', value: '${metrics.targetReps} 次'),
      _MetricRow(label: '訓練場次', value: '${metrics.sessions} 場'),
    ],
  );
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 12),
            Text(value, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
      const Divider(height: 1),
    ],
  );
}
