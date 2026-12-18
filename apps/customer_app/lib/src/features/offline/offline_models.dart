/// The two on-device models the customer can keep on the phone for when
/// the internet is off. Both are Apache-2.0 open models, quantized to 4 bits,
/// downloaded once (never bundled in the app) and checked by SHA-256.
/// Later the Libo fine-tune replaces them under the same ids.
enum OfflineModelSize { small, large }

class OfflineModelInfo {
  const OfflineModelInfo({
    required this.size,
    required this.id,
    required this.url,
    required this.sha256,
    required this.bytes,
  });

  final OfflineModelSize size;

  /// Saved with each synced reply so the server knows which model wrote it.
  final String id;
  final String url;
  final String sha256;
  final int bytes;

  /// Rounded size for the settings screen, e.g. 1.3.
  double get gigabytes => (bytes / 1e8).round() / 10;

  static const small = OfflineModelInfo(
    size: OfflineModelSize.small,
    id: 'qwen3.5-2b-q4km',
    // Pinned to one revision so the checksum always matches.
    url:
        'https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/'
        'f6d5376be1edb4d416d56da11e5397a961aca8ae/Qwen3.5-2B-Q4_K_M.gguf',
    sha256: 'aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223',
    bytes: 1280000000,
  );

  static const large = OfflineModelInfo(
    size: OfflineModelSize.large,
    id: 'qwen3.5-4b-q4km',
    url:
        'https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/'
        'e87f176479d0855a907a41277aca2f8ee7a09523/Qwen3.5-4B-Q4_K_M.gguf',
    sha256: '00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4',
    bytes: 2740000000,
  );

  static OfflineModelInfo of(OfflineModelSize size) =>
      size == OfflineModelSize.small ? small : large;
}

/// Which models a phone can run, from its model name (iOS) or memory (Android).
/// The small model needs about 4 GB of memory, the large one about 6 GB.
class DeviceFit {
  const DeviceFit({required this.small, required this.large});
  final bool small;
  final bool large;

  static const none = DeviceFit(small: false, large: false);

  /// [machine] is the iOS hardware name, like `iPhone15,2`.
  static DeviceFit forIphone(String machine) {
    final match = RegExp(r'^iPhone(\d+),(\d+)$').firstMatch(machine);
    if (match == null) {
      // iPads and Macs running the iPhone app have plenty of memory;
      // the simulator reports x86_64/arm64.
      return machine.startsWith('iPad') ||
              machine == 'arm64' ||
              machine == 'x86_64'
          ? const DeviceFit(small: true, large: true)
          : none;
    }
    final major = int.parse(match.group(1)!);
    final minor = int.parse(match.group(2)!);
    // iPhone 11 family (12,x) has 4 GB except the SE 2 (12,8, 3 GB).
    final small = major >= 13 || (major == 12 && minor != 8);
    // 6 GB+: iPhone 13 Pro (14,2/14,3), 14 and 14 Plus (14,7/14,8), then all of 15,x and up.
    final large =
        major >= 15 || (major == 14 && const {2, 3, 7, 8}.contains(minor));
    return DeviceFit(small: small, large: large);
  }

  static DeviceFit forMemory(int megabytes) =>
      DeviceFit(small: megabytes >= 3800, large: megabytes >= 7000);
}
