// Screen-space reflections and the rule that decides which surfaces use them.
// Requires: settings, uniforms, math, space, brdf.
#ifndef SOLSTICE_SSR
#define SOLSTICE_SSR

// Share of the specular environment reflection traced in screen space (composite) instead
// of read from the sky (deferred). Deferred multiplies its sky reflection by (1 - this),
// composite adds the traced one times this: both MUST call it with the same inputs.
float ssrCoverage(float roughness, bool metal, int id, float puddle) {
#if SSR_MODE >= 3
    return linearStep(0.30, 0.12, roughness);
#elif SSR_MODE == 2
    bool shiny = metal || id == MAT_METAL || id == MAT_POLISHED || id == MAT_GEM || id == MAT_OBSIDIAN
              || id == MAT_ICE || puddle > 0.0;
    return shiny ? linearStep(0.22, 0.08, roughness) : 0.0;
#else
    return 0.0;  // water only (handled separately) or sky only
#endif
}

// March a reflected ray in screen space against an opaque depth buffer.
// Returns rgb = color at the hit, a = confidence (0 = missed: use the sky instead).
// Projected depth is affine along a screen-space line, so it can be stepped linearly.
vec4 traceScreenSpace(vec3 viewPos, vec3 viewDir, float dither, sampler2D depthTex, sampler2D colorTex, out vec3 hitScreen) {
    hitScreen = vec3(0.0);
    // Keep the end point in front of the near plane.
    float rayLen = 64.0 + 4.0 * length(viewPos);
    if (viewDir.z > 0.0) rayLen = min(rayLen, (-near * 1.5 - viewPos.z) / viewDir.z);
    if (rayLen <= 0.0) return vec4(0.0);
    vec3 start = viewToScreen(viewPos);
    vec3 end = viewToScreen(viewPos + viewDir * rayLen);
    vec3 delta = end - start;
    // Clip the screen-space segment to the viewport.
    vec2 tExit = mix((vec2(1.0) - start.xy) / delta.xy, -start.xy / delta.xy, lessThan(delta.xy, vec2(0.0)));
    float tMax = min(1.0, min(delta.x == 0.0 ? 1.0 : tExit.x, delta.y == 0.0 ? 1.0 : tExit.y));
    if (tMax <= 0.0) return vec4(0.0);
    delta *= tMax;

    float prevT = 0.0;
    const int steps = SSR_STEPS;
    for (int i = 1; i <= steps; ++i) {
        // Denser steps near the start, where the reflection is most visible.
        float t = pow((float(i) - 1.0 + dither) / float(steps), 1.6);
        vec3 p = start + delta * t;
        float d = texelFetch(depthTex, ivec2(p.xy * viewSize), 0).r;
        if (p.z > d && !isHand(d)) {
            // Behind the depth buffer: accept if the ray did not pass far behind an object.
            float rayDepth = linearDepth(p.z);
            float sceneDepth = linearDepth(d);
            float thickness = 0.4 + 0.08 * sceneDepth + length(delta.xy) * 2.0 * sceneDepth / float(steps);
            if (rayDepth - sceneDepth < thickness) {
                // Binary refinement between the last two samples.
                float lo = prevT, hi = t;
                for (int j = 0; j < 5; ++j) {
                    float mid = 0.5 * (lo + hi);
                    vec3 q = start + delta * mid;
                    if (q.z > texelFetch(depthTex, ivec2(q.xy * viewSize), 0).r) hi = mid; else lo = mid;
                }
                vec3 hit = start + delta * hi;
                hit.z = texelFetch(depthTex, ivec2(hit.xy * viewSize), 0).r;
                if (hit.z >= 1.0) return vec4(0.0); // sky
                hitScreen = hit;
                vec2 edge = smoothstep(vec2(0.0), vec2(0.07), hit.xy) * smoothstep(vec2(0.0), vec2(0.07), 1.0 - hit.xy);
                float conf = edge.x * edge.y;
                return vec4(textureLod(colorTex, hit.xy, 0.0).rgb, conf);
            }
        }
        prevT = t;
    }
    return vec4(0.0);
}

#endif
