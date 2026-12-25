import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_model_runtime.dart';
import 'offline_models.dart';
import 'offline_safety.dart';

/// What the phone can tell us: its memory, Wi-Fi, battery.
abstract class DeviceSignals {
  Future<DeviceFit> fit();
  Future<bool> onWifi();

  /// Fires each time the phone joins a network (Wi-Fi or mobile).
  Stream<bool> networkChanges();

  /// Under 15% and not charging, or Low Power Mode is on.
  Future<bool> batteryLow();
}

class PhoneSignals implements DeviceSignals {
  final _connectivity = Connectivity();
  final _battery = Battery();

  @override
  Future<DeviceFit> fit() async {
    if (kIsWeb) return DeviceFit.none;
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isIOS) {
        return DeviceFit.forIphone((await info.iosInfo).utsname.machine);
      }
      if (Platform.isAndroid) {
        return DeviceFit.forMemory((await info.androidInfo).physicalRamSize);
      }
      if (Platform.isMacOS) return const DeviceFit(small: true, large: true);
    } catch (_) {}
    return DeviceFit.none;
  }

  @override
  Future<bool> onWifi() async {
    try {
      final now = await _connectivity.checkConnectivity();
      return now.contains(ConnectivityResult.wifi) ||
          now.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<bool> networkChanges() => _connectivity.onConnectivityChanged.map(
    (now) => now.any((kind) => kind != ConnectivityResult.none),
  );

  @override
  Future<bool> batteryLow() async {
    try {
      if (await _battery.isInBatterySaveMode) return true;
      final state = await _battery.batteryState;
      if (state == BatteryState.charging || state == BatteryState.full) {
        return false;
      }
      return await _battery.batteryLevel < 15;
    } catch (_) {
      return false;
    }
  }
}

enum OfflineStatus {
  /// This phone has too little memory (or it is the web app).
  unsupported,

  /// The customer turned offline mode off, or nothing is downloaded yet.
  off,

  /// Waiting for Wi-Fi to download the small model by itself.
  waitingForWifi,
  downloading,
  ready,
  failed,
}

/// «وضع بلا إنترنت»: keeps a small model on the phone that answers in
/// Libyan dialect when there is no internet. The small model downloads by
/// itself on Wi-Fi (the owner's choice); the customer can switch to the
/// larger one or turn it off in settings.
class OfflineBrain extends ChangeNotifier {
  OfflineBrain({
    LocalModelRuntime? runtime,
    DeviceSignals? signals,
    Future<SharedPreferences> Function()? preferences,
  }) : _runtime = runtime ?? LlamaRuntime(),
       _signals = signals ?? PhoneSignals(),
       _preferences = preferences ?? SharedPreferences.getInstance;

  static final instance = OfflineBrain();

  static const _sizeKey = 'offline_model_size';
  static const _enabledKey = 'offline_enabled';

  /// The model leaves memory after this long without a question.
  static const idleUnload = Duration(minutes: 3);

  final LocalModelRuntime _runtime;
  final DeviceSignals _signals;
  final Future<SharedPreferences> Function() _preferences;

  DeviceFit fit = DeviceFit.none;
  OfflineModelSize size = OfflineModelSize.small;
  bool enabled = true;
  OfflineStatus status = OfflineStatus.off;
  double progress = 0;

  OfflineModelInfo get model => OfflineModelInfo.of(size);

  final _networkBack = StreamController<void>.broadcast();

  /// The phone joined a network again: time to sync what was answered offline.
  Stream<void> get networkBack => _networkBack.stream;

  Future<void>? _started;
  CancelToken? _download;
  StreamSubscription<bool>? _network;
  Timer? _idle;
  bool _answering = false;

  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    fit = await _signals.fit();
    try {
      final prefs = await _preferences();
      enabled = prefs.getBool(_enabledKey) ?? true;
      size = prefs.getString(_sizeKey) == 'large' && fit.large
          ? OfflineModelSize.large
          : OfflineModelSize.small;
    } catch (_) {}
    _network = _signals.networkChanges().listen((online) {
      if (!online) return;
      _networkBack.add(null);
      if (status == OfflineStatus.waitingForWifi ||
          status == OfflineStatus.failed) {
        unawaited(_autoDownload());
      }
    }, onError: (_) {});
    if (!fit.small) {
      _set(OfflineStatus.unsupported);
      return;
    }
    if (!enabled) {
      _set(OfflineStatus.off);
      return;
    }
    if (await _runtime.isDownloaded(model)) {
      _set(OfflineStatus.ready);
      return;
    }
    await _autoDownload();
  }

  /// Downloads by itself only on Wi-Fi, so it never eats mobile data.
  Future<void> _autoDownload() async {
    if (!enabled || !fit.small || _download != null) return;
    if (!await _signals.onWifi()) {
      _set(OfflineStatus.waitingForWifi);
      return;
    }
    await _fetch();
  }

  Future<void> _fetch() async {
    final target = model;
    final cancel = CancelToken();
    _download = cancel;
    progress = 0;
    _set(OfflineStatus.downloading);
    try {
      await _runtime.download(
        target,
        cancel: cancel,
        progress: (value) {
          progress = value;
          notifyListeners();
        },
      );
      if (cancel.isCancelled) return;
      // Only one model stays on the phone.
      final other = OfflineModelInfo.of(
        target.size == OfflineModelSize.small
            ? OfflineModelSize.large
            : OfflineModelSize.small,
      );
      unawaited(_runtime.delete(other).catchError((_) {}));
      _set(OfflineStatus.ready);
    } on DownloadCancelled {
      // A new choice took over, or offline mode was turned off.
    } catch (_) {
      if (!cancel.isCancelled) _set(OfflineStatus.failed);
    } finally {
      if (identical(_download, cancel)) _download = null;
    }
  }

  /// From settings: the customer picked a model, so it downloads now on
  /// any network (they chose it knowingly).
  Future<void> choose(OfflineModelSize next) async {
    await start();
    if (next == OfflineModelSize.large && !fit.large) return;
    _download?.cancel();
    _download = null;
    size = next;
    enabled = true;
    await _save();
    if (await _runtime.isDownloaded(model)) {
      _set(OfflineStatus.ready);
      return;
    }
    await _fetch();
  }

  /// «جرّب مرة ثانية» after a failed download.
  Future<void> retry() => choose(size);

  /// Turns offline mode off and frees the space on the phone.
  Future<void> turnOff() async {
    await start();
    _download?.cancel();
    _download = null;
    enabled = false;
    await _save();
    await _runtime.unload();
    for (final each in OfflineModelSize.values) {
      try {
        await _runtime.delete(OfflineModelInfo.of(each));
      } catch (_) {}
    }
    _set(fit.small ? OfflineStatus.off : OfflineStatus.unsupported);
  }

  /// Ready and the battery is fine: the chat may answer with no internet.
  Future<bool> canAnswer() async {
    if (status != OfflineStatus.ready || _answering) return false;
    return !await _signals.batteryLow();
  }

  /// The on-device reply as it is written. [turns] ends with the question.
  /// The content rules hold here too: a refused question never reaches the
  /// model, and a reply that breaks them ends in [ReplyRefused].
  Stream<String> answer(List<LocalTurn> turns) async* {
    if (OfflineSafety.check(turns.last.text) case final String category) {
      throw ReplyRefused(category);
    }
    _idle?.cancel();
    _answering = true;
    final writer = SafeWriter();
    try {
      await for (final piece in _runtime.reply(
        model,
        systemPrompt,
        _recent(turns),
      )) {
        final ready = writer.add(piece);
        if (ready.isNotEmpty) yield ready;
      }
      final rest = writer.finish();
      if (rest.isNotEmpty) yield rest;
    } on ReplyRefused {
      await _runtime.stop();
      rethrow;
    } finally {
      _answering = false;
      _idle = Timer(idleUnload, () => unawaited(_runtime.unload()));
    }
  }

  Future<void> stop() => _runtime.stop();

  /// The last few lines fit the small model's short memory.
  static List<LocalTurn> _recent(List<LocalTurn> turns) {
    final kept = <LocalTurn>[];
    var budget = 3000;
    for (final turn in turns.reversed) {
      final text = turn.text.length > 1200
          ? turn.text.substring(0, 1200)
          : turn.text;
      budget -= text.length;
      if (budget < 0 && kept.isNotEmpty) break;
      kept.insert(
        0,
        turn.fromUser ? LocalTurn.user(text) : LocalTurn.assistant(text),
      );
    }
    // A chat starts with the customer.
    while (kept.isNotEmpty && !kept.first.fromUser) {
      kept.removeAt(0);
    }
    return kept;
  }

  static const systemPrompt =
      'انت ليبو، مساعد شات فليكس. توا تخدم على تلفون الزبون بدون إنترنت.\n'
      'احكي باللهجة الليبية البسيطة كيف ليبي يحكي مع صاحبه: شن، علاش، شكون، '
      'غدوة، هلبا، باهي، توا، راني. ما تستعملش كلام تونسي ولا مغربي ولا مصري '
      '(لا برشا ولا مزيان ولا لاباس ولا إزيك).\n'
      'خلي ردك قصير وواضح، وجاوب على قد السؤال.\n'
      'ما عندكش نت: ما تقدرش تبحث، ولا تعرف أخبار اليوم ولا سعر الدولار ولا '
      'الطقس، ولا تطلب أكل ولا تاكسي. لو سألك على حاجة زي هكي قوله بلطف إنك '
      'بتجاوبه أحسن لما يرجع النت.\n'
      'ما تخترعش أرقام ولا معلومات طبية ولا قانونية؛ لو ما تعرفش قول ما نعرفش، '
      'ولو الموضوع صحة أو خطر قوله يكلم دكتور أو مختص.\n'
      'ممنوع أي كلام جنسي أو إباحي، وأي طريقة لصنع سلاح أو متفجرات، وأي سب أو '
      'تحريض: ارفض بجملة قصيرة ومحترمة.\n'
      'لو سألك على اسمك قول: أنا ليبو، مساعدك في شات فليكس.';

  Future<void> _save() async {
    try {
      final prefs = await _preferences();
      await prefs.setBool(_enabledKey, enabled);
      await prefs.setString(_sizeKey, size.name);
    } catch (_) {}
  }

  void _set(OfflineStatus next) {
    status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _download?.cancel();
    _idle?.cancel();
    unawaited(_network?.cancel());
    unawaited(_networkBack.close());
    unawaited(_runtime.unload());
    super.dispose();
  }
}
