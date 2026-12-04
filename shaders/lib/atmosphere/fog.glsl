// Distance fog: aerial perspective approximation + render-distance border fog.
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
// Overworld atmospheric fog. playerPos: position relative to the camera.
// startDist: the haze before this distance is already handled by volumetric light.
vec3 applyAtmosphericFog(vec3 color, vec3 playerPos, bool isSky, float startDist) {
    float dist = length(playerPos);
    vec3 dir = playerPos / max(dist, 1e-4);
    if (isSky) return color;
#if defined WORLD_NETHER || defined WORLD_END
    // Placeholder dimension fog (phase 7 replaces it).
    float f = 1.0 - exp(-dist * 0.006 * FOG_DENSITY);
    f = max(f, smoothstep(far * 0.6, far, dist));
    return mix(color, skyConstant(SKYC_FOG), f);
#endif

    // Haze thickens with rain; altitude relative to sea level (y=63).
    float density = 0.00028 * FOG_DENSITY * (1.0 + 3.0 * rainStrength + 2.0 * thunderStrength);
    float startY = cameraPosition.y - 63.0;
    float od = heightFogOpticalDepth(startY, dir.y, dist, density, 1.0 / 180.0)
             - heightFogOpticalDepth(startY, dir.y, min(startDist, dist), density, 1.0 / 180.0);
    float fogAmount = 1.0 - exp(-od);

    vec3 hazeDir = normalize(vec3(dir.x, max(dir.y, 0.0) * 0.6 + 0.03, dir.z));
    vec3 fogColor = sampleSkyLut(hazeDir);
    // Indoors / underground the sky must not leak into the fog.
    float eyeSky = saturate(float(eyeBrightnessSmooth.y) / 240.0);
    fogAmount *= mix(0.1, 1.0, eyeSky);
    color = mix(color, fogColor, fogAmount);

#ifdef BORDER_FOG
    float border = smoothstep(far * 0.72, far * 0.98, length(playerPos.xz));
    color = mix(color, sampleSkyView(dir), border);
#endif
    return color;
}
#endif

#endif
