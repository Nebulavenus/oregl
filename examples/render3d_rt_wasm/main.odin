#+build js
package main

import "base:runtime"
import "core:fmt"
import "../../oregl"
import r3d "../render3d_rt"

g_ctx: ^oregl.Context
g_eng: ^r3d.Engine
g_ready: bool
g_self_test_passed: bool

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend          = .WebGL2,
		canvas_id        = "glCanvas",
		antialias        = false,
		depth            = true,
		alpha            = false,
		preserve_drawing = false,
		profile          = true,
	})
	if !ok {
		fmt.eprintln("oregl render3d_rt wasm init failed")
		return
	}
	g_ctx = ctx

	cw, ch := ctx.backend.drawing_buffer_size(&ctx.backend)
	eng, eok := r3d.engine_init(ctx, cw, ch)
	if !eok {
		fmt.eprintln("render3d_rt engine_init failed:", ctx.last_error)
		return
	}
	g_eng = eng
	g_ready = true

	passed, gl_err := r3d.engine_run_smoke_verification(g_eng, false)
	g_self_test_passed = passed
	fmt.printf(
		"OREGL_RENDER3D_RT_WASM_READY float_fbo=%v timer_query=%v self_test=%v res=%dx%d gl_err=%d\n",
		ctx.limits.color_buffer_float,
		ctx.limits.timer_query,
		passed,
		g_eng.internal_w,
		g_eng.internal_h,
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
	r3d.engine_step_and_render(g_eng, f32(dt))
	return true
}

@(export)
resize_canvas :: proc "contextless" (w, h: i32) {
	context = runtime.default_context()
	if g_ready {
		r3d.engine_resize(g_eng, w, h)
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
			r3d.engine_on_context_restored(g_eng)
		}
	}
}

@(export)
orbit_camera :: proc "contextless" (dx, dy: f32) {
	if !g_ready {
		return
	}
	g_eng.cam.yaw -= dx * 0.006
	g_eng.cam.pitch = clamp(g_eng.cam.pitch + dy * 0.006, f32(-0.18), f32(1.25))
}

@(export)
zoom_camera :: proc "contextless" (delta: f32) {
	if !g_ready {
		return
	}
	g_eng.cam.dist = clamp(g_eng.cam.dist + delta * 0.008, f32(3.2), f32(16.0))
}

@(export)
move_camera :: proc "contextless" (fwd_amt, right_amt: f32) {
	context = runtime.default_context()
	if !g_ready {
		return
	}
	flat_fwd := r3d.v3_norm({g_eng.cam.fwd[0], 0, g_eng.cam.fwd[2]})
	g_eng.cam.target = r3d.v3_add(g_eng.cam.target, r3d.v3_scale(flat_fwd, fwd_amt))
	g_eng.cam.target = r3d.v3_add(g_eng.cam.target, r3d.v3_scale(g_eng.cam.right, right_amt))
	g_eng.cam.target[0] = clamp(g_eng.cam.target[0], f32(-6.5), f32(6.5))
	g_eng.cam.target[2] = clamp(g_eng.cam.target[2], f32(-6.5), f32(6.5))
}

@(export)
launch_projectile :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready {
		r3d.launch_projectile(&g_eng.pw, &g_eng.cam, g_eng.settings.spawn_type)
	}
}

@(export)
drop_eight :: proc "contextless" () {
	context = runtime.default_context()
	if g_ready {
		r3d.drop_eight(&g_eng.pw, g_eng.settings.spawn_type)
	}
}

@(export)
clear_bodies :: proc "contextless" () {
	if g_ready {
		g_eng.pw.num_bodies = 0
	}
}

@(export)
set_preset :: proc "contextless" (id: i32) {
	context = runtime.default_context()
	if g_ready && id >= 0 && id <= 3 {
		r3d.load_preset(&g_eng.pw, r3d.Preset_Kind(id))
	}
}

@(export)
set_spawn_type :: proc "contextless" (id: i32) {
	if g_ready && id >= 0 && id <= 5 {
		g_eng.settings.spawn_type = r3d.Body_Kind(id)
	}
}

@(export)
set_time_of_day :: proc "contextless" (v: f32) {
	if g_ready {
		g_eng.settings.time_of_day = clamp(v, f32(0.06), f32(0.94))
	}
}

@(export)
set_fog_density :: proc "contextless" (v: f32) {
	if g_ready {
		g_eng.settings.fog_density = clamp(v, f32(0.0), f32(1.0))
	}
}

@(export)
set_wind :: proc "contextless" (v: f32) {
	if g_ready {
		g_eng.settings.wind = clamp(v, f32(0.0), f32(1.8))
	}
}

@(export)
set_render_scale :: proc "contextless" (w: i32) {
	context = runtime.default_context()
	if g_ready {
		r3d.engine_set_render_scale(g_eng, w)
	}
}

@(export)
set_view_mode :: proc "contextless" (m: i32) {
	if g_ready && m >= 0 && m <= 5 {
		g_eng.settings.view_mode = r3d.View_Mode(m)
	}
}

@(export)
set_gi_mode :: proc "contextless" (m: i32) {
	if g_ready && m >= 0 && m <= 2 {
		g_eng.settings.gi_mode = r3d.GI_Mode(m)
	}
}

@(export)
set_denoise :: proc "contextless" (v: f32) {
	if g_ready {
		g_eng.settings.denoise = clamp(v, f32(0.0), f32(0.95))
	}
}

@(export)
set_restir :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.restir_enable = v != 0
	}
}

@(export)
set_taa_jitter :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.taa_jitter = v != 0
	}
}

@(export)
set_vfx :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.vfx_enable = v != 0
	}
}

@(export)
set_guard :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.guard_enable = v != 0
	}
}

@(export)
set_dither :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.dither = v != 0
	}
}

@(export)
set_slow_mo :: proc "contextless" (v: i32) {
	if g_ready {
		g_eng.settings.slow_mo = v != 0
	}
}

@(export)
get_self_test_passed :: proc "contextless" () -> i32 {
	return g_self_test_passed ? 1 : 0
}

@(export)
get_internal_w :: proc "contextless" () -> i32 {
	return g_eng.internal_w
}

@(export)
get_internal_h :: proc "contextless" () -> i32 {
	return g_eng.internal_h
}

@(export)
get_body_count :: proc "contextless" () -> i32 {
	return i32(g_eng.pw.num_bodies)
}

@(export)
get_awake_count :: proc "contextless" () -> i32 {
	return i32(g_eng.pw.awake_bodies)
}

@(export)
get_spark_count :: proc "contextless" () -> i32 {
	return i32(g_eng.pw.num_sparks)
}

@(export)
get_gpu_total_ms :: proc "contextless" () -> f32 {
	return g_eng.timings.total_gpu_ms
}

@(export)
get_gpu_rt_ms :: proc "contextless" () -> f32 {
	return g_eng.timings.rt_gpu_ms
}

@(export)
get_gpu_restir_ms :: proc "contextless" () -> f32 {
	return g_eng.timings.restir_gpu_ms
}

@(export)
has_gpu_timer :: proc "contextless" () -> i32 {
	if g_ctx != nil && g_ctx.limits.timer_query {
		return 1
	}
	return 0
}

@(export)
get_cpu_render_ms :: proc "contextless" () -> f32 {
	return g_eng.timings.cpu_render_ms
}

@(export)
get_physics_ms :: proc "contextless" () -> f32 {
	return g_eng.timings.physics_ms
}
