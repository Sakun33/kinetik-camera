#version 460 core
precision highp float;

#include <flutter/runtime_effect.glsl>

// Required first float uniform and first sampler uniform for ImageFilter.shader
uniform vec2 u_size;
uniform float u_time;
uniform float u_exposure;         // EV stops: -3.0 .. +3.0
uniform float u_contrast;         // 0.5 .. 1.5 (1.0 = neutral)
uniform float u_highlights;       // -1.0 .. +1.0 (HDR highlight recovery)
uniform float u_shadows;          // -1.0 .. +1.0 (shadow lift)
uniform float u_temperature;      // -1.0 (cool) .. +1.0 (warm)
uniform float u_tint;             // -1.0 (green) .. +1.0 (magenta)
uniform float u_saturation;       // 0.0 .. 2.0 (1.0 = neutral)
uniform float u_lutIntensity;     // 0.0 .. 1.0
uniform float u_grainAmount;      // 0.0 .. 1.0
uniform float u_grainSize;        // 0.5 .. 2.5
uniform float u_halation;         // 0.0 .. 1.0
uniform float u_vignette;         // 0.0 .. 1.0
uniform float u_peakingEnabled;   // 0.0 or 1.0
uniform vec3 u_peakingColor;      // RGB highlight color
uniform float u_zebraHigh;        // e.g. 0.96 (or 2.0 to disable)
uniform float u_zebraLow;         // e.g. 0.03 (or -1.0 to disable)

uniform sampler2D u_texture_input;
uniform sampler2D u_lut_texture;  // 1089 x 33 strip (33 slices of 33x33)

out vec4 frag_color;

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 sampleLut3D(vec3 c) {
    vec3 cl = clamp(c, 0.0, 1.0);
    float bScaled = cl.b * 32.0;
    float b0 = floor(bScaled);
    float b1 = min(b0 + 1.0, 32.0);
    float bFrac = bScaled - b0;

    float v = (cl.g * 32.0 + 0.5) / 33.0;
    float u0 = (b0 * 33.0 + cl.r * 32.0 + 0.5) / 1089.0;
    float u1 = (b1 * 33.0 + cl.r * 32.0 + 0.5) / 1089.0;

    vec3 s0 = texture(u_lut_texture, vec2(u0, v)).rgb;
    vec3 s1 = texture(u_lut_texture, vec2(u1, v)).rgb;
    return mix(s0, s1, bFrac);
}

vec3 applyGrading(vec3 c) {
    // 1. Exposure
    c *= pow(2.0, u_exposure);

    // 2. Soft filmic highlight rolloff + HDR highlight/shadow recovery
    float y = luma(c);
    if (u_highlights < 0.0) {
        float hMask = smoothstep(0.45, 1.15, y);
        c *= mix(1.0, 1.0 + u_highlights * 0.48, hMask);
    } else if (u_highlights > 0.0) {
        float hMask = smoothstep(0.50, 1.0, y);
        c += c * (u_highlights * 0.35 * hMask);
    }
    if (u_shadows != 0.0) {
        float sMask = 1.0 - smoothstep(0.0, 0.50, y);
        c += vec3(u_shadows * 0.18 * sMask);
    }

    // Soft knee compression for highlights > 0.85
    c = clamp(c, 0.0, 4.0);
    vec3 rolled = 1.0 - exp(-c * 1.35);
    c = mix(clamp(c, 0.0, 1.0), rolled / (1.0 - exp(-1.35)), smoothstep(0.65, 1.4, c));
    c = clamp(c, 0.0, 1.0);

    // 3. White Balance Temperature & Tint
    c.r *= 1.0 + u_temperature * 0.16 + u_tint * 0.08;
    c.g *= 1.0 - u_tint * 0.10;
    c.b *= 1.0 - u_temperature * 0.16 + u_tint * 0.08;
    c = clamp(c, 0.0, 1.0);

    // 4. Contrast S-curve
    vec3 mid = vec3(0.5);
    c = clamp((c - mid) * u_contrast + mid, 0.0, 1.0);

    // 5. Saturation
    float lumAfter = luma(c);
    c = clamp(mix(vec3(lumAfter), c, u_saturation), 0.0, 1.0);

    // 6. 3D LUT trilinear grading
    if (u_lutIntensity > 0.001) {
        vec3 graded = sampleLut3D(c);
        c = mix(c, graded, u_lutIntensity);
    }

    return clamp(c, 0.0, 1.0);
}

void main() {
    vec2 frag = FlutterFragCoord().xy;
    vec2 uv = frag / max(u_size, vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif

    vec4 src = texture(u_texture_input, uv);
    vec3 color = applyGrading(src.rgb);

    // 7. Halation (warm red/amber bloom around high-luminance highlights)
    if (u_halation > 0.001) {
        vec2 px = (3.5 / max(u_size, vec2(1.0)));
        vec3 n1 = texture(u_texture_input, clamp(uv + vec2(px.x, 0.0), 0.0, 1.0)).rgb;
        vec3 n2 = texture(u_texture_input, clamp(uv - vec2(px.x, 0.0), 0.0, 1.0)).rgb;
        vec3 n3 = texture(u_texture_input, clamp(uv + vec2(0.0, px.y), 0.0, 1.0)).rgb;
        vec3 n4 = texture(u_texture_input, clamp(uv - vec2(0.0, px.y), 0.0, 1.0)).rgb;
        float h = (
            max(0.0, luma(n1) - 0.72) +
            max(0.0, luma(n2) - 0.72) +
            max(0.0, luma(n3) - 0.72) +
            max(0.0, luma(n4) - 0.72)
        ) * 0.25;
        color += vec3(1.0, 0.26, 0.08) * (h * u_halation * 1.45);
    }

    // 8. Film Grain (midtone-weighted organic monochrome/silver halide noise)
    if (u_grainAmount > 0.001) {
        vec2 grainCoord = floor(frag / max(u_grainSize, 0.5));
        float g1 = hash12(grainCoord + vec2(u_time * 17.3, u_time * 31.7));
        float g2 = hash12(grainCoord * 1.37 + vec2(u_time * 11.1, -u_time * 23.9));
        float noise = (g1 + g2 - 1.0); // centered triangular distribution [-1, 1]
        float lum = luma(color);
        float midWeight = 1.0 - pow(abs(lum * 2.0 - 1.0), 1.4) * 0.45;
        color += vec3(noise * u_grainAmount * 0.14 * midWeight);
    }

    // 9. Optical Vignette
    if (u_vignette > 0.001) {
        vec2 centered = (frag / max(u_size, vec2(1.0))) - vec2(0.5);
        float dist = dot(centered, centered);
        float vig = 1.0 - smoothstep(0.14, 0.62, dist) * (u_vignette * 0.65);
        color *= vig;
    }

    color = clamp(color, 0.0, 1.0);

    // 10. Focus Peaking (3x3 Sobel luminance edge detection)
    if (u_peakingEnabled > 0.5) {
        vec2 texel = 1.25 / max(u_size, vec2(1.0));
        float tl = luma(texture(u_texture_input, clamp(uv + vec2(-texel.x, -texel.y), 0.0, 1.0)).rgb);
        float tc = luma(texture(u_texture_input, clamp(uv + vec2(0.0, -texel.y), 0.0, 1.0)).rgb);
        float tr = luma(texture(u_texture_input, clamp(uv + vec2(texel.x, -texel.y), 0.0, 1.0)).rgb);
        float ml = luma(texture(u_texture_input, clamp(uv + vec2(-texel.x, 0.0), 0.0, 1.0)).rgb);
        float mr = luma(texture(u_texture_input, clamp(uv + vec2(texel.x, 0.0), 0.0, 1.0)).rgb);
        float bl = luma(texture(u_texture_input, clamp(uv + vec2(-texel.x, texel.y), 0.0, 1.0)).rgb);
        float bc = luma(texture(u_texture_input, clamp(uv + vec2(0.0, texel.y), 0.0, 1.0)).rgb);
        float br = luma(texture(u_texture_input, clamp(uv + vec2(texel.x, texel.y), 0.0, 1.0)).rgb);
        float gx = -tl - 2.0 * ml - bl + tr + 2.0 * mr + br;
        float gy = -tl - 2.0 * tc - tr + bl + 2.0 * bc + br;
        float edge = sqrt(gx * gx + gy * gy);
        float mask = smoothstep(0.24, 0.58, edge);
        color = mix(color, u_peakingColor, mask * 0.88);
    }

    // 11. Zebra Stripes (highlight blow-out & shadow crush warning)
    float finalLuma = luma(color);
    float diag = mod(frag.x + frag.y + u_time * 36.0, 12.0);
    if (finalLuma >= u_zebraHigh && diag < 5.0) {
        color = mix(color, vec3(1.0, 0.18, 0.14), 0.82);
    } else if (finalLuma <= u_zebraLow && diag < 5.0) {
        color = mix(color, vec3(0.16, 0.56, 1.0), 0.82);
    }

    frag_color = vec4(color, src.a);
}
