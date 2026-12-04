import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'saved_card.dart';

/// Where the card blob lives. In the app: the iOS Keychain / Android Keystore;
/// in tests: memory.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// iOS Keychain (this device only, after first unlock - never synced to iCloud
/// and never restored onto another phone) / Android EncryptedSharedPreferences
/// backed by the Keystore. Encrypted at rest by the operating system.
class SecureStorageSecretStore implements SecretStore {
  const SecureStorageSecretStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// The customer's saved cards, scoped to one account on this phone.
///
/// Everything is stored as one JSON value inside the secure store - never in
/// SharedPreferences, files, logs, the backend or Firebase. Operations are
/// serialised so quick taps cannot interleave a read-modify-write and lose a
/// card.
class CardVault {
  CardVault({required this.store, required this.ownerId});

  final SecretStore store;

  /// The signed-in customer, so two accounts on one phone never see each
  /// other's cards.
  final String ownerId;

  static const int maxCards = 10;

  Future<void> _tail = Future.value();

  String get _key => 'otlop.saved_cards.v1.$ownerId';

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<List<SavedCard>> load() => _serial(_read);

  Future<List<SavedCard>> _read() async {
    try {
      final raw = await store.read(_key);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final cards = decoded.map(SavedCard.fromJson).whereType<SavedCard>().toList();
      cards.sort((a, b) => a.isDefault == b.isDefault ? 0 : (a.isDefault ? -1 : 1));
      return cards;
    } catch (_) {
      // An unreadable blob is treated as "no cards", never as a crash.
      return [];
    }
  }

  Future<void> _write(List<SavedCard> cards) => store.write(_key, jsonEncode(cards.map((c) => c.toJson()).toList()));

  /// One card by id (null when it was deleted meanwhile).
  Future<SavedCard?> byId(String id) async {
    for (final card in await load()) {
      if (card.id == id) return card;
    }
    return null;
  }

  /// The card already saved with this number, if any.
  Future<SavedCard?> byNumber(String number) async {
    final digits = CardRules.digitsOnly(number);
    for (final card in await load()) {
      if (card.number == digits) return card;
    }
    return null;
  }

  Future<SavedCard> add({
    required String holderName,
    required String number,
    required int expMonth,
    required int expYear,
    String? nickname,
    bool addedByScan = false,
  }) {
    return _serial(() async {
      final cards = await _read();
      final digits = CardRules.digitsOnly(number);
      if (cards.any((c) => c.number == digits)) throw const DuplicateCard();
      if (cards.length >= maxCards) throw const TooManyCards();
      final card = SavedCard(
        id: _newId(),
        holderName: holderName.trim(),
        number: digits,
        expMonth: expMonth,
        expYear: expYear,
        nickname: (nickname == null || nickname.trim().isEmpty) ? null : nickname.trim(),
        // The first card becomes the default automatically.
        isDefault: cards.isEmpty,
        addedByScan: addedByScan,
      );
      await _write([...cards, card]);
      return card;
    });
  }

  /// Change name / expiry / nickname; pass [number] only to replace the number.
  Future<SavedCard?> update(
    String id, {
    String? holderName,
    String? number,
    int? expMonth,
    int? expYear,
    String? nickname,
  }) {
    return _serial(() async {
      final cards = await _read();
      final index = cards.indexWhere((c) => c.id == id);
      if (index < 0) return null;
      final digits = number == null ? null : CardRules.digitsOnly(number);
      if (digits != null && cards.any((c) => c.id != id && c.number == digits)) throw const DuplicateCard();
      final updated = cards[index].copyWith(
        holderName: holderName?.trim(),
        number: digits,
        expMonth: expMonth,
        expYear: expYear,
        nickname: nickname?.trim(),
        clearNickname: nickname != null && nickname.trim().isEmpty,
      );
      cards[index] = updated;
      await _write(cards);
      return updated;
    });
  }

  Future<void> setDefault(String id) {
    return _serial(() async {
      final cards = await _read();
      if (!cards.any((c) => c.id == id)) return;
      await _write([for (final c in cards) c.copyWith(isDefault: c.id == id)]);
    });
  }

  Future<void> delete(String id) {
    return _serial(() async {
      var cards = await _read();
      final removed = cards.where((c) => c.id == id).toList();
      cards = cards.where((c) => c.id != id).toList();
      // Deleting the default hands the role to the next card.
      if (removed.any((c) => c.isDefault) && cards.isNotEmpty && !cards.any((c) => c.isDefault)) {
        cards[0] = cards[0].copyWith(isDefault: true);
      }
      if (cards.isEmpty) {
        await store.delete(_key);
      } else {
        await _write(cards);
      }
    });
  }

  Future<void> clearAll() => _serial(() => store.delete(_key));

  static final Random _random = Random.secure();

  static String _newId() => List.generate(16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

class DuplicateCard implements Exception {
  const DuplicateCard();
}

class TooManyCards implements Exception {
  const TooManyCards();
}
