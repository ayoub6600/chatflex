import 'package:flutter/widgets.dart';

/// Google's own button only exists on the web.
Widget googleSignInButton({required String locale, required double width}) =>
    const SizedBox.shrink();
