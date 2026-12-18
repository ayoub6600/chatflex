import 'dart:convert';

import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A question the phone answered by itself with no internet, waiting to be
/// saved to the account when the internet is back.
class OfflineExchange {
  OfflineExchange({
    required this.conversationKey,
    required this.content,
    required this.reply,
    required this.requestKey,
    required this.model,
    this.conversationId,
  });

  factory OfflineExchange.fromJson(Map<String, dynamic> json) =>
      OfflineExchange(
        conversationId: json['conversation_id'] as int?,
        conversationKey: json['conversation_key'] as String,
        content: json['content'] as String,
        reply: json['reply'] as String,
        requestKey: json['request_key'] as String,
        model: json['model'] as String,
      );

  /// Null for a chat that was started with no internet; made on sync.
  int? conversationId;

  /// Every offline message of one new chat shares this, so they land in
  /// the same chat on the server.
  final String conversationKey;
  final String content;
  final String reply;
  final String requestKey;
  final String model;

  Map<String, dynamic> toJson() => {
    'conversation_id': conversationId,
    'conversation_key': conversationKey,
    'content': content,
    'reply': reply,
    'request_key': requestKey,
    'model': model,
  };
}

/// Saved on the phone, so closing the app with no internet loses nothing.
class OfflineOutbox {
  OfflineOutbox({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  static final instance = OfflineOutbox();
  static const _key = 'offline_outbox';

  final Future<SharedPreferences> Function() _preferences;
  bool _flushing = false;

  Future<List<OfflineExchange>> all() async {
    try {
      final raw = (await _preferences()).getString(_key);
      if (raw == null) return [];
      return [
        for (final item in jsonDecode(raw) as List<dynamic>)
          OfflineExchange.fromJson(item as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> add(OfflineExchange exchange) async =>
      _write([...await all(), exchange]);

  Future<void> clear() => _write(const []);

  Future<void> _write(List<OfflineExchange> items) async {
    try {
      await (await _preferences()).setString(
        _key,
        jsonEncode([for (final item in items) item.toJson()]),
      );
    } catch (_) {}
  }

  /// Saves every waiting exchange in order. [onSynced] gets each one with
  /// its chat id and the saved reply's id. Stops quietly at the first
  /// network failure; an exchange the server refuses for good is dropped.
  Future<int> flush(
    ChatFlexApiClient api, {
    void Function(OfflineExchange exchange, int conversationId, int? replyId)?
    onSynced,
  }) async {
    if (_flushing) return 0;
    _flushing = true;
    var saved = 0;
    try {
      final items = await all();
      while (items.isNotEmpty) {
        final item = items.first;
        try {
          final id =
              item.conversationId ??
              await api.createConversation(
                String.fromCharCodes(item.content.runes.take(120)),
                requestKey: item.conversationKey,
              );
          for (final other in items) {
            if (other.conversationKey == item.conversationKey) {
              other.conversationId = id;
            }
          }
          final pair = await api.syncOfflineReply(
            id,
            content: item.content,
            reply: item.reply,
            requestKey: item.requestKey,
            model: item.model,
          );
          final replyId = pair.length > 1 ? pair.last['id'] : null;
          items.removeAt(0);
          await _write(items);
          saved++;
          onSynced?.call(item, id, replyId is int ? replyId : null);
        } on DioException catch (error) {
          final status = error.response?.statusCode;
          // No internet, a server hiccup or too many tries: next time.
          if (status == null || status >= 500 || status == 429) {
            await _write(items);
            break;
          }
          // The chat was deleted or the key was reused: nothing to save.
          items.removeAt(0);
          await _write(items);
        }
      }
    } finally {
      _flushing = false;
    }
    return saved;
  }
}
