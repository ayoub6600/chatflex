import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'nano_libo_training.dart';
import 'pick_photos_stub.dart'
    if (dart.library.js_interop) 'pick_photos_web.dart';
import 'widgets.dart';

/// «صور نانو ليبو»: upload Libyan pictures from the phone to train our picture model.
class NanoLiboPage extends StatefulWidget {
  const NanoLiboPage({super.key, required this.api, this.pick = pickPhotos});
  final ConsoleApi api;
  final Future<List<PickedPhoto>> Function() pick;

  @override
  State<NanoLiboPage> createState() => _NanoLiboPageState();
}

class _NanoLiboPageState extends State<NanoLiboPage> {
  static const _categories = ['food', 'places', 'clothing', 'ads'];

  late Future<Json> _data = widget.api.nanoLiboPhotos();
  String _category = 'food';
  String _consent = 'mine';
  final _note = TextEditingController();
  int _sent = 0;
  int _toSend = 0;
  int _failed = 0;
  int _refreshes = 0;

  bool get _sending => _toSend > 0 && _sent + _failed < _toSend;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _data = widget.api.nanoLiboPhotos();
    });
    await _data.catchError((_) => <String, dynamic>{});
  }

  /// Pull to refresh also reloads the training cards.
  Future<void> _refresh() async {
    setState(() => _refreshes++);
    await _reload();
  }

  String _t(String arabic, String english) => context.tx.ar ? arabic : english;

  String _name(String category) => switch (category) {
    'food' => _t('أكل', 'Food'),
    'places' => _t('أماكن', 'Places'),
    'clothing' => _t('لبسة', 'Clothing'),
    _ => _t('إعلانات ومحلات', 'Ads & shops'),
  };

  Future<void> _upload() async {
    final photos = await widget.pick();
    if (photos.isEmpty || !mounted) return;
    setState(() {
      _toSend = photos.length;
      _sent = 0;
      _failed = 0;
    });
    for (final photo in photos) {
      try {
        await widget.api.uploadNanoLiboPhoto(
          category: _category,
          consent: _consent,
          note: _note.text.trim(),
          name: photo.name,
          bytes: photo.bytes,
        );
        if (mounted) setState(() => _sent++);
      } catch (_) {
        if (mounted) setState(() => _failed++);
      }
    }
    if (!mounted) return;
    showNotice(
      context,
      _failed == 0
          ? _t('وصلت $_sent صورة 👍', '$_sent pictures uploaded')
          : _t(
              'وصلت $_sent، وما وصلتش $_failed (لازم تكون صورة وأقل من 20 ميغا)',
              '$_sent uploaded, $_failed failed (images under 20 MB only)',
            ),
      error: _failed > 0,
    );
    await _reload();
  }

  Future<void> _delete(int id) async {
    final ok = await confirmAction(
      context,
      title: _t('نمسح الصورة؟', 'Delete this picture?'),
      body: _t(
        'تنمسح من بيانات التدريب.',
        'It is removed from the training data.',
      ),
      action: _t('امسح', 'Delete'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    if (await runAction(context, () => widget.api.deleteNanoLiboPhoto(id))) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConsolePage(
      title: _t('صور نانو ليبو', 'Nano Libo pictures'),
      intro: _t(
        'ارفع صور ليبية من تلفونك باش نعلّموا بيها نانو ليبو يرسم. صورك انت، أو صور ناس موافقين. ما تحطش صور من الفيسبوك أو النت.',
        'Upload Libyan pictures from your phone to teach Nano Libo to draw. Your own pictures, or from people who agreed. No pictures taken from Facebook or the web.',
      ),
      onRefresh: _refresh,
      children: [
        SectionCard(
          title: _t('رفع صور', 'Upload'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_t('النوع', 'Kind')),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _categories)
                    ChoiceChip(
                      label: Text(_name(c)),
                      selected: _category == c,
                      onSelected: _sending
                          ? null
                          : (_) => setState(() => _category = c),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(_t('مين صوّرها؟', 'Who took them?')),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(_t('أنا صوّرتها', 'I took them')),
                    selected: _consent == 'mine',
                    onSelected: _sending
                        ? null
                        : (_) => setState(() => _consent = 'mine'),
                  ),
                  ChoiceChip(
                    label: Text(
                      _t('واحد ثاني وموافق', 'Someone else, who agreed'),
                    ),
                    selected: _consent == 'agreed',
                    onSelected: _sending
                        ? null
                        : (_) => setState(() => _consent = 'agreed'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _note,
                enabled: !_sending,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: _t(
                    'ملاحظة (اختياري): مثلا «بازين في البيت»',
                    'Note (optional), e.g. "bazeen at home"',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _sending ? null : _upload,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  _t('اختار صور وارفعها', 'Pick pictures and upload'),
                ),
              ),
              if (_toSend > 0) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: (_sent + _failed) / _toSend),
                const SizedBox(height: 6),
                Text(
                  _t('وصلت $_sent من $_toSend', '$_sent of $_toSend uploaded'),
                ),
              ],
            ],
          ),
        ),
        NanoLiboTraining(key: ValueKey(_refreshes), api: widget.api),
        Loader<Json>(
          future: _data,
          onRetry: _reload,
          builder: (context, data) {
            final counts = (data['counts'] as Map).cast<String, dynamic>();
            final total = asInt(data['total']);
            final goal = asInt(data['first_goal']);
            final recent = (data['recent'] as List)
                .cast<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: _t(
                    'عندنا $total صورة (أول تدريب يحتاج $goal)',
                    '$total pictures (first training needs $goal)',
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(
                        value: goal == 0 ? 0 : (total / goal).clamp(0, 1),
                      ),
                      const SizedBox(height: 8),
                      for (final c in _categories)
                        InfoRow(_name(c), Text(formatNumber(asInt(counts[c])))),
                    ],
                  ),
                ),
                if (recent.isNotEmpty)
                  SectionCard(
                    title: _t('آخر الصور', 'Latest pictures'),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final photo in recent)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  widget.api.nanoLiboPhotoUrl(
                                    asInt(photo['id']),
                                  ),
                                  width: 96,
                                  height: 96,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const SizedBox(
                                    width: 96,
                                    height: 96,
                                    child: Icon(Icons.image_outlined),
                                  ),
                                ),
                              ),
                              PositionedDirectional(
                                top: 0,
                                end: 0,
                                child: IconButton.filledTonal(
                                  iconSize: 16,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: _t('امسح', 'Delete'),
                                  onPressed: () => _delete(asInt(photo['id'])),
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
