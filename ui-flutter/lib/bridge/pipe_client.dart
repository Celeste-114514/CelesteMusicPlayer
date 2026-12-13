import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

// Win32 kernel32 FFI bindings for overlapped (full-duplex) Windows Named Pipes.
// 必须使用 FILE_FLAG_OVERLAPPED：Windows 上对同一个同步命名管道句柄并发 ReadFile + WriteFile
// 会被内核串行化而永久死锁（卡死 Flutter UI 线程）。
final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

final class _Overlapped extends Struct {
  @IntPtr()
  external int internal;
  @IntPtr()
  external int internalHigh;
  @Uint32()
  external int offset;
  @Uint32()
  external int offsetHigh;
  @IntPtr()
  external int hEvent;
}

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
  Pointer<_Overlapped> lpOverlapped,
);
typedef _ReadFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToRead,
  Pointer<Uint32> lpNumberOfBytesRead,
  Pointer<_Overlapped> lpOverlapped,
);

typedef _WriteFileNative = Int32 Function(
  IntPtr hFile,
  Pointer<Uint8> lpBuffer,
  Uint32 nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<_Overlapped> lpOverlapped,
);
typedef _WriteFileDart = int Function(
  int hFile,
  Pointer<Uint8> lpBuffer,
  int nNumberOfBytesToWrite,
  Pointer<Uint32> lpNumberOfBytesWritten,
  Pointer<_Overlapped> lpOverlapped,
);

typedef _CreateEventWNative = IntPtr Function(
  Pointer<Void> lpEventAttributes,
  Int32 bManualReset,
  Int32 bInitialState,
  Pointer<Uint16> lpName,
);
typedef _CreateEventWDart = int Function(
  Pointer<Void> lpEventAttributes,
  int bManualReset,
  int bInitialState,
  Pointer<Uint16> lpName,
);

typedef _ResetEventNative = Int32 Function(IntPtr hEvent);
typedef _ResetEventDart = int Function(int hEvent);

typedef _GetOverlappedResultNative = Int32 Function(
  IntPtr hFile,
  Pointer<_Overlapped> lpOverlapped,
  Pointer<Uint32> lpNumberOfBytesTransferred,
  Int32 bWait,
);
typedef _GetOverlappedResultDart = int Function(
  int hFile,
  Pointer<_Overlapped> lpOverlapped,
  Pointer<Uint32> lpNumberOfBytesTransferred,
  int bWait,
);

typedef _CancelIoExNative = Int32 Function(IntPtr hFile, Pointer<_Overlapped> lpOverlapped);
typedef _CancelIoExDart = int Function(int hFile, Pointer<_Overlapped> lpOverlapped);

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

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
final _createEventW = _kernel32.lookupFunction<_CreateEventWNative, _CreateEventWDart>('CreateEventW');
final _resetEvent = _kernel32.lookupFunction<_ResetEventNative, _ResetEventDart>('ResetEvent');
final _getOverlappedResult =
    _kernel32.lookupFunction<_GetOverlappedResultNative, _GetOverlappedResultDart>('GetOverlappedResult');
final _cancelIoEx = _kernel32.lookupFunction<_CancelIoExNative, _CancelIoExDart>('CancelIoEx');
final _getLastError = _kernel32.lookupFunction<_GetLastErrorNative, _GetLastErrorDart>('GetLastError');
final _closeHandle = _kernel32.lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
final _getProcessHeap = _kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>('GetProcessHeap');
final _heapAlloc = _kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
final _heapFree = _kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');

const int _genericRead = 0x80000000;
const int _genericWrite = 0x40000000;
const int _openExisting = 3;
const int _fileFlagOverlapped = 0x40000000;
const int _heapZeroMemory = 0x00000008;
const int _errorIoPending = 997;
const int _invalidHandleValue = -1;

Pointer<Uint16> _toUtf16(String s) {
  final units = s.codeUnits;
  final heap = _getProcessHeap();
  final ptr = _heapAlloc(heap, _heapZeroMemory, (units.length + 1) * 2).cast<Uint16>();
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

/// 后台 Isolate 专职从命名管道句柄异步（OVERLAPPED）读取 UTF-8 行并转发给 UI Isolate。
void _pipeReaderEntry(List<dynamic> args) {
  final int handle = args[0] as int;
  final SendPort sendPort = args[1] as SendPort;
  final heap = _getProcessHeap();
  const int bufSize = 65536;
  final buf = _heapAlloc(heap, 0, bufSize).cast<Uint8>();
  final bytesReadPtr = _heapAlloc(heap, _heapZeroMemory, 4).cast<Uint32>();
  final overlapped = _heapAlloc(heap, _heapZeroMemory, sizeOf<_Overlapped>()).cast<_Overlapped>();
  final eventHandle = _createEventW(nullptr, 1, 0, nullptr);
  final pending = BytesBuilder(copy: false);

  try {
    if (eventHandle == 0) return;
    while (true) {
      _resetEvent(eventHandle);
      overlapped.ref
        ..internal = 0
        ..internalHigh = 0
        ..offset = 0
        ..offsetHigh = 0
        ..hEvent = eventHandle;
      bytesReadPtr.value = 0;

      var ok = _readFile(handle, buf, bufSize, bytesReadPtr, overlapped);
      if (ok == 0) {
        final err = _getLastError();
        if (err == _errorIoPending) {
          ok = _getOverlappedResult(handle, overlapped, bytesReadPtr, 1);
          if (ok == 0) break;
        } else {
          break;
        }
      }

      final count = bytesReadPtr.value;
      if (count == 0) break;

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
    if (eventHandle != 0) _closeHandle(eventHandle);
    _freeMem(overlapped.cast());
    _freeMem(buf.cast());
    _freeMem(bytesReadPtr.cast());
    sendPort.send(null);
  }
}

/// 后台 Isolate 专职异步（OVERLAPPED）写入命令，确保 Flutter UI 线程永不阻塞在 Win32 I/O 上。
void _pipeWriterEntry(List<dynamic> args) {
  final int handle = args[0] as int;
  final SendPort initReplyPort = args[1] as SendPort;
  final rx = ReceivePort();
  initReplyPort.send(rx.sendPort);

  final heap = _getProcessHeap();
  final writtenPtr = _heapAlloc(heap, _heapZeroMemory, 4).cast<Uint32>();
  final overlapped = _heapAlloc(heap, _heapZeroMemory, sizeOf<_Overlapped>()).cast<_Overlapped>();
  final eventHandle = _createEventW(nullptr, 1, 0, nullptr);

  void cleanup() {
    if (eventHandle != 0) _closeHandle(eventHandle);
    _freeMem(overlapped.cast());
    _freeMem(writtenPtr.cast());
    rx.close();
  }

  rx.listen((msg) {
    if (msg == null) {
      cleanup();
      return;
    }
    if (msg is! List || msg.length != 2) return;
    final Uint8List bytes = msg[0] as Uint8List;
    final SendPort ackPort = msg[1] as SendPort;

    if (eventHandle == 0 || bytes.isEmpty) {
      ackPort.send(false);
      return;
    }

    final buf = _heapAlloc(heap, 0, bytes.length).cast<Uint8>();
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      int offset = 0;
      bool allOk = true;
      while (offset < bytes.length) {
        _resetEvent(eventHandle);
        overlapped.ref
          ..internal = 0
          ..internalHigh = 0
          ..offset = 0
          ..offsetHigh = 0
          ..hEvent = eventHandle;
        writtenPtr.value = 0;

        final remaining = bytes.length - offset;
        final ptr = Pointer<Uint8>.fromAddress(buf.address + offset);
        var ok = _writeFile(handle, ptr, remaining, writtenPtr, overlapped);
        if (ok == 0) {
          final err = _getLastError();
          if (err == _errorIoPending) {
            ok = _getOverlappedResult(handle, overlapped, writtenPtr, 1);
            if (ok == 0) {
              allOk = false;
              break;
            }
          } else {
            allOk = false;
            break;
          }
        }
        final n = writtenPtr.value;
        if (n == 0) {
          allOk = false;
          break;
        }
        offset += n;
      }
      ackPort.send(allOk);
    } finally {
      _freeMem(buf.cast());
    }
  });
}

/// Celeste C# 后台命名管道客户端（NDJSON 协议，复用 celeste.command / celeste.reply / celeste.state）。
class CelestePipeClient {
  final String pipeName;
  int _handle = _invalidHandleValue;
  Isolate? _readerIsolate;
  ReceivePort? _receivePort;
  Isolate? _writerIsolate;
  SendPort? _writerSendPort;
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
      await _startWorkers();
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
      mode: ProcessStartMode.detached,
    );

    for (int i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (_tryOpenPipe()) {
        await _startWorkers();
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
      final h = _createFileW(
        pathPtr,
        _genericRead | _genericWrite,
        0,
        nullptr,
        _openExisting,
        _fileFlagOverlapped,
        0,
      );
      if (h == _invalidHandleValue) return false;
      _handle = h;
      return true;
    } finally {
      _freeMem(pathPtr.cast());
    }
  }

  Future<void> _startWorkers() async {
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

    final writerReadyPort = ReceivePort();
    final writerReady = Completer<SendPort>();
    writerReadyPort.listen((msg) {
      if (msg is SendPort && !writerReady.isCompleted) {
        writerReady.complete(msg);
      }
      writerReadyPort.close();
    });

    _writerIsolate = await Isolate.spawn(_pipeWriterEntry, [_handle, writerReadyPort.sendPort]);
    _writerSendPort = await writerReady.future;
    _readerIsolate = await Isolate.spawn(_pipeReaderEntry, [_handle, _receivePort!.sendPort]);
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
    if (!isConnected || _writerSendPort == null) return {'ok': false, 'error': '未连接到后台'};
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

    final bytes = Uint8List.fromList(utf8.encode('${jsonEncode(payload)}\n'));
    final ackPort = ReceivePort();
    _writerSendPort!.send([bytes, ackPort.sendPort]);
    final writeOk = await ackPort.first.timeout(const Duration(seconds: 5), onTimeout: () => false);
    ackPort.close();

    if (writeOk != true) {
      _pending.remove(reqId);
      return {'ok': false, 'error': '管道写入失败'};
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
        await sendCommand('shutdown').timeout(const Duration(milliseconds: 800));
      } catch (_) {}
    }
    final h = _handle;
    _handle = _invalidHandleValue;
    if (h != _invalidHandleValue) {
      _cancelIoEx(h, nullptr);
      _closeHandle(h);
    }
    _writerSendPort?.send(null);
    _writerSendPort = null;
    _readerIsolate?.kill(priority: Isolate.immediate);
    _writerIsolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();
    await _events.close();
  }
}
