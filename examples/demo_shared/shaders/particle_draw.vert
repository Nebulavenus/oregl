#version 300 es
layout(location = 0) in vec2 a_quad;
layout(location = 1) in vec2 a_inst_pos;
layout(location = 2) in vec2 a_inst_vel;
layout(std140) uniform FrameParams {
	float u_time;
	float u_aspect;
	vec2 u_attractor;
};
out vec2 v_local;
out float v_speed;

void main() {
	v_local = a_quad;
	v_speed = length(a_inst_vel);
	vec2 offset = a_quad * 0.016;
	offset.x /= max(u_aspect, 0.1);
	gl_Position = vec4(a_inst_pos + offset, 0.0, 1.0);
}
