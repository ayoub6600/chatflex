import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_choice.dart';

/// A language the live interpreter speaks to the other person.
class TranslateLanguage {
  const TranslateLanguage(
    this.code, {
    required this.arabic,
    required this.native,
    required this.english,
    required this.flag,
  });

  /// The code the server knows (LiveCalls::LANGUAGES).
  final String code;
  final String arabic;

  /// Its own name, so the other person recognises it on the screen.
  final String native;
  final String english;
  final String flag;

  /// «🇹🇷 Türkçe»: the flag and its own name, readable by both people.
  String get label => '$flag $native';
}

/// Must match LiveCalls::LANGUAGES on the server. Treatment abroad (Turkey,
/// Tunisia, Egypt, Jordan, Germany, Italy) and trade (Turkey, China) first.
const translateLanguages = [
  TranslateLanguage(
    'en',
    arabic: 'الإنجليزية',
    native: 'English',
    english: 'English',
    flag: '🇬🇧',
  ),
  TranslateLanguage(
    'tr',
    arabic: 'التركية',
    native: 'Türkçe',
    english: 'Turkish',
    flag: '🇹🇷',
  ),
  TranslateLanguage(
    'it',
    arabic: 'الإيطالية',
    native: 'Italiano',
    english: 'Italian',
    flag: '🇮🇹',
  ),
  TranslateLanguage(
    'fr',
    arabic: 'الفرنسية',
    native: 'Français',
    english: 'French',
    flag: '🇫🇷',
  ),
  TranslateLanguage(
    'de',
    arabic: 'الألمانية',
    native: 'Deutsch',
    english: 'German',
    flag: '🇩🇪',
  ),
  TranslateLanguage(
    'es',
    arabic: 'الإسبانية',
    native: 'Español',
    english: 'Spanish',
    flag: '🇪🇸',
  ),
  TranslateLanguage(
    'zh',
    arabic: 'الصينية',
    native: '中文',
    english: 'Chinese',
    flag: '🇨🇳',
  ),
  TranslateLanguage(
    'ru',
    arabic: 'الروسية',
    native: 'Русский',
    english: 'Russian',
    flag: '🇷🇺',
  ),
];

TranslateLanguage? translateLanguageByCode(String? code) {
  for (final language in translateLanguages) {
    if (language.code == code) return language;
  }
  return null;
}

/// What the voice chat should reopen with after its screen closes: another
/// voice, or interpreter mode switched on, off or to another language.
class LiveRestart {
  const LiveRestart(this.voice, {this.translate, this.drive = false});
  final LiveVoice voice;

  /// «في السيارة»: the hands-free call for driving.
  final bool drive;

  /// The interpreter's language, or null for the normal voice chat.
  final TranslateLanguage? translate;
}

const _key = 'chatflex.translate_language';

/// The language picked last time, so it is first in the list next time.
Future<TranslateLanguage?> savedTranslateLanguage() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return translateLanguageByCode(prefs.getString(_key));
  } catch (_) {
    return null;
  }
}

Future<void> saveTranslateLanguage(TranslateLanguage language) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, language.code);
  } catch (_) {}
}

/// The list of languages for the interpreter. Returns the picked one, or null.
Future<TranslateLanguage?> pickTranslateLanguage(
  BuildContext context, {
  TranslateLanguage? current,
}) async {
  final l10n = context.l10n;
  final last = current ?? await savedTranslateLanguage();
  if (!context.mounted) return null;
  final ordered = [
    ?last,
    for (final language in translateLanguages)
      if (language.code != last?.code) language,
  ];
  return showModalBottomSheet<TranslateLanguage>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                l10n.translatePickTitle,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
              child: Text(
                l10n.translatePickHint.called,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: .65),
                  height: 1.4,
                ),
              ),
            ),
            for (final language in ordered)
              ListTile(
                key: ValueKey('translate-${language.code}'),
                leading: Text(
                  language.flag,
                  style: const TextStyle(fontSize: 26),
                ),
                title: Text(
                  Localizations.localeOf(context).languageCode == 'ar'
                      ? language.arabic
                      : language.english,
                ),
                subtitle: Text(language.native),
                trailing: language.code == current?.code
                    ? const Icon(
                        Icons.check_rounded,
                        color: ChatFlexColors.orange,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(language),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );
}
