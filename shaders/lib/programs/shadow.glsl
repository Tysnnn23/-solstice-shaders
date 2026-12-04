// Shadow pass. One program for every caster; PROG_SHADOW_WATER is the variant used
// for translucent terrain (shadow_water), which writes the light tint to shadowcolor0.
//   shadowtex1 = opaque casters only, shadowtex0 = opaque + translucent.
//   shadowcolor0 rgb = transmittance of the closest translucent caster,
//                a   = 1 for glass-like casters, 0 for water (absorption computed later).
// Cleared to white by Iris, so texels without a translucent caster read as "no tint".
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/waving.glsl"
#include "/lib/lighting/shadow_space.glsl"

#ifdef VSH
in vec4 mc_Entity;
in vec2 mc_midTexCoord;

out vec2 texcoord;
out vec3 tint;
flat out int materialId;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    tint = gl_Color.rgb;
    materialId = int(mc_Entity.x + 0.5);

    vec3 shadowViewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
#ifdef WAVING_PLANTS
    if (isWaving(materialId)) {
        vec3 playerPos = transformPoint(shadowModelViewInverse, shadowViewPos);
        float isTop = texcoord.y < mc_midTexCoord.y ? 1.0 : 0.0;
        playerPos += wavingOffset(playerPos + cameraPosition, materialId, isTop);
        shadowViewPos = transformPoint(shadowModelView, playerPos);
    }
#endif
    vec4 clip = gl_ProjectionMatrix * vec4(shadowViewPos, 1.0);
    clip.xyz = distortShadowClip(clip.xyz);
    gl_Position = clip;
}
#endif

#ifdef FSH
uniform sampler2D gtexture;

in vec2 texcoord;
in vec3 tint;
flat in int materialId;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outShadowColor;

void main() {
    vec4 albedo = texture(gtexture, texcoord);
    albedo.rgb *= tint;
#ifdef PROG_SHADOW_WATER
    if (materialId == MAT_WATER) {
        // Absorption depends on the depth below the surface: resolved at lookup time.
        outShadowColor = vec4(1.0, 1.0, 1.0, 0.0);
        return;
    }
    if (albedo.a < 0.02) discard;
    // Stained glass: transmit the glass color, normalized so a saturated pane stays bright.
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 hue = c / max(maxOf(c), 1e-3);
    vec3 transmit = mix(vec3(1.0), hue, saturate(albedo.a * 1.6)) * (1.0 - 0.35 * albedo.a);
    if (materialId == MAT_TINTED_GLASS) transmit = vec3(0.04);
    outShadowColor = vec4(transmit, 1.0);
#else
    if (albedo.a < 0.1) discard;
    outShadowColor = vec4(1.0);
#endif
}
#endif
