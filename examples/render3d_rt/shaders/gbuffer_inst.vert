#version 300 es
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
