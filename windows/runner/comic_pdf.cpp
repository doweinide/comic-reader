#include "comic_pdf.h"

#include <windows.h>
#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <vector>
#include <utility>

namespace {
using namespace winrt::Windows::Data::Pdf;
using namespace winrt::Windows::Storage;
using namespace winrt::Windows::Storage::Streams;
using winrt::Windows::Graphics::Imaging::BitmapEncoder;
using Value = flutter::EncodableValue;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;

void Require(bool condition) {
  if (!condition) throw winrt::hresult_invalid_argument();
}

auto PageSize(const PdfPage& page) {
  const auto size = page.Size();
  Require(size.Width > 0 && size.Height > 0 &&
          std::isfinite(size.Width) && std::isfinite(size.Height));
  return size;
}

// Only the worker may block on WinRT. Resume on the runner's STA for Flutter.
winrt::fire_and_forget ReadPdf(std::string path, int index, int edge, bool verify,
                               bool size_only, bool preview,
                               Reply reply, std::weak_ptr<void> lifetime) {
  winrt::apartment_context runner;
  std::optional<Value> value;
  const char* error = "invalid";
  try {
    co_await winrt::resume_background();
    std::replace(path.begin(), path.end(), '/', '\\');
    const auto file =
        StorageFile::GetFileFromPathAsync(winrt::to_hstring(path)).get();
    const auto stream = file.OpenReadAsync().get();
    const auto pdf = PdfDocument::LoadFromStreamAsync(stream).get();
    const auto count = pdf.PageCount();
    Require(count > 0 && count <= 100000);
    if (index < 0) {
      for (uint32_t i = 0; i < (verify ? count : 1u); ++i) {
        auto page = pdf.GetPage(i);
        PageSize(page);
        page.Close();
      }
      value.emplace(static_cast<int32_t>(count));
    } else {
      Require(static_cast<uint32_t>(index) < count);
      auto page = pdf.GetPage(static_cast<uint32_t>(index));
      const auto size = PageSize(page);
      const double scale =
          static_cast<double>(edge) / std::max(size.Width, size.Height);
      const auto pixels = [scale](float points) {
        return static_cast<uint32_t>(std::max(1L, std::lround(points * scale)));
      };
      if (size_only) {
        page.Close();
        value.emplace(flutter::EncodableList{
            Value(static_cast<int32_t>(pixels(size.Width))),
            Value(static_cast<int32_t>(pixels(size.Height)))});
      } else {
        PdfPageRenderOptions options;
        options.DestinationWidth(pixels(size.Width));
        options.DestinationHeight(pixels(size.Height));
        options.BitmapEncoderId(preview ? BitmapEncoder::JpegEncoderId()
                                        : BitmapEncoder::PngEncoderId());
        options.IsIgnoringHighContrast(true);
        InMemoryRandomAccessStream output;
        page.RenderToStreamAsync(output, options).get();
        page.Close();
        Require(output.Size() > 0 && output.Size() <= 32 * 1024 * 1024);
        const auto length = static_cast<uint32_t>(output.Size());
        DataReader reader(output.GetInputStreamAt(0));
        Require(reader.LoadAsync(length).get() == length);
        std::vector<uint8_t> bytes(length);
        reader.ReadBytes(bytes);
        value.emplace(std::move(bytes));
      }
    }
  } catch (const winrt::hresult_error& failure) {
    if (failure.code() == HRESULT_FROM_WIN32(ERROR_WRONG_PASSWORD)) error = "locked";
  } catch (...) {
    // Map native errors to a path-free message on the Dart side.
  }
  try {
    co_await runner;
    if (!lifetime.expired()) {
      if (value) {
        reply->Success(*value);
      } else {
        reply->Error(error);
      }
    }
  } catch (...) {
    // The window may already have shut down.
  }
}
}  // namespace

void HandleComicPdf(const flutter::MethodCall<Value>& call, Reply result,
                    std::weak_ptr<void> lifetime) {
  try {
    Require(call.arguments() != nullptr);
    const auto& args = std::get<flutter::EncodableMap>(*call.arguments());
    const auto path = std::get<std::string>(args.at(Value("path")));
    if (call.method_name() == "pageCount") {
      const auto verify = std::get<bool>(args.at(Value("verify")));
      ReadPdf(path, -1, 0, verify, false, false, std::move(result), lifetime);
    } else if (call.method_name() == "render" || call.method_name() == "pageSize") {
      const auto index = std::get<int32_t>(args.at(Value("index")));
      const auto edge = std::get<int32_t>(args.at(Value("maxEdge")));
      Require(index >= 0 && edge > 0 && edge <= 2560);
      const auto preview = args.find(Value("preview"));
      ReadPdf(path, index, edge, false, call.method_name() == "pageSize",
              preview != args.end() && std::get<bool>(preview->second),
              std::move(result), lifetime);
    } else {
      result->NotImplemented();
    }
  } catch (...) {
    if (result) result->Error("invalid");
  }
}
