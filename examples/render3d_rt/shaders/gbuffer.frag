#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

in vec3 vWorldPos;
in vec3 vWorldNormal;
in vec2 vUv;
in vec3 vLocalPos;
in vec4 vCurrClip;
in vec4 vPrevClip;
flat in int vMatMode;

layout(std140) uniform CameraBlock {
	mat4 uViewProj;
	mat4 uUnjitteredVP;
	mat4 uPrevViewProj;
	vec4 uCamPos;
};

layout(location = 0) out vec4 outPosDepth;
layout(location = 1) out vec4 outNormRough;
layout(location = 2) out vec4 outAlbedoEmiss;
layout(location = 3) out vec4 outMotionMeta;
#include "gothic_materials.glsl"
void main() {
	vec3 n = normalize(vWorldNormal);
	if (!gl_FrontFacing) n = -n;

	vec3 dpdx = dFdx(vWorldPos);
	vec3 dpdy = dFdy(vWorldPos);
	vec3 geomN = cross(dpdx, dpdy);
	float gl2 = dot(geomN, geomN);
	geomN = gl2 > 1e-10 ? geomN * inversesqrt(gl2) : n;
	if (dot(geomN, n) < 0.0) geomN = -geomN;

	vec3 viewVec = uCamPos.xyz - vWorldPos;
	float linearDepth = length(viewVec);
	vec3 viewDir = viewVec / max(linearDepth, 0.0001);

	vec3 albedo;
	float rough, metal, emiss, isSlime;
	evalGothicMaterial(vMatMode, vWorldPos, vLocalPos, n, vUv, viewDir, albedo, rough, metal, emiss, isSlime);

	vec2 currUv = (vCurrClip.xy / max(vCurrClip.w, 0.0001)) * 0.5 + 0.5;
	vec2 prevUv = (vPrevClip.xy / max(vPrevClip.w, 0.0001)) * 0.5 + 0.5;
	vec2 motion = prevUv - currUv;

	float termPush = (1.0 - max(dot(geomN, n), 0.0)) * 0.04;
	vec3 safePos = vWorldPos + geomN * (0.004 + termPush);

	outPosDepth    = vec4(safePos, linearDepth);
	outNormRough   = vec4(n, rough);
	outAlbedoEmiss = vec4(albedo, emiss);
	outMotionMeta  = vec4(motion, metal, isSlime);
}
