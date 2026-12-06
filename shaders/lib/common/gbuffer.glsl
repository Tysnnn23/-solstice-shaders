// G-buffer decoding (layout documented in buffers.glsl).
#ifndef SOLSTICE_GBUFFER
#define SOLSTICE_GBUFFER

struct GBuffer {
    vec3  albedo;      // linear
    int   id;          // material id, 0 = nothing written (sky)
    vec2  lightmap;    // x = block, y = sky
    float ao;          // vanilla ambient occlusion (and LabPBR texture AO)
    vec3  flatNormal;  // world space, coarse
    vec3  normal;      // world space, normal-mapped
    float smoothness;
    float f0;
    float emission;
    float sss;
    float porosity;
};

GBuffer decodeGBuffer(vec4 a, vec4 b) {
    GBuffer g;
    vec2 a0 = unpack2x8(a.x);
    vec2 a1 = unpack2x8(a.y);
    g.albedo = srgbToLinear(vec3(a0, a1.x));
    g.id = int(round(a1.y * 255.0));
    g.lightmap = unpack2x8(a.z);
    vec2 a3 = unpack2x8(a.w);
    g.ao = a3.x;
    g.flatNormal = decodeNormalByte(a3.y);
    g.normal = decodeNormal(b.xy);
    vec2 b2 = unpack2x8(b.z);
    g.smoothness = b2.x;
    g.f0 = b2.y;
    vec2 b3 = unpack2x8(b.w);
    g.emission = b3.x;
    vec2 sp = unpack2x4(b3.y);
    g.sss = sp.x;
    g.porosity = sp.y;
    return g;
}

#endif
