// Generated from src/cinerok_effects.h by ffigen. Do not edit by hand.
// Regenerate with: dart run ffigen --config ffigen.yaml
// ignore_for_file: type=lint, unused_import
import 'dart:ffi' as ffi;

@ffi.Native<
  ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.UintPtr, ffi.Float)
>()
external int cinerok_apply_warm_tint(
  ffi.Pointer<ffi.Uint8> rgba,
  int pixelCount,
  double amount,
);
