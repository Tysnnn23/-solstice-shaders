// Distance fog: aerial perspective approximation + render-distance border fog.
// Nether and End: analytic version of their media (lib/atmosphere/dimension_fog.glsl).
#ifndef SOLSTICE_FOG
#define SOLSTICE_FOG

// Optical depth of an exponential height fog along a ray (analytic integral).
float heightFogOpticalDepth(float startY, float dirY, float dist, float density, float falloff) {
    float k = dirY * dist * falloff;
    float base = density * exp(-max(startY, -200.0) * falloff);
    float integral = abs(k) > 1e-4 ? (1.0 - exp(-k)) / k : 1.0 - 0.5 * k;
    return base * dist * integral;
}

#ifdef SKY_LUT_SAMPLER
#include "/lib/atmosphere/dimension_fog.glsl"
// Overworld atmospheric fog. playerPos: position relative to the camera.
// startDist: the haze before this distance is already handled by volumetric light.
vec3 applyAtmosphericFog(vec3 color, vec3 playerPos, bool isSky, float startDist) {
    float dist = length(playerPos);
    vec3 dir = playerPos / max(dist, 1e-4);
#if defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: the medium of the volumetric pass (netherHazeDensity) on average,
    // integrated analytically beyond startDist (all of it when the pass is off). The sky
    // already holds the haze beyond the view distance (netherHazeFar).
    vec3 amb = skyConstant(SKYC_SH0);
    float endDist = isSky ? far : dist;
    float startY = cameraPosition.y - NETHER_LAVA_LEVEL;
    float d0 = min(startDist, endDist);
    float od = NETHER_HAZE_SIGMA * NETHER_HAZE_DEPTH * (netherNearClearIntegral(endDist) - netherNearClearIntegral(d0))
             + heightFogOpticalDepth(startY, dir.y, endDist, NETHER_MIST_LOW, 1.0 / NETHER_MIST_LOW_H)
             - heightFogOpticalDepth(startY, dir.y, d0, NETHER_MIST_LOW, 1.0 / NETHER_MIST_LOW_H)
             + heightFogOpticalDepth(startY, dir.y, endDist, NETHER_MIST_HIGH, 1.0 / NETHER_MIST_HIGH_H)
             - heightFogOpticalDepth(startY, dir.y, d0, NETHER_MIST_HIGH, 1.0 / NETHER_MIST_HIGH_H);
    float f = 1.0 - exp(-max(od, 0.0) * NETHER_FOG_DENSITY * FOG_DENSITY);
    // The haze is lit most where it is lowest (over the lava): weight the low end.
    float lowY = min(cameraPosition.y, cameraPosition.y + dir.y * endDist);
    float highY = max(cameraPosition.y, cameraPosition.y + dir.y * endDist);
    vec3 fogRadiance = netherHazeRadiance(amb, mix(lowY, highY, 0.3));
    color = mix(color, fogRadiance, f);
    if (isSky) return color;
    // Border of the view distance: the haze beyond, as the sky shows it.
    return mix(color, netherHazeFar(amb, dir), smoothstep(far * 0.7, far, dist));
#elif defined WORLD_NETHER
    // Same medium as the volumetric pass (dimension_fog.glsl), integrated analytically:
    // everything when the pass is off, only the border fog when it ran up to `far`.
    vec3 albedo = mix(vec3(1.0), netherFogTint(), 0.35);
    float lowY = min(cameraPosition.y, cameraPosition.y + playerPos.y);
    vec3 fogRadiance = skyConstant(SKYC_SH0) + netherLavaGlow(lowY) * albedo;
    float startY = cameraPosition.y - NETHER_LAVA_LEVEL;
    float d0 = min(startDist, dist);
    float od = 0.0022 * (dist - d0)
             + heightFogOpticalDepth(startY, dir.y, dist, 0.022, 1.0 / 5.0)
             - heightFogOpticalDepth(startY, dir.y, d0, 0.022, 1.0 / 5.0);
    float f = 1.0 - exp(-max(od, 0.0) * NETHER_FOG_DENSITY * FOG_DENSITY);
    f = max(f, smoothstep(far * 0.7, far, dist));
    if (isSky) f = 1.0;
    return mix(color, fogRadiance, f);
#elif defined WORLD_END
    if (isSky) return color;
    // Thin violet haze beyond the volumetric pass; the void swallows the far islands.
    vec3 fogRadiance = (skyConstant(SKYC_SH0) + skyConstant(SKYC_LIGHT) * 0.3) * END_FOG_TINT;
    float od = max(dist - startDist, 0.0) * 0.0015 * END_FOG_DENSITY * FOG_DENSITY;
    color = mix(color, fogRadiance, 1.0 - exp(-od));
    return mix(color, sampleSkyLut(dir), smoothstep(far * 0.75, far, dist));
#else
    if (isSky) return color;

    // Haze thickens with rain; altitude relative to sea level (y=63).
    float density = 0.00028 * FOG_DENSITY * (1.0 + 3.0 * rainStrength + 2.0 * thunderStrength);
    float startY = cameraPosition.y - 63.0;
    float od = heightFogOpticalDepth(startY, dir.y, dist, density, 1.0 / 180.0)
             - heightFogOpticalDepth(startY, dir.y, min(startDist, dist), density, 1.0 / 180.0);
    float fogAmount = 1.0 - exp(-od);

    vec3 hazeDir = normalize(vec3(dir.x, max(dir.y, 0.0) * 0.6 + 0.03, dir.z));
    vec3 fogColor = sampleSkyLut(hazeDir);
    // Indoors / underground the sky must not leak into the fog.
    float eyeSky = eyeSkyLight();
    fogAmount *= mix(0.1, 1.0, eyeSky);
    color = mix(color, fogColor, fogAmount);

#if defined BORDER_FOG && !defined USE_LOD
    // (With the far terrain of a LOD mod the world goes on: nothing to hide.)
    float border = smoothstep(far * 0.72, far * 0.98, length(playerPos.xz));
    color = mix(color, sampleSkyView(dir), border);
#endif
    return color;
#endif
}
#endif

#endif
