import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../voice/device_voice.dart';
import '../voice/natural_voice.dart';

const _lastChildKey = 'chatflex.story_last_child';

/// Writes a story and returns the conversation and saved message ids.
/// [onText] gets the story as it is written.
typedef StoryWriter =
    Future<({int conversation, int message, String text})> Function(
      String title,
      String request,
      void Function(String text) onText,
    );

/// One part of the story in the natural voice, and how many parts there are.
typedef StorySpeech = Future<({Uint8List audio, int parts})> Function(
  int conversation,
  int message,
  int part,
);

enum StoryAge { small, middle, big }

enum StoryTheme {
  sleep,
  courage,
  honesty,
  sharing,
  clean,
  space,
  sea,
  desert,
  animals,
}

/// «قصص الأطفال»: a new story in Libyan Arabic, starring the child by name,
/// read aloud in the storyteller voice.
class StoryPage extends StatefulWidget {
  const StoryPage({
    super.key,
    required this.write,
    required this.speech,
    this.playback,
    this.phoneVoice,
  });

  factory StoryPage.forApi(ChatFlexApiClient api, {Key? key}) => StoryPage(
    key: key,
    write: (title, request, onText) async {
      final key = _requestKey();
      final id = await api.createConversation(title, requestKey: key);
      final messages = await api.sendMessage(
        id,
        request,
        requestKey: _requestKey(),
        persona: 'storyteller',
        tools: false,
        onText: onText,
      );
      final story = messages.lastWhere((m) => m['role'] == 'assistant');
      return (
        conversation: id,
        message: story['id'] as int,
        text: story['content'] as String,
      );
    },
    speech: api.storySpeech,
  );

  final StoryWriter write;
  final StorySpeech speech;
  final SpeechPlayback? playback;

  /// The phone's own voice, when the natural voice can't read the story.
  final Future<void> Function(String text)? phoneVoice;

  @override
  State<StoryPage> createState() => _StoryPageState();
}

String _requestKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// What the storyteller is asked, always in Arabic: the story is Libyan.
String storyRequest({
  required String name,
  required StoryAge age,
  required StoryTheme theme,
  String lesson = '',
}) {
  final ageText = switch (age) {
    StoryAge.small => 'من 3 لـ 5 سنين',
    StoryAge.middle => 'من 6 لـ 8 سنين',
    StoryAge.big => 'من 9 لـ 12 سنة',
  };
  final themeText = switch (theme) {
    StoryTheme.sleep => 'قصة هادية للنوم',
    StoryTheme.courage => 'الشجاعة',
    StoryTheme.honesty => 'الصدق',
    StoryTheme.sharing => 'المشاركة ومساعدة الغير',
    StoryTheme.clean => 'النظافة وغسيل السنون',
    StoryTheme.space => 'مغامرة في الفضاء',
    StoryTheme.sea => 'مغامرة في البحر',
    StoryTheme.desert => 'مغامرة في الصحرا الليبية',
    StoryTheme.animals => 'صحبة مع الحيوانات',
  };
  final learn = lesson.trim();
  return 'احكيلي قصة أطفال بطلها «${name.trim()}»، وعمره $ageText. '
      'الموضوع: $themeText.'
      '${learn.isEmpty ? '' : ' نبيه يتعلم منها: $learn.'}';
}

class _StoryPageState extends State<StoryPage> {
  final _name = TextEditingController();
  final _lesson = TextEditingController();
  var _age = StoryAge.middle;
  var _theme = StoryTheme.sleep;
  bool _writing = false;
  bool _loadingVoice = false;
  bool _speaking = false;
  String _text = '';
  ({int conversation, int message, String text})? _story;
  late final SpeechPlayback _playback =
      widget.playback ?? NaturalSpeechPlayback();
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreName());
  }

  Future<void> _restoreName() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getString(_lastChildKey);
      if (last != null && _name.text.isEmpty && mounted) _name.text = last;
    } catch (_) {}
  }

  @override
  void dispose() {
    ++_generation;
    _name.dispose();
    _lesson.dispose();
    unawaited(_playback.dispose());
    if (_speaking && widget.playback == null) {
      unawaited(DeviceVoice.instance.stopSpeaking());
    }
    super.dispose();
  }

  Future<void> _tell() async {
    final l10n = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.storiesNameMissing)));
      return;
    }
    FocusScope.of(context).unfocus();
    await _stop();
    setState(() {
      _writing = true;
      _text = '';
      _story = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastChildKey, name);
    } catch (_) {}
    try {
      final story = await widget.write(
        l10n.storiesConversationTitle(name),
        storyRequest(
          name: name,
          age: _age,
          theme: _theme,
          lesson: _lesson.text,
        ),
        (text) {
          if (mounted) setState(() => _text = text);
        },
      );
      if (!mounted) return;
      setState(() {
        _story = story;
        _text = story.text;
        _writing = false;
      });
      await _listen();
    } catch (_) {
      if (!mounted) return;
      setState(() => _writing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.storiesFailed)));
    }
  }

  /// Plays the parts one after another, fetching the next while one plays.
  Future<void> _listen() async {
    final story = _story;
    if (story == null) return;
    final generation = ++_generation;
    setState(() => _loadingVoice = true);
    var part = 0;
    try {
      var total = 1;
      var next = widget.speech(story.conversation, story.message, 0);
      while (part < total) {
        final got = await next;
        if (!mounted || generation != _generation) return;
        total = got.parts;
        if (part + 1 < total) {
          next = widget.speech(story.conversation, story.message, part + 1);
          next.ignore();
        }
        await _playback.play(got.audio, () {
          if (mounted && generation == _generation) {
            setState(() {
              _loadingVoice = false;
              _speaking = true;
            });
          }
        });
        if (!mounted || generation != _generation) return;
        part++;
      }
    } catch (_) {
      if (!mounted || generation != _generation) return;
      // Nothing heard yet: the phone's voice reads it so the child isn't kept waiting.
      if (part == 0) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.storiesPhoneVoice)));
        setState(() {
          _loadingVoice = false;
          _speaking = true;
        });
        try {
          await (widget.phoneVoice ??
              (text) =>
                  DeviceVoice.instance.speak(text, 'ar', () {}))(story.text);
        } catch (_) {}
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _loadingVoice = false;
          _speaking = false;
        });
      }
    }
  }

  Future<void> _stop() async {
    ++_generation;
    final wasSpeaking = _speaking;
    if (mounted) {
      setState(() {
        _loadingVoice = false;
        _speaking = false;
      });
    }
    await _playback.stop();
    if (wasSpeaking && widget.playback == null) {
      try {
        await DeviceVoice.instance.stopSpeaking();
      } catch (_) {}
    }
  }

  String _ageLabel(ChatFlexLocalizations l10n, StoryAge age) => switch (age) {
    StoryAge.small => l10n.storiesAgeSmall,
    StoryAge.middle => l10n.storiesAgeMiddle,
    StoryAge.big => l10n.storiesAgeBig,
  };

  String _themeLabel(ChatFlexLocalizations l10n, StoryTheme theme) =>
      switch (theme) {
        StoryTheme.sleep => l10n.storyThemeSleep,
        StoryTheme.courage => l10n.storyThemeCourage,
        StoryTheme.honesty => l10n.storyThemeHonesty,
        StoryTheme.sharing => l10n.storyThemeSharing,
        StoryTheme.clean => l10n.storyThemeClean,
        StoryTheme.space => l10n.storyThemeSpace,
        StoryTheme.sea => l10n.storyThemeSea,
        StoryTheme.desert => l10n.storyThemeDesert,
        StoryTheme.animals => l10n.storyThemeAnimals,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final busy = _writing;
    final mood = _speaking
        ? OctopusMood.speaking
        : (_writing || _loadingVoice)
        ? OctopusMood.thinking
        : OctopusMood.idle;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.storiesTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Center(
              child: OctopusCharacter(
                mood: mood,
                size: 140,
                mouth: _speaking ? () => _playback.mouth : null,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.storiesIntro,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            if (_story == null && !_writing) ...[
              TextField(
                key: const ValueKey('story-name'),
                controller: _name,
                maxLength: 30,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.storiesChildName,
                  prefixIcon: const Icon(Icons.child_care_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Text(l10n.storiesAge, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final age in StoryAge.values)
                    ChoiceChip(
                      key: ValueKey('story-age-${age.name}'),
                      label: Text(_ageLabel(l10n, age)),
                      selected: _age == age,
                      onSelected: (_) => setState(() => _age = age),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(l10n.storiesTheme, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in StoryTheme.values)
                    ChoiceChip(
                      key: ValueKey('story-theme-${item.name}'),
                      label: Text(_themeLabel(l10n, item)),
                      selected: _theme == item,
                      onSelected: (_) => setState(() => _theme = item),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('story-lesson'),
                controller: _lesson,
                maxLength: 120,
                decoration: InputDecoration(labelText: l10n.storiesLesson),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('story-tell'),
                onPressed: busy ? null : _tell,
                icon: const Icon(Icons.auto_stories_rounded),
                label: Text(l10n.storiesTell),
              ),
            ] else ...[
              if (_writing && _text.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Column(
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(l10n.storiesWriting.called),
                    ],
                  ),
                ),
              if (_text.isNotEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: SelectableText(
                      _text,
                      key: const ValueKey('story-text'),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.8),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (_story != null)
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('story-listen'),
                        onPressed: _loadingVoice
                            ? null
                            : (_speaking ? _stop : _listen),
                        icon: _loadingVoice
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                _speaking
                                    ? Icons.stop_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                        label: Text(
                          _speaking ? l10n.storiesStop : l10n.storiesListen,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('story-another'),
                        onPressed: () async {
                          await _stop();
                          if (mounted) {
                            setState(() {
                              _story = null;
                              _text = '';
                            });
                          }
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(l10n.storiesAnother),
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}
