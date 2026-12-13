import 'package:shared_preferences/shared_preferences.dart';

/// A friend's invite link (`/i/CODE` opens `/app/?ref=CODE`): the code is kept
/// on the device until the visitor signs in, then entered for them.
class PendingInvite {
  PendingInvite._();

  static const _key = 'chatflex_pending_invite';
  static final _valid = RegExp(r'^[A-Z0-9]{4,12}$');

  /// The `ref` code in [link], if it looks like an invite code.
  static String? codeIn(Uri link) {
    final code = link.queryParameters['ref']?.trim().toUpperCase();
    return code != null && _valid.hasMatch(code) ? code : null;
  }

  /// Remembers the code from the page address (web), once.
  static Future<void> capture(Uri link) async {
    final code = codeIn(link);
    if (code == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, code);
  }

  /// Enters a remembered code after sign-in. Returns true when it was
  /// accepted. The code is forgotten once the server answered either way.
  static Future<bool> redeem(Future<String?> Function(String code) join) async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_key);
    if (code == null) return false;
    final problem = await join(code);
    await prefs.remove(_key);
    return problem == null;
  }
}
