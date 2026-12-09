// Windows side of com.hxwatermark/photos.
//
// The Dart contract is identical to the macOS bridge: inspect/decode/export run
// on a worker thread, dialogs run on the platform thread, and every path is a
// plain Windows file path.
#pragma once

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <functional>
#include <memory>
#include <string>
#include <vector>

class PhotoBridge {
 public:
  PhotoBridge(flutter::BinaryMessenger* messenger, HWND window);
  ~PhotoBridge();

  // Returns true when the bridge consumed the message.
  bool HandleMessage(HWND window, UINT message, WPARAM wparam, LPARAM lparam);

 private:
  using Encodable = flutter::EncodableValue;
  using Result = flutter::MethodResult<Encodable>;
  using Call = flutter::MethodCall<Encodable>;

  void HandleMethodCall(const Call& call, std::unique_ptr<Result> result);
  void PostToMain(std::function<void()> task);

  void Choose(int kind, std::unique_ptr<Result> result);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<Encodable>> channel_;
};
