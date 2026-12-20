#+build !js
package main

import "core:fmt"
import "core:mem"
import "core:os"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "../../oregl"
import "../demo_shared"

main :: proc() {
	smoke_mode := false
	for arg in os.args[1:] {
		if arg == "--smoke-test" {
			smoke_mode = true
		}
	}

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	exit_code := run_demo(smoke_mode)

	if len(track.allocation_map) > 0 {
		fmt.eprintf("Memory leaks detected: %d\n", len(track.allocation_map))
		for _, entry in track.allocation_map {
			fmt.eprintf("  %v leaked %d bytes\n", entry.location, entry.size)
		}
		exit_code = 2
	}
	if len(track.bad_free_array) > 0 {
		fmt.eprintf("Bad frees detected: %d\n", len(track.bad_free_array))
		exit_code = 3
	}

	if exit_code != 0 {
		os.exit(exit_code)
	}
}

run_demo :: proc(smoke_mode: bool) -> int {
	if !sdl.Init({.VIDEO}) {
		fmt.eprintln("SDL_Init failed:", sdl.GetError())
		return 1
	}
	defer sdl.Quit()

	sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, i32(sdl.GLProfileFlag.CORE))
	sdl.GL_SetAttribute(.DOUBLEBUFFER, 1)
	sdl.GL_SetAttribute(.DEPTH_SIZE, 24)

	flags := sdl.WindowFlags{.OPENGL}
	if smoke_mode {
		flags += {.HIDDEN}
	} else {
		flags += {.RESIZABLE}
	}

	win := sdl.CreateWindow("oregl — Native SDL3 + OpenGL 3.3 Demo", 960, 640, flags)
	if win == nil {
		fmt.eprintln("SDL_CreateWindow failed:", sdl.GetError())
		return 1
	}
	defer sdl.DestroyWindow(win)

	gl_ctx := sdl.GL_CreateContext(win)
	if gl_ctx == nil {
		fmt.eprintln("SDL_GL_CreateContext failed:", sdl.GetError())
		return 1
	}
	defer sdl.GL_DestroyContext(gl_ctx)

	sdl.GL_SetSwapInterval(1)
	gl.load_up_to(3, 3, sdl.gl_set_proc_address)

	w, h: i32
	sdl.GetWindowSizeInPixels(win, &w, &h)

	ctx, ok := oregl.init(oregl.Init_Options{
		backend = .OpenGL,
		width   = w,
		height  = h,
	})
	if !ok {
		fmt.eprintln("oregl.init failed")
		return 1
	}
	defer oregl.destroy(ctx)

	demo, dok := demo_shared.demo_init(ctx)
	if !dok {
		fmt.eprintln("demo_init failed:", ctx.last_error)
		return 1
	}
	defer demo_shared.demo_destroy(&demo)

	if smoke_mode {
		for _ in 0 ..< 10 {
			demo_shared.demo_step(&demo, 1.0 / 60.0)
			sdl.GL_SwapWindow(win)
		}
		passed, sum_val, gl_err := demo_shared.demo_run_self_test(ctx)
		fmt.printf("OREGL_NATIVE_SMOKE passed=%v sum=%.2f gl_err=%d draws=%d\n",
			passed, sum_val, gl_err, ctx.stats.draw_calls)
		if !passed || gl_err != 0 {
			return 1
		}
		return 0
	}

	prev_ticks := sdl.GetTicksNS()
	running := true
	for running {
		free_all(context.temp_allocator)
		ev: sdl.Event
		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
			case .QUIT:
				running = false
			case .KEY_DOWN:
				if ev.key.key == sdl.K_ESCAPE {
					running = false
				}
			case .WINDOW_PIXEL_SIZE_CHANGED:
				oregl.resize(ctx, ev.window.data1, ev.window.data2)
			}
		}

		now := sdl.GetTicksNS()
		dt := clamp(f32(f64(now - prev_ticks) * 1e-9), f32(0.0), f32(0.1))
		prev_ticks = now

		demo_shared.demo_step(&demo, dt)
		sdl.GL_SwapWindow(win)
	}

	return 0
}
