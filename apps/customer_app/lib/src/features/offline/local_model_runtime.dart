import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';
import 'package:path_provider/path_provider.dart';

import 'offline_models.dart';

/// One line of the chat, oldest first, for the on-device model.
class LocalTurn {
  const LocalTurn.user(this.text) : fromUser = true;
  const LocalTurn.assistant(this.text) : fromUser = false;
  final bool fromUser;
  final String text;
}

/// Everything that touches the model files and llama.cpp, behind one
/// interface so the brain and the chat can be tested with a fake.
abstract class LocalModelRuntime {
  Future<bool> isDownloaded(OfflineModelInfo model);

  /// Downloads (resuming a half download) and checks the SHA-256.
  /// [progress] gets 0..1. Throws [DownloadCancelled] when [cancel] fires.
  Future<void> download(
    OfflineModelInfo model, {
    required void Function(double) progress,
    required CancelToken cancel,
  });

  Future<void> delete(OfflineModelInfo model);

  /// The reply as it is written, piece by piece.
  Stream<String> reply(
    OfflineModelInfo model,
    String system,
    List<LocalTurn> turns,
  );

  Future<void> stop();

  /// Frees the memory the model holds; it loads again on the next reply.
  Future<void> unload();
}

class DownloadCancelled implements Exception {}

class ChecksumMismatch implements Exception {}

/// llama.cpp through llamadart, model files in the app's cache folder
/// (not backed up to iCloud; if iOS clears it, the app downloads again).
class LlamaRuntime implements LocalModelRuntime {
  LlamaRuntime({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;
  LlamaEngine? _engine;
  String? _loadedId;

  Future<File> _file(OfflineModelInfo model) async {
    final root = await getApplicationCacheDirectory();
    return File('${root.path}/offline_models/${model.id}.gguf');
  }

  @override
  Future<bool> isDownloaded(OfflineModelInfo model) async {
    final file = await _file(model);
    return file.existsSync() && File('${file.path}.ok').existsSync();
  }

  @override
  Future<void> download(
    OfflineModelInfo model, {
    required void Function(double) progress,
    required CancelToken cancel,
  }) async {
    final file = await _file(model);
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    final have = part.existsSync() ? part.lengthSync() : 0;
    try {
      await _dio.download(
        model.url,
        part.path,
        cancelToken: cancel,
        deleteOnError: false,
        fileAccessMode: have > 0 ? FileAccessMode.append : FileAccessMode.write,
        options: Options(
          headers: {if (have > 0) 'range': 'bytes=$have-'},
          receiveTimeout: const Duration(seconds: 60),
        ),
        onReceiveProgress: (received, _) =>
            progress(((have + received) / model.bytes).clamp(0, .99)),
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) throw DownloadCancelled();
      // The server would not resume (or the part is already whole): start over next time.
      if (error.response?.statusCode == 416) await part.delete();
      rethrow;
    }
    final digest = await compute(_sha256, part.path);
    if (digest != model.sha256) {
      await part.delete();
      throw ChecksumMismatch();
    }
    await part.rename(file.path);
    await File('${file.path}.ok').writeAsString(model.sha256);
    progress(1);
  }

  @override
  Future<void> delete(OfflineModelInfo model) async {
    if (_loadedId == model.id) await unload();
    final file = await _file(model);
    for (final path in [file.path, '${file.path}.ok', '${file.path}.part']) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    }
  }

  @override
  Stream<String> reply(
    OfflineModelInfo model,
    String system,
    List<LocalTurn> turns,
  ) async* {
    if (_loadedId != model.id) {
      await unload();
      final engine = LlamaEngine(LlamaBackend());
      await engine.setModel(
        LlamaModel(ModelSource.path((await _file(model)).path)),
        // A short memory keeps the phone light; the chat sends only recent lines.
        params: const ModelParams(contextSize: 2048),
      );
      _engine = engine;
      _loadedId = model.id;
    }
    final stream = _engine!.create(
      [
        LlamaChatMessage.fromText(role: LlamaChatRole.system, text: system),
        for (final turn in turns)
          LlamaChatMessage.fromText(
            role: turn.fromUser ? LlamaChatRole.user : LlamaChatRole.assistant,
            text: turn.text,
          ),
      ],
      params: const GenerationParams(maxTokens: 500, temp: 0.6, topP: 0.9),
      enableThinking: false,
    );
    await for (final chunk in stream) {
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

  @override
  Future<void> stop() async => _engine?.cancelGeneration();

  @override
  Future<void> unload() async {
    final engine = _engine;
    _engine = null;
    _loadedId = null;
    await engine?.dispose();
  }
}

Future<String> _sha256(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}
