#+build js
package main

import "base:runtime"
import "core:fmt"
import "../../oregl"
import "../minimal"

g_ctx: ^oregl.Context
g_app: minimal.App
g_ready: bool

main :: proc() {
	ctx, ok := oregl.init(oregl.Init_Options{
		canvas_id = "oregl-canvas",
		alpha     = false,
	})
	if !ok {
		fmt.eprintln("oregl wasm init failed")
		return
	}
	g_ctx = ctx

	app, aok := minimal.app_init(ctx)
	if !aok {
		fmt.eprintln("app_init failed:", ctx.last_error)
		return
	}
	g_app = app
	g_ready = true

	gl_err := u32(oregl.get_error(ctx))
	fmt.printf("OREGL_MINIMAL_WASM_READY gl_err=%d\n", gl_err)
}

@(export)
frame_step :: proc "contextless" (dt: f64) -> bool {
	context = runtime.default_context()
	if !g_ready {
		return false
	}
	free_all(context.temp_allocator)
	minimal.app_frame(&g_app, dt)
	return true
}

@(export)
on_resize :: proc "contextless" (w, h: i32) {
	context = runtime.default_context()
	if !g_ready {
		return
	}
	oregl.resize(g_ctx, w, h)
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
