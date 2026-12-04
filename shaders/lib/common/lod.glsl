// Far terrain drawn beyond the game's render distance by a level-of-detail mod:
// Distant Horizons (Iris runs the dh_* programs) or Voxy (voxy.json, voxy_*.glsl).
// Both write their terrain in the same g-buffer as the game's, but keep their own depth
// buffers and their own projection (their far plane is kilometres away). A pixel belongs
// to them when the game's depth is empty (1.0) and theirs is not.
// Requires: settings, uniforms, math.
#ifndef SOLSTICE_LOD
#define SOLSTICE_LOD

#ifdef LOD_TERRAIN
#if defined DISTANT_HORIZONS
#define USE_LOD
uniform sampler2D dhDepthTex0;      // LOD depth, translucents included
uniform sampler2D dhDepthTex1;      // opaque LODs only (copied when the translucents start)
uniform mat4 dhProjectionInverse;
#define LOD_DEPTH_TRANSLUCENT dhDepthTex0
#define LOD_DEPTH_OPAQUE dhDepthTex1
// The deferred passes run before the translucents: the live buffer is still opaque only,
// and the copy is the one of the frame before.
#define LOD_DEPTH_DEFERRED dhDepthTex0
#define LOD_PROJECTION_INVERSE dhProjectionInverse
#define LOD_MODEL_VIEW_INVERSE gbufferModelViewInverse
#elif defined VOXY
#define USE_LOD
uniform sampler2D vxDepthTexTrans;  // LOD depth, translucents included
uniform sampler2D vxDepthTexOpaque; // opaque LODs only
uniform mat4 vxProjInv;
uniform mat4 vxModelViewInv;
#define LOD_DEPTH_TRANSLUCENT vxDepthTexTrans
#define LOD_DEPTH_OPAQUE vxDepthTexOpaque
#define LOD_DEPTH_DEFERRED vxDepthTexOpaque
#define LOD_PROJECTION_INVERSE vxProjInv
#define LOD_MODEL_VIEW_INVERSE vxModelViewInv
#endif
#endif

#ifdef USE_LOD
// The LOD depth buffers may not have the size of the screen (Voxy can scale them).
float lodFetch(sampler2D tex, vec2 uv) {
    ivec2 size = textureSize(tex, 0);
    return texelFetch(tex, min(ivec2(uv * vec2(size)), size - 1), 0).r;
}
float lodDepth0(vec2 uv)        { return lodFetch(LOD_DEPTH_TRANSLUCENT, uv); }
float lodDepth1(vec2 uv)        { return lodFetch(LOD_DEPTH_OPAQUE, uv); }
float lodDepthDeferred(vec2 uv) { return lodFetch(LOD_DEPTH_DEFERRED, uv); }

// Position relative to the camera (world axes) of a LOD fragment.
vec3 lodScreenToPlayer(vec2 uv, float depth) {
    vec3 viewPos = projectAndDivide(LOD_PROJECTION_INVERSE, vec3(uv, depth) * 2.0 - 1.0);
    return mat3(LOD_MODEL_VIEW_INVERSE) * viewPos + LOD_MODEL_VIEW_INVERSE[3].xyz;
}

// Positive distance along the view axis.
float lodLinearDepth(vec2 uv, float depth) {
    return -projectAndDivide(LOD_PROJECTION_INVERSE, vec3(uv, depth) * 2.0 - 1.0).z;
}
#endif

#endif
