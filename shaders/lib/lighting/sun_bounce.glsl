// Sunlight bounced by sunlit surfaces in enclosed places (SUN_BOUNCE): reflective shadow
// maps (Dachsbacher & Stamminger 2005). Every texel of the shadow map is a surface the
// sun lights; the shadow pass also stores its albedo and normal (shadowcolor1), so it can
// act as a small light that sends back part of the sunlight it received. A receiver
// gathers a few of them around it per frame (deferred_pt.glsl accumulates the frames and
// deferred lighting filters the result like the path-traced light).
//
// Only surfaces under some cover send light: the shadow pass weighs the albedo by the
// vanilla sky light of the surface (0 at full sky light). The open ground outside is
// already part of the sky ambient (the sky irradiance includes the light the ground sends
// back up), and it is the light that would leak through walls into rooms, since a
// reflective shadow map knows nothing of what lies between the two points. What is left
// is the light the ambient misses: the patch of sun through a window, the sunlit floor of
// a cave mouth or under an overhang, the flecks of sun under the trees.
// With the voxel volume of the colored lights (COLORED_LIGHTS), every contributing light is
// also checked for walls in between (a short ray through the voxels).
//
// Units: like skyIrradiance(), irradiance divided by pi.
// Requires: settings, uniforms, math, encoding, noise, materials, shadow_space.glsl,
// shadows.glsl (shadowtex0/1, shadowcolor0), voxel_rt.glsl when USE_VOXEL_RT.
#ifndef SOLSTICE_SUN_BOUNCE
#define SOLSTICE_SUN_BOUNCE

uniform sampler2D shadowcolor1;

// Radius (blocks) of the disk of the shadow map searched around a receiver.
const float SUN_BOUNCE_RADIUS = 7.0;
// Each sample stands for a disk of the shadow map R^2/N blocks wide: the 1/d^2 of a point
// light is softened by that much so close receivers stay bounded (irradiance of a
// Lambertian disk), which also keeps lone close samples from turning into fireflies.
const float SUN_BOUNCE_SOFT = 1.5;
// Light bounced more than once (the room sends part of it around again): a single bounce
// times this. About 1 / (1 - average albedo of a room) for the second and third bounces.
const float SUN_BOUNCE_MULTI = 1.35;

// playerPos: receiver (player space), n: its geometric normal (world), lightDir: towards
// the sun/moon (world), dither/dither2: per-pixel noise in [0,1).
// Returns the bounced irradiance per unit light illuminance (multiply by the light color).
vec3 sunBounce(vec3 playerPos, vec3 n, vec3 lightDir, float dither, float dither2) {
    vec3 sv = transformPoint(shadowModelView, playerPos);
    vec3 nsv = mat3(shadowModelView) * n;
    // Centre of the search disk: half a radius in front of the receiver, seen from the sun.
    // Only what lies in front of a surface can light it.
    vec2 center = sv.xy + nsv.xy * (0.5 * SUN_BOUNCE_RADIUS);
    vec2 toClip = vec2(shadowProjection[0][0], shadowProjection[1][1]);
    float res = float(shadowMapResolution);
    // Shadow-map depth -> shadow view z.
    float zScale = 1.0 / (0.5 * SHADOW_DEPTH_SCALE * shadowProjection[2][2]);
    float zOffset = (0.5 + 0.5 * SHADOW_DEPTH_SCALE * shadowProjection[3][2]) * zScale;
#ifdef USE_VOXEL_RT
    vec3 originVoxel = playerToVoxel(playerPos + n * 0.08);
    bool traceable = insideVoxelVolume(ivec3(floor(originVoxel)));
#endif

    vec3 sum = vec3(0.0);
    float phi = dither * TAU;
    for (int i = 0; i < SUN_BOUNCE_SAMPLES; ++i) {
        // Vogel disk with a per-pixel rotation and radial jitter: even cover of the disk
        // in one frame, different points every frame.
        float r = SUN_BOUNCE_RADIUS * sqrt((float(i) + dither2) / float(SUN_BOUNCE_SAMPLES));
        float theta = float(i) * 2.39996323 + phi;
        vec2 p = center + r * vec2(cos(theta), sin(theta));
        vec2 clip = p * toClip + shadowProjection[3].xy;
        if (max(abs(clip.x), abs(clip.y)) >= 1.0) continue;
        ivec2 texel = ivec2((clip / shadowDistortFactor(clip) * 0.5 + 0.5) * res);
        vec4 data = texelFetch(shadowcolor1, texel, 0);
        // Open-sky surfaces, entities, plain sky: no light sent (weighted to 0).
        if (maxOf(data.rgb) < 0.01) continue;
        float depth = texelFetch(shadowtex1, texel, 0).r;
        if (depth >= 1.0) continue;
        vec3 d = vec3(p, depth * zScale - zOffset) - sv;
        vec3 dw = mat3(shadowModelViewInverse) * d;
        float cosX = dot(n, dw);
        if (cosX <= 0.0) continue;
        vec3 np = decodeNormalByte(data.a);
        float cosP = -dot(np, dw);
        if (cosP <= 0.0 || dot(np, lightDir) <= 0.0) continue;
        float dist2 = dot(dw, dw);
        float g = cosX * cosP / (dist2 * (dist2 + SUN_BOUNCE_SOFT));
        if (g < 1e-5) continue;
        vec3 albedo = data.rgb * data.rgb;
        // Under a translucent caster: tinted by stained glass, skipped under water (the
        // light it sends back would have to cross the water again).
        if (texelFetch(shadowtex0, texel, 0).r < depth - 1e-5) {
            vec4 tint = texelFetch(shadowcolor0, texel, 0);
            if (tint.a < 0.5) continue;
            albedo *= tint.rgb;
        }
#ifdef USE_VOXEL_RT
        // Walls in between (voxel volume of the colored lights).
        if (traceable) {
            vec3 target = playerToVoxel(playerPos + dw + np * 0.08);
            ivec3 cells = abs(ivec3(floor(target)) - ivec3(floor(originVoxel)));
            int steps = cells.x + cells.y + cells.z;
            if (steps > 0) {
                VoxelHit h = traceVoxels(originVoxel, normalize(target - originVoxel), min(steps, 32), 1, fract(dither + float(i) * 0.618034), DOOR_RAY_PASS);
                if (h.hit) continue;
            }
        }
#endif
        sum += albedo * g;
    }
    // Each sample covers pi R^2 / N blocks of the map: E/pi = L/pi * sum(rho A cos cos / (pi d^2)).
    return sum * (SUN_BOUNCE_RADIUS * SUN_BOUNCE_RADIUS / float(SUN_BOUNCE_SAMPLES)) * SUN_BOUNCE_MULTI * SUN_BOUNCE_STRENGTH;
}

#endif
