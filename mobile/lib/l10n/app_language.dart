import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'translations.dart';

enum AppLanguage {
  traditionalChinese(
    'zh_Hant',
    '繁體中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ),
  simplifiedChinese(
    'zh_Hans',
    '简体中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  ),
  english('en', 'English', Locale('en'));

  const AppLanguage(this.code, this.nativeName, this.locale);
  final String code, nativeName;
  final Locale locale;

  static AppLanguage forDevice(Locale locale) {
    if (locale.languageCode == 'zh') {
      return locale.scriptCode == 'Hans' ||
              locale.scriptCode != 'Hant' &&
                  ['CN', 'SG'].contains(locale.countryCode)
          ? simplifiedChinese
          : traditionalChinese;
    }
    return english;
  }
}

abstract class LanguagePreferences {
  Future<String?> read();
  Future<void> write(String value);
}

class DeviceLanguagePreferences implements LanguagePreferences {
  static const key = 'gymhelper.language';
  @override
  Future<String?> read() => SharedPreferencesAsync().getString(key);
  @override
  Future<void> write(String value) =>
      SharedPreferencesAsync().setString(key, value);
}

class LanguageController extends ChangeNotifier {
  LanguageController({LanguagePreferences? preferences})
    : _preferences = preferences ?? DeviceLanguagePreferences();
  static final instance = LanguageController();
  final LanguagePreferences _preferences;
  AppLanguage _language = AppLanguage.traditionalChinese;
  AppLanguage get language => _language;

  Future<void> initialize(Locale deviceLocale) async {
    String? saved;
    try {
      saved = await _preferences.read();
    } catch (_) {
      /* Use the device locale when preferences are unavailable. */
    }
    _language =
        AppLanguage.values
            .where((language) => language.code == saved)
            .firstOrNull ??
        AppLanguage.forDevice(deviceLocale);
    notifyListeners();
  }

  Future<void> select(AppLanguage language, {bool persist = true}) async {
    // Apply only after saving succeeds, so a failed write does not misrepresent
    // the language that will be restored on the next launch.
    if (persist) await _preferences.write(language.code);
    _language = language;
    notifyListeners();
  }
}

/// Translate interface text only. Never pass user-entered plan/muscle names.
/// Numbered placeholders are replaced in one pass to preserve literal user text.
String tr(String source, [List<Object?> arguments = const []]) =>
    translate(source, LanguageController.instance.language, arguments);

String translate(
  String source,
  AppLanguage language, [
  List<Object?> arguments = const [],
]) {
  final entry = translations[source];
  final template = switch (language) {
    AppLanguage.traditionalChinese => source,
    AppLanguage.simplifiedChinese => entry?.$1 ?? source,
    AppLanguage.english => entry?.$2 ?? source,
  };
  return template.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
    final index = int.parse(match[1]!);
    if (index >= arguments.length) {
      throw ArgumentError('Missing translation argument $index for $source');
    }
    return arguments[index]?.toString() ?? '';
  });
}
