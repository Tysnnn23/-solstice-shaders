// =============================================================================
//  Solstice - every user option lives here (Iris builds the menu from this file).
//  Defaults = "High" profile. Value lists in comments become sliders/cycles.
// =============================================================================
#ifndef SOLSTICE_SETTINGS
#define SOLSTICE_SETTINGS

#define SOLSTICE_VERSION 1

// ---------------------------------------------------------------- Lighting
#define BLOCKLIGHT_INTENSITY 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0]
#define BLOCKLIGHT_TEMP 2300 // [1800 2000 2300 2700 3000 3500 4000 5000]
#define BLOCKLIGHT_FALLOFF 1.0 // [0.5 0.75 1.0 1.5 2.0]
#define EMISSION_STRENGTH 4.0 // [1.0 2.0 3.0 4.0 6.0 8.0]
// Look of the block light (lib/lighting/lighting.glsl, blocklight.glsl, emitters.glsl):
// 0 = classic (vanilla level -> soft curve, glowing blocks follow the eye halfway),
// 1 = realistic (windowed inverse square with a short bounced tail, faces turned away
// from the lamp darker, white-hot centers, lamp blocks keep their texture),
// 2 = soft (the realistic light with a wide source and a long gentle tail: moderate warm
// pools without a hot core, warm-yellow flames, softly glowing flames and furnaces).
#define BLOCKLIGHT_STYLE 2 // [0 1 2]
// Realistic and soft styles: soft light bounced around the lamps (0 = direct light only).
#define BLOCKLIGHT_BOUNCE 1.0 // [0.0 0.5 1.0 1.5 2.0]
// Realistic and soft styles: color saturation of the block light (1 = pure color temperature).
#define BLOCKLIGHT_SATURATION 1.0 // [0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2]
// Realistic and soft styles, colored lights (High, Ultra): probes in the light volume find how far
// the lamp really is (0 = off: diamond-shaped pools of vanilla light, smooth everywhere;
// 1 = rounder pools, a few dark patches in rough caves; 2 = also the exact direction of
// the lamp, more patches where several lights meet). Off by default.
#define BLOCKLIGHT_PROBES 0 // [0 1 2]
#define MIN_LIGHT 1.0 // [0.0 0.5 1.0 2.0 4.0]
// Caves (lib/programs/composite_taa.glsl, lib/lighting/lighting.glsl): 0 = classic (the
// eye adaptation lifts a dark cave or a lamp-lit room almost to daylight), 1 = dark caves
// (the adaptation falls short in the dark, as the eye's does: unlit caves stay near
// black, lamps make warm pools in a dark space; outdoors at night is left to NIGHT_STYLE).
#define CAVE_STYLE 1 // [0 1]
// Dark caves (CAVE_STYLE 1): how far the eye adaptation falls short in the dark
// (each step of 0.5 = one stop darker caves and lamp-lit rooms).
#define CAVE_DARKNESS 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
#define VANILLA_AO 0.85 // [0.0 0.25 0.5 0.75 0.85 1.0]
#define COLORED_LIGHTS
#define COLORED_LIGHTS_RANGE 0 // [0 1]
#define DIRECTIONAL_BLOCKLIGHT 0.5 // [0.0 0.25 0.5 0.75 1.0]
// Walls stop the block light (needs COLORED_LIGHTS): vanilla light that leaves a room by
// a door, a window or a slab gap and turns back no longer lights the outer walls.
#define BLOCKLIGHT_OCCLUSION
// Light levels lost when that light turns around a corner (more = darker outer walls).
#define BLOCKLIGHT_TURN_LOSS 10 // [3 4 6 8 10 15]
// Closed doors and trapdoors with see-through openings (oak, jungle, acacia, iron doors...)
// let part of the block light through (needs COLORED_LIGHTS); off = every closed door
// stops it.
#define DOOR_LIGHT
// Light levels lost through those openings (more = less light on the other side).
#define DOOR_LIGHT_LOSS 5 // [2 3 4 5 6 7 8]
#define BLOCKLIGHT_FLICKER 0.06 // [0.0 0.03 0.06 0.1 0.15]
#define HAND_LIGHT
#define HAND_LIGHT_INTENSITY 1.0 // [0.5 0.75 1.0 1.5 2.0]
#define HAND_LIGHT_SHADOWS
#define ENTITY_LIGHTS
// Path-traced global illumination (needs COLORED_LIGHTS: rays travel through its voxel volume).
//#define PATH_TRACING
#define PT_STEPS 32 // [16 24 32 48 64]
#define PT_BOUNCE 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
#define PT_RAYS 1 // [1 2]
#define PT_MOTION_FILTER
// Ray-traced reflections (needs COLORED_LIGHTS): what screen-space reflections miss is
// traced through the voxel volume, with the real block textures.
//#define RT_REFLECTIONS
#define RT_STEPS 48 // [24 32 48 64 96]
// Off = light mode: rays only for water, glass and smooth surfaces.
#define RT_ROUGH_REFLECTIONS
// Ray-traced shadows of the block light (needs PATH_TRACING): every surface casts a ray
// towards the torches and lamps around it.
//#define RT_BLOCKLIGHT
// Shadows of the torches, lanterns and lamps without path tracing (needs COLORED_LIGHTS):
// one ray per (half-resolution) pixel and frame towards one of the lights around, soft
// shadows averaged over frames. RT_BLOCKLIGHT replaces it while PATH_TRACING is on.
#define BLOCKLIGHT_SHADOWS
// Share of the block light a shadow takes away (the rest stands for the light bounced
// by the room).
#define BLOCKLIGHT_SHADOW_STRENGTH 0.7 // [0.5 0.6 0.7 0.8 0.9 1.0]
// Sunlight bounced by sunlit surfaces under cover (a patch of sun through a window, the
// floor of a cave mouth) lights the room around them: reflective shadow map, without
// path tracing (which already bounces the sun). Needs SHADOWS.
#define SUN_BOUNCE
#define SUN_BOUNCE_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0 3.0]
// Points of the shadow map gathered per (half-resolution) pixel and frame.
#define SUN_BOUNCE_SAMPLES 12 // [6 8 12 16 24]
// Daylight indoors (lib/lighting/indoor.glsl): under a roof the sky light fades the way
// it does through real windows, much faster than the vanilla light, so the patch of sun
// and its bounce carry the room. Roof test in the voxel volume with COLORED_LIGHTS, else
// the covered surfaces around the eye while it is in a room (not a dense forest). Path
// tracing finds it by itself.
#define INDOOR_SKY
// The room lights itself (needs INDOOR_SKY): the light that comes in through the openings
// (sky near the horizon, sunlit ground, sun bounce) is sent around by the walls, tinted by
// their color: warm in a plank room, neutral in a white one. Adapts in about a second,
// like the eyes, to the surfaces in view.
#define INDOOR_BOUNCE
// Screen-space global illumination (lib/lighting/ssgi.glsl): the surfaces in view light
// each other with their own colour (a sunlit red wall tints the floor, a lamp-lit wall
// warms the room). Takes over from the room light and the sun bounce where it sees the
// surroundings. Without path tracing, which already does it.
#define SSGI
#define SSGI_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
// Reach of the light (blocks).
#define SSGI_RADIUS 6.0 // [3.0 4.0 6.0 8.0 12.0]
// Directions (slices) and depth samples per slice side, per half-resolution pixel and frame.
#define SSGI_SLICES 2 // [1 2 3 4]
#define SSGI_STEPS 8 // [4 6 8 12 16]

// ---------------------------------------------------------------- Shadows & occlusion
#define SHADOWS
const int shadowMapResolution = 2048; // [1024 1536 2048 3072 4096]
const float shadowDistance = 160.0; // [64.0 96.0 128.0 160.0 192.0 224.0 256.0]
#define SHADOW_FILTER 2 // [0 1 2]
#define SHADOW_SAMPLES 12 // [4 8 12 16 24 32]
#define SHADOW_SOFTNESS 1.0 // [0.25 0.5 1.0 1.5 2.0 3.0]
#define COLORED_SHADOWS
#define SSS_STRENGTH 1.0 // [0.0 0.5 1.0 1.5 2.0]
#define CONTACT_SHADOWS
#define AO_MODE 2 // [0 1 2 3]
#define AO_STRENGTH 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
#define AO_RADIUS 1.5 // [0.75 1.0 1.5 2.0 3.0]
// Broad sky occlusion under foliage and roofs, read from the shadow map (needs AO_MODE > 0).
#define CANOPY_SHADE

// ---------------------------------------------------------------- Volumetrics
#define VOLUMETRIC_LIGHT
#define VL_STEPS 12 // [6 8 12 16 20 24 32]
#define VL_DENSITY 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define VL_MORNING_FOG 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0]
#define SCREEN_GODRAYS
#define GODRAY_STRENGTH 1.5 // [0.5 0.75 1.0 1.5 2.0 3.0 4.0]
#define UNDERWATER_RAYS
// View with the camera under water. 0 = classic (1.12). 1 = deep: daylight fades with the
// depth of the eye and along the view (red first: dark blue towards the depths, bright
// towards the surface), the floor takes the color of the water above it, the sun comes
// down in bright shafts that drift with the waves (screen-space version without
// VOLUMETRIC_LIGHT), Snell's window shows the sky and the clouds overhead, the surface
// around it mirrors the depths.
#define UNDERWATER_STYLE 1 // [0 1]
// Visibility under water (UNDERWATER_STYLE 1): density of the water seen from inside.
#define UNDERWATER_FOG 0.75 // [0.5 0.75 1.0 1.25 1.5 2.0 3.0]
// Brightness of the sun shafts under water (UNDERWATER_STYLE 1).
#define UNDERWATER_RAY_STRENGTH 2.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0]
// Dust in the air of a room by day: the sunbeams of the windows show. Needs VOLUMETRIC_LIGHT.
#define INDOOR_SHAFTS
#define INDOOR_DUST 1.0 // [0.5 1.0 1.5 2.0 3.0]
// Brighter sunbeams in rooms (needs INDOOR_SHAFTS): the dust scatters mostly forward (the
// room behind it is barely dimmed, no grey veil), a little always, more when the sun is
// low (long golden beams) and in humid air (after the rain, morning mist). The steps of
// the volumetric light gather in the room. Off: the 1.11 indoor dust.
#define INDOOR_BEAMS
// Sunlight mirrored by a glossy floor (polished stone, LabPBR, metal, water) sends a
// second, weaker beam into the room and a patch of light on the walls and the ceiling
// (needs INDOOR_SHAFTS). Off-screen mirrors are found in the voxel volume of COLORED_LIGHTS.
#define REFLECTED_SUNBEAMS
// Glow around torches, lanterns and lamps in rain, fog and under water: the volumetric
// light scatters the block light of the colored lights (needs VOLUMETRIC_LIGHT, COLORED_LIGHTS
// and FOG_BLOCKLIGHT). Almost nothing in clear air.
#define VL_LAMP_HALOS
// Cheap halo for any profile: the wide bloom grows with the rain, the fog or the water in
// front of the lights, at night and in the dark (needs BLOOM).
#define FOG_BLOOM_HALOS
#define LAMP_HALO_STRENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0 3.0]

// ---------------------------------------------------------------- Water & reflections
#define WATER_WAVES
// 0 = classic (long regular swells), 1 = natural (swell + choppy ripples in gusty patches),
// 2 = gentle swell (smooth rolling waves about a block long, reflection-driven contrast).
#define WATER_WAVE_STYLE 2 // [0 1 2]
// Gentle swell only: steps of the parallax march through the waves (0 = off). Seen at a
// grazing angle the crests hide the backs of the waves behind them.
#define WATER_WAVE_PARALLAX 8 // [0 4 8 12]
#define WATER_WAVE_HEIGHT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]
#define WATER_WAVE_SPEED 1.0 // [0.5 0.75 1.0 1.5 2.0]
#define WATER_OCTAVES 6 // [3 4 6 8]
#define WATER_REFRACTION 1.0 // [0.0 0.5 1.0 1.5 2.0]
#define WATER_CLARITY 1.0 // [0.5 0.75 1.0 1.5 2.0 3.0]
#define WATER_BIOME_TINT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define WATER_TYPE 1 // [0 1 2 3]
#define WATER_STORM_WAVES
#define WATER_SSS
// Look of the water seen up close. 1 = realistic: the light through the waves only shows
// on waves thick enough to carry it, the water mirrors the same sky and clouds as above
// (twilight colors, clouds as large and as bright as the volumetric ones). 0 = the look
// of 1.10 (bright cyan and white streaks on the waves facing a low sun).
#define WATER_STYLE 1 // [0 1]
// Light the water body scatters back up towards the eye, seen from above. 1 = physical:
// only the backscattered part of the scattering comes back up (about half of the
// scattering of pure water, under 2% of that of particles), so deep water is a dark body
// under the reflection of the sky and shallow water takes its color from the bottom.
// 0 = classic (1.12): all of the scattering, a brighter, milkier body.
#define WATER_BODY_SCATTER 1 // [0 1]
#define WATER_SHORE_FOAM
// Flowing and falling water. 1 = liquid: smooth moving surface with soft streaks along the
// current and foam where it churns, falling sheets of translucent aerated water streaming
// down, no hard planes between blocks of different slopes. 0 = classic (1.14: thin white
// stripes, each block lit by the slope of its face).
#define WATER_FLOW_STYLE 1 // [0 1]
// WATER_FLOW_STYLE 1: amount of white water (foam on the rapids, aeration of the falls).
#define WATER_FLOW_FOAM 1.0 // [0.0 0.5 0.75 1.0 1.5 2.0]
// Mist lying on the water at dawn.
#define WATER_MIST
#define WATER_MIST_DENSITY 1.0 // [0.5 1.0 1.5 2.0 3.0]
#define WATER_CAUSTICS
#define CAUSTICS_STRENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0]
// Sunlight mirrored by the water ripples on the walls, the underside of bridges and piers
// and the hulls of boats next to it, strongest with a low sun (needs COLORED_LIGHTS: the
// water is found in its voxel volume). Strength 1.0 = the Fresnel reflectance of water;
// the default is a little above it, the ambient light of shaded undersides being generous.
#define WATER_REFLECTED_CAUSTICS
#define REFLECTED_CAUSTICS_STRENGTH 1.5 // [0.5 0.75 1.0 1.5 2.0 3.0]
// 0 = soft (1.11/1.12): broad, faint bands from the swell. 1 = sharp: the network of thin
// bright lines and darker cells drawn by the short ripples, moving with them (same mean
// light: the lines carry the light the cells lose).
#define REFLECTED_CAUSTICS_STYLE 1 // [0 1]
#define CLOUD_REFLECTIONS
// Where screen-space reflections miss, the water traces a short ray through the block
// volume of the colored lights: the shore and the trees are mirrored instead of the
// bright sky. Needs COLORED_LIGHTS; RT_REFLECTIONS already does it (with textures).
#define WATER_REFLECTION_OCCLUSION
// The same for glossy blocks (polished stone, metal, ice, puddles) and glass: where
// screen-space reflections miss, a short untextured ray through the block volume mirrors
// what stands there instead of the sky. Needs COLORED_LIGHTS; RT_REFLECTIONS already does it.
#define GLOSSY_REFLECTION_OCCLUSION
// Glossy surfaces mirror the sky only where they can see it: under a roof a polished
// floor mirrors the ceiling, not the bright sky (sky light, ambient occlusion and the
// horizon of the block; with ray-traced reflections, the sky out of the windows).
#define SPECULAR_OCCLUSION
#define SSR_MODE 2 // [0 1 2 3]
// Glass and ice reflect the scene (screen space, then RT_REFLECTIONS) and the sun.
#define GLASS_REFLECTIONS
#define GLASS_REFRACTION
#define SSR_STEPS 20 // [12 16 20 24 32 48]
#define RAIN_PUDDLES
#define PUDDLE_AMOUNT 1.0 // [0.5 1.0 1.5 2.0]
#define RAIN_RIPPLES
#define RAIN_SPLASHES
#define MINI_PUDDLES

// ---------------------------------------------------------------- Materials
#define LABPBR
// LabPBR predefined metals (iron, gold, copper...): their measured reflectance, tinted by
// the albedo, with the darker edge of real metals (F82). Off: the albedo is their F0.
#define LABPBR_METALS
// The sun and the moon mirrored as the small disks they are (sharp glint on smooth blocks,
// glass and puddles). Off: a soft glint three times wider.
#define SUN_DISK_SPECULAR
// Less shimmering of the sun glints on bumpy shiny blocks far away (geometric specular AA).
#define SPECULAR_AA
#define NORMAL_MAPPING
#define NORMAL_MAP_AO 1.0 // [0.0 0.5 1.0]
#define AUTO_MATERIALS
#define AUTO_MATERIAL_STRENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0]
#define POM
#define POM_DEPTH 0.25 // [0.1 0.15 0.2 0.25 0.35 0.5]
#define POM_STEPS 24 // [8 12 16 24 32 48 64]
#define POM_DISTANCE 24 // [12 16 24 32 48 64]
#define WAVING_PLANTS
#define WAVING_SPEED 1.0 // [0.5 0.75 1.0 1.5 2.0]
#define WIND_GUSTS
// Sunlight through leaves and grass is stronger and warmer when the sun is low.
#define FOLIAGE_GLOW
// Snow glitters in the sun.
#define SNOW_SPARKLE
// Sand is wet (darker, shinier) next to water. Needs COLORED_LIGHTS (voxel volume).
#define WET_SHORE
#define AMBIENT_LIFE
// Fireflies on clear nights (part of AMBIENT_LIFE). Off by default.
//#define FIREFLIES
#define DAY_GRADE
#define LENS_WATER
// Depth of field: out-of-focus blur around the point looked at.
//#define DOF
// Lens aperture (blocks): size of the blur. 0.10 matches the old default at FOV 70.
#define DOF_APERTURE 0.10 // [0.03 0.05 0.07 0.10 0.15 0.20 0.30]
// Largest blur radius, as a fraction of the screen height.
#define DOF_MAX_BLUR 0.016 // [0.008 0.012 0.016 0.024 0.032]
// Focus: 0 = Iris (centre of the screen), 1 = area autofocus, 2 = manual distance.
#define DOF_FOCUS_MODE 1 // [0 1 2]
// Manual focus distance (blocks), DOF_FOCUS_MODE 2.
#define DOF_FOCUS_DIST 8 // [1 2 3 4 6 8 12 16 24 32 48 64 128 256]
// Autofocus reaction time (seconds), DOF_FOCUS_MODE 1.
#define DOF_FOCUS_SPEED 0.35 // [0.1 0.2 0.35 0.5 1.0]
// Half-life (seconds) of the Iris centre depth smoothing, DOF_FOCUS_MODE 0.
const float centerDepthHalflife = 1.5; // [0.5 1.0 1.5 2.0 3.0 5.0]
// Largest number of taps per (half-resolution) pixel of the blur.
#define DOF_SAMPLES 32 // [16 24 32 48 64]
// Motion blur along the camera movement.
//#define MOTION_BLUR
#define MOTION_BLUR_STRENGTH 1.0 // [0.5 0.75 1.0 1.5 2.0]
// In-game hours puddles take to dry up once the rain is over (0 = as fast as the ground).
#define PUDDLE_DRY_TIME 6 // [0 1 2 4 6 12 24 48]

// ---------------------------------------------------------------- Atmosphere
const float sunPathRotation = -35.0; // [-60.0 -50.0 -40.0 -35.0 -30.0 -20.0 -10.0 0.0 10.0 20.0 30.0 40.0]
#define SUN_SIZE 1.0 // [0.5 0.75 1.0 1.5 2.0 3.0]
#define STARS
#define STAR_AMOUNT 1.0 // [0.5 1.0 1.5 2.0 3.0]
#define NIGHT_SKY
#define AURORA 1 // [0 1 2]
#define SUN_GLARE 1.0 // [0.0 0.5 1.0 1.5 2.0]
#define TWILIGHT_COLORS 1.0 // [0.0 0.5 1.0 1.5]
// Saturation of the clear day sky as seen (1.0 = the physical colour, greyed by the display transform).
#define SKY_SATURATION 1.3 // [1.0 1.1 1.2 1.3 1.4 1.5 1.6]
// Wide soft glow around the sun (scattering in the eye and the haze), on top of the bloom.
#define SUN_HALO
// Moonlight and the moonlit sky lean blue-grey, as the dark-adapted eye sees them (off: the physical, slightly warm moonlight).
#define COOL_MOONLIGHT
// Look of the night. 0 = classic (1.12). 1 = realistic night: the dark-adapted eye sees the
// moonlit world in a cool light with faded hues, its shadows navy and the lamps warm (mesopic model,
// Thompson et al. 2002), deep blue sky darker than the moonlit ground, crisp moon with a glow
// and a wide aureole, fine stars that fade under a bright moon, dark new-moon nights.
#define NIGHT_STYLE 1 // [0 1]
// Brightness of the night as the eye adapts to it (NIGHT_STYLE 1).
#define NIGHT_BRIGHTNESS 1.0 // [0.5 0.7 0.85 1.0 1.2 1.4 1.7 2.0]
// Brightness of the moonlight and the moonlit sky (NIGHT_STYLE 1).
#define MOON_BRIGHTNESS 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
// Contrast of the night: depth of the moon shadows and of the dark parts (NIGHT_STYLE 1).
#define NIGHT_CONTRAST 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5 2.0]
// Blue of the night: navy shadows and night sky, as in a night picture (NIGHT_STYLE 1).
#define NIGHT_TINT 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5]
#define RAINBOW
#define FOG_DENSITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define BORDER_FOG
// Far terrain of Distant Horizons or Voxy, when one of them is installed.
#define LOD_TERRAIN
// The far terrain shadows itself (ray marched in its depth buffer).
#define LOD_SHADOWS
//#define VANILLA_CLOUDS

// ---------------------------------------------------------------- Clouds & weather
#define VOLUMETRIC_CLOUDS
#define CLOUD_QUALITY 2 // [1 2 3]
#define CLOUD_COVERAGE 0.45 // [0.2 0.3 0.4 0.45 0.5 0.6 0.7 0.8]
#define CLOUD_DAILY_CHANGE 1.0 // [0.0 0.5 1.0]
#define CLOUD_ALTITUDE 320 // [192 256 320 400 512]
#define CLOUD_THICKNESS 220 // [120 160 220 300]
#define CLOUD_SPEED 1.0 // [0.0 0.5 1.0 2.0 4.0]
#define CIRRUS
#define CIRRUS_AMOUNT 0.5 // [0.0 0.25 0.5 0.75 1.0]
#define CLOUD_SHADOWS
// Look of the volumetric clouds. 0 = classic soft clouds, 1 = detailed (1.10), 2 = realistic:
// cloud kinds (flat stratocumulus to towering cumulus), sharp flat bases, cauliflower
// tops with self-shadowed lumps, torn wispy rims, silver lining against the sun.
#define CLOUD_STYLE 2 // [0 1 2]
//#define ALTOCUMULUS
#define ALTOCUMULUS_AMOUNT 0.5 // [0.25 0.5 0.75 1.0]
#define LIGHTNING_FLASH
// Lightning inside the clouds during thunderstorms.
#define STORM_LIGHTNING
// Look of the lightning. 0 = classic (1.12: the vanilla bolt as a glowing column, the
// scene lit from above), 1 = realistic: a thin, jagged, branched channel with a violet
// glow and a halo in the rain, return strokes, the landscape lit from the bolt.
#define LIGHTNING_STYLE 1 // [0 1]
// Realistic lightning flickers with its return strokes, a few hundredths of a second
// apart. Off: one soft flash instead (players sensitive to flashing lights).
#define LIGHTNING_FLICKER
// Realistic lightning: brightness of the channel, and of the light it throws on the
// landscape, the clouds and the rain (0 = no flash at all).
#define LIGHTNING_BOLT_BRIGHTNESS 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0]
#define LIGHTNING_FLASH_STRENGTH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]
// Realistic lightning: pieces of the channel (16, 24 or 32), and the screen-space
// shadows of its flash from level 2.
#define LIGHTNING_DETAIL 2 // [1 2 3]
// Curtains of rain in the distance.
#define RAIN_DEPTH
#define REALISTIC_RAIN
#define RAIN_AMOUNT 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define RAIN_WIND 1.0 // [0.0 0.5 1.0 1.5 2.0]
// Look of the rain. 0 = bright streaks and short splashes of 1.9 (kept for players who
// liked them), 1 = physically lit drops: thin translucent streaks, ring waves on the
// water and in puddles.
#define RAIN_STYLE 1 // [0 1]
// Opacity of one falling drop (RAIN_STYLE 1).
#define RAIN_STREAK_OPACITY 0.7 // [0.2 0.3 0.4 0.5 0.6 0.7 0.8 1.0]
// Droplets thrown up where the drops land on water and wet ground (RAIN_STYLE 1).
#define RAIN_SPLASH_DROPLETS

// ---------------------------------------------------------------- Nether & End
// Look of the Nether (lib/atmosphere/dimension_fog.glsl): 0 = classic (1.13 haze),
// 1 = deep (clear air near the eye and dense haze far away, glowing mist over the lava,
// lava lighting the ceilings and walls from below, crusted lava, ash and sparks).
#define NETHER_STYLE 1 // [0 1]
// Deep Nether (NETHER_STYLE 1): density of the far haze (how quickly the cavern fades).
#define NETHER_HAZE_DEPTH 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
// Deep Nether (NETHER_STYLE 1): light the lava sends up on ceilings, walls and haze.
#define NETHER_LAVA_LIGHT 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5 2.0]
#define NETHER_FOG_DENSITY 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define NETHER_LAVA_GLOW 1.0 // [0.0 0.5 1.0 1.5 2.0]
#define NETHER_SMOKE
#define NETHER_EMBERS
#define HEAT_HAZE
#define HEAT_HAZE_STRENGTH 1.0 // [0.5 1.0 1.5 2.0 3.0]
#define DRAGON_DEATH_FX
#define DRAGON_RAY_STRENGTH 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define END_FOG_DENSITY 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define END_NEBULA 1.0 // [0.0 0.5 1.0 1.5 2.0]
#define END_FLASH
// Look of the End. 0 = the End of 1.13, 1 = deep sky: richer nebula with dust lanes, fine
// stars, haze layers fading into a dark void, island lit by the sky above it.
#define END_STYLE 1 // [0 1]
// A ringed gas giant in the End sky.
#define END_PLANET
#define END_PLANET_SIZE 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0]
#define END_PLANET_RINGS
// 0 = ochre (Saturn), 1 = violet, 2 = teal.
#define END_PLANET_COLOR 0 // [0 1 2]
#define FOG_BLOCKLIGHT

// ---------------------------------------------------------------- Post-process
#define BLOOM
#define BLOOM_STRENGTH 1.0 // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
//#define LENS_FLARE
#define LENS_FLARE_STRENGTH 1.0 // [0.5 1.0 1.5 2.0]
#define TAA
#define TAA_SHARPNESS 0.4 // [0.0 0.2 0.4 0.6 0.8 1.0]
#define AUTO_EXPOSURE
#define EXPOSURE_SPEED 1.0 // [0.5 1.0 2.0 4.0]
// In a room by day the eye adapts fully to the room (the patch of sun and the windows stay
// bright). Outdoors, at night and in caves the adaptation stays partial.
#define INDOOR_ADAPTATION
// Local exposure: large bright areas (a window seen from a daylit room, a cave mouth, a
// clearing seen from a forest) are exposed lower than the rest of the picture, like the
// eye; the room keeps its exposure. Edge-aware (no halo along window frames), texture
// contrast kept. See lib/post/local_exposure.glsl.
#define LOCAL_EXPOSURE
#define LOCAL_EXPOSURE_STRENGTH 0.8 // [0.2 0.4 0.6 0.8 1.0]
#define TONEMAP 0 // [0 1]
#define AGX_LOOK 1 // [0 1 2]
#define EXPOSURE_BIAS 0.0 // [-2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0]
#define SATURATION 1.0 // [0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4]
#define CONTRAST 1.0 // [0.8 0.9 1.0 1.1 1.2]
#define WHITE_BALANCE 6500 // [5000 5500 6000 6500 7000 7500 8000]
#define VIGNETTE 0.25 // [0.0 0.1 0.25 0.4 0.6]
#define PURKINJE 0.6 // [0.0 0.3 0.6 0.8 1.0]
// Diagnostic mosaic of the intermediate buffers (see lib/post/debug_view.glsl).
//#define DEBUG_VIEW

// Iris only turns a boolean #define into a menu option (and into a macro usable in
// shaders.properties) when some shader line is exactly "#ifdef NAME" or "#ifndef NAME".
// "#if defined NAME" does not count. Keep one reference per boolean option here:
// tools/validate.py fails if one is missing.
#ifdef COLORED_LIGHTS
#endif
#ifdef PATH_TRACING
#endif
#ifdef RT_REFLECTIONS
#endif
#ifdef GLASS_REFLECTIONS
#endif
#ifdef GLASS_REFRACTION
#endif
#ifdef DOF
#endif
#ifdef MOTION_BLUR
#endif
#ifdef RT_ROUGH_REFLECTIONS
#endif
#ifdef FOLIAGE_GLOW
#endif
#ifdef SNOW_SPARKLE
#endif
#ifdef WET_SHORE
#endif
#ifdef RT_BLOCKLIGHT
#endif
#ifdef WATER_STORM_WAVES
#endif
#ifdef WATER_SSS
#endif
#ifdef WATER_SHORE_FOAM
#endif
#ifdef WATER_MIST
#endif
#ifdef WIND_GUSTS
#endif
#ifdef AMBIENT_LIFE
#endif
#ifdef FIREFLIES
#endif
#ifdef DAY_GRADE
#endif
#ifdef LENS_WATER
#endif
#ifdef HAND_LIGHT_SHADOWS
#endif
#ifdef ENTITY_LIGHTS
#endif
#ifdef NETHER_EMBERS
#endif
#ifdef NIGHT_SKY
#endif
#ifdef RAINBOW
#endif
#ifdef CONTACT_SHADOWS
#endif
#ifdef CANOPY_SHADE
#endif
#ifdef UNDERWATER_RAYS
#endif
#ifdef CLOUD_REFLECTIONS
#endif
#ifdef WATER_REFLECTION_OCCLUSION
#endif
#ifdef GLOSSY_REFLECTION_OCCLUSION
#endif
#ifdef SPECULAR_OCCLUSION
#endif
#ifdef LABPBR_METALS
#endif
#ifdef SUN_DISK_SPECULAR
#endif
#ifdef SPECULAR_AA
#endif
#ifdef POM
#endif
#ifdef REALISTIC_RAIN
#endif
#ifdef HAND_LIGHT
#endif
#ifdef SHADOWS
#endif
#ifdef COLORED_SHADOWS
#endif
#ifdef VOLUMETRIC_LIGHT
#endif
#ifdef SCREEN_GODRAYS
#endif
#ifdef WATER_WAVES
#endif
#ifdef WATER_CAUSTICS
#endif
#ifdef RAIN_PUDDLES
#endif
#ifdef RAIN_RIPPLES
#endif
#ifdef RAIN_SPLASHES
#endif
#ifdef MINI_PUDDLES
#endif
#ifdef DRAGON_DEATH_FX
#endif
#ifdef LABPBR
#endif
#ifdef NORMAL_MAPPING
#endif
#ifdef AUTO_MATERIALS
#endif
#ifdef PT_MOTION_FILTER
#endif
#ifdef WAVING_PLANTS
#endif
#ifdef STARS
#endif
#ifdef BORDER_FOG
#endif
#ifdef LOD_TERRAIN
#endif
#ifdef LOD_SHADOWS
#endif
#ifdef VANILLA_CLOUDS
#endif
#ifdef VOLUMETRIC_CLOUDS
#endif
#ifdef CIRRUS
#endif
#ifdef CLOUD_SHADOWS
#endif
#ifdef LIGHTNING_FLASH
#endif
#ifdef STORM_LIGHTNING
#endif
#ifdef LIGHTNING_FLICKER
#endif
#ifdef RAIN_DEPTH
#endif
#ifdef RAIN_SPLASH_DROPLETS
#endif
#ifdef NETHER_SMOKE
#endif
#ifdef HEAT_HAZE
#endif
#ifdef END_FLASH
#endif
#ifdef END_PLANET
#endif
#ifdef END_PLANET_RINGS
#endif
#ifdef FOG_BLOCKLIGHT
#endif
#ifdef BLOOM
#endif
#ifdef LENS_FLARE
#endif
#ifdef TAA
#endif
#ifdef AUTO_EXPOSURE
#endif
#ifdef DEBUG_VIEW
#endif
#ifdef BLOCKLIGHT_OCCLUSION
#endif
#ifdef DOOR_LIGHT
#endif
#ifdef SUN_HALO
#endif
#ifdef ALTOCUMULUS
#endif
#ifdef COOL_MOONLIGHT
#endif
#ifdef SUN_BOUNCE
#endif
#ifdef INDOOR_SKY
#endif
#ifdef INDOOR_BOUNCE
#endif
#ifdef SSGI
#endif
#ifdef INDOOR_SHAFTS
#endif
#ifdef INDOOR_BEAMS
#endif
#ifdef REFLECTED_SUNBEAMS
#endif
#ifdef VL_LAMP_HALOS
#endif
#ifdef FOG_BLOOM_HALOS
#endif
#ifdef INDOOR_ADAPTATION
#endif
#ifdef LOCAL_EXPOSURE
#endif
#ifdef BLOCKLIGHT_SHADOWS
#endif
#ifdef WATER_REFLECTED_CAUSTICS
#endif

#endif
