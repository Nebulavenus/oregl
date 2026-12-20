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
	vec2 uv;
	int hitMat;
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
	vec4 root0 = texelFetch(uBlasNodes, ivec2(0, 0), 0);
	vec4 root1 = texelFetch(uBlasNodes, ivec2(0, 1), 0);
	if (!hitAABB(lro, invLrd, root0.xyz, root1.xyz, bestT)) return false;

	uint stkLo = 0u;
	uint stkHi = 0u;
	int sp = 1;
	int triCur = 0;
	int triEnd = 0;
	bool anyHit = false;
	outN = vec3(0.0, 1.0, 0.0);
	outLocal = vec3(0.0);

	int noUnroll = (uFrame < -1) ? 1000 : 0;
	int blasLimit = (uNumTlasNodes > 0 ? 96 : 0) + noUnroll;
	for (int iter = 0; iter < blasLimit; iter++) {
		if (triCur < triEnd) {
			int ti = triCur++;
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
				if (shadowOnly) break;
			}
			continue;
		}
		if (sp <= 0) break;
		int ni = int(stkLo & 127u);
		stkLo = (stkLo >> 7u) | (stkHi << 25u);
		stkHi >>= 7u;
		sp--;
		vec4 r0 = texelFetch(uBlasNodes, ivec2(ni, 0), 0);
		vec4 r1 = texelFetch(uBlasNodes, ivec2(ni, 1), 0);
		if (!hitAABB(lro, invLrd, r0.xyz, r1.xyz, bestT)) continue;

		int leftOrFirst = int(r0.w + 0.5);
		int triCount = int(r1.w + 0.5);
		if (triCount > 0) {
			triCur = leftOrFirst;
			triEnd = leftOrFirst + min(triCount, 8);
		} else {
			int leftIdx = leftOrFirst;
			int rightIdx = leftOrFirst + 1;
			vec4 l0 = texelFetch(uBlasNodes, ivec2(leftIdx, 0), 0);
			vec4 l1 = texelFetch(uBlasNodes, ivec2(leftIdx, 1), 0);
			vec4 g0 = texelFetch(uBlasNodes, ivec2(rightIdx, 0), 0);
			vec4 g1 = texelFetch(uBlasNodes, ivec2(rightIdx, 1), 0);
			float dL = hitAABBDist(lro, invLrd, l0.xyz, l1.xyz, bestT);
			float dR = hitAABBDist(lro, invLrd, g0.xyz, g1.xyz, bestT);
			int firstPush = (dL < dR) ? rightIdx : leftIdx;
			float firstD = (dL < dR) ? dR : dL;
			int secondPush = (dL < dR) ? leftIdx : rightIdx;
			float secondD = (dL < dR) ? dL : dR;
			if (firstD < bestT && sp < 9) {
				stkHi = (stkHi << 7u) | (stkLo >> 25u);
				stkLo = (stkLo << 7u) | (uint(firstPush) & 127u);
				sp++;
			}
			if (secondD < bestT && sp < 9) {
				stkHi = (stkHi << 7u) | (stkLo >> 25u);
				stkLo = (stkLo << 7u) | (uint(secondPush) & 127u);
				sp++;
			}
		}
	}
	return anyHit;
}

void traceTLAS(vec3 ro, vec3 rd, vec3 invRd, bool shadowOnly, inout Hit h, inout int hitMat, inout vec2 hitUv) {
	if (uNumTlasNodes <= 0 || !hitAABB(ro, invRd, uTlasMin, uTlasMax, h.t)) return;
	int noUnroll = (uFrame < -1) ? 1000 : 0;
	int instLimit = (uNumTlasNodes > 0 ? 4 : 0) + noUnroll;
	for (int ii = 0; ii < instLimit; ii++) {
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
			if (shadowOnly) break;
		}
	}
}

Hit traceScene(vec3 ro, vec3 rd, bool shadowOnly, float maxDist) {
	Hit h;
	h.t = maxDist;
	h.pos = vec3(0.0);
	h.localPos = vec3(0.0);
	h.n = vec3(0.0, 1.0, 0.0);
	h.uv = vec2(0.0);
	h.hitMat = -1;

	vec3 safeRd = rd + vec3(1e-7) * step(abs(rd), vec3(1e-7));
	vec3 invRd = 1.0 / safeRd;
	int hitMat = -1;
	vec2 hitUv = vec2(0.0);
	int noUnroll = (uFrame < -1) ? 1000 : 0;
	bool shadowDone = false;

	testStaticBox(0, ro, rd, invRd, h, hitMat, hitUv);
	if (shadowOnly && hitMat >= 0) shadowDone = true;

	if (!shadowDone) {
		int staticLimit = min(uNumStatic, 25) + noUnroll;
		for (int i = 1; i < staticLimit; i++) {
			if (i == 1 && !hitAABB(ro, invRd, uGroupMin[0], uGroupMax[0], h.t)) { i = 7; continue; }
			if (i == 8 && !hitAABB(ro, invRd, uGroupMin[1], uGroupMax[1], h.t)) { i = 12; continue; }
			if (i == 13 && !hitAABB(ro, invRd, uGroupMin[2], uGroupMax[2], h.t)) { i = 19; continue; }
			if (i == 20 && !hitAABB(ro, invRd, uGroupMin[3], uGroupMax[3], h.t)) { break; }
			testStaticBox(i, ro, rd, invRd, h, hitMat, hitUv);
			if (shadowOnly && hitMat >= 0) { shadowDone = true; break; }
		}
	}

	if (!shadowDone) {
		traceTLAS(ro, rd, invRd, shadowOnly, h, hitMat, hitUv);
		if (shadowOnly && hitMat >= 0) shadowDone = true;
	}

	if (!shadowDone && uNumBodies > 0 && hitAABB(ro, invRd, uDynMin, uDynMax, h.t)) {
		int bodyLimit = min(uNumBodies, 64) + noUnroll;
		for (int i = 0; i < bodyLimit; i++) {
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
					if (shadowOnly) { shadowDone = true; break; }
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
							if (shadowOnly) { shadowDone = true; break; }
						}
					}
				} else if (typeId == 1) {
					vec3 ln;
					vec2 rB = intersectAABB(lro, invLrd, vec3(-0.07, -0.02, -0.45), vec3(0.07, 0.02, 1.05), ln);
					if (rB.y >= max(rB.x, 0.001) && rB.x > 0.001 && rB.x < h.t) {
						h.t = rB.x; h.pos = ro + rd * rB.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 6;
						if (shadowOnly) { shadowDone = true; break; }
					}
					vec2 rG = intersectAABB(lro, invLrd, vec3(-0.30, -0.045, -0.53), vec3(0.30, 0.045, -0.43), ln);
					if (rG.y >= max(rG.x, 0.001) && rG.x > 0.001 && rG.x < h.t) {
						h.t = rG.x; h.pos = ro + rd * rG.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 11;
						if (shadowOnly) { shadowDone = true; break; }
					}
					vec2 rH = intersectAABB(lro, invLrd, vec3(-0.045, -0.045, -0.95), vec3(0.045, 0.045, -0.53), ln);
					if (rH.y >= max(rH.x, 0.001) && rH.x > 0.001 && rH.x < h.t) {
						h.t = rH.x; h.pos = ro + rd * rH.x; h.localPos = vec3(0.0); h.n = normalize(qrot(quat, ln)); hitMat = 11;
						if (shadowOnly) { shadowDone = true; break; }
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
						if (shadowOnly) { shadowDone = true; break; }
					}
				}
			}
		}
	}

	if (!shadowDone && uGuardEnabled == 1 && hitAABB(ro, invRd, uGuardMin, uGuardMax, h.t)) {
		int boneLimit = (uGuardEnabled == 1 ? 9 : 0) + noUnroll;
		for (int bi = 0; bi < boneLimit; bi++) {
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
				if (shadowOnly) { shadowDone = true; break; }
			}
		}
	}

	if (!shadowDone) {
		int quadLimit = (uNumStatic > 0 ? 48 : 0) + noUnroll;
		for (int q = 0; q < quadLimit; q++) {
			if (q == 0 && !hitAABB(ro, invRd, uBannerMin[0], uBannerMax[0], h.t)) { q = 23; continue; }
			if (q == 24 && !hitAABB(ro, invRd, uBannerMin[1], uBannerMax[1], h.t)) { break; }
			int bi = (q >= 24) ? 1 : 0;
			int lq = (q >= 24) ? (q - 24) : q;
			int r = lq >> 2;
			int c = lq & 3;
			int i00 = bi * 35 + r * 5 + c;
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
				if (shadowOnly) { shadowDone = true; break; }
			}
			float t2 = intersectTri(ro, rd, p00, p11, p01, tn);
			if (t2 > 0.001 && t2 < h.t) {
				h.t = t2; h.pos = ro + rd * t2; h.localPos = vec3(0.0); h.n = tn;
				hitUv = vec2((float(c) + 0.5) / 4.0, (float(r) + 0.5) / 6.0);
				hitMat = 10;
				if (shadowOnly) { shadowDone = true; break; }
			}
		}
	}

	h.uv = hitUv;
	h.hitMat = hitMat;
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

	int noUnroll = (uFrame < -1) ? 1000 : 0;
	int staticLimit = min(uNumStatic, 25) + noUnroll;
	for (int i = 1; i < staticLimit; i++) {
		if (i == 1 && !hitAABB(ro, invRd, uGroupMin[0], uGroupMax[0], maxDist)) { i = 7; continue; }
		if (i == 8 && !hitAABB(ro, invRd, uGroupMin[1], uGroupMax[1], maxDist)) { i = 12; continue; }
		if (i == 13 && !hitAABB(ro, invRd, uGroupMin[2], uGroupMax[2], maxDist)) { i = 19; continue; }
		if (i == 20 && !hitAABB(ro, invRd, uGroupMin[3], uGroupMax[3], maxDist)) { break; }
		vec4 s0 = texelFetch(uStaticTex, ivec2(i, 0), 0);
		vec4 s1 = texelFetch(uStaticTex, ivec2(i, 1), 0);
		vec2 res = intersectAABB(ro, invRd, s0.xyz - s1.xyz, s0.xyz + s1.xyz, dummyN);
		if (res.y >= max(res.x, 0.001) && res.x > 0.001 && res.x < maxDist) return true;
	}
	return false;
}

void pickDirectLight(ivec2 px, bool useRestir, vec3 p, vec3 n, out int chosenId, out float weightScale) {
	chosenId = -1;
	weightScale = 0.0;
	if (uNumLights <= 0) return;

	if (useRestir) {
		vec4 res = texelFetch(uRestirTex, px, 0);
		int lid = int(floor(res.x + 0.5));
		if (lid >= 0 && lid < uNumLights && res.y > 0.0) {
			chosenId = lid;
			weightScale = res.y;
		}
		return;
	}

	vec3 gMin = vec3(-12.0, -1.0, -12.0);
	vec3 gMax = vec3( 12.0,  9.0,  12.0);
	vec3 uvw = clamp((p - gMin) / (gMax - gMin), vec3(0.0), vec3(0.999));
	ivec3 cell = ivec3(uvw * vec3(16.0, 8.0, 16.0));
	uvec4 ids = texelFetch(uLightGrid, cell, 0);
	float totalW = 0.0;
	float chosenW = 0.0;
	int noUnroll = (uFrame < -1) ? 1000 : 0;
	for (int c = 0; c < 4 + noUnroll; c++) {
		uint lid = (c == 0) ? ids.x : ((c == 1) ? ids.y : ((c == 2) ? ids.z : ids.w));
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
		totalW += w;
		if (rand() * totalW <= w) {
			chosenId = int(lid);
			chosenW = w;
		}
	}
	if (chosenId >= 0 && totalW > 0.0001) {
		float pdf = chosenW / totalW;
		weightScale = 1.0 / max(pdf, 0.05);
	}
}

vec3 evalVolumetricFog(vec3 ro, vec3 rd, float maxDist) {
	if (uFogDensity <= 0.005 || uSunDir.y <= 0.02) return vec3(0.0);
	const int STEPS = 6;
	float marchDist = min(maxDist, 19.0);
	float stepLen = marchDist / float(STEPS);
	float offset = rand() * stepLen;
	float phase = 0.25 + 0.75 * pow(max(dot(rd, uSunDir), 0.0), 4.0);
	vec3 accum = vec3(0.0);

	int fogSteps = (uFogDensity > 0.005 ? STEPS : 0) + ((uFrame < -1) ? 1000 : 0);
	for (int i = 0; i < fogSteps; i++) {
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

	vec3 radiance = vec3(0.0);
	float fogDist = 22.0;

	if (depth <= 0.0001) {
		radiance = evalSky(camRd);
	} else {
		fogDist = depth;
		radiance = gAlbE.rgb * gAlbE.w;
		vec3 throughput = vec3(1.0);
		vec3 curPos = gPosD.xyz;
		vec3 curN = normalize(gNormR.xyz);
		vec3 curRd = camRd;
		float curRough = gNormR.w;
		float curMetal = gMotM.z;
		vec3 curAlb = gAlbE.rgb;
		bool curSlime = gMotM.w > 0.5;

		int totalIters = (uGiMode == 2) ? 3 : 2;
		int maxSteps = totalIters * 3 + ((uFrame < -1) ? 1000 : 0);
		int bounce = 0;
		int phase = 0;

		for (int step = 0; step < maxSteps; step++) {
			bool needTrace = false;
			bool rayShadow = true;
			vec3 rayRo = curPos + curN * 0.035;
			vec3 rayRd = vec3(0.0, 1.0, 0.0);
			float rayMaxT = 35.0;
			vec3 pendingCol = vec3(0.0);
			int curPhase = phase;

			if (curPhase == 0) {
				phase = 1;
				float ndl = dot(curN, uSunDir);
				if (ndl > 0.0 && uSunDir.y > 0.01) {
					vec3 sUp = abs(uSunDir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
					vec3 sTx = normalize(cross(sUp, uSunDir));
					vec3 sTy = cross(uSunDir, sTx);
					float sr = sqrt(rand()) * 0.026;
					float sa = rand() * 6.2831853;
					rayRd = normalize(uSunDir + (sTx * cos(sa) + sTy * sin(sa)) * sr);
					rayMaxT = 35.0;
					rayShadow = true;
					vec3 halfV = normalize(uSunDir - curRd);
					float specPow = mix(64.0, 4.0, curRough);
					float spec = pow(max(dot(curN, halfV), 0.0), specPow) * mix(0.08, 0.9, curMetal) * (1.0 - curRough * 0.7);
					vec3 diffCol = curAlb * (1.0 - curMetal * 0.85);
					vec3 specCol = mix(vec3(1.0), curAlb, curMetal);
					pendingCol = (diffCol * ndl + specCol * spec) * uSunCol * 2.15;
					needTrace = true;
				}
			} else if (curPhase == 1) {
				phase = 2;
				int chosenId;
				float weightScale;
				pickDirectLight(px, bounce == 0 && uUseRestir == 1, curPos, curN, chosenId, weightScale);
				if (chosenId >= 0) {
					vec4 l0 = texelFetch(uLightTex, ivec2(chosenId, 0), 0);
					vec4 l1 = texelFetch(uLightTex, ivec2(chosenId, 1), 0);
					vec3 toL = l0.xyz - curPos;
					float d2 = dot(toL, toL);
					if (d2 <= l0.w * l0.w && d2 >= 0.03) {
						float dist = sqrt(d2);
						vec3 lDir = toL / dist;
						float lNdl = max(dot(curN, lDir), 0.0);
						if (lNdl > 0.0) {
							float lightRadius = min(0.20, dist * 0.28);
							vec3 lUp = abs(lDir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
							vec3 lTx = normalize(cross(lUp, lDir));
							vec3 lTy = cross(lDir, lTx);
							float lr = sqrt(rand()) * lightRadius;
							float la = rand() * 6.2831853;
							vec3 samplePos = l0.xyz + (lTx * cos(la) + lTy * sin(la)) * lr;
							vec3 toS = samplePos - curPos;
							float sDist = length(toS);
							vec3 sDir = toS / max(sDist, 0.0001);
							if (dot(sDir, curN) <= 0.01) {
								sDir = lDir;
								sDist = dist;
							}
							rayRd = sDir;
							rayMaxT = max(0.01, sDist - 0.36);
							rayShadow = true;
							float atten = l1.w / (1.0 + d2 * 0.65);
							pendingCol = curAlb * (1.0 - curMetal * 0.7) * l1.rgb * lNdl * atten * weightScale;
							needTrace = true;
						}
					}
				}
			} else {
				if (bounce + 1 >= totalIters) break;
				float fresnel = pow(1.0 - max(dot(curN, -curRd), 0.0), 4.0);
				float specChance = curSlime ? (0.35 + 0.55 * fresnel) : clamp(curMetal + fresnel * (1.0 - curRough) * 0.45, 0.0, 0.92);
				if (rand() < specChance) {
					vec3 refl = reflect(curRd, curN);
					rayRd = normalize(mix(refl, randHemisphere(curN), curRough * curRough));
					throughput *= mix(vec3(1.0), curAlb, curMetal);
				} else {
					rayRd = randHemisphere(curN);
					throughput *= curAlb;
				}
				rayMaxT = 32.0;
				rayShadow = false;
				needTrace = true;
			}

			if (needTrace) {
				Hit h = traceScene(rayRo, rayRd, rayShadow, rayMaxT);
				if (curPhase == 0) {
					if (h.t >= 34.9) {
						radiance += throughput * pendingCol;
					}
				} else if (curPhase == 1) {
					if (h.t >= rayMaxT - 0.01) {
						radiance += throughput * pendingCol;
					}
				} else {
					if (h.t >= 31.9) {
						radiance += throughput * evalSky(rayRd) * 0.85;
						break;
					}
					vec3 alb = vec3(0.0);
					float rough = 0.85, metal = 0.0, emiss = 0.0, isSlime = 0.0;
					if (h.hitMat >= 0) {
						evalGothicMaterial(h.hitMat, h.pos, h.localPos, h.n, h.uv, -rayRd, alb, rough, metal, emiss, isSlime);
					}
					radiance += throughput * (alb * emiss);

					if (uGiMode == 0 && bounce == 0) {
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
					curRd = rayRd;
					curRough = rough;
					curMetal = metal;
					curAlb = alb;
					curSlime = (isSlime > 0.5);
					bounce += 1;
					phase = 0;
				}
			}
		}
	}

	radiance += evalVolumetricFog(uCamPos, camRd, fogDist);
	if (depth > 0.0001) {
		radiance = min(radiance, vec3(12.0));
	}
	outColor = vec4(radiance, depth <= 0.0001 ? 0.0 : depth);
}
