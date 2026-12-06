#version 300 es
precision highp float;

in vec2 v_uv;
out vec4 frag_color;

uniform vec2 u_dir_texel;
uniform sampler2D u_src;

void main() {
	vec2 uv = v_uv;
	vec2 d = u_dir_texel;
	vec3 sum = textureLod(u_src, uv, 0.0).rgb * 0.227027;
	sum += textureLod(u_src, uv + d * 1.3846, 0.0).rgb * 0.316216;
	sum += textureLod(u_src, uv - d * 1.3846, 0.0).rgb * 0.316216;
	sum += textureLod(u_src, uv + d * 3.2307, 0.0).rgb * 0.070270;
	sum += textureLod(u_src, uv - d * 3.2307, 0.0).rgb * 0.070270;
	frag_color = vec4(sum, 1.0);
}
