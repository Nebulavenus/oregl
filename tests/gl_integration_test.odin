#+build !js
package oregl_tests

import "core:math"
import "core:slice"
import "core:testing"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "../oregl"
import "../examples/demo_shared"

GL_Harness :: struct {
	win:    ^sdl.Window,
	gl_ctx: sdl.GLContext,
	ctx:    ^oregl.Context,
}

gl_harness_init :: proc(t: ^testing.T, w, h: i32) -> (GL_Harness, bool) {
	if !sdl.Init({.VIDEO}) {
		return {}, false
	}
	sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, i32(sdl.GLProfileFlag.CORE))
	sdl.GL_SetAttribute(.DOUBLEBUFFER, 1)
	sdl.GL_SetAttribute(.DEPTH_SIZE, 24)

	win := sdl.CreateWindow("oregl_test", w, h, {.OPENGL, .HIDDEN})
	if win == nil {
		sdl.Quit()
		return {}, false
	}
	gl_ctx := sdl.GL_CreateContext(win)
	if gl_ctx == nil {
		sdl.DestroyWindow(win)
		sdl.Quit()
		return {}, false
	}
	gl.load_up_to(3, 3, sdl.gl_set_proc_address)

	ctx, ok := oregl.init(oregl.Init_Options{
		backend = .OpenGL,
		width   = w,
		height  = h,
	})
	if !ok {
		sdl.GL_DestroyContext(gl_ctx)
		sdl.DestroyWindow(win)
		sdl.Quit()
		return {}, false
	}
	return GL_Harness{win = win, gl_ctx = gl_ctx, ctx = ctx}, true
}

gl_harness_destroy :: proc(h: ^GL_Harness) {
	if h.ctx != nil {
		oregl.destroy(h.ctx)
		h.ctx = nil
	}
	if h.gl_ctx != nil {
		sdl.GL_DestroyContext(h.gl_ctx)
		h.gl_ctx = nil
	}
	if h.win != nil {
		sdl.DestroyWindow(h.win)
		h.win = nil
	}
	sdl.Quit()
}

@(test)
test_gl_real_draw_state_mrt_gpgpu_and_tf :: proc(t: ^testing.T) {
	h, hok := gl_harness_init(t, 128, 128)
	testing.expect(t, hok, "failed to create hidden SDL3 + OpenGL 3.3 Core test context")
	if !hok {
		return
	}
	defer gl_harness_destroy(&h)

	ctx := h.ctx
	testing.expect(t, ctx.limits.color_buffer_float, "desktop GL 3.3 should support float color attachments")

	solid_vert := `#version 300 es
in vec2 a_pos;
void main() {
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
`
	solid_frag := `#version 300 es
precision highp float;
uniform vec4 u_color;
out vec4 o_color;
void main() {
	o_color = u_color;
}
`
	quad := [6][2]f32{
		{-1, -1}, {1, -1}, {1, 1},
		{-1, -1}, {1, 1}, {-1, 1},
	}
	vbo, vok := oregl.buffer_create_slice(ctx, quad[:])
	testing.expect(t, vok)
	defer oregl.buffer_destroy(ctx, vbo)

	fb8, fb8_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
		depth        = true,
	})
	testing.expect(t, fb8_ok)
	defer oregl.framebuffer_destroy(ctx, fb8)

	attrs := [1]oregl.Attribute_Desc{
		{name = "a_pos", buffer = vbo, size = 2, type = .F32, stride = size_of([2]f32), offset = 0},
	}
	draw_cmd, dcok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = solid_vert,
		frag       = solid_frag,
		attributes = attrs[:],
		count      = 6,
		state = oregl.State_Overrides{
			framebuffer = fb8,
			depth       = oregl.Depth_State{enable = false, mask = false, func = .Always, range_near = 0, range_far = 1},
		},
	})
	testing.expect(t, dcok)
	defer oregl.command_destroy(ctx, draw_cmd)

	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0.0, 0.0, 0.0, 1.0}, framebuffer = fb8})

	u_red := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{1.0, 0.0, 0.0, 1.0}}}
	args_sc := oregl.Draw_Args{
		uniforms = u_red[:],
		state = oregl.State_Overrides{
			scissor = oregl.Scissor_State{enable = true, box = oregl.Rect{0, 0, 8, 16}},
		},
	}
	testing.expect(t, oregl.draw(ctx, draw_cmd, &args_sc))

	u_green := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{0.0, 1.0, 0.0, 1.0}}}
	args_blend := oregl.Draw_Args{
		uniforms = u_green[:],
		state = oregl.State_Overrides{
			blend = oregl.Blend_State{
				enable    = true,
				src_rgb   = .One,
				dst_rgb   = .One,
				src_alpha = .One,
				dst_alpha = .One,
				eq_rgb    = .Add,
				eq_alpha  = .Add,
			},
		},
	}
	testing.expect(t, oregl.draw(ctx, draw_cmd, &args_blend))

	pixels: [16 * 16 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{
		x = 0, y = 0, width = 16, height = 16, framebuffer = fb8, format = .RGBA8,
	}, pixels[:]))

	left_idx := (8 * 16 + 2) * 4
	right_idx := (8 * 16 + 12) * 4
	testing.expect_value(t, pixels[left_idx + 0], 255)
	testing.expect_value(t, pixels[left_idx + 1], 255)
	testing.expect_value(t, pixels[right_idx + 0], 0)
	testing.expect_value(t, pixels[right_idx + 1], 255)

	fb_blit, fbb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
	})
	testing.expect(t, fbb_ok)
	defer oregl.framebuffer_destroy(ctx, fb_blit)

	testing.expect(t, oregl.blit_framebuffer(ctx, oregl.Blit_Options{
		src_fbo = fb8,
		dst_fbo = fb_blit,
		color   = true,
		filter  = .Nearest,
	}))
	blit_px: [16 * 16 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{
		width = 16, height = 16, framebuffer = fb_blit, format = .RGBA8,
	}, blit_px[:]))
	testing.expect_value(t, blit_px[left_idx + 0], 255)
	testing.expect_value(t, blit_px[left_idx + 1], 255)
	testing.expect_value(t, blit_px[right_idx + 0], 0)
	testing.expect_value(t, blit_px[right_idx + 1], 255)

	testing.expect(t, oregl.framebuffer_resize(ctx, fb_blit, 8, 8))
	rw, rh := oregl.framebuffer_dimensions(ctx, fb_blit)
	testing.expect_value(t, rw, 8)
	testing.expect_value(t, rh, 8)

	depth_vert := `#version 300 es
in vec2 a_pos;
uniform float u_z;
void main() {
	gl_Position = vec4(a_pos, u_z, 1.0);
}
`
	depth_cmd, dcmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = depth_vert,
		frag       = solid_frag,
		attributes = attrs[:],
		count      = 6,
		state = oregl.State_Overrides{
			framebuffer = fb8,
			depth       = oregl.Depth_State{enable = true, mask = true, func = .Less, range_near = 0, range_far = 1},
		},
	})
	testing.expect(t, dcmd_ok)
	defer oregl.command_destroy(ctx, depth_cmd)

	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, depth = 1.0, framebuffer = fb8})
	u_near := [2]oregl.Uniform_Binding{
		{name = "u_z", value = f32(-0.5)},
		{name = "u_color", value = [4]f32{0, 0, 1, 1}},
	}
	u_far := [2]oregl.Uniform_Binding{
		{name = "u_z", value = f32(0.5)},
		{name = "u_color", value = [4]f32{1, 0, 0, 1}},
	}
	a_near := oregl.Draw_Args{uniforms = u_near[:]}
	a_far := oregl.Draw_Args{uniforms = u_far[:]}
	testing.expect(t, oregl.draw(ctx, depth_cmd, &a_near))
	testing.expect(t, oregl.draw(ctx, depth_cmd, &a_far))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{
		width = 16, height = 16, framebuffer = fb8, format = .RGBA8,
	}, pixels[:]))
	testing.expect_value(t, pixels[left_idx + 0], 0)
	testing.expect_value(t, pixels[left_idx + 2], 255)

	mrt_frag := `#version 300 es
precision highp float;
layout(location = 0) out vec4 o_a;
layout(location = 1) out vec4 o_b;
void main() {
	o_a = vec4(1.5, 2.5, 3.5, 4.5);
	o_b = vec4(-2.0, 10.0, 0.25, 8.0);
}
`
	mrt_fb, mrt_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 4,
		height       = 4,
		color_count  = 2,
		color_format = .RGBA32F,
	})
	testing.expect(t, mrt_ok)
	defer oregl.framebuffer_destroy(ctx, mrt_fb)

	mrt_pass, mpok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = mrt_frag})
	testing.expect(t, mpok)
	defer oregl.compute_pass_destroy(ctx, &mrt_pass)
	testing.expect(t, oregl.compute_pass_dispatch(ctx, mrt_pass, mrt_fb))

	att0: [16][4]f32
	att1: [16][4]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = mrt_fb, attachment = 0, format = .RGBA32F}, slice.to_bytes(att0[:])))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = mrt_fb, attachment = 1, format = .RGBA32F}, slice.to_bytes(att1[:])))
	testing.expect(t, math.abs(att0[0][0] - 1.5) < 0.001 && math.abs(att0[0][3] - 4.5) < 0.001)
	testing.expect(t, math.abs(att1[0][0] - (-2.0)) < 0.001 && math.abs(att1[0][1] - 10.0) < 0.001)

	pp_frag := `#version 300 es
precision highp float;
uniform sampler2D u_state;
out vec4 o_out;
void main() {
	vec4 v = texelFetch(u_state, ivec2(gl_FragCoord.xy), 0);
	o_out = v * 2.0 + vec4(1.0);
}
`
	pp, ppok := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = 4,
		height = 4,
		format = .RGBA32F,
		filter = .Nearest,
	})
	testing.expect(t, ppok)
	defer oregl.ping_pong_destroy(ctx, &pp)

	seed: [16][4]f32
	for i in 0 ..< 16 {
		seed[i] = {f32(i), 1.0, 0.0, 2.0}
	}
	testing.expect(t, oregl.ping_pong_upload_slice(ctx, &pp, seed[:]))

	pp_pass, pp_pok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = pp_frag})
	testing.expect(t, pp_pok)
	defer oregl.compute_pass_destroy(ctx, &pp_pass)

	for _ in 0 ..< 5 {
		testing.expect(t, oregl.compute_pass_step(ctx, pp_pass, &pp, "u_state"))
	}
	pp_out: [16][4]f32
	testing.expect(t, oregl.ping_pong_readback(ctx, &pp, slice.to_bytes(pp_out[:])))
	for i in 0 ..< 16 {
		expected_x := f32(i) * 32.0 + 31.0
		testing.expect(t, math.abs(pp_out[i][0] - expected_x) < 0.01)
	}

	npot_w :: 7
	npot_h :: 5
	npot_data: [npot_w * npot_h][4]f32
	expected_sum: f32 = 0
	for i in 0 ..< npot_w * npot_h {
		val := f32(i + 1)
		npot_data[i] = {val, val * 2.0, -val, 1.0}
		expected_sum += val
	}
	npot_tex, ntok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = npot_w,
		height     = npot_h,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		data       = slice.to_bytes(npot_data[:]),
	})
	testing.expect(t, ntok)
	defer oregl.texture_destroy(ctx, npot_tex)

	red_sum, rsok := oregl.reduction_create(ctx, npot_w, npot_h, .Sum, .RGBA32F)
	testing.expect(t, rsok)
	defer oregl.reduction_destroy(ctx, &red_sum)
	sum_res, srok := oregl.reduction_run(ctx, &red_sum, npot_tex)
	testing.expect(t, srok)
	testing.expect(t, math.abs(sum_res[0] - expected_sum) < 0.01)
	testing.expect(t, math.abs(sum_res[3] - f32(npot_w * npot_h)) < 0.01)

	red_max, rmax_ok := oregl.reduction_create(ctx, npot_w, npot_h, .Max, .RGBA32F)
	testing.expect(t, rmax_ok)
	defer oregl.reduction_destroy(ctx, &red_max)
	max_res, mrok := oregl.reduction_run(ctx, &red_max, npot_tex)
	testing.expect(t, mrok)
	testing.expect(t, math.abs(max_res[0] - 35.0) < 0.01)

	red_min, rmin_ok := oregl.reduction_create(ctx, npot_w, npot_h, .Min, .RGBA32F)
	testing.expect(t, rmin_ok)
	defer oregl.reduction_destroy(ctx, &red_min)
	min_res, min_rok := oregl.reduction_run(ctx, &red_min, npot_tex)
	testing.expect(t, min_rok)
	testing.expect(t, math.abs(min_res[0] - 1.0) < 0.01)
	testing.expect(t, math.abs(min_res[2] - (-35.0)) < 0.01)

	tf_vert := `#version 300 es
in vec2 a_pos;
in vec2 a_vel;
uniform float u_dt;
out vec2 v_pos;
out vec2 v_vel;
void main() {
	v_vel = a_vel + vec2(0.0, 1.0) * u_dt;
	v_pos = a_pos + v_vel * u_dt;
}
`
	Particle :: struct {
		pos: [2]f32,
		vel: [2]f32,
	}
	init_p: [16]Particle
	for i in 0 ..< 16 {
		init_p[i] = Particle{pos = {f32(i), 0.0}, vel = {1.0, 0.0}}
	}
	tf_varyings := [2]string{"v_pos", "v_vel"}
	tf_attrs := [2]oregl.Attribute_Desc{
		{name = "a_pos", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos)},
		{name = "a_vel", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel)},
	}
	tf, tfok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = tf_vert,
		varyings       = tf_varyings[:],
		attributes     = tf_attrs[:],
		element_count  = 16,
		element_stride = size_of(Particle),
		initial_data   = slice.to_bytes(init_p[:]),
	})
	testing.expect(t, tfok)
	defer oregl.tf_ping_pong_destroy(ctx, &tf)

	tf_u := [1]oregl.Uniform_Binding{{name = "u_dt", value = f32(1.0)}}
	for _ in 0 ..< 4 {
		testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf, tf_u[:]))
	}
	out_p: [16]Particle
	testing.expect(t, oregl.tf_ping_pong_readback(ctx, &tf, slice.to_bytes(out_p[:])))
	for i in 0 ..< 16 {
		testing.expect(t, math.abs(out_p[i].pos[0] - (f32(i) + 4.0)) < 0.001)
		testing.expect(t, math.abs(out_p[i].vel[1] - 4.0) < 0.001)
		testing.expect(t, math.abs(out_p[i].pos[1] - 10.0) < 0.001)
	}

	demo, demo_ok := demo_shared.demo_init(ctx)
	testing.expect(t, demo_ok)
	defer demo_shared.demo_destroy(&demo)
	for _ in 0 ..< 3 {
		demo_shared.demo_step(&demo, 1.0 / 60.0)
	}
	st_ok, st_sum, st_err := demo_shared.demo_run_self_test(ctx)
	testing.expect(t, st_ok, "demo_run_self_test failed")
	testing.expect(t, math.abs(st_sum - 48.0) < 0.01)
	testing.expect_value(t, st_err, 0)
	testing.expect_value(t, oregl.get_error(ctx), oregl.GL_NO_ERROR)
}
