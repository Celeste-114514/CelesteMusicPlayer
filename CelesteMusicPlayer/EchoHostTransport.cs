using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

namespace CelesteMusicPlayer
{
    /// <summary>
    /// ECHO audio-host 的进程外传输层（方案 A / 阶段 A1）。
    ///
    /// 【为什么不能直接用 System.Diagnostics.Process】
    /// audio-host 的 JSON-RPC 走 **fd 3（宿主→daemon）与 fd 4（daemon→宿主）**
    /// （ECHO 自己用 Node 的 stdio:['pipe','pipe','pipe','pipe','pipe']，由 libuv 在
    /// Windows 上替子进程显式建立 fd 3/4）。
    /// 本类用 CreateProcessW + STARTUPINFOEXW + PROC_THREAD_ATTRIBUTE_HANDLE_LIST
    /// 精确控制句柄继承，复现同一件事。
    ///
    /// 【当前实际用标准流（fd 0/1）而非 fd 3/4 —— 重要】
    /// 实测发现：宿主只做 `_get_osfhandle(fd)`，**自己不调用 _open_osfhandle**，
    /// 也就是它假定父进程已经把 fd 3/4 建好了。而 Windows CRT 只从 STARTUPINFO 的
    /// 三个标准句柄建立 fd 0/1/2，**继承来的额外管道句柄不会自动变成 fd 3/4**。
    /// libuv 之所以能用 fd 3/4，是因为它在子进程侧显式做了 fd 关联。
    /// 我们没有那一层，所以传 `--rpc-stdin-fd 0 --rpc-stdout-fd 1`，
    /// 让 RPC 走标准输入/输出，日志走标准错误（fd 2）。
    /// 宿主对这两条管道的要求（已从源码确认）：readJsonRpcFd 用 PeekNamedPipe，
    /// 必须是**真正的命名管道**，读端要支持"先看有没有数据再读"。
    ///
    /// 【契约】命令与事件都是「一行一个 JSON」（换行分隔），见 main.cpp 按 '\n' 切分。
    /// </summary>
    internal sealed class EchoHostTransport : IDisposable
    {
        // ---- Win32 ----
        private const uint STARTF_USESTDHANDLES = 0x00000100;
        private const uint EXTENDED_STARTUPINFO_PRESENT = 0x00080000;
        private const uint PROC_THREAD_ATTRIBUTE_HANDLE_LIST = 0x00020002;
        private const uint HANDLE_FLAG_INHERIT = 0x00000001;
        private const uint CREATE_NO_WINDOW = 0x08000000;
        private const uint CREATE_UNICODE_ENVIRONMENT = 0x00000400;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct STARTUPINFOEXW
        {
            public STARTUPINFOW StartupInfo;
            public IntPtr lpAttributeList;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct STARTUPINFOW
        {
            public int cb;
            public string? lpReserved;
            public string? lpDesktop;
            public string? lpTitle;
            public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
            public short wShowWindow, cbReserved2;
            public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct PROCESS_INFORMATION
        {
            public IntPtr hProcess, hThread;
            public int dwProcessId, dwThreadId;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CreatePipe(out SafeFileHandle hReadPipe, out SafeFileHandle hWritePipe, IntPtr lpPipeAttributes, int nSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetHandleInformation(SafeFileHandle hObject, uint dwMask, uint dwFlags);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool InitializeProcThreadAttributeList(IntPtr lpAttributeList, int dwAttributeCount, int dwFlags, ref IntPtr lpSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool UpdateProcThreadAttribute(IntPtr lpAttributeList, uint dwFlags, IntPtr attribute, IntPtr lpValue, IntPtr cbSize, IntPtr lpPreviousValue, IntPtr lpReturnSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern void DeleteProcThreadAttributeList(IntPtr lpAttributeList);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CreateProcessW(
            string? lpApplicationName, string lpCommandLine, IntPtr lpProcessAttributes, IntPtr lpThreadAttributes,
            bool bInheritHandles, uint dwCreationFlags, IntPtr lpEnvironment, string? lpCurrentDirectory,
            ref STARTUPINFOEXW lpStartupInfo, out PROCESS_INFORMATION lpProcessInformation);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint WaitForSingleObject(SafeHandle hHandle, uint dwMilliseconds);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool TerminateProcess(SafeHandle hProcess, uint uExitCode);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr hObject);

        // ---- 状态 ----
        private readonly string _exePath;
        private readonly string _arguments;
        private SafeFileHandle? _toHostWrite;      // 宿主写 → 子进程 fd 3 读
        private SafeFileHandle? _fromHostRead;     // 子进程 fd 4 写 → 宿主读
        private StreamWriter? _writer;
        private readonly SemaphoreSlim _writeGate = new(1, 1);
        private StreamReader? _reader;
        private SafeProcessHandle? _process;
        private IntPtr _attributeList;
        private Thread? _readThread;
        private readonly CancellationTokenSource _shutdown = new();
        private long _nextId;
        private bool _disposed;

        private readonly ConcurrentDictionary<long, TaskCompletionSource<JsonElement>> _pending = new();
        private readonly ConcurrentDictionary<string, Action<JsonElement>> _eventHandlers = new(StringComparer.Ordinal);

        /// <summary>宿主进程已退出（读线程遇到 EOF 或管道断开）。</summary>
        public event Action<string>? Disconnected;

        /// <summary>宿主往 stdout/stderr 打的日志行（排查用）。</summary>
        public event Action<string>? LogLine;

        /// <summary>收到推送事件（未注册专门处理器时走这里）。</summary>
        public event Action<string, JsonElement>? EventReceived;

        internal EchoHostTransport(string exePath, string arguments)
        {
            _exePath = exePath;
            _arguments = arguments;
        }

        /// <summary>宿主是否仍在运行。</summary>
        public bool IsRunning => _process != null && !_process.IsClosed && WaitForSingleObject(_process, 0) == 0x00000102 /* WAIT_TIMEOUT */;

        /// <summary>
        /// 启动宿主并建立 fd 3/4 通道。
        /// arguments 里必须已含 `--no-stdin --defer-device-open --rpc-stdin-fd 3 --rpc-stdout-fd 4`。
        /// </summary>
        internal void Start()
        {
            ObjectDisposedException.ThrowIf(_disposed, this);

            // 三条管道即子进程的标准流：
            //   stdin  (fd 0) ← 宿主写命令
            //   stdout (fd 1) → 宿主读响应/事件
            //   stderr (fd 2) → 宿主读日志
            // 宿主参数用 --rpc-stdin-fd 0 --rpc-stdout-fd 1（见类注释：Windows CRT 不会
            // 自动把继承管道变成 fd 3/4，而宿主只做 _get_osfhandle，不自己建 fd）。
            if (!CreatePipe(out SafeFileHandle stdinRead, out SafeFileHandle stdinWrite, IntPtr.Zero, 0))
                throw new IOException("CreatePipe(stdin) 失败：" + Marshal.GetLastWin32Error());
            if (!CreatePipe(out SafeFileHandle stdoutRead, out SafeFileHandle stdoutWrite, IntPtr.Zero, 0))
                throw new IOException("CreatePipe(stdout) 失败：" + Marshal.GetLastWin32Error());
            if (!CreatePipe(out SafeFileHandle stderrRead, out SafeFileHandle stderrWrite, IntPtr.Zero, 0))
                throw new IOException("CreatePipe(stderr) 失败：" + Marshal.GetLastWin32Error());

            // 子进程要继承的是这 3 个端；宿主自己保留的对端必须**不可继承**，
            // 否则宿主持有的写端会让子进程永远读不到 EOF（管道不关闭）。
            foreach (SafeFileHandle childSide in new[] { stdinRead, stdoutWrite, stderrWrite })
            {
                if (!SetHandleInformation(childSide, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT))
                    throw new IOException("SetHandleInformation(子进程侧) 失败：" + Marshal.GetLastWin32Error());
            }

            foreach (SafeFileHandle parentSide in new[] { stdinWrite, stdoutRead, stderrRead })
            {
                if (!SetHandleInformation(parentSide, HANDLE_FLAG_INHERIT, 0))
                    throw new IOException("SetHandleInformation(宿主侧) 失败：" + Marshal.GetLastWin32Error());
            }

            // 只允许这 3 个句柄被继承（避免泄漏其它可继承句柄给子进程）
            IntPtr size = IntPtr.Zero;
            InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
            _attributeList = Marshal.AllocHGlobal(size.ToInt32());
            if (!InitializeProcThreadAttributeList(_attributeList, 1, 0, ref size))
                throw new IOException("InitializeProcThreadAttributeList 失败：" + Marshal.GetLastWin32Error());

            IntPtr[] inheritable = new[]
            {
                stdinRead.DangerousGetHandle(),
                stdoutWrite.DangerousGetHandle(),
                stderrWrite.DangerousGetHandle(),
            };
            GCHandle pinned = GCHandle.Alloc(inheritable, GCHandleType.Pinned);
            try
            {
                if (!UpdateProcThreadAttribute(
                        _attributeList,
                        0,
                        (IntPtr)PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                        pinned.AddrOfPinnedObject(),
                        (IntPtr)(IntPtr.Size * inheritable.Length),
                        IntPtr.Zero,
                        IntPtr.Zero))
                {
                    throw new IOException("UpdateProcThreadAttribute 失败：" + Marshal.GetLastWin32Error());
                }

                var si = new STARTUPINFOEXW
                {
                    StartupInfo = new STARTUPINFOW
                    {
                        cb = Marshal.SizeOf<STARTUPINFOEXW>(),
                        dwFlags = (int)STARTF_USESTDHANDLES,
                        hStdInput = stdinRead.DangerousGetHandle(),
                        hStdOutput = stdoutWrite.DangerousGetHandle(),
                        hStdError = stderrWrite.DangerousGetHandle(),
                    },
                    lpAttributeList = _attributeList,
                };

                string commandLine = "\"" + _exePath + "\" " + _arguments;
                if (!CreateProcessW(
                        null, commandLine, IntPtr.Zero, IntPtr.Zero,
                        bInheritHandles: true,
                        CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT,
                        IntPtr.Zero, null, ref si, out PROCESS_INFORMATION pi))
                {
                    throw new IOException("CreateProcessW 失败：" + Marshal.GetLastWin32Error());
                }

                _process = new SafeProcessHandle(pi.hProcess, ownsHandle: true);
                CloseHandle(pi.hThread);
            }
            finally
            {
                pinned.Free();
            }

            // 子进程侧的句柄在父进程里必须立刻关掉，否则管道永不 EOF。
            stdinRead.Dispose();
            stdoutWrite.Dispose();
            stderrWrite.Dispose();

            _toHostWrite = stdinWrite;
            _fromHostRead = stdoutRead;
            _writer = new StreamWriter(new FileStream(stdinWrite, FileAccess.Write), new UTF8Encoding(false)) { AutoFlush = true, NewLine = "\n" };
            _reader = new StreamReader(new FileStream(stdoutRead, FileAccess.Read), new UTF8Encoding(false));

            _readThread = new Thread(ReadLoop) { IsBackground = true, Name = "echo-host-rpc" };
            _readThread.Start();

            // stdout 现在是协议通道（响应/事件），日志只走 stderr
            _ = Task.Run(() => PumpLogs(stderrRead, "err"));
        }

        private void PumpLogs(SafeFileHandle handle, string channel)
        {
            try
            {
                using var reader = new StreamReader(new FileStream(handle, FileAccess.Read), new UTF8Encoding(false));
                string? line;
                while ((line = reader.ReadLine()) != null)
                {
                    if (line.Length > 0)
                    {
                        LogLine?.Invoke(line);
                    }
                }
            }
            catch (Exception caught)
            {
                LogLine?.Invoke("[transport] 日志通道(" + channel + ")结束：" + caught.Message);
            }
        }

        private void ReadLoop()
        {
            try
            {
                string? line;
                while (!_shutdown.IsCancellationRequested && (line = _reader!.ReadLine()) != null)
                {
                    if (line.Length == 0)
                    {
                        continue;
                    }

                    JsonDocument doc;
                    try
                    {
                        doc = JsonDocument.Parse(line);
                    }
                    catch (JsonException)
                    {
                        LogLine?.Invoke("[transport] 非 JSON 行：" + line);
                        continue;
                    }

                    using (doc)
                    {
                        JsonElement root = doc.RootElement;
                        // 有 id = 对命令的响应；无 id 但有 method = 推送事件；其余（ready/pos）也是推送。
                        if (root.TryGetProperty("id", out JsonElement idEl) && idEl.ValueKind == JsonValueKind.Number)
                        {
                            long id = idEl.GetInt64();
                            if (_pending.TryRemove(id, out TaskCompletionSource<JsonElement>? tcs))
                            {
                                tcs.TrySetResult(root.Clone());
                            }
                        }
                        else if (root.TryGetProperty("method", out JsonElement methodEl) && methodEl.ValueKind == JsonValueKind.String)
                        {
                            DispatchEvent(methodEl.GetString() ?? "", root);
                        }
                        else
                        {
                            DispatchEvent("__raw__", root);
                        }
                    }
                }

                Disconnected?.Invoke("宿主关闭了 RPC 通道");
            }
            catch (Exception caught)
            {
                Disconnected?.Invoke("读线程异常：" + caught.Message);
            }
            finally
            {
                // 宿主没了：让所有等待中的调用立刻失败，不要挂死
                foreach (KeyValuePair<long, TaskCompletionSource<JsonElement>> kv in _pending)
                {
                    kv.Value.TrySetException(new IOException("audio-host 连接已断开"));
                }

                _pending.Clear();
            }
        }

        private void DispatchEvent(string method, JsonElement root)
        {
            JsonElement payload = root.TryGetProperty("params", out JsonElement p) ? p.Clone() : root.Clone();
            if (_eventHandlers.TryGetValue(method, out Action<JsonElement>? handler))
            {
                try { handler(payload); }
                catch (Exception caught) { LogLine?.Invoke("[transport] 事件处理器异常(" + method + ")：" + caught.Message); }
                return;
            }

            try { EventReceived?.Invoke(method, payload); }
            catch (Exception caught) { LogLine?.Invoke("[transport] 事件回调异常(" + method + ")：" + caught.Message); }
        }

        /// <summary>注册某个推送事件的处理器。</summary>
        internal void OnEvent(string method, Action<JsonElement> handler)
            => _eventHandlers[method] = handler;

        /// <summary>发一条命令并等响应。超时抛 TimeoutException。</summary>
        internal async Task<JsonElement> InvokeAsync(string method, object? parameters = null, int timeoutMs = 10000)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            if (_writer == null)
            {
                throw new InvalidOperationException("传输层尚未启动。");
            }

            long id = Interlocked.Increment(ref _nextId);
            var tcs = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);
            _pending[id] = tcs;

            var envelope = new Dictionary<string, object?>
            {
                ["jsonrpc"] = "2.0",
                ["id"] = id,
                ["method"] = method,
            };
            if (parameters != null)
            {
                envelope["params"] = parameters;
            }

            using var timeout = new CancellationTokenSource(timeoutMs);
            try
            {
                await _writeGate.WaitAsync(timeout.Token).ConfigureAwait(false);
                try
                {
                    ObjectDisposedException.ThrowIf(_disposed, this);
                    await _writer.WriteLineAsync(JsonSerializer.Serialize(envelope).AsMemory(), timeout.Token).ConfigureAwait(false);
                }
                finally
                {
                    _writeGate.Release();
                }
                return await tcs.Task.WaitAsync(timeout.Token).ConfigureAwait(false);
            }
            catch (OperationCanceledException) when (timeout.IsCancellationRequested)
            {
                throw new TimeoutException($"等待 {method} 响应超时（{timeoutMs}ms）");
            }
            finally
            {
                _pending.TryRemove(id, out _);
            }
        }

        /// <summary>发命令但不等待（用于停止/关闭这类无需结果的指令）。</summary>
        internal void Notify(string method, object? parameters = null)
        {
            if (_writer == null)
            {
                return;
            }

            long id = Interlocked.Increment(ref _nextId);
            var envelope = new Dictionary<string, object?>
            {
                ["jsonrpc"] = "2.0",
                ["id"] = id,
                ["method"] = method,
            };
            if (parameters != null)
            {
                envelope["params"] = parameters;
            }

            if (!_writeGate.Wait(0)) return; // Dispose can terminate a host whose pipe is blocked.
            try
            {
                _writer.WriteLine(JsonSerializer.Serialize(envelope));
            }
            catch (Exception caught)
            {
                LogLine?.Invoke("[transport] Notify 写入失败(" + method + ")：" + caught.Message);
            }
            finally
            {
                _writeGate.Release();
            }
        }

        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            try { Notify("rpc.shutdown"); } catch { /* 宿主可能已退出 */ }

            try { _shutdown.Cancel(); } catch { /* 忽略 */ }

            // 给宿主一点时间自己退出，再强杀
            try
            {
                if (_process != null && !_process.IsClosed && WaitForSingleObject(_process, 1500) == 0x00000102)
                {
                    TerminateProcess(_process, 1);
                }
            }
            catch { /* 忽略 */ }

            try { _writer?.Dispose(); } catch { /* 忽略 */ }
            try { _reader?.Dispose(); } catch { /* 忽略 */ }
            try { _toHostWrite?.Dispose(); } catch { /* 忽略 */ }
            try { _fromHostRead?.Dispose(); } catch { /* 忽略 */ }
            try { _process?.Dispose(); } catch { /* 忽略 */ }

            if (_attributeList != IntPtr.Zero)
            {
                DeleteProcThreadAttributeList(_attributeList);
                Marshal.FreeHGlobal(_attributeList);
                _attributeList = IntPtr.Zero;
            }

            _shutdown.Dispose();
        }
    }
}
