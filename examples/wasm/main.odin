#+build js
package main

import "base:runtime"
import "core:fmt"
import "../../oregl"
import "../demo_shared"

g_ctx: ^oregl.Context
g_demo: demo_shared.Demo
g_ready: bool
g_self_test_passed: bool
g_probe_started: bool
g_probe_done: bool
g_probe_query: oregl.Query_Handle
g_probe_fence: oregl.Sync_Id
g_probe_query_ok: bool
g_probe_fence_ok: bool
g_probe_query_val: u32

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend          = .WebGL2,
		canvas_id        = "oregl-canvas",
		antialias        = true,
		depth            = true,
		alpha            = false,
		preserve_drawing = false,
		profile          = true,
	})
	if !ok {
		fmt.eprintln("oregl wasm init failed")
		return
	}
	g_ctx = ctx

	demo, dok := demo_shared.demo_init(ctx)
	if !dok {
		fmt.eprintln("demo_init failed:", ctx.last_error)
		return
	}
	g_demo = demo
	g_ready = true

	passed, sum_val, gl_err := demo_shared.demo_run_self_test(ctx)
	g_self_test_passed = passed
	fmt.printf("OREGL_WASM_READY float_fbo=%v self_test=%v sum=%.2f gl_err=%d\n",
		ctx.limits.color_buffer_float, passed, sum_val, gl_err)
}

@(export)
frame_step :: proc "contextless" (dt: f64) -> bool {
	context = runtime.default_context()
	if !g_ready {
		return false
	}
	free_all(context.temp_allocator)
	if !g_probe_started {
		g_probe_started = true
		demo_shared.demo_step(&g_demo, f32(dt))
		if q, ok := oregl.query_create(g_ctx, .Any_Samples_Passed); ok {
			g_probe_query = q
			_ = oregl.query_begin(g_ctx, g_probe_query)
			_ = oregl.draw_u(g_ctx, g_demo.display_cmd, {name = "u_field", value = oregl.ping_pong_read_texture(g_ctx, &g_demo.field, 0)})
			_ = oregl.query_end(g_ctx, g_probe_query)
		}
		g_probe_fence = oregl.fence_create(g_ctx)
		return true
	}

	demo_shared.demo_step(&g_demo, f32(dt))

	if !g_probe_done {
		if !g_probe_fence_ok && g_probe_fence != 0 {
			if oregl.fence_is_signaled(g_ctx, g_probe_fence) {
				g_probe_fence_ok = true
				oregl.fence_destroy(g_ctx, g_probe_fence)
				g_probe_fence = 0
			}
		}
		if !g_probe_query_ok && g_probe_query != {} {
			if oregl.query_result_available(g_ctx, g_probe_query) {
				if val, rok := oregl.query_result(g_ctx, g_probe_query); rok {
					g_probe_query_val = val
					g_probe_query_ok = val > 0
				}
				oregl.query_destroy(g_ctx, g_probe_query)
				g_probe_query = {}
			}
		}
		if g_probe_fence_ok && g_probe_query_ok {
			timer_ready := !g_ctx.limits.timer_query || oregl.command_stats(g_ctx, g_demo.display_cmd).gpu_samples > 0
			if timer_ready {
				g_probe_done = true
				st := oregl.command_stats(g_ctx, g_demo.display_cmd)
				gl_err := u32(oregl.get_error(g_ctx))
				fmt.printf("OREGL_WASM_ASYNC_PASS query_res=%d fence=true timer_query=%v gpu_samples=%d gpu_ns=%d gl_err=%d\n",
					g_probe_query_val, g_ctx.limits.timer_query, st.gpu_samples, st.gpu_time_ns, gl_err)
			}
		}
	}
	return true
}

@(export)
resize_canvas :: proc "contextless" (w, h: i32) {
	context = runtime.default_context()
	if g_ctx != nil {
		oregl.resize(g_ctx, w, h)
	}
}

@(export)
get_self_test_passed :: proc "contextless" () -> i32 {
	return g_self_test_passed ? 1 : 0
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
	}
}
