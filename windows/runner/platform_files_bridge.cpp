#include "platform_files_bridge.h"
#include "comic_pdf.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl_core.h>
#include <shellapi.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <filesystem>
#include <string>
#include <utility>

namespace {
using winrt::Windows::ApplicationModel::DataTransfer::DataPackageOperation;
using winrt::Windows::ApplicationModel::DataTransfer::DataRequest;
using winrt::Windows::ApplicationModel::DataTransfer::DataRequestDeferral;
using winrt::Windows::ApplicationModel::DataTransfer::DataRequestedEventArgs;
using winrt::Windows::ApplicationModel::DataTransfer::DataTransferManager;
using winrt::Windows::Storage::IStorageItem;
using winrt::Windows::Storage::StorageFile;

// Keep the request alive across asynchronous file access. No bridge/window state
// is captured by this coroutine, so closing a window cannot dereference it.
winrt::fire_and_forget ProvideStorageFile(DataRequest request, winrt::hstring path) {
  DataRequestDeferral deferral{nullptr};
  try {
    deferral = request.GetDeferral();
    const auto file = co_await StorageFile::GetFileFromPathAsync(path);
    auto items = winrt::single_threaded_vector<IStorageItem>();
    items.Append(file);
    const auto data = request.Data();
    data.Properties().Title(file.DisplayName());
    data.RequestedOperation(DataPackageOperation::Copy);
    data.SetStorageItems(items, true);
  } catch (...) {
    try {
      request.FailWithDisplayText(L"The comic page could not be shared. Export it and try again.");
    } catch (...) {
      // The share UI may already have been closed by the user.
    }
  }
  if (deferral) {
    try { deferral.Complete(); } catch (...) {}
  }
}
}  // namespace

PlatformFilesBridge::PlatformFilesBridge(flutter::BinaryMessenger* messenger,
                                         HWND window)
    : window_(window),
      channel_(std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "comic_reader/files", &flutter::StandardMethodCodec::GetInstance())) {
  pdf_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "comic_reader/pdf", &flutter::StandardMethodCodec::GetInstance());
  pdf_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleComicPdf(call, std::move(result), lifetime_);
  });
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { Handle(call, std::move(result)); });
}

PlatformFilesBridge::~PlatformFilesBridge() {
  lifetime_.reset();
  pdf_channel_->SetMethodCallHandler(nullptr);
  data_requested_.revoke();
  channel_->SetMethodCallHandler(nullptr);
}

void PlatformFilesBridge::Handle(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "takePendingFiles") {
    // Launch paths use the runner's existing Dart entrypoint arguments.
    result->Success(flutter::EncodableValue(flutter::EncodableList{}));
    return;
  }
  if (call.method_name() == "complete") {
    result->Success();
    return;
  }
  const bool open_folder = call.method_name() == "openSourceFolder";
  if (!open_folder && call.method_name() != "shareFile") {
    result->NotImplemented();
    return;
  }
  const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!arguments) {
    result->Error("ARG", "Missing file arguments");
    return;
  }
  const auto found = arguments->find(flutter::EncodableValue("path"));
  const auto* path = found == arguments->end() ? nullptr
      : std::get_if<std::string>(&found->second);
  if (!path || path->empty()) {
    result->Error("ARG", "Missing file path");
    return;
  }
  try {
    if (open_folder) {
      const std::filesystem::path source(winrt::to_hstring(*path).c_str());
      std::error_code error;
      const auto status = std::filesystem::status(source, error);
      if (!source.is_absolute() || error || !std::filesystem::exists(status)) {
        result->Success(flutter::EncodableValue(false));
        return;
      }
      const auto folder = std::filesystem::is_directory(status) ? source : source.parent_path();
      const auto opened = ShellExecuteW(window_, L"explore", folder.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
      result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(opened) > 32));
      return;
    }
    if (!DataTransferManager::IsSupported()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    // Desktop apps must use the HWND interop API, not GetForCurrentView.
    // https://learn.microsoft.com/windows/apps/develop/ui/display-ui-objects
    auto interop = winrt::get_activation_factory<DataTransferManager,
                                                IDataTransferManagerInterop>();
    if (!manager_) {
      winrt::check_hresult(interop->GetForWindow(
          window_, winrt::guid_of<DataTransferManager>(), winrt::put_abi(manager_)));
    }
    data_requested_.revoke();
    std::string normalized_path = *path;
    std::replace(normalized_path.begin(), normalized_path.end(), '/', '\\');
    data_requested_ = manager_.DataRequested(
        winrt::auto_revoke,
        [file_path = winrt::to_hstring(normalized_path)](
            DataTransferManager const&, DataRequestedEventArgs const& args) {
          args.Request().Data().Properties().Title(L"Comic page");
          ProvideStorageFile(args.Request(), file_path);
        });
    winrt::check_hresult(interop->ShowShareUIForWindow(window_));
    // The panel was presented; this does not claim that a recipient sent it.
    result->Success(flutter::EncodableValue(true));
  } catch (winrt::hresult_error const& error) {
    result->Error(open_folder ? "FOLDER" : "SHARE", winrt::to_string(error.message()));
  } catch (...) {
    result->Error(open_folder ? "FOLDER" : "SHARE", "Windows file action is unavailable");
  }
}
