import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_configuration.dart';

class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({super.key, required this.child, this.testPolicy});
  final Widget child;
  @visibleForTesting
  final Future<({int build, Map<String, dynamic> policy})> Function()?
  testPolicy;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate>
    with WidgetsBindingObserver {
  final _api = ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl);
  bool _required = false;
  bool _checking = false;
  Uri? _url;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking || (kIsWeb && widget.testPolicy == null)) return;
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      _ => null,
    };
    if (platform == null && widget.testPolicy == null) return;
    _checking = true;
    try {
      final int build;
      final Map<String, dynamic> policy;
      if (widget.testPolicy != null) {
        final result = await widget.testPolicy!();
        build = result.build;
        policy = result.policy;
      } else {
        final package = await PackageInfo.fromPlatform();
        final parsed = int.tryParse(package.buildNumber);
        if (parsed == null) return;
        build = parsed;
        policy = await _api
            .updatePolicy(platform!)
            .timeout(const Duration(seconds: 8));
      }
      final minimum = policy['min_build'];
      if (minimum is! int || minimum < 0) return;
      final candidate = Uri.tryParse(
        policy['url'] is String ? policy['url'] as String : '',
      );
      if (!mounted) return;
      setState(() {
        _required = build < minimum;
        _url =
            candidate != null &&
                candidate.scheme == 'https' &&
                candidate.host.isNotEmpty &&
                candidate.userInfo.isEmpty
            ? candidate
            : null;
      });
    } catch (_) {
      // Preserve an already-known required update; otherwise permit offline use.
    } finally {
      _checking = false;
    }
  }

  Future<void> _openUpdate() async {
    final url = _url;
    if (url == null) return;
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر فتح رابط التحديث. حاول مجددًا.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_required) return widget.child;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const ChatFlexMark(size: 64),
                    const SizedBox(height: 24),
                    Text(
                      'تحديث ضروري',
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'حدّث ChatFlex للمتابعة والاستفادة من أحدث التحسينات.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    if (_url != null)
                      FilledButton.icon(
                        onPressed: _openUpdate,
                        icon: const Icon(Icons.system_update_alt),
                        label: const Text('تحديث التطبيق'),
                      )
                    else
                      const Text(
                        'رابط التحديث غير متاح حاليًا. تواصل مع الدعم.',
                        textAlign: TextAlign.center,
                      ),
                    TextButton(
                      onPressed: _check,
                      child: const Text('تحقّق مجددًا'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
