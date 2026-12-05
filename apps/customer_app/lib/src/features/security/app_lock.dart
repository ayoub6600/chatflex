import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Face ID / fingerprint (or the phone passcode) in front of the chats.
/// Off by default; the customer turns it on from the account sheet.
class AppLockSettings extends ChangeNotifier {
  AppLockSettings({
    Future<bool> Function(String reason)? authenticate,
    Future<bool> Function()? supported,
    Future<SharedPreferences> Function()? preferences,
    Future<bool> Function()? signedIn,
  }) : _authenticate = authenticate ?? _deviceAuthenticate,
       _supported = supported ?? _deviceSupported,
       _preferences = preferences ?? SharedPreferences.getInstance,
       _signedIn = signedIn ?? _hasSession;

  static const _key = 'chatflex_app_lock';

  /// Locks again after this long in the background.
  static const relockAfter = Duration(seconds: 30);

  final Future<bool> Function(String reason) _authenticate;
  final Future<bool> Function() _supported;
  final Future<SharedPreferences> Function() _preferences;
  final Future<bool> Function() _signedIn;

  static Future<bool> _hasSession() async {
    try {
      return await const FlutterSecureStorage().read(key: 'chatflex_session') !=
          null;
    } catch (_) {
      return false;
    }
  }

  /// Goes up each time someone signs out from the lock screen, so the chat
  /// drops the account and shows the sign-in / visitor screen.
  int signOuts = 0;

  bool _enabled = false;
  bool get enabled => _enabled;

  bool _locked = false;
  bool get locked => _locked;

  static Future<bool> _deviceAuthenticate(String reason) =>
      LocalAuthentication().authenticate(localizedReason: reason);

  static Future<bool> _deviceSupported() async {
    if (kIsWeb) return false;
    try {
      return await LocalAuthentication().isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<void> load() async {
    try {
      final prefs = await _preferences();
      _enabled = prefs.getBool(_key) ?? false;
      // Nothing to protect without an account (signed out, or a fresh
      // install that still had an old setting): never lock then.
      if (_enabled && !await _signedIn()) {
        _enabled = false;
        await prefs.setBool(_key, false);
      }
      _locked = _enabled;
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> supported() => _supported();

  /// Turning the lock on asks for Face ID once, so nobody gets locked out.
  Future<bool> setEnabled(bool value, String reason) async {
    if (value && !await unlockWith(reason, turningOn: true)) return false;
    _enabled = value;
    _locked = false;
    notifyListeners();
    try {
      final prefs = await _preferences();
      await prefs.setBool(_key, value);
    } catch (_) {}
    return true;
  }

  /// Signing out turns the lock off: the next person starts fresh.
  Future<void> turnOff() async {
    _enabled = false;
    _locked = false;
    notifyListeners();
    try {
      final prefs = await _preferences();
      await prefs.setBool(_key, false);
    } catch (_) {}
  }

  /// «Sign out» on the lock screen, for when Face ID won't work: forgets the
  /// account on this phone (chats stay safe on the server) and opens the app.
  Future<void> signOutFromLock() async {
    try {
      await const FlutterSecureStorage().delete(key: 'chatflex_session');
    } catch (_) {}
    signOuts++;
    await turnOff();
  }

  void lock() {
    if (_enabled && !_locked) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<bool> unlockWith(String reason, {bool turningOn = false}) async {
    bool ok;
    try {
      ok = await _authenticate(reason);
    } catch (_) {
      ok = false;
    }
    if (ok && !turningOn) {
      _locked = false;
      notifyListeners();
    }
    return ok;
  }
}

/// Covers the app with the lock screen while locked, and locks again when
/// the app has been in the background for a while.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.settings, required this.child});

  final AppLockSettings settings;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  DateTime? _leftAt;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The Face ID prompt itself sends the app to "inactive"; ignore that.
    if (_asking) return;
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null &&
          DateTime.now().difference(left) >= AppLockSettings.relockAfter) {
        widget.settings.lock();
      }
      if (widget.settings.locked) _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      await widget.settings.unlockWith(context.l10n.appLockReason);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.settings.locked) return widget.child;
    final l10n = context.l10n;
    return Stack(
      children: [
        // Keep the chat alive underneath, but hidden and untouchable.
        Offstage(child: widget.child),
        Positioned.fill(
          child: Material(
            key: const ValueKey('app-lock'),
            child: Stack(
              children: [
                const GlassBackdrop(),
                SafeArea(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const ChatFlexMark(size: 84),
                        const SizedBox(height: 18),
                        Text(
                          l10n.appLocked,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          key: const ValueKey('app-unlock'),
                          onPressed: _unlock,
                          icon: const Icon(Icons.face_retouching_natural),
                          label: Text(l10n.appUnlock),
                        ),
                        const SizedBox(height: 8),
                        // Face ID cancelled or not working: never a dead end.
                        TextButton(
                          key: const ValueKey('app-lock-sign-out'),
                          onPressed: widget.settings.signOutFromLock,
                          child: Text(l10n.appLockSignOut),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lets screens below reach the lock settings (for the on/off switch).
class AppLockScope extends InheritedNotifier<AppLockSettings> {
  const AppLockScope({
    super.key,
    required AppLockSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static AppLockSettings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLockScope>()?.notifier;
}
