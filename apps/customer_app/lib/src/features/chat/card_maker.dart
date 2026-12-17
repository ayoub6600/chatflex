import 'dart:convert';
import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// «اصنع لي كروت» in the owner's chat: the reply carries `[[CARDS:…]]` and
/// this card asks, with buttons, which plan, how many and in which form,
/// then shows the real cards (a file to open, or gift pictures for WhatsApp).
///
/// Owner only, so the words are Arabic as the owner writes them.
class CardMaker extends StatefulWidget {
  const CardMaker({
    super.key,
    required this.prefill,
    required this.loadOptions,
    required this.make,
    this.open,
    this.share,
  });

  /// `[[CARDS:…]]` in a reply: the owner asked for subscription cards.
  static final note = RegExp(r'\[\[CARDS:([A-Za-z0-9_\-]+)\]\]');

  /// What the owner already said (`n` count, `lyd` price, `f` form).
  static Map<String, dynamic>? prefillOf(String content) {
    final match = note.firstMatch(content);
    if (match == null) return null;
    try {
      final value = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(match.group(1)!))),
      );
      return value is Map<String, dynamic> ? value : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  final Map<String, dynamic> prefill;
  final Future<Map<String, dynamic>> Function() loadOptions;
  final Future<Map<String, dynamic>> Function({
    required int planId,
    required int count,
    required String format,
    String? to,
  })
  make;

  /// Opens a made file; replaced in tests.
  final Future<void> Function(Uri url)? open;

  /// Sends gift pictures; replaced in tests.
  final Future<void> Function(List<XFile> files)? share;

  static const counts = [1, 5, 10, 20, 50, 100];

  static const formats = <String, (String, IconData)>{
    'image': ('صورة هدية', Icons.card_giftcard_rounded),
    'gift': ('PDF هدية', Icons.redeem_rounded),
    'pdf': ('PDF للطباعة', Icons.print_rounded),
    'xlsx': ('إكسل', Icons.table_chart_outlined),
  };

  @override
  State<CardMaker> createState() => _CardMakerState();
}

class _CardMakerState extends State<CardMaker> {
  List<Map<String, dynamic>>? _plans;
  bool _failed = false;
  bool _working = false;
  int? _planId;
  late int? _count = (widget.prefill['n'] as num?)?.toInt();
  late String? _format = widget.prefill['f'] as String?;
  final _to = TextEditingController();
  Map<String, dynamic>? _made;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final options = await widget.loadOptions();
      final plans = [
        for (final plan in (options['plans'] as List? ?? const []))
          if (plan is Map<String, dynamic>) plan,
      ];
      final lyd = (widget.prefill['lyd'] as num?)?.toDouble();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        for (final plan in plans) {
          if (lyd != null && (plan['price_lyd'] as num?)?.toDouble() == lyd) {
            _planId = (plan['id'] as num).toInt();
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _go() async {
    if (_working || _planId == null || _count == null || _format == null) {
      return;
    }
    setState(() => _working = true);
    try {
      final made = await widget.make(
        planId: _planId!,
        count: _count!,
        format: _format!,
        to: _to.text,
      );
      if (mounted) setState(() => _made = made);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ما قدرتش نصنع الكروت توا، جرّب مرة ثانية.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String _planLabel(Map<String, dynamic> plan) {
    final lyd = (plan['price_lyd'] as num?) ?? 0;
    final cents = (plan['price_usd_cents'] as num?)?.toInt();
    final dinar = lyd == lyd.roundToDouble() ? lyd.toInt().toString() : '$lyd';
    final usd = cents == null || cents <= 0
        ? ''
        : ' (\$${cents % 100 == 0 ? cents ~/ 100 : (cents / 100).toStringAsFixed(2)})';
    return '$dinar د.ل$usd · ${plan['name_ar'] ?? ''}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ChatFlexColors.orange.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ChatFlexColors.orange.withValues(alpha: .25)),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: _made != null
            ? _Made(
                made: _made!,
                to: _to.text,
                open: widget.open ?? _launch,
                share: widget.share ?? _share,
                again: () => setState(() => _made = null),
              )
            : _failed
            ? TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('ما وصلتش للباقات، اضغط باش نعاود'),
              )
            : _plans == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Heading('🎟️ كروت شنو تبيهن؟'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final plan in _plans!)
                        ChoiceChip(
                          key: ValueKey('card-plan-${plan['id']}'),
                          label: Text(_planLabel(plan)),
                          selected: _planId == (plan['id'] as num).toInt(),
                          onSelected: (_) => setState(
                            () => _planId = (plan['id'] as num).toInt(),
                          ),
                        ),
                    ],
                  ),
                  const _Heading('كم كرت؟'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final count in {
                        ...CardMaker.counts,
                        ?_count,
                      }.toList()..sort())
                        ChoiceChip(
                          key: ValueKey('card-count-$count'),
                          label: Text('$count'),
                          selected: _count == count,
                          onSelected: (_) => setState(() => _count = count),
                        ),
                    ],
                  ),
                  const _Heading('كيف تبيهن؟'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in CardMaker.formats.entries)
                        ChoiceChip(
                          key: ValueKey('card-format-${entry.key}'),
                          avatar: Icon(entry.value.$2, size: 18),
                          label: Text(entry.value.$1),
                          selected: _format == entry.key,
                          onSelected: (_) =>
                              setState(() => _format = entry.key),
                        ),
                    ],
                  ),
                  if (_format == 'image' || _format == 'gift') ...[
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('card-to'),
                      controller: _to,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        isDense: true,
                        counterText: '',
                        labelText: 'لمين الهدية؟ (اختياري)',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('card-make'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed:
                        _working ||
                            _planId == null ||
                            _count == null ||
                            _format == null
                        ? null
                        : _go,
                    icon: _working
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      _count == null ? 'اصنع الكروت' : 'اصنع $_count كرت',
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static Future<void> _launch(Uri url) async {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  static Future<void> _share(List<XFile> files) async {
    await SharePlus.instance.share(ShareParams(files: files));
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

/// The cards are made: the file to open, the gift pictures, and the numbers.
class _Made extends StatelessWidget {
  const _Made({
    required this.made,
    required this.to,
    required this.open,
    required this.share,
    required this.again,
  });

  final Map<String, dynamic> made;
  final String to;
  final Future<void> Function(Uri url) open;
  final Future<void> Function(List<XFile> files) share;
  final VoidCallback again;

  @override
  Widget build(BuildContext context) {
    final codes = [for (final code in made['codes'] as List) '$code'];
    final plan = made['plan'] as Map<String, dynamic>? ?? const {};
    final file = made['file'] as Map<String, dynamic>?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '✅ جهزت ${codes.length} كرت ${plan['name_ar'] ?? ''} (${plan['lyd'] ?? ''}). كل كرت يخدم مرة وحدة.',
          style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5),
        ),
        const SizedBox(height: 10),
        if (file != null)
          FilledButton.icon(
            key: const ValueKey('card-open-file'),
            onPressed: () => open(Uri.parse('${file['url']}')),
            icon: const Icon(Icons.file_open_rounded),
            label: Text('افتح ${file['title'] ?? 'الملف'}'),
          )
        else
          FilledButton.icon(
            key: const ValueKey('card-gift-pictures'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) =>
                  _GiftSheet(codes: codes, plan: plan, to: to, share: share),
            ),
            icon: const Icon(Icons.card_giftcard_rounded),
            label: const Text('شوف الهدية وابعثها على الواتساب'),
          ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const ValueKey('card-copy'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: codes.join('\n')));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('نسخت أرقام الكروت')),
              );
            }
          },
          icon: const Icon(Icons.copy_rounded),
          label: const Text('انسخ الأرقام'),
        ),
        if (codes.length <= 10) ...[
          const SizedBox(height: 6),
          for (final code in codes)
            SelectableText(
              code,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFeatures: [ui.FontFeature.tabularFigures()],
                letterSpacing: 1,
              ),
            ),
        ],
        TextButton(onPressed: again, child: const Text('اصنع كروت أخرى')),
      ],
    );
  }
}

/// One gift picture per card, drawn by the app so the Arabic is right.
class _GiftSheet extends StatefulWidget {
  const _GiftSheet({
    required this.codes,
    required this.plan,
    required this.to,
    required this.share,
  });

  final List<String> codes;
  final Map<String, dynamic> plan;
  final String to;
  final Future<void> Function(List<XFile> files) share;

  @override
  State<_GiftSheet> createState() => _GiftSheetState();
}

class _GiftSheetState extends State<_GiftSheet> {
  late final _keys = [for (final _ in widget.codes) GlobalKey()];
  bool _working = false;

  Future<void> _send() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final files = <XFile>[];
      for (var index = 0; index < _keys.length; index++) {
        final boundary =
            _keys[index].currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (bytes == null) throw StateError('no picture');
        files.add(
          XFile.fromData(
            bytes.buffer.asUint8List(),
            mimeType: 'image/png',
            name: 'chatflex-gift-${index + 1}.png',
          ),
        );
      }
      await widget.share(files);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ما قدرتش نجهز الصورة، جرّب مرة ثانية.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < widget.codes.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: RepaintBoundary(
                  key: _keys[index],
                  child: GiftCardPicture(
                    code: widget.codes[index],
                    plan: widget.plan,
                    to: widget.to,
                  ),
                ),
              ),
            FilledButton.icon(
              key: const ValueKey('card-share-gift'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: _working ? null : _send,
              icon: const Icon(Icons.send_rounded),
              label: Text(
                widget.codes.length == 1
                    ? 'ابعث الهدية (واتساب…)'
                    : 'ابعث ${widget.codes.length} صور',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The designed gift card: octopus brand, plan, what it gives, the number.
class GiftCardPicture extends StatelessWidget {
  const GiftCardPicture({
    super.key,
    required this.code,
    required this.plan,
    this.to = '',
  });

  final String code;
  final Map<String, dynamic> plan;
  final String to;

  @override
  Widget build(BuildContext context) {
    const light = Color(0xFFC9CCD3);
    final voice = (plan['voice_minutes'] as num?)?.toInt() ?? 0;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF2A1A12), ChatFlexColors.carbon],
            ),
            border: Border.all(color: ChatFlexColors.orange, width: 2),
          ),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  to.trim().isEmpty
                      ? '🎁 هدية لك'
                      : '🎁 هدية لك يا ${to.trim()}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFFB380),
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Column(
                  children: [
                    ChatFlexMark(
                      size: 64,
                      backgroundColor: ChatFlexColors.carbon,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'ChatFlex',
                      style: TextStyle(
                        color: ChatFlexColors.orange,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${plan['name_ar'] ?? ''}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${plan['days'] ?? ''} يوم · ${plan['messages'] ?? ''} رسالة'
                      '${voice > 0 ? ' · $voice دقيقة صوت' : ''}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: light, fontSize: 14),
                    ),
                  ],
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    code,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      color: ChatFlexColors.carbon,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                      fontFeatures: [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const Text(
                  'حمّل ChatFlex ← المحفظة ← «اشحن بكرت» واكتب الرقم\nمساعدك الذكي باللهجة الليبية 💬',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: light, fontSize: 13, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
