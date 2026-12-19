#include <metal_stdlib>
using namespace metal;

struct SnowflakeInstance {
    float3 position;
    float size;
    float3 rotation;
    uint textureIndex;
};

struct SnowFrameUniforms {
    float4x4 projection;
    float4 sky;
    float fogStart;
    float fogEnd;
    float fogEnabled;
    float padding;
};

struct SnowVertexOutput {
    float4 position [[position]];
    float2 uv;
    float fog;
    uint textureIndex [[flat]];
};

constant float2 snowCorners[4] = {
    float2(-1, -1), float2(-1, 1), float2(1, -1), float2(1, 1)
};
constant float2 snowUVs[4] = {
    float2(0, 1), float2(0, 0), float2(1, 1), float2(1, 0)
};

float3x3 snowRotation(float3 angle) {
    float3 c = cos(angle);
    float3 s = sin(angle);
    float3x3 rx = float3x3(float3(1, 0, 0), float3(0, c.x, s.x), float3(0, -s.x, c.x));
    float3x3 ry = float3x3(float3(c.y, 0, -s.y), float3(0, 1, 0), float3(s.y, 0, c.y));
    float3x3 rz = float3x3(float3(c.z, s.z, 0), float3(-s.z, c.z, 0), float3(0, 0, 1));
    return rx * ry * rz;
}

vertex SnowVertexOutput snowVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                   constant SnowflakeInstance *instances [[buffer(0)]],
                                   constant SnowFrameUniforms &uniforms [[buffer(1)]]) {
    SnowflakeInstance flake = instances[instanceID];
    float2 corner = snowCorners[vertexID] * flake.size;
    float3 position = snowRotation(flake.rotation) * float3(corner.x, 0.5, corner.y);
    position += flake.position;
    SnowVertexOutput output;
    output.position = uniforms.projection * float4(position, 1);
    output.uv = snowUVs[vertexID];
    output.textureIndex = flake.textureIndex;
    float distance = -position.z;
    float range = max(0.001, uniforms.fogEnd - uniforms.fogStart);
    output.fog = uniforms.fogEnabled * clamp((distance - uniforms.fogStart) / range, 0.0, 1.0);
    return output;
}

fragment float4 snowFragment(SnowVertexOutput input [[stage_in]],
                             texture2d_array<float> textures [[texture(0)]],
                             sampler textureSampler [[sampler(0)]],
                             constant SnowFrameUniforms &uniforms [[buffer(1)]]) {
    float4 color = textures.sample(textureSampler, input.uv, input.textureIndex);
    color.rgb = mix(color.rgb, uniforms.sky.rgb, input.fog);
    color.a *= 1 - input.fog;
    return color;
}
