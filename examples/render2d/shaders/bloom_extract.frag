#version 300 es
precision highp float;

in vec2 v_uv;
out vec4 frag_color;

uniform sampler2D u_scene;
uniform sampler2D u_emissive;

void main() {
	vec3 col = textureLod(u_scene, v_uv, 0.0).rgb;
	vec3 emi = textureLod(u_emissive, v_uv, 0.0).rgb;
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	vec3 bright = max(col * smoothstep(0.42, 0.92, luma), emi * 0.95);
	frag_color = vec4(bright, 1.0);
}
