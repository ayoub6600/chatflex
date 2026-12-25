import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A voice for the voice chat. [id] is the Gemini voice name the server allows.
class LiveVoice {
  const LiveVoice(this.id, {required this.female});
  final String id;
  final bool female;

  String label(ChatFlexLocalizations l10n) => switch (id) {
    'Sulafat' => l10n.voiceWarmFemale,
    'Aoede' => l10n.voiceLightFemale,
    'Leda' => l10n.voiceYoungFemale,
    'Kore' => l10n.voiceCalmFemale,
    'Puck' => l10n.voiceCheerfulMale,
    'Achird' => l10n.voiceFriendlyMale,
    'Orus' => l10n.voiceSteadyMale,
    _ => l10n.voiceCalmMale,
  };
}

/// Must match LiveCalls::VOICES on the server.
const liveVoices = [
  LiveVoice('Sulafat', female: true),
  LiveVoice('Aoede', female: true),
  LiveVoice('Leda', female: true),
  LiveVoice('Kore', female: true),
  LiveVoice('Puck', female: false),
  LiveVoice('Achird', female: false),
  LiveVoice('Orus', female: false),
  LiveVoice('Charon', female: false),
];

const _key = 'chatflex.live_voice';

LiveVoice liveVoiceById(String? id) => liveVoices.firstWhere(
  (voice) => voice.id == id,
  orElse: () => liveVoices.first,
);

/// The voice the person picked last time, kept on this phone.
Future<LiveVoice> savedLiveVoice() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return liveVoiceById(prefs.getString(_key));
  } catch (_) {
    return liveVoices.first;
  }
}

Future<void> saveLiveVoice(LiveVoice voice) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, voice.id);
  } catch (_) {}
}

/// The list of voices, women then men. Returns the picked one, or null.
Future<LiveVoice?> pickLiveVoice(BuildContext context, LiveVoice current) {
  final l10n = context.l10n;
  Widget group(String title, bool female) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 4),
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      for (final voice in liveVoices.where((voice) => voice.female == female))
        ListTile(
          key: ValueKey('voice-${voice.id}'),
          leading: Icon(
            female ? Icons.face_3_rounded : Icons.face_6_rounded,
            color: ChatFlexColors.orange,
          ),
          title: Text(voice.label(l10n)),
          trailing: voice.id == current.id
              ? const Icon(Icons.check_rounded, color: ChatFlexColors.orange)
              : null,
          onTap: () => Navigator.of(context).pop(voice),
        ),
    ],
  );
  return showModalBottomSheet<LiveVoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                l10n.voicePickTitle.called,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            group(l10n.voiceFemale, true),
            group(l10n.voiceMale, false),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );
}
