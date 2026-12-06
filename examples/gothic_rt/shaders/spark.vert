#version 300 es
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
