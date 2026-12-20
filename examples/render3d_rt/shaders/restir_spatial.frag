#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;
precision highp int;

in vec2 vUv;
out vec4 outReservoir;

uniform sampler2D uCurrReservoir;
uniform sampler2D uGPosDepth;
uniform sampler2D uGNormRough;
uniform sampler2D uGAlbedoEmiss;
uniform sampler2D uGMotionMeta;
uniform sampler2D uLightTex;

uniform int uNumLights;
uniform vec2 uRes;
uniform int uFrame;
#include "pcg3d.glsl"
uint rngState;
float randS() {
	rngState = rngState * 747796405u + 2891336453u;
	uint word = ((rngState >> ((rngState >> 28u) + 4u)) ^ rngState) * 277803737u;
	return float((word >> 22u) ^ word) / 4294967295.0;
}

float evalTargetPdf(int lid, vec3 p, vec3 n, vec3 albedo, float metal) {
	if (lid < 0 || lid >= uNumLights) return 0.0;
	vec4 l0 = texelFetch(uLightTex, ivec2(lid, 0), 0);
	vec4 l1 = texelFetch(uLightTex, ivec2(lid, 1), 0);
	vec3 toL = l0.xyz - p;
	float d2 = dot(toL, toL);
	if (d2 > l0.w * l0.w || d2 < 0.03) return 0.0;
	float dist = sqrt(d2);
	float ndl = max(dot(n, toL / dist), 0.0);
	if (ndl <= 0.0) return 0.0;
	float atten = l1.w / (1.0 + d2 * 0.65);
	vec3 contrib = albedo * (1.0 - metal * 0.7) * l1.rgb * ndl * atten;
	return dot(contrib, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
	ivec2 px = ivec2(gl_FragCoord.xy);
	ivec2 maxPx = ivec2(uRes) - 1;
	vec4 gPosD = texelFetch(uGPosDepth, px, 0);
	float depth = gPosD.w;
	vec4 baseR = texelFetch(uCurrReservoir, px, 0);
	if (depth <= 0.0001 || uNumLights <= 0) {
		outReservoir = vec4(-1.0, 0.0, 0.0, 0.0);
		return;
	}

	uvec3 h3 = pcg3d(uvec3(uint(px.x), uint(px.y), uint(uFrame) * 3u + 2u));
	rngState = h3.x | 1u;

	vec3 p = gPosD.xyz;
	vec3 n = normalize(texelFetch(uGNormRough, px, 0).xyz);
	vec3 albedo = texelFetch(uGAlbedoEmiss, px, 0).rgb;
	float metal = texelFetch(uGMotionMeta, px, 0).z;

	int selId = int(floor(baseR.x + 0.5));
	float M = baseR.z;
	float basePHat = evalTargetPdf(selId, p, n, albedo, metal);
	float wSum = basePHat * baseR.y * M;

	for (int s = 0; s < 3; s++) {
		float ang = randS() * 6.2831853;
		float rad = 1.5 + randS() * 8.0;
		ivec2 npx = clamp(px + ivec2(round(cos(ang) * rad), round(sin(ang) * rad)), ivec2(0), maxPx);
		vec4 nPosD = texelFetch(uGPosDepth, npx, 0);
		if (nPosD.w <= 0.0001 || abs(nPosD.w - depth) > 0.35) continue;
		vec3 nn = normalize(texelFetch(uGNormRough, npx, 0).xyz);
		if (dot(n, nn) < 0.85) continue;

		vec4 nR = texelFetch(uCurrReservoir, npx, 0);
		int nId = int(floor(nR.x + 0.5));
		float nM = min(nR.z, 10.0);
		if (nId < 0 || nId >= uNumLights || nM <= 0.0) continue;
		float nPHat = evalTargetPdf(nId, p, n, albedo, metal);
		float wi = nPHat * nR.y * nM;
		wSum += wi;
		M += nM;
		if (wi > 0.0 && randS() * wSum < wi) {
			selId = nId;
		}
	}

	float finalPHat = evalTargetPdf(selId, p, n, albedo, metal);
	float W = (selId >= 0 && finalPHat > 1e-5 && M > 0.0) ? min(wSum / (M * finalPHat), 24.0) : 0.0;
	outReservoir = vec4(float(selId), W, min(M, 20.0), depth);
}
