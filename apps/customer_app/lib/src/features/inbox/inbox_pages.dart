import 'dart:async';
import 'dart:io';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// The shop's customer chats on one channel (`whatsapp` now; Messenger and
/// Instagram reuse these screens with their own channel).
class InboxPage extends StatefulWidget {
  const InboxPage({super.key, required this.api, this.channel = 'whatsapp'});

  final ChatFlexApiClient api;
  final String channel;

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  List<Map<String, dynamic>>? _chats;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final chats = await widget.api.inboxConversations(widget.channel);
      if (mounted) setState(() => _chats = chats);
    } catch (_) {
      if (mounted && _chats == null) setState(() => _chats = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final chats = _chats;
    return Scaffold(
      key: const ValueKey('inbox-page'),
      appBar: AppBar(
        title: Text(switch (widget.channel) {
          'messenger' => l10n.metaMessenger,
          'instagram' => l10n.metaInstagram,
          _ => l10n.waInboxTitle,
        }),
      ),
      body: chats == null
          ? const Center(child: CircularProgressIndicator())
          : chats.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l10n.waInboxEmpty, textAlign: TextAlign.center),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                itemCount: chats.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final chat = chats[i];
                  final customer = '${chat['wa_id']}';
                  final name = chat['name'] is String
                      ? chat['name'] as String
                      : (widget.channel == 'whatsapp' ? '+$customer' : '…');
                  return ListTile(
                    key: ValueKey('inbox-chat-$customer'),
                    leading: CircleAvatar(child: Text(name.characters.first)),
                    title: Text(name),
                    subtitle: Text(
                      '${chat['last'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: chat['needs_human'] == true
                        ? Chip(
                            key: ValueKey('inbox-needs-human-$customer'),
                            label: Text(l10n.shopNeedsHuman),
                            visualDensity: VisualDensity.compact,
                          )
                        : chat['open'] == true
                        ? null
                        : const Icon(Icons.lock_clock_outlined, size: 18),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => InboxChatPage(
                            api: widget.api,
                            channel: widget.channel,
                            customer: customer,
                            name: name,
                          ),
                        ),
                      );
                      _load();
                    },
                  );
                },
              ),
            ),
    );
  }
}

/// One customer: their messages, a reply box, a voice note, and «اقترح رد»
/// which only fills the box. Nothing goes out until the merchant taps send.
class InboxChatPage extends StatefulWidget {
  const InboxChatPage({
    super.key,
    required this.api,
    required this.channel,
    required this.customer,
    required this.name,
  });

  final ChatFlexApiClient api;
  final String channel;
  final String customer;
  final String name;

  @override
  State<InboxChatPage> createState() => _InboxChatPageState();
}

class _InboxChatPageState extends State<InboxChatPage> {
  final _text = TextEditingController();
  final _recorder = AudioRecorder();
  List<Map<String, dynamic>> _messages = const [];
  bool _open = true;
  bool _busy = false;
  String _bot = 'disabled';
  bool _recording = false;
  bool _ogg = true;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.api.inboxMessages(
        widget.channel,
        widget.customer,
      );
      if (!mounted) return;
      setState(() {
        _messages = (res['data'] as List<dynamic>).cast<Map<String, dynamic>>();
        _open = res['open'] != false;
        _bot = res['bot'] is String ? res['bot'] as String : 'disabled';
      });
    } catch (_) {}
  }

  void _fail(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ChatFlexApiClient.errorMessage(e) ?? context.l10n.waError,
        ),
      ),
    );
  }

  Future<void> _guard(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
      await _load();
    } catch (e) {
      _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendText() {
    final text = _text.text.trim();
    if (text.isEmpty) return Future.value();
    return _guard(() async {
      await widget.api.inboxSendText(widget.channel, widget.customer, text);
      _text.clear();
    });
  }

  /// The assistant on/off for this one customer.
  Future<void> _toggleBot() => _guard(() async {
    final state = await widget.api.shopSetBot(
      widget.channel,
      widget.customer,
      _bot != 'on',
    );
    if (mounted) setState(() => _bot = '${state['bot']}');
  });

  Future<void> _suggest() => _guard(() async {
    final draft = await widget.api.inboxSuggest(
      widget.channel,
      widget.customer,
      hint: _text.text.trim(),
    );
    _text.text = draft;
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.waSuggestNote)));
    }
  });

  Future<void> _toggleVoice() async {
    if (_recording) {
      final path = await _recorder.stop();
      setState(() => _recording = false);
      if (path == null) return;
      final file = File(path);
      await _guard(() async {
        await widget.api.inboxSendVoice(
          widget.channel,
          widget.customer,
          await file.readAsBytes(),
          ogg: _ogg,
        );
      });
      try {
        await file.delete();
      } catch (_) {}
      return;
    }
    if (!await _recorder.hasPermission()) return;
    // Android records OGG/Opus (a real WhatsApp voice note); iPhone records M4A.
    _ogg =
        Platform.isAndroid &&
        await _recorder.isEncoderSupported(AudioEncoder.opus);
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/wa-${DateTime.now().millisecondsSinceEpoch}.${_ogg ? 'ogg' : 'm4a'}';
    await _recorder.start(
      RecordConfig(
        encoder: _ogg ? AudioEncoder.opus : AudioEncoder.aacLc,
        numChannels: 1,
        sampleRate: 16000,
      ),
      path: path,
    );
    setState(() => _recording = true);
  }

  Future<void> _template() async {
    final l10n = context.l10n;
    final name = TextEditingController();
    final params = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.waTemplate),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: l10n.waTemplateName),
            ),
            TextField(
              controller: params,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(labelText: l10n.waTemplateParams),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.waSend),
          ),
        ],
      ),
    );
    final template = name.text.trim();
    final values = params.text
        .split('\n')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    name.dispose();
    params.dispose();
    if (ok != true || template.isEmpty) return;
    await _guard(
      () => widget.api.whatsappSendTemplate(widget.customer, template, values),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      key: const ValueKey('inbox-chat-page'),
      appBar: AppBar(
        title: Text(widget.name),
        actions: [
          if (_bot != 'disabled')
            TextButton.icon(
              key: const ValueKey('inbox-bot-toggle'),
              onPressed: _busy ? null : _toggleBot,
              icon: Icon(
                _bot == 'on' ? Icons.smart_toy : Icons.smart_toy_outlined,
              ),
              label: Text(_bot == 'on' ? l10n.shopBotStop : l10n.shopBotResume),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, i) {
                final m = _messages[_messages.length - 1 - i];
                final mine = m['direction'] == 'out';
                final body = m['body'] is String
                    ? m['body'] as String
                    : (m['type'] == 'audio' ? '🎤' : '[${m['type']}]');
                return Align(
                  alignment: mine
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .75,
                    ),
                    decoration: BoxDecoration(
                      color: mine
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: m['by_bot'] == true
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '🤖 ${l10n.shopByBot}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              Text(body),
                            ],
                          )
                        : Text(body),
                  ),
                );
              },
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          SafeArea(
            top: false,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: const ValueKey('inbox-suggest'),
                            onPressed: _busy ? null : _suggest,
                            icon: const Icon(Icons.auto_awesome_outlined),
                            label: Text(l10n.waSuggest),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                key: const ValueKey('inbox-text'),
                                controller: _text,
                                minLines: 1,
                                maxLines: 5,
                                decoration: InputDecoration(
                                  hintText: _recording
                                      ? l10n.waRecording
                                      : l10n.waMessageHint,
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ),
                            if (widget.channel == 'whatsapp')
                              IconButton(
                                key: const ValueKey('inbox-voice'),
                                onPressed: _busy ? null : _toggleVoice,
                                icon: Icon(
                                  _recording
                                      ? Icons.stop_circle
                                      : Icons.mic_none,
                                ),
                                color: _recording ? scheme.error : null,
                              ),
                            IconButton.filled(
                              key: const ValueKey('inbox-send'),
                              onPressed: _busy || _recording ? null : _sendText,
                              icon: const Icon(Icons.send),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.waWindowClosed,
                          style: TextStyle(color: scheme.outline),
                        ),
                        if (widget.channel == 'whatsapp')
                          TextButton(
                            key: const ValueKey('inbox-template'),
                            onPressed: _busy ? null : _template,
                            child: Text(l10n.waTemplate),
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
