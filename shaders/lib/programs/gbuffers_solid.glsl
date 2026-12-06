// Opaque g-buffer writer: terrain, entities, block entities, hand, lines.
// No lighting here: deferred passes light everything from colortex1/2.
// Variants: PROG_TERRAIN, PROG_ENTITIES, PROG_BLOCK, PROG_HAND, PROG_BASIC.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/taa_jitter.glsl"
#include "/lib/common/waving.glsl"

// Parallax occlusion mapping: terrain only, needs the tangent frame.
#if defined POM && defined NORMAL_MAPPING && defined PROG_TERRAIN
#define USE_POM
#endif
// Materials read from the game's own textures when no PBR resource pack covers the
// block: terrain only.
#if defined AUTO_MATERIALS && defined PROG_TERRAIN
#define USE_AUTO_MAT
#endif
#if defined USE_POM || defined USE_AUTO_MAT
#define USE_SPRITE_BOUNDS
#endif
// End portal effect: block entities in game (the terrain variant only serves the bench).
#if defined PROG_BLOCK || defined PROG_TERRAIN
#define END_PORTAL_FX
#define USE_SCENE_POS
#endif
// Crusted, churning lava (NETHER_STYLE 1, lib/misc/lava_surface.glsl): terrain only.
#if NETHER_STYLE == 1 && defined PROG_TERRAIN
#define USE_LAVA_SURFACE
#include "/lib/misc/lava_surface.glsl"
#endif
// Death of the Ender Dragon: the body burns away (see lib/misc/dragon_death.glsl).
#if defined DRAGON_DEATH_FX && defined PROG_ENTITIES
#define DRAGON_DISSOLVE
#include "/lib/misc/dragon_death.glsl"
#endif

#ifdef VSH
in vec4 mc_Entity;
in vec4 at_tangent;
in vec2 mc_midTexCoord;

uniform int entityId;
uniform int blockEntityId;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 vertexColor;
out vec3 worldNormal;
out vec4 worldTangent;
flat out int materialId;
#ifdef USE_SPRITE_BOUNDS
out vec4 spriteBounds;  // xy = corner of the sprite in the atlas, zw = its size
#endif
#ifdef USE_SCENE_POS
out vec3 scenePos;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((lmcoord - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
    lmcoord.y = skyLightmap(lmcoord.y);
    vertexColor = gl_Color;

    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;

#if defined PROG_TERRAIN
    materialId = int(mc_Entity.x + 0.5);
    if (materialId <= 0 || materialId > 255) materialId = MAT_DEFAULT;
    if (isWaving(materialId)) {
        vec3 playerPos = transformPoint(gbufferModelViewInverse, viewPos);
        float isTop = texcoord.y < mc_midTexCoord.y ? 1.0 : 0.0;
        playerPos += wavingOffset(playerPos + cameraPosition, materialId, isTop);
        viewPos = transformPoint(gbufferModelView, playerPos);
    }
#elif defined PROG_BLOCK
    materialId = blockEntityId > 0 && blockEntityId < 256 ? blockEntityId : MAT_DEFAULT;
#elif defined PROG_ENTITIES
    materialId = entityId > 0 && entityId < 256 ? entityId : MAT_ENTITY;
#elif defined PROG_HAND
    materialId = MAT_HAND;
#else
    materialId = MAT_UNLIT;
#endif

    vec3 viewNormal = normalize(gl_NormalMatrix * gl_Normal);
    worldNormal = mat3(gbufferModelViewInverse) * viewNormal;
    vec3 viewTangent = normalize(gl_NormalMatrix * at_tangent.xyz);
    worldTangent = vec4(mat3(gbufferModelViewInverse) * viewTangent, at_tangent.w < 0.0 ? -1.0 : 1.0);

#ifdef USE_SPRITE_BOUNDS
    vec2 mid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0)).xy;
    vec2 halfSize = abs(texcoord - mid);
    spriteBounds = vec4(mid - halfSize, halfSize * 2.0);
#endif
#ifdef USE_SCENE_POS
    scenePos = transformPoint(gbufferModelViewInverse, viewPos);
#endif

    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    gl_Position.xy += taaClipOffset(frameCounter, viewSize) * gl_Position.w;
}
#endif

#ifdef FSH
#include "/lib/lighting/material.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform vec4 entityColor;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec4 worldTangent;
flat in int materialId;

/* RENDERTARGETS: 1,2 */
layout(location = 0) out vec4 outGbufferA;
layout(location = 1) out vec4 outGbufferB;

#ifdef USE_SCENE_POS
in vec3 scenePos;
#endif

#ifdef END_PORTAL_FX
// End portal / gateway: a window on deep space. Several layers of stars and drifting
// veils, each one further behind the surface, so they slide against each other as the
// camera moves (the vanilla effect, rebuilt procedurally). Returns a linear color.
vec3 endPortalColor(vec3 worldPos, vec3 viewDir, vec3 n) {
    // Coordinates in the plane of the face, and the slope of the view ray through it.
    vec2 uv, slope;
    if (abs(n.y) > 0.5)      { uv = worldPos.xz; slope = viewDir.xz / max(abs(viewDir.y), 0.08); }
    else if (abs(n.x) > 0.5) { uv = worldPos.zy; slope = viewDir.zy / max(abs(viewDir.x), 0.08); }
    else                     { uv = worldPos.xy; slope = viewDir.xy / max(abs(viewDir.z), 0.08); }
    float t = frameTimeCounter;
    vec3 col = vec3(0.004, 0.012, 0.02);
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float depth = 0.35 + fi * 0.55;
        float ang = fi * 2.4 + 0.7;
        mat2 rot = mat2(cos(ang), sin(ang), -sin(ang), cos(ang));
        vec2 p = rot * (uv + slope * depth) * (1.6 + fi * 0.9) + vec2(t * 0.012 * (fi + 1.0), fi * 7.3);
        // Stars: one per cell, a few of them bright.
        vec2 cell = floor(p);
        vec3 h = hash33(uvec3(ivec3(ivec2(cell) + 4096, i + 3)));
        vec2 d = fract(p) - (0.2 + 0.6 * h.xy);
        float star = exp(-dot(d, d) * (220.0 - fi * 20.0)) * (0.3 + 2.5 * h.z * h.z * h.z);
        vec3 hue = mix(vec3(0.15, 0.95, 0.75), vec3(0.45, 0.35, 1.0), fract(h.x * 5.3 + fi * 0.31));
        // Veils between the star layers.
        float veil = valueNoise2(p * 0.35 + fi * 3.1) * valueNoise2(p * 0.8 - t * 0.02);
        col += hue * (star + veil * veil * 0.12) / (1.0 + fi * 0.35);
    }
    return col;
}
#endif

#ifdef USE_SPRITE_BOUNDS
in vec4 spriteBounds;
#endif

#ifdef USE_POM
// Parallax occlusion mapping. LabPBR stores the height in the alpha of the normal
// texture (1 = top of the surface, 0 = deepest). The view ray is marched down through
// the height field inside the sprite, wrapping at its borders.
// viewTs: surface-to-eye direction in tangent space (x along +u, y along +v).
vec2 parallaxCoord(vec2 uv, vec3 viewTs, vec2 dx, vec2 dy, float strength) {
    vec2 local = (uv - spriteBounds.xy) / spriteBounds.zw;
    // One sprite is one block: the offset in sprite units is the offset in blocks.
    vec2 stepUv = -viewTs.xy / max(viewTs.z, 0.15) * (POM_DEPTH * strength / float(POM_STEPS));
    float stepH = 1.0 / float(POM_STEPS);
    float rayH = 1.0;
    float h = textureGrad(normals, uv, dx, dy).a;
    float prevH = h;
    vec2 p = local;
    for (int i = 0; i < POM_STEPS && rayH > h; ++i) {
        prevH = h;
        rayH -= stepH;
        p += stepUv;
        h = textureGrad(normals, spriteBounds.xy + fract(p) * spriteBounds.zw, dx, dy).a;
    }
    // Refine between the last two samples (secant).
    float after = h - rayH;
    float before = prevH - (rayH + stepH);
    p -= stepUv * saturate(after / max(after - before, 1e-5));
    return spriteBounds.xy + fract(p) * spriteBounds.zw;
}
#endif

void main() {
    vec2 coord = texcoord;
#if defined USE_POM || defined USE_AUTO_MAT
    vec2 dx = dFdx(texcoord), dy = dFdy(texcoord);
#endif
#ifdef USE_POM
    {
        float dist = length(scenePos);
        float strength = 1.0 - smoothstep(0.6 * float(POM_DISTANCE), float(POM_DISTANCE), dist);
        bool plant = materialId >= MAT_GRASS && materialId <= MAT_VINE;
        // No height map (alpha = 1, also the default without a resource pack): nothing to do.
        if (strength > 0.0 && !plant && textureGrad(normals, texcoord, dx, dy).a < 0.996) {
            vec3 fn = normalize(worldNormal);
            vec3 t = normalize(worldTangent.xyz - fn * dot(worldTangent.xyz, fn));
            vec3 b = cross(t, fn) * worldTangent.w;
            vec3 v = normalize(-scenePos);
            vec3 viewTs = vec3(dot(v, t), dot(v, b), dot(v, fn));
            if (viewTs.z > 0.0) coord = parallaxCoord(texcoord, viewTs, dx, dy, strength);
        }
    }
    #define SAMPLE_ATLAS(tex) textureGrad(tex, coord, dx, dy)
#else
    #define SAMPLE_ATLAS(tex) texture(tex, coord)
#endif
    vec4 albedo = SAMPLE_ATLAS(gtexture);
#if defined PROG_TERRAIN
    // separateAo: rgb = biome tint, a = vanilla ambient occlusion.
    float vanillaAo = vertexColor.a;
    albedo.rgb *= vertexColor.rgb;
#else
    float vanillaAo = 1.0;
  #ifdef DRAGON_DISSOLVE
    // Dying dragon: the vertex alpha is the progress of the death, not an opacity.
    float dissolveEdge = -1.0;
    if (materialId == MAT_DRAGON && vertexColor.a < 0.999) {
        dissolveEdge = dragonDissolveEdge(texcoord, vertexColor.a);
        if (dissolveEdge < 0.0) discard;
        albedo.rgb *= vertexColor.rgb;
    } else
  #endif
    albedo *= vertexColor;
#endif
#if defined PROG_BASIC
    albedo = vertexColor;
#endif
    if (albedo.a < 0.1) discard;

#if defined PROG_ENTITIES
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#endif

    int id = materialId;
#if defined PROG_ENTITIES
    if (id == MAT_DRAGON) id = MAT_ENTITY;
#endif
    vec3 flatNormal = normalize(worldNormal);
    if (!gl_FrontFacing && id >= MAT_GRASS && id <= MAT_VINE) flatNormal = -flatNormal;
    vec3 normal = flatNormal;
    bool hasNormalMap = false;

#if defined NORMAL_MAPPING && !defined PROG_BASIC
    vec4 nTex = SAMPLE_ATLAS(normals);
    if (nTex.r + nTex.g > 0.01) {
        // Without a resource pack, Iris fills this texture with a flat normal
        // (127, 127, 255, 255): no information, the generated relief may take over.
        hasNormalMap = abs(nTex.r - 0.498) + abs(nTex.g - 0.498) > 0.008 || nTex.b < 0.99 || nTex.a < 0.99;
        vec2 nxy = nTex.rg * 2.0 - 1.0;
        vec3 nTs = vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.0)));
        vec3 t = normalize(worldTangent.xyz - flatNormal * dot(worldTangent.xyz, flatNormal));
        // Iris: at_tangent.w is +1 when +v runs along cross(tangent, normal). LabPBR
        // normals are in the DirectX convention (green points towards +v).
        vec3 b = cross(t, flatNormal) * worldTangent.w;
        vec3 mapped = mat3(t, b, flatNormal) * nTs;
        if (dot(mapped, mapped) > 0.01) normal = normalize(mapped);
        vanillaAo *= mix(1.0, nTex.b, NORMAL_MAP_AO);
    }
#endif

    vec3 albedoLinear = srgbToLinear(albedo.rgb);
#if defined PROG_BASIC
    Material mat = Material(0.0, 0.0, 0.0, 0.0, 0.0);
#else
    vec4 specTex = SAMPLE_ATLAS(specular);
    Material mat = readMaterial(specTex, id, albedo.rgb);
#endif
#ifdef USE_AUTO_MAT
    // No PBR data for this block: the brightness of the texture stands for a height.
    // Each texel becomes a small pillow, its edges leaning towards the darker neighbor
    // (a bevel half a texel wide), and the texels brighter than the ones around them
    // shine a little more than the dark ones (cracks, joints, grain).
    if (!isPlant(id) && !isEmitter(id) && id != MAT_LAVA) {
        vec2 atlasSize = vec2(textureSize(gtexture, 0));
        // Texels smaller than a pixel would only shimmer: the effect fades out before.
        float texelPx = 1.0 / max(max(length(dx * atlasSize), length(dy * atlasSize)), 1e-4);
        float fade = smoothstep(1.0, 3.0, texelPx);
        // A texel with neither normal nor specular data is not covered by a PBR pack.
        bool gloss = !hasLabPbr(specTex), bump = gloss && !hasNormalMap;
        if (fade > 0.0 && (bump || gloss)) {
            vec2 texel = 1.0 / atlasSize;
            // The neighbors stay inside the sprite: its border texels have a flat edge.
            vec2 lo = spriteBounds.xy + 0.5 * texel;
            vec2 hi = spriteBounds.xy + spriteBounds.zw - 0.5 * texel;
            // All five heights from the full-size texture, before the biome tint.
            float texLuma = luminance(textureLod(gtexture, coord, 0.0).rgb);
            float hL = luminance(textureLod(gtexture, clamp(coord - vec2(texel.x, 0.0), lo, hi), 0.0).rgb);
            float hR = luminance(textureLod(gtexture, clamp(coord + vec2(texel.x, 0.0), lo, hi), 0.0).rgb);
            float hD = luminance(textureLod(gtexture, clamp(coord - vec2(0.0, texel.y), lo, hi), 0.0).rgb);
            float hU = luminance(textureLod(gtexture, clamp(coord + vec2(0.0, texel.y), lo, hi), 0.0).rgb);
            float strength = AUTO_MATERIAL_STRENGTH * fade;
            if (bump) {
                // Slope of the height along +u and +v, strongest on the edge of the texel.
                vec2 f = fract(coord * atlasSize) - 0.5;
                vec2 slope = vec2(f.x < 0.0 ? texLuma - hL : hR - texLuma,
                                  f.y < 0.0 ? texLuma - hD : hU - texLuma) * (2.0 * abs(f));
                slope = clamp(slope * (3.0 * strength), -1.0, 1.0);
                vec3 t = normalize(worldTangent.xyz - flatNormal * dot(worldTangent.xyz, flatNormal));
                vec3 b = cross(t, flatNormal) * worldTangent.w;
                vec3 bumped = flatNormal - t * slope.x - b * slope.y;
                if (dot(bumped, bumped) > 0.01) normal = normalize(bumped);
            }
            if (gloss) {
                float relief = texLuma - 0.25 * (hL + hR + hD + hU);
                mat.smoothness = saturate(mat.smoothness * clamp(1.0 + relief * 4.0 * strength, 0.5, 1.6));
            }
        }
    }
#endif
#ifdef USE_LAVA_SURFACE
    if (id == MAT_LAVA_LIGHT) {
        lavaSurface(scenePos + cameraPosition, flatNormal, length(scenePos), albedo.rgb, mat.emission);
        // Molten lava has a faint sheen, the crust none.
        mat.smoothness = mix(0.1, 0.35, saturate(mat.emission * 1.3));
        normal = flatNormal;
    }
#endif
#ifdef END_PORTAL_FX
    if (id == MAT_END_PORTAL) {
        vec3 portal = endPortalColor(scenePos + cameraPosition, normalize(scenePos), flatNormal);
        // Stored as a pure emitter: the g-buffer keeps the hue, the emission the strength.
        float peak = max(maxOf(portal), 1e-4);
        albedo.rgb = linearToSrgb(portal / max(peak, 1.0));
        mat = Material(0.0, 0.04, saturate(0.25 + 0.75 * min(peak, 1.0)), 0.0, 0.0);
        normal = flatNormal;
        vanillaAo = 1.0;
    }
#endif

#ifdef DRAGON_DISSOLVE
    if (dissolveEdge >= 0.0) {
        // The skin chars as the death goes on; the texels about to go glow, white-hot
        // on the very edge of the holes and violet a little further in.
        float progress = 1.0 - vertexColor.a;
        float rim = 1.0 - smoothstep(0.0, 0.05, dissolveEdge);
        float ember = (1.0 - smoothstep(0.0, 0.2, dissolveEdge)) * (0.1 + 0.2 * progress);
        float heat = saturate(rim + ember);
        vec3 hot = mix(vec3(0.55, 0.16, 1.0), vec3(1.0, 0.88, 1.0), rim * rim);
        albedo.rgb = mix(albedo.rgb * mix(1.0, 0.45, smoothstep(0.0, 0.6, progress)), hot, heat);
        mat.emission = max(mat.emission, heat);
        mat.smoothness *= 1.0 - heat;
    }
#endif

    // Lightmap with a tiny dither to avoid banding from the 8-bit storage.
    vec2 lm = lmcoord;

    outGbufferA = vec4(
        pack2x8(albedo.r, albedo.g),
        pack2x8(albedo.b, float(id) / 255.0),
        pack2x8(lm),
        pack2x8(vanillaAo, encodeNormalByte(flatNormal))
    );
    vec2 n = encodeNormal(normal);
    outGbufferB = vec4(
        n,
        pack2x8(mat.smoothness, mat.f0),
        pack2x8(mat.emission, pack2x4(vec2(mat.sss, mat.porosity)))
    );
}
#endif
