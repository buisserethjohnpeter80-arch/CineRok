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
uniform vec4 uSampleA9;
uniform vec4 uSampleB9;
uniform vec4 uSampleA10;
uniform vec4 uSampleB10;
uniform vec4 uSampleA11;
uniform vec4 uSampleB11;
uniform vec4 uSampleA12;
uniform vec4 uSampleB12;
uniform vec4 uSampleA13;
uniform vec4 uSampleB13;
uniform vec4 uSampleA14;
uniform vec4 uSampleB14;
uniform vec4 uSampleA15;
uniform vec4 uSampleB15;
uniform vec4 uSampleA16;
uniform vec4 uSampleB16;
uniform vec4 uSampleA17;
uniform vec4 uSampleB17;
uniform vec4 uSampleA18;
uniform vec4 uSampleB18;
uniform vec4 uSampleA19;
uniform vec4 uSampleB19;
uniform vec4 uSampleA20;
uniform vec4 uSampleB20;
uniform vec4 uSampleA21;
uniform vec4 uSampleB21;
uniform vec4 uSampleA22;
uniform vec4 uSampleB22;
uniform vec4 uSampleA23;
uniform vec4 uSampleB23;
uniform vec4 uSampleA24;
uniform vec4 uSampleB24;
uniform vec4 uSampleA25;
uniform vec4 uSampleB25;
uniform vec4 uSampleA26;
uniform vec4 uSampleB26;
uniform vec4 uSampleA27;
uniform vec4 uSampleB27;
uniform vec4 uSampleA28;
uniform vec4 uSampleB28;
uniform vec4 uSampleA29;
uniform vec4 uSampleB29;
uniform vec4 uSampleA30;
uniform vec4 uSampleB30;
uniform vec4 uSampleA31;
uniform vec4 uSampleB31;
uniform vec4 uSampleA32;
uniform vec4 uSampleB32;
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
  if (uSampleB9.z > 0.0) {
    vec2 uv9 = vec2(dot(uSampleA9.xyz, p3), dot(vec3(uSampleA9.w, uSampleB9.xy), p3));
    vec4 sample9 = sampleSource(uv9);
    accumulated += sample9 * uSampleB9.z;
    totalWeight += uSampleB9.z;
  }
  if (uSampleB10.z > 0.0) {
    vec2 uv10 = vec2(dot(uSampleA10.xyz, p3), dot(vec3(uSampleA10.w, uSampleB10.xy), p3));
    vec4 sample10 = sampleSource(uv10);
    accumulated += sample10 * uSampleB10.z;
    totalWeight += uSampleB10.z;
  }
  if (uSampleB11.z > 0.0) {
    vec2 uv11 = vec2(dot(uSampleA11.xyz, p3), dot(vec3(uSampleA11.w, uSampleB11.xy), p3));
    vec4 sample11 = sampleSource(uv11);
    accumulated += sample11 * uSampleB11.z;
    totalWeight += uSampleB11.z;
  }
  if (uSampleB12.z > 0.0) {
    vec2 uv12 = vec2(dot(uSampleA12.xyz, p3), dot(vec3(uSampleA12.w, uSampleB12.xy), p3));
    vec4 sample12 = sampleSource(uv12);
    accumulated += sample12 * uSampleB12.z;
    totalWeight += uSampleB12.z;
  }
  if (uSampleB13.z > 0.0) {
    vec2 uv13 = vec2(dot(uSampleA13.xyz, p3), dot(vec3(uSampleA13.w, uSampleB13.xy), p3));
    vec4 sample13 = sampleSource(uv13);
    accumulated += sample13 * uSampleB13.z;
    totalWeight += uSampleB13.z;
  }
  if (uSampleB14.z > 0.0) {
    vec2 uv14 = vec2(dot(uSampleA14.xyz, p3), dot(vec3(uSampleA14.w, uSampleB14.xy), p3));
    vec4 sample14 = sampleSource(uv14);
    accumulated += sample14 * uSampleB14.z;
    totalWeight += uSampleB14.z;
  }
  if (uSampleB15.z > 0.0) {
    vec2 uv15 = vec2(dot(uSampleA15.xyz, p3), dot(vec3(uSampleA15.w, uSampleB15.xy), p3));
    vec4 sample15 = sampleSource(uv15);
    accumulated += sample15 * uSampleB15.z;
    totalWeight += uSampleB15.z;
  }
  if (uSampleB16.z > 0.0) {
    vec2 uv16 = vec2(dot(uSampleA16.xyz, p3), dot(vec3(uSampleA16.w, uSampleB16.xy), p3));
    vec4 sample16 = sampleSource(uv16);
    accumulated += sample16 * uSampleB16.z;
    totalWeight += uSampleB16.z;
  }
  if (uSampleB17.z > 0.0) {
    vec2 uv17 = vec2(dot(uSampleA17.xyz, p3), dot(vec3(uSampleA17.w, uSampleB17.xy), p3));
    vec4 sample17 = sampleSource(uv17);
    accumulated += sample17 * uSampleB17.z;
    totalWeight += uSampleB17.z;
  }
  if (uSampleB18.z > 0.0) {
    vec2 uv18 = vec2(dot(uSampleA18.xyz, p3), dot(vec3(uSampleA18.w, uSampleB18.xy), p3));
    vec4 sample18 = sampleSource(uv18);
    accumulated += sample18 * uSampleB18.z;
    totalWeight += uSampleB18.z;
  }
  if (uSampleB19.z > 0.0) {
    vec2 uv19 = vec2(dot(uSampleA19.xyz, p3), dot(vec3(uSampleA19.w, uSampleB19.xy), p3));
    vec4 sample19 = sampleSource(uv19);
    accumulated += sample19 * uSampleB19.z;
    totalWeight += uSampleB19.z;
  }
  if (uSampleB20.z > 0.0) {
    vec2 uv20 = vec2(dot(uSampleA20.xyz, p3), dot(vec3(uSampleA20.w, uSampleB20.xy), p3));
    vec4 sample20 = sampleSource(uv20);
    accumulated += sample20 * uSampleB20.z;
    totalWeight += uSampleB20.z;
  }
  if (uSampleB21.z > 0.0) {
    vec2 uv21 = vec2(dot(uSampleA21.xyz, p3), dot(vec3(uSampleA21.w, uSampleB21.xy), p3));
    vec4 sample21 = sampleSource(uv21);
    accumulated += sample21 * uSampleB21.z;
    totalWeight += uSampleB21.z;
  }
  if (uSampleB22.z > 0.0) {
    vec2 uv22 = vec2(dot(uSampleA22.xyz, p3), dot(vec3(uSampleA22.w, uSampleB22.xy), p3));
    vec4 sample22 = sampleSource(uv22);
    accumulated += sample22 * uSampleB22.z;
    totalWeight += uSampleB22.z;
  }
  if (uSampleB23.z > 0.0) {
    vec2 uv23 = vec2(dot(uSampleA23.xyz, p3), dot(vec3(uSampleA23.w, uSampleB23.xy), p3));
    vec4 sample23 = sampleSource(uv23);
    accumulated += sample23 * uSampleB23.z;
    totalWeight += uSampleB23.z;
  }
  if (uSampleB24.z > 0.0) {
    vec2 uv24 = vec2(dot(uSampleA24.xyz, p3), dot(vec3(uSampleA24.w, uSampleB24.xy), p3));
    vec4 sample24 = sampleSource(uv24);
    accumulated += sample24 * uSampleB24.z;
    totalWeight += uSampleB24.z;
  }
  if (uSampleB25.z > 0.0) {
    vec2 uv25 = vec2(dot(uSampleA25.xyz, p3), dot(vec3(uSampleA25.w, uSampleB25.xy), p3));
    vec4 sample25 = sampleSource(uv25);
    accumulated += sample25 * uSampleB25.z;
    totalWeight += uSampleB25.z;
  }
  if (uSampleB26.z > 0.0) {
    vec2 uv26 = vec2(dot(uSampleA26.xyz, p3), dot(vec3(uSampleA26.w, uSampleB26.xy), p3));
    vec4 sample26 = sampleSource(uv26);
    accumulated += sample26 * uSampleB26.z;
    totalWeight += uSampleB26.z;
  }
  if (uSampleB27.z > 0.0) {
    vec2 uv27 = vec2(dot(uSampleA27.xyz, p3), dot(vec3(uSampleA27.w, uSampleB27.xy), p3));
    vec4 sample27 = sampleSource(uv27);
    accumulated += sample27 * uSampleB27.z;
    totalWeight += uSampleB27.z;
  }
  if (uSampleB28.z > 0.0) {
    vec2 uv28 = vec2(dot(uSampleA28.xyz, p3), dot(vec3(uSampleA28.w, uSampleB28.xy), p3));
    vec4 sample28 = sampleSource(uv28);
    accumulated += sample28 * uSampleB28.z;
    totalWeight += uSampleB28.z;
  }
  if (uSampleB29.z > 0.0) {
    vec2 uv29 = vec2(dot(uSampleA29.xyz, p3), dot(vec3(uSampleA29.w, uSampleB29.xy), p3));
    vec4 sample29 = sampleSource(uv29);
    accumulated += sample29 * uSampleB29.z;
    totalWeight += uSampleB29.z;
  }
  if (uSampleB30.z > 0.0) {
    vec2 uv30 = vec2(dot(uSampleA30.xyz, p3), dot(vec3(uSampleA30.w, uSampleB30.xy), p3));
    vec4 sample30 = sampleSource(uv30);
    accumulated += sample30 * uSampleB30.z;
    totalWeight += uSampleB30.z;
  }
  if (uSampleB31.z > 0.0) {
    vec2 uv31 = vec2(dot(uSampleA31.xyz, p3), dot(vec3(uSampleA31.w, uSampleB31.xy), p3));
    vec4 sample31 = sampleSource(uv31);
    accumulated += sample31 * uSampleB31.z;
    totalWeight += uSampleB31.z;
  }
  if (uSampleB32.z > 0.0) {
    vec2 uv32 = vec2(dot(uSampleA32.xyz, p3), dot(vec3(uSampleA32.w, uSampleB32.xy), p3));
    vec4 sample32 = sampleSource(uv32);
    accumulated += sample32 * uSampleB32.z;
    totalWeight += uSampleB32.z;
  }
  if (totalWeight <= 0.00001) { gl_FragColor = sharp; return; }
  vec4 blurred = accumulated / totalWeight;
  gl_FragColor = mix(sharp, blurred, clamp(uMix, 0.0, 1.0));
}
