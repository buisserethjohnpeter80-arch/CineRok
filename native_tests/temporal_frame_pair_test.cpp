#include <cassert>
#include <cmath>
#include <cstdint>

#include "../android/app/src/main/cpp/temporal_frame_pair.h"

namespace {
cinerok::TemporalFrameRef frame(uint32_t texture_id,
                                int64_t source_timestamp_us,
                                int64_t timeline_timestamp_us,
                                uint64_t source_id = 1,
                                uint64_t clip_id = 7,
                                uint64_t stream_generation = 3,
                                int width = 1920,
                                int height = 1080) {
  return {texture_id, source_id, clip_id, stream_generation,
          source_timestamp_us, timeline_timestamp_us, width, height};
}

void testPairsActualTimestampsAndVfr() {
  cinerok::TemporalFramePairer pairer(200000);
  assert(pairer.push(frame(11, 1000, 2000)).status ==
         cinerok::TemporalFrameStatus::AwaitingNeighbor);

  const auto first_pair = pairer.push(frame(12, 34333, 18666));
  assert(first_pair.ready());
  assert(first_pair.pair.previous.texture_id == 11);
  assert(first_pair.pair.current.texture_id == 12);
  assert(std::abs(first_pair.pair.source_delta_seconds - 0.033333) < 1e-6);
  assert(std::abs(first_pair.pair.timeline_delta_seconds - 0.016666) < 1e-6);

  // A variable frame interval is preserved as measured; the pairer does not
  // substitute a nominal 24/30/60 FPS interval.
  const auto vfr_pair = pairer.push(frame(13, 84333, 43666));
  assert(vfr_pair.ready());
  assert(std::abs(vfr_pair.pair.source_delta_seconds - 0.05) < 1e-9);
  assert(std::abs(vfr_pair.pair.timeline_delta_seconds - 0.025) < 1e-9);
}

void testDuplicateAndReverseTimestampsDoNotReuseOldMotion() {
  cinerok::TemporalFramePairer pairer(200000);
  pairer.push(frame(1, 10000, 10000));
  assert(pairer.push(frame(2, 10000, 20000)).status ==
         cinerok::TemporalFrameStatus::DuplicateTimestamp);
  assert(pairer.push(frame(3, 20000, 30000)).ready());

  assert(pairer.push(frame(4, 15000, 40000)).status ==
         cinerok::TemporalFrameStatus::NonMonotonicTimestamp);
  assert(pairer.push(frame(5, 25000, 50000)).ready());

  assert(pairer.push(frame(6, 35000, 45000)).status ==
         cinerok::TemporalFrameStatus::NonMonotonicTimestamp);
  assert(pairer.push(frame(7, 45000, 55000)).ready());
}

void testIdentityAndResolutionBoundariesResetPairing() {
  cinerok::TemporalFramePairer pairer(200000);
  pairer.push(frame(1, 10000, 10000));

  assert(pairer.push(frame(2, 20000, 20000, 2)).status ==
         cinerok::TemporalFrameStatus::SourceChanged);
  assert(pairer.push(frame(3, 30000, 30000, 2)).ready());

  assert(pairer.push(frame(4, 40000, 40000, 2, 8)).status ==
         cinerok::TemporalFrameStatus::ClipChanged);
  assert(pairer.push(frame(5, 50000, 50000, 2, 8)).ready());

  assert(pairer.push(frame(6, 60000, 60000, 2, 8, 4)).status ==
         cinerok::TemporalFrameStatus::StreamChanged);
  assert(pairer.push(frame(7, 70000, 70000, 2, 8, 4)).ready());

  assert(pairer.push(frame(8, 80000, 80000, 2, 8, 4, 1280, 720)).status ==
         cinerok::TemporalFrameStatus::ResolutionChanged);
  assert(pairer.push(frame(9, 90000, 90000, 2, 8, 4, 1280, 720)).ready());
}

void testInvalidFramesGapsAliasesAndReset() {
  cinerok::TemporalFramePairer pairer(100000);
  pairer.push(frame(1, 10000, 10000));

  assert(pairer.push(frame(0, 20000, 20000)).status ==
         cinerok::TemporalFrameStatus::InvalidTexture);
  assert(!pairer.hasPrevious());
  assert(pairer.push(frame(2, 20000, 20000, 1, 7, 3, 1, 1080)).status ==
         cinerok::TemporalFrameStatus::InvalidDimensions);
  assert(pairer.push(frame(3, -1, 30000)).status ==
         cinerok::TemporalFrameStatus::InvalidTimestamp);

  pairer.push(frame(4, 40000, 40000));
  assert(pairer.push(frame(4, 50000, 50000)).status ==
         cinerok::TemporalFrameStatus::AliasedTextures);
  assert(pairer.push(frame(5, 60000, 60000)).status ==
         cinerok::TemporalFrameStatus::AwaitingNeighbor);
  assert(pairer.push(frame(6, 70000, 70000)).ready());

  assert(pairer.push(frame(7, 310000, 110000)).status ==
         cinerok::TemporalFrameStatus::ExcessiveFrameGap);
  assert(pairer.push(frame(8, 360000, 160000)).ready());

  pairer.reset();
  assert(!pairer.hasPrevious());
  assert(pairer.push(frame(9, 400000, 200000)).status ==
         cinerok::TemporalFrameStatus::AwaitingNeighbor);
}
}  // namespace

int main() {
  testPairsActualTimestampsAndVfr();
  testDuplicateAndReverseTimestampsDoNotReuseOldMotion();
  testIdentityAndResolutionBoundariesResetPairing();
  testInvalidFramesGapsAliasesAndReset();
  return 0;
}
