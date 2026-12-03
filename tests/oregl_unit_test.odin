package oregl_tests

import "core:slice"
import "core:strings"
import "core:testing"
import "../oregl"

MOCK_VERT :: `#version 300 es
in vec2 a_pos;
void main() {
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
`

MOCK_FRAG :: `#version 300 es
precision highp float;
uniform vec4 u_color;
out vec4 o_color;
void main() {
	o_color = u_color;
}
`

@(test)
test_handles_lifetimes_and_cleanup :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 640, height = 480})
	testing.expect(t, ok, "mock init failed")

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil, "mock state nil")

	verts := [6]f32{-1, -1, 1, -1, 0, 1}
	buf, bok := oregl.buffer_create_slice(ctx, verts[:])
	testing.expect(t, bok, "buffer_create failed")
	testing.expect_value(t, ctx.stats.buffer_count, 1)
	testing.expect_value(t, ms.live_buffers, 1)

	oregl.buffer_destroy(ctx, buf)
	testing.expect_value(t, ctx.stats.buffer_count, 0)
	testing.expect_value(t, ms.live_buffers, 0)

	oregl.buffer_destroy(ctx, buf)
	testing.expect_value(t, ctx.stats.buffer_count, 0)
	testing.expect(t, !oregl.buffer_subdata(ctx, buf, slice.to_bytes(verts[:])), "stale handle subdata should fail")

	buf2, bok2 := oregl.buffer_create_slice(ctx, verts[:])
	testing.expect(t, bok2, "re-alloc buffer failed")
	testing.expect(t, buf2.id == buf.id && buf2.gen != buf.gen, "generational slot reuse should bump gen")

	indices := [3]u16{0, 1, 2}
	el, eok := oregl.elements_create_u16(ctx, indices[:])
	testing.expect(t, eok, "elements_create failed")

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 32, height = 32, format = .RGBA8})
	testing.expect(t, tok, "texture_create failed")

	samp, sok := oregl.sampler_create(ctx, oregl.Sampler_Desc{min_filter = .Linear, mag_filter = .Linear})
	testing.expect(t, sok, "sampler_create failed")

	fb, fok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = 32,
		height = 32,
		colors = {{texture = tex}},
		depth  = true,
	})
	testing.expect(t, fok, "framebuffer_create failed")

	oregl.framebuffer_destroy(ctx, fb)
	testing.expect_value(t, ctx.stats.texture_count, 1)

	oregl.texture_destroy(ctx, tex)
	testing.expect_value(t, ctx.stats.texture_count, 0)
	testing.expect_value(t, ms.live_textures, 0)

	_ = el
	_ = samp
	oregl.destroy(ctx)
}

@(test)
test_shader_dedup_adaptation_and_errors :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	adapted_gl := oregl.prepare_shader_source(MOCK_FRAG, .OpenGL, context.allocator)
	defer delete(adapted_gl)
	testing.expect(t, strings.has_prefix(adapted_gl, "#version 330 core\n"), "desktop GL should rewrite header to 330 core")
	testing.expect(t, !strings.contains(adapted_gl, "precision highp float;"), "desktop GL should strip precision qualifier lines")

	adapted_wgl := oregl.prepare_shader_source(MOCK_FRAG, .WebGL2, context.allocator)
	defer delete(adapted_wgl)
	testing.expect(t, strings.has_prefix(adapted_wgl, "#version 300 es"), "WebGL2 should keep 300 es header")

	cmd1, ok1 := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	cmd2, ok2 := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, ok1 && ok2)
	testing.expect_value(t, ctx.stats.program_count, 1)
	testing.expect_value(t, ms.live_programs, 1)

	oregl.command_destroy(ctx, cmd1)
	testing.expect_value(t, ctx.stats.program_count, 1)
	oregl.command_destroy(ctx, cmd2)
	testing.expect_value(t, ctx.stats.program_count, 0)
	testing.expect_value(t, ms.live_programs, 0)

	ms.fail_next_compile = true
	_, fail_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, !fail_ok, "expected shader compile failure")
	testing.expect(t, len(ctx.last_error) > 0, "expected error message")
	testing.expect_value(t, ms.live_shaders, 0)
	testing.expect_value(t, ms.live_programs, 0)

	ms.fail_next_link = true
	_, link_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, !link_ok, "expected program link failure")
	testing.expect_value(t, ms.live_shaders, 0)
	testing.expect_value(t, ms.live_programs, 0)
}

@(test)
test_state_diffing_and_scoping :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 800, height = 600})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			blend = oregl.Blend_State{enable = true, src_rgb = .Src_Alpha, dst_rgb = .One_Minus_Src_Alpha, src_alpha = .One, dst_alpha = .Zero, eq_rgb = .Add, eq_alpha = .Add},
		},
	})
	testing.expect(t, cok)

	testing.expect(t, oregl.draw(ctx, cmd))
	en_after_first := ms.enable_calls
	prog_after_first := ms.use_program_calls

	testing.expect(t, oregl.draw(ctx, cmd))
	testing.expect_value(t, ms.enable_calls, en_after_first)
	testing.expect_value(t, ms.use_program_calls, prog_after_first)
	testing.expect_value(t, ms.draw_arrays_calls, 2)

	scope_cmd, sok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			cull = oregl.Cull_State{enable = true, face = .Back},
		},
	})
	testing.expect(t, sok)

	child_cmd, chok := oregl.command_create(ctx, oregl.Command_Desc{})
	testing.expect(t, chok)

	testing.expect(t, !ctx.next_state.cull.enable)
	if oregl.scope_begin(ctx, scope_cmd) {
		defer oregl.scope_end(ctx)
		testing.expect(t, ctx.next_state.cull.enable)
		testing.expect(t, oregl.draw(ctx, child_cmd))
		testing.expect(t, ms.enabled_caps[oregl.GL_CULL_FACE])
	}
	testing.expect(t, !ctx.next_state.cull.enable)

	oregl.poll(ctx)
	testing.expect(t, !ms.enabled_caps[oregl.GL_CULL_FACE])
}

@(test)
test_batch_instancing_and_texture_unit_cache :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 512, height = 512})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 16, height = 16, format = .RGBA8})
	testing.expect(t, tok)

	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert      = MOCK_VERT,
		frag      = MOCK_FRAG,
		count     = 6,
		instances = 10,
	})
	testing.expect(t, cok)

	u1 := [1]oregl.Uniform_Binding{{name = "u_tex", value = tex}}
	u2 := [1]oregl.Uniform_Binding{{name = "u_tex", value = tex}}
	batch := [2]oregl.Draw_Args{
		{uniforms = u1[:]},
		{uniforms = u2[:]},
	}

	binds_before := ms.bind_texture_calls
	testing.expect(t, oregl.draw_batch(ctx, cmd, batch[:]))
	testing.expect_value(t, ms.draw_instanced_calls, 2)
	testing.expect_value(t, ms.last_draw_instances, 10)
	testing.expect_value(t, ms.bind_texture_calls - binds_before, 1)
}

@(test)
test_gpgpu_mock_invariants_and_stress :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 256, height = 256})
	testing.expect(t, ok)

	ms := oregl.mock_state(ctx)

	pp, pok := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width       = 16,
		height      = 16,
		color_count = 2,
		format      = .RGBA32F,
	})
	testing.expect(t, pok)
	testing.expect_value(t, pp.color_count, 2)

	pass, cok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = MOCK_FRAG})
	testing.expect(t, cok)

	fb_before := oregl.ping_pong_read_fbo(&pp)
	names := [2]string{"u_a", "u_b"}
	testing.expect(t, oregl.compute_pass_step_mrt(ctx, pass, &pp, names[:]))
	testing.expect(t, oregl.ping_pong_read_fbo(&pp) != fb_before, "ping_pong should swap after step")
	testing.expect(t, oregl.ping_pong_resize(ctx, &pp, 32, 32))
	testing.expect_value(t, pp.width, 32)

	red, rok := oregl.reduction_create(ctx, 13, 7, .Sum, .RGBA32F)
	testing.expect(t, rok)
	testing.expect_value(t, len(red.levels), 4)
	_, rrun_ok := oregl.reduction_run(ctx, &red, oregl.ping_pong_read_texture(ctx, &pp, 0))
	testing.expect(t, rrun_ok)
	oregl.reduction_destroy(ctx, &red)

	varyings := [1]string{"v_out"}
	attrs := [1]oregl.Attribute_Desc{{name = "a_in", size = 4, type = .F32, stride = 16, offset = 0}}
	tf, tfok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = MOCK_VERT,
		varyings       = varyings[:],
		attributes     = attrs[:],
		element_count  = 32,
		element_stride = 16,
	})
	testing.expect(t, tfok)

	b0 := oregl.tf_ping_pong_read_buffer(&tf)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))
	testing.expect(t, oregl.tf_ping_pong_read_buffer(&tf) != b0, "TF ping pong should swap")
	testing.expect_value(t, ms.tf_begin_calls, 1)
	testing.expect_value(t, ms.tf_end_calls, 1)
	oregl.tf_ping_pong_destroy(ctx, &tf)

	oregl.compute_pass_destroy(ctx, &pass)
	oregl.ping_pong_destroy(ctx, &pp)

	for _ in 0 ..< 100 {
		tmp_tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 8, height = 8, format = .RGBA8})
		testing.expect(t, tok)
		tmp_fb, fok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 8, height = 8, color_format = .RGBA8})
		testing.expect(t, fok)
		tmp_cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
		testing.expect(t, cmd_ok)
		oregl.draw(ctx, tmp_cmd)
		oregl.command_destroy(ctx, tmp_cmd)
		oregl.framebuffer_destroy(ctx, tmp_fb)
		oregl.texture_destroy(ctx, tmp_tex)
	}

	testing.expect_value(t, ms.live_buffers, 0)
	testing.expect_value(t, ms.live_textures, 0)
	testing.expect_value(t, ms.live_framebuffers, 0)
	testing.expect_value(t, ms.live_programs, 0)
	testing.expect_value(t, ms.live_vaos, 1)

	oregl.destroy(ctx)
}
