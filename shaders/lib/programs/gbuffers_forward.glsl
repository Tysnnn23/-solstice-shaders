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
#if defined PROG_TRANSLUCENT && WATER_FLOW_STYLE == 1
flat out float fallingWater;  // 1 = falling water (block.properties, MAT_WATER_FALLING)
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
  #if WATER_FLOW_STYLE == 1
    fallingWater = materialId == MAT_WATER_FALLING ? 1.0 : 0.0;
  #endif
    materialId = waterBlockId(materialId);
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

#ifdef GSH
// gbuffers_weather only. Passes the vertices through and hands every fragment the height
// span of its rain sheet. A vanilla sheet is one upright quad per block column, from the
// top of the column (water included: it ends a little above the water surface) up into
// the sky; each triangle of the quad has a vertex at both ends, so its lowest and highest
// vertex give the span. The drops use it to fade out before the bottom of the sheet
// instead of stopping dead on an invisible line over the water.
layout(triangles) in;
layout(triangle_strip, max_vertices = 3) out;

in vec2 texcoord[];
in vec2 lmcoord[];
in vec4 vertexColor[];
in vec3 worldNormal[];
in vec3 playerPos[];
flat in int materialId[];
flat in vec3 lightDir[];
flat in vec3 lightColor[];
out vec2 gTexcoord;
out vec2 gLmcoord;
out vec4 gVertexColor;
out vec3 gWorldNormal;
out vec3 gPlayerPos;
flat out int gMaterialId;
flat out vec3 gLightDir;
flat out vec3 gLightColor;
flat out vec2 sheetSpan;
#if defined PROG_WEATHER && defined REALISTIC_RAIN
flat in float rainSheet[];
flat out float gRainSheet;
#endif

void main() {
    vec2 span = vec2(min(min(playerPos[0].y, playerPos[1].y), playerPos[2].y),
                     max(max(playerPos[0].y, playerPos[1].y), playerPos[2].y));
    for (int i = 0; i < 3; ++i) {
        gl_Position = gl_in[i].gl_Position;
        gTexcoord = texcoord[i];
        gLmcoord = lmcoord[i];
        gVertexColor = vertexColor[i];
        gWorldNormal = worldNormal[i];
        gPlayerPos = playerPos[i];
        gMaterialId = materialId[i];
        gLightDir = lightDir[i];
        gLightColor = lightColor[i];
        sheetSpan = span;
#if defined PROG_WEATHER && defined REALISTIC_RAIN
        gRainSheet = rainSheet[i];
#endif
        EmitVertex();
    }
    EndPrimitive();
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/blocklight.glsl"
#include "/lib/water/waves.glsl"
#if defined PROG_TRANSLUCENT && WATER_FLOW_STYLE == 1
#include "/lib/water/flow.glsl"
#endif
#if defined PROG_WEATHER || defined PROG_LIGHTNING
#include "/lib/atmosphere/lightning.glsl"
#endif
#if defined PROG_ENTITY_FORWARD && defined SHADOWS && !defined WORLD_NETHER
#define FORWARD_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif

#include "/lib/atmosphere/rain.glsl"

uniform sampler2D gtexture;
#ifdef PROG_ENTITY_FORWARD
uniform vec4 entityColor;
#endif

#ifdef PROG_WEATHER
// gbuffers_weather has a geometry shader (above): its outputs carry a "g" prefix.
#define texcoord gTexcoord
#define lmcoord gLmcoord
#define vertexColor gVertexColor
#define worldNormal gWorldNormal
#define playerPos gPlayerPos
#define materialId gMaterialId
#define lightDir gLightDir
#define lightColor gLightColor
#define rainSheet gRainSheet
flat in vec2 sheetSpan;
#endif

in vec2 texcoord;
in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec3 playerPos;
flat in int materialId;
flat in vec3 lightDir;
flat in vec3 lightColor;
#if defined PROG_TRANSLUCENT && WATER_FLOW_STYLE == 1
flat in float fallingWater;
#endif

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
#if RAIN_STYLE == 1
// A drop is 1.5 to 4 mm across and falls at 6 to 9.5 blocks per second; the eye (or a
// camera at 1/30 s) sees the short blur it leaves: a thin, uniform, translucent streak a
// quarter of a block long, never a white thread. Whether a sheet shows a drop and how wide
// the drop looks are two separate things: a drop is shown when the sheet passes within
// `hit` of it (a fixed few millimetres, or more once a pixel is wider, so the number of
// drops does not depend on their size), and it is drawn with its real width (at least
// about half a pixel, fading in proportion when it is thinner).
// sheetDir: horizontal direction of the sheet. Returns the opacity of the pixel.
float rainSlice(vec3 pos, vec2 lean, float viewDist, vec2 sheetDir) {
    float pixel = viewDist * 2.0 / (gbufferProjection[1][1] * viewHeight);
    float coverage = 0.0;
    float squall = 0.7 + 0.6 * valueNoise2(pos.xz * 0.06 + frameTimeCounter * vec2(0.5, 0.3));
    pos.xz += lean * pos.y;
    vec2 sheetPerp = vec2(-sheetDir.y, sheetDir.x);
    float hit = max(0.009, 0.6 * pixel);
    const int layers = RAIN_AMOUNT > 2.0 ? 4 : (RAIN_AMOUNT > 1.0 ? 3 : 2);
    const float amount = 0.62 * RAIN_AMOUNT * 2.0 / float(layers);
    for (int layer = 0; layer < layers; ++layer) {
        float grid = layer == 0 ? 0.07 : (layer == 1 ? 0.093 : (layer == 2 ? 0.081 : 0.105));
        vec2 p = pos.xz + float(layer) * vec2(0.37, 0.19);
        vec2 cell = floor(p / grid);
        ivec2 ci = ivec2(cell) & 4095;
        vec3 h = hash33(uvec3(ci, 53 + layer));
        // Big drops fall faster (terminal velocity).
        float speed = 6.0 + 3.5 * h.y;
        // The streaks are short: rows closer than in style 0 keep as many drops in view.
        const float rowHeight = 1.1;
        float fall = (pos.y + frameTimeCounter * speed) / rowHeight + h.x * 9.0;
        float row = floor(fall);
        vec3 k = hash33(uvec3(ci.x + (int(row) & 1023) * 4096, ci.y, 71 + layer));
        if (k.z > amount * (1.0 + 0.45 * thunderStrength) * squall) continue;
        vec2 delta = p - (cell + 0.15 + 0.7 * k.xy) * grid;
        if (abs(dot(delta, sheetPerp)) > hit) continue;
        // The blur of the drop during 1/30 s, uniform along its length, soft ends.
        float len = speed / 30.0 / rowHeight;
        float y = (fract(fall) - (1.0 - len) * fract(k.y * 7.3)) / len;
        if (y <= 0.0 || y >= 1.0) continue;
        float body = smoothstep(0.0, 0.1, y) * (1.0 - smoothstep(0.9, 1.0, y));
        float radius = 0.0008 + 0.0012 * h.y;
        float w = max(radius, 0.7 * pixel);
        float profile = 1.0 - smoothstep(0.45 * w, w, abs(dot(delta, sheetDir)));
        // Thinner than about half a pixel, the streak keeps its width and fades in proportion.
        coverage += profile * body * saturate(2.5 * radius / w) * (0.7 + 0.3 * k.x);
    }
    return min(coverage * RAIN_STREAK_OPACITY, 0.85);
}
#else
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
#endif

vec3 ambientAndBlock(vec3 n, vec2 lm) {
    // Cave floor light; under the open night sky the sky is the ambient (NIGHT_STYLE 1).
    float sunY = normalize(mat3(gbufferModelViewInverse) * sunPosition).y;
    vec3 light = skyIrradiance(n) * skylightFalloff(lm.y) + minimumLightSky(lm.y, nightAmount(sunY));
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
    #if LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
    // Realistic lightning: the vanilla column is not drawn (no color, no depth: the sky
    // and the clouds behind it stay what they are); composite draws the channel from
    // lightningBoltPosition (lib/atmosphere/lightning.glsl).
    discard;
    #else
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
    #endif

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
      #if RAIN_STYLE == 1
        // Where the fades below are 0 (most of a sheet lies beyond 11.5 blocks, high up),
        // the drops would be discarded anyway: skip them.
        if (viewDist <= 1.0 || viewDist >= 11.5 || vertexColor.a <= 0.0 || playerPos.y <= sheetSpan.x) discard;
        float drops = rainSlice(playerPos + mod(cameraPosition, 256.0), lean, viewDist, sheetDir);
        // Right in front of the eyes a drop is a blur: let it go. Further than the sheets
        // reach, the far rain of composite takes over (same drops, same light).
        // (vanilla alpha: rain level and a fade towards the edge of the rain area)
        drops *= saturate(vertexColor.a * 1.5) * smoothstep(1.0, 3.0, viewDist) * (1.0 - smoothstep(8.5, 11.5, viewDist));
        // The sheet ends on the top of the block column, a little above the water: fade
        // the drops out over the last stretch, where the rings and droplets take over.
        drops *= smoothstep(0.0, 0.25, playerPos.y - sheetSpan.x);
        if (drops < 0.002) discard;
        {
            float skyVis = skylightFalloff(lmcoord.y);
            vec3 viewDir = playerPos / viewDist;
            vec3 block = blockLighting(lmcoord.x, playerPos, -viewDir, -viewDir);
          #ifdef HAND_LIGHT
            block += handLighting(playerPos, -viewDir);
          #endif
            vec3 L = rainDropLight(viewDir, lightDir, lightColor, skyVis, block);
            // A bolt of lightning freezes every drop in white light.
            L += LIGHTNING_COLOR * lightningFlash(playerPos) * 0.05 * skyVis;
            outColor = vec4(L, drops);
        }
        return;
      #else
        // The fade below is 0 right at the eye: skip the drops there.
        if (viewDist <= 1.0 || vertexColor.a <= 0.0) discard;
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
      #endif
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
      #if RAIN_STYLE == 1
    if (rainTexel > 0.0) {
        // Same light as the drops above; the streaks of the texture stay faint.
        vec3 viewDir = normalize(playerPos);
        float skyVis = skylightFalloff(lmcoord.y);
        vec3 water = rainDropLight(viewDir, lightDir, lightColor, skyVis, blockLighting(lmcoord.x, playerPos, -viewDir, -viewDir))
                   + LIGHTNING_COLOR * lightningFlash(playerPos) * 0.05 * skyVis;
        vec3 snow = srgbToLinear(albedo.rgb) * (skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skyVis + lightColor * 0.15);
        float opacity = albedo.a * mix(0.35, 0.25 * RAIN_STREAK_OPACITY / 0.7, rainTexel);
        outColor = vec4(mix(snow, water, rainTexel), opacity);
        return;
    }
      #else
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
    #endif
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skylightFalloff(lmcoord.y) + lightColor * 0.15;
    outColor = vec4(c * light, albedo.a * 0.35);

  #elif defined PROG_PARTICLES
    if (albedo.a < 0.1) discard;
    #if defined RAIN_SPLASHES || RAIN_STYLE == 1
    // Vanilla splash sprites (rain bouncing off the ground, fishing, boats...) are flat
    // blue pixels. Shade them as what they are: droplets of clear water that take the
    // light of the sky and glitter towards the sun, the moon and the lamps.
    // RAIN_STYLE 1 does it in every profile: left flat blue they read as paint.
    if (albedo.b > 0.72 && albedo.b < 0.88 && albedo.r < 0.32 && albedo.g > 0.17 && albedo.g < 0.47) {
      #if RAIN_STYLE == 1
        // Lit as the falling drops, translucent, with the blocky pixel-art edge softened
        // (average of the sprite alpha over its 3x3 texels). Where the procedural droplets
        // of composite already bounce off the surfaces, the sprites stay in the background
        // (they still show for fishing lines and boats, which use the same sprite).
        vec2 texel = 1.0 / vec2(textureSize(gtexture, 0));
        float soft = 0.0;
        for (int i = 0; i < 9; ++i) soft += textureLod(gtexture, texcoord + vec2(i % 3 - 1, i / 3 - 1) * texel, 0.0).a;
        soft /= 9.0;
        vec3 toEye = normalize(playerPos);
        float skyVis = skylightFalloff(lmcoord.y);
        vec3 L = rainDropLight(toEye, lightDir, lightColor, skyVis, blockLighting(lmcoord.x, playerPos, -toEye, -toEye));
        #ifdef RAIN_SPLASH_DROPLETS
        float alpha = rainStrength > 0.1 ? 0.15 : 0.35;
        #else
        float alpha = 0.35;
        #endif
        outColor = vec4(L, alpha * soft);
        return;
      #else
        vec3 toEye = normalize(playerPos);
        float glitter = pow(saturate(dot(toEye, lightDir)), 6.0);
        vec3 dropLight = ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord) * 1.6
                       + lightColor * (0.2 + 1.2 * glitter) * skylightFalloff(lmcoord.y);
        outColor = vec4(vec3(0.84, 0.9, 0.96) * dropLight, 0.72);
        return;
      #endif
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
  #if WATER_FLOW_STYLE == 1
    float steep = 0.0;  // steepness of the flow (thin water layer)
  #endif
    if (id == MAT_WATER) {
        // Water is fully shaded in composite (refraction, absorption, reflections).
        alpha = 0.0;
  #if WATER_FLOW_STYLE == 1
        // Flowing water as a liquid moving over the block geometry (lib/water/flow.glsl).
        FlowSurface fs = flowSurface(playerPos + mod(cameraPosition, 256.0), n, normalize(playerPos), length(playerPos),
                                     2.0 / (gbufferProjection[1][1] * viewHeight), fallingWater);
        flow = fs.flow;
        steep = fs.steep;
        if (flow > 0.0) {
            n = fs.normal;
            foam = fs.foam;
        }
  #else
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
  #endif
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
  #if WATER_WAVE_STYLE == 2
            // The pixel is stretched along the view on the water, by 1 / sin(view
            // elevation): the swell is filtered with that anisotropic footprint.
            float sinE = max(abs(playerPos.y) / dist, 0.02);
            vec2 viewXZ = normalize(playerPos.xz + vec2(1e-5, 0.0));
            vec4 swellFp = vec4(viewXZ, dist * pixelAngle, dist * pixelAngle / sinE);
            vec3 wavePos = playerPos + cameraPosition;
    #if WATER_WAVE_PARALLAX > 0
            // Seen from above: where the view ray really meets the swell.
            if (flatN.y > 0.5 && flow <= 0.0)
                wavePos.xz += swellParallax(wavePos.xz, playerPos / dist, swellFp, waveTime(), WATER_WAVE_HEIGHT * waveWeather());
    #endif
            vec3 wn = waterNormal(wavePos, swellFp, footprint, exposed, waterAlpha);
            if (flatN.y > 0.5) {
                // The backs of the waves steeper than the view hide behind the crests:
                // the slope falling away from the eye stays under the view's own slope
                // (soft limit), the crest tops and the faces turned to the eye fill the view.
                vec2 sl = -wn.xz / wn.y;
                float away = -dot(sl, viewXZ);
                float lim = 0.85 * sinE / sqrt(1.0 - sinE * sinE);
                float knee = 0.5 * lim;
                float kept = away <= knee ? away : lim - (lim - knee) * exp(-(away - knee) / (lim - knee));
                sl += viewXZ * (away - kept);
                wn = normalize(vec3(-sl.x, 1.0, -sl.y));
            }
  #else
            vec3 wn = waterNormal(playerPos + cameraPosition, waveFootprint, footprint, exposed, waterAlpha);
  #endif
            // Tilt the face normal by the waves: flowing water keeps its slope.
  #if WATER_WAVE_STYLE == 1
            // At a grazing angle the eye only sees the faces of the waves turned towards
            // it (the others hide behind the crests): the visible slopes are gentler, and
            // the clouds are mirrored as long wobbling shapes rather than broken up.
            wn.xz *= mix(0.45, 1.0, smoothstep(0.03, 0.35, abs(playerPos.y) / dist));
  #endif
  #if WATER_FLOW_STYLE == 1
            // The current carries its own ripples: keep a little of the lake waves on it,
            // so that it still joins the still water around it.
            if (flow > 0.0) wn.xz *= 1.0 - 0.7 * flow;
  #endif
            n = normalize(n + vec3(wn.x, 0.0, wn.z) * sign(flatN.y));
    #if defined RAIN_SPLASHES && RAIN_STYLE == 0
            // Rain drops slapping the water (RAIN_STYLE 1: craters and ring waves in
            // waterNormal, droplets in composite). Nothing is painted on the surface: each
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
  #if WATER_FLOW_STYLE == 1
        if (flow > 0.0) waterAlpha = mix(waterAlpha, fs.rough, flow);
  #else
        waterAlpha = mix(waterAlpha, 0.3, flow);
  #endif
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
  #if WATER_FLOW_STYLE == 1
    // ... and the steepness of the flow in the SSS slot (thin water layer, composite).
    float steepSlot = id == MAT_WATER ? pack2x4(vec2(steep, 0.0)) : 0.0;
    outGbufferB = vec4(encodeNormal(n), pack2x8(smoothness, 0.04), pack2x8(flow, steepSlot));
  #else
    outGbufferB = vec4(encodeNormal(n), pack2x8(smoothness, 0.04), pack2x8(flow, 0.0));
  #endif
  #else
    discard;
  #endif
#endif
}
#endif
