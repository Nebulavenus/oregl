package render2d

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strconv"
import "core:strings"

Player_State :: struct {
	pos:       [2]f32,
	vel:       [2]f32,
	facing:    f32,
	squish:    f32,
	on_ground: bool,
}

Cursor_State :: struct {
	uv:         [2]f32,
	prev_uv:    [2]f32,
	vel:        [2]f32,
	drag_accum: [2]f32,
	is_down:    bool,
	drag_dist:  f32,
}

Input_State :: struct {
	left:        bool,
	right:       bool,
	jump:        bool,
	down:        bool,
	sprint:      bool,
	key_a:       bool,
	key_left:    bool,
	key_d:       bool,
	key_right:   bool,
	key_w:       bool,
	key_up:      bool,
	key_s:       bool,
	key_down:    bool,
	key_space:   bool,
	key_shift:   bool,
	burst_timer: f32,
}

DEFAULT_BURST_SEC :: f32(0.20)
BUTTON_BURST_SEC  :: f32(0.24)

Render_Config :: struct {
	inspect_pass:        Inspect_Pass,
	lighting_mode:       Lighting_Mode,
	room_id:             int,
	stress_mode:         bool,
	stress_shadowed:     bool,
	vsync:               bool,
	enable_fluid:        bool,
	enable_shadows:      bool,
	enable_water:        bool,
	enable_bloom:        bool,
	enable_normals:      bool,
	enable_dither:       bool,
	enable_crt:          bool,
	enable_vision_cone:  bool,
	enable_film_grain:   bool,
	bloom_intensity:     f32,
	ambient_darkness:    f32,
	crt_strength:        f32,
	smoke_dissipation:   f32,
	sdf_softness:        f32,
	sdf_ao_strength:     f32,
	rc_emissive_boost:   f32,
	rc_bounce:           f32,
	rc_bilinear_fix:     bool,
	generic_softness:    f32,
	generic_absorption:  f32,
	generic_step_px:     f32,
	vision_cone_deg:     f32,
	fog_dim:             f32,
	film_grain_strength: f32,
}

App_State :: struct {
	world:           World_State,
	darkwood:        Darkwood_State,
	camera_px:       [2]f32,
	ping_idx:        int,
	time:            f32,
	sim_accum:       f32,
	frame_count:     u32,
	player:          Player_State,
	lantern:         [2]f32,
	cursor:          Cursor_State,
	input:           Input_State,
	config:          Render_Config,
	show_hud:        bool,
	batch_sprites:   [dynamic]Sprite_Instance,
	batch_lights:    [dynamic]Light_2D,
	batch_impulses:  [dynamic]Fluid_Impulse,
	batch_pools:     [dynamic]Water_Pool,
	last_sprites:    int,
	last_lights:     int,
	last_impulses:   int,
	last_pools:      int,
	last_pass_count: int,
	trace_lines:     [36][96]u8,
	trace_lens:      [36]int,
	trace_count:     int,
}

sync_input_axes :: proc(inp: ^Input_State) {
	inp.left = inp.key_a || inp.key_left
	inp.right = inp.key_d || inp.key_right
	inp.jump = inp.key_w || inp.key_up || inp.key_space
	inp.down = inp.key_s || inp.key_down
	inp.sprint = inp.key_shift
}

clear_held_inputs :: proc(state: ^App_State) {
	state.input.key_a = false
	state.input.key_left = false
	state.input.key_d = false
	state.input.key_right = false
	state.input.key_w = false
	state.input.key_up = false
	state.input.key_s = false
	state.input.key_down = false
	state.input.key_space = false
	state.input.key_shift = false
	sync_input_axes(&state.input)
	state.cursor.is_down = false
	state.cursor.drag_accum = {0.0, 0.0}
}

default_render_config :: proc() -> Render_Config {
	return Render_Config{
		inspect_pass        = .Final_CRT,
		lighting_mode       = .Raymarch_28,
		room_id             = 0,
		stress_mode         = false,
		stress_shadowed     = false,
		vsync               = true,
		enable_fluid        = true,
		enable_shadows      = true,
		enable_water        = true,
		enable_bloom        = true,
		enable_normals      = true,
		enable_dither       = true,
		enable_crt          = true,
		enable_vision_cone  = false,
		enable_film_grain   = false,
		bloom_intensity     = 0.85,
		ambient_darkness    = 0.12,
		crt_strength        = 0.42,
		smoke_dissipation   = 0.985,
		sdf_softness        = 10.0,
		sdf_ao_strength     = 0.45,
		rc_emissive_boost   = 12.0,
		rc_bounce           = 0.55,
		rc_bilinear_fix     = false,
		generic_softness    = 0.065,
		generic_absorption  = 0.24,
		generic_step_px     = 1.75,
		vision_cone_deg     = 96.0,
		fog_dim             = 0.34,
		film_grain_strength = 0.026,
	}
}

apply_room_preset :: proc(cfg: ^Render_Config, room_id: int) {
	if room_id == DARKWOOD_ROOM_ID {
		cfg.lighting_mode = .Generic_Raymarch
		cfg.enable_crt = false
		cfg.enable_dither = false
		cfg.enable_vision_cone = true
		cfg.enable_film_grain = true
		cfg.ambient_darkness = 0.08
		cfg.bloom_intensity = 0.76
		cfg.fog_dim = 0.34
	} else {
		cfg.enable_crt = true
		cfg.enable_dither = true
		cfg.enable_vision_cone = false
		cfg.enable_film_grain = false
		cfg.ambient_darkness = 0.12
		cfg.bloom_intensity = 0.85
	}
}

init_app_state :: proc(state: ^App_State, room_id := 0, allocator := context.allocator) {
	state.config = default_render_config()
	state.config.room_id = clamp(room_id, 0, ROOM_COUNT - 1)
	apply_room_preset(&state.config, state.config.room_id)
	state.show_hud = true
	state.cursor = Cursor_State{
		uv      = {0.5, 0.5},
		prev_uv = {0.5, 0.5},
	}
	load_room(&state.world, state.config.room_id, &state.darkwood, allocator)
	state.player = Player_State{
		pos    = state.world.spawn_uv,
		facing = 1.0,
	}
	state.lantern = state.world.lantern_uv
	state.input = Input_State{
		burst_timer = DEFAULT_BURST_SEC,
	}
	reserve(&state.batch_sprites, 1024)
	reserve(&state.batch_lights, 128)
	reserve(&state.batch_impulses, 16)
	reserve(&state.batch_pools, 4)
}

destroy_app_state :: proc(state: ^App_State) {
	destroy_world(&state.world)
	delete(state.batch_sprites)
	delete(state.batch_lights)
	delete(state.batch_impulses)
	delete(state.batch_pools)
	state^ = {}
}

switch_room :: proc(state: ^App_State, eng: ^Engine, room_id: int) {
	rid := clamp(room_id, 0, ROOM_COUNT - 1)
	state.config.room_id = rid
	apply_room_preset(&state.config, rid)
	load_room(&state.world, rid, &state.darkwood)
	state.player = Player_State{
		pos    = state.world.spawn_uv,
		facing = 1.0,
	}
	state.lantern = state.world.lantern_uv
	state.cursor.vel = {0.0, 0.0}
	state.cursor.drag_accum = {0.0, 0.0}
	state.cursor.is_down = false
	state.ping_idx = 0
	state.sim_accum = 0.0
	state.frame_count = 0
	state.input.burst_timer = DEFAULT_BURST_SEC
	if eng != nil {
		engine_clear_state_textures(eng)
	}
}

reset_app_state :: proc(state: ^App_State, eng: ^Engine) {
	rid := state.config.room_id
	show_hud := state.show_hud
	state.config = default_render_config()
	state.config.room_id = rid
	state.show_hud = show_hud
	state.time = 0.0
	state.sim_accum = 0.0
	clear_held_inputs(state)
	switch_room(state, eng, rid)
}

config_to_flags :: proc(cfg: Render_Config) -> Render_Flags {
	flags: Render_Flags
	if cfg.enable_fluid { flags += {.Fluid} }
	if cfg.enable_shadows { flags += {.Shadows} }
	if cfg.enable_water { flags += {.Water} }
	if cfg.enable_bloom { flags += {.Bloom} }
	if cfg.enable_normals { flags += {.Normals} }
	if cfg.enable_dither { flags += {.Dither} }
	if cfg.enable_crt { flags += {.CRT} }
	if cfg.enable_vision_cone { flags += {.Vision_Cone} }
	if cfg.enable_film_grain { flags += {.Film_Grain} }
	return flags
}

update_simulation :: proc(state: ^App_State, dt: f32) {
	state.time += dt

	damp := math.pow(f32(0.08), dt)
	state.cursor.vel *= damp
	if state.cursor.drag_accum.x != 0.0 || state.cursor.drag_accum.y != 0.0 {
		scale := f32(0.40) / max(dt, f32(1.0 / 240.0))
		state.cursor.vel = {
			clamp(state.cursor.drag_accum.x * scale, f32(-1.0), f32(1.0)),
			clamp(state.cursor.drag_accum.y * scale, f32(-1.0), f32(1.0)),
		}
		state.cursor.drag_accum = {0.0, 0.0}
	}
	if state.frame_count > 0 && state.input.burst_timer > 0.0 {
		state.input.burst_timer = max(f32(0.0), state.input.burst_timer - dt)
	}

	if state.world.is_top_down {
		update_darkwood_simulation(state, dt)
		return
	}

	p := &state.player
	tm := &state.world.tilemap
	inp := state.input
	move_speed := f32(0.28)
	in_water, _ := world_point_in_water(&state.world, p.pos)

	target_vx := f32(0.0)
	if inp.left {
		target_vx -= move_speed
		p.facing = -1.0
	}
	if inp.right {
		target_vx += move_speed
		p.facing = 1.0
	}
	p.vel.x = linalg.lerp(p.vel.x, target_vx, 1.0 - math.exp(-dt * (in_water ? f32(6.0) : f32(14.0))))

	if in_water {
		p.vel.y += 0.25 * dt
		p.vel.y *= math.pow(f32(0.18), dt)
		if inp.jump {
			if p.vel.y > -0.20 {
				p.squish = max(p.squish, f32(0.30))
			}
			p.vel.y = -0.34
		}
	} else {
		p.vel.y += 1.45 * dt
		if inp.jump && p.on_ground {
			p.vel.y = -0.56
			p.on_ground = false
			p.squish = 0.55
		}
	}

	half_w := f32(4.5) / f32(INTERNAL_W)
	half_h := f32(4.5) / f32(INTERNAL_H)
	if p.vel.x != 0.0 {
		next_x := clamp(p.pos.x + p.vel.x * dt, f32(0.06), f32(0.94))
		moving_right := p.vel.x > 0.0
		check_x := next_x + (moving_right ? half_w : -half_w)
		if !tilemap_is_solid_uv(tm, check_x, p.pos.y - half_h * 0.5) && !tilemap_is_solid_uv(tm, check_x, p.pos.y + half_h * 0.5) {
			p.pos.x = next_x
		} else {
			tile_col := math.floor((check_x * f32(INTERNAL_W)) / f32(TILE_SIZE))
			if moving_right {
				p.pos.x = (tile_col * f32(TILE_SIZE)) / f32(INTERNAL_W) - half_w - 0.0005
			} else {
				p.pos.x = ((tile_col + 1.0) * f32(TILE_SIZE)) / f32(INTERNAL_W) + half_w + 0.0005
			}
			p.vel.x = 0.0
		}
	}

	was_grounded := p.on_ground
	p.on_ground = false
	next_y := clamp(p.pos.y + p.vel.y * dt, f32(0.08), f32(0.92))
	if p.vel.y >= 0 {
		foot_y := next_y + half_h
		if tilemap_is_solid_uv(tm, p.pos.x - half_w * 0.6, foot_y) || tilemap_is_solid_uv(tm, p.pos.x + half_w * 0.6, foot_y) {
			tile_row := math.floor((foot_y * f32(INTERNAL_H)) / f32(TILE_SIZE))
			p.pos.y = (tile_row * f32(TILE_SIZE)) / f32(INTERNAL_H) - half_h - 0.001
			if !was_grounded && p.vel.y > 0.25 {
				p.squish = -0.45
			}
			p.vel.y = 0.0
			p.on_ground = true
		} else {
			p.pos.y = next_y
		}
	} else {
		head_y := next_y - half_h
		if tilemap_is_solid_uv(tm, p.pos.x - half_w * 0.6, head_y) || tilemap_is_solid_uv(tm, p.pos.x + half_w * 0.6, head_y) {
			tile_row := math.floor((head_y * f32(INTERNAL_H)) / f32(TILE_SIZE))
			p.pos.y = ((tile_row + 1.0) * f32(TILE_SIZE)) / f32(INTERNAL_H) + half_h + 0.001
			p.vel.y = 0.0
		} else {
			p.pos.y = next_y
		}
	}

	p.squish = linalg.lerp(p.squish, f32(0.0), 1.0 - math.exp(-dt * 11.0))
}

step_simulation_fixed :: proc(state: ^App_State, raw_dt: f32) -> int {
	clamped_dt := clamp(raw_dt, f32(0.0), MAX_FRAME_DT)
	state.sim_accum = min(state.sim_accum + clamped_dt, SIM_FIXED_DT * f32(MAX_SIM_STEPS))
	steps := 0
	for state.sim_accum >= SIM_FIXED_DT && steps < MAX_SIM_STEPS {
		update_simulation(state, SIM_FIXED_DT)
		state.sim_accum -= SIM_FIXED_DT
		steps += 1
	}
	return steps
}

push_trace_line :: proc(state: ^App_State, format: string, args: ..any) {
	if state.trace_count >= len(state.trace_lines) {
		return
	}
	idx := state.trace_count
	s := fmt.bprintf(state.trace_lines[idx][:], format, ..args)
	state.trace_lens[idx] = len(s)
	state.trace_count += 1
}

parse_pass_name :: proc(v: string) -> Inspect_Pass {
	if n, ok := strconv.parse_int(v); ok && n >= 0 && n <= int(Inspect_Pass.Final_CRT) {
		return Inspect_Pass(n)
	}
	switch v {
	case "fluid_vel":            return .Fluid_Velocity
	case "fluid_den":            return .Fluid_Density
	case "albedo":               return .Scene_Albedo
	case "emissive":             return .Scene_Emissive
	case "normal":               return .Scene_Normal
	case "occluder":             return .Scene_Occluder
	case "shadow", "shadow_map": return .Shadow_Map
	case "jfa", "jfa_sdf":       return .JFA_SDF
	case "lighting":             return .Lighting_2D
	case "composite":            return .Lit_Composite
	case "water":                return .Water_Reflect
	case "bloom":                return .Bloom_Pyramid
	case:                        return .Final_CRT
	}
}

parse_lighting_mode :: proc(v: string) -> Lighting_Mode {
	if n, ok := strconv.parse_int(v); ok && n >= 0 && n <= int(Lighting_Mode.Generic_Raymarch) {
		return Lighting_Mode(n)
	}
	switch v {
	case "jfa", "sdf", "jfa_sdf":           return .JFA_SDF
	case "rc", "gi", "radiance":            return .Radiance_Cascades
	case "generic", "cone", "raymarch_gen": return .Generic_Raymarch
	case:                                   return .Raymarch_28
	}
}

apply_state_overrides :: proc(state: ^App_State, eng: ^Engine, overrides: []string) {
	cfg := &state.config
	for ov in overrides {
		eq := strings.index_byte(ov, '=')
		if eq <= 0 || eq + 1 >= len(ov) {
			continue
		}
		k := ov[:eq]
		v := ov[eq + 1:]
		b := v == "1" || v == "true"
		switch k {
		case "fluid":             cfg.enable_fluid = b
		case "shadows":           cfg.enable_shadows = b
		case "water":             cfg.enable_water = b
		case "bloom":             cfg.enable_bloom = b
		case "normals":           cfg.enable_normals = b
		case "dither":            cfg.enable_dither = b
		case "crt":               cfg.enable_crt = b
		case "vision":            cfg.enable_vision_cone = b
		case "grain":             cfg.enable_film_grain = b
		case "gen":               state.darkwood.generator_on = b
		case "door":
			state.darkwood.door_open = b
			state.darkwood.door_angle = b ? f32(-0.22) : f32(math.PI * 0.5)
			if state.world.is_top_down {
				darkwood_sync_door_tiles(&state.world, b)
			}
		case "flashlight":        state.darkwood.light_mode = b ? .Flashlight : .Off
		case "stress":            cfg.stress_mode = b
		case "stress_shadowed":   cfg.stress_shadowed = b
		case "vsync":             cfg.vsync = b
		case "lighting":          cfg.lighting_mode = parse_lighting_mode(v)
		case "room":
			if n, ok := strconv.parse_int(v); ok {
				switch_room(state, eng, n)
			}
		case "bloom_intensity":
			if f, ok := strconv.parse_f32(v); ok { cfg.bloom_intensity = clamp(f, 0.0, 2.0) }
		case "ambient":
			if f, ok := strconv.parse_f32(v); ok { cfg.ambient_darkness = clamp(f, 0.02, 0.60) }
		case "crt_strength":
			if f, ok := strconv.parse_f32(v); ok { cfg.crt_strength = clamp(f, 0.0, 1.0) }
		case "smoke_dissipation":
			if f, ok := strconv.parse_f32(v); ok { cfg.smoke_dissipation = clamp(f, 0.930, 0.996) }
		case "sdf_softness":
			if f, ok := strconv.parse_f32(v); ok { cfg.sdf_softness = clamp(f, 2.0, 32.0) }
		case "sdf_ao":
			if f, ok := strconv.parse_f32(v); ok { cfg.sdf_ao_strength = clamp(f, 0.0, 1.0) }
		case "rc_boost":
			if f, ok := strconv.parse_f32(v); ok { cfg.rc_emissive_boost = clamp(f, 1.0, 24.0) }
		case "rc_bounce":
			if f, ok := strconv.parse_f32(v); ok { cfg.rc_bounce = clamp(f, 0.0, 0.85) }
		case "rc_bilinear_fix":
			cfg.rc_bilinear_fix = b
		case "generic_softness":
			if f, ok := strconv.parse_f32(v); ok { cfg.generic_softness = clamp(f, 0.0, 0.35) }
		case "generic_absorption":
			if f, ok := strconv.parse_f32(v); ok { cfg.generic_absorption = clamp(f, 0.08, 0.65) }
		case "generic_step_px":
			if f, ok := strconv.parse_f32(v); ok { cfg.generic_step_px = clamp(f, 1.0, 4.0) }
		case "vision_deg":
			if f, ok := strconv.parse_f32(v); ok { cfg.vision_cone_deg = clamp(f, 35.0, 160.0) }
		case "fog_dim":
			if f, ok := strconv.parse_f32(v); ok { cfg.fog_dim = clamp(f, 0.04, 0.70) }
		case "grain_strength":
			if f, ok := strconv.parse_f32(v); ok { cfg.film_grain_strength = clamp(f, 0.0, 0.12) }
		case "burst":
			if f, ok := strconv.parse_f32(v); ok { state.input.burst_timer = max(f, f32(0.0)) }
		}
	}
}

handle_pointer_down :: proc(state: ^App_State, vp_uv: [2]f32) {
	if vp_uv.x >= 0.0 && vp_uv.x <= 1.0 && vp_uv.y >= 0.0 && vp_uv.y <= 1.0 {
		state.cursor.is_down = true
		state.cursor.uv = vp_uv
		state.cursor.prev_uv = vp_uv
		state.cursor.drag_dist = 0.0
		state.cursor.drag_accum = {0.0, 0.0}
	}
}

handle_pointer_move :: proc(state: ^App_State, vp_uv: [2]f32) {
	uv := [2]f32{clamp(vp_uv.x, f32(0.0), f32(1.0)), clamp(vp_uv.y, f32(0.0), f32(1.0))}
	dx := uv.x - state.cursor.uv.x
	dy := uv.y - state.cursor.uv.y
	state.cursor.prev_uv = state.cursor.uv
	state.cursor.uv = uv
	if state.world.is_top_down {
		state.darkwood.has_manual_aim = true
	}
	if state.cursor.is_down {
		state.cursor.drag_accum.x += dx
		state.cursor.drag_accum.y += dy
		state.cursor.drag_dist += math.hypot(dx, dy)
	}
}

handle_pointer_up :: proc(state: ^App_State) {
	if state.cursor.is_down && state.cursor.drag_dist < 0.025 {
		if state.world.is_top_down {
			darkwood_throw_flare(state, state.cursor.uv)
		} else {
			target := [2]f32{
				clamp(state.cursor.uv.x, f32(0.06), f32(0.94)),
				clamp(state.cursor.uv.y, f32(0.10), f32(0.76)),
			}
			if !tilemap_is_solid_uv(&state.world.tilemap, target.x, target.y) {
				state.lantern = target
			}
		}
	}
	state.cursor.is_down = false
}
