#+build js
package main

import "base:runtime"
import "core:fmt"
import "../../oregl"
import sc "../showcase"

g_ctx: ^oregl.Context
g_sc: ^sc.Showcase
g_ready: bool
g_self_test_passed: bool
g_smoke_gl_err: u32

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend          = .WebGL2,
		canvas_id        = "glCanvas",
		antialias        = true,
		depth            = true,
		stencil          = true,
		alpha            = false,
		preserve_drawing = false,
		validation       = .Strict,
	})
	if !ok {
		fmt.eprintln("oregl showcase wasm init failed")
		return
	}
	g_ctx = ctx

	cw, ch := ctx.backend.drawing_buffer_size(&ctx.backend)
	inst, sok := sc.showcase_init(ctx, cw, ch)
	if !sok {
		fmt.eprintln("showcase_init failed:", ctx.last_error)
		return
	}
	g_sc = inst
	g_ready = true

	passed, err := sc.showcase_run_smoke_verify(g_sc)
	g_self_test_passed = passed
	g_smoke_gl_err = err
	fmt.printf(
		"OREGL_SHOWCASE_WASM_READY scenes=%d self_test=%v gl_err=%d float_fbo=%v half_fbo=%v float_blend=%v aniso=%.1f\n",
		sc.SCENE_COUNT,
		passed,
		err,
		ctx.limits.color_buffer_float,
		ctx.limits.color_buffer_half_float,
		ctx.limits.float_blend,
		ctx.limits.max_anisotropy,
	)
}

@(export)
frame_step :: proc "contextless" (dt: f64) -> bool {
	context = runtime.default_context()
	if !g_ready {
		return false
	}
	free_all(context.temp_allocator)
	sc.showcase_step_and_render(g_sc, f32(dt))
	return true
}

@(export)
resize_canvas :: proc "contextless" (w, h: i32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_resize(g_sc, w, h)
	}
}

@(export)
set_scene :: proc "contextless" (id: i32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_set_scene(g_sc, id)
	}
}

@(export)
orbit_camera :: proc "contextless" (dx, dy: f32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_orbit(g_sc, dx, dy)
	}
}

@(export)
zoom_camera :: proc "contextless" (delta: f32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_zoom(g_sc, delta)
	}
}

@(export)
set_pointer :: proc "contextless" (u, v: f32, down: i32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_set_pointer(g_sc, u, v, down != 0)
	}
}

@(export)
trigger_action :: proc "contextless" (action_id: i32) {
	context = runtime.default_context()
	if g_ready {
		sc.showcase_trigger_action(g_sc, action_id)
	}
}

@(export)
on_context_lost :: proc "contextless" () {
	context = runtime.default_context()
	if g_ctx != nil {
		oregl.notify_context_lost(g_ctx)
	}
}

@(export)
on_context_restored :: proc "contextless" () {
	context = runtime.default_context()
	if g_ctx != nil {
		oregl.notify_context_restored(g_ctx)
		if g_ready {
			sc.showcase_on_context_restored(g_sc)
		}
	}
}

@(export)
set_param_f32 :: proc "contextless" (id: i32, v: f32) {
	if !g_ready {
		return
	}
	p := &g_sc.params
	switch id {
	case 1:   p.time_scale = v
	case 101: p.s0_speed = v
	case 102: p.s0_wave = v
	case 201: p.s1_exposure = v
	case 202: p.s1_specular = v
	case 203: p.s1_emissive = v
	case 301: p.s2_sun_angle = v
	case 302: p.s2_sun_elev = v
	case 303: p.s2_bias = v
	case 304: p.s2_anisotropy = v
	case 305: p.s2_min_lod = v
	case 401: p.s3_metallic = v
	case 402: p.s3_portal_size = v
	case 501: p.s4_line_width = v
	case 502: p.s4_morph_speed = v
	case 601: p.s5_feed = v
	case 602: p.s5_kill = v
	case 603: p.s5_brush_radius = v
	case 701: p.s6_swirl = v
	case 702: p.s6_decay = v
	case 703: p.s6_emission = v
	case 704: p.s6_slice_z = v
	case 801: p.s7_curl = v
	case 802: p.s7_attractor = v
	case 803: p.s7_damping = v
	case 804: p.s7_point_size = v
	case 901: p.s8_speed = v
	case 902: p.s8_sensor_angle = v
	case 903: p.s8_decay = v
	case 904: p.s8_deposit = v
	case 1001: p.s9_threshold = v
	case 1002: p.s9_anim_speed = v
	case 1101: p.s10_split = v
	case 1102: p.s10_zoom = v
	case 1103: p.s10_spin_speed = v
	}
}

@(export)
set_param_i32 :: proc "contextless" (id: i32, v: i32) {
	if !g_ready {
		return
	}
	p := &g_sc.params
	switch id {
	case 0:   p.paused = v != 0
	case 100: p.s0_instances = v
	case 103: p.s0_shading = v
	case 104: p.s0_transparent = v != 0
	case 105: p.s0_sort_alpha = v != 0
	case 106: p.s0_cull_mode = v
	case 200: p.s1_view_mode = v
	case 204: p.s1_light_count = v
	case 300: p.s2_pcf_mode = v
	case 306: p.s2_show_pip = v != 0
	case 307: p.s2_tex_layer = v
	case 400: p.s3_show_portal = v != 0
	case 403: p.s3_live_cubemap = v != 0
	case 404: p.s3_show_occluder = v != 0
	case 500: p.s4_mode = v
	case 503: p.s4_twist_p = v
	case 504: p.s4_twist_q = v
	case 505: p.s4_palette = v
	case 600: p.s5_preset = v
	case 604: p.s5_substeps = v
	case 605: p.s5_colormap = v
	case 606: p.s5_smooth_display = v != 0
	case 700: p.s6_steps = v
	case 705: p.s6_palette = v
	case 706: p.s6_slice_view = v != 0
	case 800: p.s7_count = v
	case 805: p.s7_color_mode = v
	case 900: p.s8_mode = v
	case 905: p.s8_show_hist = v != 0
	case 1000: p.s9_pattern = v
	case 1003: p.s9_zoom_compacted = v != 0
	case 1100: p.s10_show_insets = v != 0
	case 1104: p.s10_pbo_animate = v != 0
	}
}

@(export)
get_self_test_passed :: proc "contextless" () -> i32 {
	return g_self_test_passed ? 1 : 0
}

@(export)
get_gl_error :: proc "contextless" () -> u32 {
	if !g_ready {
		return g_smoke_gl_err
	}
	return g_sc.stats.last_gl_err
}

@(export)
get_draw_calls :: proc "contextless" () -> i32 {
	return g_ready ? i32(g_sc.stats.draw_calls) : 0
}

@(export)
get_state_changes :: proc "contextless" () -> i32 {
	return g_ready ? i32(g_sc.stats.state_changes) : 0
}

@(export)
get_readback_a :: proc "contextless" () -> f32 {
	return g_ready ? g_sc.stats.readback_a : 0
}

@(export)
get_readback_b :: proc "contextless" () -> f32 {
	return g_ready ? g_sc.stats.readback_b : 0
}

@(export)
get_limit_i32 :: proc "contextless" (which: i32) -> i32 {
	if g_ctx == nil {
		return 0
	}
	l := g_ctx.limits
	switch which {
	case 0:  return l.color_buffer_float ? 1 : 0
	case 1:  return l.color_buffer_half_float ? 1 : 0
	case 2:  return l.float_blend ? 1 : 0
	case 3:  return l.texture_float_linear ? 1 : 0
	case 4:  return l.timer_query ? 1 : 0
	case 5:  return i32(l.max_anisotropy)
	case 6:  return l.compressed_texture_s3tc ? 1 : 0
	case 7:  return l.compressed_texture_etc ? 1 : 0
	case 8:  return l.compressed_texture_astc ? 1 : 0
	case 9:  return l.max_texture_size
	case 10: return l.max_color_attachments
	case 11: return l.max_ubo_bindings
	case 12: return i32(g_ctx.stats.warning_count)
	case 13: return i32(g_ctx.stats.error_count)
	}
	return 0
}
