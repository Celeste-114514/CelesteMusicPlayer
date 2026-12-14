import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

/// Celeste C# 后台命名管道客户端（通过原生 C++ Runner 的 OVERLAPPED 线程桥接通信）。
/// 彻底避免 Dart FFI 手工内存管理与 GetLastError 竞争导致的堆破坏问题。
class CelestePipeClient {
  static const MethodChannel _channel = MethodChannel('celeste/pipe');

  final String pipeName;
  final coverChanges = ValueNotifier<int>(0);
  int _coverGeneration = 0;
  void clearCoverCache(Iterable<String> ids, {bool all = false}) {
    final tracks = ids.toSet();
    _coverGeneration++;
    _coverRequests.clear();
    if (all) {
      _coverCache.clear();
    } else {
      _coverCache
          .removeWhere((key, _) => tracks.contains(key.split("|").first));
    }
    coverChanges.value++;
  }

  bool _connected = false;
  Process? _spawnedBackend;

  int _reqSeq = 0;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  final StreamController<Map<String, dynamic>> _events =
      StreamController.broadcast();
  final Map<String, Future<String?>> _coverRequests = {};
  final Map<String, String?> _coverCache = {};

  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get isConnected => _connected;

  CelestePipeClient({this.pipeName = 'CelesteMusicPlayer.Bridge.v1'}) {
    _channel.setMethodCallHandler(_onNativeCall);
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'onLine' && call.arguments is String) {
      final line = (call.arguments as String).trim();
      if (line.isEmpty) return;
      try {
        final map = jsonDecode(line) as Map<String, dynamic>;
        final kind = map['kind'];
        if (kind == 'celeste.reply') {
          final reqId = map['requestId']?.toString();
          if (reqId != null) {
            final completer = _pending.remove(reqId);
            if (completer != null && !completer.isCompleted) {
              completer.complete(map);
            }
          }
        } else {
          if (!_events.isClosed) _events.add(map);
        }
      } catch (_) {}
    } else if (call.method == 'onDisconnected') {
      _connected = false;
      _handleDisconnected();
    }
  }

  /// 连接后台命名管道；若尚未启动则自动拉起同目录无窗口 C# 后台，并绑定当前进程 PID。
  Future<bool> connect(
      {String? backendExePath, bool enableEchoNative = true}) async {
    if (await _tryOpenPipe()) {
      return true;
    }

    final exe = backendExePath ?? _locateBackendExe();
    if (exe == null || !File(exe).existsSync()) {
      return false;
    }

    final env = Map<String, String>.from(Platform.environment);
    if (enableEchoNative) {
      env['CELESTE_ECHO_NATIVE'] = '1';
    }
    _spawnedBackend = await Process.start(
      exe,
      ['--pipe-bridge', '--pipe-name=$pipeName', '--parent-pid=$pid'],
      environment: env,
      mode: ProcessStartMode.detached,
    );

    for (int i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (await _tryOpenPipe()) {
        return true;
      }
    }
    return false;
  }

  String? _locateBackendExe() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\dist\\flutter-prototype-20261213\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\CelesteMusicPlayer\\bin\\x64\\Release\\net10.0-windows10.0.19041.0\\win-x64\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\..\\CelesteMusicPlayer\\bin\\x64\\Release\\net10.0-windows10.0.19041.0\\win-x64\\CelesteMusicPlayer.exe',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  Future<bool> _tryOpenPipe() async {
    try {
      final ok = await _channel.invokeMethod<bool>('connect', pipeName);
      _connected = ok == true;
      return _connected;
    } catch (_) {
      _connected = false;
      return false;
    }
  }

  void _handleDisconnected() {
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.complete({'ok': false, 'error': '后台连接已断开'});
      }
    }
    _pending.clear();
  }

  Future<Map<String, dynamic>> sendCommand(String command,
      [Map<String, dynamic>? extra]) async {
    if (!_connected) return {'ok': false, 'error': '未连接到后台'};
    final reqId = 'f${++_reqSeq}';
    final payload = <String, dynamic>{
      'kind': 'celeste.command',
      'version': 1,
      'requestId': reqId,
      'command': command,
      if (extra != null) ...extra,
    };
    final completer = Completer<Map<String, dynamic>>();
    _pending[reqId] = completer;

    final ok =
        await _channel.invokeMethod<bool>('sendLine', jsonEncode(payload));
    if (ok != true) {
      _pending.remove(reqId);
      return {'ok': false, 'error': '管道写入失败'};
    }

    return completer.future.timeout(
      // GitHub 慢网下检查更新可能超过 15 秒：settings / update 放宽到 30 秒。
      Duration(
          seconds: command == 'opra'
              ? 75
              : (command == 'settings' || command == 'update')
                  ? 30
                  : 15),
      onTimeout: () {
        _pending.remove(reqId);
        return {'ok': false, 'error': '命令超时: $command'};
      },
    );
  }

  /// 同步读取已缓存的封面路径：优先精确尺寸，未命中时回退至任意已缓存尺寸，
  /// 让正在播放页等高分辨率封面在首帧即可零闪烁展示，后台再无缝升级高清档。
  String? peekCachedCoverPath(String trackId, {int preferredSize = 240}) {
    if (trackId.isEmpty) return null;
    final exact = _coverCache['$trackId|$preferredSize'];
    if (exact != null && exact.isNotEmpty) return exact;
    for (final s in const [1024, 480, 240]) {
      final hit = _coverCache['$trackId|$s'];
      if (hit != null && hit.isNotEmpty) return hit;
    }
    return null;
  }

  Future<String?> resolveCoverPath(String trackId, {int size = 240}) {
    if (trackId.isEmpty) return Future.value(null);
    final key = '$trackId|$size';
    if (_coverCache.containsKey(key)) return Future.value(_coverCache[key]);
    final generation = _coverGeneration;
    return _coverRequests.putIfAbsent(key, () async {
      try {
        final resp =
            await sendCommand('coverPath', {'trackId': trackId, 'size': size});
        final path = resp['ok'] == true && resp['data'] is Map
            ? resp['data']['path']?.toString()
            : null;
        if (generation == _coverGeneration) _coverCache[key] = path;
        return path;
      } finally {
        if (generation == _coverGeneration) _coverRequests.remove(key);
      }
    });
  }

  Future<void> dispose() async {
    if (_connected && _spawnedBackend != null) {
      try {
        await sendCommand('shutdown')
            .timeout(const Duration(milliseconds: 600));
      } catch (_) {}
    }
    _connected = false;
    try {
      await _channel.invokeMethod<void>('disconnect');
    } catch (_) {}
    _handleDisconnected();
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}
