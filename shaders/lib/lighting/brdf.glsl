// Microfacet BRDF: GGX distribution, height-correlated Smith visibility, Schlick Fresnel.
// Lighting convention used across Solstice: irradiance values are pre-divided by pi,
// so Lambert diffuse is simply albedo * E and specular gets the matching pi factor.
#ifndef SOLSTICE_BRDF
#define SOLSTICE_BRDF

float roughnessFromSmoothness(float s) { float r = 1.0 - s; return r * r; }

bool isMetal(float f0) { return f0 >= 229.5 / 255.0; }

#ifdef LABPBR_METALS
// LabPBR predefined metals (green 230-237: iron, gold, aluminium, chrome, copper, lead,
// platinum, silver): reflectance at normal incidence (F0) and at cos = 1/7, ~82 degrees
// (F82), computed with the exact Fresnel equations of a conductor from the complex
// refractive indices the standard gives (red, green, blue).
const vec3 labMetalF0[8] = vec3[8](vec3(0.531, 0.512, 0.496), vec3(0.944, 0.776, 0.373), vec3(0.912, 0.914, 0.920), vec3(0.556, 0.555, 0.555),
                                   vec3(0.926, 0.721, 0.504), vec3(0.632, 0.626, 0.641), vec3(0.679, 0.642, 0.588), vec3(0.962, 0.949, 0.922));
const vec3 labMetalF82[8] = vec3[8](vec3(0.573, 0.565, 0.582), vec3(0.954, 0.880, 0.660), vec3(0.841, 0.862, 0.891), vec3(0.570, 0.566, 0.617),
                                    vec3(0.935, 0.826, 0.696), vec3(0.670, 0.674, 0.714), vec3(0.654, 0.660, 0.663), vec3(0.962, 0.962, 0.959));
#endif

// Index of a LabPBR predefined metal (0-7), -1 for anything else.
int labMetalIndex(float f0) {
#ifdef LABPBR_METALS
    int v = int(round(f0 * 255.0));
    if (v >= 230 && v <= 237) return v - 230;
#endif
    return -1;
}

vec3 materialF0(float f0, vec3 albedo) {
#ifdef LABPBR_METALS
    int m = labMetalIndex(f0);
    if (m >= 0) return labMetalF0[m];  // the albedo tints the reflection (specularTint)
#endif
    return isMetal(f0) ? albedo : vec3(f0);
}

vec3 fresnelSchlick(float cosTheta, vec3 f0) {
    return f0 + (1.0 - f0) * pow5(1.0 - saturate(cosTheta));
}

// Multiplier of the specular reflection, 1 except for the LabPBR predefined metals:
// - the standard asks for their albedo to tint the reflection;
// - Schlick misses the dip of real metals near grazing angles (iron reflects 57 % at
//   82 degrees where Schlick says 75 %; gold and copper keep their colour further out).
//   "F82-tint" model (Hoffman 2019; Kutz et al. 2021, Adobe Standard Material): Schlick
//   minus a term fitted to the reflectance at cos = 1/7, given here as a ratio to Schlick.
vec3 specularTint(float cosTheta, float f0Raw, vec3 albedo) {
#ifdef LABPBR_METALS
    int m = labMetalIndex(f0Raw);
    if (m < 0) return vec3(1.0);
    vec3 f0 = labMetalF0[m];
    // 17.65 = 1 / (mu (1 - mu)^6) and 0.4627 = (1 - mu)^5 at mu = 1/7.
    vec3 a = (f0 + (1.0 - f0) * 0.462664 - labMetalF82[m]) * 17.6513846;
    float mu = saturate(cosTheta);
    float m1 = 1.0 - mu;
    vec3 schlick = fresnelSchlick(mu, f0);
    return albedo * saturate(schlick - a * (mu * m1 * pow5(m1))) / schlick;
#else
    return vec3(1.0);
#endif
}

// Fresnel averaged over a rough lobe, for environment lighting (Lagarde).
vec3 fresnelSchlickRoughness(float cosTheta, vec3 f0, float roughness) {
    return f0 + (max(vec3(1.0 - roughness), f0) - f0) * pow5(1.0 - saturate(cosTheta));
}

float ggxD(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = (NoH * a2 - NoH) * NoH + 1.0;
    return a2 / (PI * d * d + 1e-7);
}

float smithVisibility(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}

// Specular response to a directional light of (pi-divided) irradiance 1.
// The light's angular size is folded into a minimum roughness.
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    float alpha = max(roughness, 0.02);
    vec3 h = normalize(l + v);
    float NoL = saturate(dot(n, l));
    float NoV = max(dot(n, v), 1e-4);
    float NoH = saturate(dot(n, h));
    float VoH = saturate(dot(v, h));
    vec3 F = fresnelSchlick(VoH, f0);
    return PI * ggxD(NoH, alpha) * smithVisibility(NoV, NoL, alpha) * F * NoL;
}

// Approximate directional albedo of the specular lobe (Karis' mobile fit), used for
// energy conservation between diffuse and specular.
vec2 envBrdfApprox(float NoV, float roughness) {
    const vec4 c0 = vec4(-1.0, -0.0275, -0.572, 0.022);
    const vec4 c1 = vec4(1.0, 0.0425, 1.04, -0.04);
    vec4 r = roughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    return vec2(-1.04, 1.04) * a004 + r.zw;
}

#endif
