import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'cinerok_effects_bindings_generated.dart' as bindings;

/// Applies CineRok's native warm color grade to an RGBA buffer in place.
///
/// [amount] must be between 0 and 1. Run this function from a worker isolate
/// when processing full video frames so the editor stays responsive.
void applyWarmTint(Uint8List rgba, {required double amount}) {
  if (rgba.length % 4 != 0) {
    throw ArgumentError.value(
      rgba.length,
      'rgba.length',
      'The buffer must contain complete RGBA pixels.',
    );
  }
  if (amount < 0 || amount > 1) {
    throw RangeError.range(amount, 0, 1, 'amount');
  }

  final nativeBuffer = calloc<ffi.Uint8>(rgba.length);
  try {
    nativeBuffer.asTypedList(rgba.length).setAll(0, rgba);
    final result = bindings.cinerok_apply_warm_tint(
      nativeBuffer,
      rgba.length ~/ 4,
      amount,
    );
    if (result != 0) {
      throw StateError('CineRok native color effect failed ($result).');
    }
    rgba.setAll(0, nativeBuffer.asTypedList(rgba.length));
  } finally {
    calloc.free(nativeBuffer);
  }
}
