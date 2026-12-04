import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the account, the chat list and the last opened chats on the phone,
/// so they can still be read with no internet. Never stores the session
/// token (that stays in the secure keychain). Every call fails quietly.
class ChatCache {
  ChatCache({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferences;

  static const _userKey = 'chat_cache_user';
  static const _historyKey = 'chat_cache_history';
  static const _openedKey = 'chat_cache_opened';
  static const _messagesPrefix = 'chat_cache_messages_';

  /// How many chats keep their messages offline.
  static const keptChats = 20;

  Future<void> saveUser(Map<String, dynamic> user) =>
      _write(_userKey, {'name': user['name'], 'email': user['email']});

  Future<Map<String, dynamic>?> user() async =>
      (await _read(_userKey)) as Map<String, dynamic>?;

  Future<void> saveHistory(List<Map<String, dynamic>> history) =>
      _write(_historyKey, history);

  Future<List<Map<String, dynamic>>?> history() async =>
      ((await _read(_historyKey)) as List<dynamic>?)
          ?.cast<Map<String, dynamic>>();

  Future<void> saveMessages(int id, List<Map<String, dynamic>> messages) async {
    try {
      final prefs = await _preferences();
      final opened = (prefs.getStringList(_openedKey) ?? [])
        ..remove('$id')
        ..insert(0, '$id');
      for (final old in opened.skip(keptChats)) {
        await prefs.remove('$_messagesPrefix$old');
      }
      await prefs.setStringList(_openedKey, opened.take(keptChats).toList());
      await prefs.setString(
        '$_messagesPrefix$id',
        jsonEncode([
          for (final message in messages)
            {
              'id': message['id'],
              'role': message['role'],
              'content': message['content'],
              'rating': message['rating'],
            },
        ]),
      );
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>?> messages(int id) async =>
      ((await _read('$_messagesPrefix$id')) as List<dynamic>?)
          ?.cast<Map<String, dynamic>>();

  Future<void> forget(int id) async {
    try {
      final prefs = await _preferences();
      await prefs.remove('$_messagesPrefix$id');
      await prefs.setStringList(
        _openedKey,
        (prefs.getStringList(_openedKey) ?? [])..remove('$id'),
      );
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final prefs = await _preferences();
      for (final key in prefs.getKeys().where(
        (key) => key.startsWith('chat_cache_'),
      )) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }

  Future<void> _write(String key, Object value) async {
    try {
      final prefs = await _preferences();
      await prefs.setString(key, jsonEncode(value));
    } catch (_) {}
  }

  Future<Object?> _read(String key) async {
    try {
      final prefs = await _preferences();
      final raw = prefs.getString(key);
      return raw == null ? null : jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
}
