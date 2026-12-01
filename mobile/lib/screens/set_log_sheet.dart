import 'package:flutter/material.dart';

import '../l10n/app_language.dart';

class SetMeasurements {
  const SetMeasurements({
    this.weightKg,
    this.actualReps,
    this.rir,
    this.isWarmup = false,
  });
  final double? weightKg;
  final int? actualReps;
  final int? rir;
  final bool isWarmup;
}

class SetLogSheet extends StatefulWidget {
  const SetLogSheet({
    required this.targetReps,
    this.initialWeightKg,
    super.key,
  });
  final int targetReps;
  final double? initialWeightKg;

  @override
  State<SetLogSheet> createState() => _SetLogSheetState();
}

class _SetLogSheetState extends State<SetLogSheet> {
  final _form = GlobalKey<FormState>();
  late final _weight = TextEditingController(
    text: widget.initialWeightKg?.toString() ?? '',
  );
  late final _reps = TextEditingController(text: '${widget.targetReps}');
  int? _rir;
  bool _warmup = false;

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      SetMeasurements(
        weightKg: double.tryParse(_weight.text.trim()),
        actualReps: int.parse(_reps.text.trim()),
        rir: _warmup ? null : _rir,
        isWarmup: _warmup,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      12,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr("本組紀錄"), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          TextFormField(
            controller: _weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr("外加重量（kg）"),
              suffixIcon: Tooltip(
                message: tr("記錄器械或啞鈴合計的外加重量；自重動作可填 0，未知則留空。"),
                child: Icon(Icons.info_outline, size: 18),
              ),
            ),
            validator: (text) {
              if (text == null || text.trim().isEmpty) return null;
              final value = double.tryParse(text.trim());
              return value == null ||
                      !value.isFinite ||
                      value < 0 ||
                      value > 2000
                  ? tr("請填寫 0 至 2000 kg，或留空")
                  : null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _reps,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr("實際完成次數")),
            validator: (text) {
              final value = int.tryParse(text?.trim() ?? '');
              return value == null || value < 0 || value > 1000
                  ? tr("請填寫 0 至 1000 次")
                  : null;
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _rir,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: tr("剩餘次數 RIR"),
              suffixIcon: Tooltip(
                message: tr("本組結束時，估計還能以相同重量與標準動作再做幾次；不確定可選未記錄。"),
                child: Icon(Icons.info_outline, size: 18),
              ),
            ),
            items: [
              DropdownMenuItem<int>(value: null, child: Text(tr("未記錄"))),
              for (var value = 0; value <= 10; value++)
                DropdownMenuItem(
                  value: value,
                  child: Text(value == 0 ? tr("0（無剩餘次數）") : '$value'),
                ),
            ],
            onChanged: _warmup ? null : (value) => setState(() => _rir = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr("熱身組")),
            value: _warmup,
            onChanged: (value) => setState(() => _warmup = value),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: Text(tr("記錄並結束")),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, const SetMeasurements()),
            child: Text(tr("僅結束計時")),
          ),
        ],
      ),
    ),
  );
}
