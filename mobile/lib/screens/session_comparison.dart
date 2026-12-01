import 'package:flutter/material.dart';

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
            const Expanded(
              child: Text(
                '計劃與實際',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ),
            Text('${finished.length}/$planned 組'),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          measured.isEmpty ? '負荷量尚未記錄' : '已記錄負荷量 ${_number(volume)} kg·次',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          '重量／次數完整 ${measured.length}/${finished.length} 組',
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
            '原訂 ${movement.plannedSets} 組 × ${movement.targetReps} 次',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Text(
            '目標重量 ${movement.targetWeightKg == null ? '未設定' : '${_number(movement.targetWeightKg!)} kg'} · '
            '組間休息 ${movement.targetRestSeconds == null ? '未設定' : '${movement.targetRestSeconds} 秒'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          if (sets.isEmpty)
            const Text('尚無已完成組')
          else
            ...sets.map((set) {
              final rest = set.restDuration;
              final restLabel = rest != null
                  ? '${rest.inSeconds} 秒'
                  : set.restStartedAt != null
                  ? '休息中'
                  : '不適用';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 24),
                  Text(
                    '第 ${set.setNumber} 組${set.isWarmup ? ' · 熱身' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _ComparisonValue(
                          label: '實際重量',
                          value: set.weightKg == null
                              ? '未記錄'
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
                          label: '實際次數',
                          value: set.actualReps == null
                              ? '未記錄'
                              : '${set.actualReps} 次',
                          difference: _difference(
                            set.actualReps,
                            movement.targetReps,
                            '次',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ComparisonValue(
                          label: '組後休息',
                          value: restLabel,
                          difference: rest == null
                              ? null
                              : _difference(
                                  rest.inSeconds,
                                  movement.targetRestSeconds,
                                  '秒',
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
    if (target == null) return '未設定目標';
    final delta = actual - target;
    return delta == 0
        ? '符合計劃'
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
