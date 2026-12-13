#ifndef RUNNER_PIPE_BRIDGE_H_
#define RUNNER_PIPE_BRIDGE_H_

#include <windows.h>

#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

constexpr UINT kMsgPipeLinesReady = WM_APP + 101;
constexpr UINT kMsgPipeDisconnected = WM_APP + 102;

// Full-duplex Win32 overlapped named-pipe client running on dedicated C++ threads.
// All Win32 OVERLAPPED structures stay strictly owned by their worker threads
// until CancelIoEx + thread join completes, preventing any heap use-after-free.
class PipeBridge {
 public:
  explicit PipeBridge(HWND notify_hwnd);
  ~PipeBridge();

  bool Connect(const std::wstring& pipe_name);
  bool SendLine(std::string line);
  void Disconnect();
  bool IsConnected() const { return connected_.load(); }

  std::vector<std::string> DrainIncomingLines();

 private:
  void ReaderLoop(HANDLE pipe);
  void WriterLoop(HANDLE pipe);

  HWND notify_hwnd_;
  HANDLE pipe_ = INVALID_HANDLE_VALUE;
  std::atomic<bool> connected_{false};
  std::atomic<bool> stop_{false};

  std::thread reader_thread_;
  std::thread writer_thread_;

  std::mutex write_mutex_;
  std::condition_variable write_cv_;
  std::deque<std::string> write_queue_;

  std::mutex read_mutex_;
  std::vector<std::string> incoming_lines_;
};

#endif  // RUNNER_PIPE_BRIDGE_H_
