import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'octopus_store.dart';

/// «أخطبوطي»: the customer dresses their own cartoon octopus (character,
/// colour, clothes, hat, glasses), names it, and chooses whether it floats at
/// the top of the chat. The big preview changes as they pick.
class MyOctopusPage extends StatefulWidget {
  const MyOctopusPage({super.key, required this.store});

  final OctopusStore store;

  @override
  State<MyOctopusPage> createState() => _MyOctopusPageState();
}

class _MyOctopusPageState extends State<MyOctopusPage> {
  late OctopusLook _look = widget.store.value;
  late final _name = TextEditingController(text: _look.name);
  bool _saving = false;
  final _random = math.Random();

  /// A small hop each time something changes, so the preview feels alive.
  int _hop = 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(OctopusLook look) => setState(() {
    // The hijab only fits women and girls; wrapped characters wear no hat.
    _look = look.hatChoices.contains(look.hat)
        ? look
        : look.copyWith(hat: 'none');
    _hop++;
  });

  void _surprise() {
    String any(List<String> options) =>
        options[_random.nextInt(options.length)];
    _pick(
      _look.copyWith(
        skin: any(OctopusLook.skins),
        outfit: any(OctopusLook.outfits),
        hat: any(_look.hatChoices),
        tone: any(OctopusLook.tones),
        glasses: any(OctopusLook.glassesStyles),
        style: any(OctopusLook.styles),
      ),
    );
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await widget.store.update(_look.copyWith(name: _name.text.trim()));
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(l10n.octopusSaved)));
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(l10n.octopusSaveError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.myOctopus),
        actions: [
          TextButton.icon(
            key: const ValueKey('octopus-surprise'),
            onPressed: _surprise,
            icon: const Icon(Icons.casino_outlined),
            label: Text(l10n.octopusRandom),
          ),
        ],
      ),
      body: Stack(
        children: [
          const GlassBackdrop(),
          ListView(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 120),
            children: [
              Center(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(_hop),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutBack,
                  builder: (context, v, child) => Transform.translate(
                    offset: Offset(0, -18 * math.sin(v * math.pi)),
                    child: child,
                  ),
                  child: OctopusCharacter(
                    key: const ValueKey('octopus-preview'),
                    mood: OctopusMood.idle,
                    feeling: _hop == 0
                        ? OctopusFeeling.happy
                        : OctopusFeeling.excited,
                    size: 170,
                    look: _look,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                child: Text(
                  l10n.myOctopusIntro,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                child: TextField(
                  key: const ValueKey('octopus-name'),
                  controller: _name,
                  maxLength: 20,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: l10n.octopusName,
                    hintText: l10n.octopusNameHint,
                    prefixIcon: const Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              _section(
                l10n.characterTitle,
                'character',
                OctopusLook.characters
                    .where((c) => !OctopusLook.libyan.contains(c))
                    .toList(),
                _look.character,
                (v) => _look.copyWith(character: v),
              ),
              _section(
                l10n.octopusLibyanTitle,
                'character',
                OctopusLook.libyan,
                _look.character,
                (v) => _look.copyWith(character: v),
              ),
              if (_look.isOctopus)
                _section(
                  l10n.octopusStyleTitle,
                  'style',
                  OctopusLook.styles,
                  _look.style,
                  (v) => _look.copyWith(style: v),
                ),
              if (_look.isPerson) _tones(l10n.toneTitle),
              _colors(
                _look.isOctopus
                    ? l10n.octopusSkinTitle
                    : _look.isPerson
                    ? l10n.clothesColorTitle
                    : l10n.furColorTitle,
              ),
              if (_look.character != 'hajja')
                _section(
                  l10n.octopusOutfitTitle,
                  'outfit',
                  OctopusLook.outfits,
                  _look.outfit,
                  (v) => _look.copyWith(outfit: v),
                ),
              if (_look.hatChoices.length > 1)
                _section(
                  l10n.octopusHatTitle,
                  'hat',
                  _look.hatChoices,
                  _look.hat,
                  (v) => _look.copyWith(hat: v),
                ),
              _section(
                l10n.octopusGlassesTitle,
                'glasses',
                OctopusLook.glassesStyles,
                _look.glasses,
                (v) => _look.copyWith(glasses: v),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
                child: SwitchListTile(
                  key: const ValueKey('octopus-bubble'),
                  value: _look.bubble,
                  onChanged: (v) =>
                      setState(() => _look = _look.copyWith(bubble: v)),
                  title: Text(l10n.octopusBubble),
                  subtitle: Text(l10n.octopusBubbleHint),
                ),
              ),
            ],
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 0,
            child: SafeArea(
              minimum: const EdgeInsets.only(bottom: 16),
              child: FilledButton.icon(
                key: const ValueKey('octopus-save'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(l10n.octopusSave),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(22, 16, 22, 8),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    ),
  );

  /// One row of options, each shown on a small octopus wearing it.
  Widget _section(
    String title,
    String group,
    List<String> options,
    String selected,
    OctopusLook Function(String) apply,
  ) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(title),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: options.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final option = options[i];
              final on = option == selected;
              final label = octopusOptionLabel(l10n, option);
              return Semantics(
                selected: on,
                button: true,
                label: label,
                child: InkWell(
                  key: ValueKey('octopus-$group-$option'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _pick(apply(option)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 84,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: on
                          ? ChatFlexColors.orange.withValues(alpha: .16)
                          : scheme.surfaceContainerHighest.withValues(
                              alpha: .45,
                            ),
                      border: Border.all(
                        color: on
                            ? ChatFlexColors.orange
                            : scheme.outlineVariant.withValues(alpha: .4),
                        width: on ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: ExcludeSemantics(
                            child: OctopusCharacter(
                              mood: OctopusMood.idle,
                              size: 58,
                              look: apply(option),
                            ),
                          ),
                        ),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _tones(String title) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            children: [
              for (final tone in OctopusLook.tones)
                Semantics(
                  selected: tone == _look.tone,
                  button: true,
                  label: toneLabel(l10n, tone),
                  child: GestureDetector(
                    key: ValueKey('octopus-tone-$tone'),
                    onTap: () => _pick(_look.copyWith(tone: tone)),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _look.copyWith(tone: tone).toneColors.$1,
                        border: Border.all(
                          color: tone == _look.tone
                              ? Theme.of(context).colorScheme.onSurface
                              : _look.copyWith(tone: tone).toneColors.$2,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _colors(String title) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final skin in OctopusLook.skins)
                Semantics(
                  selected: skin == _look.skin,
                  button: true,
                  label: octopusOptionLabel(l10n, skin),
                  child: GestureDetector(
                    key: ValueKey('octopus-skin-$skin'),
                    onTap: () => _pick(_look.copyWith(skin: skin)),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            OctopusSkin.of(skin).light,
                            OctopusSkin.of(skin).middle,
                            OctopusSkin.of(skin).shadow,
                          ],
                        ),
                        border: Border.all(
                          color: skin == _look.skin
                              ? Theme.of(context).colorScheme.onSurface
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: skin == _look.skin
                          ? const Icon(Icons.check_rounded, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
