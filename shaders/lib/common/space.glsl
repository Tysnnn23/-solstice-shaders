// Coordinate space conversions.
#ifndef SOLSTICE_SPACE
#define SOLSTICE_SPACE

bool isHand(float depth) { return depth < 0.56; }

vec3 screenToView(vec2 uv, float depth) {
    vec3 ndc = vec3(uv, depth) * 2.0 - 1.0;
    if (isHand(depth)) ndc.z /= MC_HAND_DEPTH;
    return projectAndDivide(gbufferProjectionInverse, ndc);
}

vec3 viewToScreen(vec3 viewPos) {
    return projectAndDivide(gbufferProjection, viewPos) * 0.5 + 0.5;
}

vec3 viewToPlayer(vec3 viewPos) { return transformPoint(gbufferModelViewInverse, viewPos); }
vec3 playerToView(vec3 playerPos) { return transformPoint(gbufferModelView, playerPos); }

// Positive linear view distance (along -z) from a depth buffer value.
float linearDepth(float depth) {
    float ndcZ = depth * 2.0 - 1.0;
    return -gbufferProjectionInverse[3][2] / (gbufferProjectionInverse[2][3] * ndcZ + gbufferProjectionInverse[3][3]);
}

#endif
