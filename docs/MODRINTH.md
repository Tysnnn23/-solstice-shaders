**Solstice** is a realistic shader pack for Minecraft Java 26.2, built for Iris.

It aims for natural light rather than a filter: a physically based sky, sunlight that fills a room through a single window, calm water that mirrors a low sun, and nights that are actually dark. Every effect has its own setting, and four profiles go from modest GPUs up to path tracing.

---

## ☀️ Sky and atmosphere
- Physically based sky (Rayleigh, Mie and ozone scattering), natural sunsets, a sky that changes every day
- Moon phases, fine twinkling stars, a deep navy night sky
- Moonless nights that are really dark, with eye-like night vision
- Godrays through leaves, morning mist, thicker fog in the rain

## ☁️ Clouds and weather
- Volumetric cumulus with flat bases, cauliflower tops and wispy edges
- Cirrus clouds and cloud shadows
- Procedural rain, drops bouncing on water and ground, wet surfaces and puddles
- Thin branching lightning that lights up the landscape and the clouds

## 💡 Light and shadows
- Soft shadows sized to the real sun: sharp at contact, soft further away
- Coloured shadows and light shafts through stained glass
- Sunlight in rooms: one window lights the whole room and picks up the colour of the walls
- Block lights with the real colour of each source (torch, lantern, soul fire…), flickering flames, held-item light
- Coloured lights that blend together without leaking through walls
- Soft, warm torch and lantern light, and caves that stay genuinely dark
- SSAO / GTAO, screen-space GI, and full path tracing on Ultra

## 🌊 Water
- Gentle swell with broken reflections, deep dark water, colour by biome
- Refraction, absorption and caustics
- Sharp sun glints dancing on walls and under bridges
- Translucent, aerated waterfalls and streams that follow the current, with soft foam
- Underwater: deep blue tint, caustics on the seabed, light rays from the surface, Snell's window

## 🔥 Nether and End
- **Nether:** deep haze tinted by biome, lava lighting ceilings and walls from below, drifting lava crust with glowing cracks, sparks, ash and heat shimmer
- **End:** a giant ringed planet in the sky with ring shadows and a small moon, a deep sky with a nebula, violet haze over the void

## 🧱 Materials and post-processing
- Relief and shine generated from the vanilla textures, so no resource pack is needed
- Full LabPBR support (normal maps, POM)
- TAA, physical bloom, optional lens flares, AgX or ACES tonemapping, auto exposure, depth of field, motion blur

---

## ⚙️ Profiles

| | Performance | Medium | High | Ultra |
|---|---|---|---|---|
| Shadows | 1024 | 2048 | 2048, realistic | 4096, realistic |
| Volumetric light | godrays | 8 steps | 12 steps | 20 steps |
| Clouds | flat | volumetric | volumetric | volumetric+ |
| Ambient occlusion | off | SSAO | GTAO | GTAO+ |
| Reflections | sky | water | water + shiny blocks | everything |
| Global illumination | off | sun bounce | screen-space GI | path tracing |

The profiles are not tuned for one specific graphics card. You can also change any effect by hand. The **Quick settings** screen gathers the ten settings that matter most.

## 🧩 Compatibility
- **Distant Horizons** and **Voxy**: distant terrain gets lighting, fog, water and shadows
- Settings menu in **English** and **French**

## 📦 Installation
1. Install **Iris 1.11+** and **Sodium** for Minecraft **26.2**
2. Put the zip in `.minecraft/shaderpacks/`, **without unzipping it**
3. In game: Options → Video Settings → Shader Packs → **Solstice**
4. Pick a profile at the top of the shader settings

Requires an OpenGL-capable GPU. Iris does not support Vulkan on 26.2.

---

Solstice is written from scratch. It takes visual inspiration from Photon, Complementary Unbound, Chocapic13, BSL, Bliss, Solas, Super Duper Vanilla and Derivative, studied only through gameplay and public screenshots. No code from other packs is used.

## 📜 License
All rights reserved, with permissions. You may play with Solstice, make screenshots, videos and streams (monetized or not), modify it for your own use, and include it unmodified in modpacks that download it from this page. You may not re-upload it, publish modified versions, reuse its code or logo, or sell it without written permission. See the LICENSE file for the full text.

