#version 300 es
precision highp float;
in vec2 v_local;
in float v_speed;
out vec4 o_color;

void main() {
	float r2 = dot(v_local, v_local);
	if (r2 > 1.0) {
		discard;
	}
	float glow = pow(1.0 - r2, 2.0);
	vec3 col = mix(vec3(0.3, 0.85, 1.0), vec3(1.0, 0.5, 0.25), clamp(v_speed * 0.6, 0.0, 1.0));
	o_color = vec4(col * glow, glow * 0.85);
}
