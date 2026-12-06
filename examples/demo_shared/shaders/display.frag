#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_field;
out vec4 o_color;

void main() {
	vec2 ab = texture(u_field, v_uv).rg;
	float v = clamp(ab.g * 2.4, 0.0, 1.0);
	vec3 bg = vec3(0.04, 0.06, 0.11);
	vec3 mid = vec3(0.10, 0.48, 0.72);
	vec3 hi = vec3(0.96, 0.85, 0.45);
	vec3 col = mix(bg, mid, smoothstep(0.05, 0.55, v));
	col = mix(col, hi, smoothstep(0.55, 0.95, v));
	o_color = vec4(col, 1.0);
}
