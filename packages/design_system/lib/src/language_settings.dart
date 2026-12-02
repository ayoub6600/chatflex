import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/chatflex_localizations.dart';

extension ChatFlexLocalizationContext on BuildContext {
  ChatFlexLocalizations get l10n =>
      Localizations.of<ChatFlexLocalizations>(this, ChatFlexLocalizations) ??
      lookupChatFlexLocalizations(const Locale('ar'));
}

/// Stores an interface preference only. Conversation content is never translated.
class LanguageSettings extends ChangeNotifier {
  LanguageSettings({required this.storageKey});
  final String storageKey;
  Locale _locale = const Locale('ar');
  bool _saving = false;
  bool _disposed = false;
  int _revision = 0;

  Locale get locale => _locale;
  bool get saving => _saving;

  Future<void> load() async {
    final revision = _revision;
    try {
      final preferences = await SharedPreferences.getInstance();
      final language = preferences.getString(storageKey);
      if (_disposed || revision != _revision) return;
      _locale = Locale(language == 'en' ? 'en' : 'ar');
      notifyListeners();
    } catch (_) {
      // Keep Arabic when device storage is unavailable or contains invalid data.
    }
  }

  Future<bool> select(String language) async {
    if (_saving || !const {'ar', 'en'}.contains(language)) return false;
    if (_locale.languageCode == language) return true;
    final previous = _locale;
    final revision = ++_revision;
    _saving = true;
    _locale = Locale(language);
    notifyListeners();
    var saved = false;
    try {
      final preferences = await SharedPreferences.getInstance();
      saved = await preferences.setString(storageKey, language);
    } catch (_) {
      // Roll back the displayed selection if saving failed.
    }
    if (!_disposed && revision == _revision) {
      _saving = false;
      if (!saved) _locale = previous;
      notifyListeners();
    }
    return saved;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class LanguageSettingsScope extends InheritedNotifier<LanguageSettings> {
  const LanguageSettingsScope({
    super.key,
    required LanguageSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static LanguageSettings? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LanguageSettingsScope>()
      ?.notifier;
}

/// Available before sign-in and throughout the customer and owner applications.
class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = LanguageSettingsScope.maybeOf(context);
    if (settings == null) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: context.l10n.language,
      enabled: !settings.saving,
      initialValue: settings.locale.languageCode,
      icon: const Icon(Icons.translate_rounded),
      onSelected: (language) async {
        final saved = await settings.select(language);
        if (!saved && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.languageSaveError)),
          );
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: 'ar',
          checked: settings.locale.languageCode == 'ar',
          child: const Text('العربية', textDirection: TextDirection.rtl),
        ),
        CheckedPopupMenuItem(
          value: 'en',
          checked: settings.locale.languageCode == 'en',
          child: const Text('English', textDirection: TextDirection.ltr),
        ),
      ],
    );
  }
}
