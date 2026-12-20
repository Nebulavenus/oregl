#+build !js
package main

import "core:fmt"
import "core:mem"
import "core:os"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "../../oregl"
import sc "../showcase"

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

	exit_code := run_showcase_native(smoke_mode)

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

run_showcase_native :: proc(smoke_mode: bool) -> int {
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
	sdl.GL_SetAttribute(.STENCIL_SIZE, 8)

	flags := sdl.WindowFlags{.OPENGL}
	if smoke_mode {
		flags += {.HIDDEN}
	} else {
		flags += {.RESIZABLE}
	}

	win := sdl.CreateWindow("oregl Showcase (Native SDL3 + OpenGL 3.3 Core)", 1280, 720, flags)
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

	sdl.GL_SetSwapInterval(smoke_mode ? 0 : 1)
	gl.load_up_to(3, 3, sdl.gl_set_proc_address)

	w, h: i32
	sdl.GetWindowSizeInPixels(win, &w, &h)

	ctx, ok := oregl.init(oregl.Init_Options{
		backend = .OpenGL,
		width   = w,
		height  = h,
		stencil = true,
		profile = true,
	})
	if !ok {
		fmt.eprintln("oregl.init failed")
		return 1
	}
	defer oregl.destroy(ctx)

	inst, sok := sc.showcase_init(ctx, w, h)
	if !sok {
		fmt.eprintln("showcase_init failed:", ctx.last_error)
		return 1
	}
	defer sc.showcase_destroy(inst)

	if smoke_mode {
		passed, gl_err := sc.showcase_run_smoke_verify(inst)
		fmt.printf(
			"OREGL_SHOWCASE_NATIVE_SMOKE passed=%v scenes=%d comp_kind=%d gl_err=%d draws=%d\n",
			passed,
			sc.SCENE_COUNT,
			inst.s10.comp_kind,
			gl_err,
			ctx.stats.draw_calls,
		)
		if !passed || gl_err != 0 {
			return 1
		}
		return 0
	}

	prev_ticks := sdl.GetTicksNS()
	fps_accum: f32 = 0
	fps_frames := 0
	dragging := false
	last_x: f32 = 0
	last_y: f32 = 0
	title_buf: [256]byte

	running := true
	for running {
		free_all(context.temp_allocator)
		ev: sdl.Event
		for sdl.PollEvent(&ev) {
			#partial switch ev.type {
			case .QUIT:
				running = false
			case .WINDOW_PIXEL_SIZE_CHANGED:
				sc.showcase_resize(inst, ev.window.data1, ev.window.data2)
			case .MOUSE_BUTTON_DOWN:
				if ev.button.button == sdl.BUTTON_LEFT {
					dragging = true
					last_x = ev.button.x
					last_y = ev.button.y
					win_w, win_h: i32
					sdl.GetWindowSize(win, &win_w, &win_h)
					if win_w > 0 && win_h > 0 {
						sc.showcase_set_pointer(inst, ev.button.x / f32(win_w), 1.0 - ev.button.y / f32(win_h), true)
					}
				}
			case .MOUSE_BUTTON_UP:
				if ev.button.button == sdl.BUTTON_LEFT {
					dragging = false
					win_w, win_h: i32
					sdl.GetWindowSize(win, &win_w, &win_h)
					if win_w > 0 && win_h > 0 {
						sc.showcase_set_pointer(inst, ev.button.x / f32(win_w), 1.0 - ev.button.y / f32(win_h), false)
					}
				}
			case .MOUSE_MOTION:
				win_w, win_h: i32
				sdl.GetWindowSize(win, &win_w, &win_h)
				if win_w > 0 && win_h > 0 {
					sc.showcase_set_pointer(inst, ev.motion.x / f32(win_w), 1.0 - ev.motion.y / f32(win_h), dragging)
				}
				if dragging {
					dx := ev.motion.x - last_x
					dy := ev.motion.y - last_y
					sc.showcase_orbit(inst, dx, dy)
					last_x = ev.motion.x
					last_y = ev.motion.y
				}
			case .MOUSE_WHEEL:
				sc.showcase_zoom(inst, -ev.wheel.y * 0.65)
			case .KEY_DOWN:
				switch ev.key.key {
				case sdl.K_ESCAPE:
					running = false
				case sdl.K_LEFT:
					next := (i32(inst.scene) + sc.SCENE_COUNT - 1) % sc.SCENE_COUNT
					sc.showcase_set_scene(inst, next)
				case sdl.K_RIGHT, sdl.K_TAB:
					next := (i32(inst.scene) + 1) % sc.SCENE_COUNT
					sc.showcase_set_scene(inst, next)
				case sdl.K_1: sc.showcase_set_scene(inst, 0)
				case sdl.K_2: sc.showcase_set_scene(inst, 1)
				case sdl.K_3: sc.showcase_set_scene(inst, 2)
				case sdl.K_4: sc.showcase_set_scene(inst, 3)
				case sdl.K_5: sc.showcase_set_scene(inst, 4)
				case sdl.K_6: sc.showcase_set_scene(inst, 5)
				case sdl.K_7: sc.showcase_set_scene(inst, 6)
				case sdl.K_8: sc.showcase_set_scene(inst, 7)
				case sdl.K_9: sc.showcase_set_scene(inst, 8)
				case sdl.K_0: sc.showcase_set_scene(inst, 9)
				case sdl.K_MINUS: sc.showcase_set_scene(inst, 10)
				case sdl.K_SPACE:
					inst.params.paused = !inst.params.paused
				case sdl.K_R:
					sc.showcase_reset_camera(inst)
					sc.showcase_trigger_action(inst, 1)
				case sdl.K_H:
					sc.showcase_trigger_action(inst, 2)
				}
			}
		}

		now := sdl.GetTicksNS()
		wall_dt := max(f32(f64(now - prev_ticks) * 1e-9), f32(0.0))
		dt := min(wall_dt, f32(0.1))
		prev_ticks = now

		sc.showcase_step_and_render(inst, dt)
		sdl.GL_SwapWindow(win)

		fps_accum += wall_dt
		fps_frames += 1
		if fps_accum >= 0.4 {
			fps := f32(fps_frames) / fps_accum
			title_str := fmt.bprintf(
				title_buf[:len(title_buf) - 1],
				"oregl Showcase | Scene %d/%d | %.0f FPS | Draws %d | GL Err %d | Left/Right/1-9/0/- Switch | R Reset | H Hot-Reload",
				i32(inst.scene) + 1,
				sc.SCENE_COUNT,
				fps,
				inst.stats.draw_calls,
				inst.stats.last_gl_err,
			)
			title_buf[len(title_str)] = 0
			sdl.SetWindowTitle(win, cstring(raw_data(title_buf[:])))
			fps_accum = 0
			fps_frames = 0
		}
	}

	return 0
}
