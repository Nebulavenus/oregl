#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform float u_dt;
out vec4 o_out;

void main() {
	vec2 ab = texture(u_state, v_uv).rg;
	vec2 lap =
		texture(u_state, v_uv + vec2(u_texel.x, 0.0)).rg +
		texture(u_state, v_uv - vec2(u_texel.x, 0.0)).rg +
		texture(u_state, v_uv + vec2(0.0, u_texel.y)).rg +
		texture(u_state, v_uv - vec2(0.0, u_texel.y)).rg -
		4.0 * ab;

	float a = ab.r;
	float b = ab.g;
	float abb = a * b * b;
	float feed = 0.037;
	float kill = 0.060;
	float da = 0.21;
	float db = 0.105;

	float na = clamp(a + (da * lap.r - abb + feed * (1.0 - a)) * u_dt, 0.0, 1.0);
	float nb = clamp(b + (db * lap.g + abb - (kill + feed) * b) * u_dt, 0.0, 1.0);
	o_out = vec4(na, nb, 0.0, 1.0);
}
