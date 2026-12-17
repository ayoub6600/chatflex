import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:api_client/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_configuration.dart';
import 'agent_script.dart';

/// ChatFlex on Windows driving the customer's own programs (first: «أبو غريس»).
///
/// The customer allows it once. After that every job the assistant queues from
/// their chat or voice request runs here: the screen (UI Automation + a picture)
/// goes to the server, the next clicks and typing come back, until it's done.
/// Lookups can read the program's SQL Server database directly (SELECT only).
class DesktopAgent extends ChangeNotifier {
  DesktopAgent._();

  static final instance = DesktopAgent._();

  static const _allowedKey = 'chatflex.desktop.allowed';
  static const _phoneKey = 'chatflex.desktop.whatsapp_me';
  static const _connKey = 'chatflex.desktop.sql';

  static bool get supported => !kIsWeb && Platform.isWindows;

  final _api = ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl);
  Timer? _timer;
  bool _busy = false;
  bool _schemaSent = false;
  String? _script;

  bool allowed = false;
  String myWhatsApp = '';
  String sqlConnection = '';

  /// What the last scan found: the program and its database.
  List<Map<String, dynamic>> found = const [];
  String status = '';

  /// Result of the last database self-test, shown on the computer page so the
  /// person (and we) can see whether reading the database actually works.
  String dbInfo = '';
  String dbError = '';

  Future<void> start() async {
    if (!supported) return;
    final prefs = await SharedPreferences.getInstance();
    allowed = prefs.getBool(_allowedKey) ?? false;
    myWhatsApp = prefs.getString(_phoneKey) ?? '';
    sqlConnection = prefs.getString(_connKey) ?? '';
    notifyListeners();
    if (allowed) _schedule();
  }

  Future<void> setAllowed(bool on) async {
    allowed = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allowedKey, on);
    notifyListeners();
    if (on) {
      await scan();
      _schedule();
    } else {
      _timer?.cancel();
      status = '';
      notifyListeners();
    }
  }

  Future<void> setMyWhatsApp(String phone) async {
    myWhatsApp = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (myWhatsApp.startsWith('09'))
      myWhatsApp = '218${myWhatsApp.substring(1)}';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_phoneKey, myWhatsApp);
    notifyListeners();
  }

  Future<void> setSqlConnection(String value) async {
    sqlConnection = value.trim();
    _schemaSent = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_connKey, sqlConnection);
    notifyListeners();
  }

  bool _stop = false;

  /// «وقّف»: stops the job now (here and on the server).
  Future<void> stop() async {
    _stop = true;
    try {
      await _api.desktopCancel();
    } catch (_) {}
    status = 'وقّفت.';
    notifyListeners();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _tick());
    _tick();
  }

  /// Looks for Aboghris (running, shortcuts, install folder) and its database.
  Future<void> scan() async {
    status = 'قاعد ندوّر على البرامج…';
    notifyListeners();
    try {
      final r = await _run('detect');
      found = ((r['found'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList();
      // أبو غريس تتصل بقاعدتها بنفسها، فناخذوا نفس بيانات اتصالها ونقروا بيها (قراية بس).
      final conns = ((r['conns'] as List?) ?? const []).whereType<String>().toList();
      // Re-test every candidate, and the saved connection too: a previously saved
      // connection that can't actually read must not block adopting a better one.
      final candidates = <String>[
        ...conns,
        if (sqlConnection.isNotEmpty) sqlConnection,
      ];
      if (candidates.isNotEmpty) {
        try {
          final t = await _run('try_conn', {'conns': candidates});
          final working = t['conn'] as String?;
          if (working != null && working.isNotEmpty) {
            if (working != sqlConnection) await setSqlConnection(working);
          } else {
            // Nothing can read: drop a dead saved connection so it stops masking the
            // problem (and so the next scan tries fresh).
            if (sqlConnection.isNotEmpty) await setSqlConnection('');
            final errors = ((t['errors'] as List?) ?? const [])
                .whereType<String>()
                .toList();
            if (errors.isNotEmpty) {
              dbError = 'لقيت بيانات اتصال بس ما قدرتش نقرا منها: ${_clean(errors.first)}';
            } else {
              dbError = 'ما قدرتش نتصل بالقاعدة ببيانات أبو غريس.';
            }
          }
        } catch (e) {
          dbError = _clean('$e');
        }
      }
      status = found.isEmpty
          ? 'ما لقيتش أبو غريس. افتحها مرة وحدة وأنا نتعرف عليها.'
          : sqlConnection.isNotEmpty
              ? 'لقيت أبو غريس وقاعدة البيانات ✓'
              : conns.isEmpty
                  ? 'لقيت أبو غريس ✓ (ما لقيتش بيانات اتصال القاعدة — افتح أبو غريس وسجّل دخول)'
                  : 'لقيت أبو غريس ✓ (القاعدة مش مربوطة بعد)';
    } catch (e) {
      status = 'ما قدرتش ندوّر: $e';
    }
    notifyListeners();
    // Prove the database actually reads (and upload its map), so lookups run from it.
    if (sqlConnection.isNotEmpty) await testDb();
  }

  Future<String?> _schema() async {
    if (_schemaSent || sqlConnection.isEmpty) return null;
    try {
      final r = await _run('schema', {'conn': sqlConnection});
      final s = r['schema'] as String?;
      if (s != null && s.isNotEmpty) {
        _schemaSent = true;
        dbError = '';
        return s;
      }
      // Query failed or returned nothing: keep the error and try again next tick
      // (don't mark it sent, so a transient failure doesn't stop us forever).
      dbError = (r['error'] as String?) ?? dbError;
      return null;
    } catch (e) {
      dbError = _clean('$e');
      return null;
    }
  }

  /// Reads the database once to prove it works, and shows the result (or the real
  /// error) on the computer page. Called after a scan and from the «فحص القاعدة» button.
  Future<void> testDb() async {
    if (sqlConnection.isEmpty) {
      dbInfo = '';
      dbError = 'القاعدة مش مربوطة.';
      notifyListeners();
      return;
    }
    dbInfo = 'قاعد نفحص القاعدة…';
    dbError = '';
    notifyListeners();
    try {
      final r = await _run('schema', {'conn': sqlConnection});
      final s = r['schema'] as String?;
      if (s != null && s.isNotEmpty) {
        final tables = (r['tables'] as num?)?.toInt() ??
            s.split('\n').where((l) => l.trim().isNotEmpty).length;
        dbInfo = 'القاعدة شغّالة ✓ ($tables جدول)';
        dbError = '';
        _schemaSent = false; // make sure the fresh schema gets uploaded
      } else {
        dbInfo = '';
        dbError = _clean((r['error'] as String?) ?? 'ما رجعتش جداول من القاعدة.');
      }
    } catch (e) {
      dbInfo = '';
      dbError = _clean('$e');
    }
    notifyListeners();
  }

  String _clean(String e) =>
      e.replaceFirst('Exception: ', '').trim().split('\n').first;

  Future<void> _tick() async {
    if (_busy || !allowed) return;
    _busy = true;
    try {
      final token = await const FlutterSecureStorage().read(
        key: 'chatflex_session',
      );
      if (token == null) return;
      _api.setToken(token);
      if (found.isEmpty) await scan();
      final jobs = await _api.desktopHello(
        machine: Platform.localHostname,
        found: [
          for (final f in found) {'name': f['name'], 'path': f['path'] ?? ''},
        ],
        schema: await _schema(),
      );
      for (final job in jobs) {
        await _runJob(job);
      }
    } catch (_) {
      // Offline for a moment: the next tick tries again.
    } finally {
      _busy = false;
    }
  }

  Future<void> _runJob(Map<String, dynamic> job) async {
    final id = job['id'] as int;
    _stop = false;
    status = 'قاعد نخدم: ${job['goal']}';
    notifyListeners();
    String? note;
    String? data;
    String? summary;
    var capture = false;
    var ok = false;
    var needScreen = sqlConnection.isEmpty;
    // Fast path: answer lookups straight from the database, in the background, no mouse.
    if (sqlConnection.isNotEmpty) {
      try {
        String? rows;
        for (var round = 0; round < 8 && !_stop; round++) {
          final a = await _api.desktopAsk(id, data: rows);
          rows = null;
          if (a['screen'] == true) {
            needScreen = true;
            break;
          }
          if (a['done'] == true) {
            summary = a['summary'] as String?;
            ok = true;
            break;
          }
          final sql = '${a['sql'] ?? ''}';
          if (sql.isEmpty) {
            needScreen = true;
            break;
          }
          final r = await _run('sql', {'conn': sqlConnection, 'query': sql});
          rows = (r['rows'] ?? r['error'] ?? '') as String;
        }
      } catch (_) {
        needScreen = true;
      }
      // Couldn't finish from the database: try the screen as a last resort.
      if (!ok && !_stop) needScreen = true;
    }
    try {
      for (var round = 0; round < 40 && !_stop && needScreen && !ok; round++) {
        final shot = await _run('snapshot', {'app': 'أبو غريس', 'max': 1100});
        final elements = ((shot['elements'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList();
        final plan = await _api.desktopStep(id, {
          'title': shot['title'] ?? '',
          'elements': [
            for (final e in elements)
              {
                'i': e['i'],
                'type': e['type'],
                'name': e['name'],
                'value': e['value'],
              },
          ],
          'image': shot['image'],
          'note': ?note,
          'data': ?data,
        });
        note = null;
        data = null;
        if (plan['done'] == true) {
          summary = plan['summary'] as String?;
          capture = plan['capture'] == true;
          ok = true;
          break;
        }
        for (final a in (plan['actions'] as List? ?? const [])) {
          if (_stop) break;
          final action = (a as Map).cast<String, dynamic>();
          final result = await _act(action, elements, shot);
          if (result != null) {
            if (action['do'] == 'sql') {
              data = result;
            } else {
              note = result;
            }
            break;
          }
        }
      }
    } catch (e) {
      summary = 'وقفت: $e';
    }
    if (_stop) return;
    String? image;
    String? sent;
    if (ok && capture) {
      try {
        image =
            (await _run('capture', {'app': 'أبو غريس'}))['image'] as String?;
      } catch (_) {}
    }
    final deliver = (job['deliver'] as String? ?? 'chat').trim();
    if (ok && deliver.startsWith('whatsapp')) {
      sent = await _whatsapp(deliver.substring(9).trim(), summary ?? '', image);
    }
    await _api.desktopFinish(
      id,
      ok: ok,
      summary: summary,
      image: deliver.startsWith('gmail') ? image : null,
      sent: sent,
    );
    status = ok ? 'كملت ✓' : 'ما كملتش';
    notifyListeners();
  }

  Future<String> _whatsapp(String to, String text, String? image) async {
    final me = to.isEmpty || to == 'me';
    final digits = to.replaceAll(RegExp(r'[^0-9]'), '');
    var phone = me ? myWhatsApp : (digits.length >= 7 ? digits : '');
    if (phone.startsWith('09')) phone = '218${phone.substring(1)}';
    if (me && phone.isEmpty) {
      return 'ما نعرفش رقم واتسابك: حطه مرة وحدة في صفحة «الكمبيوتر» في الإضافات.';
    }
    final r = await _run('whatsapp', {
      'phone': phone,
      'name': phone.isEmpty ? to : null,
      'text': text,
      'image': ?image,
    });
    if (r['ok'] != true)
      return (r['error'] as String?) ?? 'ما انبعتتش على واتساب.';
    return me ? 'انبعتت على واتسابك.' : 'انبعتت على واتساب لـ $to.';
  }

  /// Runs one action. Returns text for the next round (an error or query rows),
  /// which also stops this round so the model looks again first.
  Future<String?> _act(
    Map<String, dynamic> a,
    List<Map<String, dynamic>> elements,
    Map<String, dynamic> shot,
  ) async {
    (int, int)? point() {
      final el = a['el'];
      if (el is int) {
        final e = elements.where((e) => e['i'] == el).firstOrNull;
        if (e == null) return null;
        return ((e['cx'] as num).toInt(), (e['cy'] as num).toInt());
      }
      if (a['x'] is num && a['y'] is num) {
        final scale = (shot['scale'] as num?)?.toDouble() ?? 1;
        return (
          (shot['left'] as num).toInt() + ((a['x'] as num) / scale).round(),
          (shot['top'] as num).toInt() + ((a['y'] as num) / scale).round(),
        );
      }
      return null;
    }

    switch (a['do']) {
      case 'click' || 'double_click' || 'right_click':
        final p = point();
        if (p == null) return 'العنصر ${a['el']} مش موجود في الشاشة.';
        await _run('click', {
          'x': p.$1,
          'y': p.$2,
          'double': a['do'] == 'double_click',
          'button': a['do'] == 'right_click' ? 'right' : 'left',
        });
      case 'scroll':
        final p = point() ?? (0, 0);
        await _run('scroll', {'x': p.$1, 'y': p.$2, 'dir': a['dir'] ?? 'down'});
      case 'type':
        await _run('type', {'text': '${a['text'] ?? ''}'});
      case 'key':
        await _run('key', {'keys': '${a['keys'] ?? ''}'});
      case 'focus':
        final r = await _run('focus', {'app': a['app'] ?? 'أبو غريس'});
        if (r['ok'] != true) return '${r['error']}';
      case 'open':
        final path = found
            .map((f) => '${f['path'] ?? ''}')
            .firstWhere((p) => p.isNotEmpty, orElse: () => '');
        if (path.isEmpty) return 'ما نعرفش وين منصّبة أبو غريس.';
        await _run('open', {'path': path});
      case 'wait':
        final ms = (a['ms'] as num?)?.toInt() ?? 800;
        await Future<void>.delayed(Duration(milliseconds: ms.clamp(100, 5000)));
      case 'sql':
        if (sqlConnection.isEmpty) {
          return 'ما فيش ربط بقاعدة البيانات، كمّل من الشاشة.';
        }
        try {
          final r = await _run('sql', {
            'conn': sqlConnection,
            'query': '${a['query'] ?? ''}',
          });
          return (r['rows'] ?? r['error'] ?? '') as String;
        } catch (e) {
          return 'ما قدرتش نتصل بقاعدة البيانات ($e). كمّل من الشاشة.';
        }
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
    return null;
  }

  Future<Map<String, dynamic>> _run(
    String command, [
    Map<String, dynamic> input = const {},
  ]) async {
    final dir = await getApplicationSupportDirectory();
    if (_script == null) {
      final file = File('${dir.path}\\chatflex-agent.ps1');
      // UTF-8 with BOM so Windows PowerShell reads the Arabic right.
      await file.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(agentScript)]);
      _script = file.path;
    }
    final inFile = File('${dir.path}\\chatflex-agent-in.json');
    await inFile.writeAsString(jsonEncode(input));
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-STA',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      _script!,
      command,
      inFile.path,
    ], stdoutEncoding: utf8).timeout(
      const Duration(seconds: 90),
      onTimeout: () =>
          throw Exception('طوّلت العملية على الكمبيوتر، جرّب مرة ثانية.'),
    );
    final out = (result.stdout as String).trim();
    if (out.isEmpty) {
      throw Exception((result.stderr as String).trim().split('\n').first);
    }
    final decoded = jsonDecode(out.split('\n').last);
    return (decoded as Map).cast<String, dynamic>();
  }
}
