import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/data/workout_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactorySqflitePlugin;

  const channel = MethodChannel('com.tekartik.sqflite');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final deleted = <int>[];
  final pending = [
    {'id': 1, 'operation': 'upsert_plan', 'payload': '{"id":"plan"}'},
    {'id': 2, 'operation': 'upsert_cycle', 'payload': '{"id":"cycle"}'},
    {'id': 3, 'operation': 'upsert_session', 'payload': '{"id":"session"}'},
  ];

  setUp(() {
    deleted.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getDatabasesPath':
          return '.';
        case 'openDatabase':
          return {'id': 1};
        case 'query':
          final arguments = call.arguments as Map<dynamic, dynamic>;
          final sql = arguments['sql'] as String;
          if (sql == 'PRAGMA user_version') {
            return [
              {'user_version': 7},
            ];
          }
          return pending;
        case 'update':
          final arguments = call.arguments as Map<dynamic, dynamic>;
          if ((arguments['sql'] as String).startsWith('DELETE')) {
            deleted.add((arguments['arguments'] as List).single as int);
          }
          return 1;
        default:
          return null;
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'sync uploads dependencies in order and removes acknowledged items',
    () async {
      final requests = <http.Request>[];
      final repository = WorkoutRepository(
        baseUrl: 'https://example.test',
        client: MockClient((request) async {
          requests.add(request);
          return http.Response('{}', 200);
        }),
      );
      addTearDown(repository.close);

      expect(await repository.syncPending(), 3);
      expect(requests.map((request) => request.url.path), [
        '/api/v1/plans',
        '/api/v1/cycles',
        '/api/v1/workout-sessions',
      ]);
      expect(
        requests.map((request) => request.body),
        pending.map((item) => item['payload']),
      );
      expect(deleted, [1, 2, 3]);
    },
  );

  test(
    'failed upload preserves the failed item and later dependencies',
    () async {
      var attempts = 0;
      final repository = WorkoutRepository(
        baseUrl: 'https://example.test',
        client: MockClient((request) async {
          attempts++;
          return http.Response('{}', attempts == 1 ? 200 : 503);
        }),
      );
      addTearDown(repository.close);

      await expectLater(
        repository.syncPending(),
        throwsA(isA<http.ClientException>()),
      );
      expect(attempts, 2);
      expect(deleted, [1]);
    },
  );
}
