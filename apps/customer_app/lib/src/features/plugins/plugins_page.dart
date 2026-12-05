import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  const PluginsPage({super.key});

  @override
  State<PluginsPage> createState() => _PluginsPageState();
}

class _PluginsPageState extends State<PluginsPage> {
  bool _libya = true;

  @override
  void initState() {
    super.initState();
    libyaToolsOn().then((on) {
      if (mounted) setState(() => _libya = on);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    Widget soon(Key key, IconData icon, String title, String detail) =>
        _PluginTile(
          key: key,
          icon: icon,
          title: title,
          detail: detail,
          trailing: Chip(
            label: Text(l10n.pluginsSoon),
            visualDensity: VisualDensity.compact,
          ),
        );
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
          soon(
            const ValueKey('plugin-google'),
            Icons.add_to_drive_outlined,
            l10n.pluginGoogle,
            l10n.pluginGoogleDetail,
          ),
          soon(
            const ValueKey('plugin-canva'),
            Icons.palette_outlined,
            l10n.pluginCanva,
            l10n.pluginCanvaDetail,
          ),
          soon(
            const ValueKey('plugin-meta'),
            Icons.campaign_outlined,
            l10n.pluginMeta,
            l10n.pluginMetaDetail,
          ),
          soon(
            const ValueKey('plugin-whatsapp'),
            Icons.forum_outlined,
            l10n.pluginWhatsapp,
            l10n.pluginWhatsappDetail,
          ),
          soon(
            const ValueKey('plugin-desktop'),
            Icons.desktop_windows_outlined,
            l10n.pluginDesktop,
            l10n.pluginDesktopDetail,
          ),
          const SizedBox(height: 20),
          Text(l10n.pluginMyAppsTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          soon(
            const ValueKey('plugin-otlop'),
            Icons.delivery_dining_outlined,
            l10n.pluginOtlop,
            l10n.pluginOtlopDetail,
          ),
          soon(
            const ValueKey('plugin-taxista'),
            Icons.local_taxi_outlined,
            l10n.pluginTaxista,
            l10n.pluginTaxistaDetail,
          ),
          soon(
            const ValueKey('plugin-goalmaster'),
            Icons.sports_soccer_outlined,
            l10n.pluginGoalMaster,
            l10n.pluginGoalMasterDetail,
          ),
          soon(
            const ValueKey('plugin-facecar'),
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
