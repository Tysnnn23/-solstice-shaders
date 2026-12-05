// Microfacet BRDF: GGX distribution, height-correlated Smith visibility, Schlick Fresnel.
// Lighting convention used across Solstice: irradiance values are pre-divided by pi,
// so Lambert diffuse is simply albedo * E and specular gets the matching pi factor.
#ifndef SOLSTICE_BRDF
#define SOLSTICE_BRDF

float roughnessFromSmoothness(float s) { float r = 1.0 - s; return r * r; }

bool isMetal(float f0) { return f0 >= 229.5 / 255.0; }

vec3 materialF0(float f0, vec3 albedo) {
    return isMetal(f0) ? albedo : vec3(f0);
}

vec3 fresnelSchlick(float cosTheta, vec3 f0) {
    return f0 + (1.0 - f0) * pow5(1.0 - saturate(cosTheta));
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
