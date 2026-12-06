// Specular helpers of the opaque surfaces and the glass (deferred lighting, main composite).
//  - Specular occlusion (SPECULAR_OCCLUSION): how much of the sky a glossy reflection
//    still sees. From the sky light of the surface (under a roof a floor mirrors the
//    ceiling, not the sky), the ambient occlusion (Lagarde & de Rousiers 2014, "Moving
//    Frostbite to PBR") and the horizon of the block face (Marmoset's horizon occlusion:
//    a normal map can tilt the reflected ray under the surface).
//  - Sun and moon highlight (SUN_DISK_SPECULAR): the light is the small disk it is, a
//    sphere light far away (representative point, Karis 2013 "Real Shading in UE4"),
//    with the normal variation inside the pixel added to the roughness (SPECULAR_AA:
//    geometric specular anti-aliasing, Tokuyoshi & Kaplanyan 2019).
// Requires: settings, uniforms, math, encoding, lighting.glsl (skylightFalloff),
// brdf.glsl, celestial.glsl (angular radii).
#ifndef SOLSTICE_SPECULAR
#define SOLSTICE_SPECULAR

// ---------------------------------------------------------------- specular occlusion

// Share of the sky seen in a glossy reflection, from the sky light (0..1) of the surface.
// The diffuse falloff fits light gathered from a whole hemisphere; a reflection looks one
// way, mostly up for a floor, and under any roof it meets the ceiling. Full sky only under
// an open column of sky (level 15); each level below halves it: a porch keeps about half
// of it, a room lit by a window a quarter (by the window) to nothing (at the back).
float skyReflectionVisibility(float skyLight) {
#ifdef SPECULAR_OCCLUSION
    float s = saturate(skyLight);
    return skylightFalloff(s) * exp2(min(s * 15.0 - 15.0, 0.0));
#else
    return skylightFalloff(skyLight);
#endif
}

#ifdef SPECULAR_OCCLUSION
// Ambient occlusion of a specular lobe (Lagarde & de Rousiers 2014): a smooth surface seen
// face-on reflects a narrow cone that mostly leaves the crease the AO measures; at grazing
// angles the cone skims along the occluders.
float specularAo(float NoV, float ao, float alpha) {
    return saturate(pow(NoV + ao, exp2(-16.0 * alpha - 1.0)) - 1.0 + ao);
}

// A normal map can tilt the reflected ray under the block face, where it would go through
// the block: fade it out (horizon occlusion, Marmoset).
float horizonOcclusion(vec3 r, vec3 flatNormal) {
    float h = saturate(1.0 + 1.3 * dot(r, flatNormal));
    return h * h;
}
#endif

// Ambient and horizon occlusion of the sky reflected by an opaque surface (classic: the
// AO alone), to multiply with skyReflectionVisibility. n: mapped normal, v: towards the
// eye, alpha: GGX roughness.
float envSpecularAo(float ao, vec3 n, vec3 flatNormal, vec3 v, float alpha) {
#ifdef SPECULAR_OCCLUSION
    float NoV = max(dot(n, v), 1e-4);
    return specularAo(NoV, ao, alpha) * horizonOcclusion(reflect(-v, n), flatNormal);
#else
    return ao;
#endif
}

// What a glossy surface sees where the sky is hidden: the walls and the ceiling around,
// lit about as much as the surface itself (ambient: its diffuse sky light, AO included),
// with an average albedo (0.4: stone, planks and darker blocks). Without it, a metal block
// in a room turns black; with it, it stays about half as bright as the walls it mirrors.
vec3 occludedSkyFill(vec3 ambient, float skyVisibility) {
    return ambient * (0.4 * (1.0 - skyVisibility));
}

// Weight of the full sky restored when a reflected ray leaves through a window (open sky
// out there), from the GGX roughness. A near-mirror shows the window sharply; a rougher lobe
// only partly passes through it, and its rougher neighbours, lit in deferred without a ray,
// see no window at all: restoring the full sky there makes a polished floor glitter.
float openSkyWeight(float alpha) {
    return linearStep(0.12, 0.02, alpha);
}

// Sky reflected by an opaque surface (the share that screen-space reflections leave),
// with its occlusion. Classic: sky light falloff * AO.
vec3 envSpecular(vec3 envSky, vec3 specAlbedo, float skyLight, float ao, vec3 n, vec3 flatNormal, vec3 v, float alpha, vec3 ambient) {
#ifdef SPECULAR_OCCLUSION
    float vis = skyReflectionVisibility(skyLight);
    return (envSky * vis + occludedSkyFill(ambient, vis)) * specAlbedo * envSpecularAo(ao, n, flatNormal, v, alpha);
#else
    return envSky * specAlbedo * skylightFalloff(skyLight) * ao;
#endif
}

// Sky seen in glass and ice. Light goes through a pane: its own sky light is that of its
// brighter side minus one level. It mirrors the side the viewer stands on: near the
// camera, the sky light of that side is the eye's.
float glassSkyVisibility(float skyLight, float dist) {
#ifdef SPECULAR_OCCLUSION
    float side = mix(eyeSkyLight(), min(skyLight + 1.0 / 15.0, 1.0), smoothstep(6.0, 24.0, dist));
    return skyReflectionVisibility(side);
#else
    return skylightFalloff(skyLight);
#endif
}

// ---------------------------------------------------------------- sun and moon highlight

// Angular radius (radians) of the light that casts the shadows: the sun by day, the moon by night.
float lightAngularRadius() {
    return (sunAngle < 0.5 ? sunAngularRadius : moonAngularRadius) * SUN_SIZE;
}

// Extra GGX alpha^2 for the variation of the normal inside the pixel, measured against the
// neighbouring pixels of the g-buffer (geometric specular anti-aliasing, Tokuyoshi &
// Kaplanyan 2019: screen-space variance 0.25 per pixel, clamped at 0.18). A bumpy shiny
// surface far away then shows a soft sheen where the sun glints would flicker.
// normalTex: the g-buffer texture whose rg hold the mapped normal (colortex2).
float specularAaAlpha2(sampler2D normalTex, float alpha) {
#ifdef SPECULAR_AA
    if (alpha > 0.5) return 0.0;  // the lobe is already wider than the variation
    ivec2 px = ivec2(gl_FragCoord.xy);
    ivec2 maxPx = ivec2(viewSize) - 1;
    vec3 n = decodeNormal(texelFetch(normalTex, px, 0).xy);
    vec3 nx = decodeNormal(texelFetch(normalTex, min(px + ivec2(1, 0), maxPx), 0).xy);
    vec3 ny = decodeNormal(texelFetch(normalTex, min(px + ivec2(0, 1), maxPx), 0).xy);
    // A neighbour on another face (block edge, silhouette) says nothing about this pixel.
    vec3 dx = dot(nx, n) > 0.7 ? nx - n : vec3(0.0);
    vec3 dy = dot(ny, n) > 0.7 ? ny - n : vec3(0.0);
    return min(0.5 * (dot(dx, dx) + dot(dy, dy)), 0.18);
#else
    return 0.0;
#endif
}

// Highlight of the sun or the moon, for a (pi-divided) irradiance of 1 (as specularGGX).
// SUN_DISK_SPECULAR: GGX is evaluated towards the point of the disk closest to the mirror
// direction and the lobe is widened by the disk to keep its energy (representative point
// of a sphere light, Karis 2013). A smooth surface then mirrors the disk at its own size
// and brightness (never brighter: that bounds the highlight and its fireflies); the classic
// look stood a minimum roughness in for the disk, a blob three times wider than the sun.
// f0Raw, albedo: LabPBR green channel and albedo, for the tint of the predefined metals
// (specularTint). extraAlpha2: specularAaAlpha2 (0 = none).
vec3 sunSpecular(vec3 n, vec3 v, vec3 l, float alpha, vec3 f0, float f0Raw, vec3 albedo, float extraAlpha2) {
#ifdef SUN_DISK_SPECULAR
    float NoL = saturate(dot(n, l));
    if (NoL <= 0.0) return vec3(0.0);
    float radius = lightAngularRadius();
    vec3 r = reflect(-v, n);
    float RoL = dot(r, l);
    float cosR = cos(radius);
    vec3 lc = r;
    if (RoL < cosR) {
        vec3 t = r - RoL * l;
        lc = l * cosR + t * (sin(radius) * inversesqrt(max(dot(t, t), 1e-12)));
    }
    float a2 = max(alpha * alpha, 1e-6) + extraAlpha2;
    // pi/4 r^2: the alpha^2 whose GGX peak equals the radiance of a uniform disk of
    // angular radius r (mirror limit, NoV = NoL = 1).
    float a2w = a2 + 0.785 * radius * radius;
    vec3 h = normalize(lc + v);
    float NoH = saturate(dot(n, h));
    float VoH = saturate(dot(v, h));
    float NoV = max(dot(n, v), 1e-4);
    // GGX D(a2) * a2 / a2w, written to stay finite for a mirror (d >= a2).
    float d = (NoH * a2 - NoH) * NoH + 1.0;
    float D = sqr(a2 / d) / (PI * a2w);
    return PI * D * smithVisibility(NoV, NoL, sqrt(a2w)) * fresnelSchlick(VoH, f0) * NoL * specularTint(VoH, f0Raw, albedo);
#else
    vec3 spec = specularGGX(n, v, l, extraAlpha2 > 0.0 ? sqrt(alpha * alpha + extraAlpha2) : alpha, f0);
  #ifdef LABPBR_METALS
    spec *= specularTint(saturate(dot(v, normalize(l + v))), f0Raw, albedo);
  #endif
    return spec;
#endif
}

#endif
