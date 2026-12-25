import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeSettings extends ChangeNotifier {
  static const _key = 'chatflex_theme_mode';
  ThemeMode _mode = ThemeMode.system;
  int _revision = 0;
  bool _disposed = false;
  bool _saving = false;

  ThemeMode get mode => _mode;

  Future<void> load() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_key);
      if (_disposed || revision != _revision) return;
      _mode =
          ThemeMode.values.where((item) => item.name == name).firstOrNull ??
          ThemeMode.system;
      notifyListeners();
    } catch (_) {
      // Use the device preference if local storage is unavailable.
    }
  }

  Future<bool> select(ThemeMode value) async {
    if (_saving) return true;
    _saving = true;
    final previous = _mode;
    final revision = ++_revision;
    _mode = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (await prefs.setString(_key, value.name)) {
        _saving = false;
        return true;
      }
    } catch (_) {
      // Restore the previous selection if it could not be persisted.
    }
    _saving = false;
    if (!_disposed && revision == _revision) {
      _mode = previous;
      notifyListeners();
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ThemeSettingsScope extends InheritedNotifier<ThemeSettings> {
  const ThemeSettingsScope({
    super.key,
    required ThemeSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static ThemeSettings of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ThemeSettingsScope>()!
      .notifier!;
}

class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key, this.onMemory});

  /// Opens «ذاكرتي»; null when signed out.
  final VoidCallback? onMemory;

  @override
  Widget build(BuildContext context) {
    final settings = ThemeSettingsScope.of(context);
    final choices = <(ThemeMode, IconData, String, String)>[
      (
        ThemeMode.system,
        Icons.brightness_auto_outlined,
        context.l10n.deviceTheme,
        context.l10n.deviceThemeHint,
      ),
      (
        ThemeMode.light,
        Icons.light_mode_outlined,
        context.l10n.warmTheme,
        context.l10n.warmThemeHint,
      ),
      (
        ThemeMode.dark,
        Icons.dark_mode_outlined,
        context.l10n.darkTheme,
        context.l10n.carbonOrange,
      ),
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onMemory != null) ...[
              ListTile(
                key: const ValueKey('settings-memory'),
                leading: const Text('🧠', style: TextStyle(fontSize: 22)),
                title: Text(context.l10n.memoryTitle),
                subtitle: Text(context.l10n.memoryToggle.called),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: onMemory,
              ),
              const Divider(),
            ],
            ListTile(
              leading: const Icon(Icons.translate_rounded),
              title: Text(context.l10n.language),
              trailing: const LanguageMenu(),
            ),
            const Divider(),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                context.l10n.appearance,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(context.l10n.savedOnDevice),
            ),
            for (final (mode, icon, title, subtitle) in choices)
              Semantics(
                selected: settings.mode == mode,
                child: ListTile(
                  leading: Icon(icon),
                  title: Text(title),
                  subtitle: Text(subtitle),
                  selected: settings.mode == mode,
                  trailing: settings.mode == mode
                      ? Icon(Icons.check_circle)
                      : null,
                  onTap: () async {
                    final saved = await settings.select(mode);
                    if (!saved && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.l10n.appearanceSaveError),
                        ),
                      );
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
