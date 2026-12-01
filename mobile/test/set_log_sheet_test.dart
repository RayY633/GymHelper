import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymhelper/screens/set_log_sheet.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    ValueChanged<SetMeasurements?> onResult,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => onResult(
                await showModalBottomSheet<SetMeasurements>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      const SetLogSheet(targetReps: 8, initialWeightKg: 45),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('records actual reps and permits zero external weight', (
    tester,
  ) async {
    SetMeasurements? result;
    await mount(tester, (value) => result = value);
    expect(find.text('45.0'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '0');
    await tester.enterText(find.byType(TextFormField).at(1), '7');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('記錄並結束'));
    await tester.pumpAndSettle();
    expect(result!.weightKg, 0);
    expect(result!.actualReps, 7);
    expect(result!.rir, 2);
  });

  testWidgets('timer-only completion does not invent measured reps', (
    tester,
  ) async {
    SetMeasurements? result;
    await mount(tester, (value) => result = value);
    await tester.tap(find.text('僅結束計時'));
    await tester.pumpAndSettle();
    expect(result!.weightKg, isNull);
    expect(result!.actualReps, isNull);
    expect(result!.rir, isNull);
  });

  testWidgets('rejects non-finite loads and fractional actual reps', (
    tester,
  ) async {
    await mount(tester, (_) => fail('invalid measurements accepted'));
    await tester.enterText(find.byType(TextFormField).at(0), 'NaN');
    await tester.enterText(find.byType(TextFormField).at(1), '3.5');
    await tester.tap(find.text('記錄並結束'));
    await tester.pumpAndSettle();
    expect(find.text('請填寫 0 至 2000 kg，或留空'), findsOneWidget);
    expect(find.text('請填寫 0 至 1000 次'), findsOneWidget);
  });
}
