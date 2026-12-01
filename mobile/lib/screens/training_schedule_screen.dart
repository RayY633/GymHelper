import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../domain/training_cycle.dart';
import '../domain/training_plan.dart';
import '../domain/training_schedule.dart';
import '../l10n/app_language.dart';

enum ScheduleMode { dates, interval }

class TrainingScheduleScreen extends StatefulWidget {
  const TrainingScheduleScreen({
    required this.plans,
    required this.cycles,
    required this.initialDate,
    super.key,
  });
  final List<TrainingPlan> plans;
  final List<TrainingCycle> cycles;
  final DateTime initialDate;
  @override
  State<TrainingScheduleScreen> createState() => _TrainingScheduleScreenState();
}

class _TrainingScheduleScreenState extends State<TrainingScheduleScreen> {
  late String _cycleId;
  late String _planId;
  late DateTime _start, _end;
  final _selected = <DateTime>{};
  final _interval = TextEditingController(text: '2');
  final _message = TextEditingController();
  ScheduleMode _mode = ScheduleMode.dates;
  bool _remind = false;
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);
  String? _error;
  TrainingCycle get _cycle =>
      widget.cycles.firstWhere((cycle) => cycle.id == _cycleId);

  @override
  void initState() {
    super.initState();
    _planId = widget.plans.first.id;
    final date = calendarDate(widget.initialDate);
    _cycleId =
        (widget.cycles
                    .where(
                      (cycle) =>
                          !date.isBefore(cycle.startsOn) &&
                          !date.isAfter(cycle.endsOn),
                    )
                    .firstOrNull ??
                widget.cycles.first)
            .id;
    _resetDates();
  }

  void _resetDates() {
    final cycle = _cycle;
    final date = calendarDate(widget.initialDate);
    _start = date.isBefore(cycle.startsOn)
        ? calendarDate(cycle.startsOn)
        : date.isAfter(cycle.endsOn)
        ? calendarDate(cycle.endsOn)
        : date;
    _end = calendarDate(cycle.endsOn);
    _selected
      ..clear()
      ..add(_start);
    _error = null;
  }

  @override
  void dispose() {
    _interval.dispose();
    _message.dispose();
    super.dispose();
  }

  List<DateTime> get _dates {
    if (_mode == ScheduleMode.dates) return _selected.toList()..sort();
    return recurringTrainingDates(
      _start,
      _end,
      int.tryParse(_interval.text.trim()) ?? 0,
    );
  }

  Future<void> _pickBoundary(bool start) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _start : _end,
      firstDate: calendarDate(_cycle.startsOn),
      lastDate: calendarDate(_cycle.endsOn),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = calendarDate(picked);
        if (_end.isBefore(_start)) _end = _start;
      } else {
        _end = calendarDate(picked);
        if (_start.isAfter(_end)) _start = _end;
      }
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null && mounted) setState(() => _time = picked);
  }

  void _save() {
    try {
      final dates = _dates;
      if (dates.isEmpty) throw ArgumentError(tr('請選擇至少一天'));
      if (_remind &&
          (_message.text.trim().isEmpty || _message.text.trim().length > 200)) {
        throw ArgumentError(tr('請輸入提醒訊息'));
      }
      final existing = _cycle.entries
          .where((entry) => entry.planId == _planId)
          .map((entry) => calendarDate(entry.scheduledDate))
          .toSet();
      if (_cycle.entries.length +
              dates.where((date) => !existing.contains(date)).length >
          500) {
        throw ArgumentError(tr('每個週期最多可安排 500 筆'));
      }
      Navigator.pop(
        context,
        TrainingScheduleRequest(
          cycleId: _cycleId,
          planId: _planId,
          dates: dates,
          reminderTime: _remind
              ? '${_time.hour.toString().padLeft(2, '0')}:${_time.minute.toString().padLeft(2, '0')}'
              : null,
          reminderMessage: _remind ? _message.text.trim() : '',
        ),
      );
    } on ArgumentError catch (error) {
      setState(() => _error = error.message?.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    List<DateTime> dates = [];
    String? previewError;
    try {
      dates = _dates;
    } on ArgumentError catch (error) {
      previewError = error.message?.toString();
    }
    final occupied = _cycle.entries
        .where((entry) => entry.planId == _planId)
        .map((entry) => calendarDate(entry.scheduledDate))
        .toSet();
    final skipped = dates.where(occupied.contains).length;
    return Scaffold(
      appBar: AppBar(title: Text(tr('安排計劃'))),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _cycleId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('訓練週期')),
                  items: [
                    for (final cycle in widget.cycles)
                      DropdownMenuItem(
                        value: cycle.id,
                        child: Text(
                          cycle.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _cycleId = value;
                        _resetDates();
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  '${_date(_cycle.startsOn)} – ${_date(_cycle.endsOn)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _planId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('訓練計劃')),
                  items: [
                    for (final plan in widget.plans)
                      DropdownMenuItem(
                        value: plan.id,
                        child: Text(
                          plan.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _planId = value);
                  },
                ),
                const SizedBox(height: 20),
                SegmentedButton<ScheduleMode>(
                  segments: [
                    ButtonSegment(
                      value: ScheduleMode.dates,
                      label: Text(tr('選取日期')),
                    ),
                    ButtonSegment(
                      value: ScheduleMode.interval,
                      label: Text(tr('每隔幾天')),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (values) => setState(() {
                    _mode = values.single;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 16),
                if (_mode == ScheduleMode.interval) ...[
                  TextField(
                    controller: _interval,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('間隔天數'),
                      helperText: tr('每 2 天一次：例如 1 日、3 日、5 日。'),
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _pickBoundary(true),
                        child: Text('${tr('開始日期')} ${_date(_start)}'),
                      ),
                      OutlinedButton(
                        onPressed: () => _pickBoundary(false),
                        child: Text('${tr('結束日期')} ${_date(_end)}'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr('只安排所選起訖日期內的日子，不會延伸至下一個週期。'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else
                  Text(tr('點選日曆可選取多天，再點一次可取消選取。')),
                const SizedBox(height: 16),
                ScheduleCalendar(
                  key: ValueKey(_cycleId),
                  firstDate: calendarDate(_cycle.startsOn),
                  lastDate: calendarDate(_cycle.endsOn),
                  initialMonth: _start,
                  selectedDates: dates.toSet(),
                  scheduledDates: _cycle.entries
                      .map((entry) => calendarDate(entry.scheduledDate))
                      .toSet(),
                  onToggle: _mode == ScheduleMode.dates
                      ? (date) => setState(() {
                          _selected.contains(date)
                              ? _selected.remove(date)
                              : _selected.add(date);
                          _error = null;
                        })
                      : null,
                ),
                const SizedBox(height: 12),
                Text(
                  tr('圓點代表當日已有計劃，可再安排其他計劃。'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                Text(
                  tr('將新增 {0} 筆，略過 {1} 筆已有安排', [
                    dates.length - skipped,
                    skipped,
                  ]),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (dates.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final date in dates.take(12))
                        Chip(label: Text(_date(date))),
                      if (dates.length > 12)
                        Chip(label: Text(tr('另有 {0} 天', [dates.length - 12]))),
                    ],
                  ),
                const SizedBox(height: 8),
                Text(
                  tr('同一週期、同一計劃、同一天的既有安排會略過；既有訓練紀錄不會變更。'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!kIsWeb)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('設定提醒')),
                    value: _remind,
                    onChanged: (value) => setState(() => _remind = value),
                  ),
                if (_remind) ...[
                  TextButton(
                    onPressed: _pickTime,
                    child: Text('${tr('提醒時間')} ${_time.format(context)}'),
                  ),
                  TextField(
                    controller: _message,
                    maxLength: 200,
                    decoration: InputDecoration(labelText: tr('提醒訊息')),
                  ),
                ],
                if (_error != null || previewError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _error ?? previewError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: previewError == null ? _save : null,
                  icon: const Icon(Icons.event_available),
                  label: Text(tr('加入日曆')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _date(DateTime date) =>
      '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
}

class ScheduleCalendar extends StatefulWidget {
  const ScheduleCalendar({
    required this.firstDate,
    required this.lastDate,
    required this.initialMonth,
    required this.selectedDates,
    required this.scheduledDates,
    this.onToggle,
    super.key,
  });
  final DateTime firstDate, lastDate, initialMonth;
  final Set<DateTime> selectedDates, scheduledDates;
  final ValueChanged<DateTime>? onToggle;
  @override
  State<ScheduleCalendar> createState() => _ScheduleCalendarState();
}

class _ScheduleCalendarState extends State<ScheduleCalendar> {
  late DateTime _month = DateTime(
    widget.initialMonth.year,
    widget.initialMonth.month,
  );
  @override
  void didUpdateWidget(covariant ScheduleCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMonth != widget.initialMonth) {
      _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final first = DateTime(widget.firstDate.year, widget.firstDate.month);
    final last = DateTime(widget.lastDate.year, widget.lastDate.month);
    final count = DateUtils.getDaysInMonth(_month.year, _month.month);
    final offset = _month.weekday - 1;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: tr('上一個月'),
              onPressed: _month.isAfter(first)
                  ? () => setState(
                      () => _month = DateTime(_month.year, _month.month - 1),
                    )
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                local.formatMonthYear(_month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: tr('下一個月'),
              onPressed: _month.isBefore(last)
                  ? () => setState(
                      () => _month = DateTime(_month.year, _month.month + 1),
                    )
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (var weekday = 1; weekday <= 7; weekday++)
              Expanded(
                child: Text(
                  local.narrowWeekdays[weekday % 7],
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: ((offset + count + 6) ~/ 7) * 7,
          itemBuilder: (context, index) {
            final day = index - offset + 1;
            if (day < 1 || day > count) return const SizedBox.shrink();
            final date = DateTime(_month.year, _month.month, day);
            final enabled =
                !date.isBefore(widget.firstDate) &&
                !date.isAfter(widget.lastDate);
            final selected = widget.selectedDates.contains(date);
            final scheduled = widget.scheduledDates.contains(date);
            return Semantics(
              key: ValueKey(
                'schedule-day-${date.year}-${date.month}-${date.day}',
              ),
              button: true,
              selected: selected,
              enabled: enabled && widget.onToggle != null,
              label: local.formatFullDate(date),
              onTap: enabled && widget.onToggle != null
                  ? () => widget.onToggle!(date)
                  : null,
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: enabled && widget.onToggle != null
                      ? () => widget.onToggle!(date)
                      : null,
                  borderRadius: BorderRadius.circular(30),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? const Color(0xFFBCDF75) : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$day',
                          style: TextStyle(
                            fontWeight: selected ? FontWeight.w700 : null,
                            color: selected
                                ? const Color(0xFF191C21)
                                : enabled
                                ? null
                                : Theme.of(context).disabledColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: scheduled
                                ? (selected
                                      ? const Color(0xFF191C21)
                                      : const Color(0xFF78C9DB))
                                : Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
