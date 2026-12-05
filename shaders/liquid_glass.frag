#include <flutter/runtime_effect.glsl>

// Liquid glass over the backdrop. Inside a rounded pane the rim pulls the
// content around the pane into it, the content takes a light frost, its
// light is held back from the pane's own text so that stays legible, and
// the rim catches light from the top left. Every length is in the
// backdrop's pixels.

// The backdrop's size; the engine sets it.
uniform vec2 uSize;
// The pane: left, top, width, height.
uniform vec4 uPane;
// The pane's corner radius, the rim's width, how far the rim reaches out
// for the content around the pane, and the frost's radius.
uniform vec4 uOptics;
// The pointer, how much it lights the pane, and 1 on a dark theme, where
// the pane's text is light.
uniform vec4 uLight;
// The backdrop; the engine sets it.
uniform sampler2D uBackdrop;

out vec4 fragColor;

float paneDistance(vec2 p, vec2 extent, float radius) {
  vec2 q = abs(p) - extent + vec2(radius);
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

vec2 uvAt(vec2 at) {
  vec2 uv = clamp(at, vec2(0.5), uSize - vec2(0.5)) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return uv;
}

vec3 backdropAt(vec2 at) {
  return texture(uBackdrop, uvAt(at)).rgb;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
#ifdef IMPELLER_TARGET_OPENGLES
  frag.y = uSize.y - frag.y;
#endif
  vec2 extent = uPane.zw * 0.5;
  vec2 p = frag - uPane.xy - extent;
  float radius = uOptics.x;
  float d = paneDistance(p, extent, radius);
  if (d > 0.0) {
    fragColor = texture(uBackdrop, uvAt(frag));
  } else {
    vec2 h = vec2(1.0, 0.0);
    vec2 n = vec2(
      paneDistance(p + h.xy, extent, radius) - paneDistance(p - h.xy, extent, radius),
      paneDistance(p + h.yx, extent, radius) - paneDistance(p - h.yx, extent, radius)
    );
    n /= max(length(n), 0.0001);
    float depth = -d;
    float rim = 1.0 - clamp(depth / uOptics.y, 0.0, 1.0);
    float lift = rim * rim;
    vec2 at = frag + n * lift * uOptics.z;

    vec3 c = backdropAt(at) * 2.0;
    for (int i = 0; i < 24; i++) {
      float k = float(i);
      float a = k * 2.3999632;
      float r = sqrt((k + 0.5) / 24.0) * uOptics.w;
      c += backdropAt(at + vec2(cos(a), sin(a)) * r);
    }
    c /= 26.0;

    // The rim splits light a little: red bends less than blue.
    float split = lift * uOptics.z * 0.2;
    c.r = mix(c.r, backdropAt(at - n * split).r, lift * 0.5);
    c.b = mix(c.b, backdropAt(at + n * split).b, lift * 0.5);

    // Under light text the content's light is held down, under dark text
    // its shade: whatever passes the knee eases toward the cap.
    float dark = uLight.w;
    float knee = mix(0.22, 0.28, dark);
    float cap = mix(0.4, 0.42, dark);
    vec3 held = dark > 0.5 ? c : vec3(1.0) - c;
    float l = dot(held, vec3(0.2126, 0.7152, 0.0722));
    float over = max(l - knee, 0.0);
    held *= l > knee ? (knee + over / (1.0 + over / (cap - knee))) / l : 1.0;
    c = dark > 0.5 ? held : vec3(1.0) - held;

    vec2 toLight = normalize(vec2(-0.45, -1.0));
    float facing = dot(n, toLight);
    float edge = 1.0 - smoothstep(0.0, uOptics.y * 0.1, depth);
    float sheen = 1.0 - smoothstep(0.0, uOptics.y * 0.5, depth);
    c = mix(c, vec3(0.0), edge * 0.08 * (1.0 - dark));
    float spec = edge * (0.18 + 0.6 * pow(max(facing, 0.0), 1.5) +
        0.3 * pow(max(-facing, 0.0), 2.0));
    float inner = sheen * max(n.y, 0.0) * (0.04 + 0.05 * dark);
    vec2 g = frag - uLight.xy;
    float reach = uPane.w * 0.9;
    float glow = uLight.z * exp(-dot(g, g) / (2.0 * reach * reach));
    c += vec3(spec * mix(0.95, 0.8, dark) + inner + glow * mix(0.2, 0.12, dark));
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
  }
}
