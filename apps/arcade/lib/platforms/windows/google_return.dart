import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

void activateWindowsOAuthWindow(void Function(String) trace) {
  try {
    final user32 = DynamicLibrary.open('user32.dll');
    final findWindow = user32
        .lookupFunction<
          IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
          int Function(Pointer<Utf16>, Pointer<Utf16>)
        >('FindWindowW');
    final windowProcess = user32
        .lookupFunction<
          Uint32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetWindowThreadProcessId');
    final window = using((arena) {
      final handle = findWindow(
        'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(allocator: arena),
        'ARCAde'.toNativeUtf16(allocator: arena),
      );
      if (handle == 0) return 0;
      final owner = arena<Uint32>();
      return windowProcess(handle, owner) != 0 && owner.value == pid
          ? handle
          : 0;
    });
    if (window == 0) {
      trace(
        'Google OAuth Windows: no se encontró la ventana de esta instancia.',
      );
      return;
    }

    final restore = user32
        .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
          'ShowWindowAsync',
        );
    final isMinimized = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
    final activate = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'SetForegroundWindow',
        );
    const restoreWindow = 9; // SW_RESTORE
    if (isMinimized(window) != 0) restore(window, restoreWindow);
    if (activate(window) != 0) {
      trace('Google OAuth Windows: ventana activada.');
    } else {
      trace(
        'Google OAuth Windows: el sistema mantuvo el foco en otra ventana.',
      );
    }
  } on ArgumentError {
    trace('Google OAuth Windows: no se pudo acceder a la API de ventanas.');
  }
}
