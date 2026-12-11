#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uTexSampler;
uniform sampler2D uEchoSampler0;
uniform sampler2D uEchoSampler1;
uniform sampler2D uEchoSampler2;
uniform sampler2D uEchoSampler3;
uniform sampler2D uEchoSampler4;
uniform float uEchoValid0;
uniform float uEchoValid1;
uniform float uEchoValid2;
uniform float uEchoValid3;
uniform float uEchoValid4;
uniform float uEchoCount;
uniform float uStartingIntensity;
uniform float uDecay;
uniform float uBlendMode;
uniform float uMix;
varying vec2 vTexSamplingCoord;

void main() {
  vec2 p = vTexSamplingCoord;
  vec4 sharp = texture2D(uTexSampler, p);
  float count = clamp(uEchoCount, 0.0, 5.0);
  float intensity = clamp(uStartingIntensity, 0.0, 1.0);
  float decay = clamp(uDecay, 0.0, 1.0);
  float mixAmount = clamp(uMix, 0.0, 1.0);
  if (count < 0.5 || intensity <= 0.0001 || mixAmount <= 0.0001) {
    gl_FragColor = sharp;
    return;
  }

  vec3 blendSum = sharp.rgb;
  float blendWeight = 1.0;
  vec3 composite = sharp.rgb;

  if (count > 0.5 && uEchoValid0 > 0.5) {
    float weight = intensity;
    vec3 echo = texture2D(uEchoSampler0, p).rgb;
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode >= 1.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    }
  }
  if (count > 1.5 && uEchoValid1 > 0.5) {
    float weight = intensity * decay;
    vec3 echo = texture2D(uEchoSampler1, p).rgb;
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode >= 1.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    }
  }
  if (count > 2.5 && uEchoValid2 > 0.5) {
    float weight = intensity * decay * decay;
    vec3 echo = texture2D(uEchoSampler2, p).rgb;
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode >= 1.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    }
  }
  if (count > 3.5 && uEchoValid3 > 0.5) {
    float weight = intensity * decay * decay * decay;
    vec3 echo = texture2D(uEchoSampler3, p).rgb;
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode >= 1.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    }
  }
  if (count > 4.5 && uEchoValid4 > 0.5) {
    float weight = intensity * decay * decay * decay * decay;
    vec3 echo = texture2D(uEchoSampler4, p).rgb;
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode >= 1.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    }
  }

  vec3 effected = uBlendMode < 0.5
      ? blendSum / max(blendWeight, 0.0001)
      : composite;
  gl_FragColor = vec4(mix(sharp.rgb, effected, mixAmount), sharp.a);
}
