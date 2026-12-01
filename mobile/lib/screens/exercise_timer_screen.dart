import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../data/training_execution_repository.dart';
import '../domain/training_cycle.dart';
import '../domain/training_execution.dart';
import '../domain/training_plan.dart';
import 'set_log_sheet.dart';

class ExerciseTimerScreen extends StatefulWidget {
  const ExerciseTimerScreen({
    required this.calendarEntry,
    required this.plan,
    required this.exercise,
    required this.executionRepository,
    super.key,
  });

  final CycleEntry calendarEntry;
  final TrainingPlan plan;
  final TrainingPlanExercise exercise;
  final TrainingExecutionRepository executionRepository;

  @override
  State<ExerciseTimerScreen> createState() => _ExerciseTimerScreenState();
}

class _ExerciseTimerScreenState extends State<ExerciseTimerScreen> {
  WorkoutExecution? _execution;
  Timer? _ticker;
  DateTime _now = DateTime.now();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final execution = await widget.executionRepository.getForCalendarEntry(
        widget.calendarEntry.id,
      );
      if (!mounted) return;
      setState(() {
        _execution = execution;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  ExecutedMovement? get _movement {
    final execution = _execution;
    if (execution == null) return null;
    for (final movement in execution.movements) {
      if (movement.planExerciseId == widget.exercise.id) return movement;
    }
    return null;
  }

  ExerciseSetRecord? get _lastSet {
    final sets = _movement?.sets;
    return sets == null || sets.isEmpty ? null : sets.last;
  }

  String get _status => _movement?.status ?? 'pending';

  bool get _resting => _status == 'resting';

  bool get _active => _status == 'active';

  Duration get _elapsed {
    final anchor = _active ? _lastSet?.startedAt : _lastSet?.restStartedAt;
    if (anchor == null) return Duration.zero;
    final elapsed = _now.difference(anchor);
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  Future<void> _startSet() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final execution = await widget.executionRepository.startSet(
        calendarEntry: widget.calendarEntry,
        plan: widget.plan,
        planExerciseId: widget.exercise.id,
      );
      if (mounted) setState(() => _execution = execution);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishSet() async {
    if (_busy) return;
    final finishedAt = DateTime.now();
    setState(() => _busy = true);
    final measurements = await showModalBottomSheet<SetMeasurements>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SetLogSheet(
        targetReps: _movement?.targetReps ?? widget.exercise.reps,
        initialWeightKg: _movement?.workingWeightKg,
      ),
    );
    if (!mounted) return;
    if (measurements == null) {
      setState(() => _busy = false);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final transition = await widget.executionRepository.finishCurrentSet(
        widget.calendarEntry.id,
        weightKg: measurements.weightKg,
        actualReps: measurements.actualReps,
        rir: measurements.rir,
        isWarmup: measurements.isWarmup,
        finishedAt: finishedAt,
      );
      if (!mounted) return;
      if (transition.movementCompleted) {
        Navigator.pop(context, true);
        return;
      }
      setState(() => _execution = transition.execution);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final movement = _movement;
    final setNumber = _lastSet?.setNumber ?? 0;
    final plannedSets = movement?.plannedSets ?? widget.exercise.sets;
    final targetReps = movement?.targetReps ?? widget.exercise.reps;
    final isComplete = _status == 'completed';
    return Scaffold(
      appBar: AppBar(title: Text(widget.plan.name)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.exercise.name,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr("{0}  ·  {1} 組 × {2} 次", [
                        widget.exercise.bodyParts.join(tr('、')),
                        plannedSets,
                        targetReps,
                      ]),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 48),
                    Text(
                      isComplete
                          ? tr("動作完成")
                          : _resting
                          ? tr("休息時間")
                          : _active
                          ? tr("第 {0} 組進行中", [setNumber])
                          : tr("準備開始"),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isComplete ? '✓' : _formatDuration(_elapsed),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.displayLarge?.copyWith(
                        fontFeatures: const [],
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFBCDF75),
                      ),
                    ),
                    if (_resting)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          tr("第 {0} 組 / {1} 組", [setNumber + 1, plannedSets]),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (_resting && movement?.restSeconds != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _elapsed.inSeconds < movement!.restSeconds!
                            ? tr("本次目標 {0} 秒 · 剩餘 {1} 秒", [
                                movement.restSeconds,
                                movement.restSeconds! - _elapsed.inSeconds,
                              ])
                            : tr("本次目標 {0} 秒 · 已超出 {1} 秒", [
                                movement.restSeconds,
                                _elapsed.inSeconds - movement.restSeconds!,
                              ]),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _elapsed.inSeconds >= movement.restSeconds!
                              ? const Color(0xFFF0C663)
                              : null,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      tr("本次重量：{0}\n結束每組時確認使用重量與實際次數；休息會計時至下一組開始。", [
                        movement?.workingWeightKg == null
                            ? tr("未設定")
                            : '${movement!.workingWeightKg} kg',
                      ]),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    if (_active)
                      FilledButton.icon(
                        onPressed: _busy ? null : _finishSet,
                        icon: const Icon(Icons.stop_circle_outlined),
                        label: Text(tr("結束本組")),
                      )
                    else if (!isComplete)
                      FilledButton.icon(
                        onPressed: _busy ? null : _startSet,
                        icon: const Icon(Icons.play_arrow),
                        label: Text(
                          _resting
                              ? tr("開始第 {0} 組", [setNumber + 1])
                              : tr("開始第 1 組"),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
