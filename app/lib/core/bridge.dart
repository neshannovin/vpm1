import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/profile.dart';
import 'status.dart';

class InstalledApp {
  InstalledApp(this.package, this.label);
  final String package;
  final String label;
}

/// Platform-neutral access to the Shavix engine.
abstract class CoreBridge {
  static CoreBridge create() =>
      Platform.isAndroid ? AndroidBridge() : DesktopBridge();

  bool get supportsVpn;
  bool get supportsSystemProxy;
  bool get supportsSplitTunnel;

  Future<void> init();
  Future<bool> prepareVpn();
  Future<String?> start(
    Profile p, {
    required String mode,
    bool systemProxy = false,
    String splitMode = 'off',
    List<String> apps = const [],
  });
  Future<void> stop();
  Future<EngineStatus> status();
  Future<List<LogLine>> logs(int after, {int max = 500});
  Future<void> clearLogs();
  Future<String?> scanStart(Profile p);
  Future<ScanStatus> scanStatus();
  Future<void> scanStop();
  Future<List<InstalledApp>> installedApps() async => const [];
  Future<String?> takeIncomingLink() async => null;
  Stream<String> get incomingLinks => const Stream.empty();
  Future<void> shutdown() async {}
}

// ------------------------------------------------------------------ Android

class AndroidBridge extends CoreBridge {
  static const _ch = MethodChannel('app.shavix/core');
  final _links = StreamController<String>.broadcast();

  @override
  bool get supportsVpn => true;
  @override
  bool get supportsSystemProxy => false;
  @override
  bool get supportsSplitTunnel => true;

  @override
  Future<void> init() async {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) {
        _links.add(call.arguments as String);
      }
      return null;
    });
  }

  @override
  Stream<String> get incomingLinks => _links.stream;

  @override
  Future<String?> takeIncomingLink() async =>
      await _ch.invokeMethod<String>('takeLink');

  @override
  Future<bool> prepareVpn() async =>
      (await _ch.invokeMethod<bool>('prepareVpn')) ?? false;

  @override
  Future<String?> start(Profile p,
      {required String mode,
      bool systemProxy = false,
      String splitMode = 'off',
      List<String> apps = const []}) async {
    try {
      await _ch.invokeMethod('start', <String, dynamic>{
        'profile': jsonEncode(p.toJson()),
        'mode': mode,
        'splitMode': splitMode,
        'apps': apps,
      });
      return null;
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  @override
  Future<void> stop() async => _ch.invokeMethod('stop');

  @override
  Future<EngineStatus> status() async {
    final raw = await _ch.invokeMethod<String>('status');
    if (raw == null || raw.isEmpty) return EngineStatus.idle();
    return EngineStatus(Map<String, dynamic>.from(jsonDecode(raw) as Map));
  }

  @override
  Future<List<LogLine>> logs(int after, {int max = 500}) async {
    final raw = await _ch.invokeMethod<String>(
        'logs', <String, dynamic>{'after': after, 'max': max});
    if (raw == null) return const [];
    return (jsonDecode(raw) as List)
        .whereType<Map>()
        .map((m) => LogLine.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  @override
  Future<void> clearLogs() async => _ch.invokeMethod('clearLogs');

  @override
  Future<String?> scanStart(Profile p) async {
    try {
      await _ch.invokeMethod(
          'scanStart', <String, dynamic>{'profile': jsonEncode(p.toJson())});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  @override
  Future<ScanStatus> scanStatus() async {
    final raw = await _ch.invokeMethod<String>('scanStatus');
    return ScanStatus(raw == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(raw) as Map));
  }

  @override
  Future<void> scanStop() async => _ch.invokeMethod('scanStop');

  @override
  Future<List<InstalledApp>> installedApps() async {
    final list = await _ch.invokeMethod<List<dynamic>>('apps') ?? const [];
    final apps = list
        .whereType<Map>()
        .map((m) => InstalledApp('${m['pkg']}', '${m['label']}'))
        .toList()
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return apps;
  }
}

// ------------------------------------------------------------------ Desktop

/// Talks to the bundled `shavix-core` sidecar over a token-protected
/// loopback API. The sidecar exits by itself if this app disappears.
class DesktopBridge extends CoreBridge {
  Process? _proc;
  int _port = 0;
  String _token = '';
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  Completer<void>? _starting;

  @override
  bool get supportsVpn => false;
  @override
  bool get supportsSystemProxy => Platform.isWindows;
  @override
  bool get supportsSplitTunnel => false;

  String get _exeName => Platform.isWindows ? 'shavix-core.exe' : 'shavix-core';

  @override
  Future<void> init() => _ensure();

  Future<void> _ensure() async {
    if (_proc != null && _port > 0) return;
    if (_starting != null) return _starting!.future;
    final c = _starting = Completer<void>();
    try {
      final dir = File(Platform.resolvedExecutable).parent.path;
      final exe = '$dir${Platform.pathSeparator}$_exeName';
      final support = await getApplicationSupportDirectory();
      final r = Random.secure();
      _token = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
      final proc = await Process.start(
          exe, ['-token', _token, '-data', support.path],
          workingDirectory: dir);
      _proc = proc;
      final ready = Completer<int>();
      proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        final m = RegExp(r'SHAVIX_API_READY (\d+)').firstMatch(line);
        if (m != null && !ready.isCompleted) {
          ready.complete(int.parse(m.group(1)!));
        }
      });
      proc.stderr.drain<void>();
      unawaited(proc.exitCode.then((_) {
        _proc = null;
        _port = 0;
      }));
      _port = await ready.future.timeout(const Duration(seconds: 15));
      c.complete();
    } catch (e) {
      _proc?.kill();
      _proc = null;
      _port = 0;
      c.completeError(e);
    } finally {
      _starting = null;
    }
  }

  Future<dynamic> _call(String method, String path,
      {Object? body, Map<String, String>? query}) async {
    await _ensure();
    final uri = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: _port,
        path: path,
        queryParameters: query);
    final req = await _client.openUrl(method, uri);
    req.headers.set('X-Shavix-Token', _token);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(body is String ? body : jsonEncode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 25));
    final text = await res.transform(utf8.decoder).join();
    final decoded = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 400) {
      final msg = decoded is Map ? '${decoded['error']}' : text;
      throw HttpException(msg);
    }
    return decoded;
  }

  @override
  Future<bool> prepareVpn() async => true;

  @override
  Future<String?> start(Profile p,
      {required String mode,
      bool systemProxy = false,
      String splitMode = 'off',
      List<String> apps = const []}) async {
    try {
      final r = await _call('POST', '/v1/start',
          body: p.toJson(), query: systemProxy ? {'sysproxy': '1'} : null);
      if (r is Map && r['warning'] != null) return '${r['warning']}';
      return null;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Future<void> stop() async => _call('POST', '/v1/stop');

  @override
  Future<EngineStatus> status() async {
    try {
      final r = await _call('GET', '/v1/status');
      if (r is Map && r['status'] is Map) {
        final m = Map<String, dynamic>.from(r['status'] as Map);
        m['systemProxy'] = r['systemProxy'];
        return EngineStatus(m);
      }
    } catch (_) {}
    return EngineStatus.idle();
  }

  @override
  Future<List<LogLine>> logs(int after, {int max = 500}) async {
    final r = await _call('GET', '/v1/logs',
        query: {'after': '$after', 'max': '$max'});
    if (r is! List) return const [];
    return r
        .whereType<Map>()
        .map((m) => LogLine.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  @override
  Future<void> clearLogs() async => _call('DELETE', '/v1/logs');

  @override
  Future<String?> scanStart(Profile p) async {
    try {
      await _call('POST', '/v1/scan', body: p.toJson());
      return null;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Future<ScanStatus> scanStatus() async {
    final r = await _call('GET', '/v1/scan');
    return ScanStatus(r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{});
  }

  @override
  Future<void> scanStop() async => _call('DELETE', '/v1/scan');

  @override
  Future<void> shutdown() async {
    try {
      await _call('POST', '/v1/quit').timeout(const Duration(seconds: 3));
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 600));
    _proc?.kill();
    _proc = null;
  }
}
