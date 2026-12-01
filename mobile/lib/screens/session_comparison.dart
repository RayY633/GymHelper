import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../domain/training_execution.dart';

class SessionComparison extends StatelessWidget {
  const SessionComparison({required this.execution, super.key});
  final WorkoutExecution execution;

  @override
  Widget build(BuildContext context) {
    final finished = execution.movements
        .expand((movement) => movement.sets)
        .where((set) => set.endedAt != null)
        .toList();
    final planned = execution.movements.fold(
      0,
      (total, movement) => total + movement.plannedSets,
    );
    final measured = finished
        .where((set) => set.weightKg != null && set.actualReps != null)
        .toList();
    final volume = measured.fold(
      0.0,
      (total, set) => total + set.weightKg! * set.actualReps!,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr("計劃與實際"),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ),
            Text(tr("{0}/{1} 組", [finished.length, planned])),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          measured.isEmpty
              ? tr("負荷量尚未記錄")
              : tr("已記錄負荷量 {0} kg·次", [_number(volume)]),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          tr("重量／次數完整 {0}/{1} 組", [measured.length, finished.length]),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        ...execution.movements.map((movement) => _movement(context, movement)),
      ],
    );
  }

  Widget _movement(BuildContext context, ExecutedMovement movement) {
    final sets = movement.sets.where((set) => set.endedAt != null).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(movement.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            tr("原訂 {0} 組 × {1} 次", [movement.plannedSets, movement.targetReps]),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Text(
            tr("目標重量 {0} · 組間休息 {1}", [
              movement.targetWeightKg == null
                  ? tr("未設定")
                  : '${_number(movement.targetWeightKg!)} kg',
              movement.targetRestSeconds == null
                  ? tr("未設定")
                  : tr("{0} 秒", [movement.targetRestSeconds]),
            ]),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (sets.isEmpty)
            Text(tr("尚無已完成組"))
          else
            ...sets.map((set) {
              final rest = set.restDuration;
              final restLabel = rest != null
                  ? tr("{0} 秒", [rest.inSeconds])
                  : set.restStartedAt != null
                  ? tr("休息中")
                  : tr("不適用");
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 24),
                  Text(
                    tr("第 {0} 組{1}", [
                      set.setNumber,
                      set.isWarmup ? tr(" · 熱身") : '',
                    ]),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _ComparisonValue(
                          label: tr("實際重量"),
                          value: set.weightKg == null
                              ? tr("未記錄")
                              : '${_number(set.weightKg!)} kg',
                          difference: _difference(
                            set.weightKg,
                            movement.targetWeightKg,
                            'kg',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ComparisonValue(
                          label: tr("實際次數"),
                          value: set.actualReps == null
                              ? tr("未記錄")
                              : tr("{0} 次", [set.actualReps]),
                          difference: _difference(
                            set.actualReps,
                            movement.targetReps,
                            tr("次"),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ComparisonValue(
                          label: tr("組後休息"),
                          value: restLabel,
                          difference: rest == null
                              ? null
                              : _difference(
                                  rest.inSeconds,
                                  movement.targetRestSeconds,
                                  tr("秒"),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }

  String? _difference(num? actual, num? target, String unit) {
    if (actual == null) return null;
    if (target == null) return tr("未設定目標");
    final delta = actual - target;
    return delta == 0
        ? tr("符合計劃")
        : '${delta > 0 ? '+' : ''}${_number(delta)} $unit';
  }

  String _number(num value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

class _ComparisonValue extends StatelessWidget {
  const _ComparisonValue({
    required this.label,
    required this.value,
    this.difference,
  });
  final String label;
  final String value;
  final String? difference;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      if (difference != null)
        Text(difference!, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
