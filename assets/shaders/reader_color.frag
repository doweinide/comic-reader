#include <flutter/runtime_effect.glsl>

uniform vec2 uDestinationSize;
uniform vec2 uSourceOrigin;
uniform vec2 uSourceSize;
uniform float uBrightness;
uniform float uContrast;
uniform float uGammaExponent;
uniform float uSaturation;
uniform float uHueRadians;
uniform float uColorMode;
uniform sampler2D uPage;

out vec4 fragColor;

const vec3 luminanceWeights = vec3(0.2126, 0.7152, 0.0722);

vec3 rotateHue(vec3 rgb, float angle) {
  float y = dot(rgb, vec3(0.299, 0.587, 0.114));
  float i = dot(rgb, vec3(0.596, -0.275, -0.321));
  float q = dot(rgb, vec3(0.212, -0.523, 0.311));
  vec2 chroma = mat2(cos(angle), sin(angle), -sin(angle), cos(angle)) * vec2(i, q);
  return vec3(y) + vec3(
    dot(chroma, vec2(0.956, 0.621)),
    dot(chroma, vec2(-0.272, -0.647)),
    dot(chroma, vec2(-1.106, 1.703))
  );
}

vec3 fourTone(float gray) {
  vec3 ink = vec3(0.07, 0.11, 0.19);
  vec3 shadow = vec3(0.27, 0.34, 0.48);
  vec3 light = vec3(0.76, 0.66, 0.53);
  vec3 paper = vec3(1.0, 0.96, 0.86);
  if (gray < 1.0 / 3.0) return mix(ink, shadow, gray * 3.0);
  if (gray < 2.0 / 3.0) return mix(shadow, light, gray * 3.0 - 1.0);
  return mix(light, paper, gray * 3.0 - 2.0);
}

void main() {
  vec2 uv = uSourceOrigin + (FlutterFragCoord().xy / uDestinationSize) * uSourceSize;
  vec4 pixel = texture(uPage, uv);
  if (pixel.a == 0.0) {
    fragColor = vec4(0.0);
    return;
  }

  vec3 rgb = pixel.rgb / pixel.a;
  if (uColorMode == 1.0 || uColorMode == 3.0) {
    rgb = vec3(dot(rgb, luminanceWeights));
  } else {
    if (uHueRadians != 0.0) rgb = rotateHue(rgb, uHueRadians);
    if (uSaturation != 1.0) {
      rgb = mix(vec3(dot(rgb, luminanceWeights)), rgb, uSaturation);
    }
  }
  rgb = clamp((rgb - 0.5) * uContrast + 0.5 + uBrightness, 0.0, 1.0);
  if (uGammaExponent != 1.0) rgb = pow(rgb, vec3(uGammaExponent));
  if (uColorMode == 2.0) rgb = 1.0 - rgb;
  if (uColorMode == 3.0) rgb = fourTone(rgb.r);
  fragColor = vec4(rgb * pixel.a, pixel.a);
}
