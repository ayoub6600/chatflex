import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:api_client/api_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Which Google/Apple buttons this build may show, from the server's public
/// client ids. A provider without ids for this platform stays hidden.
class SocialSignInOptions {
  const SocialSignInOptions({
    this.googleClientId,
    this.appleWebServiceId,
    this.appleWebRedirectUri,
    this.appleNative = false,
  });

  static const none = SocialSignInOptions();

  factory SocialSignInOptions.fromServer(
    Map<String, dynamic> data, {
    required bool web,
    required bool ios,
  }) {
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    final google = data['google'] is Map ? data['google'] as Map : const {};
    final apple = data['apple'] is Map ? data['apple'] as Map : const {};
    final serviceId = text(apple['web_service_id']);
    final redirect = text(apple['web_redirect_uri']);
    return SocialSignInOptions(
      googleClientId: web
          ? text(google['web_client_id'])
          : ios
          ? text(google['ios_client_id'])
          : null,
      appleWebServiceId: web && redirect != null ? serviceId : null,
      appleWebRedirectUri: web && serviceId != null ? redirect : null,
      appleNative: ios && apple['ios_enabled'] == true,
    );
  }

  final String? googleClientId;
  final String? appleWebServiceId;
  final String? appleWebRedirectUri;
  final bool appleNative;

  bool get google => googleClientId != null;
  bool get apple => appleNative || appleWebServiceId != null;
  bool get any => google || apple;
}

/// A provider's proof of identity, to be checked by the ChatFlex server.
class SocialCredential {
  const SocialCredential({
    required this.provider,
    required this.idToken,
    this.nonce,
    this.name,
  });
  final String provider;
  final String idToken;
  final String? nonce;
  final String? name;
}

/// Runs the Google and Apple flows and turns them into ChatFlex sessions.
class SocialSignIn {
  SocialSignIn(this.api);

  final ChatFlexApiClient api;
  static Future<void>? _googleReady;

  bool get _web => kIsWeb;
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<SocialSignInOptions> load() async {
    if (!_web && !_ios) return SocialSignInOptions.none;
    final data = await api.socialSignInConfig();
    if (data == null) return SocialSignInOptions.none;
    final options = SocialSignInOptions.fromServer(data, web: _web, ios: _ios);
    if (options.apple && _ios && !await SignInWithApple.isAvailable()) {
      return SocialSignInOptions(googleClientId: options.googleClientId);
    }
    return options;
  }

  /// Must finish before the web Google button is rendered or iOS sign-in runs.
  Future<void> prepareGoogle(SocialSignInOptions options) {
    final clientId = options.googleClientId;
    if (clientId == null) return Future.value();
    return _googleReady ??= GoogleSignIn.instance
        .initialize(clientId: clientId)
        .catchError((Object error) {
          _googleReady = null;
          throw error;
        });
  }

  /// Google ID tokens from the web button (rendered by Google itself).
  Stream<SocialCredential> get googleWebCredentials => GoogleSignIn
      .instance
      .authenticationEvents
      .where((event) => event is GoogleSignInAuthenticationEventSignIn)
      .map((event) {
        final user = (event as GoogleSignInAuthenticationEventSignIn).user;
        return (user.authentication.idToken, user.displayName);
      })
      .where((pair) => pair.$1 != null)
      .map(
        (pair) => SocialCredential(
          provider: 'google',
          idToken: pair.$1!,
          name: pair.$2,
        ),
      );

  /// Native Google sign-in (iOS). Null when the person closes the sheet.
  Future<SocialCredential?> google(SocialSignInOptions options) async {
    await prepareGoogle(options);
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw const SocialSignInFailure('missing_token');
      return SocialCredential(
        provider: 'google',
        idToken: idToken,
        name: account.displayName,
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled ||
          error.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  /// Sign in with Apple, natively on iOS or in Apple's popup on the web.
  Future<SocialCredential?> apple(SocialSignInOptions options) async {
    final rawNonce = _nonce();
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: sha256.convert(utf8.encode(rawNonce)).toString(),
        webAuthenticationOptions: _web
            ? WebAuthenticationOptions(
                clientId: options.appleWebServiceId!,
                redirectUri: Uri.parse(options.appleWebRedirectUri!),
              )
            : null,
      );
      final idToken = credential.identityToken;
      if (idToken == null) throw const SocialSignInFailure('missing_token');
      // Apple shares the name only the first time; the server keeps it.
      final name = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
      return SocialCredential(
        provider: 'apple',
        idToken: idToken,
        nonce: rawNonce,
        name: name.isEmpty ? null : name,
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> exchange(SocialCredential credential) =>
      api.authenticateWithProvider(
        provider: credential.provider,
        idToken: credential.idToken,
        nonce: credential.nonce,
        name: credential.name,
        deviceName: _web ? 'ChatFlex web' : 'ChatFlex mobile',
      );

  static String _nonce() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }
}
