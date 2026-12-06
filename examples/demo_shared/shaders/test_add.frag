#version 300 es
precision highp float;
uniform sampler2D u_state;
uniform float u_delta;
out vec4 o_out;

void main() {
	vec4 prev = texelFetch(u_state, ivec2(gl_FragCoord.xy), 0);
	o_out = prev + vec4(u_delta, u_delta * 2.0, 0.0, 0.0);
}
