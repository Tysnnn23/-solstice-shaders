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
    // rain sheet is blue, snow is white (also true for most resource packs). Only 2 % of
    // the vanilla rain texture is covered, hence the dense grid of samples (a few hundred
    // vertices are drawn here, the cost is nil).
    ivec2 sheetSize = textureSize(gtexture, 0);
    vec3 avg = vec3(0.0);
    float cover = 0.0;
    for (int i = 0; i < 256; ++i) {
        vec2 cell = (vec2(i & 15, i >> 4) + r2(i)) / 16.0;
        vec4 s = texelFetch(gtexture, min(ivec2(cell * vec2(sheetSize)), sheetSize - 1), 0);
        avg += s.rgb * s.a;
        cover += s.a;
    }
    avg /= max(cover, 1e-3);
    rainSheet = cover > 0.3 && avg.b - avg.r > 0.1 ? 1.0 : 0.0;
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
#if defined PROG_WEATHER || defined PROG_LIGHTNING
#include "/lib/atmosphere/lightning.glsl"
#endif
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
#elif defined PROG_WEATHER
/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outColor;
#else
/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outColor;
#endif

#if defined PROG_WEATHER && defined REALISTIC_RAIN
flat in float rainSheet;

// Rain drawn drop by drop. The vanilla sheets (one upright quad per block column) only
// tell where it rains: each one cuts a slice through a field of falling drops that is
// fixed in the world. The air is divided into narrow columns; in each, drops follow one
// another at their own speed, and a drop shows where the sheet passes through it. Drops
// therefore have their place in space: they slide past each other when the player moves
// and never line up like the streaks of a texture. Returns the coverage of the pixel.
float rainSlice(vec3 pos, vec2 lean, float viewDist) {
    float pixel = viewDist * 2.0 / (gbufferProjection[1][1] * viewHeight);
    float coverage = 0.0;
    float squall = 0.7 + 0.6 * valueNoise2(pos.xz * 0.06 + frameTimeCounter * vec2(0.5, 0.3));
    // Wind: shear the field along the sheet, the drops then fall at an angle.
    pos.xz += lean * pos.y;
    // Fields of drops laid over each other, on grids that never coincide: two, and more
    // of them when the rain amount is raised (a field can only hold so many drops).
    const int layers = RAIN_AMOUNT > 2.0 ? 4 : (RAIN_AMOUNT > 1.0 ? 3 : 2);
    const float amount = 0.62 * RAIN_AMOUNT * 2.0 / float(layers);
    for (int layer = 0; layer < layers; ++layer) {
        float grid = layer == 0 ? 0.07 : (layer == 1 ? 0.093 : (layer == 2 ? 0.081 : 0.105));
        vec2 p = pos.xz + float(layer) * vec2(0.37, 0.19);
        vec2 cell = floor(p / grid);
        ivec2 ci = ivec2(cell) & 4095;
        vec3 h = hash33(uvec3(ci, 53 + layer));
        // Fall: 8 to 11 blocks per second. A column is cut into rows, one drop at most in each.
        const float rowHeight = 2.2;
        float fall = (pos.y + frameTimeCounter * (8.0 + 3.0 * h.z)) / rowHeight + h.x * 9.0;
        float row = floor(fall);
        vec3 k = hash33(uvec3(ci.x + (int(row) & 1023) * 4096, ci.y, 71 + layer));
        // Thunderstorms pour harder, and rain comes in squalls: denser curtains sweep by.
        if (k.z > amount * (1.0 + 0.45 * thunderStrength) * squall) continue;
        // The streak left by the drop during the exposure: 0.3 to 0.8 block, soft at both ends.
        float len = (0.3 + 0.5 * k.x) / rowHeight;
        float y = (fract(fall) - (1.0 - len) * fract(k.y * 7.3)) / len;
        if (y <= 0.0 || y >= 1.0) continue;
        float body = smoothstep(0.0, 0.12, y) * (1.0 - smoothstep(0.35, 1.0, y));
        // About a centimetre across. Thinner than a pixel, it keeps one pixel and fades.
        float radius = 0.004 + 0.004 * h.y;
        float w = max(radius, 0.6 * pixel);
        float d = distance(p, (cell + 0.15 + 0.7 * k.xy) * grid);
        float line = (1.0 - smoothstep(0.3 * w, w, d)) * min(1.0, radius / (0.6 * pixel));
        coverage += line * body * (0.55 + 0.45 * k.x);
    }
    return min(coverage, 1.0);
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
    #ifdef DRAGON_DEATH_FX
    // The rays of the dying dragon come through this program too. Vanilla draws them
    // white at the heart of the dragon and magenta, fully transparent, at their tips
    // (a bolt of lightning is a flat blue-grey): green is 1 at the heart and 0 at the
    // tip, alpha is that times the fade-out of the last seconds.
    if (vertexColor.r > 0.9 && vertexColor.b > 0.9) {
        float along = vertexColor.g;
        float fade = vertexColor.a / max(along, 1e-3);
        // Shafts of light: white-hot core, violet body, fading smoothly to nothing,
        // with waves of light running outwards. Up to sixty of them overlap, so each
        // one stays dim next to the light of the place (the ambient sets the scale).
        float pulse = 0.78 + 0.22 * sin(along * 15.0 + frameTimeCounter * 8.0);
        float shaft = pow(along, 1.7) * pulse;
        vec3 tint = mix(vec3(0.42, 0.12, 1.0), vec3(1.0, 0.82, 1.0), smoothstep(0.35, 0.95, along));
        float unit = max(luminance(lightColor + skyIrradiance(vec3(0.0, 1.0, 0.0))), 1e-3);
        outColor = vec4(tint * shaft * saturate(fade) * unit * 0.55 * DRAGON_RAY_STRENGTH, 0.0);
        return;
    }
    #endif
    // The bolt is untextured: vertex color only, very bright, additive. Vanilla draws it
    // as nested shells, so the light adds up towards the axis: a white-hot core in a
    // blue-violet sheath. It beats with the return strokes, like the light it throws.
    #ifdef LIGHTNING_FLASH
    float strokes = 0.35 + 1.1 * lightningStrokes();
    #else
    float strokes = 1.0;
    #endif
    outColor = vec4(vertexColor.rgb * vec3(0.72, 0.8, 1.35) * 90.0 * vertexColor.a * strokes, 0.0);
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
        float viewDist = length(playerPos);
        // mod(): the drop columns are a few centimetres wide, keep the numbers small.
        // Only the part of the wind that lies in the sheet can show: across it, a leaning
        // drop would be cut into a dot.
        vec3 sheetNormal = cross(dFdx(playerPos), dFdy(playerPos));
        vec2 sheetDir = vec2(-sheetNormal.z, sheetNormal.x);
        sheetDir *= inversesqrt(max(dot(sheetDir, sheetDir), 1e-12));
        const vec2 windDir = vec2(0.8, 0.6);
        vec2 lean = sheetDir * dot(sheetDir, windDir) * RAIN_WIND * (0.22 + 0.18 * thunderStrength);
        float drops = rainSlice(playerPos + mod(cameraPosition, 256.0), lean, viewDist);
        // Right in front of the eyes a drop is a blur: let it go.
        drops *= vertexColor.a * smoothstep(1.0, 3.0, viewDist);
        if (drops < 0.004) discard;
        // A drop is a small lens that shows the sky upside down: as bright as the sky,
        // with a glitter towards the sun or the moon and the light of the lamps nearby.
        vec3 viewDir = playerPos / viewDist;
        float forwardGlow = pow(saturate(dot(viewDir, lightDir)), 6.0);
        vec3 skyBehind = sampleSkyView(normalize(vec3(viewDir.x, abs(viewDir.y) + 0.4, viewDir.z)));
        vec3 dropLight = ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord) * 3.0
                       + (skyBehind * 4.2 + lightColor * (0.1 + 0.8 * forwardGlow)) * skylightFalloff(lmcoord.y);
        // A bolt of lightning freezes every drop in white light.
        dropLight += LIGHTNING_COLOR * lightningFlash(playerPos) * 0.12 * skylightFalloff(lmcoord.y);
        outColor = vec4(vec3(0.82, 0.87, 0.94) * dropLight, drops * 0.78);
        return;
    }
    #endif
    if (albedo.a < 0.01) discard;
    #ifdef REALISTIC_RAIN
    // Rain in the manner of the classic packs (Chocapic13, BSL...): the vanilla sheet
    // keeps its shape, but the saturated blue gives way to clear water, thin and
    // translucent, that takes the light of the sky, of the lamps nearby, and glitters
    // towards the sun or the moon. Rain and snow share this program: the rain texture
    // is blue, snow is white (also true for most resource packs), told apart per texel.
    float rainTexel = smoothstep(0.04, 0.2, albedo.b - albedo.r);
    if (rainTexel > 0.0) {
        vec3 viewDir = normalize(playerPos);
        float forwardGlow = pow(saturate(dot(viewDir, lightDir)), 6.0);
        // A drop shows the sky upside down: as bright as the sky itself, never a dark line.
        vec3 dropLight = ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord) * 2.8
                       + lightColor * (0.1 + 0.8 * forwardGlow) * skylightFalloff(lmcoord.y);
        vec3 water = vec3(0.8, 0.86, 0.94) * dropLight;
        vec3 snow = srgbToLinear(albedo.rgb) * (skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skylightFalloff(lmcoord.y) + lightColor * 0.15);
        // The texture alpha already thins the streaks towards their ends.
        float opacity = albedo.a * mix(0.35, min(0.3 * RAIN_AMOUNT, 0.6), rainTexel);
        outColor = vec4(mix(snow, water, rainTexel), opacity);
        return;
    }
    #endif
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skylightFalloff(lmcoord.y) + lightColor * 0.15;
    outColor = vec4(c * light, albedo.a * 0.35);

  #elif defined PROG_PARTICLES
    if (albedo.a < 0.1) discard;
    #ifdef RAIN_SPLASHES
    // Vanilla splash sprites (rain bouncing off the ground, fishing, boats...) are flat
    // blue pixels. Shade them as what they are: droplets of clear water that take the
    // light of the sky and glitter towards the sun, the moon and the lamps.
    if (albedo.b > 0.72 && albedo.b < 0.88 && albedo.r < 0.32 && albedo.g > 0.17 && albedo.g < 0.47) {
        vec3 toEye = normalize(playerPos);
        float glitter = pow(saturate(dot(toEye, lightDir)), 6.0);
        vec3 dropLight = ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord) * 1.6
                       + lightColor * (0.2 + 1.2 * glitter) * skylightFalloff(lmcoord.y);
        outColor = vec4(vec3(0.84, 0.9, 0.96) * dropLight, 0.72);
        return;
    }
    #endif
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
  #if WATER_WAVE_STYLE == 1
            // A pixel is stretched along the view on the water: at a grazing angle the
            // ripples it covers in depth average out. Filter the waves with a footprint
            // closer to that stretched length (the far water turns into a soft, steady
            // mirror instead of flickering).
            float waveFootprint = dist * pixelAngle * pow(max(abs(playerPos.y) / dist, 0.02), -0.8);
  #else
            float waveFootprint = footprint;
  #endif
            vec3 wn = waterNormal(playerPos + cameraPosition, waveFootprint, exposed, waterAlpha);
            // Tilt the face normal by the waves: flowing water keeps its slope.
  #if WATER_WAVE_STYLE == 1
            // At a grazing angle the eye only sees the faces of the waves turned towards
            // it (the others hide behind the crests): the visible slopes are gentler, and
            // the clouds are mirrored as long wobbling shapes rather than broken up.
            wn.xz *= mix(0.45, 1.0, smoothstep(0.03, 0.35, abs(playerPos.y) / dist));
  #endif
            n = normalize(n + vec3(wn.x, 0.0, wn.z) * sign(flatN.y));
    #ifdef RAIN_SPLASHES
            // Rain drops slapping the water. Nothing is painted on the surface: each
            // impact is a short, steep dimple with its rim, so the reflection of the sky
            // breaks and glints there for an instant, then the rings of RAIN_RIPPLES
            // carry on. Two sizes over each other: the heavy drops and the fine ones.
            float falling = rainStrength * exposed;
            if (falling > 0.02 && flatN.y > 0.5 && dist < 40.0) {
                vec2 wxz = (playerPos + cameraPosition).xz;
                vec3 big = rainImpacts(wxz / 2.0, frameTimeCounter, footprint / 2.0);
                vec3 fine = rainImpacts(wxz / 1.2 + 17.3, frameTimeCounter * 1.15 + 3.0, footprint / 1.2);
                vec2 push = (big.yz / 2.0 + fine.yz / 1.2) * falling * (1.0 - smoothstep(20.0, 40.0, dist));
                n = normalize(n + vec3(-push.x, 0.0, -push.y) * 2.2);
            }
    #endif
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
    // Water keeps its biome water color (the vertex tint, without the grey animated
    // texture): composite derives the absorption and scattering of the water body from it.
    vec3 stored = id == MAT_WATER ? vertexColor.rgb : albedo.rgb;
    outGbufferA = vec4(
        pack2x8(stored.r, stored.g),
        pack2x8(stored.b, float(id) / 255.0),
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
