# cinerok_effects

Native C++17 effects for CineRok, exposed to Dart through `dart:ffi` and Flutter build hooks.

## Current effect

`applyWarmTint` changes the RGB channels of an RGBA `Uint8List` in place. Its `amount` value ranges from `0` to `1`. The alpha channel is preserved. The underlying C++ function is in `src/cinerok_effects.cpp` and is compiled for each supported target by `hook/build.dart`.

Video frame processing should run off the UI isolate. The current Dart helper copies the buffer into native memory, so a future video pipeline should minimize copies or add a native frame API as its memory model becomes clear.

## Regenerate FFI bindings

```sh
dart run ffigen --config ffigen.yaml
```
