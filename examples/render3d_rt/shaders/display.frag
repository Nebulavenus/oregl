#version 300 es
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
