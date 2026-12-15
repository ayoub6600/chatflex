import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as google_web;

/// Google renders its own button on the web; the ID token then arrives on
/// [GoogleSignIn.instance.authenticationEvents].
Widget googleSignInButton({required String locale, required double width}) =>
    google_web.renderButton(
      configuration: google_web.GSIButtonConfiguration(
        text: google_web.GSIButtonText.signinWith,
        shape: google_web.GSIButtonShape.pill,
        size: google_web.GSIButtonSize.large,
        theme: google_web.GSIButtonTheme.filledBlack,
        locale: locale,
        minimumWidth: width.clamp(200, 400),
      ),
    );
