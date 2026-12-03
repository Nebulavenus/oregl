package gothic_rt

VERT_QUAD :: `#version 300 es
precision highp float;
out vec2 vUv;
void main() {
	vec2 p = vec2((gl_VertexID & 1) * 2, (gl_VertexID >> 1) * 2);
	vUv = p;
	gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
`

VERT_GBUFFER_INST :: `#version 300 es
precision highp float;

layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aUv;
layout(location = 4) in vec4 aInstPosMat;
layout(location = 5) in vec4 aInstQuat;
layout(location = 6) in vec4 aInstScale;
layout(location = 7) in vec4 aInstLocalOff;
layout(location = 8) in vec4 aInstPrevPos;
layout(location = 9) in vec4 aInstPrevQuat;
layout(location = 10) in vec4 aInstPrevScale;

layout(std140) uniform CameraBlock {
	mat4 uViewProj;
	mat4 uUnjitteredVP;
	mat4 uPrevViewProj;
	vec4 uCamPos;
};

out vec3 vWorldPos;
out vec3 vWorldNormal;
out vec2 vUv;
out vec3 vLocalPos;
out vec4 vCurrClip;
out vec4 vPrevClip;
flat out int vMatMode;

vec3 qrot(vec4 q, vec3 v) {
	vec3 t = 2.0 * cross(q.xyz, v);
	return v + q.w * t + cross(q.xyz, t);
}

void main() {
	vec3 localP = aPos * aInstScale.xyz + aInstLocalOff.xyz;
	vec3 prevLocalP = aPos * aInstPrevScale.xyz + aInstLocalOff.xyz;
	vec3 wPos = aInstPosMat.xyz + qrot(aInstQuat, localP);
	vec3 prevWPos = aInstPrevPos.xyz + qrot(aInstPrevQuat, prevLocalP);
	vec3 invScaleN = aNormal / max(aInstScale.xyz, vec3(0.001));
	vec3 wNorm = normalize(qrot(aInstQuat, normalize(invScaleN)));

	vWorldPos = wPos;
	vWorldNormal = wNorm;
	vUv = aUv;
	vLocalPos = aPos;
	vMatMode = int(aInstPosMat.w + 0.5);
	vCurrClip = uUnjitteredVP * vec4(wPos, 1.0);
	vPrevClip = uPrevViewProj * vec4(prevWPos, 1.0);
	gl_Position = uViewProj * vec4(wPos, 1.0);
}
`

VERT_GBUFFER_CLOTH :: `#version 300 es
precision highp float;

layout(location = 0) in vec3 aPos;
layout(location = 1) in vec3 aNormal;
layout(location = 2) in vec2 aUv;
layout(location = 3) in vec3 aPrevPos;

layout(std140) uniform CameraBlock {
	mat4 uViewProj;
	mat4 uUnjitteredVP;
	mat4 uPrevViewProj;
	vec4 uCamPos;
};

out vec3 vWorldPos;
out vec3 vWorldNormal;
out vec2 vUv;
out vec3 vLocalPos;
out vec4 vCurrClip;
out vec4 vPrevClip;
flat out int vMatMode;

void main() {
	vWorldPos = aPos;
	vWorldNormal = normalize(aNormal);
	vUv = aUv;
	vLocalPos = aPos;
	vMatMode = 10;
	vCurrClip = uUnjitteredVP * vec4(aPos, 1.0);
	vPrevClip = uPrevViewProj * vec4(aPrevPos, 1.0);
	gl_Position = uViewProj * vec4(aPos, 1.0);
}
`

GLSL_GOTHIC_MATERIALS :: `
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void evalGothicMaterial(int matMode, vec3 wPos, vec3 localPos, vec3 n, vec2 uv, vec3 viewDir,
                        out vec3 albedo, out float rough, out float metal, out float emiss, out float isSlime) {
	albedo = vec3(0.5);
	rough = 0.85;
	metal = 0.0;
	emiss = 0.0;
	isSlime = 0.0;

	if (matMode == 0) {
		vec2 p = floor(wPos.xz * 8.0);
		vec2 brick = vec2(floor(p.x / 4.0), floor(p.y / 3.0));
		float shift = mod(brick.y, 2.0) * 2.0;
		vec2 cell = vec2(mod(p.x + shift, 4.0), mod(p.y, 3.0));
		float mortar = (cell.x < 0.5 || cell.y < 0.5) ? 0.0 : 1.0;
		float h = hash21(vec2(floor((p.x + shift) / 4.0), brick.y));
		float grain = hash21(p) * 0.14;
		vec3 stone = mix(vec3(0.22, 0.23, 0.26), vec3(0.35, 0.34, 0.33), h) + grain - 0.07;
		float moss = smoothstep(0.72, 0.92, hash21(floor(wPos.xz * 1.5)));
		stone = mix(stone, vec3(0.16, 0.25, 0.14), moss * 0.35);
		albedo = mix(vec3(0.08, 0.08, 0.09), stone, mortar);
		rough = mix(0.95, 0.72, mortar);
	} else if (matMode == 1 || matMode == 2) {
		vec2 tc = abs(n.x) > 0.5 ? wPos.zy : (abs(n.z) > 0.5 ? wPos.xy : wPos.xz);
		vec2 p = floor(tc * 8.0);
		float row = floor(p.y / 3.0);
		float shift = mod(row, 2.0) * 3.0;
		vec2 cell = vec2(mod(p.x + shift, 6.0), mod(p.y, 3.0));
		float mortar = (cell.x < 0.5 || cell.y < 0.5) ? 0.0 : 1.0;
		float h = hash21(vec2(floor((p.x + shift) / 6.0), row));
		float grain = hash21(p) * 0.12 - 0.06;
		vec3 warmStone = matMode == 2
			? mix(vec3(0.32, 0.30, 0.27), vec3(0.45, 0.42, 0.37), h)
			: mix(vec3(0.26, 0.25, 0.23), vec3(0.38, 0.36, 0.33), h);
		float damp = smoothstep(0.0, 1.4, wPos.y);
		albedo = mix(vec3(0.09, 0.09, 0.10), warmStone + grain, mortar) * mix(0.68, 1.0, damp);
		rough = 0.86;
	} else if (matMode == 3) {
		vec2 tc = abs(n.y) > 0.5 ? wPos.xz : (abs(n.x) > 0.5 ? wPos.zy : wPos.xy);
		vec2 p = floor(tc * 10.0);
		float h = hash21(p) * 0.09;
		albedo = vec3(0.18, 0.19, 0.22) + h;
		rough = 0.65;
		metal = 0.08;
	} else if (matMode == 4) {
		vec2 p = floor(uv * 16.0);
		float border = (p.x < 2.0 || p.x >= 14.0 || p.y < 2.0 || p.y >= 14.0) ? 1.0 : 0.0;
		float plankSeam = mod(p.y, 4.0) < 0.5 ? 1.0 : 0.0;
		float diag = abs(p.x - p.y) < 1.3 ? 1.0 : 0.0;
		float grain = hash21(vec2(p.x * 0.35, p.y)) * 0.14;
		vec3 wood = vec3(0.46, 0.29, 0.14) + grain - 0.05;
		vec3 trim = vec3(0.28, 0.17, 0.08) + grain * 0.5;
		albedo = mix(wood, trim, clamp(border + diag * 0.7, 0.0, 1.0));
		albedo *= mix(1.0, 0.55, plankSeam * (1.0 - border));
		rough = 0.78;
	} else if (matMode == 5) {
		vec2 p = floor(uv * 16.0);
		float band = (abs(p.y - 3.5) < 1.2 || abs(p.y - 12.5) < 1.2) ? 1.0 : 0.0;
		float stave = mod(p.x, 3.0) < 0.5 ? 0.65 : 1.0;
		float grain = hash21(p) * 0.10;
		vec3 oak = (vec3(0.32, 0.19, 0.10) + grain) * stave;
		vec3 iron = vec3(0.16, 0.17, 0.19) + grain * 0.5;
		albedo = mix(oak, iron, band);
		rough = mix(0.75, 0.32, band);
		metal = mix(0.0, 0.85, band);
	} else if (matMode == 6) {
		albedo = vec3(0.78, 0.82, 0.88);
		rough = 0.18;
		metal = 0.94;
	} else if (matMode == 11) {
		albedo = vec3(0.62, 0.44, 0.18);
		rough = 0.32;
		metal = 0.82;
	} else if (matMode == 12) {
		float bowl = smoothstep(0.90, 1.00, localPos.y) * smoothstep(0.35, 0.85, n.y);
		albedo = mix(vec3(0.20, 0.19, 0.22), vec3(1.0, 0.45, 0.08), bowl * 0.85);
		rough = mix(0.38, 0.16, bowl);
		metal = mix(0.84, 0.05, bowl);
		emiss = bowl * 3.0;
	} else if (matMode == 7) {
		float core = 0.60 + 0.65 * pow(max(dot(n, viewDir), 0.0), 1.4);
		albedo = vec3(1.0, 0.42, 0.08);
		rough = 0.15;
		emiss = 3.2 * core;
	} else if (matMode == 8) {
		float core = 0.60 + 0.65 * pow(max(dot(n, viewDir), 0.0), 1.4);
		albedo = vec3(0.18, 0.78, 1.0);
		rough = 0.15;
		emiss = 3.2 * core;
	} else if (matMode == 9) {
		albedo = vec3(0.18, 0.85, 0.34);
		rough = 0.08;
		metal = 0.10;
		emiss = 0.06;
		isSlime = 1.0;
	} else if (matMode == 10) {
		vec2 p = floor(uv * vec2(12.0, 24.0));
		float goldTrim = (p.x < 1.5 || p.x >= 10.5 || p.y >= 22.0) ? 1.0 : 0.0;
		float cx = abs(p.x - 5.5);
		float cy = abs(p.y - 10.5);
		float crossEmblem = ((cx < 1.1 && cy < 4.5) || (cy < 1.1 && cx < 3.2)) ? 1.0 : 0.0;
		float weave = hash21(p) * 0.08;
		vec3 crimson = vec3(0.58, 0.07, 0.08) + weave;
		vec3 gold = vec3(0.84, 0.66, 0.18) + weave * 0.5;
		albedo = mix(crimson, gold, clamp(goldTrim + crossEmblem, 0.0, 1.0));
		rough = mix(0.90, 0.42, clamp(goldTrim + crossEmblem, 0.0, 1.0));
		metal = mix(0.0, 0.45, clamp(goldTrim + crossEmblem, 0.0, 1.0));
	}
}
`

GLSL_PCG3D :: `
uvec3 pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return v;
}
`

FRAG_GBUFFER :: `#version 300 es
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
` + GLSL_GOTHIC_MATERIALS + `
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
`

FRAG_RESTIR_TEMP :: `#version 300 es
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
` + GLSL_PCG3D + `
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
`

FRAG_RESTIR_SPATIAL :: `#version 300 es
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
` + GLSL_PCG3D + `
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
`

FRAG_RT :: `#version 300 es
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
` + GLSL_GOTHIC_MATERIALS + GLSL_PCG3D + `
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
`

FRAG_ACCUM :: `#version 300 es
precision highp float;

in vec2 vUv;
layout(location = 0) out vec4 outAccum;
layout(location = 1) out vec4 outHistLen;

uniform sampler2D uCurrTex;
uniform sampler2D uHistTex;
uniform sampler2D uPrevHistLenTex;
uniform sampler2D uGPosDepth;
uniform sampler2D uGMotionMeta;
uniform vec2 uRes;
uniform float uDenoiseBlend;

void main() {
	ivec2 px = ivec2(gl_FragCoord.xy);
	ivec2 maxPx = ivec2(uRes) - 1;

	vec4 curr = texelFetch(uCurrTex, px, 0);
	float currDepth = texelFetch(uGPosDepth, px, 0).w;
	vec2 motion = texelFetch(uGMotionMeta, px, 0).xy;

	if (uDenoiseBlend <= 0.001) {
		outAccum = curr;
		outHistLen = vec4(1.0 / 16.0, 0.0, 0.0, 1.0);
		return;
	}

	vec3 m1 = vec3(0.0);
	vec3 m2 = vec3(0.0);
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec3 c = texelFetch(uCurrTex, clamp(px + ivec2(dx, dy), ivec2(0), maxPx), 0).rgb;
			m1 += c;
			m2 += c * c;
		}
	}
	vec3 mean = m1 / 9.0;
	vec3 sigma = sqrt(max(vec3(0.0), m2 / 9.0 - mean * mean));
	vec3 boxMin = max(vec3(0.0), mean - sigma * 1.40);
	vec3 boxMax = mean + sigma * 1.40;

	vec2 prevUv = vUv + motion;
	if (prevUv.x <= 0.0 || prevUv.x >= 1.0 || prevUv.y <= 0.0 || prevUv.y >= 1.0) {
		outAccum = curr;
		outHistLen = vec4(1.0 / 16.0, 0.0, 0.0, 1.0);
		return;
	}

	vec2 fPos = prevUv * uRes - 0.5;
	ivec2 p0 = ivec2(floor(fPos));
	vec2 f = fract(fPos);

	ivec2 c00 = clamp(p0 + ivec2(0, 0), ivec2(0), maxPx);
	ivec2 c10 = clamp(p0 + ivec2(1, 0), ivec2(0), maxPx);
	ivec2 c01 = clamp(p0 + ivec2(0, 1), ivec2(0), maxPx);
	ivec2 c11 = clamp(p0 + ivec2(1, 1), ivec2(0), maxPx);

	vec4 s00 = texelFetch(uHistTex, c00, 0);
	vec4 s10 = texelFetch(uHistTex, c10, 0);
	vec4 s01 = texelFetch(uHistTex, c01, 0);
	vec4 s11 = texelFetch(uHistTex, c11, 0);

	float w00 = (1.0 - f.x) * (1.0 - f.y) * exp(-abs(s00.a - currDepth) * 2.2);
	float w10 = f.x * (1.0 - f.y)         * exp(-abs(s10.a - currDepth) * 2.2);
	float w01 = (1.0 - f.x) * f.y         * exp(-abs(s01.a - currDepth) * 2.2);
	float w11 = f.x * f.y                 * exp(-abs(s11.a - currDepth) * 2.2);

	float wSum = w00 + w10 + w01 + w11;
	if (wSum < 0.02) {
		outAccum = curr;
		outHistLen = vec4(1.0 / 16.0, 0.0, 0.0, 1.0);
		return;
	}

	vec3 histCol = (s00.rgb * w00 + s10.rgb * w10 + s01.rgb * w01 + s11.rgb * w11) / wSum;
	histCol = clamp(histCol, boxMin, boxMax);

	float prevLen = (
		texelFetch(uPrevHistLenTex, c00, 0).r * w00 +
		texelFetch(uPrevHistLenTex, c10, 0).r * w10 +
		texelFetch(uPrevHistLenTex, c01, 0).r * w01 +
		texelFetch(uPrevHistLenTex, c11, 0).r * w11
	) / wSum;

	float motionMag = length(motion * uRes);
	float dynBlend = uDenoiseBlend * clamp(1.0 - motionMag * 0.04, 0.45, 1.0);
	float newLen = min(1.0, prevLen + (1.0 / 16.0) * clamp(1.0 - motionMag * 0.08, 0.25, 1.0));

	vec3 finalCol = mix(curr.rgb, histCol, dynBlend);
	outAccum = vec4(finalCol, currDepth);
	outHistLen = vec4(newLen, 0.0, 0.0, 1.0);
}
`

VERT_SPARK :: `#version 300 es
precision highp float;

layout(location = 0) in vec2 aQuad;
layout(location = 1) in vec4 aInstPosSize;
layout(location = 2) in vec4 aInstColorAlpha;

layout(std140) uniform CameraBlock {
	mat4 uViewProj;
	mat4 uUnjitteredVP;
	mat4 uPrevViewProj;
	vec4 uCamPos;
};

uniform vec3 uCamRight;
uniform vec3 uCamUp;

out vec2 vLocal;
out vec4 vColor;

void main() {
	vec3 wPos = aInstPosSize.xyz + (uCamRight * aQuad.x + uCamUp * aQuad.y) * aInstPosSize.w;
	vLocal = aQuad;
	vColor = aInstColorAlpha;
	gl_Position = uUnjitteredVP * vec4(wPos, 1.0);
}
`

FRAG_SPARK :: `#version 300 es
precision highp float;

in vec2 vLocal;
in vec4 vColor;
out vec4 outColor;

void main() {
	float r2 = dot(vLocal, vLocal);
	if (r2 > 1.0) discard;
	float glow = exp(-r2 * 3.5) * vColor.a;
	vec3 core = mix(vColor.rgb, vec3(1.0, 0.96, 0.85), exp(-r2 * 8.0) * 0.6);
	outColor = vec4(core * 3.2, glow);
}
`

FRAG_DISPLAY :: `#version 300 es
precision highp float;

in vec2 vUv;
out vec4 outFrag;

uniform sampler2D uAccumTex;
uniform sampler2D uHistLenTex;
uniform sampler2D uGAlbedoEmiss;
uniform sampler2D uGNormRough;
uniform sampler2D uGMotionMeta;
uniform vec2 uRes;
uniform int uViewMode;
uniform int uDither;

vec3 aces(vec3 x) {
	const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
	return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float bayer4x4(ivec2 p) {
	const float m[16] = float[16](
		0.0,  8.0,  2.0, 10.0,
		12.0,  4.0, 14.0,  6.0,
		3.0, 11.0,  1.0,  9.0,
		15.0,  7.0, 13.0,  5.0
	);
	return (m[(p.y & 3) * 4 + (p.x & 3)] + 0.5) / 16.0 - 0.5;
}

void main() {
	ivec2 px = clamp(ivec2(vUv * uRes), ivec2(0), ivec2(uRes) - 1);

	if (uViewMode == 1) {
		vec3 alb = texelFetch(uGAlbedoEmiss, px, 0).rgb;
		outFrag = vec4(pow(max(alb, vec3(0.0)), vec3(1.0 / 2.2)), 1.0);
		return;
	} else if (uViewMode == 2) {
		vec3 n = texelFetch(uGNormRough, px, 0).xyz;
		outFrag = vec4(n * 0.5 + 0.5, 1.0);
		return;
	} else if (uViewMode == 3) {
		vec2 mot = texelFetch(uGMotionMeta, px, 0).xy * 25.0;
		outFrag = vec4(abs(mot.x), abs(mot.y), 0.15, 1.0);
		return;
	} else if (uViewMode == 4) {
		vec3 rad = texelFetch(uAccumTex, px, 0).rgb;
		vec3 alb = max(texelFetch(uGAlbedoEmiss, px, 0).rgb, vec3(0.18));
		vec3 litOnly = aces(rad / alb * 0.45);
		outFrag = vec4(pow(litOnly, vec3(1.0 / 2.2)), 1.0);
		return;
	} else if (uViewMode == 5) {
		float h = texelFetch(uHistLenTex, px, 0).r;
		vec3 heat = mix(vec3(0.95, 0.15, 0.10), vec3(0.10, 0.90, 0.45), clamp(h, 0.0, 1.0));
		outFrag = vec4(heat, 1.0);
		return;
	}

	vec3 hdr = texelFetch(uAccumTex, px, 0).rgb;
	vec3 col = aces(hdr * 0.92);
	col = pow(col, vec3(1.0 / 2.2));

	if (uDither == 1) {
		float d = bayer4x4(px) / 28.0;
		col = floor(clamp(col + d, 0.0, 1.0) * 28.0 + 0.5) / 28.0;
	}
	outFrag = vec4(col, 1.0);
}
`
