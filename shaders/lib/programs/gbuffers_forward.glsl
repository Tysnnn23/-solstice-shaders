// Forward-shaded programs drawn after the deferred passes: translucent terrain
// (water, glass, ice...), particles, weather, emissive overlays.
// Variants: PROG_TRANSLUCENT, PROG_PARTICLES, PROG_WEATHER, PROG_EMISSIVE, PROG_LIGHTNING,
//           PROG_GLINT, PROG_DAMAGE, PROG_CLOUDS, PROG_SKY. PROG_EYES refines PROG_EMISSIVE.
//           PROG_ENTITY_FORWARD: entities, block entities and hand items drawn in the
//           translucent phase (players, piglins, slimes, banners...). They come after
//           the deferred lighting, so they are lit here (PROG_HAND_FORWARD: held items).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/taa_jitter.glsl"
#include "/lib/common/space.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"

#ifdef VSH
in vec4 mc_Entity;
in vec4 at_tangent;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 vertexColor;
out vec3 worldNormal;
out vec3 playerPos;
flat out int materialId;
flat out vec3 lightDir;
flat out vec3 lightColor;
#if defined PROG_WEATHER && defined REALISTIC_RAIN
uniform sampler2D gtexture;
flat out float rainSheet;
#endif

void main() {
#ifdef PROG_SKY
    gl_Position = vec4(-10.0, -10.0, -10.0, 1.0);
    return;
#endif
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((lmcoord - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
    lmcoord.y = skyLightmap(lmcoord.y);
    vertexColor = gl_Color;

    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    playerPos = viewToPlayer(viewPos);
    worldNormal = mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);

#ifdef PROG_TRANSLUCENT
    materialId = int(mc_Entity.x + 0.5);
    if (materialId < MAT_WATER || materialId > MAT_TINTED_GLASS) {
        materialId = (materialId == MAT_NETHER_PORTAL_LIGHT) ? MAT_NETHER_PORTAL : MAT_GLASS;
    }
#elif defined PROG_HAND_FORWARD
    materialId = MAT_HAND;
#elif defined PROG_ENTITY_FORWARD
    materialId = MAT_ENTITY;
#else
    materialId = MAT_PARTICLE;
#endif

    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);

#if defined PROG_WEATHER && defined REALISTIC_RAIN
    // Rain and snow go through the same program. Tell them apart by the texture: the
    // rain sheet is blue, snow is white (also true for most resource packs).
    vec3 avg = vec3(0.0);
    float cover = 0.0;
    for (int i = 0; i < 12; ++i) {
        vec2 h = vec2(fract(float(i) * 0.7548777 + 0.31), fract(float(i) * 0.5698403 + 0.17));
        vec4 s = textureLod(gtexture, h, 0.0);
        avg += s.rgb * s.a;
        cover += s.a;
    }
    avg /= max(cover, 1e-3);
    rainSheet = cover > 0.05 && avg.b - avg.r > 0.1 ? 1.0 : 0.0;
#endif

    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    gl_Position.xy += taaClipOffset(frameCounter, viewSize) * gl_Position.w;
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/blocklight.glsl"
#include "/lib/water/waves.glsl"
#if defined PROG_ENTITY_FORWARD && defined SHADOWS && !defined WORLD_NETHER
#define FORWARD_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif

uniform sampler2D gtexture;
#ifdef PROG_ENTITY_FORWARD
uniform vec4 entityColor;
#endif

in vec2 texcoord;
in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec3 playerPos;
flat in int materialId;
flat in vec3 lightDir;
flat in vec3 lightColor;

#if defined PROG_TRANSLUCENT || defined PROG_ENTITY_FORWARD
/* RENDERTARGETS: 6,1,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outGbufferA;
layout(location = 2) out vec4 outGbufferB;
#else
/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outColor;
#endif

#if defined PROG_WEATHER && defined REALISTIC_RAIN
flat in float rainSheet;

// Procedural rain: thin drops stretched by their fall, instead of the vanilla sheet.
// The vanilla quads give u = one block across and v = four blocks, scrolling with the
// fall (each column of rain has its own speed). Two layers of cells, one drop at most
// per cell. Returns the coverage of the pixel by drops.
float rainStreaks(vec2 uv) {
    float a = 0.0;
    for (int layer = 0; layer < 2; ++layer) {
        float cols = layer == 0 ? 7.0 : 12.0;
        float rows = layer == 0 ? 2.6 : 3.7;
        vec2 p = vec2(uv.x * cols, uv.y * rows);
        float col = floor(p.x);
        // Every column of cells is shifted: drops never line up in rows.
        p.y += fract(col * 0.6180340 + float(layer) * 0.37) * 5.0;
        float row = floor(p.y);
        vec3 h = hash33(uvec3(ivec3(int(col) & 1023, int(row) & 1023, 31 + layer)));
        if (h.z > 0.28 * RAIN_AMOUNT) continue;
        vec2 f = vec2(fract(p.x), fract(p.y));
        // Width: a few millimetres. Below one pixel the drop keeps one pixel and fades.
        float halfWidth = (0.006 + 0.006 * h.y) * cols;
        float pixel = max(fwidth(p.x), 1e-5);
        float x = abs(f.x - (0.15 + 0.7 * h.x));
        float line = (1.0 - smoothstep(halfWidth, halfWidth + pixel, x)) * min(1.0, 2.0 * halfWidth / pixel + 0.25);
        // Length: 0.5 to 1.1 block, soft at both ends, brighter at the head.
        float len = 0.35 + 0.4 * h.y;
        float y = (f.y - 0.05 - (0.9 - len) * fract(h.x * 7.3)) / len;
        float body = smoothstep(0.0, 0.25, y) * (1.0 - smoothstep(0.75, 1.0, y));
        a += line * body * (0.55 + 0.45 * h.x);
    }
    return saturate(a);
}
#endif

vec3 ambientAndBlock(vec3 n, vec2 lm) {
    vec3 light = skyIrradiance(n) * skylightFalloff(lm.y) + minimumLight();
    light += blockLighting(lm.x, playerPos, n, n);
#ifdef HAND_LIGHT
    light += handLighting(playerPos, n);
#endif
    return light;
}

void main() {
#ifdef PROG_SKY
    discard;
#else
    vec4 albedo = texture(gtexture, texcoord);
  #ifdef TERRAIN_VERTEX
    // separateAo: vertex alpha is ambient occlusion, not opacity.
    albedo.rgb *= vertexColor.rgb;
  #else
    albedo *= vertexColor;
  #endif

  #if defined PROG_CLOUDS
    #ifndef VANILLA_CLOUDS
    discard;
    #endif
    vec3 c = srgbToLinear(albedo.rgb);
    outColor = vec4(c * (skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.5 + lightColor * 0.4), albedo.a * 0.85);

  #elif defined PROG_LIGHTNING
    // The bolt is untextured: vertex color only, very bright, additive.
    outColor = vec4(vertexColor.rgb * vec3(0.8, 0.9, 1.25) * 60.0 * vertexColor.a, 0.0);
    return;

  #elif defined PROG_EMISSIVE || defined PROG_GLINT
    if (albedo.a < 0.01) discard;
    vec3 c = srgbToLinear(albedo.rgb) * EMISSION_STRENGTH;
    #ifdef PROG_GLINT
    c *= 0.4;
    #endif
    #ifdef PROG_EYES
    // Eyes of spiders, endermen...: visible in the dark, not light bulbs.
    c *= 0.06;
    #endif
    outColor = vec4(c * albedo.a, albedo.a);

  #elif defined PROG_DAMAGE
    if (albedo.a < 0.01) discard;
    // Vanilla multiplies the crack texture over the block: emulate by darkening.
    outColor = vec4(vec3(0.0), (1.0 - luminance(albedo.rgb)) * albedo.a * 0.6);

  #elif defined PROG_WEATHER
    #ifdef REALISTIC_RAIN
    if (rainSheet > 0.5) {
        float drops = rainStreaks(texcoord) * vertexColor.a;
        if (drops < 0.004) discard;
        // A drop is a small lens: it shows the light of the sky around it, plus a
        // glitter towards the sun or the moon and the lamps nearby.
        vec3 viewDir = normalize(playerPos);
        float forwardGlow = pow(saturate(dot(viewDir, lightDir)), 6.0);
        vec3 light = ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord) * 1.4
                   + lightColor * (0.12 + 0.9 * forwardGlow) * skylightFalloff(lmcoord.y);
        outColor = vec4(vec3(0.82, 0.88, 0.95) * light, drops * 0.5);
        return;
    }
    #endif
    if (albedo.a < 0.01) discard;
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skylightFalloff(lmcoord.y) + lightColor * 0.15;
    outColor = vec4(c * light, albedo.a * 0.35);

  #elif defined PROG_PARTICLES
    if (albedo.a < 0.1) discard;
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = lightColor * 0.6 + ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord);
    outColor = vec4(c * light, albedo.a);

  #elif defined PROG_ENTITY_FORWARD
    if (albedo.a < 0.1) discard;
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);  // hurt / creeper flash
    vec3 n = normalize(worldNormal);
    vec3 c = srgbToLinear(albedo.rgb);
    float sunVis = linearStep(0.0, 0.25, lmcoord.y);
    #ifdef FORWARD_SHADOWS
    if (sunVis > 0.0) sunVis *= shadowSimple(playerPos + n * 0.06);
    #elif defined WORLD_NETHER
    sunVis = 0.0;
    #else
    sunVis = linearStep(0.6, 0.95, lmcoord.y);
    #endif
    // Wrapped diffuse: these models are small and round, a hard terminator looks wrong.
    float NoL = saturate(dot(n, lightDir) * 0.8 + 0.2);
    vec3 diffuse = lightColor * NoL * sunVis + ambientAndBlock(n, lmcoord);
    outColor = vec4(c * diffuse, albedo.a);
    outGbufferA = vec4(
        pack2x8(albedo.r, albedo.g),
        pack2x8(albedo.b, float(materialId) / 255.0),
        pack2x8(lmcoord),
        pack2x8(1.0, encodeNormalByte(n))
    );
    outGbufferB = vec4(encodeNormal(n), pack2x8(0.1, 0.04), pack2x8(0.0, 0.0));

  #elif defined PROG_TRANSLUCENT
    if (albedo.a < 0.01) discard;
    int id = materialId;
    vec3 n = normalize(worldNormal);
    if (!gl_FrontFacing) n = -n;
    vec3 c = srgbToLinear(albedo.rgb);

    vec3 forward = vec3(0.0);
    float alpha = albedo.a;
    vec3 flatN = n;
    float waterAlpha = 0.045;
    float foam = 0.0;   // white water (0..1), flowing faces only
    float flow = 0.0;   // 0 = still surface, 1 = falling sheet
    if (id == MAT_WATER) {
        // Water is fully shaded in composite (refraction, absorption, reflections).
        alpha = 0.0;
        flow = 1.0 - smoothstep(0.93, 0.998, abs(n.y));
        if (flow > 0.0) {
            // Flowing water: sloped surfaces and the sides of falling sheets. Streaks
            // run with the current, break the reflection and whiten where it churns.
            vec3 wp = playerPos + cameraPosition;
            bool side = abs(n.y) < 0.5;
            vec2 downhill = side ? vec2(0.0) : normalize(n.xz + vec2(1e-4));
            vec3 acrossDir = side ? normalize(vec3(-n.z, 0.0, n.x)) : vec3(-downhill.y, 0.0, downhill.x);
            float across = dot(wp, acrossDir);
            float t = frameTimeCounter * WATER_WAVE_SPEED;
            float along = side ? wp.y + t * 3.2 : dot(wp.xz, downhill) - t * 1.8;
            vec2 q = vec2(across * 7.0, along * 0.6);
            const float e = 0.08;
            float s0 = valueNoise2(q) * 0.6 + valueNoise2(q * vec2(2.3, 2.6) + 7.1) * 0.4;
            float s1 = valueNoise2(q + vec2(e, 0.0)) * 0.6 + valueNoise2((q + vec2(e, 0.0)) * vec2(2.3, 2.6) + 7.1) * 0.4;
            foam = smoothstep(0.5, 0.85, s0) * flow * (side ? 0.5 : 0.3);
            n = normalize(n + acrossDir * ((s1 - s0) / e) * 0.5 * flow);
        }
        if (abs(flatN.y) > 0.5) {
            float exposed = linearStep(0.87, 0.97, lmcoord.y);
            // Size of this pixel on the water: grows with distance and at grazing angles.
            float dist = length(playerPos);
            float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
            float footprint = dist * pixelAngle / sqrt(max(abs(playerPos.y) / dist, 0.02));
            vec3 wn = waterNormal(playerPos + cameraPosition, footprint, exposed, waterAlpha);
            // Tilt the face normal by the waves: flowing water keeps its slope.
            n = normalize(n + vec3(wn.x, 0.0, wn.z) * sign(flatN.y));
        }
        // Churning water is rough: a wide, soft reflection instead of a mirror.
        waterAlpha = mix(waterAlpha, 0.3, flow);
    } else {
        vec3 diffuse = lightColor * saturate(dot(n, lightDir)) + ambientAndBlock(n, lmcoord);
        forward = c * diffuse;
        if (id == MAT_NETHER_PORTAL) {
            // Portal: slow violet swirls, glowing by themselves (no lighting).
            vec3 wp = playerPos + cameraPosition;
            vec2 q = vec2(dot(wp.xz, abs(flatN.zx)), wp.y) * 1.4;
            float t = frameTimeCounter;
            q += 0.3 * vec2(sin(q.y * 2.1 + t * 0.9), cos(q.x * 1.7 - t * 0.7));
            float a = valueNoise2(q * 1.2 + vec2(0.0, t * 0.22));
            float b = valueNoise2(q * 3.3 - vec2(t * 0.18, 0.0) + a * 2.5);
            float swirl = a * 0.55 + b * 0.45;
            vec3 col = mix(vec3(0.07, 0.0, 0.25), vec3(0.42, 0.07, 0.95), smoothstep(0.25, 0.62, swirl));
            col = mix(col, vec3(0.95, 0.62, 1.0), smoothstep(0.7, 0.9, swirl));
            // Keep a little of the vanilla animation (and of resource packs).
            col *= 0.7 + 0.6 * luminance(c);
            forward = col * EMISSION_STRENGTH * 0.45;
            alpha = mix(0.72, 0.96, smoothstep(0.3, 0.8, swirl));
        }
        // Glass transmits most light: the visible "body" color is weaker than its alpha.
        if (id == MAT_GLASS || id == MAT_STAINED_GLASS || id == MAT_ICE) alpha *= 0.45;
    }
    outColor = vec4(forward, alpha);

    // G-buffer data for composite (blending disabled for these buffers).
    // Water: GGX alpha of the unresolved ripples (roughness = (1 - smoothness)^2).
    float smoothness = id == MAT_WATER ? 1.0 - sqrt(waterAlpha) : 0.95;
    // Fourth slot: texture alpha (glass coverage), or the foam amount for water.
    outGbufferA = vec4(
        pack2x8(albedo.r, albedo.g),
        pack2x8(albedo.b, float(id) / 255.0),
        pack2x8(lmcoord),
        pack2x8(id == MAT_WATER ? foam : albedo.a, encodeNormalByte(flatN))
    );
    // Water stores its flow factor in the emission slot.
    outGbufferB = vec4(encodeNormal(n), pack2x8(smoothness, 0.04), pack2x8(flow, 0.0));
  #else
    discard;
  #endif
#endif
}
#endif
