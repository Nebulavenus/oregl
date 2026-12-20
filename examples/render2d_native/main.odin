#+build !js
package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import oregl "../../oregl"
import r2d "../render2d"

Native_Options :: struct {
	smoke_mode:        bool,
	room_id:           int,
	lighting_mode:     r2d.Lighting_Mode,
	has_lighting_mode: bool,
	inspect_pass:      r2d.Inspect_Pass,
	width:             i32,
	height:            i32,
	overrides:         [dynamic]string,
}

take_flag_val :: proc(args: []string, idx: ^int) -> string {
	if idx^ + 1 < len(args) {
		idx^ += 1
		return args[idx^]
	}
	return ""
}

parse_options :: proc() -> Native_Options {
	opts := Native_Options{
		inspect_pass  = .Final_CRT,
		lighting_mode = .Raymarch_28,
		width         = r2d.DEFAULT_WIN_W,
		height        = r2d.DEFAULT_WIN_H,
	}
	args := os.args[1:]
	for i := 0; i < len(args); i += 1 {
		arg := args[i]
		switch arg {
		case "--smoke-test":
			opts.smoke_mode = true
		case "--room":
			if n, ok := strconv.parse_int(take_flag_val(args, &i)); ok {
				opts.room_id = clamp(n, 0, r2d.ROOM_COUNT - 1)
			}
		case "--lighting":
			opts.lighting_mode = r2d.parse_lighting_mode(take_flag_val(args, &i))
			opts.has_lighting_mode = true
		case "--pass":
			opts.inspect_pass = r2d.parse_pass_name(take_flag_val(args, &i))
		case "--width":
			if n, ok := strconv.parse_int(take_flag_val(args, &i)); ok && n > 0 {
				opts.width = clamp(i32(n), i32(r2d.MIN_WIN_W), i32(r2d.MAX_WIN_DIM))
			}
		case "--height":
			if n, ok := strconv.parse_int(take_flag_val(args, &i)); ok && n > 0 {
				opts.height = clamp(i32(n), i32(r2d.MIN_WIN_H), i32(r2d.MAX_WIN_DIM))
			}
		case "--set":
			v := take_flag_val(args, &i)
			if v != "" {
				append(&opts.overrides, v)
			}
		}
	}
	return opts
}

update_window_title :: proc(window: ^sdl.Window, eng: ^r2d.Engine) {
	cfg := eng.state.config
	meta := r2d.PASS_METADATA[int(cfg.inspect_pass)]
	light_label := r2d.LIGHTING_MODE_NAMES[int(cfg.lighting_mode)]
	if cfg.lighting_mode == .Radiance_Cascades {
		light_label = cfg.rc_bilinear_fix ? "Radiance Cascades GI (4-Level)" : "Radiance Cascades GI (2-Level)"
	}
	title := fmt.ctprintf(
		"oregl render2d | %s | %s | %s | %dx%d",
		r2d.ROOM_NAMES[cfg.room_id],
		light_label,
		meta.name,
		eng.screen_w,
		eng.screen_h,
	)
	_ = sdl.SetWindowTitle(window, title)
}

window_mouse_viewport_uv :: proc(window: ^sdl.Window, mx, my: f32) -> [2]f32 {
	win_w_i, win_h_i: i32
	_ = sdl.GetWindowSize(window, &win_w_i, &win_h_i)
	sw := f32(max(win_w_i, 1))
	sh := f32(max(win_h_i, 1))
	raw_uv := [2]f32{mx / sw, my / sh}
	return r2d.viewport_uv_from_screen(raw_uv, {sw, sh})
}

poll_events :: proc(window: ^sdl.Window, eng: ^r2d.Engine) -> bool {
	st := &eng.state
	ev: sdl.Event
	for sdl.PollEvent(&ev) {
		#partial switch ev.type {
		case .QUIT:
			return false
		case .WINDOW_FOCUS_LOST:
			r2d.clear_held_inputs(st)
		case .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED:
			pw, ph: i32
			_ = sdl.GetWindowSizeInPixels(window, &pw, &ph)
			if pw > 0 && ph > 0 {
				r2d.engine_resize(eng, pw, ph)
				update_window_title(window, eng)
			}
		case .KEY_DOWN:
			switch ev.key.key {
			case sdl.K_ESCAPE:
				return false
			case sdl.K_A:
				st.input.key_a = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_LEFT:
				st.input.key_left = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_D:
				st.input.key_d = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_RIGHT:
				st.input.key_right = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_W:
				st.input.key_w = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_UP:
				st.input.key_up = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_S:
				st.input.key_s = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_DOWN:
				st.input.key_down = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_LSHIFT, sdl.K_RSHIFT:
				st.input.key_shift = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_SPACE:
				st.input.key_space = true
				r2d.sync_input_axes(&st.input)
			case sdl.K_E:
				if st.world.is_top_down {
					r2d.darkwood_interact(st)
				}
			case sdl.K_F:
				if st.world.is_top_down {
					r2d.darkwood_toggle_light(st)
				}
			case sdl.K_B:
				st.input.burst_timer = r2d.BUTTON_BURST_SEC
			case sdl.K_T:
				st.config.stress_mode = !st.config.stress_mode
			case sdl.K_L:
				next_m := (int(st.config.lighting_mode) + 1) % len(r2d.LIGHTING_MODE_NAMES)
				st.config.lighting_mode = r2d.Lighting_Mode(next_m)
				update_window_title(window, eng)
			case sdl.K_Q:
				st.config.rc_bilinear_fix = !st.config.rc_bilinear_fix
				update_window_title(window, eng)
			case sdl.K_TAB:
				r2d.switch_room(st, eng, (st.config.room_id + 1) % r2d.ROOM_COUNT)
				update_window_title(window, eng)
			case sdl.K_R:
				r2d.reset_app_state(st, eng)
				update_window_title(window, eng)
			case sdl.K_1: st.config.inspect_pass = .Fluid_Velocity; update_window_title(window, eng)
			case sdl.K_2: st.config.inspect_pass = .Fluid_Density; update_window_title(window, eng)
			case sdl.K_3: st.config.inspect_pass = .Scene_Albedo; update_window_title(window, eng)
			case sdl.K_4: st.config.inspect_pass = .Scene_Emissive; update_window_title(window, eng)
			case sdl.K_5: st.config.inspect_pass = .Scene_Normal; update_window_title(window, eng)
			case sdl.K_6: st.config.inspect_pass = .Scene_Occluder; update_window_title(window, eng)
			case sdl.K_7: st.config.inspect_pass = .Shadow_Map; update_window_title(window, eng)
			case sdl.K_8: st.config.inspect_pass = .JFA_SDF; update_window_title(window, eng)
			case sdl.K_9: st.config.inspect_pass = .Lighting_2D; update_window_title(window, eng)
			case sdl.K_0: st.config.inspect_pass = .Lit_Composite; update_window_title(window, eng)
			case sdl.K_MINUS: st.config.inspect_pass = .Water_Reflect; update_window_title(window, eng)
			case sdl.K_EQUALS: st.config.inspect_pass = .Final_CRT; update_window_title(window, eng)
			}
		case .KEY_UP:
			switch ev.key.key {
			case sdl.K_A:
				st.input.key_a = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_LEFT:
				st.input.key_left = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_D:
				st.input.key_d = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_RIGHT:
				st.input.key_right = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_W:
				st.input.key_w = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_UP:
				st.input.key_up = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_S:
				st.input.key_s = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_DOWN:
				st.input.key_down = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_LSHIFT, sdl.K_RSHIFT:
				st.input.key_shift = false
				r2d.sync_input_axes(&st.input)
			case sdl.K_SPACE:
				st.input.key_space = false
				r2d.sync_input_axes(&st.input)
			}
		case .MOUSE_BUTTON_DOWN:
			if ev.button.button == 1 {
				r2d.handle_pointer_down(st, window_mouse_viewport_uv(window, ev.button.x, ev.button.y))
			}
		case .MOUSE_MOTION:
			r2d.handle_pointer_move(st, window_mouse_viewport_uv(window, ev.motion.x, ev.motion.y))
		case .MOUSE_BUTTON_UP:
			if ev.button.button == 1 {
				r2d.handle_pointer_up(st)
			}
		}
	}
	return true
}

run_render2d_native :: proc(opts: Native_Options) -> int {
	if !sdl.Init({.VIDEO}) {
		fmt.eprintln("SDL_Init failed:", sdl.GetError())
		return 1
	}
	defer sdl.Quit()

	sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 3)
	sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, i32(sdl.GLProfileFlag.CORE))
	sdl.GL_SetAttribute(.DOUBLEBUFFER, 1)

	flags := sdl.WindowFlags{.OPENGL}
	if opts.smoke_mode {
		flags += {.HIDDEN}
	} else {
		flags += {.RESIZABLE}
	}

	win := sdl.CreateWindow("oregl render2d", opts.width, opts.height, flags)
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

	sdl.GL_SetSwapInterval(opts.smoke_mode ? 0 : 1)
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

	eng, eok := r2d.engine_init(ctx, w, h, opts.room_id)
	if !eok {
		fmt.eprintln("render2d engine_init failed:", ctx.last_error)
		return 1
	}
	defer r2d.engine_destroy(eng)

	eng.state.config.inspect_pass = opts.inspect_pass
	if opts.has_lighting_mode {
		eng.state.config.lighting_mode = opts.lighting_mode
	}
	r2d.apply_state_overrides(&eng.state, eng, opts.overrides[:])
	update_window_title(win, eng)

	if opts.smoke_mode {
		passed, gl_err := r2d.engine_run_smoke_verification(eng)
		gl.Finish()
		fmt.printf(
			"OREGL_RENDER2D_NATIVE_SMOKE passed=%v gl_err=%d res=%dx%d sprites=%d lights=%d impulses=%d pools=%d passes=%d frame_draws=%d total_draws=%d\n",
			passed,
			gl_err,
			eng.screen_w,
			eng.screen_h,
			eng.state.last_sprites,
			eng.state.last_lights,
			eng.state.last_impulses,
			eng.state.last_pools,
			eng.state.last_pass_count,
			ctx.stats.frame_draw_calls,
			ctx.stats.draw_calls,
		)
		if !passed || gl_err != 0 {
			return 1
		}
		return 0
	}

	last_ns := sdl.GetTicksNS()
	for {
		free_all(context.temp_allocator)
		now_ns := sdl.GetTicksNS()
		dt := clamp(f32(f64(now_ns - last_ns) * 1e-9), f32(0.0), r2d.MAX_FRAME_DT)
		last_ns = now_ns

		if !poll_events(win, eng) {
			break
		}

		if !r2d.engine_step_and_render(eng, dt) {
			fmt.eprintln("render2d frame error:", ctx.last_error)
			return 1
		}
		sdl.GL_SwapWindow(win)
	}

	return 0
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	opts := parse_options()
	exit_code := run_render2d_native(opts)
	delete(opts.overrides)
	free_all(context.temp_allocator)

	leaks := len(track.allocation_map)
	bad_frees := len(track.bad_free_array)
	if leaks > 0 || bad_frees > 0 {
		fmt.eprintf("render2d_native allocator check failed: leaks=%d bad_frees=%d\n", leaks, bad_frees)
		for _, entry in track.allocation_map {
			fmt.eprintf("  leak %v bytes @ %v\n", entry.size, entry.location)
		}
		exit_code = 1
	}
	mem.tracking_allocator_destroy(&track)

	if exit_code != 0 {
		os.exit(exit_code)
	}
}
