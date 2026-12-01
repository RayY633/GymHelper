import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../data/training_execution_repository.dart';
import '../domain/training_cycle.dart';
import '../domain/training_execution.dart';
import '../domain/training_plan.dart';
import 'exercise_timer_screen.dart';
import 'session_comparison.dart';

enum _SessionView { training, comparison }

class TrainingSessionScreen extends StatefulWidget {
  const TrainingSessionScreen({
    required this.calendarEntry,
    required this.plan,
    required this.repository,
    this.initialExerciseId,
    super.key,
  });
  final CycleEntry calendarEntry;
  final TrainingPlan plan;
  final TrainingExecutionRepository repository;
  final String? initialExerciseId;

  @override
  State<TrainingSessionScreen> createState() => _TrainingSessionScreenState();
}

class _TrainingSessionScreenState extends State<TrainingSessionScreen> {
  WorkoutExecution? _execution;
  final _form = GlobalKey<FormState>();
  final _drafts = <String, _MovementDraft>{};
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  String? _error;
  _SessionView _view = _SessionView.training;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final execution = await widget.repository.getForCalendarEntry(
        widget.calendarEntry.id,
      );
      if (!mounted) return;
      if (execution == null) {
        for (final exercise in widget.plan.exercises) {
          _drafts.putIfAbsent(
            exercise.id,
            () => _MovementDraft(exercise.weightKg, exercise.restSeconds),
          );
        }
      } else {
        for (final movement in execution.movements) {
          final draft = _drafts.putIfAbsent(
            movement.planExerciseId,
            () =>
                _MovementDraft(movement.workingWeightKg, movement.restSeconds),
          );
          draft.weight.text = movement.workingWeightKg?.toString() ?? '';
          draft.rest.text = movement.restSeconds?.toString() ?? '';
        }
      }
      setState(() {
        _execution = execution;
        _loading = false;
        _loadFailed = false;
        _error = null;
        if (execution?.isCompleted == true) _view = _SessionView.comparison;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error = tr("無法載入訓練：{0}", [error]);
        });
      }
    }
  }

  Map<String, MovementTrainingSettings> _settings() => {
    for (final entry in _drafts.entries)
      if (_execution?.movements
              .where((movement) => movement.planExerciseId == entry.key)
              .firstOrNull
              ?.status !=
          'completed')
        entry.key: MovementTrainingSettings(
          weightKg: double.tryParse(entry.value.weight.text.trim()),
          restSeconds: int.tryParse(entry.value.rest.text.trim()),
        ),
  };

  Future<bool> _saveSettings() async {
    if (!_form.currentState!.validate()) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final execution = await widget.repository.prepareSession(
        calendarEntry: widget.calendarEntry,
        plan: widget.plan,
        settings: _settings(),
      );
      if (!mounted) return false;
      setState(() => _execution = execution);
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = tr("無法開始訓練：{0}", [error]));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin() async {
    if (_busy || !await _saveSettings() || !mounted) return;
    final candidates = _execution!.movements
        .where((movement) => movement.status != 'completed')
        .toList();
    final first =
        candidates
            .where(
              (movement) =>
                  movement.status == 'active' || movement.status == 'resting',
            )
            .firstOrNull ??
        candidates
            .where(
              (movement) => movement.planExerciseId == widget.initialExerciseId,
            )
            .firstOrNull ??
        candidates.firstOrNull;
    if (first != null) await _openMovement(first, save: false);
  }

  Future<void> _openMovement(
    ExecutedMovement movement, {
    bool save = true,
  }) async {
    if (_busy || save && !await _saveSettings() || !mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => ExerciseTimerScreen(
          calendarEntry: widget.calendarEntry,
          plan: widget.plan,
          exercise: TrainingPlanExercise(
            id: movement.planExerciseId,
            name: movement.name,
            bodyParts: movement.bodyParts,
            sets: movement.plannedSets,
            reps: movement.targetReps,
            weightKg: movement.targetWeightKg,
            restSeconds: movement.targetRestSeconds,
          ),
          executionRepository: widget.repository,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final execution = _execution;
    final completed = execution?.isCompleted == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          completed
              ? tr("訓練完成")
              : execution == null
              ? tr("開始訓練")
              : tr("訓練進行中"),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? tr("無法載入訓練")),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      child: Text(tr("重試")),
                    ),
                  ],
                ),
              ),
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.plan.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${widget.calendarEntry.scheduledDate.year}/${widget.calendarEntry.scheduledDate.month}/${widget.calendarEntry.scheduledDate.day}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 20),
                      if (execution != null) ...[
                        SegmentedButton<_SessionView>(
                          segments: [
                            ButtonSegment(
                              value: _SessionView.training,
                              label: Text(tr("訓練")),
                            ),
                            ButtonSegment(
                              value: _SessionView.comparison,
                              label: Text(tr("計劃對比")),
                            ),
                          ],
                          selected: {_view},
                          onSelectionChanged: (value) =>
                              setState(() => _view = value.single),
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (execution == null && widget.calendarEntry.completed)
                        Text(tr("此計劃已完成，但沒有可對比的逐組紀錄"))
                      else if (_view == _SessionView.comparison &&
                          execution != null)
                        SessionComparison(execution: execution)
                      else
                        Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._movementCards(),
                              const SizedBox(height: 16),
                              if (!completed && !widget.calendarEntry.completed)
                                FilledButton.icon(
                                  onPressed: _busy ? null : _begin,
                                  icon: Icon(
                                    execution == null
                                        ? Icons.play_arrow
                                        : Icons.play_circle_outline,
                                  ),
                                  label: Text(
                                    _busy
                                        ? tr("儲存中")
                                        : execution == null
                                        ? tr("開始訓練")
                                        : tr("繼續訓練"),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  List<Widget> _movementCards() {
    final execution = _execution;
    final movements =
        execution?.movements ??
        [
          for (final exercise in widget.plan.exercises)
            ExecutedMovement(
              id: exercise.id,
              planExerciseId: exercise.id,
              name: exercise.name,
              plannedSets: exercise.sets,
              targetReps: exercise.reps,
              position: exercise.position,
              status: 'pending',
              sets: const [],
              targetWeightKg: exercise.weightKg,
              targetRestSeconds: exercise.restSeconds,
              bodyParts: exercise.bodyParts,
            ),
        ];
    final busy = movements
        .where(
          (movement) =>
              movement.status == 'active' || movement.status == 'resting',
        )
        .firstOrNull;
    return [
      for (final movement in movements)
        Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      movement.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (movement.status == 'completed')
                    const Icon(Icons.check_circle, color: Color(0xFFBCDF75)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                tr("計劃 {0} 組 × {1} 次 · {2} · {3}", [
                  movement.plannedSets,
                  movement.targetReps,
                  movement.targetWeightKg == null
                      ? tr("重量未設定")
                      : '${movement.targetWeightKg} kg',
                  movement.targetRestSeconds == null
                      ? tr("休息未設定")
                      : tr("休息 {0} 秒", [movement.targetRestSeconds]),
                ]),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (movement.status != 'completed') ...[
                TextFormField(
                  controller: _drafts[movement.planExerciseId]!.weight,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: tr("本次使用重量（kg，可留空）")),
                  validator: (text) {
                    if (text == null || text.trim().isEmpty) return null;
                    final value = double.tryParse(text.trim());
                    return value == null ||
                            !value.isFinite ||
                            value < 0 ||
                            value > 2000
                        ? tr("請填寫 0–2000 kg，或留空")
                        : null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _drafts[movement.planExerciseId]!.rest,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr("本次組間休息（秒，可留空）")),
                  validator: (text) {
                    if (text == null || text.trim().isEmpty) return null;
                    final value = int.tryParse(text.trim());
                    return value == null || value < 0 || value > 3600
                        ? tr("請填寫 0–3600 秒，或留空")
                        : null;
                  },
                ),
                if (execution != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy || busy != null && busy.id != movement.id
                        ? null
                        : () => _openMovement(movement),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(
                      movement.status == 'pending' ? tr("開始動作") : tr("繼續動作"),
                    ),
                  ),
                ],
              ] else
                Text(
                  tr("已完成 {0} 組", [
                    movement.sets.where((set) => set.endedAt != null).length,
                  ]),
                ),
              const SizedBox(height: 12),
              const Divider(),
            ],
          ),
        ),
    ];
  }
}

class _MovementDraft {
  _MovementDraft(double? weight, int? rest)
    : weight = TextEditingController(text: weight?.toString() ?? ''),
      rest = TextEditingController(text: rest?.toString() ?? '');
  final TextEditingController weight;
  final TextEditingController rest;
  void dispose() {
    weight.dispose();
    rest.dispose();
  }
}
