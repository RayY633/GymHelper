import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../domain/training_cycle.dart';
import '../domain/training_plan.dart';

class TrainingDashboard extends StatelessWidget {
  const TrainingDashboard({
    required this.date,
    required this.plans,
    required this.entries,
    required this.cycles,
    required this.trainingContent,
    required this.onDateSelected,
    required this.onPlans,
    required this.onProfile,
    required this.onTrends,
    super.key,
  });

  final DateTime date;
  final List<TrainingPlan> plans;
  final List<CycleEntry> entries;
  final List<TrainingCycle> cycles;
  final Widget trainingContent;
  final ValueChanged<DateTime> onDateSelected;
  final VoidCallback onPlans;
  final VoidCallback onProfile;
  final VoidCallback onTrends;

  static const _lime = Color(0xFFBCDF75);
  static const _yellow = Color(0xFFF0C663);
  static const _cyan = Color(0xFF78C9DB);
  static const _muted = Color(0xFF979DA5);
  static const _panel = Color(0xFF272B31);
  static const _days = ['一', '二', '三', '四', '五', '六', '日'];

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) onDateSelected(picked);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          IconButton.filledTonal(
            tooltip: tr("我的紀錄"),
            onPressed: onProfile,
            icon: const Icon(Icons.person_outline),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: tr("前一天"),
                  onPressed: !date.isAfter(DateTime(2000))
                      ? null
                      : () => onDateSelected(
                          DateTime(date.year, date.month, date.day - 1),
                        ),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: () => _pickDate(context),
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: Text(
                      tr("週{0}，{1}月{2}日", [
                        tr(_days[date.weekday - 1]),
                        date.month,
                        date.day,
                      ]),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr("後一天"),
                  onPressed: !date.isBefore(DateTime(2100))
                      ? null
                      : () => onDateSelected(
                          DateTime(date.year, date.month, date.day + 1),
                        ),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 24),
      if (plans.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              IconButton.outlined(
                tooltip: tr("新增計劃"),
                onPressed: onPlans,
                iconSize: 36,
                icon: const Icon(Icons.add),
              ),
              const SizedBox(height: 12),
              Text(tr("尚未建立訓練計劃"), style: TextStyle(color: _muted)),
            ],
          ),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final width = ((constraints.maxWidth - 16) / 3).clamp(84.0, 240.0);
            return SizedBox(
              height: 164,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: plans.length,
                separatorBuilder: (_, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final plan = plans[index];
                  final scheduled = entries
                      .where((entry) => entry.planId == plan.id)
                      .toList();
                  final complete =
                      scheduled.isNotEmpty &&
                      scheduled.every((entry) => entry.completed);
                  final label = scheduled.isEmpty
                      ? tr("未安排")
                      : complete
                      ? tr("已完成")
                      : tr("未完成");
                  final color = complete
                      ? _lime
                      : scheduled.isEmpty
                      ? _muted
                      : [_cyan, _yellow, _cyan][index % 3];
                  return SizedBox(
                    width: width,
                    child: Semantics(
                      label: '${plan.name}，$label',
                      child: Column(
                        children: [
                          Container(
                            width: 82,
                            height: 82,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: color, width: 4),
                            ),
                            child: Icon(
                              complete ? Icons.check : Icons.close,
                              color: color,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Tooltip(
                            message: plan.name,
                            child: Text(
                              plan.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            style: TextStyle(color: color, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      const SizedBox(height: 16),
      trainingContent,
      const SizedBox(height: 24),
      _weekOverview(context),
      const SizedBox(height: 12),
      TextButton.icon(
        onPressed: onTrends,
        icon: const Icon(Icons.insights, size: 18),
        label: Text(tr("查看分析")),
      ),
    ],
  );

  Widget _weekOverview(BuildContext context) {
    final monday = DateTime(date.year, date.month, date.day - date.weekday + 1);
    final allEntries = cycles.expand((cycle) => cycle.entries).toList();
    final completedDays = List.generate(7, (index) {
      final day = DateTime(monday.year, monday.month, monday.day + index);
      final scheduled = allEntries.where(
        (entry) => DateUtils.isSameDay(entry.scheduledDate, day),
      );
      return scheduled.isNotEmpty &&
          scheduled.every((entry) => entry.completed);
    });
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr("本週概覽"),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                tr("{0} / 7 天", [completedDays.where((done) => done).length]),
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: List.generate(7, (index) {
              final day = DateTime(
                monday.year,
                monday.month,
                monday.day + index,
              );
              final scheduled = allEntries.where(
                (entry) => DateUtils.isSameDay(entry.scheduledDate, day),
              );
              final complete = completedDays[index];
              final selected = DateUtils.isSameDay(day, date);
              final status = complete
                  ? tr("已完成")
                  : scheduled.isEmpty
                  ? tr("未安排")
                  : tr("未完成");
              final color = complete
                  ? _lime
                  : scheduled.isNotEmpty
                  ? _yellow
                  : const Color(0xFF454A51);
              return Expanded(
                child: Semantics(
                  label: tr("{0}月{1}日，{2}", [day.month, day.day, status]),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => onDateSelected(day),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          Text(
                            tr("週{0}", [tr(_days[index])]),
                            style: TextStyle(
                              fontSize: 11,
                              color: selected ? Colors.white : _muted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                              border: selected
                                  ? Border.all(color: Colors.white, width: 1.5)
                                  : null,
                            ),
                            child: complete
                                ? const Icon(
                                    Icons.check,
                                    size: 17,
                                    color: Color(0xFF222720),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${day.day}',
                            style: const TextStyle(color: _muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}
