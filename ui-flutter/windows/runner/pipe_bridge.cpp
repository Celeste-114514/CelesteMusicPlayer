#include "pipe_bridge.h"

#include <utility>

PipeBridge::PipeBridge(HWND notify_hwnd) : notify_hwnd_(notify_hwnd) {}

PipeBridge::~PipeBridge() {
  Disconnect();
}

bool PipeBridge::Connect(const std::wstring& pipe_name) {
  Disconnect();

  std::wstring full_path = L"\\\\.\\pipe\\" + pipe_name;
  HANDLE h = CreateFileW(full_path.c_str(), GENERIC_READ | GENERIC_WRITE, 0,
                         nullptr, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, nullptr);
  if (h == INVALID_HANDLE_VALUE) {
    return false;
  }

  pipe_ = h;
  stop_.store(false);
  connected_.store(true);

  reader_thread_ = std::thread(&PipeBridge::ReaderLoop, this, h);
  writer_thread_ = std::thread(&PipeBridge::WriterLoop, this, h);
  return true;
}

bool PipeBridge::SendLine(std::string line) {
  if (!connected_.load()) {
    return false;
  }
  if (line.empty() || line.back() != '\n') {
    line.push_back('\n');
  }
  {
    std::lock_guard<std::mutex> lock(write_mutex_);
    write_queue_.push_back(std::move(line));
  }
  write_cv_.notify_one();
  return true;
}

void PipeBridge::Disconnect() {
  stop_.store(true);
  connected_.store(false);
  write_cv_.notify_all();

  HANDLE h = pipe_;
  if (h != INVALID_HANDLE_VALUE) {
    CancelIoEx(h, nullptr);
  }

  if (reader_thread_.joinable()) {
    reader_thread_.join();
  }
  if (writer_thread_.joinable()) {
    writer_thread_.join();
  }

  if (pipe_ != INVALID_HANDLE_VALUE) {
    CloseHandle(pipe_);
    pipe_ = INVALID_HANDLE_VALUE;
  }

  {
    std::lock_guard<std::mutex> lock(write_mutex_);
    write_queue_.clear();
  }
  {
    std::lock_guard<std::mutex> lock(read_mutex_);
    incoming_lines_.clear();
  }
}

std::vector<std::string> PipeBridge::DrainIncomingLines() {
  std::lock_guard<std::mutex> lock(read_mutex_);
  std::vector<std::string> out;
  out.swap(incoming_lines_);
  return out;
}

void PipeBridge::ReaderLoop(HANDLE pipe) {
  HANDLE event_handle = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (!event_handle) {
    connected_.store(false);
    if (notify_hwnd_) PostMessage(notify_hwnd_, kMsgPipeDisconnected, 0, 0);
    return;
  }

  constexpr DWORD kBufSize = 65536;
  std::vector<char> buf(kBufSize);
  std::string pending;
  pending.reserve(65536);

  while (!stop_.load()) {
    ResetEvent(event_handle);
    OVERLAPPED ov{};
    ov.hEvent = event_handle;
    DWORD bytes_read = 0;

    BOOL ok = ReadFile(pipe, buf.data(), kBufSize, &bytes_read, &ov);
    if (!ok) {
      DWORD err = GetLastError();
      if (err == ERROR_IO_PENDING) {
        if (!GetOverlappedResult(pipe, &ov, &bytes_read, TRUE)) {
          break;
        }
      } else {
        break;
      }
    }

    if (bytes_read == 0) {
      break;
    }

    bool pushed = false;
    size_t start = 0;
    for (DWORD i = 0; i < bytes_read; ++i) {
      if (buf[i] == '\n') {
        if (i > start) {
          pending.append(buf.data() + start, i - start);
        }
        while (!pending.empty() &&
               (pending.back() == '\r' || pending.back() == '\n')) {
          pending.pop_back();
        }
        if (!pending.empty()) {
          std::lock_guard<std::mutex> lock(read_mutex_);
          incoming_lines_.push_back(std::move(pending));
          pending.clear();
          pushed = true;
        }
        start = static_cast<size_t>(i) + 1;
      }
    }
    if (start < bytes_read) {
      pending.append(buf.data() + start, bytes_read - start);
    }

    if (pushed && notify_hwnd_) {
      PostMessage(notify_hwnd_, kMsgPipeLinesReady, 0, 0);
    }
  }

  CloseHandle(event_handle);
  bool was_connected = connected_.exchange(false);
  if (was_connected && !stop_.load() && notify_hwnd_) {
    PostMessage(notify_hwnd_, kMsgPipeDisconnected, 0, 0);
  }
}

void PipeBridge::WriterLoop(HANDLE pipe) {
  HANDLE event_handle = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (!event_handle) {
    return;
  }

  while (!stop_.load()) {
    std::string line;
    {
      std::unique_lock<std::mutex> lock(write_mutex_);
      write_cv_.wait(lock,
                     [this] { return stop_.load() || !write_queue_.empty(); });
      if (stop_.load()) break;
      line = std::move(write_queue_.front());
      write_queue_.pop_front();
    }

    size_t offset = 0;
    while (offset < line.size() && !stop_.load()) {
      ResetEvent(event_handle);
      OVERLAPPED ov{};
      ov.hEvent = event_handle;
      DWORD written = 0;
      DWORD to_write = static_cast<DWORD>(line.size() - offset);

      BOOL ok = WriteFile(pipe, line.data() + offset, to_write, &written, &ov);
      if (!ok) {
        DWORD err = GetLastError();
        if (err == ERROR_IO_PENDING) {
          if (!GetOverlappedResult(pipe, &ov, &written, TRUE)) {
            connected_.store(false);
            break;
          }
        } else {
          connected_.store(false);
          break;
        }
      }
      if (written == 0) {
        connected_.store(false);
        break;
      }
      offset += written;
    }

    if (!connected_.load()) {
      break;
    }
  }

  CloseHandle(event_handle);
}
