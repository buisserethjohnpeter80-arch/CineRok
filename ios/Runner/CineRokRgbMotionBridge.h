#ifndef CINEROK_RGB_MOTION_BRIDGE_H
#define CINEROK_RGB_MOTION_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CineRokRgbMotion {
  float x;
  float y;
  float radial;
} CineRokRgbMotion;

typedef struct CineRokGlitchAnimationState {
  float envelope;
  float directionX;
  float directionY;
  float eventSeed;
  float eventIndex;
  float eventStrength;
  float secondaryEnvelope;
  float proceduralEnvelope0;
  float proceduralEnvelope1;
  float proceduralEnvelope2;
  float proceduralSeed0;
  float proceduralSeed1;
  float proceduralSeed2;
} CineRokGlitchAnimationState;

void cinerokEvaluateRgbMotion(
    int mode,
    double timeSeconds,
    float intensity,
    float speed,
    float directionDegrees,
    int seed,
    int algorithmVersion,
    float randomness,
    float burstProbability,
    float burstFrequency,
    float attackSeconds,
    float holdSeconds,
    float recoverySeconds,
    float shakeHorizontal,
    float shakeVertical,
    float pulseMinimum,
    float pulseFrequency,
    float phaseDegrees,
    float orbitDirection,
    int presetVersion,
    CineRokRgbMotion* output);

void cinerokEvaluateGlitchAnimation(
    double timeSeconds,
    float speed,
    int seed,
    int animationMode,
    float frequencyHz,
    float probability,
    float attackSeconds,
    float holdSeconds,
    float recoverySeconds,
    float randomness,
    int algorithmVersion,
    CineRokGlitchAnimationState* output);

#ifdef __cplusplus
}
#endif

#endif
