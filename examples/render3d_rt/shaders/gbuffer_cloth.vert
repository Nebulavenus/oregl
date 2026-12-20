#version 300 es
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
