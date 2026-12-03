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

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend          = .WebGL2,
		canvas_id        = "oregl-canvas",
		antialias        = true,
		depth            = true,
		alpha            = false,
		preserve_drawing = true,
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
step :: proc "contextless" (dt: f64) -> bool {
	context = runtime.default_context()
	if !g_ready {
		return false
	}
	demo_shared.demo_step(&g_demo, f32(dt))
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
