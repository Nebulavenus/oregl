#+build !js
package main

import "core:fmt"
import "core:mem"
import "core:os"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "../../oregl"
import r3d "../render3d_rt"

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

	exit_code := run_render3d_native(smoke_mode)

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

run_render3d_native :: proc(smoke_mode: bool) -> int {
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

	win := sdl.CreateWindow("oregl — Render3D RT (Hybrid G-Buffer + RT + XPBD Physics)", 1280, 720, flags)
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
		profile = true,
	})
	if !ok {
		fmt.eprintln("oregl.init failed")
		return 1
	}
	defer oregl.destroy(ctx)

	eng, eok := r3d.engine_init(ctx, w, h)
	if !eok {
		fmt.eprintln("render3d_rt engine_init failed:", ctx.last_error)
		return 1
	}
	defer r3d.engine_destroy(eng)

	if smoke_mode {
		passed, gl_err := r3d.engine_run_smoke_verification(eng)
		gl.Finish()
		_ = oregl.poll_timers(ctx)
		r3d.update_pass_timings(eng)
		fmt.printf(
			"OREGL_RENDER3D_RT_NATIVE_SMOKE passed=%v gl_err=%d res=%dx%d bodies=%d awake=%d draws=%d gpu_ms=%.2f phys_ms=%.2f\n",
			passed,
			gl_err,
			eng.internal_w,
			eng.internal_h,
			eng.pw.num_bodies,
			eng.pw.awake_bodies,
			ctx.stats.draw_calls,
			eng.timings.total_gpu_ms,
			eng.timings.physics_ms,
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
	drag_moved := false
	last_x: f32 = 0
	last_y: f32 = 0
	key_w, key_a, key_s, key_d, key_q, key_e: bool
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
				r3d.engine_resize(eng, ev.window.data1, ev.window.data2)
			case .MOUSE_BUTTON_DOWN:
				if ev.button.button == sdl.BUTTON_LEFT {
					dragging = true
					drag_moved = false
					last_x = ev.button.x
					last_y = ev.button.y
				}
			case .MOUSE_MOTION:
				if dragging {
					dx := ev.motion.x - last_x
					dy := ev.motion.y - last_y
					if dx * dx + dy * dy > 16.0 {
						drag_moved = true
					}
					eng.cam.yaw -= dx * 0.006
					eng.cam.pitch = clamp(eng.cam.pitch + dy * 0.006, f32(-0.18), f32(1.25))
					last_x = ev.motion.x
					last_y = ev.motion.y
				}
			case .MOUSE_BUTTON_UP:
				if ev.button.button == sdl.BUTTON_LEFT {
					if dragging && !drag_moved {
						r3d.launch_projectile(&eng.pw, &eng.cam, eng.settings.spawn_type)
					}
					dragging = false
				}
			case .MOUSE_WHEEL:
				eng.cam.dist = clamp(eng.cam.dist - ev.wheel.y * 0.65, f32(3.2), f32(16.0))
			case .KEY_UP:
				switch ev.key.key {
				case sdl.K_W: key_w = false
				case sdl.K_S: key_s = false
				case sdl.K_A: key_a = false
				case sdl.K_D: key_d = false
				case sdl.K_Q: key_q = false
				case sdl.K_E: key_e = false
				}
			case .KEY_DOWN:
				switch ev.key.key {
				case sdl.K_ESCAPE: running = false
				case sdl.K_W: key_w = true
				case sdl.K_S: key_s = true
				case sdl.K_A: key_a = true
				case sdl.K_D: key_d = true
				case sdl.K_Q: key_q = true
				case sdl.K_E: key_e = true
				case sdl.K_SPACE:
					r3d.launch_projectile(&eng.pw, &eng.cam, eng.settings.spawn_type)
				case sdl.K_O:
					r3d.drop_eight(&eng.pw, eng.settings.spawn_type)
				case sdl.K_C:
					eng.pw.num_bodies = 0
				case sdl.K_1:
					r3d.load_preset(&eng.pw, .Courtyard)
				case sdl.K_2:
					r3d.load_preset(&eng.pw, .Jenga)
				case sdl.K_3:
					r3d.load_preset(&eng.pw, .Basin)
				case sdl.K_4:
					r3d.load_preset(&eng.pw, .Stress)
				case sdl.K_5:
					eng.settings.spawn_type = .Crate
				case sdl.K_6:
					eng.settings.spawn_type = .Sword
				case sdl.K_7:
					eng.settings.spawn_type = .Orb_Fire
				case sdl.K_8:
					eng.settings.spawn_type = .Slime
				case sdl.K_9:
					eng.settings.spawn_type = .Keg
				case sdl.K_F1:
					eng.settings.view_mode = .Final
				case sdl.K_F2:
					eng.settings.view_mode = .Albedo
				case sdl.K_F3:
					eng.settings.view_mode = .Normals
				case sdl.K_F4:
					eng.settings.view_mode = .Motion
				case sdl.K_F5:
					eng.settings.view_mode = .RT_Lighting
				case sdl.K_F6:
					eng.settings.view_mode = .History_Len
				case sdl.K_G:
					eng.settings.gi_mode = r3d.GI_Mode((i32(eng.settings.gi_mode) + 1) % 3)
				case sdl.K_R:
					presets := [7]i32{320, 480, 640, 960, 1280, 1600, 1920}
					next_w: i32 = presets[0]
					for p in presets {
						if p > eng.settings.target_width {
							next_w = p
							break
						}
					}
					r3d.engine_set_render_scale(eng, next_w)
				case sdl.K_LEFTBRACKET:
					r3d.engine_set_render_scale(eng, eng.settings.target_width - 80)
				case sdl.K_RIGHTBRACKET:
					r3d.engine_set_render_scale(eng, eng.settings.target_width + 80)
				case sdl.K_T:
					eng.settings.restir_enable = !eng.settings.restir_enable
				case sdl.K_J:
					eng.settings.taa_jitter = !eng.settings.taa_jitter
				case sdl.K_V:
					eng.settings.vfx_enable = !eng.settings.vfx_enable
				case sdl.K_P:
					eng.settings.guard_enable = !eng.settings.guard_enable
				case sdl.K_B:
					eng.settings.dither = !eng.settings.dither
				case sdl.K_M:
					eng.settings.slow_mo = !eng.settings.slow_mo
				}
			}
		}

		now := sdl.GetTicksNS()
		wall_dt := max(f32(f64(now - prev_ticks) * 1e-9), f32(0.0))
		dt := min(wall_dt, f32(0.1))
		prev_ticks = now

		move_speed := 5.5 * dt
		flat_fwd := r3d.v3_norm({eng.cam.fwd[0], 0, eng.cam.fwd[2]})
		if key_w { eng.cam.target = r3d.v3_add(eng.cam.target, r3d.v3_scale(flat_fwd, move_speed)) }
		if key_s { eng.cam.target = r3d.v3_sub(eng.cam.target, r3d.v3_scale(flat_fwd, move_speed)) }
		if key_d { eng.cam.target = r3d.v3_add(eng.cam.target, r3d.v3_scale(eng.cam.right, move_speed)) }
		if key_a { eng.cam.target = r3d.v3_sub(eng.cam.target, r3d.v3_scale(eng.cam.right, move_speed)) }
		if key_q { eng.settings.time_of_day = clamp(eng.settings.time_of_day - 0.15 * dt, f32(0.06), f32(0.94)) }
		if key_e { eng.settings.time_of_day = clamp(eng.settings.time_of_day + 0.15 * dt, f32(0.06), f32(0.94)) }
		eng.cam.target[0] = clamp(eng.cam.target[0], f32(-6.5), f32(6.5))
		eng.cam.target[2] = clamp(eng.cam.target[2], f32(-6.5), f32(6.5))

		r3d.engine_step_and_render(eng, dt)
		sdl.GL_SwapWindow(win)

		fps_accum += wall_dt
		fps_frames += 1
		if fps_accum >= 0.4 {
			fps := f32(fps_frames) / fps_accum
			title_str := fmt.bprintf(
				title_buf[:len(title_buf) - 1],
				"oregl Render3D RT | %.0f FPS | GPU %.1fms (RT %.1fms, ReSTIR %.1fms) | %dx%d | Bodies %d (%d awake) | GI %d",
				fps,
				eng.timings.total_gpu_ms,
				eng.timings.rt_gpu_ms,
				eng.timings.restir_gpu_ms,
				eng.internal_w,
				eng.internal_h,
				eng.pw.num_bodies,
				eng.pw.awake_bodies,
				i32(eng.settings.gi_mode),
			)
			title_buf[len(title_str)] = 0
			sdl.SetWindowTitle(win, cstring(raw_data(title_buf[:])))
			fps_accum = 0
			fps_frames = 0
		}
	}

	return 0
}
