#include "share_channel.h"

#include <flutter/standard_method_codec.h>
// Antes dos cabeçalhos do C++/WinRT: suporte a interfaces COM clássicas
// (IDataTransferManagerInterop).
#include <unknwn.h>
#include <shobjidl_core.h>
#include <winrt/Windows.ApplicationModel.DataTransfer.h>
#include <winrt/Windows.Foundation.h>

#include <string>

namespace dt = winrt::Windows::ApplicationModel::DataTransfer;

namespace {

std::wstring Utf16FromUtf8(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                         static_cast<int>(text.size()),
                                         nullptr, 0);
  std::wstring out(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(),
                        static_cast<int>(text.size()), out.data(), size);
  return out;
}

}  // namespace

struct ShareChannel::Impl {
  HWND window;
  dt::DataTransferManager manager{nullptr};
  winrt::event_token token{};
  std::wstring text;

  // Devolve se a central abriu.
  bool Share(const std::wstring& value) {
    try {
      auto interop = winrt::get_activation_factory<dt::DataTransferManager,
                                                   IDataTransferManagerInterop>();
      if (!manager) {
        winrt::check_hresult(interop->GetForWindow(
            window, winrt::guid_of<dt::DataTransferManager>(),
            winrt::put_abi(manager)));
        // Um só handler: o texto da vez fica em |text|.
        token = manager.DataRequested(
            [this](dt::DataTransferManager const&,
                   dt::DataRequestedEventArgs const& args) {
              auto data = args.Request().Data();
              data.Properties().Title(L"Bergastream");
              data.SetText(text);
              try {
                data.SetWebLink(winrt::Windows::Foundation::Uri(text));
              } catch (...) {
                // Não é um link: vai só como texto.
              }
            });
      }
      text = value;
      winrt::check_hresult(interop->ShowShareUIForWindow(window));
      return true;
    } catch (...) {
      return false;
    }
  }

  ~Impl() {
    if (manager) manager.DataRequested(token);
  }
};

ShareChannel::ShareChannel(flutter::BinaryMessenger* messenger, HWND window)
    : impl_(std::make_unique<Impl>()) {
  impl_->window = window;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "bergastream/share",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [impl = impl_.get()](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() != "share") {
          result->NotImplemented();
          return;
        }
        const auto* text = std::get_if<std::string>(call.arguments());
        if (text == nullptr) {
          result->Error("bad_args", "texto ausente");
          return;
        }
        result->Success(flutter::EncodableValue(impl->Share(Utf16FromUtf8(*text))));
      });
}

ShareChannel::~ShareChannel() = default;
