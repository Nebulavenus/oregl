package minimal

import "core:math"
import oregl "../../oregl"

VERT :: `#version 300 es
precision highp float;
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec3 a_col;
uniform float u_angle;
out vec3 v_col;
void main() {
	float c = cos(u_angle);
	float s = sin(u_angle);
	vec2 p = vec2(a_pos.x * c - a_pos.y * s, a_pos.x * s + a_pos.y * c);
	v_col = a_col;
	gl_Position = vec4(p, 0.0, 1.0);
}
`

FRAG :: `#version 300 es
precision highp float;
in vec3 v_col;
out vec4 out_color;
void main() {
	out_color = vec4(v_col, 1.0);
}
`

Vertex :: struct {
	pos: [2]f32,
	col: [3]f32,
}

App :: struct {
	ctx:   ^oregl.Context,
	vbo:   oregl.Buffer_Handle,
	vao:   oregl.VAO_Handle,
	cmd:   oregl.Command_Handle,
	angle: f32,
}

app_init :: proc(ctx: ^oregl.Context) -> (a: App, ok: bool) {
	a.ctx = ctx

	verts := [3]Vertex{
		{pos = {-0.55, -0.42}, col = {0.95, 0.30, 0.35}},
		{pos = { 0.55, -0.42}, col = {0.25, 0.90, 0.45}},
		{pos = { 0.00,  0.58}, col = {0.30, 0.55, 0.98}},
	}

	a.vbo, ok = oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, persistent = true)
	if !ok {
		return
	}

	attrs, aok := oregl.attributes_from_struct(Vertex, a.vbo, allocator = context.temp_allocator)
	if !aok {
		oregl.buffer_destroy(ctx, a.vbo)
		a.vbo = {}
		return a, false
	}

	a.vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = attrs,
		count      = 3,
	})
	if !ok {
		oregl.buffer_destroy(ctx, a.vbo)
		a.vbo = {}
		return a, false
	}

	a.cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert = VERT,
		frag = FRAG,
		vao  = a.vao,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = false, mask = false),
			cull  = oregl.cull_state(enable = false),
		},
	})
	if !ok {
		oregl.vao_destroy(ctx, a.vao)
		oregl.buffer_destroy(ctx, a.vbo)
		a.vao = {}
		a.vbo = {}
		return a, false
	}

	return a, true
}

app_destroy :: proc(a: ^App) {
	if a.ctx == nil {
		return
	}
	oregl.command_destroy(a.ctx, a.cmd)
	oregl.vao_destroy(a.ctx, a.vao)
	oregl.buffer_destroy(a.ctx, a.vbo)
	a.cmd = {}
	a.vao = {}
	a.vbo = {}
}

app_frame :: proc(a: ^App, dt: f64) {
	a.angle += f32(dt) * 0.9
	if a.angle > math.TAU {
		a.angle -= math.TAU
	}
	oregl.begin_frame(a.ctx, dt)
	oregl.clear(a.ctx, oregl.Clear_Options{
		color = [4]f32{0.07, 0.08, 0.11, 1.0},
	})
	_ = oregl.draw_u(a.ctx, a.cmd, {name = "u_angle", value = a.angle})
}

app_smoke_check :: proc(a: ^App) -> (passed: bool, gl_err: u32) {
	for _ in 0 ..< 3 {
		app_frame(a, 1.0 / 60.0)
	}
	gl_err = u32(oregl.get_error(a.ctx))
	passed = gl_err == 0 && a.ctx.stats.draw_calls >= 3
	return passed, gl_err
}
