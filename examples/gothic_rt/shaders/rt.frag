#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;
precision highp int;
precision highp usampler3D;

in vec2 vUv;
out vec4 outColor;

uniform sampler2D uGPosDepth;
uniform sampler2D uGNormRough;
uniform sampler2D uGAlbedoEmiss;
uniform sampler2D uGMotionMeta;
uniform sampler2D uPrevRadiTex;
uniform sampler2D uRestirTex;
uniform sampler2D uBlueNoise;

uniform sampler2D uStaticTex;
uniform sampler2D uBodyTex;
uniform sampler2D uClothTex;
uniform sampler2D uBlasNodes;
uniform sampler2D uBlasTris;
uniform sampler2D uTlasTex;
uniform sampler2D uLightTex;
uniform usampler3D uLightGrid;

uniform vec3 uGroupMin[4];
uniform vec3 uGroupMax[4];
uniform vec3 uTlasMin;
uniform vec3 uTlasMax;
uniform vec3 uDynMin;
uniform vec3 uDynMax;
uniform vec3 uBannerMin[2];
uniform vec3 uBannerMax[2];
uniform vec3 uGuardMin;
uniform vec3 uGuardMax;
uniform int uGuardEnabled;
uniform int uUseRestir;

uniform int uNumLights;
uniform int uGiMode;
uniform int uNumStatic;
uniform int uNumBodies;
uniform int uNumTlasNodes;
uniform vec2 uRes;
uniform int uFrame;

uniform vec3 uCamPos;
uniform vec3 uPrevCamPos;
uniform vec3 uCamFwd;
uniform vec3 uCamRight;
uniform vec3 uCamUp;
uniform float uTanHalfFov;
uniform float uAspect;
uniform vec2 uJitterNdc;
uniform mat4 uPrevViewProj;

uniform vec3 uSunDir;
uniform vec3 uSunCol;
uniform vec3 uSkyTop;
uniform vec3 uSkyHoriz;
uniform float uFogDensity;
#include "gothic_materials.glsl"
#include "pcg3d.glsl"
uint rngState;
vec4 blueSample;
int blueTap;

float rand() {
	if (blueTap == 0) { blueTap = 1; return blueSample.x; }
	if (blueTap == 1) { blueTap = 2; return blueSample.y; }
	if (blueTap == 2) { blueTap = 3; return blueSample.z; }
	if (blueTap == 3) { blueTap = 4; return blueSample.w; }
	rngState = rngState * 747796405u + 2891336453u;
	uint word = ((rngState >> ((rngState >> 28u) + 4u)) ^ rngState) * 277803737u;
	return float((word >> 22u) ^ word) / 4294967295.0;
}

vec3 randHemisphere(vec3 n) {
	float z = rand() * 2.0 - 1.0;
	float a = rand() * 6.2831853;
	float r = sqrt(max(0.0, 1.0 - z * z));
	return normalize(n + vec3(r * cos(a), r * sin(a), z));
}

vec3 qrot(vec4 q, vec3 v) {
	vec3 t = 2.0 * cross(q.xyz, v);
	return v + q.w * t + cross(q.xyz, t);
}
vec3 qinvRot(vec4 q, vec3 v) {
	vec4 iq = vec4(-q.xyz, q.w);
	vec3 t = 2.0 * cross(iq.xyz, v);
	return v + iq.w * t + cross(iq.xyz, t);
}

vec3 rotY(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

vec2 intersectAABB(vec3 ro, vec3 invRd, vec3 bMin, vec3 bMax, out vec3 outN) {
	vec3 t0 = (bMin - ro) * invRd;
	vec3 t1 = (bMax - ro) * invRd;
	vec3 tsmall = min(t0, t1);
	vec3 tbig = max(t0, t1);
	float tNear = max(max(tsmall.x, tsmall.y), tsmall.z);
	float tFar = min(min(tbig.x, tbig.y), tbig.z);
	outN = -sign(invRd) * step(tsmall.yzx, tsmall.xyz) * step(tsmall.zxy, tsmall.xyz);
	return vec2(tNear, tFar);
}

float hitAABBDist(vec3 ro, vec3 invRd, vec3 bMin, vec3 bMax, float tMax) {
	vec3 t0 = (bMin - ro) * invRd;
	vec3 t1 = (bMax - ro) * invRd;
	vec3 tsmall = min(t0, t1);
	vec3 tbig = max(t0, t1);
	float tNear = max(max(tsmall.x, tsmall.y), tsmall.z);
	float tFar = min(min(tbig.x, tbig.y), tbig.z);
	if (tFar >= max(tNear, 0.001) && tNear < tMax) {
		return max(tNear, 0.001);
	}
	return 1e9;
}

bool hitAABB(vec3 ro, vec3 invRd, vec3 bMin, vec3 bMax, float tMax) {
	return hitAABBDist(ro, invRd, bMin, bMax, tMax) < tMax;
}

float intersectSphere(vec3 ro, vec3 rd, vec3 c, float r) {
	vec3 oc = ro - c;
	float b = dot(oc, rd);
	float cVal = dot(oc, oc) - r * r;
	float disc = b * b - cVal;
	if (disc < 0.0) return -1.0;
	float sq = sqrt(disc);
	float t = -b - sq;
	if (t > 0.001) return t;
	t = -b + sq;
	return t > 0.001 ? t : -1.0;
}

float intersectTriEdges(vec3 ro, vec3 rd, vec3 v0, vec3 e1, vec3 e2, out vec3 n) {
	vec3 p = cross(rd, e2);
	float det = dot(e1, p);
	if (abs(det) < 1e-6) return -1.0;
	float invDet = 1.0 / det;
	vec3 tvec = ro - v0;
	float u = dot(tvec, p) * invDet;
	if (u < 0.0 || u > 1.0) return -1.0;
	vec3 q = cross(tvec, e1);
	float v = dot(rd, q) * invDet;
	if (v < 0.0 || u + v > 1.0) return -1.0;
	float t = dot(e2, q) * invDet;
	if (t > 0.001) {
		n = normalize(cross(e1, e2));
		if (dot(n, rd) > 0.0) n = -n;
		return t;
	}
	return -1.0;
}

float intersectTri(vec3 ro, vec3 rd, vec3 v0, vec3 v1, vec3 v2, out vec3 n) {
	return intersectTriEdges(ro, rd, v0, v1 - v0, v2 - v0, n);
}

struct Hit {
	float t;
	vec3 pos;
	vec3 localPos;
	vec3 n;
	vec3 albedo;
	vec3 emissive;
	float rough;
	float metal;
	int isSlime;
};

vec3 evalSky(vec3 rd) {
	float h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
	vec3 sky = mix(uSkyHoriz, uSkyTop, pow(h, 0.65));
	float sunDot = max(dot(rd, uSunDir), 0.0);
	sky += uSunCol * pow(sunDot, 128.0) * 4.5;
	sky += uSunCol * pow(sunDot, 8.0) * 0.28;
	return sky;
}

void testStaticBox(int idx, vec3 ro, vec3 rd, vec3 invRd, inout Hit h, inout int hitMat, inout vec2 hitUv) {
	vec4 row0 = texelFetch(uStaticTex, ivec2(idx, 0), 0);
	vec4 row1 = texelFetch(uStaticTex, ivec2(idx, 1), 0);
	vec3 n;
	vec2 res = intersectAABB(ro, invRd, row0.xyz - row1.xyz, row0.xyz + row1.xyz, n);
	if (res.y >= max(res.x, 0.001) && res.x > 0.001 && res.x < h.t) {
		h.t = res.x;
		h.pos = ro + rd * res.x;
		h.localPos = vec3(0.0);
		h.n = n;
		hitMat = int(row0.w + 0.5);
		hitUv = vec2(0.0);
	}
}

bool traceBLAS(vec3 lro, vec3 lrd, vec3 invLrd, bool shadowOnly, inout float bestT, out vec3 outN, out vec3 outLocal) {
	int stack[12];
	int sp = 0;
	stack[sp++] = 0;
	bool anyHit = false;
	outN = vec3(0.0, 1.0, 0.0);
	outLocal = vec3(0.0);

	for (int iter = 0; iter < 32; iter++) {
		if (sp <= 0) break;
		int ni = stack[--sp];
		vec4 r0 = texelFetch(uBlasNodes, ivec2(ni, 0), 0);
		vec4 r1 = texelFetch(uBlasNodes, ivec2(ni, 1), 0);
		if (!hitAABB(lro, invLrd, r0.xyz, r1.xyz, bestT)) continue;

		int leftOrFirst = int(r0.w + 0.5);
		int triCount = int(r1.w + 0.5);
		if (triCount > 0) {
			for (int k = 0; k < 8; k++) {
				if (k >= triCount) break;
				int ti = leftOrFirst + k;
				vec3 v0 = texelFetch(uBlasTris, ivec2(ti, 0), 0).xyz;
				vec3 e1 = texelFetch(uBlasTris, ivec2(ti, 1), 0).xyz;
				vec3 e2 = texelFetch(uBlasTris, ivec2(ti, 2), 0).xyz;
				vec3 tn;
				float tt = intersectTriEdges(lro, lrd, v0, e1, e2, tn);
				if (tt > 0.001 && tt < bestT) {
					bestT = tt;
					outN = tn;
					outLocal = lro + lrd * tt;
					anyHit = true;
					if (shadowOnly) return true;
				}
			}
		} else {
			int leftIdx = leftOrFirst;
			int rightIdx = leftOrFirst + 1;
			vec4 l0 = texelFetch(uBlasNodes, ivec2(leftIdx, 0), 0);
			vec4 l1 = texelFetch(uBlasNodes, ivec2(leftIdx, 1), 0);
			vec4 g0 = texelFetch(uBlasNodes, ivec2(rightIdx, 0), 0);
			vec4 g1 = texelFetch(uBlasNodes, ivec2(rightIdx, 1), 0);
			float dL = hitAABBDist(lro, invLrd, l0.xyz, l1.xyz, bestT);
			float dR = hitAABBDist(lro, invLrd, g0.xyz, g1.xyz, bestT);
			if (dL < dR) {
				if (dR < bestT && sp < 12) stack[sp++] = rightIdx;
				if (dL < bestT && sp < 12) stack[sp++] = leftIdx;
			} else {
				if (dL < bestT && sp < 12) stack[sp++] = leftIdx;
				if (dR < bestT && sp < 12) stack[sp++] = rightIdx;
			}
		}
	}
	return anyHit;
}

void traceTLAS(vec3 ro, vec3 rd, vec3 invRd, bool shadowOnly, inout Hit h, inout int hitMat, inout vec2 hitUv) {
	if (uNumTlasNodes <= 0 || !hitAABB(ro, invRd, uTlasMin, uTlasMax, h.t)) return;
	int stack[6];
	int sp = 0;
	stack[sp++] = 0;

	for (int iter = 0; iter < 12; iter++) {
		if (sp <= 0) break;
		int ni = stack[--sp];
		vec4 r0 = texelFetch(uTlasTex, ivec2(ni, 0), 0);
		vec4 r1 = texelFetch(uTlasTex, ivec2(ni, 1), 0);
		if (!hitAABB(ro, invRd, r0.xyz, r1.xyz, h.t)) continue;

		int leftOrFirst = int(r0.w + 0.5);
		int instCount = int(r1.w + 0.5);
		if (instCount > 0) {
			for (int k = 0; k < 2; k++) {
				if (k >= instCount) break;
				int ii = leftOrFirst + k;
				vec4 i0 = texelFetch(uTlasTex, ivec2(16 + ii, 0), 0);
				vec4 i1 = texelFetch(uTlasTex, ivec2(16 + ii, 1), 0);
				float yaw = i1.y;
				vec3 lro = rotY(ro - i0.xyz, -yaw);
				vec3 lrd = rotY(rd, -yaw);
				vec3 safeLrd = lrd + vec3(1e-7) * step(abs(lrd), vec3(1e-7));
				vec3 invLrd = 1.0 / safeLrd;
				float bestT = h.t;
				vec3 ln;
				vec3 lp;
				if (traceBLAS(lro, lrd, invLrd, shadowOnly, bestT, ln, lp)) {
					h.t = bestT;
					h.pos = ro + rd * bestT;
					h.localPos = lp;
					h.n = normalize(rotY(ln, yaw));
					hitMat = int(i1.x + 0.5);
					hitUv = vec2(0.0);
					if (shadowOnly) return;
				}
			}
		} else {
			if (sp < 6) stack[sp++] = leftOrFirst + 1;
			if (sp < 6) stack[sp++] = leftOrFirst;
		}
	}
}

Hit traceScene(vec3 ro, vec3 rd, bool shadowOnly, bool staticOnly, float maxDist) {
	Hit h;
	h.t = maxDist;
	h.pos = vec3(0.0);
	h.localPos = vec3(0.0);
	h.albedo = vec3(0.0);
	h.emissive = vec3(0.0);
	h.rough = 0.85;
	h.metal = 0.0;
	h.isSlime = 0;
	h.n = vec3(0.0, 1.0, 0.0);

	vec3 safeRd = rd + vec3(1e-7) * step(abs(rd), vec3(1e-7));
	vec3 invRd = 1.0 / safeRd;
	int hitMat = -1;
	vec2 hitUv = vec2(0.0);

	testStaticBox(0, ro, rd, invRd, h, hitMat, hitUv);
	if (shadowOnly && hitMat >= 0) return h;

	for (int g = 0; g < 4; g++) {
		if (!hitAABB(ro, invRd, uGroupMin[g], uGroupMax[g], h.t)) continue;
		int startI = (g == 0) ? 1 : ((g == 1) ? 8 : ((g == 2) ? 13 : 20));
		int endI   = (g == 0) ? 8 : ((g == 1) ? 13 : ((g == 2) ? 20 : 25));
		for (int i = startI; i < endI; i++) {
			if (i >= uNumStatic) break;
			testStaticBox(i, ro, rd, invRd, h, hitMat, hitUv);
			if (shadowOnly && hitMat >= 0) return h;
		}
	}

	if (!staticOnly) {
		traceTLAS(ro, rd, invRd, shadowOnly, h, hitMat, hitUv);
		if (shadowOnly && hitMat >= 0) return h;

		if (uNumBodies > 0 && hitAABB(ro, invRd, uDynMin, uDynMax, h.t)) {
			for (int i = 0; i < 64; i++) {
				if (i >= uNumBodies) break;
				vec4 r0 = texelFetch(uBodyTex, ivec2(i, 0), 0);
				vec4 r2 = texelFetch(uBodyTex, ivec2(i, 2), 0);
				vec3 bPos = r0.xyz;
				float bRad = r2.w;

				vec3 oc = ro - bPos;
				float bDot = dot(oc, rd);
				float cSphere = dot(oc, oc) - bRad * bRad;
				if (cSphere > 0.0 && bDot > 0.0) continue;
				float disc = bDot * bDot - cSphere;
				if (disc < 0.0) continue;

				int typeId = int(r0.w + 0.5);
				if (typeId == 2 || typeId == 3) {
					float tSph = intersectSphere(ro, rd, bPos, bRad);
					if (tSph > 0.001 && tSph < h.t) {
						h.t = tSph;
						h.pos = ro + rd * tSph;
						h.localPos = vec3(0.0);
						h.n = normalize(h.pos - bPos);
						hitMat = (typeId == 2) ? 7 : 8;
						if (shadowOnly) return h;
					}
				} else {
					vec4 quat = texelFetch(uBodyTex, ivec2(i, 1), 0);
					vec3 lro = qinvRot(quat, oc);
					vec3 lrd = qinvRot(quat, rd);
					vec3 safeLrd = lrd + vec3(1e-7) * step(abs(lrd), vec3(1e-7));
					vec3 invLrd = 1.0 / safeLrd;

					if (typeId == 4) {
						vec3 sc = max(r2.xyz, vec3(0.05));
						vec3 ero = lro / sc;
						vec3 erd = lrd / sc;
						float aE = dot(erd, erd);
						float bE = dot(ero, erd);
						float cE = dot(ero, ero) - 1.0;
						float dE = bE * bE - aE * cE;
						if (dE >= 0.0) {
							float tE = (-bE - sqrt(dE)) / aE;
							if (tE > 0.001 && tE < h.t) {
								h.t = tE;
								h.pos = ro + rd * tE;
								h.localPos = vec3(0.0);
								vec3 ep = ero + erd * tE;
								h.n = normalize(qrot(quat, normalize(ep / sc)));
								hitMat = 9;
								if (shadowOnly) return h;
							}
						}
					} else if (typeId == 1) {
						vec3 ln;
						vec2 rB = intersectAABB(lro, invLrd, vec3(-0.07, -0.02, -0.45), vec3(0.07, 0.02, 1.05), ln);
						if (rB.y >= max(rB.x, 0.001) && rB.x > 0.001 && rB.x < h.t) {
							h.t = rB.x; h.pos = ro + rd * rB.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 6;
							if (shadowOnly) return h;
						}
						vec2 rG = intersectAABB(lro, invLrd, vec3(-0.30, -0.045, -0.53), vec3(0.30, 0.045, -0.43), ln);
						if (rG.y >= max(rG.x, 0.001) && rG.x > 0.001 && rG.x < h.t) {
							h.t = rG.x; h.pos = ro + rd * rG.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 11;
							if (shadowOnly) return h;
						}
						vec2 rH = intersectAABB(lro, invLrd, vec3(-0.045, -0.045, -0.95), vec3(0.045, 0.045, -0.53), ln);
						if (rH.y >= max(rH.x, 0.001) && rH.x > 0.001 && rH.x < h.t) {
							h.t = rH.x; h.pos = ro + rd * rH.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 11;
							if (shadowOnly) return h;
						}
					} else {
						vec3 halfE = r2.xyz;
						vec3 ln;
						vec2 res = intersectAABB(lro, invLrd, -halfE, halfE, ln);
						if (res.y >= max(res.x, 0.001) && res.x > 0.001 && res.x < h.t) {
							h.t = res.x;
							h.pos = ro + rd * res.x;
							h.localPos = vec3(0.0);
							h.n = normalize(qrot(quat, ln));
							vec3 lp = (lro + lrd * res.x) / max(halfE, vec3(0.01));
							vec2 buv = abs(ln.x) > 0.5 ? lp.zy : (abs(ln.y) > 0.5 ? lp.xz : lp.xy);
							hitUv = buv * 0.5 + 0.5;
							hitMat = (typeId == 5) ? 5 : 4;
							if (shadowOnly) return h;
						}
					}
				}
			}
		}

		if (uGuardEnabled == 1 && hitAABB(ro, invRd, uGuardMin, uGuardMax, h.t)) {
			for (int bi = 0; bi < 9; bi++) {
				int gx = 64 + bi;
				vec4 g0 = texelFetch(uBodyTex, ivec2(gx, 0), 0);
				vec4 g1 = texelFetch(uBodyTex, ivec2(gx, 1), 0);
				vec4 g2 = texelFetch(uBodyTex, ivec2(gx, 2), 0);
				vec3 lro = qinvRot(g1, ro - g0.xyz);
				vec3 lrd = qinvRot(g1, rd);
				vec3 safeLrd = lrd + vec3(1e-7) * step(abs(lrd), vec3(1e-7));
				vec3 invLrd = 1.0 / safeLrd;
				vec3 ln;
				vec2 res = intersectAABB(lro, invLrd, -g2.xyz, g2.xyz, ln);
				if (res.y >= max(res.x, 0.001) && res.x > 0.001 && res.x < h.t) {
					h.t = res.x;
					h.pos = ro + rd * res.x;
					h.localPos = vec3(0.0);
					h.n = normalize(qrot(g1, ln));
					hitMat = int(g0.w + 0.5);
					hitUv = vec2(0.5);
					if (shadowOnly) return h;
				}
			}
		}

		for (int bi = 0; bi < 2; bi++) {
			if (!hitAABB(ro, invRd, uBannerMin[bi], uBannerMax[bi], h.t)) continue;
			int base = bi * 35;
			for (int r = 0; r < 6; r++) {
				for (int c = 0; c < 4; c++) {
					int i00 = base + r * 5 + c;
					vec3 p00 = texelFetch(uClothTex, ivec2(i00, 0), 0).xyz;
					vec3 p10 = texelFetch(uClothTex, ivec2(i00 + 1, 0), 0).xyz;
					vec3 p01 = texelFetch(uClothTex, ivec2(i00 + 5, 0), 0).xyz;
					vec3 p11 = texelFetch(uClothTex, ivec2(i00 + 6, 0), 0).xyz;
					vec3 tn;
					float t1 = intersectTri(ro, rd, p00, p10, p11, tn);
					if (t1 > 0.001 && t1 < h.t) {
						h.t = t1; h.pos = ro + rd * t1; h.localPos = vec3(0.0); h.n = tn;
						hitUv = vec2((float(c) + 0.5) / 4.0, (float(r) + 0.5) / 6.0);
						hitMat = 10;
						if (shadowOnly) return h;
					}
					float t2 = intersectTri(ro, rd, p00, p11, p01, tn);
					if (t2 > 0.001 && t2 < h.t) {
						h.t = t2; h.pos = ro + rd * t2; h.localPos = vec3(0.0); h.n = tn;
						hitUv = vec2((float(c) + 0.5) / 4.0, (float(r) + 0.5) / 6.0);
						hitMat = 10;
						if (shadowOnly) return h;
					}
				}
			}
		}
	}

	if (hitMat >= 0 && !shadowOnly) {
		vec3 alb; float rough, metal, emiss, isSlime;
		evalGothicMaterial(hitMat, h.pos, h.localPos, h.n, hitUv, -rd, alb, rough, metal, emiss, isSlime);
		h.albedo = alb;
		h.rough = rough;
		h.metal = metal;
		h.emissive = alb * emiss;
		h.isSlime = (isSlime > 0.5) ? 1 : 0;
	}
	return h;
}

bool traceStaticShadow(vec3 ro, vec3 rd, float maxDist) {
	vec3 safeRd = rd + vec3(1e-7) * step(abs(rd), vec3(1e-7));
	vec3 invRd = 1.0 / safeRd;
	vec3 dummyN;
	vec4 r0 = texelFetch(uStaticTex, ivec2(0, 0), 0);
	vec4 r1 = texelFetch(uStaticTex, ivec2(0, 1), 0);
	vec2 b0 = intersectAABB(ro, invRd, r0.xyz - r1.xyz, r0.xyz + r1.xyz, dummyN);
	if (b0.y >= max(b0.x, 0.001) && b0.x > 0.001 && b0.x < maxDist) return true;

	for (int g = 0; g < 4; g++) {
		if (!hitAABB(ro, invRd, uGroupMin[g], uGroupMax[g], maxDist)) continue;
		int startI = (g == 0) ? 1 : ((g == 1) ? 8 : ((g == 2) ? 13 : 20));
		int endI   = (g == 0) ? 8 : ((g == 1) ? 13 : ((g == 2) ? 20 : 25));
		for (int i = startI; i < endI; i++) {
			if (i >= uNumStatic) break;
			vec4 s0 = texelFetch(uStaticTex, ivec2(i, 0), 0);
			vec4 s1 = texelFetch(uStaticTex, ivec2(i, 1), 0);
			vec2 res = intersectAABB(ro, invRd, s0.xyz - s1.xyz, s0.xyz + s1.xyz, dummyN);
			if (res.y >= max(res.x, 0.001) && res.x > 0.001 && res.x < maxDist) return true;
		}
	}
	return false;
}

vec3 evalDirectLightingUnified(ivec2 px, bool useRestir, vec3 p, vec3 n, vec3 viewDir, vec3 albedo, float rough, float metal) {
	vec3 direct = vec3(0.0);

	float ndl = dot(n, uSunDir);
	if (ndl > 0.0 && uSunDir.y > 0.01) {
		vec3 sUp = abs(uSunDir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 sTx = normalize(cross(sUp, uSunDir));
		vec3 sTy = cross(uSunDir, sTx);
		float sr = sqrt(rand()) * 0.026;
		float sa = rand() * 6.2831853;
		vec3 jitter = normalize(uSunDir + (sTx * cos(sa) + sTy * sin(sa)) * sr);
		Hit sh = traceScene(p + n * 0.035, jitter, true, false, 35.0);
		if (sh.t >= 34.9) {
			vec3 halfV = normalize(uSunDir + viewDir);
			float specPow = mix(64.0, 4.0, rough);
			float spec = pow(max(dot(n, halfV), 0.0), specPow) * mix(0.08, 0.9, metal) * (1.0 - rough * 0.7);
			vec3 diffCol = albedo * (1.0 - metal * 0.85);
			vec3 specCol = mix(vec3(1.0), albedo, metal);
			direct += (diffCol * ndl + specCol * spec) * uSunCol * 2.15;
		}
	}

	if (uNumLights <= 0) return direct;

	int chosenId = -1;
	float weightScale = 0.0;

	if (useRestir) {
		vec4 res = texelFetch(uRestirTex, px, 0);
		int lid = int(floor(res.x + 0.5));
		if (lid >= 0 && lid < uNumLights && res.y > 0.0) {
			chosenId = lid;
			weightScale = res.y;
		}
	} else {
		vec3 gMin = vec3(-12.0, -1.0, -12.0);
		vec3 gMax = vec3( 12.0,  9.0,  12.0);
		vec3 uvw = clamp((p - gMin) / (gMax - gMin), vec3(0.0), vec3(0.999));
		ivec3 cell = ivec3(uvw * vec3(16.0, 8.0, 16.0));
		uvec4 ids = texelFetch(uLightGrid, cell, 0);
		uint candIds[4] = uint[4](ids.x, ids.y, ids.z, ids.w);
		float weights[4] = float[4](0.0, 0.0, 0.0, 0.0);
		float totalW = 0.0;
		for (int c = 0; c < 4; c++) {
			uint lid = candIds[c];
			if (lid >= 255u || int(lid) >= uNumLights) continue;
			vec4 l0 = texelFetch(uLightTex, ivec2(int(lid), 0), 0);
			vec4 l1 = texelFetch(uLightTex, ivec2(int(lid), 1), 0);
			vec3 toL = l0.xyz - p;
			float d2 = dot(toL, toL);
			if (d2 > l0.w * l0.w || d2 < 0.03) continue;
			float dist = sqrt(d2);
			float lNdl = max(dot(n, toL / dist), 0.0);
			if (lNdl <= 0.0) continue;
			float w = l1.w * lNdl / (1.0 + d2 * 0.65);
			weights[c] = w;
			totalW += w;
		}
		if (totalW > 0.0001) {
			float pick = rand() * totalW;
			float acc = 0.0;
			for (int c = 0; c < 4; c++) {
				acc += weights[c];
				if (weights[c] > 0.0 && pick <= acc) {
					chosenId = int(candIds[c]);
					float pdf = weights[c] / totalW;
					weightScale = 1.0 / max(pdf, 0.05);
					break;
				}
			}
		}
	}

	if (chosenId >= 0) {
		vec4 l0 = texelFetch(uLightTex, ivec2(chosenId, 0), 0);
		vec4 l1 = texelFetch(uLightTex, ivec2(chosenId, 1), 0);
		vec3 toL = l0.xyz - p;
		float d2 = dot(toL, toL);
		if (d2 <= l0.w * l0.w && d2 >= 0.03) {
			float dist = sqrt(d2);
			vec3 lDir = toL / dist;
			float lNdl = max(dot(n, lDir), 0.0);
			if (lNdl > 0.0) {
				float lightRadius = min(0.20, dist * 0.28);
				vec3 lUp = abs(lDir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
				vec3 lTx = normalize(cross(lUp, lDir));
				vec3 lTy = cross(lDir, lTx);
				float lr = sqrt(rand()) * lightRadius;
				float la = rand() * 6.2831853;
				vec3 samplePos = l0.xyz + (lTx * cos(la) + lTy * sin(la)) * lr;
				vec3 toS = samplePos - p;
				float sDist = length(toS);
				vec3 sDir = toS / max(sDist, 0.0001);
				if (dot(sDir, n) <= 0.01) {
					sDir = lDir;
					sDist = dist;
				}
				float maxT = max(0.01, sDist - 0.36);
				Hit sh = traceScene(p + n * 0.035, sDir, true, false, maxT);
				if (sh.t >= maxT - 0.01) {
					float atten = l1.w / (1.0 + d2 * 0.65);
					direct += albedo * (1.0 - metal * 0.7) * l1.rgb * lNdl * atten * weightScale;
				}
			}
		}
	}

	return direct;
}

vec3 evalVolumetricFog(vec3 ro, vec3 rd, float maxDist) {
	if (uFogDensity <= 0.005 || uSunDir.y <= 0.02) return vec3(0.0);
	const int STEPS = 6;
	float marchDist = min(maxDist, 19.0);
	float stepLen = marchDist / float(STEPS);
	float offset = rand() * stepLen;
	float phase = 0.25 + 0.75 * pow(max(dot(rd, uSunDir), 0.0), 4.0);
	vec3 accum = vec3(0.0);

	for (int i = 0; i < STEPS; i++) {
		float t = offset + float(i) * stepLen;
		vec3 sp = ro + rd * t;
		if (!traceStaticShadow(sp, uSunDir, 32.0)) {
			accum += uSunCol * phase * stepLen;
		}
	}
	return accum * uFogDensity * 0.048;
}

void main() {
	ivec2 px = ivec2(gl_FragCoord.xy);
	uvec3 h3 = pcg3d(uvec3(uint(px.x), uint(px.y), uint(uFrame) * 3u));
	rngState = h3.x | 1u;

	uvec3 tileHash = pcg3d(uvec3(uint(px.x >> 6), uint(px.y >> 6), uint(uFrame >> 6)));
	ivec2 tileOff = ivec2(int(tileHash.x & 63u), int(tileHash.y & 63u));
	ivec2 bnCoord = (px + tileOff) & 63;
	vec4 bnRaw = texelFetch(uBlueNoise, bnCoord, 0);
	float fIdx = float(uFrame & 1023);
	blueSample = fract(bnRaw + fIdx * vec4(0.754877666, 0.569840291, 0.618033989, 0.381966011));
	blueTap = 0;

	vec4 gPosD  = texelFetch(uGPosDepth, px, 0);
	vec4 gNormR = texelFetch(uGNormRough, px, 0);
	vec4 gAlbE  = texelFetch(uGAlbedoEmiss, px, 0);
	vec4 gMotM  = texelFetch(uGMotionMeta, px, 0);

	vec2 ndc = (vUv * 2.0 - 1.0) - uJitterNdc;
	vec3 camRd = normalize(uCamFwd + ndc.x * uAspect * uTanHalfFov * uCamRight + ndc.y * uTanHalfFov * uCamUp);
	float depth = gPosD.w;

	if (depth <= 0.0001) {
		vec3 sky = evalSky(camRd) + evalVolumetricFog(uCamPos, camRd, 22.0);
		outColor = vec4(sky, 0.0);
		return;
	}

	vec3 radiance = gAlbE.rgb * gAlbE.w;
	vec3 throughput = vec3(1.0);
	vec3 curPos = gPosD.xyz;
	vec3 curN = normalize(gNormR.xyz);
	vec3 curRd = camRd;
	float curRough = gNormR.w;
	float curMetal = gMotM.z;
	vec3 curAlb = gAlbE.rgb;
	bool curSlime = gMotM.w > 0.5;

	int totalIters = (uGiMode == 2) ? 3 : 2;
	for (int b = 0; b < 3; b++) {
		if (b >= totalIters) break;

		radiance += throughput * evalDirectLightingUnified(px, b == 0 && uUseRestir == 1, curPos, curN, -curRd, curAlb, curRough, curMetal);
		if (b + 1 >= totalIters) break;

		float fresnel = pow(1.0 - max(dot(curN, -curRd), 0.0), 4.0);
		float specChance = curSlime ? (0.35 + 0.55 * fresnel) : clamp(curMetal + fresnel * (1.0 - curRough) * 0.45, 0.0, 0.92);

		vec3 nextRd;
		if (rand() < specChance) {
			vec3 refl = reflect(curRd, curN);
			nextRd = normalize(mix(refl, randHemisphere(curN), curRough * curRough));
			throughput *= mix(vec3(1.0), curAlb, curMetal);
		} else {
			nextRd = randHemisphere(curN);
			throughput *= curAlb;
		}

		Hit h = traceScene(curPos + curN * 0.035, nextRd, false, false, 32.0);
		if (h.t >= 31.9) {
			radiance += throughput * evalSky(nextRd) * 0.85;
			break;
		}

		radiance += throughput * h.emissive;

		if (uGiMode == 0 && b == 0) {
			vec4 prevClip = uPrevViewProj * vec4(h.pos, 1.0);
			if (prevClip.w > 0.1) {
				vec2 prevUv = (prevClip.xy / prevClip.w) * 0.5 + 0.5;
				if (prevUv.x > 0.01 && prevUv.x < 0.99 && prevUv.y > 0.01 && prevUv.y < 0.99) {
					ivec2 ppx = clamp(ivec2(prevUv * uRes), ivec2(0), ivec2(uRes) - 1);
					vec4 prevRadi = texelFetch(uPrevRadiTex, ppx, 0);
					float expDepth = length(h.pos - uPrevCamPos);
					if (prevRadi.a > 0.001 && abs(prevRadi.a - expDepth) < 0.55) {
						radiance += throughput * min(prevRadi.rgb, vec3(6.0)) * 0.88;
						break;
					}
				}
			}
		}

		curPos = h.pos;
		curN = h.n;
		curRd = nextRd;
		curRough = h.rough;
		curMetal = h.metal;
		curAlb = h.albedo;
		curSlime = (h.isSlime == 1);
	}

	radiance += evalVolumetricFog(uCamPos, camRd, depth);
	radiance = min(radiance, vec3(12.0));
	outColor = vec4(radiance, depth);
}
