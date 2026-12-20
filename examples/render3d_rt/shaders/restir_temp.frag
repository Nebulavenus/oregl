#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;
precision highp int;

in vec2 vUv;
out vec4 outReservoir;

uniform sampler2D uGPosDepth;
uniform sampler2D uGNormRough;
uniform sampler2D uGAlbedoEmiss;
uniform sampler2D uGMotionMeta;
uniform sampler2D uPrevReservoir;
uniform sampler2D uLightTex;

uniform int uNumLights;
uniform vec2 uRes;
uniform int uFrame;
#include "pcg3d.glsl"
uint rngState;
float randR() {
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
	if (depth <= 0.0001 || uNumLights <= 0) {
		outReservoir = vec4(-1.0, 0.0, 0.0, 0.0);
		return;
	}

	uvec3 h3 = pcg3d(uvec3(uint(px.x), uint(px.y), uint(uFrame) * 3u + 1u));
	rngState = h3.x | 1u;

	vec3 p = gPosD.xyz;
	vec3 n = normalize(texelFetch(uGNormRough, px, 0).xyz);
	vec3 albedo = texelFetch(uGAlbedoEmiss, px, 0).rgb;
	vec4 gMotM = texelFetch(uGMotionMeta, px, 0);
	float metal = gMotM.z;

	int selId = -1;
	float wSum = 0.0;
	float M = 0.0;

	if (uNumLights <= 6) {
		float invPdf = float(uNumLights);
		for (int lid = 0; lid < 6; lid++) {
			if (lid >= uNumLights) break;
			float ph = evalTargetPdf(lid, p, n, albedo, metal);
			float wi = ph * invPdf;
			wSum += wi;
			M += 1.0;
			if (wi > 0.0 && randR() * wSum < wi) {
				selId = lid;
			}
		}
	} else {
		float invPdf = float(uNumLights);
		for (int c = 0; c < 6; c++) {
			int lid = clamp(int(randR() * float(uNumLights)), 0, uNumLights - 1);
			float ph = evalTargetPdf(lid, p, n, albedo, metal);
			float wi = ph * invPdf;
			wSum += wi;
			M += 1.0;
			if (wi > 0.0 && randR() * wSum < wi) {
				selId = lid;
			}
		}
	}

	vec2 prevUv = vUv + gMotM.xy;
	if (prevUv.x > 0.0 && prevUv.x < 1.0 && prevUv.y > 0.0 && prevUv.y < 1.0) {
		ivec2 prevPx = clamp(ivec2(prevUv * uRes), ivec2(0), maxPx);
		vec4 prevR = texelFetch(uPrevReservoir, prevPx, 0);
		int prevId = int(floor(prevR.x + 0.5));
		float prevW = prevR.y;
		float prevM = min(prevR.z, 16.0);
		float prevD = prevR.w;
		if (prevId >= 0 && prevId < uNumLights && prevM > 0.0 && abs(prevD - depth) < 0.40) {
			float phPrev = evalTargetPdf(prevId, p, n, albedo, metal);
			float wi = phPrev * prevW * prevM;
			wSum += wi;
			M += prevM;
			if (wi > 0.0 && randR() * wSum < wi) {
				selId = prevId;
			}
		}
	}

	float finalPHat = evalTargetPdf(selId, p, n, albedo, metal);
	float W = (selId >= 0 && finalPHat > 1e-5 && M > 0.0) ? min(wSum / (M * finalPHat), 24.0) : 0.0;
	outReservoir = vec4(float(selId), W, min(M, 20.0), depth);
}
