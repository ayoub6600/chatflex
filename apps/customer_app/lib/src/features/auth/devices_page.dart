import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// Where this account is signed in, with sign-out for each other device.
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<Map<String, dynamic>>? _sessions;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final sessions = await widget.api.sessions();
      if (mounted) {
        setState(() {
          _sessions = sessions;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
    await _load();
  }

  String _when(BuildContext context, Object? iso) {
    final at = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (at == null) return '';
    return MaterialLocalizations.of(context).formatMediumDate(at);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sessions = _sessions;
    final others = sessions?.where((s) => s['current'] != true).length ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.devicesTitle)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            if (sessions == null && !_failed)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_failed && sessions == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l10n.devicesLoadError, textAlign: TextAlign.center),
              ),
            for (final session in sessions ?? const <Map<String, dynamic>>[])
              Card(
                child: ListTile(
                  leading: Icon(
                    session['current'] == true
                        ? Icons.smartphone_rounded
                        : Icons.devices_other_rounded,
                    color: session['current'] == true
                        ? ChatFlexColors.orange
                        : null,
                  ),
                  title: Text('${session['device'] ?? ''}'),
                  subtitle: Text(
                    session['current'] == true
                        ? l10n.thisDevice
                        : _when(
                            context,
                            session['last_used_at'] ?? session['created_at'],
                          ),
                  ),
                  trailing: session['current'] == true
                      ? null
                      : TextButton(
                          onPressed: () => _run(
                            () => widget.api.endSession(session['id'] as int),
                          ),
                          child: Text(l10n.signOutDevice),
                        ),
                ),
              ),
            if (others > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  key: const ValueKey('sign-out-others'),
                  onPressed: () => _run(widget.api.endOtherSessions),
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(l10n.signOutOtherDevices),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
