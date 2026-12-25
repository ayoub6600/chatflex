import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «أخطبوطي»: the customer's octopus, kept on the phone so it shows at once
/// and on the server so it is the same on every phone.
class OctopusStore extends ValueNotifier<OctopusLook> {
  OctopusStore({this.load, this.save}) : super(OctopusLook.classic) {
    calledLook = value;
  }

  /// The app's own words follow the character's name at once.
  @override
  set value(OctopusLook look) {
    calledLook = look;
    super.value = look;
  }

  /// `GET /api/v1/octopus`; null for visitors without an account.
  Future<Map<String, dynamic>> Function()? load;

  /// `PUT /api/v1/octopus`.
  Future<Map<String, dynamic>> Function(Map<String, dynamic>)? save;

  static const _key = 'chatflex_octopus_look_v1';

  /// The look saved on this phone, then the account's.
  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved != null) {
        value = OctopusLook.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      }
    } catch (_) {}
    await refresh();
  }

  Future<void> refresh() async {
    final load = this.load;
    if (load == null) return;
    try {
      final look = OctopusLook.fromJson(await load());
      value = look;
      unawaited(_keep(look));
    } catch (_) {
      // Offline or an older server: the phone's copy stays.
    }
  }

  /// Saves on the server first; throws when it could not.
  Future<void> update(OctopusLook look) async {
    final save = this.save;
    final saved = save == null
        ? look
        : OctopusLook.fromJson(await save(look.toJson()));
    value = saved;
    await _keep(saved);
  }

  /// Signed out: back to the classic octopus.
  Future<void> reset() async {
    value = OctopusLook.classic;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }

  Future<void> _keep(OctopusLook look) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(look.toJson()));
    } catch (_) {}
  }
}

/// The name of one option, in the customer's language.
String octopusOptionLabel(ChatFlexLocalizations l10n, String option) =>
    switch (option) {
      'octopus' => l10n.octopusOptOctopus,
      'cat' => l10n.octopusOptCat,
      'bear' => l10n.octopusOptBear,
      'anime' => l10n.octopusOptAnime,
      'woman' => l10n.octopusOptWoman,
      'man' => l10n.octopusOptMan,
      'girl' => l10n.octopusOptGirl,
      'boy' => l10n.octopusOptBoy,
      'haj' => l10n.octopusOptHaj,
      'hajja' => l10n.octopusOptHajja,
      'tuareg' => l10n.octopusOptTuareg,
      'bride' => l10n.octopusOptBride,
      'brown' => l10n.octopusOptBrown,
      'gray' => l10n.octopusOptGray,
      'hijab' => l10n.octopusOptHijab,
      'classic' => l10n.octopusOptClassic,
      'kitten' => l10n.octopusOptKitten,
      'bunny' => l10n.octopusOptBunny,
      'robot' => l10n.octopusOptRobot,
      'alien' => l10n.octopusOptAlien,
      'ninja' => l10n.octopusOptNinja,
      'orange' => l10n.octopusOptOrange,
      'pink' => l10n.octopusOptPink,
      'purple' => l10n.octopusOptPurple,
      'blue' => l10n.octopusOptBlue,
      'green' => l10n.octopusOptGreen,
      'gold' => l10n.octopusOptGold,
      'red' => l10n.octopusOptRed,
      'mint' => l10n.octopusOptMint,
      'bowtie' => l10n.octopusOptBowtie,
      'suit' => l10n.octopusOptSuit,
      'jersey' => l10n.octopusOptJersey,
      'farmla' => l10n.octopusOptFarmla,
      'scarf' => l10n.octopusOptScarf,
      'hoodie' => l10n.octopusOptHoodie,
      'chechia' => l10n.octopusOptChechia,
      'cap' => l10n.octopusOptCap,
      'crown' => l10n.octopusOptCrown,
      'headphones' => l10n.octopusOptHeadphones,
      'graduate' => l10n.octopusOptGraduate,
      'chef' => l10n.octopusOptChef,
      'flower' => l10n.octopusOptFlower,
      'round' => l10n.octopusOptRound,
      'sun' => l10n.octopusOptSun,
      'star' => l10n.octopusOptStar,
      'heart' => l10n.octopusOptHeart,
      _ => l10n.octopusOptNone,
    };

/// The name of a skin tone for the cartoon people.
String toneLabel(ChatFlexLocalizations l10n, String tone) => switch (tone) {
  'light' => l10n.toneLight,
  'brown' => l10n.toneBrown,
  'dark' => l10n.toneDark,
  _ => l10n.toneTan,
};

/// How the octopus feels about a reply, from the emoji it reacted with and
/// the words of the reply: it laughs with a joke, cares with bad news…
OctopusFeeling feelingForReply(String reply, {String? reaction}) {
  bool has(List<String> words) => words.any(reply.contains);
  if (reaction == '😂' || has(['😂', '🤣', 'ههه', 'هههه', '😆', '😄'])) {
    return OctopusFeeling.laughing;
  }
  if (reaction == '🎉' ||
      reaction == '🔥' ||
      reaction == '👏' ||
      has(['🎉', '🥳', 'مبروك', 'مبرووك', 'ألف مبروك', 'congrat'])) {
    return OctopusFeeling.excited;
  }
  if (reaction == '😢' ||
      reaction == '🙏' ||
      has(['😢', '💔', 'الله يرحم', 'سلامتك', 'معليش', 'ربي يصبر', 'sorry'])) {
    return OctopusFeeling.caring;
  }
  if (reaction == '😮' || has(['😮', '😲', 'واو', 'يا سلام', 'wow'])) {
    return OctopusFeeling.surprised;
  }
  return OctopusFeeling.happy;
}
