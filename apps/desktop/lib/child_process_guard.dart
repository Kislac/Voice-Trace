import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _CreateJobNative = IntPtr Function(Pointer<Void>, Pointer<Utf16>);
typedef _CreateJob = int Function(Pointer<Void>, Pointer<Utf16>);
typedef _SetJobNative =
    Int32 Function(IntPtr, Int32, Pointer<Uint8>, Uint32);
typedef _SetJob = int Function(int, int, Pointer<Uint8>, int);
typedef _OpenProcessNative = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcess = int Function(int, int, int);
typedef _AssignNative = Int32 Function(IntPtr, IntPtr);
typedef _Assign = int Function(int, int);
typedef _CloseNative = Int32 Function(IntPtr);
typedef _Close = int Function(int);

/// Ties long-running helper processes to the lifetime of this application, so
/// they cannot survive it (even after a crash) and keep holding memory.
class ChildProcessGuard {
  ChildProcessGuard._();

  static int? _job;

  static bool bind(int pid) {
    if (!Platform.isWindows) return false;
    final kernel = DynamicLibrary.open('kernel32.dll');
    final job = _job ??= _createJob(kernel);
    if (job == 0) return false;
    final process = kernel.lookupFunction<_OpenProcessNative, _OpenProcess>(
      'OpenProcess',
    )(0x0101, 0, pid); // PROCESS_TERMINATE | PROCESS_SET_QUOTA
    if (process == 0) return false;
    try {
      return kernel.lookupFunction<_AssignNative, _Assign>(
            'AssignProcessToJobObject',
          )(job, process) !=
          0;
    } finally {
      kernel.lookupFunction<_CloseNative, _Close>('CloseHandle')(process);
    }
  }

  static int _createJob(DynamicLibrary kernel) {
    final job = kernel.lookupFunction<_CreateJobNative, _CreateJob>(
      'CreateJobObjectW',
    )(nullptr, nullptr);
    if (job == 0) return 0;
    // JOBOBJECT_EXTENDED_LIMIT_INFORMATION on x64; LimitFlags is at offset 16.
    const size = 144;
    final information = calloc<Uint8>(size);
    try {
      (information + 16).cast<Uint32>().value = 0x2000; // KILL_ON_JOB_CLOSE
      final configured = kernel.lookupFunction<_SetJobNative, _SetJob>(
        'SetInformationJobObject',
      )(job, 9, information, size);
      return configured == 0 ? 0 : job;
    } finally {
      calloc.free(information);
    }
  }
}
