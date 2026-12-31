#ifndef RUNNER_PLATFORM_FILES_BRIDGE_H_
#define RUNNER_PLATFORM_FILES_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <winrt/Windows.ApplicationModel.DataTransfer.h>

#include <memory>

// The HWND owns the WinRT share context; destroy this before the Flutter engine.
class PlatformFilesBridge {
 public:
  PlatformFilesBridge(flutter::BinaryMessenger* messenger, HWND window);
  ~PlatformFilesBridge();

 private:
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HWND window_;
  std::shared_ptr<void> lifetime_ = std::make_shared<int>(0);
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> pdf_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  winrt::Windows::ApplicationModel::DataTransfer::DataTransferManager manager_{nullptr};
  winrt::Windows::ApplicationModel::DataTransfer::DataTransferManager::DataRequested_revoker
      data_requested_;
};

#endif  // RUNNER_PLATFORM_FILES_BRIDGE_H_
