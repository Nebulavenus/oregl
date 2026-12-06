#version 300 es
in vec2 a_pos;
in vec2 a_vel;
layout(std140) uniform FrameParams {
	float u_time;
	float u_aspect;
	vec2 u_attractor;
};
uniform float u_dt;
out vec2 v_pos;
out vec2 v_vel;

void main() {
	vec2 to_attr = u_attractor - a_pos;
	float dist2 = dot(to_attr, to_attr) + 0.08;
	vec2 swirl = vec2(-to_attr.y, to_attr.x) * 0.35;
	vec2 acc = (to_attr * 0.9 + swirl) / dist2;
	vec2 vel = (a_vel + acc * u_dt) * 0.992;
	vec2 pos = a_pos + vel * u_dt;
	if (pos.x < -1.0 || pos.x > 1.0) {
		vel.x = -vel.x * 0.8;
		pos.x = clamp(pos.x, -1.0, 1.0);
	}
	if (pos.y < -1.0 || pos.y > 1.0) {
		vel.y = -vel.y * 0.8;
		pos.y = clamp(pos.y, -1.0, 1.0);
	}
	v_pos = pos;
	v_vel = vel;
}
