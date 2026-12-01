import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/app_language.dart';
import 'data/local_reminder_service.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LanguageController.instance.initialize(
    WidgetsBinding.instance.platformDispatcher.locale,
  );
  await LocalReminderService.instance.initialize();
  runApp(const GymHelperApp());
}

class GymHelperApp extends StatelessWidget {
  const GymHelperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LanguageController.instance,
      builder: (context, _) => MaterialApp(
        title: 'GymHelper',
        locale: LanguageController.instance.language.locale,
        supportedLocales: AppLanguage.values.map((language) => language.locale),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFBCDF75),
            brightness: Brightness.dark,
            surface: const Color(0xFF202329),
            primary: const Color(0xFFBCDF75),
            secondary: const Color(0xFF78C9DB),
            surfaceContainerLowest: const Color(0xFF14171B),
            surfaceContainerLow: const Color(0xFF24282E),
            surfaceContainer: const Color(0xFF272B31),
            surfaceContainerHigh: const Color(0xFF30353C),
            surfaceContainerHighest: const Color(0xFF363B43),
            onSurface: const Color(0xFFF2F3F1),
            onSurfaceVariant: const Color(0xFFA7ADB5),
            outline: const Color(0xFF68707A),
            outlineVariant: const Color(0xFF3A4049),
          ),
          scaffoldBackgroundColor: const Color(0xFF191C21),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF191C21),
            surfaceTintColor: Colors.transparent,
          ),
          navigationBarTheme: const NavigationBarThemeData(
            backgroundColor: Color(0xFF202329),
            indicatorColor: Color(0xFF394431),
            height: 72,
          ),
          dividerTheme: const DividerThemeData(color: Color(0xFF393D43)),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
        ),
        // Rebuild translated labels on a locale change while retaining screen state.
        home: HomeScreen(),
      ),
    );
  }
}
