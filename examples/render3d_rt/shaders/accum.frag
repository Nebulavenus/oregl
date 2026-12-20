#version 300 es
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
