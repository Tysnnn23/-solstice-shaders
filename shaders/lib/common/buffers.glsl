/*
================================================================================
 Solstice - buffer table. Every colortex used anywhere MUST be documented here.
================================================================================

 buffer     format          res    persistent  role
 ---------  --------------  -----  ----------  ---------------------------------
 colortex0  RGBA16F         full   no          HDR scene color, linear. Written by
                                               deferred lighting, then every composite.
 colortex1  RGBA16          full   no          G-buffer A (packed 2x8 per channel):
                                               r = albedo.rg, g = albedo.b | material id,
                                               b = blocklight | skylight, a = vanilla AO | flat normal (4+4 oct).
                                               Translucent programs overwrite it (blending off);
                                               water stores its biome water color (vertex tint) as albedo.
 colortex2  RGBA16          full   no          G-buffer B: rg = mapped normal (16-bit octahedral),
                                               b = smoothness | F0, a = emission | (SSS 4 bits + porosity 4 bits).
 colortex3  RGBA16F         full   yes         TAA history (rgb). Texel (0,0).a stores the
                                               auto-exposure value of the previous frame, texel (1,0).a
                                               the DOF autofocus (2 + 1/distance, DOF_FOCUS_MODE 1),
                                               texels (2,0)..(10,0).a the room estimate of the indoor
                                               light (lib/lighting/indoor.glsl). 1 elsewhere.
 colortex4  RGBA16F         full   no          Sky data written by `prepare`: sky-view LUT in the
                                               bottom-left SKY_LUT_W x SKY_LUT_H texels, then one row of
                                               per-frame constants (sun/moon/ambient colors), see sky.glsl.
 colortex5  RGBA16F         half   no          Half-resolution scratch: ambient occlusion (deferred),
                                               then volumetric fog rgb = in-scatter (+ the patch of sunlight mirrored by
                                               a glossy floor, REFLECTED_SUNBEAMS), a = transmittance (composite).
                                               DOF: colour * w, w (composite3, mip-mapped by composite4), then the
                                               blurred own layer (composite4).
 colortex6  RGBA16F         full   no          Forward-lit translucents (glass, particles, weather), premultiplied
                                               alpha, cleared to 0 each frame.
 colortex7  RGBA16F         half   no          Volumetric clouds: rgb = in-scatter, a = transmittance.
                                               DOF: near field, premultiplied (composite4).
 colortex8  R11F_G11F_B10F  full   no          Bloom tile atlas (built from colortex0 mip levels).
 colortex9  RGBA16F         full   no          Rain and snow (gbuffers_weather), premultiplied alpha, cleared to 0
                                               each frame. Apart from colortex6: the weather writes no depth, so it
                                               is laid over the picture after the clouds and the fog.
                                               DOF (half res, after composite2): r = signed CoC, g = near-field
                                               radius, b = near-field mask (composite3, mip-mapped by composite4).
                                               Bloom (1/4 res, composite9): rgb = weighted average of the
                                               coarse bloom levels, read by final.
 colortex10 RGBA16F         half   yes         Path tracing (deferred1, PATH_TRACING): rgb = accumulated
                                               indirect irradiance, a = number of frames accumulated.
                                               Without path tracing, SUN_BOUNCE: rgb = accumulated sun bounce
                                               (reflective shadow map), a = frames accumulated.
 colortex11 RGBA16F         half   yes         Path tracing / sun bounce data: r = linear depth, gb = flat normal
                                               (octahedral), a = weight of the result (0 outside the voxel
                                               volume, or beyond the shadow map for the sun bounce).
 colortex12 RGBA16F         half   yes         Ray-traced block light (RT_BLOCKLIGHT): r = visible share accumulated,
                                               g = share of frames with a light in reach.
                                               Light variant (BLOCKLIGHT_SHADOWS, without path tracing): rgb = light
                                               let through (tinted by glass) x share of frames with a light in reach,
                                               a = that share (lib/lighting/block_shadows.glsl).
 colortex13 RGBA32F         1/8    no          Local exposure (LOCAL_EXPOSURE, lib/post/local_exposure.glsl),
                                               own size: size.buffer.colortex13 = 0.125 0.125. composite10
                                               (8x8 pixels per texel): r = mean EV, g = mean EV^2,
                                               b = bright share (sky-lit), a = mean bright share x EV;
                                               composite11: horizontal blur; composite12: rg = guided-filter
                                               coefficients a, b, b = bright mean EV, a = area weight, read
                                               by final. 32-bit floats on purpose:
                                               the variance is mean(EV^2) - mean(EV)^2 with EV up to ~12,
                                               half floats (ulp 0.06 at 64) would leave it noisy. The
                                               buffer is 1/64 of the screen (0.5 MB at 1080p).
 colortex14 RGBA16F         half   yes         Screen-space GI (deferred1, SSGI): rgb = accumulated indirect irradiance
                                               (divided by pi), a = accumulated share of the hemisphere taken by
                                               surfaces beyond the reach of the AO. Frame count in colortex10.a,
                                               depth and normal in colortex11 (same history).

 Shadow buffers (shadow pass, shadowMapResolution, see lib/programs/shadow.glsl):
 shadowcolor0 RGBA8  (default) rgb = transmittance of the closest translucent caster,
                               a = 1 glass-like caster, 0 water. Cleared to white.
 shadowcolor1 RGBA8  (default) SUN_BOUNCE: rgb = sqrt(linear albedo * cover) of the opaque caster,
                               a = its normal (encodeNormalByte). Cleared to white, read only
                               where shadowtex1 holds a caster.

 The half-resolution passes use `scale.<pass> = 0.5` and recompute their uv from
 gl_FragCoord, so they stay correct even if the scale directive were ignored.
 colortex13 is the only buffer with its own size: its passes (composite10-12) render at
 that size (Iris sets the viewport from the draw buffer), and every read goes through uv.

 Composite pass map: composite (volumetric light), composite1 (clouds), composite2 (main:
 water, glass, reflections, rain), composite3-5 (DOF), composite6 (TAA, eye adaptation),
 composite7 (motion blur), composite8-9 (bloom), composite10-12 (local exposure), final.
================================================================================
*/

/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA16;
const int colortex2Format = RGBA16;
const int colortex3Format = RGBA16F;
const int colortex4Format = RGBA16F;
const int colortex5Format = RGBA16F;
const int colortex6Format = RGBA16F;
const int colortex7Format = RGBA16F;
const int colortex8Format = R11F_G11F_B10F;
const int colortex9Format = RGBA16F;
const int colortex10Format = RGBA16F;
const int colortex11Format = RGBA16F;
const int colortex12Format = RGBA16F;
const int colortex13Format = RGBA32F;
const int colortex14Format = RGBA16F;

const bool colortex0Clear = false;
const bool colortex1Clear = true;
const vec4 colortex1ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex2Clear = true;
const vec4 colortex2ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex3Clear = false;
const bool colortex4Clear = false;
const bool colortex5Clear = false;
const bool colortex6Clear = true;
const vec4 colortex6ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex7Clear = false;
const bool colortex8Clear = false;
const bool colortex9Clear = true;
const vec4 colortex9ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
const bool colortex10Clear = false;
const bool colortex11Clear = false;
const bool colortex12Clear = false;
const bool colortex13Clear = false;
const bool colortex14Clear = false;
*/

// Sky LUT layout inside colortex4 (texels).
#define SKY_LUT_W 256
#define SKY_LUT_H 128
#define SKY_CONST_ROW SKY_LUT_H

// Indices of the constants row.
#define SKYC_SUN        0  // sun illuminance reaching the player (rgb)
#define SKYC_MOON       1  // moon illuminance reaching the player (rgb), includes phase
#define SKYC_LIGHT      2  // illuminance of the shadow-casting light (sun or moon), faded at the horizon
#define SKYC_SH0        3  // sky irradiance, SH L1 coefficient 0 (rgb), already convolved
#define SKYC_SH1        4
#define SKYC_SH2        5
#define SKYC_SH3        6
#define SKYC_FOG        7  // average horizon sky radiance, used for distance fog
#define SKYC_ZENITH     8  // zenith sky radiance
#define SKYC_COUNT      9
