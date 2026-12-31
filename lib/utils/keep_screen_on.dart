import 'dart:ffi';
import 'dart:io';

/// Keep the PC and its screen awake while something long needs the app open
/// (the chat backup's upload), and let it sleep again with `false`. Never
/// throws: without it the work still runs.
// DELTA(desktop): the client asks the phone over a method channel; Windows has
// SetThreadExecutionState, no native code of ours needed.
Future<void> keepScreenOn(bool on) async {
  if (!Platform.isWindows) return;
  const continuous = 0x80000000, system = 0x1, display = 0x2;
  try {
    DynamicLibrary.open('kernel32.dll')
        .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
            'SetThreadExecutionState')(on ? continuous | system | display : continuous);
  } catch (_) {}
}
