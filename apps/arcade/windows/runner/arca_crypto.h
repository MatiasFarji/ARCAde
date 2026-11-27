#ifndef RUNNER_ARCA_CRYPTO_H_
#define RUNNER_ARCA_CRYPTO_H_

#include <windows.h>
#include <flutter/binary_messenger.h>

#include <memory>

class ArcaCryptoChannel {
 public:
  static constexpr UINT kCompletionMessage = WM_APP + 12;

  ArcaCryptoChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~ArcaCryptoChannel();
  void Drain();

 private:
  struct State;
  std::unique_ptr<State> state_;
};

#endif  // RUNNER_ARCA_CRYPTO_H_
