import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

// Win32 kernel32 FFI bindings for native Windows Named Pipes (zero external pub dependencies).
final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

typedef _CreateFileWNative = IntPtr Function(
  Pointer<Uint16> lpFileName,
  Uint32 dwDesiredAccess,
  Uint32 dwShareMode,
  Pointer<Void> lpSecurityAttributes,
  Uint32 dwCreationDisposition,
  Uint32 dwFlagsAndAttributes,
  IntPtr hTemplateFile,
);
typedef _CreateFileWDart = int Function(
  Pointer<Uint16> lpFileName,
  int dwDesiredAccess,
  int dwShareMode,
  Pointer<Void> lpSecurityAttributes,
  int dwCreationDisposition,
  int dwFlagsAndAttributes,
  int hTemplateFile,
);

typedef _ReadFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);
typedef _ReadFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<Void> lpOverlapped,
);

typedef _WriteFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<Void> lpOverlapped,
);

typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

typedef _HeapAllocNative = Pointer<Void> Function(IntPtr hHeap, Uint32 dwFlags, IntPtr dwBytes);
typedef _HeapAllocDart = Pointer<Void> Function(int hHeap, int dwFlags, int dwBytes);
typedef _HeapFreeNative = Int32 Function(IntPtr hHeap, Uint32 dwFlags, Pointer<Void> lpMem);
typedef _HeapFreeDart = int Function(int hHeap, int dwFlags, Pointer<Void> lpMem);
typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

final _createFileW = _kernel32.lookupFunction<_CreateFileWNative, _CreateFileWDart>('CreateFileW');
final _readFile = _kernel32.lookupFunction<_ReadFileNative, _ReadFileDart>('ReadFile');
final _writeFile = _kernel32.lookupFunction<_WriteFileNative, _WriteFileDart>('WriteFile');
final _closeHandle = _kernel32.lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
final _getProcessHeap = _kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>('GetProcessHeap');
final _heapAlloc = _kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
final _heapFree = _kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');

const int _genericRead = 0x80000000;
const int _genericWrite = 0x40000000;
const int _openExisting = 3;
const int _invalidHandleValue = -1;

Pointer<Uint16> _toUtf16(String s) {
  final units = s.codeUnits;
  final heap = _getProcessHeap();
  final ptr = _heapAlloc(heap, 0, (units.length + 1) * 2).cast<Uint16>();
  for (var i = 0; i < units.length; i++) {
    ptr[i] = units[i];
  }
  ptr[units.length] = 0;
  return ptr;
}

void _freeMem(Pointer<Void> ptr) {
  if (ptr != nullptr) {
    _heapFree(_getProcessHeap(), 0, ptr);
  }
}

/// 后台 Isolate 专职从命名管道句柄阻塞读取 UTF-8 行并转发给 UI Isolate。
void _pipeReaderEntry(List<dynamic> args) {
  final int handle = args[0] as int;
  final SendPort sendPort = args[1] as SendPort;
  final heap = _getProcessHeap();
  const int bufSize = 65536;
  final buf = _heapAlloc(heap, 0, bufSize).cast<Uint8>();
  final bytesReadPtr = _heapAlloc(heap, 0, 4).cast<Uint32>();
  final pending = BytesBuilder(copy: false);

  try {
    while (true) {
      final ok = _readFile(handle, buf, bufSize, bytesReadPtr, nullptr);
      final count = bytesReadPtr.value;
      if (ok == 0 || count == 0) break;

      final chunk = buf.asTypedList(count);
      int start = 0;
      for (int i = 0; i < count; i++) {
        if (chunk[i] == 10) {
          if (i > start) pending.add(chunk.sublist(start, i));
          final bytes = pending.takeBytes();
          if (bytes.isNotEmpty) {
            final line = utf8.decode(bytes, allowMalformed: true).trim();
            if (line.isNotEmpty) sendPort.send(line);
          }
          start = i + 1;
        }
      }
      if (start < count) {
        pending.add(chunk.sublist(start, count));
      }
    }
  } finally {
    _freeMem(buf.cast());
    _freeMem(bytesReadPtr.cast());
    sendPort.send(null);
  }
}

/// Celeste C# 后台命名管道客户端（NDJSON 协议，复用 celeste.command / celeste.reply / celeste.state）。
class CelestePipeClient {
  final String pipeName;
  int _handle = _invalidHandleValue;
  Isolate? _readerIsolate;
  ReceivePort? _receivePort;
  Process? _spawnedBackend;

  int _reqSeq = 0;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  final StreamController<Map<String, dynamic>> _events = StreamController.broadcast();
  final Map<String, Future<String?>> _coverRequests = {};
  final Map<String, String?> _coverCache = {};

  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get isConnected => _handle != _invalidHandleValue;

  CelestePipeClient({this.pipeName = 'CelesteMusicPlayer.Bridge.v1'});

  /// 连接后台命名管道；若尚未启动则自动拉起同目录或构建产物下的无窗口 C# 后台。
  Future<bool> connect({String? backendExePath, bool enableEchoNative = true}) async {
    if (_tryOpenPipe()) {
      _startReader();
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
      ['--pipe-bridge', '--pipe-name=$pipeName'],
      environment: env,
      mode: ProcessStartMode.detachedWithStdio,
    );

    for (int i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_tryOpenPipe()) {
        _startReader();
        return true;
      }
    }
    return false;
  }

  String? _locateBackendExe() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\dist\\echo-a4-candidate-20261213\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\..\\dist\\echo-a4-candidate-20261213\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\CelesteMusicPlayer\\bin\\x64\\Release\\net10.0-windows10.0.19041.0\\win-x64\\CelesteMusicPlayer.exe',
      '${Directory.current.path}\\..\\CelesteMusicPlayer\\bin\\x64\\Release\\net10.0-windows10.0.19041.0\\win-x64\\CelesteMusicPlayer.exe',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  bool _tryOpenPipe() {
    final pathPtr = _toUtf16('\\\\.\\pipe\\$pipeName');
    try {
      final h = _createFileW(pathPtr, _genericRead | _genericWrite, 0, nullptr, _openExisting, 0, 0);
      if (h == _invalidHandleValue) return false;
      _handle = h;
      return true;
    } finally {
      _freeMem(pathPtr.cast());
    }
  }

  void _startReader() {
    _receivePort = ReceivePort();
    _receivePort!.listen((message) {
      if (message == null) {
        _handleDisconnected();
        return;
      }
      if (message is! String) return;
      try {
        final map = jsonDecode(message) as Map<String, dynamic>;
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
          _events.add(map);
        }
      } catch (_) {}
    });
    Isolate.spawn(_pipeReaderEntry, [_handle, _receivePort!.sendPort]).then((iso) {
      _readerIsolate = iso;
    });
  }

  void _handleDisconnected() {
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.complete({'ok': false, 'error': '后台连接已断开'});
      }
    }
    _pending.clear();
  }

  Future<Map<String, dynamic>> sendCommand(String command, [Map<String, dynamic>? extra]) async {
    if (!isConnected) return {'ok': false, 'error': '未连接到后台'};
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

    final bytes = utf8.encode('${jsonEncode(payload)}\n');
    final heap = _getProcessHeap();
    final buf = _heapAlloc(heap, 0, bytes.length).cast<Uint8>();
    final writtenPtr = _heapAlloc(heap, 0, 4).cast<Uint32>();
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      final ok = _writeFile(_handle, buf, bytes.length, writtenPtr, nullptr);
      if (ok == 0) {
        _pending.remove(reqId);
        return {'ok': false, 'error': '管道写入失败'};
      }
    } finally {
      _freeMem(buf.cast());
      _freeMem(writtenPtr.cast());
    }

    return completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        _pending.remove(reqId);
        return {'ok': false, 'error': '命令超时: $command'};
      },
    );
  }

  Future<String?> resolveCoverPath(String trackId, {int size = 240}) {
    final key = '$trackId|$size';
    if (_coverCache.containsKey(key)) return Future.value(_coverCache[key]);
    return _coverRequests.putIfAbsent(key, () async {
      try {
        final resp = await sendCommand('coverPath', {'trackId': trackId, 'size': size});
        final path = resp['ok'] == true && resp['data'] is Map ? resp['data']['path']?.toString() : null;
        _coverCache[key] = path;
        return path;
      } finally {
        _coverRequests.remove(key);
      }
    });
  }

  Future<void> dispose() async {
    if (isConnected && _spawnedBackend != null) {
      try {
        await sendCommand('shutdown').timeout(const Duration(seconds: 1));
      } catch (_) {}
    }
    if (_handle != _invalidHandleValue) {
      _closeHandle(_handle);
      _handle = _invalidHandleValue;
    }
    _readerIsolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();
    await _events.close();
  }
}
