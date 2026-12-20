#+build js
package main

import "base:runtime"
import "core:fmt"
import oregl "../../oregl"
import r2d "../render2d"

g_ctx: ^oregl.Context
g_eng: ^r2d.Engine
g_ready: bool
g_self_test_passed: bool

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend          = .WebGL2,
		canvas_id        = "glCanvas",
		antialias        = false,
		depth            = false,
		alpha            = false,
		preserve_drawing = false,
	})
	if !ok {
		fmt.eprintln("oregl render2d wasm init failed")
		return
	}
	g_ctx = ctx

	cw, ch := ctx.backend.drawing_buffer_size(&ctx.backend)
	eng, eok := r2d.engine_init(ctx, cw, ch, 0)
	if !eok {
		fmt.eprintln("render2d engine_init failed:", ctx.last_error)
		return
	}
	g_eng = eng
	g_ready = true

	passed, gl_err := r2d.engine_run_smoke_verification(g_eng)
	g_self_test_passed = passed
	fmt.printf(
		"OREGL_RENDER2D_WASM_READY float_fbo=%v half_float_fbo=%v self_test=%v res=%dx%d gl_err=%d\n",
		ctx.limits.color_buffer_float,
		ctx.limits.color_buffer_half_float,
		passed,
		g_eng.screen_w,
		g_eng.screen_h,
		gl_err,
	)
}

@(export)
frame_step :: proc "contextless" (dt: f64) -> bool {
	context = runtime.default_context()
	if !g_ready {
		return false
	}
	free_all(context.temp_allocator)
	return r2d.engine_step_and_render(g_eng, f32(dt))
}

@(export)
resize_canvas :: proc "contextless" (w, h: i32) {
	context = runtime.default_context()
	if g_ready && w > 0 && h > 0 {
		r2d.engine_resize(g_eng, w, h)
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
			r2d.engine_on_context_restored(g_eng)
		}
	}
}

@(export)
get_self_test_passed :: proc "contextless" () -> i32 {
	return g_self_test_passed ? 1 : 0
}

@(export)
run_smoke_verification :: proc "contextless" () -> i32 {
	context = runtime.default_context()
	if !g_ready {
		return 0
	}
	passed, _ := r2d.engine_run_smoke_verification(g_eng)
	return passed ? 1 : 0
}

@(export)
set_key :: proc "contextless" (code_id: i32, down: i32) {
	context = runtime.default_context()
	if !g_ready {
		return
	}
	inp := &g_eng.state.input
	v := down != 0
	switch code_id {
	case 0: inp.key_a = v
	case 1: inp.key_left = v
	case 2: inp.key_d = v
	case 3: inp.key_right = v
	case 4: inp.key_w = v
	case 5: inp.key_up = v
	case 6: inp.key_s = v
	case 7: inp.key_down = v
	case 8: inp.key_space = v
	case 9: inp.key_shift = v
	}
	r2d.sync_input_axes(inp)
}

@(export)
clear_inputs :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready {
		r2d.clear_held_inputs(&g_eng.state)
	}
}

@(export)
on_pointer_down :: proc "contextless" (raw_u, raw_v: f32) {
	context = runtime.default_context()
	if !g_ready {
		return
	}
	vp_uv := r2d.viewport_uv_from_screen({raw_u, raw_v}, {f32(g_eng.screen_w), f32(g_eng.screen_h)})
	r2d.handle_pointer_down(&g_eng.state, vp_uv)
}

@(export)
on_pointer_move :: proc "contextless" (raw_u, raw_v: f32) {
	context = runtime.default_context()
	if !g_ready {
		return
	}
	vp_uv := r2d.viewport_uv_from_screen({raw_u, raw_v}, {f32(g_eng.screen_w), f32(g_eng.screen_h)})
	r2d.handle_pointer_move(&g_eng.state, vp_uv)
}

@(export)
on_pointer_up :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready {
		r2d.handle_pointer_up(&g_eng.state)
	}
}

@(export)
set_room :: proc "contextless" (room_id: i32) {
	context = runtime.default_context()
	if g_ready {
		r2d.switch_room(&g_eng.state, g_eng, int(room_id))
	}
}

@(export)
get_room :: proc "contextless" () -> i32 {
	if !g_ready { return 0 }
	return i32(g_eng.state.config.room_id)
}

@(export)
set_lighting_mode :: proc "contextless" (mode: i32) {
	if !g_ready { return }
	m := clamp(int(mode), 0, int(r2d.Lighting_Mode.Generic_Raymarch))
	g_eng.state.config.lighting_mode = r2d.Lighting_Mode(m)
}

@(export)
get_lighting_mode :: proc "contextless" () -> i32 {
	if !g_ready { return 0 }
	return i32(g_eng.state.config.lighting_mode)
}

@(export)
set_inspect_pass :: proc "contextless" (pass_id: i32) {
	if !g_ready { return }
	p := clamp(int(pass_id), 0, int(r2d.Inspect_Pass.Final_CRT))
	g_eng.state.config.inspect_pass = r2d.Inspect_Pass(p)
}

@(export)
get_inspect_pass :: proc "contextless" () -> i32 {
	if !g_ready { return 12 }
	return i32(g_eng.state.config.inspect_pass)
}

@(export)
trigger_burst :: proc "contextless" () {
	if g_ready {
		g_eng.state.input.burst_timer = r2d.BUTTON_BURST_SEC
	}
}

@(export)
reset_scene :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready {
		r2d.reset_app_state(&g_eng.state, g_eng)
	}
}

@(export)
darkwood_interact :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready && g_eng.state.world.is_top_down {
		r2d.darkwood_interact(&g_eng.state)
	}
}

@(export)
darkwood_toggle_light :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready && g_eng.state.world.is_top_down {
		r2d.darkwood_toggle_light(&g_eng.state)
	}
}

@(export)
darkwood_set_light_mode :: proc "contextless" (m: i32) {
	if g_ready {
		g_eng.state.darkwood.light_mode = r2d.Darkwood_Light_Mode(clamp(int(m), 0, 2))
	}
}

@(export)
darkwood_toggle_door :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready && g_eng.state.world.is_top_down {
		g_eng.state.darkwood.door_open = !g_eng.state.darkwood.door_open
		r2d.darkwood_sync_door_tiles(&g_eng.state.world, g_eng.state.darkwood.door_open)
	}
}

@(export)
darkwood_toggle_gen :: proc "contextless" () {
	if g_ready && g_eng.state.world.is_top_down {
		g_eng.state.darkwood.generator_on = !g_eng.state.darkwood.generator_on
	}
}

@(export)
darkwood_throw_flare_aim :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready && g_eng.state.world.is_top_down {
		target := g_eng.state.player.pos + g_eng.state.darkwood.aim_dir * 0.24
		r2d.darkwood_throw_flare(&g_eng.state, target)
	}
}

@(export)
set_flag :: proc "contextless" (flag_id: i32, enabled: i32) {
	if !g_ready { return }
	b := enabled != 0
	cfg := &g_eng.state.config
	switch flag_id {
	case 0:  cfg.enable_fluid = b
	case 1:  cfg.enable_shadows = b
	case 2:  cfg.enable_water = b
	case 3:  cfg.enable_bloom = b
	case 4:  cfg.enable_normals = b
	case 5:  cfg.enable_dither = b
	case 6:  cfg.enable_crt = b
	case 7:  cfg.enable_vision_cone = b
	case 8:  cfg.enable_film_grain = b
	case 9:  cfg.stress_mode = b
	case 10: cfg.stress_shadowed = b
	case 11: cfg.rc_bilinear_fix = b
	}
}

@(export)
get_flag :: proc "contextless" (flag_id: i32) -> i32 {
	if !g_ready { return 0 }
	cfg := g_eng.state.config
	b := false
	switch flag_id {
	case 0:  b = cfg.enable_fluid
	case 1:  b = cfg.enable_shadows
	case 2:  b = cfg.enable_water
	case 3:  b = cfg.enable_bloom
	case 4:  b = cfg.enable_normals
	case 5:  b = cfg.enable_dither
	case 6:  b = cfg.enable_crt
	case 7:  b = cfg.enable_vision_cone
	case 8:  b = cfg.enable_film_grain
	case 9:  b = cfg.stress_mode
	case 10: b = cfg.stress_shadowed
	case 11: b = cfg.rc_bilinear_fix
	}
	return b ? 1 : 0
}

@(export)
set_param :: proc "contextless" (param_id: i32, val: f32) {
	if !g_ready { return }
	cfg := &g_eng.state.config
	switch param_id {
	case 0:  cfg.bloom_intensity = clamp(val, 0.0, 2.0)
	case 1:  cfg.ambient_darkness = clamp(val, 0.02, 0.60)
	case 2:  cfg.crt_strength = clamp(val, 0.0, 1.0)
	case 3:  cfg.smoke_dissipation = clamp(val, 0.930, 0.996)
	case 4:  cfg.sdf_softness = clamp(val, 2.0, 32.0)
	case 5:  cfg.sdf_ao_strength = clamp(val, 0.0, 1.0)
	case 6:  cfg.rc_emissive_boost = clamp(val, 1.0, 24.0)
	case 7:  cfg.rc_bounce = clamp(val, 0.0, 0.85)
	case 8:  cfg.generic_softness = clamp(val, 0.0, 0.35)
	case 9:  cfg.generic_absorption = clamp(val, 0.08, 0.65)
	case 10: cfg.generic_step_px = clamp(val, 1.0, 4.0)
	case 11: cfg.vision_cone_deg = clamp(val, 35.0, 160.0)
	case 12: cfg.fog_dim = clamp(val, 0.04, 0.70)
	case 13: cfg.film_grain_strength = clamp(val, 0.0, 0.12)
	}
}

@(export)
get_stat :: proc "contextless" (stat_id: i32) -> i32 {
	context = runtime.default_context()
	if !g_ready { return 0 }
	st := &g_eng.state
	switch stat_id {
	case 0:  return i32(st.last_sprites)
	case 1:  return i32(st.last_lights)
	case 2:  return i32(st.last_impulses)
	case 3:  return i32(st.last_pools)
	case 4:  return i32(st.last_pass_count)
	case 5:  return i32(g_ctx.stats.frame_draw_calls)
	case 6:  return i32(oregl.get_error(g_ctx))
	case 7:  return st.world.is_top_down ? 1 : 0
	case 8:  return st.darkwood.door_open ? 1 : 0
	case 9:  return st.darkwood.generator_on ? 1 : 0
	case 10: return i32(st.darkwood.light_mode)
	}
	return 0
}
