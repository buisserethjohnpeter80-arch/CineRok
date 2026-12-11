#ifndef CINEROK_TEMPORAL_FRAME_PAIR_H_
#define CINEROK_TEMPORAL_FRAME_PAIR_H_

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <optional>

namespace cinerok {

// Metadata for a decoded frame while it is held by the GL frame provider.
// The provider that owns texture_id must keep the texture alive until every
// consumer of the returned pair has finished its GPU work.
struct TemporalFrameRef {
  uint32_t texture_id = 0;
  uint64_t source_id = 0;
  uint64_t clip_id = 0;
  uint64_t stream_generation = 0;
  int64_t source_timestamp_us = -1;
  int64_t timeline_timestamp_us = -1;
  int width = 0;
  int height = 0;
};

enum class TemporalFrameStatus : int {
  Ready = 0,
  AwaitingNeighbor = 1,
  InvalidTexture = 2,
  InvalidDimensions = 3,
  InvalidTimestamp = 4,
  SourceChanged = 5,
  ClipChanged = 6,
  StreamChanged = 7,
  ResolutionChanged = 8,
  AliasedTextures = 9,
  DuplicateTimestamp = 10,
  NonMonotonicTimestamp = 11,
  ExcessiveFrameGap = 12,
};

struct TemporalFramePair {
  TemporalFrameRef previous{};
  TemporalFrameRef current{};
  double source_delta_seconds = 0.0;
  double timeline_delta_seconds = 0.0;
};

struct TemporalFrameResult {
  TemporalFrameStatus status = TemporalFrameStatus::AwaitingNeighbor;
  TemporalFramePair pair{};

  bool ready() const { return status == TemporalFrameStatus::Ready; }
};

// A bounded, deterministic pairer for actual decoded frames. It never
// synthesizes a neighboring timestamp or carries a frame across a source,
// clip, stream generation, or resolution change.
class TemporalFramePairer {
 public:
  explicit TemporalFramePairer(int64_t maximum_gap_us = 500000)
      : maximum_gap_us_(std::max<int64_t>(1, maximum_gap_us)) {}

  TemporalFrameResult push(const TemporalFrameRef& frame) {
    const TemporalFrameStatus input_status = validateInput(frame);
    if (input_status != TemporalFrameStatus::AwaitingNeighbor) {
      previous_.reset();
      return {input_status, {}};
    }

    if (!previous_.has_value()) {
      previous_ = frame;
      return {TemporalFrameStatus::AwaitingNeighbor, {}};
    }

    const TemporalFrameRef prior = *previous_;
    TemporalFrameStatus pair_status = identityStatus(prior, frame);
    const int64_t source_delta_us = frame.source_timestamp_us -
                                    prior.source_timestamp_us;
    const int64_t timeline_delta_us = frame.timeline_timestamp_us -
                                      prior.timeline_timestamp_us;

    if (pair_status == TemporalFrameStatus::Ready) {
      if (source_delta_us == 0 || timeline_delta_us == 0) {
        pair_status = TemporalFrameStatus::DuplicateTimestamp;
      } else if (source_delta_us < 0 || timeline_delta_us < 0) {
        pair_status = TemporalFrameStatus::NonMonotonicTimestamp;
      } else if (source_delta_us > maximum_gap_us_ ||
                 timeline_delta_us > maximum_gap_us_) {
        pair_status = TemporalFrameStatus::ExcessiveFrameGap;
      } else if (prior.texture_id == frame.texture_id) {
        pair_status = TemporalFrameStatus::AliasedTextures;
      }
    }

    if (pair_status == TemporalFrameStatus::AliasedTextures) {
      // A reused texture ID cannot represent both timestamps reliably; its
      // contents may be overwritten in place. Drop the candidate entirely.
      previous_.reset();
      return {pair_status, {}};
    }

    // The current decoded frame becomes the next candidate even when this
    // pair was rejected. The following valid frame can then restart without
    // reusing stale motion from before a seek, gap, or source boundary.
    previous_ = frame;
    if (pair_status != TemporalFrameStatus::Ready) {
      return {pair_status, {}};
    }

    TemporalFramePair pair;
    pair.previous = prior;
    pair.current = frame;
    pair.source_delta_seconds =
        static_cast<double>(source_delta_us) / 1.0e6;
    pair.timeline_delta_seconds =
        static_cast<double>(timeline_delta_us) / 1.0e6;
    if (!std::isfinite(pair.source_delta_seconds) ||
        !std::isfinite(pair.timeline_delta_seconds) ||
        pair.source_delta_seconds <= 0.0 ||
        pair.timeline_delta_seconds <= 0.0) {
      return {TemporalFrameStatus::InvalidTimestamp, {}};
    }
    return {TemporalFrameStatus::Ready, pair};
  }

  void reset() { previous_.reset(); }

  bool hasPrevious() const { return previous_.has_value(); }

 private:
  static TemporalFrameStatus validateInput(const TemporalFrameRef& frame) {
    if (frame.texture_id == 0) return TemporalFrameStatus::InvalidTexture;
    if (frame.width < 2 || frame.height < 2) {
      return TemporalFrameStatus::InvalidDimensions;
    }
    if (frame.source_timestamp_us < 0 || frame.timeline_timestamp_us < 0) {
      return TemporalFrameStatus::InvalidTimestamp;
    }
    return TemporalFrameStatus::AwaitingNeighbor;
  }

  static TemporalFrameStatus identityStatus(const TemporalFrameRef& prior,
                                            const TemporalFrameRef& current) {
    if (prior.source_id != current.source_id) {
      return TemporalFrameStatus::SourceChanged;
    }
    if (prior.clip_id != current.clip_id) {
      return TemporalFrameStatus::ClipChanged;
    }
    if (prior.stream_generation != current.stream_generation) {
      return TemporalFrameStatus::StreamChanged;
    }
    if (prior.width != current.width || prior.height != current.height) {
      return TemporalFrameStatus::ResolutionChanged;
    }
    return TemporalFrameStatus::Ready;
  }

  int64_t maximum_gap_us_;
  std::optional<TemporalFrameRef> previous_;
};

}  // namespace cinerok

#endif  // CINEROK_TEMPORAL_FRAME_PAIR_H_
