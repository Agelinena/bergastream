#ifndef RUNNER_SHARE_CHANNEL_H_
#define RUNNER_SHARE_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Canal "bergastream/share": abre a central de compartilhamento do Windows
// (DataTransferManager) com o texto recebido. Usado por
// lib/core/share/system_share_io.dart.
class ShareChannel {
 public:
  ShareChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~ShareChannel();

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_SHARE_CHANNEL_H_
