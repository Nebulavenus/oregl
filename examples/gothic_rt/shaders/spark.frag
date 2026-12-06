#version 300 es
precision highp float;

in vec2 vLocal;
in vec4 vColor;
out vec4 outColor;

void main() {
	float r2 = dot(vLocal, vLocal);
	if (r2 > 1.0) discard;
	float glow = exp(-r2 * 3.5) * vColor.a;
	vec3 core = mix(vColor.rgb, vec3(1.0, 0.96, 0.85), exp(-r2 * 8.0) * 0.6);
	outColor = vec4(core * 3.2, glow);
}
