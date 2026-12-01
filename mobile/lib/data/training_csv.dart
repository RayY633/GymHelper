import 'dart:convert';

import '../l10n/app_language.dart';

/// Versioned, self-describing CSV. Empty cells are null, never measured zero.
class TrainingCsv {
  static const version = 'gymhelper_csv_v1';
  static const maxBytes = 10 * 1024 * 1024;
  static const maxRows = 100000;

  static final columns = <String>[
    'format_version',
    'record_type',
    'record_id',
    ...{for (final spec in specs) ...spec.fields.keys},
    ...contextFields.keys,
    'field_name',
    'field_description',
  ];

  static const contextFields = {
    'context_plan_name': '訓練組的計劃名稱，僅供閱讀；關聯依 session_id、movement_id 等 ID。',
    'context_scheduled_date_local': '訓練組原排程日期，YYYY-MM-DD，當地日曆日期。',
    'context_movement_name': '訓練組的動作快照名稱。',
    'context_muscle_groups_json': '訓練組快照的肌肉群 JSON 陣列；肌肉群可重疊，不可相加當總量。',
    'context_target_sets': '訓練組開始時快照的目標組數，不是目前計劃。',
    'context_target_reps_per_set': '訓練組開始時快照的每組目標次數，不是實際次數。',
    'context_target_weight_kg': '快照目標外加重量，kg；空白代表原計劃未設定。',
    'context_target_rest_seconds': '快照目標組間休息，秒；空白代表原計劃未設定。',
    'actual_rest_seconds': '本組結束至下一組開始的實際組間休息秒數；尚未結束或最後一組為空白。',
    'actual_volume_kg_reps': '僅已完成且重量、次數完整的組：實際外加重量 kg × 實際次數；不是力學作功。',
  };

  static String encode(Map<String, List<Map<String, Object?>>> tables) {
    final indexes = indexTables(tables);
    final rows = <Map<String, Object?>>[
      {
        'record_type': 'file_info',
        'field_description': tr(
          "GymHelper 全部本機使用者資料。每個 record_type 是不同實體；只計算 set 且 set_ended_at_utc 非空的列作已完成組數。空白=未記錄或不適用，0=實際數值。UTC 時間為 ISO 8601 Z，日期與提醒時刻為當地日曆值。plan_exercise 是目前計劃；movement 與 context_target_* 是開始訓練時快照。字串若可能被試算表當公式，或原本以單引號開頭，會加一個單引號；載入時移除該保護前綴。不包含同步佇列、憑證或通知授權；匯入不自動啟用排程通知。",
        ),
      },
      for (final column in columns)
        {
          'record_type': 'field_definition',
          'field_name': column,
          'field_description': description(column),
        },
      for (final spec in specs)
        for (final row in tables[spec.table] ?? const <Map<String, Object?>>[])
          flatten(spec, row, tables, indexes),
    ];
    return '\uFEFF${[
      columns,
      for (final row in rows) [for (final column in columns) _escapeValue(column == 'format_version' ? version : row[column])],
    ].map((row) => row.map(_quote).join(',')).join('\r\n')}\r\n';
  }

  static String description(String column) {
    if (contextFields.containsKey(column)) return tr(contextFields[column]!);
    return switch (column) {
      'format_version' => tr("格式版本；固定 gymhelper_csv_v1。"),
      'record_type' => tr(
        "列類型：file_info=檔案說明、field_definition=欄位說明、plan=計劃、plan_exercise=目前計劃動作、cycle=週期、calendar_entry=日曆排程、session=訓練、movement=訓練動作快照、set=逐組紀錄、workout=一般運動紀錄、weekly_limit=個人週組數上限。",
      ),
      'record_id' => tr(
        "本列實體 ID，須連同 record_type 識別；weekly_limit 使用 scope JSON 作 ID。",
      ),
      'field_name' => tr("欄位字典中的機器可讀欄位名稱。"),
      'field_description' => tr("欄位或檔案的繁體中文說明。"),
      _ => tr(
        specs
            .expand((s) => s.fields.entries)
            .firstWhere((f) => f.key == column)
            .value
            .description,
      ),
    };
  }

  static Map<String, Map<Object?, Map<String, Object?>>> indexTables(
    Map<String, List<Map<String, Object?>>> tables,
  ) => {
    for (final spec in specs)
      spec.table: {
        for (final row in tables[spec.table] ?? const <Map<String, Object?>>[])
          row[spec.key]: row,
      },
  };

  static Map<String, Object?> flatten(
    CsvTableSpec spec,
    Map<String, Object?> row,
    Map<String, List<Map<String, Object?>>> tables, [
    Map<String, Map<Object?, Map<String, Object?>>>? indexes,
  ]) {
    final result = <String, Object?>{
      'record_type': spec.type,
      'record_id': row[spec.key],
    };
    for (final field in spec.fields.entries) {
      final value = row[field.value.column];
      result[field.key] = field.value.normalize(value);
    }
    if (spec.type == 'set') {
      final lookup = indexes ?? indexTables(tables);
      Map<String, Object?>? find(String table, String key, Object? id) =>
          lookup[table]?[id];
      final movement = find('session_movements', 'id', row['movement_id']);
      final session = find('workout_sessions', 'id', movement?['session_id']);
      final entry = find('cycle_entries', 'id', session?['cycle_entry_id']);
      final plan = find('training_plans', 'id', session?['plan_id']);
      result.addAll({
        'context_plan_name': plan?['name'],
        'context_scheduled_date_local': entry?['scheduled_date'],
        'context_movement_name': movement?['name'],
        'context_muscle_groups_json': movement?['body_parts'],
        'context_target_sets': movement?['planned_sets'],
        'context_target_reps_per_set': movement?['target_reps'],
        'context_target_weight_kg': movement?['target_weight_kg'],
        'context_target_rest_seconds': movement?['target_rest_seconds'],
      });
      final restStart = row['rest_started_at'] as String?;
      final restEnd = row['rest_ended_at'] as String?;
      if (restStart != null && restEnd != null) {
        result['actual_rest_seconds'] = DateTime.parse(restEnd)
            .difference(DateTime.parse(restStart))
            .inSeconds;
      }
      if (row['ended_at'] != null &&
          row['weight_kg'] != null &&
          row['actual_reps'] != null) {
        result['actual_volume_kg_reps'] =
            (row['weight_kg']! as num) * (row['actual_reps']! as num);
      }
    }
    return result;
  }

  static CsvDocument decode(String input) {
    if (utf8.encode(input).length > maxBytes) {
      throw FormatException(tr("CSV 不可超過 10 MB"));
    }
    final rows = _parse(
      input.startsWith('\uFEFF') ? input.substring(1) : input,
    );
    if (rows.isEmpty) throw FormatException(tr("CSV 是空檔案"));
    final header = rows.first;
    if (header.length != columns.length ||
        header.toSet().length != header.length ||
        !header.toSet().containsAll(columns)) {
      throw FormatException(tr("CSV 欄位不符，請選擇 GymHelper 匯出的 CSV"));
    }
    final tables = {
      for (final spec in specs) spec.table: <Map<String, Object?>>[],
    };
    final contexts = <String, Map<String, String>>{};
    final seen = <String>{};
    for (var index = 1; index < rows.length; index++) {
      final cells = rows[index];
      if (cells.length == 1 && cells.single.isEmpty) continue;
      if (cells.length != header.length) {
        throw FormatException(tr("第 {0} 列欄位數不符", [index + 1]));
      }
      final values = {
        for (var i = 0; i < header.length; i++) header[i]: _unescape(cells[i]),
      };
      if (values['format_version'] != version) {
        throw FormatException(tr("不支援此 CSV 格式版本"));
      }
      final type = values['record_type'];
      if (type == 'file_info' || type == 'field_definition') continue;
      final spec = specs.where((s) => s.type == type).firstOrNull;
      if (spec == null) {
        throw FormatException(tr("第 {0} 列資料類型無效：{1}", [index + 1, type]));
      }
      final id = values['record_id']!;
      if (id.isEmpty || id.length > 150 || !seen.add('$type:$id')) {
        throw FormatException(tr("第 {0} 列 ID 缺漏或重複", [index + 1]));
      }
      final row = <String, Object?>{spec.key: id};
      if (spec.key == 'scope') {
        row[spec.key] = const CsvField(
          'scope',
          '',
          kind: 'scope',
          required: true,
        ).parse(id);
      }
      for (final field in spec.fields.entries) {
        try {
          row[field.value.column] = field.value.parse(values[field.key]!);
        } on FormatException catch (error) {
          throw FormatException(
            tr("第 {0} 列 {1}：{2}", [index + 1, field.key, error.message]),
          );
        }
      }
      // Reject data placed in an unrelated column rather than silently discarding it.
      for (final column in columns) {
        if (!{
              'format_version',
              'record_type',
              'record_id',
              ...spec.fields.keys,
              ...contextFields.keys,
            }.contains(column) &&
            values[column]!.isNotEmpty) {
          throw FormatException(
            tr("第 {0} 列 {1} 不適用於 {2}", [index + 1, column, type]),
          );
        }
        if (spec.type != 'set' &&
            contextFields.containsKey(column) &&
            values[column]!.isNotEmpty) {
          throw FormatException(
            tr("第 {0} 列 {1} 只適用於 set", [index + 1, column]),
          );
        }
      }
      tables[spec.table]!.add(row);
      if (type == 'set') {
        contexts[id] = {
          for (final name in contextFields.keys) name: values[name]!,
        };
      }
    }
    return CsvDocument(tables, contexts);
  }

  static String _escapeValue(Object? value) {
    if (value == null) return '';
    final text = value.toString();
    if (value is String &&
        (text.startsWith("'") ||
            RegExp(r'^[=+\-@\t\r\n]').hasMatch(text) ||
            RegExp(r'^[=+\-@]').hasMatch(text.trimLeft()))) {
      return "'$text";
    }
    return text;
  }

  static String _unescape(String text) =>
      text.startsWith("'") ? text.substring(1) : text;
  static String _quote(String text) => '"${text.replaceAll('"', '""')}"';

  static List<List<String>> _parse(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var quoted = false, closed = false;
    void endField() {
      row.add(field.toString());
      field = StringBuffer();
      closed = false;
    }

    void endRow() {
      endField();
      rows.add(row);
      row = [];
      if (rows.length > maxRows) throw FormatException(tr("CSV 列數過多"));
    }

    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (quoted) {
        if (c == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            quoted = false;
            closed = true;
          }
        } else {
          field.write(c);
        }
      } else if (c == ',') {
        endField();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
        endRow();
      } else if (c == '"' && field.isEmpty && !closed) {
        quoted = true;
      } else {
        if (closed || c == '"') throw FormatException(tr("CSV 引號格式錯誤"));
        field.write(c);
      }
    }
    if (quoted) throw FormatException(tr("CSV 引號尚未結束"));
    if (field.isNotEmpty || row.isNotEmpty || closed) endRow();
    return rows;
  }
}

class CsvDocument {
  const CsvDocument(this.tables, this.setContexts);
  final Map<String, List<Map<String, Object?>>> tables;
  final Map<String, Map<String, String>> setContexts;
  int get count => tables.values.fold(0, (sum, rows) => sum + rows.length);
}

class CsvTableSpec {
  const CsvTableSpec(
    this.type,
    this.label,
    this.table,
    this.fields, {
    this.key = 'id',
  });
  final String type, label, table, key;
  final Map<String, CsvField> fields;
}

class CsvField {
  const CsvField(
    this.column,
    this.description, {
    this.kind = 'text',
    this.required = false,
    this.min,
    this.max,
    this.allowed,
  });
  final String column, description, kind;
  final bool required;
  final num? min, max;
  final List<String>? allowed;
  Object? parse(String text) {
    if (text.isEmpty) {
      if (required) throw FormatException(tr("不可留空"));
      return kind == 'text' && !required ? '' : null;
    }
    if (required && kind == 'text' && text.trim().isEmpty) {
      throw FormatException(tr("不可只有空白"));
    }
    if (column == 'name' && text.length > 100) {
      throw FormatException(tr("名稱不可超過 100 個字元"));
    }
    switch (kind) {
      case 'int':
      case 'number':
        final value = kind == 'int'
            ? int.tryParse(text)
            : double.tryParse(text);
        if (value == null ||
            !value.isFinite ||
            min != null && value < min! ||
            max != null && value > max!) {
          throw FormatException(tr("數值無效或超出範圍"));
        }
        return value;
      case 'utc':
        final date = DateTime.tryParse(text);
        if (date == null || !text.endsWith('Z')) {
          throw FormatException(tr("必須是 ISO 8601 UTC 時間（Z）"));
        }
        return date.toUtc().toIso8601String();
      case 'date':
        final date = DateTime.tryParse(text);
        if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text) ||
            date == null ||
            date.toIso8601String().substring(0, 10) != text) {
          throw FormatException(tr("必須是有效的 YYYY-MM-DD 日期"));
        }
        return text;
      case 'time':
        if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(text)) {
          throw FormatException(tr("必須是 HH:mm（24 小時制）"));
        }
        return text;
      case 'muscles':
        final value = jsonDecode(text);
        if (value is! List ||
            value.length > 8 ||
            value.any(
              (v) => v is! String || v.trim().isEmpty || v.length > 40,
            )) {
          throw FormatException(tr("必須是最多 8 個肌肉群文字的 JSON 陣列"));
        }
        return jsonEncode(value);
      case 'scope':
        final value = jsonDecode(text);
        if (value != null &&
            (value is! String || value.trim().isEmpty || value.length > 40)) {
          throw FormatException(tr("必須是 null（全部訓練）或肌肉名稱 JSON 字串"));
        }
        return jsonEncode(value);
      default:
        if (allowed != null && !allowed!.contains(text)) {
          throw FormatException(tr("狀態值無效"));
        }
        return text;
    }
  }

  Object? normalize(Object? value) {
    if (value == null) return null;
    if (kind == 'utc') {
      return DateTime.parse(value as String).toUtc().toIso8601String();
    }
    if (kind == 'muscles' || kind == 'scope') {
      return jsonEncode(jsonDecode(value as String));
    }
    return value;
  }
}

const specs = <CsvTableSpec>[
  CsvTableSpec('plan', '訓練計劃', 'training_plans', {
    'plan_name': CsvField('name', '目前計劃名稱。', required: true),
    'updated_at_utc': CsvField(
      'updated_at',
      '此實體最後更新的 UTC 時間。',
      kind: 'utc',
      required: true,
    ),
  }),
  CsvTableSpec('plan_exercise', '計劃動作', 'plan_exercises', {
    'plan_id': CsvField('plan_id', '所屬計劃 ID → plan.record_id。', required: true),
    'exercise_name': CsvField('name', '目前計劃的動作名稱。', required: true),
    'muscle_groups_json': CsvField(
      'body_parts',
      '肌肉群 JSON 陣列，例如 ["胸","三頭肌"]。',
      kind: 'muscles',
      required: true,
    ),
    'planned_sets': CsvField(
      'sets',
      '目前計劃的目標組數。',
      kind: 'int',
      required: true,
      min: 1,
      max: 100,
    ),
    'planned_reps_per_set': CsvField(
      'reps',
      '目前計劃的每組目標次數。',
      kind: 'int',
      required: true,
      min: 1,
      max: 1000,
    ),
    'planned_weight_kg': CsvField(
      'weight_kg',
      '目前計劃的目標外加重量 kg；空白=未設定，0=自重或零外加重量。',
      kind: 'number',
      min: 0,
      max: 2000,
    ),
    'planned_rest_seconds': CsvField(
      'rest_seconds',
      '目前計劃的目標組間休息秒數。',
      kind: 'int',
      min: 0,
      max: 3600,
    ),
    'sort_order': CsvField(
      'position',
      '同一父項下的顯示順序，從 0 開始。',
      kind: 'int',
      required: true,
      min: 0,
      max: 10000,
    ),
  }),
  CsvTableSpec('cycle', '訓練週期', 'training_cycles', {
    'cycle_name': CsvField('name', '訓練週期名稱。', required: true),
    'cycle_start_date_local': CsvField(
      'starts_on',
      '週期起日；當地日期 YYYY-MM-DD。',
      kind: 'date',
      required: true,
    ),
    'cycle_end_date_local': CsvField(
      'ends_on',
      '週期迄日（包含當日）；當地日期 YYYY-MM-DD。',
      kind: 'date',
      required: true,
    ),
    'updated_at_utc': CsvField(
      'updated_at',
      '此實體最後更新的 UTC 時間。',
      kind: 'utc',
      required: true,
    ),
  }),
  CsvTableSpec('calendar_entry', '日曆排程', 'cycle_entries', {
    'cycle_id': CsvField(
      'cycle_id',
      '所屬週期 ID → cycle.record_id。',
      required: true,
    ),
    'plan_id': CsvField('plan_id', '所屬計劃 ID → plan.record_id。', required: true),
    'scheduled_date_local': CsvField(
      'scheduled_date',
      '預定訓練的當地日曆日期 YYYY-MM-DD。',
      kind: 'date',
      required: true,
    ),
    'calendar_completed': CsvField(
      'completed',
      '排程完成狀態，1=完成，0=未完成。',
      kind: 'int',
      required: true,
      min: 0,
      max: 1,
    ),
    'reminder_time_local_hhmm': CsvField(
      'reminder_time',
      '當地提醒時刻 HH:mm（24 小時制）；空白=未設定。',
      kind: 'time',
    ),
    'reminder_message': CsvField('reminder_message', '排程提醒文字。'),
    'sort_order': CsvField(
      'position',
      '同一父項下的顯示順序，從 0 開始。',
      kind: 'int',
      required: true,
      min: 0,
      max: 10000,
    ),
  }),
  CsvTableSpec('session', '訓練紀錄', 'workout_sessions', {
    'calendar_entry_id': CsvField(
      'cycle_entry_id',
      '對應排程 ID → calendar_entry.record_id。',
      required: true,
    ),
    'plan_id': CsvField('plan_id', '所屬計劃 ID → plan.record_id。', required: true),
    'session_status': CsvField(
      'status',
      '訓練狀態：in_progress=進行中、completed=完成。',
      required: true,
      allowed: ['in_progress', 'completed'],
    ),
    'session_started_at_utc': CsvField(
      'started_at',
      '本次訓練建立／開始時間，UTC。',
      kind: 'utc',
      required: true,
    ),
    'session_ended_at_utc': CsvField(
      'ended_at',
      '本次訓練完成時間，UTC；空白=尚未完成。',
      kind: 'utc',
    ),
    'updated_at_utc': CsvField(
      'updated_at',
      '此實體最後更新的 UTC 時間。',
      kind: 'utc',
      required: true,
    ),
  }),
  CsvTableSpec('movement', '動作快照', 'session_movements', {
    'session_id': CsvField(
      'session_id',
      '所屬訓練 ID → session.record_id。',
      required: true,
    ),
    'plan_exercise_id': CsvField(
      'plan_exercise_id',
      '開始時的計劃動作 ID；後續可能已被刪除，快照仍保留。',
      required: true,
    ),
    'movement_name': CsvField('name', '開始訓練時保存的動作名稱快照。', required: true),
    'muscle_groups_json': CsvField(
      'body_parts',
      '肌肉群 JSON 陣列，例如 ["胸","三頭肌"]。',
      kind: 'muscles',
      required: true,
    ),
    'snapshot_planned_sets': CsvField(
      'planned_sets',
      '開始訓練時快照的目標組數。',
      kind: 'int',
      required: true,
      min: 1,
      max: 100,
    ),
    'snapshot_target_reps_per_set': CsvField(
      'target_reps',
      '開始訓練時快照的每組目標次數。',
      kind: 'int',
      required: true,
      min: 1,
      max: 1000,
    ),
    'snapshot_target_weight_kg': CsvField(
      'target_weight_kg',
      '開始訓練時快照的目標外加重量 kg。',
      kind: 'number',
      min: 0,
      max: 2000,
    ),
    'snapshot_target_rest_seconds': CsvField(
      'target_rest_seconds',
      '開始訓練時快照的目標組間休息秒數。',
      kind: 'int',
      min: 0,
      max: 3600,
    ),
    'session_working_weight_kg': CsvField(
      'working_weight_kg',
      '本次設定或最近確認的使用重量 kg；不是每組實際紀錄。',
      kind: 'number',
      min: 0,
      max: 2000,
    ),
    'session_rest_target_seconds': CsvField(
      'rest_seconds',
      '本次調整後的休息目標秒數；不是實際休息。',
      kind: 'int',
      min: 0,
      max: 3600,
    ),
    'sort_order': CsvField(
      'position',
      '同一父項下的顯示順序，從 0 開始。',
      kind: 'int',
      required: true,
      min: 0,
      max: 10000,
    ),
    'movement_status': CsvField(
      'status',
      '動作狀態：pending=未開始、active=本組進行中、resting=組間休息、completed=完成。',
      required: true,
      allowed: ['pending', 'active', 'resting', 'completed'],
    ),
    'movement_completed_at_utc': CsvField(
      'completed_at',
      '此動作完成時間，UTC。',
      kind: 'utc',
    ),
  }),
  CsvTableSpec('set', '逐組紀錄', 'movement_sets', {
    'movement_id': CsvField(
      'movement_id',
      '所屬動作快照 ID → movement.record_id。',
      required: true,
    ),
    'set_number': CsvField(
      'set_number',
      '此動作中的組序號，從 1 開始；不等於完成組數。',
      kind: 'int',
      required: true,
      min: 1,
      max: 100,
    ),
    'set_started_at_utc': CsvField(
      'started_at',
      '本組實際開始時間，UTC。',
      kind: 'utc',
      required: true,
    ),
    'set_ended_at_utc': CsvField(
      'ended_at',
      '本組實際結束時間，UTC；空白=尚未完成，統計須排除。',
      kind: 'utc',
    ),
    'rest_started_at_utc': CsvField(
      'rest_started_at',
      '本組後休息開始時間，UTC。',
      kind: 'utc',
    ),
    'rest_ended_at_utc': CsvField(
      'rest_ended_at',
      '下一組開始、結束本次休息的時間，UTC。',
      kind: 'utc',
    ),
    'actual_weight_kg': CsvField(
      'weight_kg',
      '本組確認的實際外加重量 kg，0 為有效紀錄，空白=未記錄。',
      kind: 'number',
      min: 0,
      max: 2000,
    ),
    'actual_reps': CsvField(
      'actual_reps',
      '本組實際完成次數，0 為有效紀錄；不可用計劃次數補值。',
      kind: 'int',
      min: 0,
      max: 1000,
    ),
    'rir_reps_remaining': CsvField(
      'rir',
      '本組結束時估計還能完成的次數 RIR，0–10；空白=未知。',
      kind: 'int',
      min: 0,
      max: 10,
    ),
    'is_warmup': CsvField(
      'is_warmup',
      '是否熱身組，1=是，0=否。',
      kind: 'int',
      required: true,
      min: 0,
      max: 1,
    ),
  }),
  CsvTableSpec('workout', '一般運動紀錄', 'workouts', {
    'workout_started_at_utc': CsvField(
      'started_at',
      '一般運動紀錄開始時間，UTC；與有逐組資料的 session 分開。',
      kind: 'utc',
      required: true,
    ),
    'workout_ended_at_utc': CsvField(
      'ended_at',
      '一般運動紀錄結束時間，UTC。',
      kind: 'utc',
    ),
    'notes': CsvField('notes', '一般運動備註。'),
  }),
  CsvTableSpec('weekly_limit', '個人週上限', 'training_load_limits', {
    'weekly_limit_hard_sets_per_7_days': CsvField(
      'weekly_sets',
      '此範圍每連續 7 天的個人高努力組數上限；非醫學安全界線。',
      kind: 'int',
      required: true,
      min: 1,
      max: 100,
    ),
  }, key: 'scope'),
];
