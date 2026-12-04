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
#define MIN_LIGHT 1.0 // [0.0 0.5 1.0 2.0 4.0]
#define VANILLA_AO 0.85 // [0.0 0.25 0.5 0.75 0.85 1.0]

// ---------------------------------------------------------------- Materials
#define LABPBR
#define NORMAL_MAPPING
#define NORMAL_MAP_AO 1.0 // [0.0 0.5 1.0]
#define WAVING_PLANTS
#define WAVING_SPEED 1.0 // [0.5 0.75 1.0 1.5 2.0]

// ---------------------------------------------------------------- Atmosphere
const float sunPathRotation = -35.0; // [-60.0 -50.0 -40.0 -35.0 -30.0 -20.0 -10.0 0.0 10.0 20.0 30.0 40.0]
#define SUN_SIZE 1.0 // [0.5 0.75 1.0 1.5 2.0 3.0]
#define STARS
#define STAR_AMOUNT 1.0 // [0.5 1.0 1.5 2.0 3.0]
#define FOG_DENSITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define BORDER_FOG
//#define VANILLA_CLOUDS

// ---------------------------------------------------------------- Post-process
#define TONEMAP 0 // [0 1]
#define AGX_LOOK 1 // [0 1 2]
#define EXPOSURE_BIAS 0.0 // [-2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0]
#define SATURATION 1.0 // [0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4]
#define CONTRAST 1.0 // [0.8 0.9 1.0 1.1 1.2]
#define WHITE_BALANCE 6500 // [5000 5500 6000 6500 7000 7500 8000]
#define VIGNETTE 0.25 // [0.0 0.1 0.25 0.4 0.6]

#endif
