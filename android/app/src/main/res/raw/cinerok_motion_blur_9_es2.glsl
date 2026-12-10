#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
uniform sampler2D uTexSampler;
uniform vec4 uSharpA;
uniform vec2 uSharpB;
uniform float uMix;
uniform float uEdgeMode;
uniform vec4 uSampleA0;
uniform vec4 uSampleB0;
uniform vec4 uSampleA1;
uniform vec4 uSampleB1;
uniform vec4 uSampleA2;
uniform vec4 uSampleB2;
uniform vec4 uSampleA3;
uniform vec4 uSampleB3;
uniform vec4 uSampleA4;
uniform vec4 uSampleB4;
uniform vec4 uSampleA5;
uniform vec4 uSampleB5;
uniform vec4 uSampleA6;
uniform vec4 uSampleB6;
uniform vec4 uSampleA7;
uniform vec4 uSampleB7;
uniform vec4 uSampleA8;
uniform vec4 uSampleB8;
varying vec2 vTexSamplingCoord;
float mirrorCoordinate(float value) {
  float folded = mod(value, 2.0);
  return 1.0 - abs(folded - 1.0);
}
vec2 applyEdgeMode(vec2 uv) {
  if (uEdgeMode > 1.5) return uv;
  if (uEdgeMode > 0.5) return vec2(mirrorCoordinate(uv.x), mirrorCoordinate(uv.y));
  return clamp(uv, vec2(0.0), vec2(1.0));
}
vec4 sampleSource(vec2 uv) {
  if (uEdgeMode > 1.5 && (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)) return vec4(0.0);
  return texture2D(uTexSampler, applyEdgeMode(uv));
}
void main() {
  vec2 p = vTexSamplingCoord;
  vec3 p3 = vec3(p, 1.0);
  vec2 sharpUv = vec2(dot(uSharpA.xyz, p3), dot(vec3(uSharpA.w, uSharpB.x, uSharpB.y), p3));
  vec4 sharp = sampleSource(sharpUv);
  if (uMix <= 0.0001) { gl_FragColor = sharp; return; }
  vec4 accumulated = vec4(0.0);
  float totalWeight = 0.0;
  if (uSampleB0.z > 0.0) {
    vec2 uv0 = vec2(dot(uSampleA0.xyz, p3), dot(vec3(uSampleA0.w, uSampleB0.xy), p3));
    vec4 sample0 = sampleSource(uv0);
    accumulated += sample0 * uSampleB0.z;
    totalWeight += uSampleB0.z;
  }
  if (uSampleB1.z > 0.0) {
    vec2 uv1 = vec2(dot(uSampleA1.xyz, p3), dot(vec3(uSampleA1.w, uSampleB1.xy), p3));
    vec4 sample1 = sampleSource(uv1);
    accumulated += sample1 * uSampleB1.z;
    totalWeight += uSampleB1.z;
  }
  if (uSampleB2.z > 0.0) {
    vec2 uv2 = vec2(dot(uSampleA2.xyz, p3), dot(vec3(uSampleA2.w, uSampleB2.xy), p3));
    vec4 sample2 = sampleSource(uv2);
    accumulated += sample2 * uSampleB2.z;
    totalWeight += uSampleB2.z;
  }
  if (uSampleB3.z > 0.0) {
    vec2 uv3 = vec2(dot(uSampleA3.xyz, p3), dot(vec3(uSampleA3.w, uSampleB3.xy), p3));
    vec4 sample3 = sampleSource(uv3);
    accumulated += sample3 * uSampleB3.z;
    totalWeight += uSampleB3.z;
  }
  if (uSampleB4.z > 0.0) {
    vec2 uv4 = vec2(dot(uSampleA4.xyz, p3), dot(vec3(uSampleA4.w, uSampleB4.xy), p3));
    vec4 sample4 = sampleSource(uv4);
    accumulated += sample4 * uSampleB4.z;
    totalWeight += uSampleB4.z;
  }
  if (uSampleB5.z > 0.0) {
    vec2 uv5 = vec2(dot(uSampleA5.xyz, p3), dot(vec3(uSampleA5.w, uSampleB5.xy), p3));
    vec4 sample5 = sampleSource(uv5);
    accumulated += sample5 * uSampleB5.z;
    totalWeight += uSampleB5.z;
  }
  if (uSampleB6.z > 0.0) {
    vec2 uv6 = vec2(dot(uSampleA6.xyz, p3), dot(vec3(uSampleA6.w, uSampleB6.xy), p3));
    vec4 sample6 = sampleSource(uv6);
    accumulated += sample6 * uSampleB6.z;
    totalWeight += uSampleB6.z;
  }
  if (uSampleB7.z > 0.0) {
    vec2 uv7 = vec2(dot(uSampleA7.xyz, p3), dot(vec3(uSampleA7.w, uSampleB7.xy), p3));
    vec4 sample7 = sampleSource(uv7);
    accumulated += sample7 * uSampleB7.z;
    totalWeight += uSampleB7.z;
  }
  if (uSampleB8.z > 0.0) {
    vec2 uv8 = vec2(dot(uSampleA8.xyz, p3), dot(vec3(uSampleA8.w, uSampleB8.xy), p3));
    vec4 sample8 = sampleSource(uv8);
    accumulated += sample8 * uSampleB8.z;
    totalWeight += uSampleB8.z;
  }
  if (totalWeight <= 0.00001) { gl_FragColor = sharp; return; }
  vec4 blurred = accumulated / totalWeight;
  gl_FragColor = mix(sharp, blurred, clamp(uMix, 0.0, 1.0));
}
