import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../desktop/desktop_page.dart';
import '../inbox/inbox_pages.dart';
import '../inbox/shop_page.dart';
import '../inbox/whatsapp_link_page.dart';

const _libyaToolsKey = 'chatflex.plugin_libya_tools';

/// Whether the Libyan tools (dollar, prayer times, weather) answer in chat.
/// On unless the person turned them off on this phone.
Future<bool> libyaToolsOn() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_libyaToolsKey) ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> saveLibyaTools(bool on) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_libyaToolsKey, on);
  } catch (_) {}
}

/// The extensions: the ones that work now with a switch, the rest marked
/// "soon", and our own apps in their own group.
class PluginsPage extends StatefulWidget {
  const PluginsPage({super.key, this.api});

  /// For linking our own apps; without it they all show "soon".
  final ChatFlexApiClient? api;

  @override
  State<PluginsPage> createState() => _PluginsPageState();
}

class _PluginsPageState extends State<PluginsPage> with WidgetsBindingObserver {
  bool _libya = true;

  /// Our own apps by id: status (linked / available / soon) and account name.
  Map<String, Map<String, dynamic>> _apps = const {};
  String? _busy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    libyaToolsOn().then((on) {
      if (mounted) setState(() => _libya = on);
    });
    _loadApps();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the other app's consent page: show the new link.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadApps();
  }

  Future<void> _loadApps() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final apps = await api.linkedApps();
      if (!mounted) return;
      setState(() => _apps = {for (final app in apps) '${app['app']}': app});
    } catch (_) {}
  }

  Future<void> _link(String app) async {
    final api = widget.api;
    if (api == null) return;
    setState(() => _busy = app);
    try {
      final link = await api.startLink(app);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.pluginLinkHint)));
      // The partner's own app shows the consent screen in one tap; the web
      // page is only the fallback when that app is not installed.
      var opened = false;
      if (link.appUrl != null) {
        try {
          opened = await launchUrl(
            Uri.parse(link.appUrl!),
            mode: LaunchMode.externalNonBrowserApplication,
          );
        } catch (_) {
          opened = false;
        }
      }
      if (!opened) {
        await launchUrl(
          Uri.parse(link.url),
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _unlink(String app) async {
    final api = widget.api;
    if (api == null) return;
    setState(() => _busy = app);
    try {
      await api.unlink(app);
      await _loadApps();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// One of our own apps: «اربط», «فك الربط», or "soon".
  Widget _ourApp(String app, IconData icon, String title, String detail) {
    final l10n = context.l10n;
    final info = _apps[app];
    final status = info?['status'];
    final account = info?['account'];
    final busy = _busy == app;
    return _PluginTile(
      key: ValueKey('plugin-$app'),
      icon: icon,
      title: title,
      detail: status == 'linked'
          ? '${l10n.pluginLinked}${account is String && account.isNotEmpty ? ': $account' : ''}'
          : detail,
      trailing: switch (status) {
        'linked' => TextButton(
          key: ValueKey('plugin-$app-unlink'),
          onPressed: busy ? null : () => _unlink(app),
          child: Text(l10n.pluginUnlink),
        ),
        'available' => FilledButton(
          key: ValueKey('plugin-$app-link'),
          onPressed: busy ? null : () => _link(app),
          child: Text(l10n.pluginLink),
        ),
        _ => Chip(
          label: Text(l10n.pluginsSoon),
          visualDensity: VisualDensity.compact,
        ),
      },
    );
  }

  /// The shop's Facebook Page and its Instagram: link with Facebook, then
  /// open Messenger or Instagram chats in the same inbox as WhatsApp.
  Widget _meta() {
    final l10n = context.l10n;
    final api = widget.api;
    final info = _apps['meta'];
    if (api == null || info?['status'] != 'linked') {
      return _ourApp(
        'meta',
        Icons.campaign_outlined,
        l10n.pluginMeta,
        l10n.pluginMetaDetail,
      );
    }
    final account = info?['account'];
    final channels = info?['channels'] is List
        ? (info!['channels'] as List).cast<String>()
        : const ['messenger'];
    void open(String channel) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InboxPage(api: api, channel: channel),
      ),
    );
    return _PluginTile(
      key: const ValueKey('plugin-meta'),
      icon: Icons.campaign_outlined,
      title: l10n.pluginMeta,
      detail:
          '${l10n.pluginLinked}${account is String && account.isNotEmpty ? ': $account' : ''}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final channel in channels)
            IconButton(
              key: ValueKey('plugin-meta-$channel'),
              tooltip: channel == 'instagram'
                  ? l10n.metaInstagram
                  : l10n.metaMessenger,
              onPressed: () => open(channel),
              icon: Icon(
                channel == 'instagram'
                    ? Icons.camera_alt_outlined
                    : Icons.chat_bubble_outline,
              ),
            ),
          IconButton(
            key: const ValueKey('plugin-meta-unlink'),
            tooltip: l10n.pluginUnlink,
            onPressed: _busy == 'meta' ? null : () => _unlink('meta'),
            icon: const Icon(Icons.link_off),
          ),
        ],
      ),
    );
  }

  /// The shop's own WhatsApp number: link it here, then open its chats.
  Widget _whatsapp() {
    final l10n = context.l10n;
    final api = widget.api;
    final info = _apps['whatsapp'];
    final status = info?['status'];
    final account = info?['account'];
    final busy = _busy == 'whatsapp';
    Future<void> openLink(bool pending) async {
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) => WhatsAppLinkPage(
            api: api!,
            pending: pending,
            coexist: info?['coexist'] == true,
          ),
        ),
      );
      await _loadApps();
    }

    return _PluginTile(
      key: const ValueKey('plugin-whatsapp'),
      icon: Icons.forum_outlined,
      title: l10n.pluginWhatsapp,
      detail: status == 'linked'
          ? '${l10n.pluginLinked}${account is String && account.isNotEmpty ? ': $account' : ''}'
          : l10n.pluginWhatsappDetail,
      trailing: api == null
          ? Chip(
              label: Text(l10n.pluginsSoon),
              visualDensity: VisualDensity.compact,
            )
          : switch (status) {
              'linked' => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton(
                    key: const ValueKey('plugin-whatsapp-inbox'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => InboxPage(api: api),
                      ),
                    ),
                    child: Text(l10n.waOpenInbox),
                  ),
                  IconButton(
                    key: const ValueKey('plugin-whatsapp-unlink'),
                    tooltip: l10n.pluginUnlink,
                    onPressed: busy ? null : () => _unlink('whatsapp'),
                    icon: const Icon(Icons.link_off),
                  ),
                ],
              ),
              'pending' => FilledButton(
                key: const ValueKey('plugin-whatsapp-code'),
                onPressed: () => openLink(true),
                child: Text(l10n.waActivate),
              ),
              'available' => FilledButton(
                key: const ValueKey('plugin-whatsapp-link'),
                onPressed: () => openLink(false),
                child: Text(l10n.pluginLink),
              ),
              _ => Chip(
                label: Text(l10n.pluginsSoon),
                visualDensity: VisualDensity.compact,
              ),
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Scaffold(
      key: const ValueKey('plugins-page'),
      appBar: AppBar(title: Text(l10n.pluginsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(l10n.pluginsIntro, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          _PluginTile(
            key: const ValueKey('plugin-libya'),
            icon: Icons.mosque_outlined,
            title: l10n.pluginLibyaTools,
            detail: l10n.pluginLibyaToolsDetail,
            trailing: Switch(
              key: const ValueKey('plugin-libya-switch'),
              value: _libya,
              onChanged: (on) {
                setState(() => _libya = on);
                saveLibyaTools(on);
              },
            ),
          ),
          _ourApp(
            'google',
            Icons.add_to_drive_outlined,
            l10n.pluginGoogle,
            l10n.pluginGoogleDetail,
          ),
          _ourApp(
            'canva',
            Icons.palette_outlined,
            l10n.pluginCanva,
            l10n.pluginCanvaDetail,
          ),
          _meta(),
          _whatsapp(),
          if (widget.api case final api?)
            _PluginTile(
              key: const ValueKey('plugin-shop'),
              icon: Icons.storefront_outlined,
              title: l10n.shopTitle,
              detail: l10n.shopIntro,
              trailing: FilledButton(
                key: const ValueKey('plugin-shop-open'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => ShopPage(api: api)),
                ),
                child: Text(l10n.shopOpen),
              ),
            ),
          _PluginTile(
            key: const ValueKey('plugin-desktop'),
            icon: Icons.desktop_windows_outlined,
            title: l10n.pluginDesktop,
            detail: 'يخدم على برامج الكمبيوتر بدالك (أبو غريس…).',
            trailing: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DesktopPage()),
              ),
              child: const Text('افتح'),
            ),
          ),
          const SizedBox(height: 20),
          Text(l10n.pluginMyAppsTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _ourApp(
            'otlop',
            Icons.delivery_dining_outlined,
            l10n.pluginOtlop,
            l10n.pluginOtlopDetail,
          ),
          _ourApp(
            'taxista',
            Icons.local_taxi_outlined,
            l10n.pluginTaxista,
            l10n.pluginTaxistaDetail,
          ),
          _ourApp(
            'goalmaster',
            Icons.sports_soccer_outlined,
            l10n.pluginGoalMaster,
            l10n.pluginGoalMasterDetail,
          ),
          _ourApp(
            'facecar',
            Icons.directions_car_outlined,
            l10n.pluginFaceCar,
            l10n.pluginFaceCarDetail,
          ),
        ],
      ),
    );
  }
}

class _PluginTile extends StatelessWidget {
  const _PluginTile({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.trailing,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest
            .withValues(alpha: .5),
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(detail),
          trailing: trailing,
        ),
      ),
    );
  }
}
