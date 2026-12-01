import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../data/training_cycle_repository.dart';
import '../data/training_execution_repository.dart';
import '../data/training_plan_repository.dart';
import '../data/workout_repository.dart';
import '../data/data_transfer_repository.dart';
import '../data/data_transfer_files.dart';
import '../data/training_csv.dart';
import '../domain/training_cycle.dart';
import '../domain/training_execution.dart';
import '../domain/training_plan.dart';
import 'analytics_screen.dart';
import 'training_session_screen.dart';
import 'training_dashboard.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _planRepository = TrainingPlanRepository();
  final _cycleRepository = TrainingCycleRepository();
  final _executionRepository = TrainingExecutionRepository();
  final _workoutRepository = WorkoutRepository(
    baseUrl: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://127.0.0.1:8080',
    ),
  );
  List<TrainingPlan> _plans = [];
  List<TrainingCycle> _cycles = [];
  List<CycleEntry> _calendarEntries = [];
  List<_TodayItem> _todayItems = [];
  DateTime _selectedDate = _dateOnly(DateTime.now());
  bool _loading = true;
  bool _syncing = false;
  bool _transferring = false;
  int _languageSelectionRevision = 0;
  final _dataTransfer = DataTransferRepository();
  final _transferFiles = DataTransferFiles();
  int _tab = 0;
  int _loadRequest = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _workoutRepository.close();
    super.dispose();
  }

  Future<void> _sync() async {
    if (_syncing || _transferring) return;
    setState(() => _syncing = true);
    try {
      final count = await _workoutRepository.syncPending();
      _showMessage(tr("已同步 {0} 筆資料", [count]));
    } catch (error) {
      _showMessage(tr("同步失敗，資料已保留在本機：{0}", [error]));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _importData() async {
    if (_transferring || _syncing) return;
    setState(() => _transferring = true);
    try {
      final document = await _transferFiles.pickCsv();
      if (document == null || !mounted) return;
      if (document.count == 0) {
        _showMessage(tr("CSV 沒有可載入的資料"));
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr("載入資料")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr("將合併以下資料。相同紀錄會略過；同一 ID 的內容若不同，整份檔案將停止載入，不會覆寫本機資料。")),
                const SizedBox(height: 16),
                for (final spec in specs)
                  if (document.tables[spec.table]!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        tr("{0}：{1} 筆", [
                          tr(spec.label),
                          document.tables[spec.table]!.length,
                        ]),
                      ),
                    ),
                const SizedBox(height: 12),
                Text(tr("提醒設定會保留；載入不會自動啟用通知。")),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("取消")),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr("載入")),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final result = await _dataTransfer.importCsv(document);
      if (!mounted) return;
      await _reload();
      // Rebuild the active analytics screen after importing new records.
      if (mounted) setState(() => _analyticsRevision++);
      _showMessage(
        tr("已載入 {0} 筆，略過 {1} 筆重複資料", [result.inserted, result.skipped]),
      );
    } on FormatException catch (error) {
      _showMessage(tr("載入失敗：{0}", [error.message]));
    } catch (_) {
      _showMessage(tr("載入失敗，請確認 CSV 格式與資料關聯；本機資料未變更"));
    } finally {
      if (mounted) setState(() => _transferring = false);
    }
  }

  Future<void> _exportData() async {
    if (_transferring || _syncing) return;
    setState(() => _transferring = true);
    try {
      final csv = await _dataTransfer.exportCsv();
      if (await _transferFiles.saveCsv(csv)) {
        _showMessage(tr("CSV 已匯出，包含全部本機資料與欄位說明"));
      }
    } catch (_) {
      _showMessage(tr("無法匯出 CSV，請再試一次"));
    } finally {
      if (mounted) setState(() => _transferring = false);
    }
  }

  int _analyticsRevision = 0;

  Future<void> _reload() async {
    final request = ++_loadRequest;
    final selectedDate = _selectedDate;
    try {
      final plans = await _planRepository.getAll();
      final cycles = await _cycleRepository.getAll();
      final planById = {for (final plan in plans) plan.id: plan};
      final todayEntries = await _cycleRepository.getForDate(selectedDate);
      final todayItems = <_TodayItem>[];
      for (final entry in todayEntries) {
        todayItems.add(
          _TodayItem(
            entry: entry,
            plan: planById[entry.planId],
            execution: await _executionRepository.getForCalendarEntry(entry.id),
          ),
        );
      }
      if (!mounted || request != _loadRequest) return;
      setState(() {
        _plans = plans;
        _cycles = cycles;
        _todayItems = todayItems;
        _calendarEntries = todayEntries;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _loadRequest) return;
      setState(() => _loading = false);
      _showMessage(tr("載入資料失敗：{0}", [error]));
    }
  }

  Future<void> _createPlan() async {
    final plan = await showModalBottomSheet<TrainingPlan>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const _PlanEditorSheet(),
    );
    if (plan == null) return;
    try {
      await _planRepository.save(plan);
      await _reload();
      _showMessage(tr("訓練計劃已保存"));
    } catch (error) {
      _showMessage(tr("無法保存計劃：{0}", [error]));
    }
  }

  Future<void> _createCycle() async {
    final cycle = await showDialog<TrainingCycle>(
      context: context,
      builder: (context) => const _CycleEditorDialog(),
    );
    if (cycle == null) return;
    try {
      await _cycleRepository.save(cycle);
      await _reload();
      _showMessage(tr("訓練週期已建立"));
    } catch (error) {
      _showMessage(tr("無法建立週期：{0}", [error]));
    }
  }

  Future<void> _assignPlanToDate() async {
    final eligibleCycles = _cycles
        .where((cycle) {
          final date = _dateOnly(_selectedDate);
          return !date.isBefore(_dateOnly(cycle.startsOn)) &&
              !date.isAfter(_dateOnly(cycle.endsOn));
        })
        .toList(growable: false);
    if (_plans.isEmpty || eligibleCycles.isEmpty) {
      _showMessage(_plans.isEmpty ? tr("請先建立訓練計劃") : tr("選定日期沒有涵蓋中的週期，請先建立週期"));
      return;
    }
    final selection = await showDialog<_ScheduleSelection>(
      context: context,
      builder: (context) => _ScheduleDialog(
        plans: _plans,
        cycles: eligibleCycles,
        date: _selectedDate,
      ),
    );
    if (selection == null) return;
    final cycle = eligibleCycles.firstWhere(
      (item) => item.id == selection.cycleId,
    );
    final entry = CycleEntry(
      planId: selection.planId,
      scheduledDate: _selectedDate,
      reminderTime: selection.reminderTime,
      reminderMessage: selection.reminderMessage,
    );
    try {
      await _cycleRepository.save(
        TrainingCycle(
          id: cycle.id,
          name: cycle.name,
          startsOn: cycle.startsOn,
          endsOn: cycle.endsOn,
          entries: [...cycle.entries, entry],
        ),
      );
      await _reload();
      _showMessage(tr("已加入日曆"));
    } catch (error) {
      _showMessage(tr("無法加入日曆：{0}", [error]));
    }
  }

  Future<void> _selectCalendarDate(DateTime date) async {
    setState(() {
      _selectedDate = _dateOnly(date);
      _loading = true;
    });
    await _reload();
  }

  Future<void> _openExercise(
    _TodayItem item, [
    TrainingPlanExercise? exercise,
  ]) async {
    final plan = item.plan;
    if (plan == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => TrainingSessionScreen(
          calendarEntry: item.entry,
          plan: plan,
          initialExerciseId: exercise?.id,
          repository: _executionRepository,
        ),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _openAnalytics() async {
    setState(() => _tab = 2);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _tab == 2
          ? null
          : AppBar(
              title: const FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'GymHelper',
                  style: TextStyle(fontSize: 25, fontWeight: FontWeight.w400),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: _transferring || _syncing ? null : _importData,
                  child: Text(tr("載入資料")),
                ),
                TextButton(
                  onPressed: _transferring || _syncing ? null : _exportData,
                  child: Text(tr("匯出資料")),
                ),
                const SizedBox(width: 8),
              ],
            ),
      body: IndexedStack(
        index: _tab,
        children: [
          _loading
              ? const Center(child: CircularProgressIndicator())
              : _scrollContent([
                  TrainingDashboard(
                    date: _selectedDate,
                    plans: _plans,
                    entries: _calendarEntries,
                    cycles: _cycles,
                    trainingContent: _buildTodaySection(),
                    onDateSelected: _selectCalendarDate,
                    onPlans: () => setState(() => _tab = 1),
                    onProfile: () => setState(() => _tab = 3),
                    onTrends: _openAnalytics,
                  ),
                ]),
          _scrollContent([
            _buildPlanSection(),
            const SizedBox(height: 28),
            _buildCycleSection(),
          ]),
          _tab == 2
              ? AnalyticsScreen(key: ValueKey(_analyticsRevision))
              : const SizedBox.shrink(),
          _scrollContent([_buildProfile()]),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: tr("首頁"),
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment),
            label: tr("計劃"),
          ),
          NavigationDestination(icon: Icon(Icons.show_chart), label: tr("趨勢")),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: tr("我的"),
          ),
        ],
      ),
    );
  }

  Widget _scrollContent(List<Widget> children) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: children,
        ),
      ),
    ),
  );

  Widget _buildProfile() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 24),
      const CircleAvatar(
        radius: 34,
        child: Icon(Icons.person_outline, size: 34),
      ),
      const SizedBox(height: 16),
      Text(
        tr("我的訓練"),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Text(
        tr("本機紀錄"),
        textAlign: TextAlign.center,
        style: TextStyle(color: Color(0xFF979DA5)),
      ),
      const SizedBox(height: 32),
      DropdownButtonFormField<AppLanguage>(
        key: ValueKey((
          LanguageController.instance.language,
          _languageSelectionRevision,
        )),
        initialValue: LanguageController.instance.language,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('語言')),
        items: [
          for (final language in AppLanguage.values)
            DropdownMenuItem(value: language, child: Text(language.nativeName)),
        ],
        onChanged: (language) async {
          if (language == null) return;
          try {
            await LanguageController.instance.select(language);
          } catch (_) {
            _showMessage(tr('無法儲存語言設定'));
            if (mounted) setState(() => _languageSelectionRevision++);
          }
        },
      ),
      const SizedBox(height: 20),
      ListTile(
        leading: const Icon(Icons.assignment_outlined),
        title: Text(tr("訓練計劃")),
        trailing: Text('${_plans.length}'),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.calendar_month_outlined),
        title: Text(tr("訓練週期")),
        trailing: Text('${_cycles.length}'),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.check_circle_outline),
        title: Text(tr("已完成計劃")),
        trailing: Text(
          '${_cycles.expand((cycle) => cycle.entries).where((entry) => entry.completed).length}',
        ),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.sync),
        title: Text(_syncing ? tr("同步中") : tr("同步資料")),
        trailing: const Icon(Icons.chevron_right),
        onTap: _syncing || _transferring ? null : _sync,
      ),
    ],
  );

  Widget _buildPlanSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          number: '01',
          title: tr("訓練計劃"),
          trailing: FilledButton.icon(
            onPressed: _createPlan,
            icon: const Icon(Icons.add, size: 18),
            label: Text(tr("新增計劃")),
          ),
        ),
        const SizedBox(height: 8),
        if (_plans.isEmpty)
          _EmptyLine(text: tr("尚未建立計劃"))
        else
          ..._plans.map((plan) => _PlanListRow(plan: plan)),
      ],
    );
  }

  Widget _buildCycleSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          number: '02',
          title: tr("訓練週期"),
          trailing: OutlinedButton.icon(
            onPressed: _createCycle,
            icon: const Icon(Icons.add, size: 18),
            label: Text(tr("建立週期")),
          ),
        ),
        if (_cycles.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: _EmptyLine(text: tr("建立週期後即可安排日曆計劃")),
          )
        else ...[
          const SizedBox(height: 8),
          CalendarDatePicker(
            key: ValueKey(_selectedDate),
            initialDate: _selectedDate,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            onDateChanged: _selectCalendarDate,
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  _formatDate(_selectedDate),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              TextButton.icon(
                onPressed: _assignPlanToDate,
                icon: const Icon(Icons.event_available, size: 18),
                label: Text(tr("安排計劃")),
              ),
            ],
          ),
          if (_calendarEntries.isEmpty)
            _EmptyLine(text: tr("此日期沒有安排"))
          else
            ..._calendarEntries.map(
              (entry) => _CalendarEntryRow(
                entry: entry,
                plan: _planById(entry.planId),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildTodaySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                DateUtils.isSameDay(_selectedDate, DateTime.now())
                    ? tr("今日訓練")
                    : tr("當日訓練"),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              tr("{0} 項", [_todayItems.length]),
              style: const TextStyle(color: Color(0xFF979DA5), fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_todayItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              children: [
                const Icon(Icons.event_note_outlined, color: Color(0xFF979DA5)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr("當日沒有安排訓練"),
                    style: TextStyle(color: Color(0xFF979DA5)),
                  ),
                ),
                IconButton(
                  tooltip: tr("安排計劃"),
                  onPressed: () => setState(() => _tab = 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          )
        else
          ..._todayItems.map(_buildTodayPlan),
      ],
    );
  }

  Widget _buildTodayPlan(_TodayItem item) {
    final plan = item.plan;
    if (plan == null) {
      return _EmptyLine(text: tr("找不到計劃：{0}", [item.entry.planId]));
    }
    final complete = item.entry.completed;
    final exercises =
        item.execution?.movements
            .map(
              (movement) => TrainingPlanExercise(
                id: movement.planExerciseId,
                name: movement.name,
                bodyParts: movement.bodyParts,
                sets: movement.plannedSets,
                reps: movement.targetReps,
                weightKg: movement.targetWeightKg,
                restSeconds: movement.targetRestSeconds,
              ),
            )
            .toList() ??
        plan.exercises;
    return Card(
      margin: const EdgeInsets.only(top: 10),
      elevation: 0,
      color: const Color(0xFF272B31),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        childrenPadding: const EdgeInsets.only(left: 8, bottom: 8),
        initiallyExpanded: true,
        leading: Icon(
          complete ? Icons.check_circle : Icons.fitness_center,
          color: complete ? const Color(0xFFBCDF75) : const Color(0xFFF0C663),
        ),
        title: Text(plan.name),
        subtitle: Text(
          tr("{0} 個動作{1}", [exercises.length, complete ? tr(" · 已完成") : '']),
        ),
        children: [
          ...exercises.map((exercise) => _buildMovementRow(item, exercise)),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () => _openExercise(item),
              icon: Icon(complete ? Icons.compare_arrows : Icons.play_arrow),
              label: Text(
                complete
                    ? tr("查看計劃對比")
                    : item.execution == null
                    ? tr("開始訓練")
                    : tr("繼續訓練"),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMovementRow(_TodayItem item, TrainingPlanExercise exercise) {
    final execution = item.execution;
    ExecutedMovement? recorded;
    if (execution != null) {
      for (final movement in execution.movements) {
        if (movement.planExerciseId == exercise.id) {
          recorded = movement;
          break;
        }
      }
    }
    ExecutedMovement? busyMovement;
    if (execution != null) {
      for (final movement in execution.movements) {
        if (movement.status == 'active' || movement.status == 'resting') {
          busyMovement = movement;
          break;
        }
      }
    }
    final isCurrent =
        recorded != null &&
        (recorded.status == 'active' || recorded.status == 'resting');
    final blocked = busyMovement != null && !isCurrent;
    final finished = recorded?.status == 'completed';
    final subtitle = tr("{0} 組 × {1} 次{2}", [
      recorded?.plannedSets ?? exercise.sets,
      recorded?.targetReps ?? exercise.reps,
      exercise.bodyParts.isEmpty
          ? ''
          : ' · ${exercise.bodyParts.join(tr('、'))}',
    ]);

    return ListTile(
      contentPadding: const EdgeInsets.only(left: 8, right: 4),
      dense: true,
      leading: Icon(
        finished ? Icons.check_circle : Icons.radio_button_unchecked,
        color: finished ? const Color(0xFFBCDF75) : const Color(0xFF979DA5),
        size: 20,
      ),
      title: Text(exercise.name),
      subtitle: Text(subtitle),
      trailing: finished
          ? Text(tr("完成"))
          : FilledButton.tonal(
              onPressed: item.entry.completed || blocked
                  ? null
                  : () => _openExercise(item, exercise),
              child: Text(
                isCurrent
                    ? recorded.status == 'resting'
                          ? tr("休息中")
                          : tr("計時中")
                    : blocked
                    ? tr("稍後")
                    : tr("開始"),
              ),
            ),
    );
  }

  TrainingPlan? _planById(String id) {
    for (final plan in _plans) {
      if (plan.id == id) return plan;
    }
    return null;
  }
}

class _TodayItem {
  const _TodayItem({
    required this.entry,
    required this.plan,
    required this.execution,
  });

  final CycleEntry entry;
  final TrainingPlan? plan;
  final WorkoutExecution? execution;
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.number,
    required this.title,
    this.trailing,
  });

  final String number;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          number,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: const Color(0xFF78C9DB),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class _PlanListRow extends StatelessWidget {
  const _PlanListRow({required this.plan});

  final TrainingPlan plan;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.view_list_outlined),
        title: Text(plan.name),
        subtitle: Text(tr("{0} 個訓練動作", [plan.exercises.length])),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              shrinkWrap: true,
              children: [
                Text(plan.name, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                ...plan.exercises.map(
                  (exercise) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(exercise.name),
                    subtitle: Text(
                      tr("{0} · {1} 組 × {2} 次", [
                        exercise.bodyParts.join(tr('、')),
                        exercise.sets,
                        exercise.reps,
                      ]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const Divider(height: 1),
    ],
  );
}

class _CalendarEntryRow extends StatelessWidget {
  const _CalendarEntryRow({required this.entry, required this.plan});

  final CycleEntry entry;
  final TrainingPlan? plan;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      entry.completed ? Icons.check_circle : Icons.event_note,
      color: entry.completed ? const Color(0xFFBCDF75) : null,
    ),
    title: Text(plan?.name ?? tr("訓練計劃")),
    subtitle: entry.reminderTime == null
        ? Text(entry.cycleName ?? '')
        : Text('${entry.reminderTime} · ${entry.reminderMessage}'),
    trailing: entry.completed ? Text(tr("完成")) : null,
  );
}

class _PlanEditorSheet extends StatefulWidget {
  const _PlanEditorSheet();

  @override
  State<_PlanEditorSheet> createState() => _PlanEditorSheetState();
}

class _PlanEditorSheetState extends State<_PlanEditorSheet> {
  final _nameController = TextEditingController();
  final List<_ExerciseDraft> _drafts = [_ExerciseDraft()];
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr("請輸入計劃名稱"));
      return;
    }
    final exercises = <TrainingPlanExercise>[];
    for (final draft in _drafts) {
      final exerciseName = draft.name.text.trim();
      final bodyParts = draft.bodyParts.text
          .split(RegExp(r'[,，、]'))
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList(growable: false);
      final sets = int.tryParse(draft.sets.text);
      final reps = int.tryParse(draft.reps.text);
      final weight = draft.weight.text.trim().isEmpty
          ? null
          : double.tryParse(draft.weight.text.trim());
      final rest = draft.rest.text.trim().isEmpty
          ? null
          : int.tryParse(draft.rest.text.trim());
      if (draft.weight.text.trim().isNotEmpty &&
              (weight == null ||
                  !weight.isFinite ||
                  weight < 0 ||
                  weight > 2000) ||
          draft.rest.text.trim().isNotEmpty &&
              (rest == null || rest < 0 || rest > 3600)) {
        setState(() => _error = tr("目標重量需為 0–2000 kg；組間休息需為 0–3600 秒，或留空"));
        return;
      }
      if (exerciseName.isEmpty ||
          bodyParts.isEmpty ||
          sets == null ||
          reps == null ||
          sets < 1 ||
          reps < 1) {
        setState(() => _error = tr("請完成每個動作的名稱、部位、組數和次數"));
        return;
      }
      exercises.add(
        TrainingPlanExercise(
          name: exerciseName,
          bodyParts: bodyParts,
          sets: sets,
          reps: reps,
          position: exercises.length,
          weightKg: weight,
          restSeconds: rest,
        ),
      );
    }
    Navigator.pop(context, TrainingPlan(name: name, exercises: exercises));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr("新增訓練計劃"), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(labelText: tr("計劃名稱")),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                children: [
                  ..._drafts.asMap().entries.map((item) {
                    final index = item.key;
                    final draft = item.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(tr("動作 {0}", [index + 1]))),
                              if (_drafts.length > 1)
                                IconButton(
                                  tooltip: tr("移除動作"),
                                  onPressed: () => setState(() {
                                    _drafts.removeAt(index).dispose();
                                  }),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                            ],
                          ),
                          TextField(
                            controller: draft.name,
                            decoration: InputDecoration(labelText: tr("動作名稱")),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: draft.bodyParts,
                            decoration: InputDecoration(
                              labelText: tr("訓練部位"),
                              hintText: tr("例如：胸、三頭肌"),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: draft.weight,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: tr("目標重量（kg，可留空）"),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: draft.rest,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: tr("組間休息（秒，可留空）"),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: draft.sets,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: tr("組數"),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: draft.reps,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: tr("每組次數"),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _drafts.add(_ExerciseDraft())),
                    icon: const Icon(Icons.add),
                    label: Text(tr("新增動作")),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _save, child: Text(tr("保存計劃"))),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseDraft {
  final name = TextEditingController();
  final bodyParts = TextEditingController();
  final sets = TextEditingController(text: '3');
  final reps = TextEditingController(text: '10');
  final weight = TextEditingController();
  final rest = TextEditingController();

  void dispose() {
    name.dispose();
    bodyParts.dispose();
    sets.dispose();
    reps.dispose();
    weight.dispose();
    rest.dispose();
  }
}

class _CycleEditorDialog extends StatefulWidget {
  const _CycleEditorDialog();

  @override
  State<_CycleEditorDialog> createState() => _CycleEditorDialogState();
}

class _CycleEditorDialogState extends State<_CycleEditorDialog> {
  final _nameController = TextEditingController();
  DateTime _startsOn = _dateOnly(DateTime.now());
  DateTime _endsOn = _dateOnly(DateTime.now()).add(const Duration(days: 27));
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final initialDate = start ? _startsOn : _endsOn;
    final date = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null) return;
    setState(() {
      if (start) {
        _startsOn = _dateOnly(date);
        if (_endsOn.isBefore(_startsOn)) _endsOn = _startsOn;
      } else {
        _endsOn = _dateOnly(date);
        if (_endsOn.isBefore(_startsOn)) _startsOn = _endsOn;
      }
    });
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr("請輸入週期名稱"));
      return;
    }
    Navigator.pop(
      context,
      TrainingCycle(
        name: name,
        startsOn: _startsOn,
        endsOn: _endsOn,
        entries: const [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr("建立訓練週期")),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _nameController,
          decoration: InputDecoration(labelText: tr("週期名稱")),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("開始日期")),
          trailing: TextButton(
            onPressed: () => _pickDate(start: true),
            child: Text(_formatDate(_startsOn)),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("結束日期")),
          trailing: TextButton(
            onPressed: () => _pickDate(start: false),
            child: Text(_formatDate(_endsOn)),
          ),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr("取消")),
      ),
      FilledButton(onPressed: _save, child: Text(tr("建立"))),
    ],
  );
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({
    required this.plans,
    required this.cycles,
    required this.date,
  });

  final List<TrainingPlan> plans;
  final List<TrainingCycle> cycles;
  final DateTime date;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late String _planId = widget.plans.first.id;
  late String _cycleId = widget.cycles.first.id;
  bool _remind = false;
  TimeOfDay _reminderTime = const TimeOfDay(hour: 18, minute: 0);
  final _messageController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _reminderTime,
    );
    if (time != null) setState(() => _reminderTime = time);
  }

  void _save() {
    final message = _messageController.text.trim();
    if (_remind && message.isEmpty) {
      setState(() => _error = tr("請輸入提醒訊息"));
      return;
    }
    Navigator.pop(
      context,
      _ScheduleSelection(
        planId: _planId,
        cycleId: _cycleId,
        reminderTime: _remind
            ? '${_reminderTime.hour.toString().padLeft(2, '0')}:'
                  '${_reminderTime.minute.toString().padLeft(2, '0')}'
            : null,
        reminderMessage: _remind ? message : '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr("安排 {0}", [_formatDate(widget.date)])),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _cycleId,
            decoration: InputDecoration(labelText: tr("訓練週期")),
            items: widget.cycles
                .map(
                  (cycle) => DropdownMenuItem(
                    value: cycle.id,
                    child: Text(cycle.name),
                  ),
                )
                .toList(growable: false),
            onChanged: (value) {
              if (value != null) setState(() => _cycleId = value);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _planId,
            decoration: InputDecoration(labelText: tr("訓練計劃")),
            items: widget.plans
                .map(
                  (plan) =>
                      DropdownMenuItem(value: plan.id, child: Text(plan.name)),
                )
                .toList(growable: false),
            onChanged: (value) {
              if (value != null) setState(() => _planId = value);
            },
          ),
          if (!kIsWeb)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr("設定提醒")),
              value: _remind,
              onChanged: (value) => setState(() => _remind = value),
            ),
          if (_remind) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr("提醒時間")),
              trailing: TextButton(
                onPressed: _pickTime,
                child: Text(_reminderTime.format(context)),
              ),
            ),
            TextField(
              controller: _messageController,
              decoration: InputDecoration(labelText: tr("提醒訊息")),
              maxLength: 200,
            ),
          ],
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr("取消")),
      ),
      FilledButton(onPressed: _save, child: Text(tr("加入日曆"))),
    ],
  );
}

class _ScheduleSelection {
  const _ScheduleSelection({
    required this.planId,
    required this.cycleId,
    required this.reminderTime,
    required this.reminderMessage,
  });

  final String planId;
  final String cycleId;
  final String? reminderTime;
  final String reminderMessage;
}

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

String _formatDate(DateTime date) =>
    '${date.year}/${date.month.toString().padLeft(2, '0')}/'
    '${date.day.toString().padLeft(2, '0')}';
