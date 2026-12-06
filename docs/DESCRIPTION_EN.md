<p align="center"><img src="../assets/logo/solstice-logo-stacked.png" alt="Solstice" width="320"></p>

# Solstice Shaders

**A realistic shader pack for Minecraft Java 26.2, built for Iris.**

Solstice aims for natural light rather than a filter: a physically based sky, sunlight that fills a room through a single window, calm water that mirrors a low sun, and nights that are actually dark. Every effect has its own setting, and four profiles cover everything from modest GPUs to path tracing.

## Contents
- [Requirements](#requirements)
- [Features](#features)
  - [Sky and atmosphere](#sky-and-atmosphere)
  - [Clouds and weather](#clouds-and-weather)
  - [Light and shadows](#light-and-shadows)
  - [Water](#water)
  - [Nether and End](#nether-and-end)
  - [Materials and post-processing](#materials-and-post-processing)
  - [Compatibility](#compatibility)
- [Profiles](#profiles)
- [Installation](#installation)
- [Credits](#credits)
- [License](#license)

## Requirements
- Minecraft Java **26.2**
- **Iris 1.11+** with **Sodium**
- An OpenGL-capable GPU. Iris does not support Vulkan on 26.2.

## Features

### Sky and atmosphere
- Physically based sky with Rayleigh, Mie and ozone scattering, natural sunsets and a sky that changes from day to day.
- Moon phases, fine twinkling stars, and a navy night sky. Moonless nights are genuinely dark, and night vision mimics the eye: pale, bluish colours with readable moon shadows.
- Volumetric light: godrays through leaves, morning mist, and thicker fog in the rain.

### Clouds and weather
- Realistic volumetric cumulus with flat bases, cauliflower tops and wispy edges, plus cirrus and cloud shadows.
- Procedural rain with drops that bounce on water and on the ground, wet surfaces and puddles.
- Thin, branching lightning bolts that light up the landscape and the clouds.

### Light and shadows
- Shadows with a penumbra sized to the real sun: sharp at contact, soft further away. Coloured shadows and light shafts through stained glass, and light passing through leaves.
- Sunlight in rooms: the sun patch from a window lights the whole room and picks up the colour of the walls and floor, while the eye adapts to the interior.
- Block lights with the real colour of each source (torch, lantern, soul fire…), flickering flames and held-item light. Coloured lights blend together, but they do not leak through walls; they do pass through the holes of doors and trapdoors.
- Soft, warm torch and lantern light, and caves that stay genuinely dark: the eye never adapts enough to make a cave look like daylight.
- Ambient occlusion (SSAO / GTAO), screen-space GI, and full path tracing on the Ultra profile.

### Water
- Gentle swell with broken reflections, deep dark water, refraction, absorption and colour by biome.
- Caustics, and sharp sun glints that dance on walls and under bridges.
- Translucent, aerated waterfalls and streams that follow the current, with soft foam.
- Underwater view with a deep blue tint, caustics on the seabed, light rays from the surface and Snell's window.

### Nether and End
- **Nether:** deep haze in drifting banks tinted by biome, lava that lights ceilings and walls from below, a drifting crust on lava with glowing cracks, sparks and ash, and heat shimmer.
- **End:** a giant ringed planet in the sky (ring shadows, a Cassini-style gap, a small moon), a deep sky with a nebula and dust lanes, and violet haze over the void.

### Materials and post-processing
- Relief and shine generated from the game's own textures, so no resource pack is needed. Full LabPBR support (normal maps, POM) if you use one.
- TAA, physical bloom, optional lens flares, AgX or ACES tonemapping, auto exposure, depth of field and motion blur.

### Compatibility
- **Distant Horizons** and **Voxy**: distant terrain gets lighting, fog, water and shadows.
- Settings menu in **English** and **French** (French for fr_FR, fr_CA and fr_CH; English for every other language).

## Profiles
| | Performance | Medium | High | Ultra |
|---|---|---|---|---|
| Shadow map | 1024, PCF | 2048, PCF | 2048, realistic | 4096, realistic |
| Volumetric light | screen-space godrays | 8 steps | 12 steps | 20 steps |
| Clouds | flat | realistic, ¼ res | realistic, ½ res | realistic, ½ res, more steps |
| Ambient occlusion | off | SSAO | GTAO | GTAO+ |
| Sunlight in rooms | room light | + sun bounce | + sun bounce, voxel roofs | path tracing |
| Reflections | sky only | water | water + shiny surfaces | all surfaces |
| Coloured lights | off | off | 64 blocks | 96 blocks |

The profiles are not tuned for any specific graphics card. Performance targets modest machines, Medium and High mid-range cards, and Ultra (path tracing) high-end ones. Every effect can also be adjusted by hand, and the **Quick settings** screen gathers the ten settings that matter most.

## Installation
1. Install **Iris 1.11+** and **Sodium** for Minecraft 26.2.
2. Put `Solstice-26.2-IRIS.zip` in `.minecraft/shaderpacks/` **without unzipping it**.
3. In game: Options → Video Settings → Shader Packs → **Solstice**.
4. Pick a profile at the top of the shader settings: **Performance**, **Medium**, **High** or **Ultra**.

## Credits
Solstice is written from scratch. It takes visual inspiration from Photon, Complementary Unbound, Chocapic13, BSL, Bliss, Solas, Super Duper Vanilla and Derivative, studied through gameplay and public screenshots. No code from other packs was used. The scientific references behind each effect are listed in `CREDITS.md`.

## License
All rights reserved, with permissions: play, screenshots, videos and streams (monetized or not), personal modifications, and unmodified inclusion in modpacks that download it from the official page are allowed. Re-uploading, publishing modified versions, reusing the code or logo, and selling it require written permission. See `LICENSE`.
