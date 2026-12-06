package oregl_tests

import "core:mem"
import "core:testing"
import r2d "../examples/render2d"

@(test)
test_render2d_world_atlas_batches_and_physics_invariants :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		testing.expectf(t, len(track.allocation_map) == 0, "memory leak detected: %d", len(track.allocation_map))
		testing.expectf(t, len(track.bad_free_array) == 0, "bad free detected: %d", len(track.bad_free_array))
		mem.tracking_allocator_destroy(&track)
	}

	px, rects := r2d.bake_atlas_pixels()
	defer r2d.destroy_atlas_pixels(&px)
	testing.expect(t, len(px.albedo) == r2d.ATLAS_W * r2d.ATLAS_H, "atlas pixel buffer size mismatch")
	testing.expect(t, rects[.Tile_Solid_00].px_size == {8, 8}, "solid tile rect must be 8x8")
	testing.expect(t, rects[.Player_Blob].px_size == {12, 12}, "player blob rect must be 12x12")
	testing.expect(t, rects[.Glow_Mushroom].px_size == {8, 8}, "mushroom rect must be 8x8")

	st: r2d.App_State
	r2d.init_app_state(&st, 0)
	defer r2d.destroy_app_state(&st)

	tm := &st.world.tilemap
	testing.expect(t, r2d.tilemap_is_solid(tm, 0, 10), "left cavern wall must be solid")
	testing.expect(t, r2d.tilemap_is_solid(tm, 39, 10), "right cavern wall must be solid")
	testing.expect(t, r2d.tilemap_is_solid(tm, 20, 0), "cavern ceiling must be solid")
	testing.expect(t, r2d.tilemap_is_solid(tm, 20, 13), "center pedestal top must be solid")
	testing.expect(t, !r2d.tilemap_is_solid(tm, 20, 10), "open cavern interior must not be solid")
	testing.expect(t, !r2d.tilemap_is_solid(tm, 20, 20), "open water basin must not be solid")

	pedestal_top_mask := r2d.tilemap_autotile_mask(tm, 20, 13)
	testing.expect(t, (pedestal_top_mask & 1) != 0, "pedestal top must detect air above")
	testing.expect(t, (pedestal_top_mask & 2) == 0, "pedestal top must detect solid below")

	dt := f32(1.0 / 60.0)
	for _ in 0 ..< 60 {
		r2d.update_simulation(&st, dt)
	}
	testing.expect(t, st.player.on_ground, "player blob should land on left ledge under gravity")
	testing.expectf(t, st.player.pos.y > 0.56 && st.player.pos.y < 0.70, "landed player y=%v out of expected ledge range", st.player.pos.y)

	grounded_y := st.player.pos.y
	st.input.jump = true
	r2d.update_simulation(&st, dt)
	st.input.jump = false
	testing.expect(t, st.player.vel.y < -0.4, "jump should apply upward impulse")
	testing.expect(t, !st.player.on_ground, "jumping blob should leave ground")
	for _ in 0 ..< 8 {
		r2d.update_simulation(&st, dt)
	}
	testing.expect(t, st.player.pos.y < grounded_y, "blob should rise after jump")

	st.player.pos = {0.36, 0.84}
	st.player.vel = {0.0, 0.0}
	st.input.jump = true
	r2d.update_simulation(&st, dt)
	st.input.jump = false
	testing.expect(t, st.player.vel.y < -0.25, "swimming upward impulse should work in water without on_ground")

	flags := r2d.config_to_flags(r2d.default_render_config())
	testing.expect(t, .Fluid in flags && .Shadows in flags && .Water in flags && .Bloom in flags && .Normals in flags && .Dither in flags && .CRT in flags, "all default render flags must be active")

	uv_16_9 := r2d.viewport_uv_from_screen({0.25, 0.75}, {1280, 720})
	testing.expectf(t, abs(uv_16_9.x - 0.25) < 1e-4 && abs(uv_16_9.y - 0.75) < 1e-4, "16:9 viewport mapping must be identity, got %v", uv_16_9)

	uv_sq_top := r2d.viewport_uv_from_screen({0.5, 0.05}, {900, 900})
	testing.expectf(t, uv_sq_top.y < 0.0, "top letterbox bar in 900x900 must map outside [0,1], got %v", uv_sq_top)
	uv_sq_mid := r2d.viewport_uv_from_screen({0.5, 0.5}, {900, 900})
	testing.expectf(t, abs(uv_sq_mid.x - 0.5) < 1e-4 && abs(uv_sq_mid.y - 0.5) < 1e-4, "center must map to (0.5,0.5), got %v", uv_sq_mid)

	uv_wide_left := r2d.viewport_uv_from_screen({0.05, 0.5}, {2560, 1080})
	testing.expectf(t, uv_wide_left.x < 0.0, "left pillarbox bar in 2560x1080 must map outside [0,1], got %v", uv_wide_left)

	st_wall: r2d.App_State
	r2d.init_app_state(&st_wall, 0)
	defer r2d.destroy_app_state(&st_wall)
	st_wall.player.pos = {0.09, 0.50}
	st_wall.player.vel = {-0.28, 0.0}
	st_wall.input.left = true
	for _ in 0 ..< 20 {
		r2d.update_simulation(&st_wall, 0.05)
	}
	expected_left_edge := (2.0 * f32(r2d.TILE_SIZE)) / f32(r2d.INTERNAL_W) + f32(4.5) / f32(r2d.INTERNAL_W)
	testing.expectf(t, abs(st_wall.player.pos.x - expected_left_edge) < 0.002, "player must snap flush against left wall (got %v, want ~%v)", st_wall.player.pos.x, expected_left_edge)

	st_ceil: r2d.App_State
	r2d.init_app_state(&st_ceil, 0)
	defer r2d.destroy_app_state(&st_ceil)
	st_ceil.player.pos = {0.50, 0.13}
	st_ceil.player.vel = {0.0, -0.56}
	r2d.update_simulation(&st_ceil, 0.05)
	expected_ceil_edge := (2.0 * f32(r2d.TILE_SIZE)) / f32(r2d.INTERNAL_H) + f32(4.5) / f32(r2d.INTERNAL_H)
	testing.expectf(t, abs(st_ceil.player.pos.y - expected_ceil_edge) < 0.002, "player must snap flush against ceiling (got %v, want ~%v)", st_ceil.player.pos.y, expected_ceil_edge)
	testing.expect(t, st_ceil.player.vel.y == 0.0, "ceiling hit must zero upward velocity")

	st_keys: r2d.App_State
	r2d.init_app_state(&st_keys, 0)
	defer r2d.destroy_app_state(&st_keys)
	st_keys.input.key_a = true
	st_keys.input.key_left = true
	r2d.sync_input_axes(&st_keys.input)
	testing.expect(t, st_keys.input.left, "left axis should be active when both A and Left are held")
	st_keys.input.key_a = false
	r2d.sync_input_axes(&st_keys.input)
	testing.expect(t, st_keys.input.left, "releasing A while Left is held must keep moving left")
	r2d.clear_held_inputs(&st_keys)
	testing.expect(t, !st_keys.input.left && !st_keys.cursor.is_down, "focus loss must clear all held inputs")

	st_burst: r2d.App_State
	r2d.init_app_state(&st_burst, 0)
	defer r2d.destroy_app_state(&st_burst)
	st_burst.frame_count = 0
	r2d.update_simulation(&st_burst, dt)
	testing.expect(t, st_burst.input.burst_timer == r2d.DEFAULT_BURST_SEC, "frame 0 init must not consume burst timer")
	st_burst.frame_count = 1
	r2d.update_simulation(&st_burst, 0.10)
	testing.expectf(t, abs(st_burst.input.burst_timer - (r2d.DEFAULT_BURST_SEC - 0.10)) < 1e-4, "burst timer must advance by dt")

	st_drag: r2d.App_State
	r2d.init_app_state(&st_drag, 0)
	defer r2d.destroy_app_state(&st_drag)
	st_drag.cursor.drag_accum = {0.02, -0.01}
	r2d.update_simulation(&st_drag, dt)
	testing.expect(t, st_drag.cursor.vel.x > 0.3 && st_drag.cursor.vel.y < -0.1, "accumulated mouse drag must drive fluid cursor velocity")
	testing.expect(t, st_drag.cursor.drag_accum == {0.0, 0.0}, "drag_accum must reset after consumption")

	dummy_atlas := r2d.Sprite_Atlas{rects = rects}
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	base_sprites := len(st.batch_sprites)
	base_lights := len(st.batch_lights)
	testing.expect(t, base_sprites > 200 && base_sprites <= r2d.MAX_SPRITES, "Room 0 should emit full tilemap + entity sprite batch")
	testing.expect(t, base_lights == 6, "Room 0 should emit 6 lights (lantern, crystal, 3 fireflies, player)")
	testing.expect(t, len(st.batch_pools) == 1, "Room 0 should emit 1 water pool")

	st.config.stress_mode = true
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	testing.expect(t, len(st.batch_lights) == base_lights + 64, "stress mode must add 64 dynamic lights")
	testing.expect(t, len(st.batch_sprites) >= base_sprites + 64, "stress mode must add stress sprites")

	r2d.switch_room(&st, nil, 1)
	testing.expect(t, len(st.world.water_pools) == 2, "Room 1 must define 2 distinct water pools")
	in_upper, upper_y := r2d.world_point_in_water(&st.world, {0.20, 0.41})
	testing.expectf(t, in_upper && abs(upper_y - 0.37) < 1e-4, "upper pool containment failed: in=%v y=%v", in_upper, upper_y)
	in_lower, lower_y := r2d.world_point_in_water(&st.world, {0.65, 0.85})
	testing.expectf(t, in_lower && abs(lower_y - 0.78) < 1e-4, "lower pool containment failed: in=%v y=%v", in_lower, lower_y)
	in_air, _ := r2d.world_point_in_water(&st.world, {0.20, 0.85})
	testing.expect(t, !in_air, "left area below upper pool must not be water in Room 1")

	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	testing.expect(t, len(st.batch_pools) == 2, "Room 1 batch must emit 2 water pools")
	testing.expect(t, len(st.batch_lights) >= 70 && len(st.batch_lights) <= r2d.MAX_LIGHTS, "Room 1 stress batch should emit 70+ lights within MAX_LIGHTS")

	st.config.stress_shadowed = true
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	shadowed_count := 0
	for l in st.batch_lights {
		if .Casts_Shadow in l.flags {
			shadowed_count += 1
		}
	}
	testing.expectf(t, shadowed_count >= 68, "stress_shadowed must enable Casts_Shadow on stress lights (got %d)", shadowed_count)

	testing.expect(t, size_of(r2d.Sprite_Instance) == 96, "Sprite_Instance must be 96 bytes (6 vec4s)")
	testing.expect(t, size_of(r2d.Light_2D) == 80, "Light_2D must be 80 bytes (5 vec4s)")
	testing.expect(t, size_of(r2d.Fluid_Impulse) == 64, "Fluid_Impulse must be 64 bytes (4 vec4s)")
	st.config.stress_mode = false
	st.config.stress_shadowed = false
	r2d.switch_room(&st, nil, 2)
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	has_point, has_spot, has_capsule, has_translucent := false, false, false, false
	for l in st.batch_lights {
		switch l.kind {
		case .Point:   has_point = true
		case .Spot:    has_spot = true
		case .Capsule: has_capsule = true
		}
	}
	for sp in st.batch_sprites {
		if .Translucent_Caster in sp.flags {
			has_translucent = true
		}
	}
	testing.expect(t, has_point && has_spot && has_capsule, "Room 2 must emit Point, Spot, and Capsule lights")
	testing.expect(t, has_translucent, "Room 2 must emit Translucent_Caster stained-glass sprites")

	prev_end := f32(0.0)
	for c in u32(0) ..< u32(r2d.RC_CASCADES) {
		adim := u32(2) << c
		testing.expectf(t, (u32(r2d.RC_ATLAS_W) % adim) == 0 && (u32(r2d.RC_ATLAS_H) % adim) == 0, "RC atlas must divide evenly by cascade %d angle_dim %d", c, adim)
		ts, te := r2d.rc_cascade_interval(c)
		testing.expectf(t, te > ts, "RC cascade %d interval must be positive: [%v, %v]", c, ts, te)
		if c > 0 {
			testing.expectf(t, abs(ts - prev_end) < 1e-4, "RC cascade %d must be contiguous with previous end %v (got %v)", c, prev_end, ts)
		}
		prev_end = te
	}
	testing.expectf(t, prev_end > 368.0, "top RC cascade must exceed 320x180 diagonal (got %v)", prev_end)
}

@(test)
test_render2d_darkwood_room_invariants :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		testing.expectf(t, len(track.allocation_map) == 0, "memory leak detected: %d", len(track.allocation_map))
		testing.expectf(t, len(track.bad_free_array) == 0, "bad free detected: %d", len(track.bad_free_array))
		mem.tracking_allocator_destroy(&track)
	}

	px, rects := r2d.bake_atlas_pixels()
	defer r2d.destroy_atlas_pixels(&px)
	testing.expect(t, rects[.Dw_Stranger].px_size == {14, 14}, "Dw_Stranger rect must be 14x14")
	testing.expect(t, rects[.Dw_Tree_Canopy].px_size == {28, 28}, "Dw_Tree_Canopy rect must be 28x28")
	testing.expect(t, rects[.Dw_Door].px_size == {16, 6}, "Dw_Door rect must be 16x6")

	st: r2d.App_State
	r2d.init_app_state(&st, r2d.DARKWOOD_ROOM_ID)
	defer r2d.destroy_app_state(&st)

	testing.expect(t, st.world.is_top_down, "Room 3 must be top-down")
	testing.expect(t, st.config.lighting_mode == .Generic_Raymarch, "Room 3 preset must default to Generic_Raymarch")
	testing.expect(t, !st.config.enable_crt && st.config.enable_vision_cone && st.config.enable_film_grain, "Room 3 preset must enable vision cone + film grain with CRT off")

	dt := f32(1.0 / 60.0)
	start_pos := st.player.pos
	for _ in 0 ..< 20 {
		r2d.update_simulation(&st, dt)
	}
	testing.expectf(t, abs(st.player.pos.y - start_pos.y) < 1e-4, "top-down player must not fall under gravity (start=%v got=%v)", start_pos.y, st.player.pos.y)

	st.input.right = true
	st.input.down = true
	for _ in 0 ..< 15 {
		r2d.update_simulation(&st, dt)
	}
	st.input.right = false
	st.input.down = false
	testing.expect(t, st.player.pos.x > start_pos.x + 0.01 && st.player.pos.y > start_pos.y + 0.01, "8-way top-down movement must move diagonally")

	testing.expect(t, !r2d.tilemap_is_solid(&st.world.tilemap, r2d.DARKWOOD_DOOR_TX, r2d.DARKWOOD_DOOR_TY0), "open cabin door must leave doorway unblocked")
	st.player.pos = r2d.DARKWOOD_DOOR_UV
	r2d.darkwood_interact(&st)
	testing.expect(t, !st.darkwood.door_open, "interacting near door must close it")
	testing.expect(t, r2d.tilemap_is_solid(&st.world.tilemap, r2d.DARKWOOD_DOOR_TX, r2d.DARKWOOD_DOOR_TY0), "closed cabin door must mark doorway solid")

	dummy_atlas := r2d.Sprite_Atlas{rects = rects}
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	lights_gen_on := len(st.batch_lights)
	has_canopy, has_puddle := false, false
	for sp in st.batch_sprites {
		if .Wind_Canopy in sp.flags && .Translucent_Caster in sp.flags {
			has_canopy = true
		}
	}
	for wp in st.batch_pools {
		if wp.params.w > 0.5 {
			has_puddle = true
		}
	}
	testing.expect(t, has_canopy, "Room 3 must emit wind-swaying translucent tree canopies")
	testing.expect(t, has_puddle, "Room 3 must emit top-down oval rain puddles")

	st.player.pos = r2d.DARKWOOD_GEN_UV
	r2d.darkwood_interact(&st)
	testing.expect(t, !st.darkwood.generator_on, "interacting near generator must toggle it off")
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	testing.expect(t, len(st.batch_lights) < lights_gen_on, "turning generator off must reduce active cabin lights")

	before_flares := len(st.batch_lights)
	r2d.darkwood_throw_flare(&st, {0.65, 0.50})
	r2d.build_frame_batches(&st.world, &st, &dummy_atlas, &st.batch_sprites, &st.batch_lights, &st.batch_impulses, &st.batch_pools)
	testing.expect(t, len(st.batch_lights) == before_flares + 1, "throwing a flare must emit a new shadow-casting flare light")

	st.darkwood.light_mode = .Flashlight
	st.player.pos = {0.68, 0.52}
	st.darkwood.aim_dir = {1.0, 0.0}
	st.darkwood.has_manual_aim = true
	st.cursor.uv = {0.92, 0.52}
	st.darkwood.savages[0].pos = {0.82, 0.52}
	st.darkwood.savages[0].flee_timer = 0.0
	r2d.update_simulation(&st, dt)
	testing.expect(t, st.darkwood.savages[0].flee_timer > 0.5, "Savage caught in flashlight beam must enter flee state")

	r2d.switch_room(&st, nil, 0)
	testing.expect(t, !st.world.is_top_down && st.config.enable_crt && !st.config.enable_vision_cone && !st.config.enable_film_grain, "switching back to Room 0 must restore classic pixel-art preset")
}

@(test)
test_render2d_fixed_timestep_invariance :: proc(t: ^testing.T) {
	run_at_hz :: proc(hz: int, seconds: f32) -> (time_out: f32, pos_out: [2]f32) {
		st: r2d.App_State
		r2d.init_app_state(&st, 0)
		defer r2d.destroy_app_state(&st)
		st.input.key_d = true
		r2d.sync_input_axes(&st.input)
		frame_dt := f32(1.0) / f32(hz)
		total_frames := int(f32(hz) * seconds)
		for _ in 0 ..< total_frames {
			_ = r2d.step_simulation_fixed(&st, frame_dt)
		}
		return st.time, st.player.pos
	}

	t60, p60 := run_at_hz(60, 1.0)
	t144, p144 := run_at_hz(144, 1.0)
	t20, p20 := run_at_hz(20, 1.0)
	t12, p12 := run_at_hz(12, 1.0)

	testing.expect(t, abs(t144 - t60) <= r2d.SIM_FIXED_DT + 0.001, "144Hz simulation time must match 60Hz within one fixed tick")
	testing.expect(t, abs(t20 - t60) <= r2d.SIM_FIXED_DT + 0.001, "20Hz simulation time must match 60Hz within one fixed tick")
	testing.expect(t, abs(t12 - t60) <= r2d.SIM_FIXED_DT + 0.001, "12Hz simulation time must match 60Hz without slow-motion")
	testing.expect(t, abs(p144.x - p60.x) < 0.015, "144Hz player displacement must match 60Hz")
	testing.expect(t, abs(p20.x - p60.x) < 0.015, "20Hz player displacement must match 60Hz")
	testing.expect(t, abs(p12.x - p60.x) < 0.015, "12Hz player displacement must match 60Hz")
}
