#include "file_picker.h"

#include <shobjidl.h>
#include <wrl/client.h>

#include <memory>
#include <string>

namespace {
using Microsoft::WRL::ComPtr;
using flutter::EncodableList;
using flutter::EncodableValue;

template <typename T>
const T* Argument(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(EncodableValue(key));
  return it == args.end() ? nullptr : std::get_if<T>(&it->second);
}

std::wstring Wide(const std::string& text) {
  const int length = static_cast<int>(text.size());
  const int count =
      MultiByteToWideChar(CP_UTF8, 0, text.data(), length, nullptr, 0);
  std::wstring wide(count, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), length, wide.data(), count);
  return wide;
}

HRESULT AppendPath(IShellItem* item, EncodableList& paths) {
  PWSTR raw = nullptr;
  HRESULT hr = item->GetDisplayName(SIGDN_FILESYSPATH, &raw);
  if (FAILED(hr)) return hr;
  std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> name(raw, CoTaskMemFree);
  const int count =
      WideCharToMultiByte(CP_UTF8, 0, name.get(), -1, nullptr, 0, nullptr, nullptr);
  if (count == 0) return HRESULT_FROM_WIN32(GetLastError());
  std::string path(count, '\0');
  WideCharToMultiByte(CP_UTF8, 0, name.get(), -1, path.data(), count, nullptr,
                      nullptr);
  path.pop_back();
  paths.emplace_back(std::move(path));
  return S_OK;
}

HRESULT ShowPicker(HWND owner, const flutter::EncodableMap& args,
                   EncodableList& paths) {
  const auto* mode = Argument<std::string>(args, "mode");
  if (!mode || (*mode != "open" && *mode != "folder" && *mode != "save")) {
    return E_INVALIDARG;
  }
  const bool save = *mode == "save";
  const bool folder = *mode == "folder";
  const auto* multi = Argument<bool>(args, "multiple");
  const bool multiple = *mode == "open" && multi && *multi;
  ComPtr<IFileDialog> dialog;
  HRESULT hr = CoCreateInstance(save ? CLSID_FileSaveDialog : CLSID_FileOpenDialog,
                                nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&dialog));
  if (FAILED(hr)) return hr;

  FILEOPENDIALOGOPTIONS options;
  if (FAILED(hr = dialog->GetOptions(&options))) return hr;
  options |= FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_PATHMUSTEXIST;
  if (folder) options |= FOS_PICKFOLDERS;
  if (save) options |= FOS_OVERWRITEPROMPT;
  else options |= FOS_FILEMUSTEXIST;
  if (multiple) options |= FOS_ALLOWMULTISELECT;
  if (FAILED(hr = dialog->SetOptions(options))) return hr;

  if (const auto* title = Argument<std::string>(args, "title")) {
    if (FAILED(hr = dialog->SetTitle(Wide(*title).c_str()))) return hr;
  }
  if (const auto* name = Argument<std::string>(args, "suggestedName")) {
    if (FAILED(hr = dialog->SetFileName(Wide(*name).c_str()))) return hr;
  }
  if (const auto* extensions = Argument<EncodableList>(args, "extensions");
      !folder && extensions && !extensions->empty()) {
    std::wstring pattern, default_extension;
    for (const auto& value : *extensions) {
      const auto* extension = std::get_if<std::string>(&value);
      if (!extension || extension->empty()) return E_INVALIDARG;
      const auto wide = Wide(*extension);
      if (pattern.empty()) default_extension = wide;
      else pattern += L";";
      pattern += L"*." + wide;
    }
    const std::wstring label = L"支持的文件 (" + pattern + L")";
    const COMDLG_FILTERSPEC filter{label.c_str(), pattern.c_str()};
    if (FAILED(hr = dialog->SetFileTypes(1, &filter))) return hr;
    if (save && FAILED(hr = dialog->SetDefaultExtension(default_extension.c_str())))
      return hr;
  }
  if (FAILED(hr = dialog->Show(owner))) return hr;
  if (!multiple) {
    ComPtr<IShellItem> item;
    if (FAILED(hr = dialog->GetResult(&item))) return hr;
    return AppendPath(item.Get(), paths);
  }

  ComPtr<IFileOpenDialog> open;
  ComPtr<IShellItemArray> items;
  if (FAILED(hr = dialog.As(&open))) return hr;
  if (FAILED(hr = open->GetResults(&items))) return hr;
  DWORD count;
  if (FAILED(hr = items->GetCount(&count))) return hr;
  for (DWORD index = 0; index < count; ++index) {
    ComPtr<IShellItem> item;
    if (FAILED(hr = items->GetItemAt(index, &item))) return hr;
    if (FAILED(hr = AppendPath(item.Get(), paths))) return hr;
  }
  return S_OK;
}
}  // namespace

void PickPath(HWND owner, const flutter::EncodableMap& args,
              flutter::MethodResult<flutter::EncodableValue>& result) {
  EncodableList paths;
  const HRESULT hr = ShowPicker(owner, args, paths);
  if (SUCCEEDED(hr) || hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result.Success(EncodableValue(std::move(paths)));
  } else {
    result.Error("picker_failed", "无法打开 Windows 文件选择器。",
                 EncodableValue(static_cast<int32_t>(hr)));
  }
}
