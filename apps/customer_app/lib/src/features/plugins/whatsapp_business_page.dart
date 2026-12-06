import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// The server's Arabic message for a refused request, or a plain fallback.
String _error(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) return data['message'] as String;
  }
  return 'صار مشكل. جرّب مرة ثانية.';
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// The merchant adds their WhatsApp number; Meta sends a code they type here.
class WhatsAppLinkPage extends StatefulWidget {
  const WhatsAppLinkPage({super.key, required this.api, this.pending = false});

  final ChatFlexApiClient api;

  /// The number was added already and only the code is missing.
  final bool pending;

  @override
  State<WhatsAppLinkPage> createState() => _WhatsAppLinkPageState();
}

class _WhatsAppLinkPageState extends State<WhatsAppLinkPage> {
  final _name = TextEditingController();
  final _number = TextEditingController();
  final _code = TextEditingController();
  late bool _codeSent = widget.pending;
  bool _busy = false;

  Future<void> _run(Future<void> Function() work, String done) async {
    setState(() => _busy = true);
    try {
      await work();
      if (!mounted) return;
      _toast(context, done);
    } catch (e) {
      if (mounted) _toast(context, _error(e));
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final digits = _number.text.replaceAll(RegExp(r'\D'), '');
    final national = digits.startsWith('218')
        ? digits.substring(3)
        : digits.replaceFirst(RegExp(r'^0+'), '');
    try {
      await _run(
        () => widget.api.whatsappAddNumber('218', national, _name.text.trim()),
        'بعتنالك رمز من واتساب، اكتبه تحت.',
      );
      setState(() => _codeSent = true);
    } catch (_) {}
  }

  Future<void> _verify() async {
    try {
      await _run(
        () => widget.api.whatsappVerify(_code.text.trim()),
        'رقمك ولّى مربوط ✅',
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اربط واتساب شركتك')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'زباينك يبعتولك على واتساب، والأخطبوط يقترحلك الرد وانت تبعته بضغطة. '
            'الرد خلال 24 ساعة من رسالة الزبون مجاني. الرقم ما يكونش شغال على واتساب عادي.',
          ),
          const SizedBox(height: 16),
          if (!_codeSent) ...[
            TextField(
              key: const ValueKey('wa-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم شركتك (يبان للزباين)'),
            ),
            TextField(
              key: const ValueKey('wa-number'),
              controller: _number,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم واتساب (مثلا 0912345678)'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('wa-send-code'),
              onPressed: _busy ? null : _send,
              child: const Text('ابعتلي الرمز'),
            ),
          ] else ...[
            TextField(
              key: const ValueKey('wa-code'),
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: 'الرمز (6 أرقام)'),
            ),
            FilledButton(
              key: const ValueKey('wa-verify'),
              onPressed: _busy ? null : _verify,
              child: const Text('تأكيد'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _codeSent = false),
              child: const Text('غيّر الرقم'),
            ),
          ],
        ],
      ),
    );
  }
}

/// «محادثات واتساب»: the merchant's customers, newest first.
class WhatsAppInboxPage extends StatefulWidget {
  const WhatsAppInboxPage({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<WhatsAppInboxPage> createState() => _WhatsAppInboxPageState();
}

class _WhatsAppInboxPageState extends State<WhatsAppInboxPage> {
  late Future<List<Map<String, dynamic>>> _list = widget.api.whatsappConversations();

  Future<void> _reload() async {
    setState(() => _list = widget.api.whatsappConversations());
    await _list;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('محادثات واتساب')),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _list,
          builder: (context, snap) {
            if (snap.hasError) return ListView(children: [ListTile(title: Text(_error(snap.error!)))]);
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final items = snap.data!;
            if (items.isEmpty) {
              return ListView(children: const [ListTile(title: Text('ما فيش رسائل لتوا.'))]);
            }
            return ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final c = items[i];
                final waId = '${c['wa_id']}';
                return ListTile(
                  key: ValueKey('wa-conv-$waId'),
                  leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: Text('${c['name'] ?? '+$waId'}'),
                  subtitle: Text('${c['last'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: c['open'] == true ? null : const Icon(Icons.lock_clock, size: 18),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => WhatsAppChatPage(api: widget.api, waId: waId, title: '${c['name'] ?? '+$waId'}'),
                    ));
                    _reload();
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// One customer's chat: «اقترح رد» fills the box, the merchant sends.
class WhatsAppChatPage extends StatefulWidget {
  const WhatsAppChatPage({super.key, required this.api, required this.waId, required this.title});

  final ChatFlexApiClient api;
  final String waId;
  final String title;

  @override
  State<WhatsAppChatPage> createState() => _WhatsAppChatPageState();
}

class _WhatsAppChatPageState extends State<WhatsAppChatPage> {
  final _box = TextEditingController();
  List<Map<String, dynamic>> _messages = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await widget.api.whatsappMessages(widget.waId);
      if (mounted) setState(() => _messages = m);
    } catch (e) {
      if (mounted) _toast(context, _error(e));
    }
  }

  Future<void> _suggest() async {
    setState(() => _busy = true);
    try {
      _box.text = await widget.api.whatsappSuggest(widget.waId);
    } catch (e) {
      if (mounted) _toast(context, _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final text = _box.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.api.whatsappSendText(widget.waId, text);
      _box.clear();
      await _load();
    } catch (e) {
      if (mounted) _toast(context, _error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, i) {
                final m = _messages[i];
                final mine = m['direction'] == 'out';
                return Align(
                  alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text('${m['body'] ?? (m['type'] == 'audio' ? '🎤 رسالة صوتية' : '[${m['type']}]')}'),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('wa-suggest'),
                    tooltip: 'اقترح رد',
                    onPressed: _busy ? null : _suggest,
                    icon: const Icon(Icons.auto_awesome),
                  ),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('wa-box'),
                      controller: _box,
                      minLines: 1,
                      maxLines: 5,
                      decoration: const InputDecoration(hintText: 'اكتب ردك'),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('wa-send'),
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
