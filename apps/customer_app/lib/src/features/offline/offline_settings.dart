import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'offline_brain.dart';
import 'offline_models.dart';

/// «وضع بلا إنترنت» in settings: the small model is the default; the
/// customer can switch to the larger one or turn it off to free space.
class OfflineModeSection extends StatelessWidget {
  const OfflineModeSection({super.key, this.brain});

  final OfflineBrain? brain;

  @override
  Widget build(BuildContext context) {
    final brain = this.brain ?? OfflineBrain.instance;
    brain.start();
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: brain,
      builder: (context, _) {
        final status = brain.status;
        final on =
            status != OfflineStatus.off && status != OfflineStatus.unsupported;
        final line = switch (status) {
          OfflineStatus.unsupported => l10n.offlineUnsupported,
          OfflineStatus.off => l10n.offlineOff,
          OfflineStatus.waitingForWifi => l10n.offlineWaitingWifi,
          OfflineStatus.downloading => l10n.offlineDownloading(
            '${(brain.progress * 100).floor()}',
          ),
          OfflineStatus.ready => l10n.offlineReady,
          OfflineStatus.failed => l10n.offlineFailed,
        };
        return Padding(
          key: const ValueKey('offline-mode'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.cloud_off_rounded, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.offlineModeTitle,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          l10n.offlineModeHint,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (status != OfflineStatus.unsupported)
                    Switch(
                      key: const ValueKey('offline-switch'),
                      value: on,
                      onChanged: (value) =>
                          value ? brain.choose(brain.size) : brain.turnOff(),
                    ),
                ],
              ),
              if (on) ...[
                const SizedBox(height: 8),
                for (final size in OfflineModelSize.values)
                  _ModelChoice(brain: brain, size: size),
              ],
              const SizedBox(height: 6),
              Text(
                line,
                key: const ValueKey('offline-status'),
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
              if (status == OfflineStatus.downloading) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(value: brain.progress),
              ],
              if (status == OfflineStatus.waitingForWifi ||
                  status == OfflineStatus.failed)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('offline-download-now'),
                    onPressed: brain.retry,
                    child: Text(
                      status == OfflineStatus.failed
                          ? l10n.retry
                          : l10n.offlineDownloadNow,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ModelChoice extends StatelessWidget {
  const _ModelChoice({required this.brain, required this.size});

  final OfflineBrain brain;
  final OfflineModelSize size;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final info = OfflineModelInfo.of(size);
    final small = size == OfflineModelSize.small;
    final allowed = small || brain.fit.large;
    final gb = info.gigabytes.toString();
    final selected = brain.size == size;
    return ListTile(
      key: ValueKey('offline-${size.name}'),
      contentPadding: EdgeInsets.zero,
      enabled: allowed,
      leading: Icon(
        selected
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
      ),
      title: Text(small ? l10n.offlineSmall : l10n.offlineLarge),
      subtitle: Text(
        !allowed
            ? l10n.offlineLargeUnsupported
            : small
            ? l10n.offlineSmallHint(gb)
            : l10n.offlineLargeHint(gb),
      ),
      onTap: !allowed || selected ? null : () => brain.choose(size),
    );
  }
}
