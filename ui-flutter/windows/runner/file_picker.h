#ifndef RUNNER_FILE_PICKER_H_
#define RUNNER_FILE_PICKER_H_

#include <flutter/encodable_value.h>
#include <flutter/method_result.h>
#include <windows.h>

void PickPath(HWND owner, const flutter::EncodableMap& args,
              flutter::MethodResult<flutter::EncodableValue>& result);

#endif  // RUNNER_FILE_PICKER_H_
