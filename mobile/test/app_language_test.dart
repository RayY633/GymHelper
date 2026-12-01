import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/l10n/app_language.dart';
import 'package:gymhelper/l10n/translations.dart';
import 'package:gymhelper/main.dart';
import 'package:gymhelper/data/training_csv.dart';
import 'package:sqflite/sqflite.dart';

class MemoryLanguagePreferences implements LanguagePreferences {
  String? value;
  bool failRead = false, failWrite = false;
  @override
  Future<String?> read() async {
    if (failRead) throw StateError('read failed');
    return value;
  }

  @override
  Future<void> write(String value) async {
    if (failWrite) throw StateError('write failed');
    this.value = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(
    () async => LanguageController.instance.select(
      AppLanguage.traditionalChinese,
      persist: false,
    ),
  );

  test('all catalog entries preserve placeholders and English has no untranslated Chinese', () {
    final placeholder = RegExp(r'\{\d+\}');
    for (final entry in translations.entries) {
      final expected =
          placeholder.allMatches(entry.key).map((m) => m[0]).toList()..sort();
      for (final value in [entry.value.$1, entry.value.$2]) {
        expect(
          placeholder.allMatches(value).map((m) => m[0]).toList()..sort(),
          expected,
          reason: entry.key,
        );
      }
      expect(
        RegExp(r'[\u4e00-\u9fff]').hasMatch(entry.value.$2),
        isFalse,
        reason: entry.key,
      );
    }
    // Include literal translation calls anywhere in the app, including data errors.
    final pattern = RegExp(
      r'''\btr\(\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')''',
    );
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.dart') &&
                  !f.path.endsWith('translations.dart'),
            )) {
      for (final match in pattern.allMatches(file.readAsStringSync())) {
        final token = match[1]!;
        // UI literals do not use escaped apostrophes; escape sequences below
        // mirror those emitted by the source extraction and Dart formatter.
        final key = token
            .substring(1, token.length - 1)
            .replaceAll(r'\n', '\n')
            .replaceAll(r'\"', '"')
            .replaceAll(r'\\', '\\');
        expect(
          translations.containsKey(key),
          isTrue,
          reason: 'Missing translation in ${file.path}: $key',
        );
      }
    }
  });

  test('first launch resolves device script and saved choice persists across controllers', () async {
    final storage = MemoryLanguagePreferences();
    final controller = LanguageController(preferences: storage);
    await controller.initialize(const Locale('en', 'AU'));
    expect(controller.language, AppLanguage.english);
    await controller.select(AppLanguage.simplifiedChinese);
    final restored = LanguageController(preferences: storage);
    await restored.initialize(const Locale('en'));
    expect(restored.language, AppLanguage.simplifiedChinese);
    expect(
      AppLanguage.forDevice(const Locale('zh', 'CN')),
      AppLanguage.simplifiedChinese,
    );
    expect(
      AppLanguage.forDevice(const Locale('zh', 'SG')),
      AppLanguage.simplifiedChinese,
    );
    expect(
      AppLanguage.forDevice(const Locale('zh', 'TW')),
      AppLanguage.traditionalChinese,
    );
    expect(
      AppLanguage.forDevice(
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'CN',
        ),
      ),
      AppLanguage.traditionalChinese,
    );
    expect(
      AppLanguage.forDevice(
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      ),
      AppLanguage.simplifiedChinese,
    );
    expect(AppLanguage.forDevice(const Locale('fr')), AppLanguage.english);
    storage.value = 'unsupported';
    await restored.initialize(const Locale('zh', 'TW'));
    expect(restored.language, AppLanguage.traditionalChinese);
    storage.failRead = true;
    await restored.initialize(const Locale('en'));
    expect(restored.language, AppLanguage.english);
    storage.failWrite = true;
    await expectLater(
      restored.select(AppLanguage.traditionalChinese),
      throwsStateError,
    );
    expect(restored.language, AppLanguage.english);
    controller.dispose();
    restored.dispose();
  });

  test('user values and placeholder-like text are preserved verbatim', () {
    expect(
      translate('找不到計劃：{0}', AppLanguage.english, ['我的計劃 {1}']),
      'Plan not found: 我的計劃 {1}',
    );
    expect(
      translate('已完成 {0} 組', AppLanguage.simplifiedChinese, [2]),
      '已完成 2 组',
    );
  });

  test(
    'CSV column names and data remain identical between languages',
    () async {
      final tables = {
        for (final spec in specs) spec.table: <Map<String, Object?>>[],
      };
      tables['training_plans']!.add({
        'id': 'p',
        'name': '我的計劃 {1}',
        'updated_at': '2026-12-01T00:00:00Z',
      });
      await LanguageController.instance.select(
        AppLanguage.english,
        persist: false,
      );
      final english = TrainingCsv.encode(tables);
      expect(english, contains('Current plan name.'));
      final first = TrainingCsv.decode(english);
      await LanguageController.instance.select(
        AppLanguage.simplifiedChinese,
        persist: false,
      );
      final simplified = TrainingCsv.encode(tables);
      expect(TrainingCsv.decode(simplified).tables, first.tables);
      expect(first.tables['training_plans']!.single['name'], '我的計劃 {1}');
    },
  );

  testWidgets(
    'switching language rebuilds the interface without resetting the selected tab',
    (tester) async {
      databaseFactory = databaseFactorySqflitePlugin;
      const channel = MethodChannel('com.tekartik.sqflite');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getDatabasesPath') return '.';
        if (call.method == 'openDatabase') return {'id': 1};
        if (call.method == 'query') {
          if ((call.arguments as Map)['sql'] == 'PRAGMA user_version') {
            return [
              {'user_version': 7},
            ];
          }
          return <Map<String, Object?>>[];
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(const GymHelperApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的').last);
      await tester.pumpAndSettle();
      await LanguageController.instance.select(
        AppLanguage.english,
        persist: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('My training'), findsOneWidget);
      expect(find.text('Import data'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        3,
      );
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).locale,
        const Locale('en'),
      );
      await LanguageController.instance.select(
        AppLanguage.simplifiedChinese,
        persist: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('导入数据'), findsOneWidget);
      expect(find.text('我的训练'), findsOneWidget);
      expect(find.text('语言'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
