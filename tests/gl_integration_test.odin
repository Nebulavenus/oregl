#+build !js
package oregl_tests

import "core:math"
import "core:slice"
import "core:strings"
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
	testing.expect(t, ctx.limits.color_buffer_half_float, "desktop GL 3.3 should support half-float color attachments")
	testing.expect_value(t, ctx.limits.compressed_texture_s3tc, oregl.has_extension(ctx, "WEBGL_compressed_texture_s3tc"))
	testing.expect_value(t, ctx.limits.compressed_texture_etc, oregl.has_extension(ctx, "WEBGL_compressed_texture_etc"))
	testing.expect_value(t, ctx.limits.compressed_texture_astc, oregl.has_extension(ctx, "WEBGL_compressed_texture_astc"))
	if ctx.limits.compressed_texture_s3tc {
		bc1_block := [8]byte{0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}
		bc1_tex, bc1_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
			width  = 4,
			height = 4,
			format = .BC1_RGBA,
			data   = bc1_block[:],
		})
		testing.expect(t, bc1_ok)
		oregl.texture_destroy(ctx, bc1_tex)
		testing.expect_value(t, oregl.check_gl_errors(ctx, "compressed_s3tc"), oregl.GL_NO_ERROR)
	}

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
	testing.expect(t, oregl.draw(ctx, draw_cmd, args_sc))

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
	testing.expect(t, oregl.draw(ctx, draw_cmd, args_blend))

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
	rw, rh := oregl.framebuffer_size(ctx, fb_blit)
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
	testing.expect(t, oregl.draw(ctx, depth_cmd, a_near))
	testing.expect(t, oregl.draw(ctx, depth_cmd, a_far))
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

	cube, cube_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{
		radius       = 8,
		color_format = .RGBA8,
		color_filter = .Nearest,
		depth        = true,
	})
	testing.expect(t, cube_ok)
	defer oregl.framebuffer_cube_destroy(ctx, cube)

	face_colors := [6][4]f32{
		{1, 0, 0, 1},
		{0, 1, 0, 1},
		{0, 0, 1, 1},
		{1, 1, 0, 1},
		{1, 0, 1, 1},
		{0, 1, 1, 1},
	}
	for fi in 0 ..< 6 {
		oregl.clear(ctx, oregl.Clear_Options{
			color       = face_colors[fi],
			framebuffer = oregl.framebuffer_cube_face(ctx, cube, fi),
		})
	}

	cube_sample_frag := `#version 300 es
precision highp float;
uniform samplerCube u_cube;
uniform vec3 u_dir;
out vec4 o_color;
void main() {
	o_color = texture(u_cube, u_dir);
}
`
	cube_pass, cp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = cube_sample_frag})
	testing.expect(t, cp_ok)
	defer oregl.compute_pass_destroy(ctx, &cube_pass)

	cube_u0 := [2]oregl.Uniform_Binding{
		{name = "u_cube", value = cube},
		{name = "u_dir", value = [3]f32{1, 0, 0}},
	}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, cube_pass, fb_blit, cube_u0[:]))
	cube_px: [8 * 8 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 8, height = 8, framebuffer = fb_blit, format = .RGBA8}, cube_px[:]))
	testing.expect_value(t, cube_px[0], 255)
	testing.expect_value(t, cube_px[1], 0)
	testing.expect_value(t, cube_px[2], 0)

	cube_u2 := [2]oregl.Uniform_Binding{
		{name = "u_cube", value = cube},
		{name = "u_dir", value = [3]f32{0, 1, 0}},
	}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, cube_pass, fb_blit, cube_u2[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 8, height = 8, framebuffer = fb_blit, format = .RGBA8}, cube_px[:]))
	testing.expect_value(t, cube_px[0], 0)
	testing.expect_value(t, cube_px[1], 0)
	testing.expect_value(t, cube_px[2], 255)

	copy_tex, ct_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width = 8, height = 8, format = .RGBA8, min_filter = .Nearest, mag_filter = .Nearest,
	})
	testing.expect(t, ct_ok)
	defer oregl.texture_destroy(ctx, copy_tex)
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, copy_tex, fb_blit))

	copy_read_frag := `#version 300 es
precision highp float;
uniform sampler2D u_tex;
out vec4 o_color;
void main() {
	o_color = texelFetch(u_tex, ivec2(gl_FragCoord.xy), 0);
}
`
	copy_pass, copy_pok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = copy_read_frag})
	testing.expect(t, copy_pok)
	defer oregl.compute_pass_destroy(ctx, &copy_pass)

	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = fb_blit})
	u_ct := [1]oregl.Uniform_Binding{{name = "u_tex", value = copy_tex}}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, copy_pass, fb_blit, u_ct[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 8, height = 8, framebuffer = fb_blit, format = .RGBA8}, cube_px[:]))
	testing.expect_value(t, cube_px[2], 255)

	ext_u_frag := `#version 300 es
precision highp float;
uniform mat4 u_mats[2];
uniform mat3x2 u_rect;
uniform uint u_flags[2];
out vec4 o_out;
void main() {
	vec4 p = u_mats[0] * vec4(1.0, 0.0, 0.0, 1.0) + u_mats[1] * vec4(0.0, 1.0, 0.0, 1.0);
	vec2 r = u_rect * vec3(1.0, 2.0, 3.0);
	o_out = vec4(p.x + p.y, r.x + r.y, float(u_flags[0] + u_flags[1]), 1.0);
}
`
	ext_pass, ep_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = ext_u_frag})
	testing.expect(t, ep_ok)
	defer oregl.compute_pass_destroy(ctx, &ext_pass)

	ext_fb, efb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 2, height = 2, color_format = .RGBA32F})
	testing.expect(t, efb_ok)
	defer oregl.framebuffer_destroy(ctx, ext_fb)

	m0 := matrix[4, 4]f32{
		2, 0, 0, 0,
		0, 1, 0, 0,
		0, 0, 1, 0,
		0, 0, 0, 1,
	}
	m1 := matrix[4, 4]f32{
		1, 0, 0, 0,
		0, 3, 0, 0,
		0, 0, 1, 0,
		0, 0, 0, 1,
	}
	mats := [2]matrix[4, 4]f32{m0, m1}
	rect_m := matrix[2, 3]f32{
		1, 2, 3,
		4, 5, 6,
	}
	flags := [2]u32{7, 11}
	ext_u := [3]oregl.Uniform_Binding{
		{name = "u_mats", value = mats[:]},
		{name = "u_rect", value = rect_m},
		{name = "u_flags", value = flags[:]},
	}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, ext_pass, ext_fb, ext_u[:]))
	ext_out: [4][4]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = ext_fb, format = .RGBA32F}, slice.to_bytes(ext_out[:])))
	testing.expect(t, math.abs(ext_out[0][0] - 5.0) < 0.001)
	testing.expect(t, math.abs(ext_out[0][1] - 46.0) < 0.001)
	testing.expect(t, math.abs(ext_out[0][2] - 18.0) < 0.001)

	shadow_fb, sfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 8,
		height        = 8,
		no_color      = true,
		depth         = true,
		depth_texture = true,
		depth_format  = .Depth24,
	})
	testing.expect(t, sfb_ok)
	defer oregl.framebuffer_destroy(ctx, shadow_fb)
	oregl.clear(ctx, oregl.Clear_Options{depth = 0.5, framebuffer = shadow_fb})

	shadow_samp, ss_ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter   = .Linear,
		mag_filter   = .Linear,
		wrap_s       = .Clamp_To_Edge,
		wrap_t       = .Clamp_To_Edge,
		compare_mode = true,
		compare_func = .Lequal,
	})
	testing.expect(t, ss_ok)
	defer oregl.sampler_destroy(ctx, shadow_samp)

	shadow_frag := `#version 300 es
precision highp float;
uniform sampler2DShadow u_shadow;
out vec4 o_out;
void main() {
	float lit = texture(u_shadow, vec3(0.5, 0.5, 0.25));
	float dark = texture(u_shadow, vec3(0.5, 0.5, 0.75));
	o_out = vec4(lit, dark, 0.0, 1.0);
}
`
	shadow_pass, sp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = shadow_frag})
	testing.expect(t, sp_ok)
	defer oregl.compute_pass_destroy(ctx, &shadow_pass)

	su := [1]oregl.Uniform_Binding{{name = "u_shadow", value = oregl.framebuffer_depth_texture(ctx, shadow_fb), sampler = shadow_samp}}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, shadow_pass, ext_fb, su[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = ext_fb, format = .RGBA32F}, slice.to_bytes(ext_out[:])))
	testing.expect(t, math.abs(ext_out[0][0] - 1.0) < 0.001)
	testing.expect(t, math.abs(ext_out[0][1] - 0.0) < 0.001)

	soa_pos: [8][2]f32
	soa_vel: [8][2]f32
	for i in 0 ..< 8 {
		soa_pos[i] = {f32(i), 0}
		soa_vel[i] = {2.0, 1.0}
	}
	soa_strides := [2]int{size_of([2]f32), size_of([2]f32)}
	soa_inits := [2][]byte{slice.to_bytes(soa_pos[:]), slice.to_bytes(soa_vel[:])}
	soa_attrs := [2]oregl.Attribute_Desc{
		{name = "a_pos", size = 2, type = .F32, stride = size_of([2]f32)},
		{name = "a_vel", size = 2, type = .F32, stride = size_of([2]f32)},
	}
	soa_tf, soa_ok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert                  = tf_vert,
		varyings              = tf_varyings[:],
		attributes            = soa_attrs[:],
		element_count         = 8,
		mode                  = .Separate,
		separate_strides      = soa_strides[:],
		separate_initial_data = soa_inits[:],
	})
	testing.expect(t, soa_ok)
	defer oregl.tf_ping_pong_destroy(ctx, &soa_tf)

	for _ in 0 ..< 3 {
		testing.expect(t, oregl.tf_ping_pong_step(ctx, &soa_tf, tf_u[:]))
	}
	out_soa_pos: [8][2]f32
	out_soa_vel: [8][2]f32
	testing.expect(t, oregl.tf_ping_pong_readback_at(ctx, &soa_tf, 0, slice.to_bytes(out_soa_pos[:])))
	testing.expect(t, oregl.tf_ping_pong_readback_at(ctx, &soa_tf, 1, slice.to_bytes(out_soa_vel[:])))
	for i in 0 ..< 8 {
		testing.expect(t, math.abs(out_soa_pos[i][0] - (f32(i) + 6.0)) < 0.001)
		testing.expect(t, math.abs(out_soa_vel[i][1] - 4.0) < 0.001)
		testing.expect(t, math.abs(out_soa_pos[i][1] - 9.0) < 0.001)
	}

	pp3d, pp3d_ok := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{
		width  = 2,
		height = 2,
		depth  = 3,
		target = .Tex_3D,
		format = .RGBA32F,
		filter = .Nearest,
	})
	testing.expect(t, pp3d_ok)
	defer oregl.ping_pong_3d_destroy(ctx, &pp3d)

	vol_init: [3 * 2 * 2][4]f32
	for z in 0 ..< 3 {
		for i in 0 ..< 4 {
			vol_init[z * 4 + i] = {f32(z + 1), 0, 0, 1}
		}
	}
	testing.expect(t, oregl.ping_pong_3d_upload(ctx, &pp3d, slice.to_bytes(vol_init[:])))

	vol_frag := `#version 300 es
precision highp float;
uniform sampler3D u_state;
uniform int u_layer;
out vec4 o_out;
void main() {
	vec4 v = texelFetch(u_state, ivec3(gl_FragCoord.xy, u_layer), 0);
	o_out = v + vec4(float(u_layer + 1), 0.0, 0.0, 0.0);
}
`
	vol_pass, vp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = vol_frag})
	testing.expect(t, vp_ok)
	defer oregl.compute_pass_destroy(ctx, &vol_pass)

	testing.expect(t, oregl.compute_pass_step_3d(ctx, vol_pass, &pp3d))
	testing.expect(t, oregl.compute_pass_step_3d(ctx, vol_pass, &pp3d))

	for z in 0 ..< 3 {
		layer_out: [4][4]f32
		testing.expect(t, oregl.ping_pong_3d_readback_layer(ctx, &pp3d, i32(z), slice.to_bytes(layer_out[:])))
		expected := f32((z + 1) * 3)
		testing.expect(t, math.abs(layer_out[0][0] - expected) < 0.001)
	}

	arb, arb_ok := oregl.async_readback_create(ctx, 2, 2, .RGBA32F)
	testing.expect(t, arb_ok)
	defer oregl.async_readback_destroy(ctx, &arb)

	oregl.clear_color_attachment_f32(ctx, ext_fb, 0, {7.0, 8.0, 9.0, 1.0})
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, ext_fb))
	oregl.clear_color_attachment_f32(ctx, ext_fb, 0, {11.0, 12.0, 13.0, 1.0})
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, ext_fb))
	testing.expect_value(t, oregl.async_readback_ready_count(&arb), 2)

	pbo_out1: [4][4]f32
	pbo_out2: [4][4]f32
	testing.expect(t, oregl.async_readback_read(ctx, &arb, slice.to_bytes(pbo_out1[:])))
	testing.expect(t, oregl.async_readback_read(ctx, &arb, slice.to_bytes(pbo_out2[:])))
	testing.expect(t, math.abs(pbo_out1[0][0] - 7.0) < 0.001)
	testing.expect(t, math.abs(pbo_out2[0][0] - 11.0) < 0.001)

	oregl.clear_color_attachment_f32(ctx, ext_fb, 0, {21.0, 22.0, 23.0, 1.0})
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, ext_fb))
	f_wait := oregl.fence_create(ctx)
	testing.expect(t, oregl.fence_wait(ctx, f_wait))
	oregl.fence_destroy(ctx, f_wait)
	poll_out: [4][4]f32
	testing.expect(t, oregl.async_readback_poll(ctx, &arb, slice.to_bytes(poll_out[:])))
	testing.expect(t, math.abs(poll_out[0][0] - 21.0) < 0.001)

	unpack_src := [4][4]f32{
		{5.5, 6.5, 7.5, 1.0},
		{5.5, 6.5, 7.5, 1.0},
		{5.5, 6.5, 7.5, 1.0},
		{5.5, 6.5, 7.5, 1.0},
	}
	upbo, upok := oregl.buffer_create_slice(ctx, unpack_src[:], .Pixel_Unpack, .Static_Draw)
	testing.expect(t, upok)
	defer oregl.buffer_destroy(ctx, upbo)

	utex, utok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width = 2, height = 2, format = .RGBA32F, min_filter = .Nearest, mag_filter = .Nearest,
	})
	testing.expect(t, utok)
	defer oregl.texture_destroy(ctx, utex)

	testing.expect(t, oregl.texture_subimage_from_buffer(ctx, utex, upbo, 0, 0, 0, 2, 2))
	u_ut := [1]oregl.Uniform_Binding{{name = "u_tex", value = utex}}
	testing.expect(t, oregl.compute_pass_dispatch(ctx, copy_pass, ext_fb, u_ut[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = ext_fb, format = .RGBA32F}, slice.to_bytes(ext_out[:])))
	testing.expect(t, math.abs(ext_out[0][0] - 5.5) < 0.001 && math.abs(ext_out[0][2] - 7.5) < 0.001)

	tf_q, tfq_ok := oregl.query_create(ctx, .Transform_Feedback_Primitives_Written)
	testing.expect(t, tfq_ok)
	defer oregl.query_destroy(ctx, tf_q)
	testing.expect(t, oregl.query_begin(ctx, tf_q))
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf, tf_u[:]))
	testing.expect(t, oregl.query_end(ctx, tf_q))
	prim_written, pw_ok := oregl.query_result(ctx, tf_q)
	testing.expect(t, pw_ok && prim_written == 16)

	def_frag := `#version 300 es
precision highp float;
out vec4 o_out;
void main() {
#ifdef MULTIPLIER
	o_out = vec4(MULTIPLIER, 0.0, 0.0, 1.0);
#else
	o_out = vec4(1.0, 0.0, 0.0, 1.0);
#endif
}
`
	defs1 := [1]oregl.Shader_Define{{name = "MULTIPLIER", value = "4.25"}}
	dp1, dp1_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = def_frag, defines = defs1[:]})
	dp2, dp2_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = def_frag})
	testing.expect(t, dp1_ok && dp2_ok)
	defer oregl.compute_pass_destroy(ctx, &dp1)
	defer oregl.compute_pass_destroy(ctx, &dp2)

	testing.expect(t, oregl.compute_pass_dispatch(ctx, dp1, ext_fb))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = ext_fb, format = .RGBA32F}, slice.to_bytes(ext_out[:])))
	testing.expect(t, math.abs(ext_out[0][0] - 4.25) < 0.001)

	testing.expect(t, oregl.compute_pass_dispatch(ctx, dp2, ext_fb))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = ext_fb, format = .RGBA32F}, slice.to_bytes(ext_out[:])))
	testing.expect(t, math.abs(ext_out[0][0] - 1.0) < 0.001)

	tb, tb_ok := oregl.transient_buffer_create(ctx, 256)
	testing.expect(t, tb_ok)
	defer oregl.transient_destroy(ctx, &tb)

	tb_buf, tb_off, tba_ok := oregl.transient_alloc_slice(ctx, &tb, quad[:])
	testing.expect(t, tba_ok)
	tb_cmd, tbc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = solid_vert,
		frag  = solid_frag,
		count = 6,
		state = oregl.State_Overrides{
			framebuffer = fb8,
			depth       = oregl.depth_state(enable = false, mask = false),
		},
	})
	testing.expect(t, tbc_ok)
	defer oregl.command_destroy(ctx, tb_cmd)

	oregl.clear_depth_stencil(ctx, fb8, 1.0, 0)
	tb_attrs := [1]oregl.Attribute_Desc{
		{name = "a_pos", buffer = tb_buf, size = 2, type = .F32, stride = size_of([2]f32), offset = tb_off},
	}
	tb_u := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{0.0, 0.0, 1.0, 1.0}}}
	tb_args := oregl.Draw_Args{attributes = tb_attrs[:], uniforms = tb_u[:]}
	testing.expect(t, oregl.draw(ctx, tb_cmd, tb_args))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect_value(t, pixels[left_idx + 2], 255)
	oregl.framebuffer_invalidate(ctx, fb8, false, true, false)
	oregl.transient_reset(ctx, &tb)

	sampler_src_tex, sst_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 2,
		height     = 1,
		format     = .RGBA8,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	})
	testing.expect(t, sst_ok)
	defer oregl.texture_destroy(ctx, sampler_src_tex)
	sampler_pixels := [2][4]u8{{255, 0, 0, 255}, {0, 255, 0, 255}}
	testing.expect(t, oregl.texture_subimage(ctx, sampler_src_tex, slice.to_bytes(sampler_pixels[:])))

	s_near, sn_ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		min_lod    = f32(0.0),
		max_lod    = f32(0.0),
	})
	s_lin, sl_ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Linear,
		mag_filter = .Linear,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		min_lod    = f32(0.0),
		max_lod    = f32(0.0),
	})
	testing.expect(t, sn_ok && sl_ok)
	defer oregl.sampler_destroy(ctx, s_near)
	defer oregl.sampler_destroy(ctx, s_lin)

	dual_sampler_frag := `#version 300 es
precision highp float;
uniform sampler2D u_near;
uniform sampler2D u_lin;
out vec4 o_color;
void main() {
	vec4 n = texture(u_near, vec2(0.5, 0.5));
	vec4 l = texture(u_lin, vec2(0.5, 0.5));
	o_color = vec4(n.r, n.g, l.r, l.g);
}
`
	ds_fb, dsfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 1, height = 1, color_format = .RGBA8})
	testing.expect(t, dsfb_ok)
	defer oregl.framebuffer_destroy(ctx, ds_fb)

	ds_cmd, dsc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = oregl.GPGPU_FULLSCREEN_VERT,
		frag    = dual_sampler_frag,
		count   = 3,
		profile = true,
		state   = oregl.State_Overrides{
			framebuffer = ds_fb,
			depth       = oregl.depth_state(enable = false, mask = false),
		},
	})
	testing.expect(t, dsc_ok)
	defer oregl.command_destroy(ctx, ds_cmd)

	ds_u := [2]oregl.Uniform_Binding{
		{name = "u_near", value = sampler_src_tex, sampler = s_near},
		{name = "u_lin", value = sampler_src_tex, sampler = s_lin},
	}
	ds_args := oregl.Draw_Args{uniforms = ds_u[:]}
	testing.expect(t, oregl.draw(ctx, ds_cmd, ds_args))
	ds_px: [4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = ds_fb, format = .RGBA8}, ds_px[:]))
	near_is_sharp := (ds_px[0] == 255 && ds_px[1] == 0) || (ds_px[0] == 0 && ds_px[1] == 255)
	lin_is_blended := ds_px[2] >= 120 && ds_px[2] <= 136 && ds_px[3] >= 120 && ds_px[3] <= 136
	testing.expect(t, near_is_sharp, "nearest sampler should pick an exact texel")
	testing.expect(t, lin_is_blended, "linear sampler should blend red and green texels")

	testing.expect(t, oregl.sampler_update(ctx, s_lin, oregl.Sampler_Desc{
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	}))
	testing.expect(t, oregl.draw(ctx, ds_cmd, ds_args))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = ds_fb, format = .RGBA8}, ds_px[:]))
	lin_now_sharp := (ds_px[2] == 255 && ds_px[3] == 0) || (ds_px[2] == 0 && ds_px[3] == 255)
	testing.expect(t, lin_now_sharp, "updated sampler should now sample nearest")

	testing.expect(t, ctx.limits.timer_query)
	prof_scope, psc_ok := oregl.command_create(ctx, oregl.Command_Desc{profile = true})
	testing.expect(t, psc_ok)
	defer oregl.command_destroy(ctx, prof_scope)
	testing.expect(t, oregl.scope_begin(ctx, prof_scope))
	testing.expect(t, oregl.draw(ctx, ds_cmd, ds_args))
	oregl.scope_end(ctx)

	gl.Finish()
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	ds_stats := oregl.command_stats(ctx, ds_cmd)
	ps_stats := oregl.command_stats(ctx, prof_scope)
	testing.expect(t, ds_stats.gpu_samples >= 3)
	testing.expect(t, ds_stats.gpu_time_ns > 0)
	testing.expect(t, ps_stats.gpu_samples >= 1)
	testing.expect(t, ps_stats.gpu_time_ns > 0)

	tq, tq_ok := oregl.query_create(ctx, .Time_Elapsed)
	testing.expect(t, tq_ok)
	defer oregl.query_destroy(ctx, tq)
	testing.expect(t, oregl.query_begin(ctx, tq))
	testing.expect(t, oregl.draw(ctx, ds_cmd, ds_args))
	testing.expect(t, oregl.query_end(ctx, tq))
	gl.Finish()
	testing.expect(t, oregl.query_result_available(ctx, tq))
	tq_ns, tq_rok := oregl.query_result_u64(ctx, tq)
	testing.expect(t, tq_rok && tq_ns > 0)

	r11_fb, r11_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 2, height = 2, color_format = .R11F_G11F_B10F})
	testing.expect(t, r11_ok)
	defer oregl.framebuffer_destroy(ctx, r11_fb)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{1.0, 0.5, 0.25, 1.0}, framebuffer = r11_fb})
	r11_packed: [4]u32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 2, framebuffer = r11_fb, format = .R11F_G11F_B10F}, slice.to_bytes(r11_packed[:])))
	testing.expect(t, r11_packed[0] != 0)

	stencil_cube, scb_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 8, depth = false, stencil = true})
	testing.expect(t, scb_ok)
	defer oregl.framebuffer_cube_destroy(ctx, stencil_cube)

	idx_verts := [4][2]f32{{-1, -1}, {1, -1}, {1, 1}, {-1, 1}}
	ivb, ivb_ok := oregl.buffer_create_slice(ctx, idx_verts[:])
	testing.expect(t, ivb_ok)
	defer oregl.buffer_destroy(ctx, ivb)
	iel1, iel1_ok := oregl.elements_create_u16(ctx, []u16{0, 1, 2, 0, 2, 3}, .Triangles, .Dynamic_Draw)
	iel2, iel2_ok := oregl.elements_create_u16(ctx, []u16{0, 1, 2}, .Triangles, .Static_Draw)
	testing.expect(t, iel1_ok && iel2_ok)
	defer oregl.elements_destroy(ctx, iel1)
	defer oregl.elements_destroy(ctx, iel2)

	const_vert := `#version 300 es
in vec2 a_pos;
in vec4 a_col;
out vec4 v_col;
void main() {
	v_col = a_col;
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
`
	const_frag := `#version 300 es
precision highp float;
in vec4 v_col;
out vec4 o_color;
void main() {
	o_color = v_col;
}
`
	c_attrs_red := [2]oregl.Attribute_Desc{
		{name = "a_pos", buffer = ivb, size = 2, type = .F32, stride = size_of([2]f32)},
		{name = "a_col", constant = [4]f32{1.0, 0.0, 0.0, 1.0}},
	}
	c_attrs_grn := [2]oregl.Attribute_Desc{
		{name = "a_pos", buffer = ivb, size = 2, type = .F32, stride = size_of([2]f32)},
		{name = "a_col", constant = [4]f32{0.0, 1.0, 0.0, 1.0}},
	}
	cmd_red, cr_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = const_vert,
		frag       = const_frag,
		attributes = c_attrs_red[:],
		elements   = iel1,
		state      = oregl.State_Overrides{framebuffer = fb8, depth = oregl.depth_state(enable = false, mask = false)},
	})
	cmd_grn, cg_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = const_vert,
		frag       = const_frag,
		attributes = c_attrs_grn[:],
		elements   = iel1,
		state      = oregl.State_Overrides{framebuffer = fb8, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, cr_ok && cg_ok)
	defer oregl.command_destroy(ctx, cmd_red)
	defer oregl.command_destroy(ctx, cmd_grn)

	testing.expect(t, oregl.draw(ctx, cmd_grn))
	testing.expect(t, oregl.elements_subdata_slice(ctx, iel1, []u16{0, 1, 2, 0, 2, 3}))
	testing.expect(t, oregl.draw(ctx, cmd_red))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect(t, pixels[left_idx] == 255 && pixels[left_idx + 1] == 0)

	testing.expect(t, oregl.draw(ctx, cmd_grn))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect(t, pixels[left_idx] == 0 && pixels[left_idx + 1] == 255)

	dyn_col := [1]oregl.Attribute_Desc{{name = "a_col", constant = [4]f32{0.0, 0.0, 1.0, 1.0}}}
	dyn_args := oregl.Draw_Args{attributes = dyn_col[:]}
	testing.expect(t, oregl.draw(ctx, cmd_red, dyn_args))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect(t, pixels[left_idx + 2] == 255 && pixels[left_idx] == 0)

	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = fb8})
	el_ov := oregl.Draw_Args{elements = iel2}
	testing.expect(t, oregl.draw(ctx, cmd_red, el_ov))
	testing.expect(t, oregl.draw(ctx, cmd_grn))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	top_left_idx := (14 * 16 + 1) * 4
	testing.expect_value(t, pixels[top_left_idx + 1], 255)

	batch_base_u := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{0.0, 1.0, 0.0, 1.0}}}
	batch_cmd, bcmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = solid_vert,
		frag       = solid_frag,
		attributes = []oregl.Attribute_Desc{{name = "a_pos", buffer = ivb, size = 2, type = .F32, stride = size_of([2]f32)}},
		elements   = iel1,
		uniforms   = batch_base_u[:],
		state      = oregl.State_Overrides{framebuffer = fb8, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, bcmd_ok)
	defer oregl.command_destroy(ctx, batch_cmd)
	item0_u := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{1.0, 0.0, 0.0, 1.0}}}
	b_items := [2]oregl.Draw_Args{
		{uniforms = item0_u[:]},
		{},
	}
	testing.expect(t, oregl.draw_batch(ctx, batch_cmd, b_items[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect(t, pixels[left_idx] == 0 && pixels[left_idx + 1] == 255)

	blit_dst, bd_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 16, height = 16, color_format = .RGBA8})
	testing.expect(t, bd_ok)
	defer oregl.framebuffer_destroy(ctx, blit_dst)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = blit_dst})
	sc_cmd, scc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = solid_vert,
		frag  = solid_frag,
		count = 0,
		state = oregl.State_Overrides{framebuffer = fb8, scissor = oregl.scissor_state(0, 0, 1, 1, true)},
	})
	testing.expect(t, scc_ok)
	defer oregl.command_destroy(ctx, sc_cmd)
	testing.expect(t, oregl.draw(ctx, sc_cmd))
	testing.expect(t, oregl.blit_framebuffer(ctx, oregl.Blit_Options{src_fbo = fb8, dst_fbo = blit_dst, color = true}))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = blit_dst, format = .RGBA8}, pixels[:]))
	testing.expect_value(t, pixels[top_left_idx + 1], 255)

	rgb_aligned := [24]u8{
		255, 0, 0,   255, 0, 0,   255, 0, 0,   0, 0, 0,
		0, 255, 0,   0, 255, 0,   0, 255, 0,   0, 0, 0,
	}
	flip_tex, ftok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 3,
		height     = 2,
		format     = .RGB8,
		alignment  = 4,
		flip_y     = true,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		data       = rgb_aligned[:],
	})
	testing.expect(t, ftok)
	defer oregl.texture_destroy(ctx, flip_tex)
	flip_fb, ffb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 3, height = 2, colors = {{texture = flip_tex}}})
	testing.expect(t, ffb_ok)
	defer oregl.framebuffer_destroy(ctx, flip_fb)
	flip_out: [3 * 2 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 3, height = 2, framebuffer = flip_fb, format = .RGBA8}, flip_out[:]))
	testing.expect(t, flip_out[0] == 0 && flip_out[1] == 255)
	testing.expect(t, flip_out[3 * 4] == 255 && flip_out[3 * 4 + 1] == 0)

	testing.expect(t, ctx.limits.max_viewport_dims[0] >= 1024 && ctx.limits.max_viewport_dims[1] >= 1024)
	testing.expect(t, ctx.limits.max_varying_vectors >= 15)
	testing.expect(t, len(ctx.limits.vendor) > 0 && len(ctx.limits.renderer) > 0)
	testing.expect(t, len(ctx.limits.version) > 0 && len(ctx.limits.glsl_version) > 0)
	testing.expect(t, !oregl.has_extension(ctx, "GL_FAKE_NONEXISTENT_EXT"))

	arr_src_fb, asfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8})
	testing.expect(t, asfb_ok)
	defer oregl.framebuffer_destroy(ctx, arr_src_fb)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0.0, 1.0, 0.0, 1.0}, framebuffer = arr_src_fb})

	arr_tex, at_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_2D_Array,
		width      = 4,
		height     = 4,
		depth      = 2,
		format     = .RGBA8,
		min_filter = .Nearest,
		mag_filter = .Nearest,
	})
	testing.expect(t, at_ok)
	defer oregl.texture_destroy(ctx, arr_tex)
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, arr_tex, arr_src_fb, 0, 0, 4, 4, 0, 0, 0, 0, 1))

	arr_dst_fb, adfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8})
	testing.expect(t, adfb_ok)
	defer oregl.framebuffer_destroy(ctx, arr_dst_fb)
	arr_sample_frag := `#version 300 es
precision highp float;
precision highp sampler2DArray;
uniform sampler2DArray u_arr;
out vec4 o_color;
void main() {
	o_color = texture(u_arr, vec3(0.5, 0.5, 1.0));
}
`
	arr_cmd, ac_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = arr_sample_frag,
		count = 3,
		state = oregl.State_Overrides{framebuffer = arr_dst_fb, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, ac_ok)
	defer oregl.command_destroy(ctx, arr_cmd)
	arr_u := [1]oregl.Uniform_Binding{{name = "u_arr", value = arr_tex}}
	arr_args := oregl.Draw_Args{uniforms = arr_u[:]}
	testing.expect(t, oregl.draw(ctx, arr_cmd, arr_args))
	arr_px: [4 * 4 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = arr_dst_fb, format = .RGBA8}, arr_px[:]))
	testing.expect(t, arr_px[0] == 0 && arr_px[1] == 255 && arr_px[2] == 0 && arr_px[3] == 255)

	mat_vert := `#version 300 es
in vec2 a_pos;
in mat4 a_xform;
void main() {
	gl_Position = a_xform * vec4(a_pos, 0.0, 1.0);
}
`
	mat_quad := [6][2]f32{
		{-0.25, -0.25}, {0.25, -0.25}, {0.25, 0.25},
		{-0.25, -0.25}, {0.25, 0.25}, {-0.25, 0.25},
	}
	mat_qbuf, mq_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{data = slice.to_bytes(mat_quad[:])})
	testing.expect(t, mq_ok)
	defer oregl.buffer_destroy(ctx, mat_qbuf)
	shift_right := matrix[4, 4]f32{
		1, 0, 0, 0.5,
		0, 1, 0, 0.0,
		0, 0, 1, 0.0,
		0, 0, 0, 1.0,
	}
	shift_left := matrix[4, 4]f32{
		1, 0, 0, -0.5,
		0, 1, 0, 0.0,
		0, 0, 1, 0.0,
		0, 0, 0, 1.0,
	}
	mat_ibuf_r, mr_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{data = slice.bytes_from_ptr(&shift_right, size_of(matrix[4, 4]f32))})
	mat_ibuf_l, ml_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{data = slice.bytes_from_ptr(&shift_left, size_of(matrix[4, 4]f32))})
	testing.expect(t, mr_ok && ml_ok)
	defer oregl.buffer_destroy(ctx, mat_ibuf_r)
	defer oregl.buffer_destroy(ctx, mat_ibuf_l)
	mat_vao, mvao_ok := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = mat_qbuf, size = 2, type = .F32, stride = size_of([2]f32)},
			{location = 2, buffer = mat_ibuf_r, size = 4, type = .F32, stride = size_of(matrix[4, 4]f32), divisor = 1, matrix_cols = 4},
		},
	})
	testing.expect(t, mvao_ok)
	defer oregl.vao_destroy(ctx, mat_vao)
	mat_cmd, mcmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert             = mat_vert,
		frag             = solid_frag,
		vao              = mat_vao,
		count            = 6,
		instances        = 1,
		attrib_locations = {{name = "a_pos", location = 0}, {name = "a_xform", location = 2}},
		uniforms         = {{name = "u_color", value = [4]f32{1.0, 0.0, 1.0, 1.0}}},
		state            = oregl.State_Overrides{framebuffer = fb8, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, mcmd_ok)
	defer oregl.command_destroy(ctx, mat_cmd)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = fb8})
	testing.expect(t, oregl.draw(ctx, mat_cmd))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	mat_right_idx := (8 * 16 + 12) * 4
	left_mid_idx := (8 * 16 + 4) * 4
	testing.expect(t, pixels[mat_right_idx] == 255 && pixels[mat_right_idx + 2] == 255 && pixels[left_mid_idx] == 0)

	testing.expect(t, oregl.vao_update(ctx, mat_vao, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = mat_qbuf, size = 2, type = .F32, stride = size_of([2]f32)},
			{location = 2, buffer = mat_ibuf_l, size = 4, type = .F32, stride = size_of(matrix[4, 4]f32), divisor = 1, matrix_cols = 4},
		},
	}))
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = fb8})
	testing.expect(t, oregl.draw(ctx, mat_cmd))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 16, height = 16, framebuffer = fb8, format = .RGBA8}, pixels[:]))
	testing.expect(t, pixels[left_mid_idx] == 255 && pixels[left_mid_idx + 2] == 255 && pixels[mat_right_idx] == 0)

	extra_u_frag := `#version 300 es
precision highp float;
uniform bvec4 u_b4;
uniform bool u_ba[2];
uniform uvec2 u_u2a[2];
uniform mat2 u_m2a[2];
out vec4 o_color;
void main() {
	float r = (u_b4.x && !u_b4.y && u_b4.z && !u_b4.w) ? 1.0 : 0.0;
	float g = (u_ba[0] && !u_ba[1]) ? 1.0 : 0.0;
	float b = (u_u2a[1].x == 3u && u_u2a[1].y == 4u) ? 1.0 : 0.0;
	vec2 v = u_m2a[1] * vec2(0.5, 0.0);
	float a = abs(v.x - 1.0) < 0.01 ? 1.0 : 0.0;
	o_color = vec4(r, g, b, a);
}
`
	ex_ba := [2]bool{true, false}
	ex_u2 := [2][2]u32{{1, 2}, {3, 4}}
	ex_m2 := [2]matrix[2, 2]f32{
		matrix[2, 2]f32{1, 0, 0, 1},
		matrix[2, 2]f32{2, 0, 0, 2},
	}
	ex_u_cmd, exu_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = extra_u_frag,
		count = 3,
		uniforms = {
			{name = "u_b4", value = [4]bool{true, false, true, false}},
			{name = "u_ba", value = ex_ba[:]},
			{name = "u_u2a", value = ex_u2[:]},
			{name = "u_m2a", value = ex_m2[:]},
		},
		state = oregl.State_Overrides{framebuffer = arr_dst_fb, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, exu_ok)
	defer oregl.command_destroy(ctx, ex_u_cmd)
	testing.expect(t, oregl.draw(ctx, ex_u_cmd))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = arr_dst_fb, format = .RGBA8}, arr_px[:]))
	testing.expect(t, arr_px[0] == 255 && arr_px[1] == 255 && arr_px[2] == 255 && arr_px[3] == 255)

	oregl.set_profiling(ctx, true)
	opt_out_cmd, ooc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = oregl.GPGPU_FULLSCREEN_VERT,
		frag    = extra_u_frag,
		count   = 3,
		profile = false,
		state   = oregl.State_Overrides{framebuffer = arr_dst_fb, depth = oregl.depth_state(enable = false, mask = false)},
	})
	testing.expect(t, ooc_ok)
	defer oregl.command_destroy(ctx, opt_out_cmd)
	testing.expect(t, oregl.draw(ctx, opt_out_cmd))
	gl.Finish()
	oregl.poll_timers(ctx)
	testing.expect_value(t, oregl.command_stats(ctx, opt_out_cmd).cpu_time_ns, i64(0))
	testing.expect_value(t, oregl.command_stats(ctx, opt_out_cmd).gpu_samples, u64(0))
	oregl.set_profiling(ctx, false)

	upd_rb, urb_ok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 8, height = 8, format = .Depth24})
	testing.expect(t, urb_ok)
	defer oregl.renderbuffer_destroy(ctx, upd_rb)
	testing.expect(t, oregl.renderbuffer_update(ctx, upd_rb, oregl.Renderbuffer_Desc{width = 16, height = 12, format = .Depth24_Stencil8}))
	urb_w, urb_h := oregl.renderbuffer_size(ctx, upd_rb)
	testing.expect(t, urb_w == 16 && urb_h == 12)

	testing.expect(t, oregl.framebuffer_update(ctx, arr_dst_fb, oregl.Framebuffer_Desc{width = 6, height = 6, color_format = .RGBA8, depth = true}))
	ufw, ufh := oregl.framebuffer_size(ctx, arr_dst_fb)
	testing.expect(t, ufw == 6 && ufh == 6)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0.0, 0.0, 1.0, 1.0}, framebuffer = arr_dst_fb})
	upd_px: [6 * 6 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 6, height = 6, framebuffer = arr_dst_fb, format = .RGBA8}, upd_px[:]))
	testing.expect(t, upd_px[0] == 0 && upd_px[1] == 0 && upd_px[2] == 255 && upd_px[3] == 255)

	upd_cube, uc_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 8, depth = true})
	testing.expect(t, uc_ok)
	defer oregl.framebuffer_cube_destroy(ctx, upd_cube)
	testing.expect(t, oregl.framebuffer_cube_update(ctx, upd_cube, oregl.Framebuffer_Cube_Desc{radius = 16, depth = true}))
	testing.expect_value(t, oregl.framebuffer_cube_radius(ctx, upd_cube), i32(16))

	testing.expect(t, bool(gl.IsEnabled(gl.PROGRAM_POINT_SIZE)))
	testing.expect(t, bool(gl.IsEnabled(gl.TEXTURE_CUBE_MAP_SEAMLESS)))
	gl.Disable(gl.PROGRAM_POINT_SIZE)
	gl.Disable(gl.TEXTURE_CUBE_MAP_SEAMLESS)
	oregl.refresh(ctx)
	testing.expect(t, bool(gl.IsEnabled(gl.PROGRAM_POINT_SIZE)))
	testing.expect(t, bool(gl.IsEnabled(gl.TEXTURE_CUBE_MAP_SEAMLESS)))

	grid_data := [2 * 2 * 2][4]u8{
		{1, 2, 3, 255}, {4, 5, 6, 255}, {7, 8, 9, 255}, {10, 11, 12, 255},
		{13, 14, 15, 255}, {16, 17, 18, 255}, {19, 20, 21, 255}, {22, 23, 24, 255},
	}
	u8_tex3d, u8_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_3D,
		width      = 2,
		height     = 2,
		depth      = 2,
		format     = .RGBA8UI,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		data       = slice.to_bytes(grid_data[:]),
	})
	testing.expect(t, u8_ok)
	defer oregl.texture_destroy(ctx, u8_tex3d)
	shared_drb := oregl.framebuffer_depth_renderbuffer(ctx, arr_dst_fb)
	testing.expect(t, shared_drb.id != 0)
	fwd_shared_fb, fsfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width            = 6,
		height           = 6,
		color_format     = .RGBA16F,
		depth_attachment = {renderbuffer = shared_drb},
	})
	testing.expect(t, fsfb_ok)
	defer oregl.framebuffer_destroy(ctx, fwd_shared_fb)

	pvp_verts := [4][4]f32{
		{-1.0, -1.0, 0.0, 1.0},
		{ 1.0, -1.0, 0.0, 1.0},
		{ 1.0,  1.0, 0.0, 1.0},
		{-1.0,  1.0, 0.0, 1.0},
	}
	pvp_tex, pvp_tok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_2D,
		format     = .RGBA32F,
		width      = 4,
		height     = 1,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		data       = slice.to_bytes(pvp_verts[:]),
	})
	testing.expect(t, pvp_tok)
	defer oregl.texture_destroy(ctx, pvp_tex)
	pvp_indices := [6]u16{0, 1, 2, 0, 2, 3}
	pvp_ebo, pvp_eok := oregl.elements_create_u16(ctx, pvp_indices[:])
	testing.expect(t, pvp_eok)
	defer oregl.elements_destroy(ctx, pvp_ebo)
	PVP_VERT :: `#version 300 es
precision highp float;
uniform sampler2D u_vpool;
void main() {
	vec4 v = texelFetch(u_vpool, ivec2(gl_VertexID, 0), 0);
	gl_Position = vec4(v.xy, 0.0, 1.0);
}
`
	PVP_FRAG :: `#version 300 es
precision highp float;
out vec4 out_col;
void main() {
	out_col = vec4(0.0, 1.0, 0.0, 1.0);
}
`
	pvp_cmd, pvp_cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert     = PVP_VERT,
		frag     = PVP_FRAG,
		uniforms = {{name = "u_vpool", value = pvp_tex}},
		state    = oregl.State_Overrides{
			framebuffer = arr_dst_fb,
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
		},
	})
	testing.expect(t, pvp_cok)
	defer oregl.command_destroy(ctx, pvp_cmd)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = arr_dst_fb})
	pvp_args := oregl.Draw_Args{elements = pvp_ebo}
	testing.expect(t, oregl.draw(ctx, pvp_cmd, pvp_args))
	pvp_px: [6 * 6 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 6, height = 6, framebuffer = arr_dst_fb, format = .RGBA8}, pvp_px[:]))
	testing.expect(t, pvp_px[0] == 0 && pvp_px[1] == 255 && pvp_px[2] == 0 && pvp_px[3] == 255)

	oregl.push_debug_group(ctx, "HardeningRealGL")
	oregl.set_validation_mode(ctx, .Strict)

	INTRO_VERT :: `#version 300 es
void main() {
	vec2 pos = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);
	gl_Position = vec4(pos, 0.0, 1.0);
}
`
	INTRO_FRAG :: `#version 300 es
precision highp float;
uniform int u_mode;
uniform sampler2D u_tex;
layout(std140) uniform IntroBlock {
	vec4 u_tint;
	vec4 u_pad;
};
out vec4 o_col;
void main() {
	vec4 t = texelFetch(u_tex, ivec2(0, 0), 0);
	o_col = (u_mode == 1) ? u_tint : t;
}
`
	intro_cmd, intro_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = INTRO_VERT,
		frag  = INTRO_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			framebuffer = arr_dst_fb,
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
		},
	})
	testing.expect(t, intro_ok)
	defer oregl.command_destroy(ctx, intro_cmd)

	intro_ubo, intro_ubo_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Uniform, size = 512})
	testing.expect(t, intro_ubo_ok)
	defer oregl.buffer_destroy(ctx, intro_ubo)
	ubo_vals := [8]f32{0.0, 0.0, 1.0, 1.0, 0, 0, 0, 0}
	testing.expect(t, oregl.buffer_update_slice(ctx, intro_ubo, ubo_vals[:]))

	bad_type_args := oregl.Draw_Args{
		uniforms = {{name = "u_mode", value = f32(1.0)}, {name = "u_tex", value = pvp_tex}},
		ubos     = {{block_name = "IntroBlock", buffer = intro_ubo, offset = 0, size = 32}},
	}
	testing.expect(t, !oregl.draw(ctx, intro_cmd, bad_type_args))

	bad_ubo_sz_args := oregl.Draw_Args{
		uniforms = {{name = "u_mode", value = i32(1)}, {name = "u_tex", value = pvp_tex}},
		ubos     = {{block_name = "IntroBlock", buffer = intro_ubo, offset = 0, size = 16}},
	}
	testing.expect(t, !oregl.draw(ctx, intro_cmd, bad_ubo_sz_args))

	good_intro_args := oregl.Draw_Args{
		uniforms = {{name = "u_mode", value = i32(1)}, {name = "u_tex", value = pvp_tex}},
		ubos     = {{block_name = "IntroBlock", buffer = intro_ubo, offset = 0, size = 32}},
	}
	testing.expect(t, oregl.draw(ctx, intro_cmd, good_intro_args))
	intro_px: [6 * 6 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 6, height = 6, framebuffer = arr_dst_fb, format = .RGBA8}, intro_px[:]))
	testing.expect(t, intro_px[0] == 0 && intro_px[1] == 0 && intro_px[2] == 255 && intro_px[3] == 255)

	discard_scope_cmd, ds_ok := oregl.command_create(ctx, oregl.Command_Desc{
		state = oregl.State_Overrides{rasterizer_discard = true},
	})
	testing.expect(t, ds_ok)
	defer oregl.command_destroy(ctx, discard_scope_cmd)
	testing.expect(t, oregl.scope_begin(ctx, discard_scope_cmd))
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{1, 0, 0, 1}, framebuffer = arr_dst_fb})
	oregl.scope_end(ctx)
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 6, height = 6, framebuffer = arr_dst_fb, format = .RGBA8}, intro_px[:]))
	testing.expect(t, intro_px[0] == 255 && intro_px[1] == 0 && intro_px[2] == 0 && intro_px[3] == 255)

	flip_src_fb, flip_s_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8})
	flip_dst_fb, flip_d_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8})
	testing.expect(t, flip_s_ok && flip_d_ok)
	defer oregl.framebuffer_destroy(ctx, flip_src_fb)
	defer oregl.framebuffer_destroy(ctx, flip_dst_fb)
	oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0, 0, 0, 1}, framebuffer = flip_src_fb})
	yellow_rows: [4 * 2 * 4]u8
	for i := 0; i < len(yellow_rows); i += 4 {
		yellow_rows[i + 0] = 255
		yellow_rows[i + 1] = 255
		yellow_rows[i + 2] = 0
		yellow_rows[i + 3] = 255
	}
	testing.expect(t, oregl.texture_subimage(ctx, oregl.framebuffer_color_texture(ctx, flip_src_fb), yellow_rows[:], 0, 0, 4, 2))
	testing.expect(t, oregl.blit_framebuffer(ctx, oregl.Blit_Options{
		src_fbo = flip_src_fb,
		dst_fbo = flip_dst_fb,
		color   = true,
		flip_y  = true,
	}))
	flip_px: [4 * 4 * 4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = flip_dst_fb, format = .RGBA8}, flip_px[:]))
	top_off := 3 * 4 * 4
	testing.expect(t, flip_px[0] == 0 && flip_px[1] == 0 && flip_px[top_off] == 255 && flip_px[top_off + 1] == 255)

	oregl.pop_debug_group(ctx)
	testing.expect_value(t, oregl.check_gl_errors(ctx, "hardening"), oregl.GL_NO_ERROR)

	oregl.push_debug_group(ctx, "GPGPUExtRealGL")
	testing.expect(t, ctx.limits.float_blend)

	HIST_VERT :: `#version 300 es
precision highp float;
uniform sampler2D u_samples;
out vec4 v_value;
void main() {
	vec4 s = texelFetch(u_samples, ivec2(gl_VertexID, 0), 0);
	if (s.x < 0.0) {
		gl_Position = vec4(2.0, 2.0, 0.0, 1.0);
		gl_PointSize = 0.0;
		v_value = vec4(0.0);
		return;
	}
	float bin = s.x;
	float ndc_x = ((bin + 0.5) / 4.0) * 2.0 - 1.0;
	gl_Position = vec4(ndc_x, 0.0, 0.0, 1.0);
	gl_PointSize = 1.0;
	v_value = vec4(s.y, s.z, 0.0, 1.0);
}
`
	hist_samples := [10][4]f32{
		{0, 1, 5, 0},
		{2, 2, 10, 0},
		{-1, 99, 99, 0},
		{0, 4, 2, 0},
		{1, 7, 3, 0},
		{2, 3, 20, 0},
		{2, 5, 1, 0},
		{-1, 50, 50, 0},
		{0, 2, 9, 0},
		{2, 1, 15, 0},
	}
	hist_in_tex, hin_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width  = 10,
		height = 1,
		format = .RGBA32F,
		data   = slice.to_bytes(hist_samples[:]),
	})
	hist_fbo32, hf32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 1, color_format = .RGBA32F})
	hist_fbo16, hf16_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 1, color_format = .RGBA16F})
	testing.expect(t, hin_ok && hf32_ok && hf16_ok)
	defer oregl.texture_destroy(ctx, hist_in_tex)
	defer oregl.framebuffer_destroy(ctx, hist_fbo32)
	defer oregl.framebuffer_destroy(ctx, hist_fbo16)

	sc_add, sca_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = HIST_VERT, op = .Add})
	sc_min, scm_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = HIST_VERT, op = .Min})
	sc_max, scx_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = HIST_VERT, op = .Max})
	testing.expect(t, sca_ok && scm_ok && scx_ok)
	defer oregl.scatter_pass_destroy(ctx, &sc_add)
	defer oregl.scatter_pass_destroy(ctx, &sc_min)
	defer oregl.scatter_pass_destroy(ctx, &sc_max)

	hist_u := [1]oregl.Uniform_Binding{{name = "u_samples", value = hist_in_tex}}
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_add, hist_fbo32, 10, hist_u[:]))
	hist_out: [4][4]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 1, framebuffer = hist_fbo32, format = .RGBA32F}, slice.to_bytes(hist_out[:])))
	testing.expect(t, math.abs(hist_out[0][0] - 7.0) < 0.001 && math.abs(hist_out[0][3] - 3.0) < 0.001)
	testing.expect(t, math.abs(hist_out[1][0] - 7.0) < 0.001 && math.abs(hist_out[1][3] - 1.0) < 0.001)
	testing.expect(t, math.abs(hist_out[2][0] - 11.0) < 0.001 && math.abs(hist_out[2][3] - 4.0) < 0.001)
	testing.expect(t, math.abs(hist_out[3][0] - 0.0) < 0.001 && math.abs(hist_out[3][3] - 0.0) < 0.001)

	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_min, hist_fbo32, 10, hist_u[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 1, framebuffer = hist_fbo32, format = .RGBA32F}, slice.to_bytes(hist_out[:])))
	testing.expect(t, math.abs(hist_out[0][1] - 2.0) < 0.001 && math.abs(hist_out[2][1] - 1.0) < 0.001)

	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_max, hist_fbo32, 10, hist_u[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 1, framebuffer = hist_fbo32, format = .RGBA32F}, slice.to_bytes(hist_out[:])))
	testing.expect(t, math.abs(hist_out[0][1] - 9.0) < 0.001 && math.abs(hist_out[2][1] - 20.0) < 0.001)

	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_min, hist_fbo16, 10, hist_u[:]))
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 1, framebuffer = hist_fbo16, format = .RGBA32F}, slice.to_bytes(hist_out[:])))
	testing.expect(t, math.abs(hist_out[0][1] - 2.0) < 0.01 && math.abs(hist_out[3][0] - 65504.0) < 1.0)

	VAO_SCATTER_VERT :: `#version 300 es
precision highp float;
layout(location = 0) in vec2 a_bin_val;
out vec4 v_value;
void main() {
	float ndc_x = ((a_bin_val.x + 0.5) / 2.0) * 2.0 - 1.0;
	gl_Position = vec4(ndc_x, 0.0, 0.0, 1.0);
	gl_PointSize = 1.0;
	v_value = vec4(a_bin_val.y, 0.0, 0.0, 1.0);
}
`
	vsc_pts := [4][2]f32{{0, 10}, {1, 20}, {0, 5}, {1, 3}}
	vsc_vbo, vsc_vbo_ok := oregl.buffer_create_slice(ctx, vsc_pts[:])
	vsc_vao, vsc_vao_ok := oregl.vao_create(ctx, oregl.VAO_Desc{attributes = {{location = 0, buffer = vsc_vbo, size = 2, stride = 8}}})
	vsc_fbo, vsc_fbo_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 2, height = 1, color_format = .RGBA32F})
	vsc_pass, vsc_p_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = VAO_SCATTER_VERT, op = .Add})
	testing.expect(t, vsc_vbo_ok && vsc_vao_ok && vsc_fbo_ok && vsc_p_ok)
	defer oregl.buffer_destroy(ctx, vsc_vbo)
	defer oregl.vao_destroy(ctx, vsc_vao)
	defer oregl.framebuffer_destroy(ctx, vsc_fbo)
	defer oregl.scatter_pass_destroy(ctx, &vsc_pass)

	testing.expect(t, oregl.scatter_pass_dispatch(ctx, vsc_pass, vsc_fbo, 4, vao = vsc_vao))
	vsc_out: [2][4]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 2, height = 1, framebuffer = vsc_fbo, format = .RGBA32F}, slice.to_bytes(vsc_out[:])))
	testing.expect(t, math.abs(vsc_out[0][0] - 15.0) < 0.001 && math.abs(vsc_out[1][0] - 23.0) < 0.001)

	npot_in: [15]f32
	for i in 0 ..< 15 {
		npot_in[i] = f32(i + 1)
	}
	scan_in_tex, sin_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width  = 5,
		height = 3,
		format = .R32F,
		data   = slice.to_bytes(npot_in[:]),
	})
	ps_npot, psn_ok := oregl.prefix_scan_create(ctx, 5, 3, .R32F)
	testing.expect(t, sin_ok && psn_ok)
	defer oregl.texture_destroy(ctx, scan_in_tex)
	defer oregl.prefix_scan_destroy(ctx, &ps_npot)

	_, sr_ok := oregl.prefix_scan_run(ctx, &ps_npot, scan_in_tex)
	testing.expect(t, sr_ok)
	npot_out: [15]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{
		width       = 5,
		height      = 3,
		framebuffer = oregl.prefix_scan_result_fbo(&ps_npot),
		format      = .R32F,
	}, slice.to_bytes(npot_out[:])))
	scan_expected_sum: f32 = 0
	for i in 0 ..< 15 {
		scan_expected_sum += f32(i + 1)
		testing.expect(t, math.abs(npot_out[i] - scan_expected_sum) < 0.001)
	}

	one_val := [1]f32{42.0}
	one_tex, ot_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 1, height = 1, format = .R32F, data = slice.to_bytes(one_val[:])})
	ps_one, pso_ok := oregl.prefix_scan_create(ctx, 1, 1, .R32F)
	testing.expect(t, ot_ok && pso_ok)
	defer oregl.texture_destroy(ctx, one_tex)
	defer oregl.prefix_scan_destroy(ctx, &ps_one)
	_, s1_ok := oregl.prefix_scan_run(ctx, &ps_one, one_tex)
	testing.expect(t, s1_ok)
	one_out: [1]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = oregl.prefix_scan_result_fbo(&ps_one), format = .R32F}, slice.to_bytes(one_out[:])))
	testing.expect(t, math.abs(one_out[0] - 42.0) < 0.001)

	COMPACT_VERT :: `#version 300 es
precision highp float;
uniform sampler2D u_data;
uniform sampler2D u_pred;
uniform sampler2D u_scan;
uniform ivec2 u_size;
out vec4 v_value;
void main() {
	int idx = gl_VertexID;
	ivec2 sc = ivec2(idx % u_size.x, idx / u_size.x);
	if (texelFetch(u_pred, sc, 0).x < 0.5) {
		gl_Position = vec4(2.0, 2.0, 0.0, 1.0);
		gl_PointSize = 0.0;
		v_value = vec4(0.0);
		return;
	}
	int dst_idx = int(round(texelFetch(u_scan, sc, 0).x)) - 1;
	ivec2 dc = ivec2(dst_idx % u_size.x, dst_idx / u_size.x);
	vec2 ndc = ((vec2(dc) + 0.5) / vec2(u_size)) * 2.0 - 1.0;
	gl_Position = vec4(ndc, 0.0, 1.0);
	gl_PointSize = 1.0;
	v_value = texelFetch(u_data, sc, 0);
}
`
	comp_data := [8][4]f32{
		{10, 0, 0, 1}, {20, 0, 0, 1}, {30, 0, 0, 1}, {40, 0, 0, 1},
		{50, 0, 0, 1}, {60, 0, 0, 1}, {70, 0, 0, 1}, {80, 0, 0, 1},
	}
	comp_pred := [8]f32{1, 0, 1, 1, 0, 0, 1, 0}
	cd_tex, cd_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 2, format = .RGBA32F, data = slice.to_bytes(comp_data[:])})
	cp_tex, cpred_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 2, format = .R32F, data = slice.to_bytes(comp_pred[:])})
	c_scan, cs_ok := oregl.prefix_scan_create(ctx, 4, 2, .R32F)
	c_scatter, csc_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = COMPACT_VERT, op = .Overwrite})
	c_out_fbo, co_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 2, color_format = .RGBA32F})
	c_count_rb, crb_ok := oregl.async_readback_create(ctx, 1, 1, .R32F)
	testing.expect(t, cd_ok && cpred_ok && cs_ok && csc_ok && co_ok && crb_ok)
	defer oregl.texture_destroy(ctx, cd_tex)
	defer oregl.texture_destroy(ctx, cp_tex)
	defer oregl.prefix_scan_destroy(ctx, &c_scan)
	defer oregl.scatter_pass_destroy(ctx, &c_scatter)
	defer oregl.framebuffer_destroy(ctx, c_out_fbo)
	defer oregl.async_readback_destroy(ctx, &c_count_rb)

	scanned_tex, sc_run_ok := oregl.prefix_scan_run(ctx, &c_scan, cp_tex)
	testing.expect(t, sc_run_ok)
	c_uniforms := [4]oregl.Uniform_Binding{
		{name = "u_data", value = cd_tex},
		{name = "u_pred", value = cp_tex},
		{name = "u_scan", value = scanned_tex},
		{name = "u_size", value = [2]i32{4, 2}},
	}
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, c_scatter, c_out_fbo, 8, c_uniforms[:]))
	testing.expect(t, oregl.async_readback_begin(ctx, &c_count_rb, oregl.prefix_scan_result_fbo(&c_scan), 0, 3, 1))
	alive_f32: [1]f32
	testing.expect(t, oregl.async_readback_read(ctx, &c_count_rb, slice.to_bytes(alive_f32[:])))
	testing.expect(t, math.abs(alive_f32[0] - 4.0) < 0.001)

	comp_out: [8][4]f32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 2, framebuffer = c_out_fbo, format = .RGBA32F}, slice.to_bytes(comp_out[:])))
	testing.expect(t, math.abs(comp_out[0][0] - 10.0) < 0.001)
	testing.expect(t, math.abs(comp_out[1][0] - 30.0) < 0.001)
	testing.expect(t, math.abs(comp_out[2][0] - 40.0) < 0.001)
	testing.expect(t, math.abs(comp_out[3][0] - 70.0) < 0.001)

	rgpu, rgpu_ok := oregl.reduction_create(ctx, 4, 2, .Sum, .RGBA32F)
	rgpu_rb, rgpu_rb_ok := oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	testing.expect(t, rgpu_ok && rgpu_rb_ok)
	defer oregl.reduction_destroy(ctx, &rgpu)
	defer oregl.async_readback_destroy(ctx, &rgpu_rb)
	rgpu_fbo, rgpu_run_ok := oregl.reduction_run_gpu(ctx, &rgpu, cd_tex)
	testing.expect(t, rgpu_run_ok && rgpu_fbo == oregl.reduction_result_fbo(&rgpu))
	testing.expect(t, oregl.reduction_result_texture(ctx, &rgpu).id != 0)
	testing.expect(t, oregl.async_readback_begin(ctx, &rgpu_rb, rgpu_fbo))
	rgpu_sum: [4]f32
	testing.expect(t, oregl.async_readback_read(ctx, &rgpu_rb, slice.to_bytes(rgpu_sum[:])))
	testing.expect(t, math.abs(rgpu_sum[0] - 360.0) < 0.01)

	oregl.push_debug_group(ctx, "qol_features")
	testing.expect(t, oregl.shader_register_include(ctx, "qol_tint.glsl", "precision highp float;\nvec4 qol_tint() { return vec4(1.0, 0.0, 0.0, 1.0); }\n"))
	qol_frag := `#version 300 es
precision highp float;
layout(std140) uniform QolUBO {
	vec4 u_mul;
};
#include "qol_tint.glsl"
out vec4 o_color;
void main() {
	o_color = qol_tint() * u_mul;
}
`
	qol_cmd, qol_cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = qol_frag,
		count = 3,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			cull  = oregl.cull_state(false),
		},
	})
	qol_ubo_tb, qol_utb_ok := oregl.transient_buffer_create(ctx, 4096, .Uniform)
	qol_msaa, qol_mok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
		samples      = min(i32(4), max(i32(0), ctx.limits.max_samples)),
		depth        = true,
	})
	qol_res, qol_rok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
	})
	testing.expect(t, qol_cok && qol_utb_ok && qol_mok && qol_rok)
	defer oregl.command_destroy(ctx, qol_cmd)
	defer oregl.transient_destroy(ctx, &qol_ubo_tb)
	defer oregl.framebuffer_destroy(ctx, qol_res)
	defer oregl.framebuffer_destroy(ctx, qol_msaa)
	defer oregl.shader_unregister_include(ctx, "qol_tint.glsl")

	qol_mul := [4]f32{1.0, 1.0, 1.0, 1.0}
	qol_ubo, qol_uok := oregl.transient_alloc_ubo(ctx, &qol_ubo_tb, "QolUBO", &qol_mul)
	testing.expect(t, qol_uok)
	qol_ubos := [1]oregl.UBO_Binding{qol_ubo}
	qol_args := oregl.Draw_Args{ubos = qol_ubos[:]}

	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer      = qol_msaa,
		clear_color      = [4]f32{0, 0, 0, 1},
		clear_depth      = 1.0,
		resolve_fbo      = qol_res,
		invalidate_depth = true,
		debug_label      = "qol_msaa_pass",
	}))
	testing.expect(t, oregl.draw(ctx, qol_cmd, qol_args))
	oregl.pass_end(ctx)

	qol_px: [4]u8
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{x = 8, y = 8, width = 1, height = 1, framebuffer = qol_res, format = .RGBA8}, qol_px[:]))
	testing.expect(t, qol_px[0] > 240 && qol_px[1] < 15 && qol_px[2] < 15)

	testing.expect(t, oregl.shader_register_include(ctx, "qol_tint.glsl", "precision highp float;\nvec4 qol_tint() { return vec4(0.0, 1.0, 0.0, 1.0); }\n"))
	qol_reloaded, qol_failed := oregl.shader_reload_all_using_includes(ctx)
	testing.expect_value(t, qol_reloaded, 1)
	testing.expect_value(t, qol_failed, 0)

	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer = qol_msaa,
		clear_color = [4]f32{0, 0, 0, 1},
		resolve_fbo = qol_res,
	}))
	testing.expect(t, oregl.draw(ctx, qol_cmd, qol_args))
	oregl.pass_end(ctx)
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{x = 8, y = 8, width = 1, height = 1, framebuffer = qol_res, format = .RGBA8}, qol_px[:]))
	testing.expect(t, qol_px[0] < 15 && qol_px[1] > 240 && qol_px[2] < 15)

	testing.expect(t, !oregl.command_reload_shader(ctx, qol_cmd, frag = "#version 300 es\nthis is invalid glsl"))
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer = qol_msaa,
		clear_color = [4]f32{0, 0, 0, 1},
		resolve_fbo = qol_res,
	}))
	testing.expect(t, oregl.draw(ctx, qol_cmd, qol_args))
	oregl.pass_end(ctx)
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{x = 8, y = 8, width = 1, height = 1, framebuffer = qol_res, format = .RGBA8}, qol_px[:]))
	testing.expect(t, qol_px[0] < 15 && qol_px[1] > 240 && qol_px[2] < 15)

	qol_u32_fb, qol_u32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 8,
		height       = 8,
		color_format = .R32UI,
		depth        = true,
	})
	testing.expect(t, qol_u32_ok)
	defer oregl.framebuffer_destroy(ctx, qol_u32_fb)
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer     = qol_u32_fb,
		clear_color_u32 = [4]u32{77, 0, 0, 0},
		clear_depth     = 1.0,
		debug_label     = "qol_r32ui_pass",
	}))
	oregl.pass_end(ctx)
	qol_u32_px: [4]u32
	testing.expect(t, oregl.read_pixels(ctx, oregl.Read_Options{x = 4, y = 4, width = 1, height = 1, framebuffer = qol_u32_fb, format = .R32UI}, slice.to_bytes(qol_u32_px[:])))
	testing.expect_value(t, qol_u32_px[0], u32(77))

	tf_init := [4]f32{1, 2, 3, 4}
	qol_tf, qol_tf_ok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = "#version 300 es\nlayout(location = 0) in float a_in;\nout float v_out;\nvoid main() { v_out = a_in + 1.0; }\n",
		varyings       = []string{"v_out"},
		mode           = .Interleaved,
		element_count  = 4,
		element_stride = size_of(f32),
		attributes     = []oregl.Attribute_Desc{{location = 0, size = 1, stride = size_of(f32)}},
		initial_data   = slice.to_bytes(tf_init[:]),
	})
	testing.expect(t, qol_tf_ok)
	defer oregl.tf_ping_pong_destroy(ctx, &qol_tf)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &qol_tf))
	tf_out: [4]f32
	testing.expect(t, oregl.tf_ping_pong_readback(ctx, &qol_tf, slice.to_bytes(tf_out[:])))
	testing.expect(t, math.abs(tf_out[0] - 2.0) < 0.001 && math.abs(tf_out[3] - 5.0) < 0.001)

	testing.expect(t, oregl.tf_ping_pong_reload_shader(ctx, &qol_tf, "#version 300 es\nlayout(location = 0) in float a_in;\nout float v_out;\nvoid main() { v_out = a_in + 10.0; }\n"))
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &qol_tf))
	testing.expect(t, oregl.tf_ping_pong_readback(ctx, &qol_tf, slice.to_bytes(tf_out[:])))
	testing.expect(t, math.abs(tf_out[0] - 12.0) < 0.001 && math.abs(tf_out[3] - 15.0) < 0.001)

	testing.expect(t, !oregl.tf_ping_pong_reload_shader(ctx, &qol_tf, "#version 300 es\nthis is invalid tf glsl"))
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &qol_tf))
	testing.expect(t, oregl.tf_ping_pong_readback_slice(ctx, &qol_tf, tf_out[:]))
	testing.expect(t, math.abs(tf_out[0] - 22.0) < 0.001 && math.abs(tf_out[3] - 25.0) < 0.001)

	w2_mrt_fb, w2_mrt_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 8,
		height        = 8,
		color_formats = []oregl.Texture_Format{.RGBA8, .RGBA8},
		label         = "w2_mrt_fb",
	})
	testing.expect(t, w2_mrt_ok)
	defer oregl.framebuffer_destroy(ctx, w2_mrt_fb)
	w2_cc := [2]Maybe([4]f32){
		[4]f32{1, 0, 0, 1},
		[4]f32{0, 0, 1, 1},
	}
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer  = w2_mrt_fb,
		clear_colors = w2_cc[:],
		debug_label  = "w2_mrt_clear",
	}))
	oregl.pass_end(ctx)
	w2_px0: [4]u8
	w2_px1: [4]u8
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 2, y = 2, width = 1, height = 1, framebuffer = w2_mrt_fb, attachment = 0, format = .RGBA8}, w2_px0[:]))
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 2, y = 2, width = 1, height = 1, framebuffer = w2_mrt_fb, attachment = 1, format = .RGBA8}, w2_px1[:]))
	testing.expect(t, w2_px0[0] > 240 && w2_px0[2] < 15)
	testing.expect(t, w2_px1[0] < 15 && w2_px1[2] > 240)

	W2_Vert :: struct {
		pos: [2]f32,
		col: [4]f32,
	}
	w2_verts := [3]W2_Vert{
		{pos = {-1, -1}, col = {0, 1, 0, 1}},
		{pos = {3, -1}, col = {0, 1, 0, 1}},
		{pos = {-1, 3}, col = {0, 1, 0, 1}},
	}
	w2_vbo, w2_vbo_ok := oregl.buffer_create_slice(ctx, w2_verts[:], .Array, .Static_Draw, label = "w2_vbo")
	testing.expect(t, w2_vbo_ok)
	defer oregl.buffer_destroy(ctx, w2_vbo)
	w2_attrs, w2_aok := oregl.attributes_from_struct(W2_Vert, w2_vbo, allocator = ctx.allocator)
	testing.expect(t, w2_aok)
	defer delete(w2_attrs, ctx.allocator)
	w2_vao, w2_vao_ok := oregl.vao_create(ctx, oregl.VAO_Desc{attributes = w2_attrs, count = 3, label = "w2_vao"})
	testing.expect(t, w2_vao_ok)
	defer oregl.vao_destroy(ctx, w2_vao)
	w2_cmd, w2_cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert = `#version 300 es
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec4 a_col;
out vec4 v_col;
void main() {
	v_col = a_col;
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
`,
		frag = `#version 300 es
precision highp float;
in vec4 v_col;
uniform float u_scale;
out vec4 o_color;
void main() { o_color = v_col * u_scale; }
`,
		vao     = w2_vao,
		profile = true,
		label   = "w2_cmd",
	})
	testing.expect(t, w2_cmd_ok)
	defer oregl.command_destroy(ctx, w2_cmd)
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = w2_mrt_fb, clear_color = [4]f32{0, 0, 0, 1}}))
	testing.expect(t, oregl.draw_u(ctx, w2_cmd, {name = "u_scale", value = f32(1.0)}))
	oregl.pass_end(ctx)
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 2, y = 2, width = 1, height = 1, framebuffer = w2_mrt_fb, attachment = 0, format = .RGBA8}, w2_px0[:]))
	testing.expect(t, w2_px0[0] < 15 && w2_px0[1] > 240 && w2_px0[2] < 15)

	w2_cp, w2_cp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag    = "#version 300 es\nprecision highp float;\nuniform vec4 u_c;\nout vec4 o;\nvoid main() { o = u_c; }\n",
		profile = true,
		label   = "w2_cp",
	})
	testing.expect(t, w2_cp_ok)
	defer oregl.compute_pass_destroy(ctx, &w2_cp)
	w2_cu := [1]oregl.Uniform_Binding{{name = "u_c", value = [4]f32{0.2, 0.4, 0.6, 1.0}}}
	testing.expect(t, oregl.compute_pass_present(ctx, w2_cp, w2_cu[:]))
	testing.expect(t, oregl.compute_pass_reload_shader(ctx, w2_cp, "#version 300 es\nprecision highp float;\nuniform vec4 u_c;\nout vec4 o;\nvoid main() { o = u_c * 0.5; }\n"))
	testing.expect(t, oregl.compute_pass_present(ctx, w2_cp, w2_cu[:]))

	oregl.begin_frame(ctx, 1.0 / 60.0)
	r2d_mip_fb, r2d_mip_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
		color_filter = .Linear,
		color_wrap   = .Clamp_To_Edge,
		color_mipmap = true,
		label        = "r2d_retro_mip",
	})
	testing.expect(t, r2d_mip_ok)
	defer oregl.framebuffer_destroy(ctx, r2d_mip_fb)

	r2d_add_cp, r2d_add_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = "#version 300 es\nprecision highp float;\nout vec4 o;\nvoid main() { o = vec4(0.3, 0.2, 0.1, 0.0); }\n",
		blend = oregl.blend_additive_one(),
	})
	testing.expect(t, r2d_add_ok)
	defer oregl.compute_pass_destroy(ctx, &r2d_add_cp)

	oregl.clear_color_attachment_f32(ctx, r2d_mip_fb, 0, {0.1, 0.1, 0.1, 1.0})
	testing.expect(t, oregl.compute_pass_dispatch(ctx, r2d_add_cp, r2d_mip_fb))
	testing.expect(t, oregl.compute_pass_dispatch(ctx, r2d_add_cp, r2d_mip_fb))
	testing.expect(t, oregl.framebuffer_generate_mipmaps(ctx, r2d_mip_fb))
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(2))

	r2d_px: [4]u8
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 4, y = 4, width = 1, height = 1, framebuffer = r2d_mip_fb, format = .RGBA8}, r2d_px[:]))
	testing.expect(t, r2d_px[0] > 165 && r2d_px[0] < 192 && r2d_px[1] > 115 && r2d_px[1] < 140 && r2d_px[2] > 65 && r2d_px[2] < 90)

	oregl.begin_frame(ctx, 1.0 / 60.0)
	testing.expect_value(t, ctx.stats.last_frame_draw_calls, u64(2))
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(0))

	sqol_bad_inc := "vec4 sqol_ok() {\n    float x = 1.0;\n    return undeclared_sqol_symbol;\n}\n"
	testing.expect(t, oregl.shader_register_include(ctx, "sqol_bad.glsl", sqol_bad_inc))
	defer oregl.shader_unregister_include(ctx, "sqol_bad.glsl")
	sqol_bad_frag := "#version 300 es\nprecision highp float;\n#include \"sqol_bad.glsl\"\nout vec4 o;\nvoid main() { o = sqol_ok(); }\n"
	_, sqol_fail_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = sqol_bad_frag,
		count = 3,
		label = "sqol_err_cmd",
	})
	testing.expect(t, !sqol_fail_ok)
	testing.expect(t, strings.contains(ctx.last_error, "[sqol_err_cmd]"))
	testing.expect(t, strings.contains(ctx.last_error, "sqol_bad.glsl:3"))
	testing.expect(t, strings.contains(ctx.last_error, "undeclared_sqol_symbol"))

	sqol_gd_frag := "#version 300 es\nprecision highp float;\nout vec4 o;\nvoid main() {\n#ifdef SQOL_GREEN\n    o = vec4(0.0, 1.0, 0.0, 1.0);\n#else\n    o = vec4(1.0, 0.0, 0.0, 1.0);\n#endif\n}\n"
	sqol_gd_cp, sqol_gd_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = sqol_gd_frag,
		label = "sqol_gd_pass",
	})
	testing.expect(t, sqol_gd_ok)
	defer oregl.compute_pass_destroy(ctx, &sqol_gd_cp)

	testing.expect(t, oregl.compute_pass_dispatch(ctx, sqol_gd_cp, r2d_mip_fb))
	sqol_px: [4]u8
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 2, y = 2, width = 1, height = 1, framebuffer = r2d_mip_fb, format = .RGBA8}, sqol_px[:]))
	testing.expect(t, sqol_px[0] > 240 && sqol_px[1] < 15)

	testing.expect(t, oregl.shader_set_global_define(ctx, "SQOL_GREEN", "1"))
	sqol_reloaded, sqol_failed := oregl.shader_reload_all_programs(ctx)
	testing.expect(t, sqol_reloaded >= 1 && sqol_failed == 0)
	testing.expect(t, oregl.compute_pass_dispatch(ctx, sqol_gd_cp, r2d_mip_fb))
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{x = 2, y = 2, width = 1, height = 1, framebuffer = r2d_mip_fb, format = .RGBA8}, sqol_px[:]))
	testing.expect(t, sqol_px[1] > 240 && sqol_px[0] < 15)
	oregl.shader_clear_global_defines(ctx)
	_, _ = oregl.shader_reload_all_programs(ctx)

	Sqol_UBO_Match :: struct {
		a: [4]f32,
		b: [3]f32,
		c: f32,
		m: matrix[4, 4]f32,
	}
	Sqol_UBO_Shift :: struct {
		a: [4]f32,
		c: f32,
		_p0: f32,
		_p1: f32,
		_p2: f32,
		b: [3]f32,
		_p3: f32,
		m: matrix[4, 4]f32,
	}
	sqol_ubo_frag := "#version 300 es\nprecision highp float;\nlayout(std140) uniform SqolBlock {\n    vec4 a;\n    vec3 b;\n    float c;\n    mat4 m;\n};\nout vec4 o;\nvoid main() { o = (m * a) + vec4(b, c); }\n"
	sqol_ubo_cp, sqol_ubo_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = sqol_ubo_frag,
		label = "sqol_ubo_pass",
	})
	testing.expect(t, sqol_ubo_ok)
	defer oregl.compute_pass_destroy(ctx, &sqol_ubo_cp)

	ubo_ok_rep := oregl.compute_pass_verify_ubo_layout(ctx, sqol_ubo_cp, "SqolBlock", Sqol_UBO_Match)
	defer oregl.ubo_layout_report_destroy(&ubo_ok_rep)
	testing.expect(t, ubo_ok_rep.ok)
	testing.expect_value(t, ubo_ok_rep.gpu_members_found, 4)
	testing.expect_value(t, ubo_ok_rep.gpu_block_size, 96)

	ubo_shift_rep := oregl.compute_pass_verify_ubo_layout(ctx, sqol_ubo_cp, "SqolBlock", Sqol_UBO_Shift)
	defer oregl.ubo_layout_report_destroy(&ubo_shift_rep)
	testing.expect(t, !ubo_shift_rep.ok)
	has_sqol_shift := false
	for iss in ubo_shift_rep.issues {
		if iss.kind == .GPU_Member_Offset_Mismatch {
			has_sqol_shift = true
		}
	}
	testing.expect(t, has_sqol_shift)

	oregl.pop_debug_group(ctx)
	oregl.pop_debug_group(ctx)
	testing.expect_value(t, oregl.check_gl_errors(ctx, "gpgpu_scatter_scan_qol"), oregl.GL_NO_ERROR)
	testing.expect_value(t, oregl.get_error(ctx), oregl.GL_NO_ERROR)
}
