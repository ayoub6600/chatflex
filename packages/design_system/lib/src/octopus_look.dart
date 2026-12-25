import 'package:flutter/widgets.dart';

import 'chatflex_theme.dart';

/// «أخطبوطي»: how a customer dressed their own cartoon octopus: its name,
/// colour, clothes, hat, glasses and character style. The server keeps it with
/// the account (`GET/PUT /api/v1/octopus`) so it is the same on every phone.
@immutable
class OctopusLook {
  const OctopusLook({
    this.name = '',
    this.skin = 'orange',
    this.outfit = 'none',
    this.hat = 'none',
    this.glasses = 'none',
    this.style = 'classic',
    this.bubble = true,
    this.character = 'octopus',
    this.tone = 'tan',
  });

  /// Who the character is: the octopus, an animal or a cartoon person.
  final String character;

  /// Skin tone for the cartoon people.
  final String tone;

  /// What the customer calls it (empty: «شات فليكس»).
  final String name;
  final String skin;
  final String outfit;
  final String hat;
  final String glasses;
  final String style;

  /// The round octopus floating at the top of the chat is shown.
  final bool bubble;

  static const classic = OctopusLook();

  /// Every option, the same lists as the server; the first is the default.
  static const skins = [
    'orange',
    'pink',
    'purple',
    'blue',
    'green',
    'gold',
    'red',
    'mint',
    'brown',
    'gray',
  ];
  static const outfits = [
    'none',
    'bowtie',
    'suit',
    'jersey',
    'farmla',
    'scarf',
    'hoodie',
  ];
  static const hats = [
    'none',
    'chechia',
    'cap',
    'crown',
    'headphones',
    'graduate',
    'chef',
    'flower',
    'hijab',
  ];
  static const glassesStyles = ['none', 'round', 'sun', 'star', 'heart'];
  static const styles = [
    'classic',
    'kitten',
    'bunny',
    'robot',
    'alien',
    'ninja',
  ];
  static const characters = [
    'octopus',
    'cat',
    'bear',
    'anime',
    'woman',
    'man',
    'girl',
    'boy',
    'haj',
    'hajja',
    'tuareg',
    'bride',
  ];

  /// Original Libyan-style characters: an old man with the red chechia and
  /// the white jard, a grandmother wrapped in her white rida with gold and a
  /// chin tattoo, a man from the south in the indigo veil, and a bride in
  /// red and gold.
  static const libyan = ['haj', 'hajja', 'tuareg', 'bride'];
  static const tones = ['light', 'tan', 'brown', 'dark'];

  /// A cartoon person (not the octopus or an animal).
  bool get isPerson => const {
    'anime',
    'woman',
    'man',
    'girl',
    'boy',
    'haj',
    'hajja',
    'tuareg',
    'bride',
  }.contains(character);

  /// Characters that may wear the hijab.
  static const hijabFits = {'woman', 'girl', 'anime', 'bride'};

  /// Wrapped characters (the rida, the indigo veil) wear no other hat.
  bool get isWrapped => character == 'hajja' || character == 'tuareg';

  /// The octopus's own decorations (kitten ears, robot…) only fit it.
  bool get isOctopus => character == 'octopus';

  /// The hats that fit this character (the hijab is for women and girls).
  List<String> get hatChoices => isWrapped
      ? const ['none']
      : hijabFits.contains(character)
      ? hats
      : hats.where((h) => h != 'hijab').toList();

  factory OctopusLook.fromJson(Map<String, dynamic>? json) {
    if (json == null) return classic;
    String pick(String key, List<String> options) {
      final value = json[key];
      return value is String && options.contains(value) ? value : options.first;
    }

    final name = json['name'];
    return OctopusLook(
      name: name is String ? name.trim() : '',
      skin: pick('skin', skins),
      outfit: pick('outfit', outfits),
      hat: pick('hat', hats),
      glasses: pick('glasses', glassesStyles),
      style: pick('style', styles),
      bubble: json['bubble'] != false,
      character: pick('character', characters),
      tone: pick('tone', ['tan', ...tones.where((t) => t != 'tan')]),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'skin': skin,
    'outfit': outfit,
    'hat': hat,
    'glasses': glasses,
    'style': style,
    'bubble': bubble,
    'character': character,
    'tone': tone,
  };

  OctopusLook copyWith({
    String? name,
    String? skin,
    String? outfit,
    String? hat,
    String? glasses,
    String? style,
    bool? bubble,
    String? character,
    String? tone,
  }) => OctopusLook(
    name: name ?? this.name,
    skin: skin ?? this.skin,
    outfit: outfit ?? this.outfit,
    hat: hat ?? this.hat,
    glasses: glasses ?? this.glasses,
    style: style ?? this.style,
    bubble: bubble ?? this.bubble,
    character: character ?? this.character,
    tone: tone ?? this.tone,
  );

  /// Head light, middle and shadow, then the arms.
  OctopusSkin get colors => OctopusSkin.of(skin);

  @override
  bool operator ==(Object other) =>
      other is OctopusLook &&
      other.name == name &&
      other.skin == skin &&
      other.outfit == outfit &&
      other.hat == hat &&
      other.glasses == glasses &&
      other.style == style &&
      other.bubble == bubble &&
      other.character == character &&
      other.tone == tone;

  @override
  int get hashCode => Object.hash(
    name,
    skin,
    outfit,
    hat,
    glasses,
    style,
    bubble,
    character,
    tone,
  );

  /// Skin colours for the cartoon people: light, shadow.
  (Color, Color) get toneColors => switch (tone) {
    'light' => (const Color(0xFFFFE0C7), const Color(0xFFE9B998)),
    'brown' => (const Color(0xFFC68B5E), const Color(0xFF9A6440)),
    'dark' => (const Color(0xFF8A5A3B), const Color(0xFF5E3B25)),
    _ => (const Color(0xFFF1C29A), const Color(0xFFD29A6E)),
  };
}

/// The four colours of one octopus skin.
@immutable
class OctopusSkin {
  const OctopusSkin(this.light, this.middle, this.shadow, this.arm);
  final Color light;
  final Color middle;
  final Color shadow;
  final Color arm;

  static OctopusSkin of(String skin) => switch (skin) {
    'pink' => const OctopusSkin(
      Color(0xFFFFB8D4),
      Color(0xFFFF6FA8),
      Color(0xFFC2185B),
      Color(0xFFE85A97),
    ),
    'purple' => const OctopusSkin(
      Color(0xFFCFB2FF),
      Color(0xFF9B6BFF),
      Color(0xFF5B2DB8),
      Color(0xFF8455F0),
    ),
    'blue' => const OctopusSkin(
      Color(0xFFA6D8FF),
      Color(0xFF4BA3F5),
      Color(0xFF1E5FA8),
      Color(0xFF3B8EE0),
    ),
    'green' => const OctopusSkin(
      Color(0xFFBDF0A8),
      Color(0xFF5CC46A),
      Color(0xFF2E7D32),
      Color(0xFF4CAF5A),
    ),
    'gold' => const OctopusSkin(
      Color(0xFFFFE89A),
      Color(0xFFF5C542),
      Color(0xFFB8860B),
      Color(0xFFE0AE2A),
    ),
    'red' => const OctopusSkin(
      Color(0xFFFFA294),
      Color(0xFFF0503C),
      Color(0xFFA82418),
      Color(0xFFD9402E),
    ),
    'mint' => const OctopusSkin(
      Color(0xFFBDF7E8),
      Color(0xFF4FD1B4),
      Color(0xFF1F8A72),
      Color(0xFF3CBFA2),
    ),
    'brown' => const OctopusSkin(
      Color(0xFFC9946A),
      Color(0xFF9C6644),
      Color(0xFF5E3A22),
      Color(0xFF8A5638),
    ),
    'gray' => const OctopusSkin(
      Color(0xFFD5D9E0),
      Color(0xFF9AA3B0),
      Color(0xFF5C6573),
      Color(0xFF8790A0),
    ),
    _ => const OctopusSkin(
      Color(0xFFFFAD61),
      ChatFlexColors.orange,
      Color(0xFFBD4C1E),
      ChatFlexColors.orangeStrong,
    ),
  };
}

/// The customer's character, as the app's own words should call it. Kept in
/// step with the saved look by whoever loads it.
OctopusLook calledLook = OctopusLook.classic;

extension CharacterCalled on String {
  /// This interface text with «الأخطبوط» replaced by the name the customer
  /// gave their character («شخصيتك» when it is another character without a
  /// name). The unnamed octopus keeps its own word.
  String get called {
    final name = calledLook.name.trim();
    if (name.isEmpty && calledLook.character == 'octopus') return this;
    final ar = name.isEmpty ? 'شخصيتك' : name;
    return replaceAll('للأخطبوط', 'ل$ar')
        .replaceAll('الأخطبوط', ar)
        .replaceAll('The octopus', name.isEmpty ? 'Your character' : name)
        .replaceAll('the octopus', name.isEmpty ? 'your character' : name)
        .replaceAll('Octopus eyes', name.isEmpty ? 'Its eyes' : "$name's eyes");
  }
}
