import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/screens/home_screen.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  testWidgets('home loads local data without requiring a refresh', (
    tester,
  ) async {
    final queries = <String>[];
    const channel = MethodChannel('com.tekartik.sqflite');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getDatabasesPath':
          return '.';
        case 'openDatabase':
          return {'id': 1};
        case 'query':
          final arguments = call.arguments as Map<dynamic, dynamic>;
          final sql = arguments['sql'] as String;
          queries.add(sql);
          if (sql == 'PRAGMA user_version') {
            return [
              {'user_version': 7},
            ];
          }
          return <Map<String, Object?>>[];
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pumpAndSettle();

    expect(
      queries.any((sql) => sql.contains('training_plans')),
      isTrue,
      reason:
          'Queries: $queries; text: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}',
    );
    expect(queries.any((sql) => sql.contains('training_cycles')), isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('GymHelper'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '載入資料'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '匯出資料'), findsOneWidget);
    expect(find.byTooltip('同步資料'), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('計劃').last);
    await tester.pumpAndSettle();
    expect(find.text('新增計劃'), findsOneWidget);
    await tester.tap(find.text('我的').last);
    await tester.pumpAndSettle();
    expect(find.text('我的訓練'), findsOneWidget);
    await tester.tap(find.text('首頁').last);
    await tester.pumpAndSettle();
    expect(find.text('本週概覽'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
