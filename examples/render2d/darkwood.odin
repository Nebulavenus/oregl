package render2d

import "core:math"
import "core:math/linalg"

DARKWOOD_ROOM_ID        :: 3
MAX_DARKWOOD_FLARES     :: 4
DARKWOOD_SAVAGE_COUNT   :: 3
DARKWOOD_TREE_COUNT     :: 11
DARKWOOD_FLARE_LIFETIME :: f32(22.0)

DARKWOOD_DOOR_TX        :: i32(20)
DARKWOOD_DOOR_TY0       :: i32(10)
DARKWOOD_DOOR_TY1       :: i32(11)
DARKWOOD_GEN_UV         :: [2]f32{0.215, 0.285}
DARKWOOD_DOOR_UV        :: [2]f32{0.515, 0.490}

Darkwood_Light_Mode :: enum {
	Flashlight,
	Torch,
	Off,
}

DARKWOOD_LIGHT_NAMES := [3]string{
	"Flashlight (Spot)",
	"Oil Torch (Aura)",
	"Off (Dark)",
}

Flare_Entity :: struct {
	pos:      [2]f32,
	vel:      [2]f32,
	life:     f32,
	max_life: f32,
	rot:      f32,
	active:   bool,
}

Savage_Entity :: struct {
	pos:         [2]f32,
	home_pos:    [2]f32,
	vel:         [2]f32,
	facing_rad:  f32,
	flee_timer:  f32,
	stalk_phase: f32,
}

Tree_Entity :: struct {
	pos_px:      [2]f32,
	trunk_size:  f32,
	canopy_size: f32,
	rot_rad:     f32,
	tint:        [3]f32,
}

Darkwood_State :: struct {
	aim_angle:      f32,
	aim_dir:        [2]f32,
	has_manual_aim: bool,
	generator_on:   bool,
	door_open:      bool,
	door_angle:     f32,
	light_mode:     Darkwood_Light_Mode,
	stamina:        f32,
	gen_puff_timer: f32,
	flares:         [MAX_DARKWOOD_FLARES]Flare_Entity,
	savages:        [DARKWOOD_SAVAGE_COUNT]Savage_Entity,
	trees:          [DARKWOOD_TREE_COUNT]Tree_Entity,
}

init_darkwood_state :: proc(dw: ^Darkwood_State) {
	dw^ = Darkwood_State{
		aim_angle      = -0.02,
		aim_dir        = {math.cos(f32(-0.02)), math.sin(f32(-0.02))},
		has_manual_aim = false,
		generator_on   = true,
		door_open      = true,
		door_angle     = -0.24,
		light_mode     = .Flashlight,
		stamina        = 1.0,
		gen_puff_timer = 0.0,
	}

	dw.flares[0] = Flare_Entity{
		pos      = {0.730, 0.445},
		vel      = {0.0, 0.0},
		life     = DARKWOOD_FLARE_LIFETIME,
		max_life = DARKWOOD_FLARE_LIFETIME,
		rot      = 0.52,
		active   = true,
	}

	dw.savages = [DARKWOOD_SAVAGE_COUNT]Savage_Entity{
		{
			pos         = {0.825, 0.495},
			home_pos    = {0.865, 0.505},
			facing_rad  = math.PI,
			stalk_phase = 0.0,
		},
		{
			pos         = {0.415, 0.110},
			home_pos    = {0.420, 0.090},
			facing_rad  = math.PI * 0.5,
			stalk_phase = 2.1,
		},
		{
			pos         = {0.390, 0.900},
			home_pos    = {0.380, 0.920},
			facing_rad  = -math.PI * 0.5,
			stalk_phase = 4.2,
		},
	}

	dw.trees = [DARKWOOD_TREE_COUNT]Tree_Entity{
		{{22, 24},  11, 30, 0.25, {0.92, 0.98, 0.88}},
		{{26, 86},  12, 32, 1.40, {0.86, 0.94, 0.84}},
		{{24, 152}, 11, 29, 2.55, {0.90, 0.96, 0.86}},
		{{82, 16},  10, 26, 0.80, {0.86, 0.94, 0.84}},
		{{174, 22}, 11, 28, 3.10, {0.92, 0.98, 0.88}},
		{{218, 48}, 12, 32, 0.55, {0.94, 1.00, 0.90}},
		{{282, 32}, 12, 34, 1.95, {0.88, 0.95, 0.86}},
		{{236, 126}, 12, 32, 2.25, {0.92, 0.98, 0.88}},
		{{290, 118}, 11, 30, 0.95, {0.88, 0.96, 0.84}},
		{{184, 152}, 11, 30, 1.75, {0.90, 0.96, 0.86}},
		{{78, 166}, 10, 26, 2.85, {0.86, 0.94, 0.84}},
	}
}

darkwood_is_window_tile :: proc(tx, ty: i32) -> bool {
	if ty == 4 && tx >= 12 && tx <= 14 {
		return true
	}
	if ty == 17 && tx >= 11 && tx <= 13 {
		return true
	}
	return false
}

darkwood_sync_door_tiles :: proc(world: ^World_State, door_open: bool) {
	solid := !door_open
	tilemap_set(&world.tilemap, DARKWOOD_DOOR_TX, DARKWOOD_DOOR_TY0, solid)
	tilemap_set(&world.tilemap, DARKWOOD_DOOR_TX, DARKWOOD_DOOR_TY1, solid)
}

darkwood_point_blocked :: proc(world: ^World_State, dw: ^Darkwood_State, uv: [2]f32, radius_px: f32) -> bool {
	res_w := f32(INTERNAL_W)
	res_h := f32(INTERNAL_H)
	px := uv.x * res_w
	py := uv.y * res_h

	offsets := [5][2]f32{
		{0, 0},
		{radius_px, 0},
		{-radius_px, 0},
		{0, radius_px},
		{0, -radius_px},
	}
	for off in offsets {
		sx := px + off.x
		sy := py + off.y
		tx := i32(math.floor(sx / f32(TILE_SIZE)))
		ty := i32(math.floor(sy / f32(TILE_SIZE)))
		if tilemap_is_solid(&world.tilemap, tx, ty) || darkwood_is_window_tile(tx, ty) {
			return true
		}
	}

	for tr in dw.trees {
		dx := px - tr.pos_px.x
		dy := py - tr.pos_px.y
		min_r := tr.trunk_size * 0.34 + radius_px
		if dx * dx + dy * dy < min_r * min_r {
			return true
		}
	}
	return false
}

load_darkwood_room :: proc(w: ^World_State, dw: ^Darkwood_State) {
	w.is_top_down = true
	tm := &w.tilemap

	for tx in i32(6) ..= 20 {
		if !darkwood_is_window_tile(tx, 4) {
			tilemap_set(tm, tx, 4, true)
		}
		if !darkwood_is_window_tile(tx, 17) {
			tilemap_set(tm, tx, 17, true)
		}
	}
	for ty in i32(4) ..= 17 {
		tilemap_set(tm, 6, ty, true)
		if ty != DARKWOOD_DOOR_TY0 && ty != DARKWOOD_DOOR_TY1 {
			tilemap_set(tm, 20, ty, true)
		}
	}
	for ty in i32(5) ..= 8 {
		tilemap_set(tm, 12, ty, true)
	}

	init_darkwood_state(dw)
	darkwood_sync_door_tiles(w, dw.door_open)

	append(&w.vents,
		Vent_Def{{0.66, 0.34}, {0.16, 0.24, 0.18}, 0.22},
		Vent_Def{{0.82, 0.72}, {0.14, 0.21, 0.16}, 0.24},
		Vent_Def{{0.12, 0.48}, {0.13, 0.19, 0.16}, 0.18},
	)

	append(&w.water_pools,
		Water_Pool_Def{
			rect_uv    = {0.62, 0.54, 0.76, 0.69},
			tint       = {0.26, 0.32, 0.28},
			refl_scale = 0.85,
			wave_amp   = 0.0024,
			caustic    = 0.0,
			shimmer    = 0.55,
			is_puddle  = true,
		},
		Water_Pool_Def{
			rect_uv    = {0.04, 0.68, 0.16, 0.84},
			tint       = {0.20, 0.28, 0.25},
			refl_scale = 0.78,
			wave_amp   = 0.0020,
			caustic    = 0.0,
			shimmer    = 0.45,
			is_puddle  = true,
		},
	)

	w.dust_count = 14
	w.spawn_uv = {0.435, 0.505}
	w.lantern_uv = {0.460, 0.580}
	w.burst_uv = {0.680, 0.480}
}

darkwood_interact :: proc(state: ^App_State) {
	dw := &state.darkwood
	p := state.player.pos
	aspect := [2]f32{f32(INTERNAL_W) / f32(INTERNAL_H), 1.0}
	d_door := linalg.length((p - DARKWOOD_DOOR_UV) * aspect)
	d_gen := linalg.length((p - DARKWOOD_GEN_UV) * aspect)
	if d_gen <= d_door && d_gen < 0.32 {
		dw.generator_on = !dw.generator_on
	} else {
		dw.door_open = !dw.door_open
		darkwood_sync_door_tiles(&state.world, dw.door_open)
	}
}

darkwood_toggle_light :: proc(state: ^App_State) {
	dw := &state.darkwood
	dw.light_mode = Darkwood_Light_Mode((int(dw.light_mode) + 1) % len(DARKWOOD_LIGHT_NAMES))
}

darkwood_throw_flare :: proc(state: ^App_State, target_uv: [2]f32) {
	dw := &state.darkwood
	slot := -1
	min_life := f32(1e9)
	for i in 0 ..< MAX_DARKWOOD_FLARES {
		if !dw.flares[i].active {
			slot = i
			break
		}
		if dw.flares[i].life < min_life {
			min_life = dw.flares[i].life
			slot = i
		}
	}
	if slot < 0 {
		slot = 0
	}

	delta := target_uv - state.player.pos
	dist := linalg.length(delta)
	dir := dist > 0.001 ? delta / dist : dw.aim_dir
	speed := clamp(dist * 1.65, f32(0.18), f32(0.55))

	dw.flares[slot] = Flare_Entity{
		pos      = state.player.pos + dir * 0.028,
		vel      = dir * speed,
		life     = DARKWOOD_FLARE_LIFETIME,
		max_life = DARKWOOD_FLARE_LIFETIME,
		rot      = math.atan2(dir.y, dir.x) + 0.4,
		active   = true,
	}
}

update_darkwood_simulation :: proc(state: ^App_State, dt: f32) {
	dw := &state.darkwood
	p := &state.player
	inp := state.input

	move := [2]f32{0.0, 0.0}
	if inp.left { move.x -= 1.0 }
	if inp.right { move.x += 1.0 }
	if inp.jump { move.y -= 1.0 }
	if inp.down { move.y += 1.0 }

	moving := move.x != 0.0 || move.y != 0.0
	if moving {
		move = linalg.normalize(move)
	}

	sprinting := moving && inp.sprint && dw.stamina > 0.05
	if sprinting {
		dw.stamina = max(f32(0.0), dw.stamina - dt * 0.34)
	} else {
		dw.stamina = min(f32(1.0), dw.stamina + dt * 0.22)
	}

	speed := sprinting ? f32(0.24) : f32(0.155)
	aspect := f32(INTERNAL_W) / f32(INTERNAL_H)
	target_vel := [2]f32{move.x * speed / aspect, move.y * speed}
	p.vel = linalg.lerp(p.vel, target_vel, 1.0 - math.exp(-dt * 13.0))

	col_r := f32(4.2)
	next_x := clamp(p.pos.x + p.vel.x * dt, f32(0.03), f32(0.97))
	if !darkwood_point_blocked(&state.world, dw, {next_x, p.pos.y}, col_r) {
		p.pos.x = next_x
	} else {
		p.vel.x = 0.0
	}

	next_y := clamp(p.pos.y + p.vel.y * dt, f32(0.04), f32(0.96))
	if !darkwood_point_blocked(&state.world, dw, {p.pos.x, next_y}, col_r) {
		p.pos.y = next_y
	} else {
		p.vel.y = 0.0
	}

	if dw.has_manual_aim {
		ad := [2]f32{
			(state.cursor.uv.x - p.pos.x) * aspect,
			state.cursor.uv.y - p.pos.y,
		}
		if linalg.length(ad) > 0.004 {
			nd := linalg.normalize(ad)
			dw.aim_dir = linalg.normalize(linalg.lerp(dw.aim_dir, nd, 1.0 - math.exp(-dt * 18.0)))
			dw.aim_angle = math.atan2(dw.aim_dir.y, dw.aim_dir.x)
		}
	} else {
		sweep := f32(-0.02) + math.sin(state.time * 0.65) * 0.12
		dw.aim_angle = sweep
		dw.aim_dir = {math.cos(sweep), math.sin(sweep)}
	}

	target_door_ang := dw.door_open ? f32(-0.24) : f32(math.PI * 0.5)
	dw.door_angle = linalg.lerp(dw.door_angle, target_door_ang, 1.0 - math.exp(-dt * 10.0))
	darkwood_sync_door_tiles(&state.world, dw.door_open)

	if dw.generator_on {
		dw.gen_puff_timer += dt
	}

	flare_damp := math.pow(f32(0.06), dt)
	for i in 0 ..< MAX_DARKWOOD_FLARES {
		fl := &dw.flares[i]
		if !fl.active {
			continue
		}
		fl.life -= dt
		if fl.life <= 0.0 {
			fl.active = false
			continue
		}
		if linalg.length(fl.vel) > 0.004 {
			nx := clamp(fl.pos.x + fl.vel.x * dt, f32(0.04), f32(0.96))
			if !darkwood_point_blocked(&state.world, dw, {nx, fl.pos.y}, 2.5) {
				fl.pos.x = nx
			} else {
				fl.vel.x = -fl.vel.x * 0.45
			}
			ny := clamp(fl.pos.y + fl.vel.y * dt, f32(0.05), f32(0.95))
			if !darkwood_point_blocked(&state.world, dw, {fl.pos.x, ny}, 2.5) {
				fl.pos.y = ny
			} else {
				fl.vel.y = -fl.vel.y * 0.45
			}
			fl.rot += linalg.length(fl.vel) * dt * 8.0
			fl.vel *= flare_damp
		}
	}

	aspect_v := [2]f32{aspect, 1.0}
	for i in 0 ..< DARKWOOD_SAVAGE_COUNT {
		sv := &dw.savages[i]
		to_sv := (sv.pos - p.pos) * aspect_v
		dist_p := linalg.length(to_sv)
		dir_p := dist_p > 0.001 ? to_sv / dist_p : [2]f32{1.0, 0.0}

		in_flashlight := dw.light_mode == .Flashlight && dist_p < 0.78 && linalg.dot(dir_p, dw.aim_dir) > 0.72
		in_torch := dw.light_mode == .Torch && dist_p < 0.34
		near_flare := false
		flee_vec := dir_p
		for fl in dw.flares {
			if !fl.active {
				continue
			}
			df := (sv.pos - fl.pos) * aspect_v
			dl := linalg.length(df)
			if dl < 0.24 {
				near_flare = true
				if dl > 0.001 {
					flee_vec = df / dl
				}
			}
		}

		if in_flashlight || in_torch || near_flare {
			sv.flee_timer = max(sv.flee_timer, f32(1.4))
		} else if sv.flee_timer > 0.0 {
			sv.flee_timer = max(f32(0.0), sv.flee_timer - dt)
		}

		desired_vel := [2]f32{0.0, 0.0}
		if sv.flee_timer > 0.0 {
			to_home := (sv.home_pos - sv.pos) * aspect_v
			flee_dir := linalg.length(to_home) > 0.02 ? linalg.normalize(flee_vec * 0.65 + linalg.normalize(to_home) * 0.35) : flee_vec
			desired_vel = {flee_dir.x * 0.13 / aspect, flee_dir.y * 0.13}
		} else {
			orb := [2]f32{
				math.cos(state.time * 0.45 + sv.stalk_phase) * 0.045,
				math.sin(state.time * 0.60 + sv.stalk_phase) * 0.035,
			}
			stalk_target := linalg.lerp(sv.home_pos + orb, p.pos, f32(0.32))
			to_t := (stalk_target - sv.pos) * aspect_v
			if linalg.length(to_t) > 0.015 {
				nd := linalg.normalize(to_t)
				desired_vel = {nd.x * 0.045 / aspect, nd.y * 0.045}
			}
		}

		sv.vel = linalg.lerp(sv.vel, desired_vel, 1.0 - math.exp(-dt * 6.0))
		nx := clamp(sv.pos.x + sv.vel.x * dt, f32(0.04), f32(0.96))
		if !darkwood_point_blocked(&state.world, dw, {nx, sv.pos.y}, 4.0) {
			sv.pos.x = nx
		} else {
			sv.vel.x = 0.0
		}
		ny := clamp(sv.pos.y + sv.vel.y * dt, f32(0.05), f32(0.95))
		if !darkwood_point_blocked(&state.world, dw, {sv.pos.x, ny}, 4.0) {
			sv.pos.y = ny
		} else {
			sv.vel.y = 0.0
		}

		look := (p.pos - sv.pos) * aspect_v
		if linalg.length(look) > 0.002 {
			sv.facing_rad = math.atan2(look.y, look.x)
		}
	}
}

build_darkwood_batches :: proc(
	world:        ^World_State,
	state:        ^App_State,
	atlas:        ^Sprite_Atlas,
	out_sprites:  ^[dynamic]Sprite_Instance,
	out_lights:   ^[dynamic]Light_2D,
	out_impulses: ^[dynamic]Fluid_Impulse,
	out_pools:    ^[dynamic]Water_Pool,
) {
	dw := &state.darkwood
	t := state.time
	res_f := [2]f32{f32(INTERNAL_W), f32(INTERNAL_H)}

	push_sprite(
		out_sprites, atlas, .Dw_Forest_Floor,
		{0, 0}, res_f,
		{1, 1, 1}, 0.0, {0, 0, 0}, 0.0,
		{.Tile_UV, .No_Emissive},
		{res_f.x / 32.0, res_f.y / 32.0},
	)

	path_pts := [6][2]f32{
		{166, 80},
		{186, 82},
		{208, 84},
		{232, 80},
		{258, 86},
		{284, 82},
	}
	for pt, pi in path_pts {
		push_sprite(
			out_sprites, atlas, .Dw_Dirt_Path,
			pt, {22, 16},
			{0.92, 0.88, 0.82}, 0.0, {0, 0, 0}, 0.0,
			{.No_Emissive}, {1, 1}, 0,
			f32(pi) * 0.22 - 0.3,
		)
	}

	push_sprite(
		out_sprites, atlas, .Dw_Cabin_Planks,
		{56, 40}, {104, 96},
		{1, 1, 1}, 0.0, {0, 0, 0}, 0.0,
		{.Tile_UV, .No_Emissive},
		{104.0 / 32.0, 96.0 / 16.0},
	)

	push_sprite(
		out_sprites, atlas, .Dw_Rug,
		{110, 82}, {26, 18},
		{0.96, 0.92, 0.90}, 0.1, {0, 0, 0}, 0.0,
		{.No_Emissive},
	)

	push_sprite(
		out_sprites, atlas, .Dw_Bear_Trap,
		{174, 86}, {8, 8},
		{0.95, 0.92, 0.88}, 0.8, {0, 0, 0}, 0.0,
		{.No_Emissive},
	)

	gen_vib := dw.generator_on ? math.sin(t * 48.0) * 0.45 : f32(0.0)
	gen_emi := dw.generator_on ? [3]f32{1.0, 0.72, 0.25} : [3]f32{0.0, 0.0, 0.0}
	push_sprite(
		out_sprites, atlas, .Dw_Generator,
		{60 + gen_vib, 44}, {14, 12},
		{1, 1, 1}, 0.9, gen_emi, 0.0, {},
	)

	push_sprite(
		out_sprites, atlas, .Dw_Workbench,
		{122, 42}, {20, 10},
		{1, 1, 1}, 0.8, dw.generator_on ? [3]f32{0.95, 0.74, 0.36} : [3]f32{0.08, 0.06, 0.03}, 0.0, {},
	)

	oil_flicker := f32(0.88) + 0.10 * math.sin(t * 9.5) + 0.05 * math.cos(t * 17.3)
	push_sprite(
		out_sprites, atlas, .Dw_Table,
		{64, 114}, {16, 10},
		{1, 1, 1}, 0.8, {oil_flicker, oil_flicker * 0.82, oil_flicker * 0.42}, 0.0, {},
	)

	tm := &world.tilemap
	wall_occ := pack_sprite_occ(1.0, 0.72)
	for ty in i32(0) ..< tm.h {
		for tx in i32(0) ..< tm.w {
			if !tilemap_is_solid(tm, tx, ty) {
				continue
			}
			if tx == DARKWOOD_DOOR_TX && (ty == DARKWOOD_DOOR_TY0 || ty == DARKWOOD_DOOR_TY1) {
				continue
			}
			mask := tilemap_autotile_mask(tm, tx, ty)
			id := Sprite_ID(int(Sprite_ID.Dw_Wall_00) + int(mask))
			th := atlas_hash21(f32(tx) * 3.1, f32(ty) * 5.7)
			shade := 0.88 + 0.20 * th
			push_sprite(
				out_sprites, atlas, id,
				{f32(tx * TILE_SIZE), f32(ty * TILE_SIZE)},
				{f32(TILE_SIZE), f32(TILE_SIZE)},
				{shade, shade * 0.98, shade * 0.94}, 1.0, {0, 0, 0}, 0.0,
				{.Solid_Occluder, .No_Emissive}, {1, 1}, wall_occ,
			)
		}
	}

	slat_occ := pack_sprite_occ(0.98, 0.85)
	push_sprite(out_sprites, atlas, .Dw_Barred_Slat, {98, 34}, {6, 3}, {1, 1, 1}, 1.0, {0, 0, 0}, 0.0, {.Solid_Occluder, .No_Emissive}, {1, 1}, slat_occ, 0.06)
	push_sprite(out_sprites, atlas, .Dw_Barred_Slat, {111, 35}, {6, 3}, {1, 1, 1}, 1.0, {0, 0, 0}, 0.0, {.Solid_Occluder, .No_Emissive}, {1, 1}, slat_occ, -0.05)
	push_sprite(out_sprites, atlas, .Dw_Barred_Slat, {90, 138}, {6, 3}, {1, 1, 1}, 1.0, {0, 0, 0}, 0.0, {.Solid_Occluder, .No_Emissive}, {1, 1}, slat_occ, -0.05)
	push_sprite(out_sprites, atlas, .Dw_Barred_Slat, {103, 139}, {6, 3}, {1, 1, 1}, 1.0, {0, 0, 0}, 0.0, {.Solid_Occluder, .No_Emissive}, {1, 1}, slat_occ, 0.06)

	push_sprite(
		out_sprites, atlas, .Dw_Door,
		{163, 78}, {19, 6},
		{1, 1, 1}, 1.0, {0, 0, 0}, 0.0,
		{.Solid_Occluder, .No_Emissive}, {1, 1}, wall_occ,
		dw.door_angle, {0.08, 0.5},
	)

	if dw.generator_on {
		gf := f32(0.94) + 0.06 * math.sin(t * 17.0)
		push_sprite(
			out_sprites, atlas, .Firefly,
			{134, 70}, {4, 4},
			{1.0, 0.86, 0.52}, 1.0, {1.0 * gf, 0.72 * gf, 0.32 * gf}, 0.0, {},
		)
	}

	trunk_occ := pack_sprite_occ(1.0, 0.65)
	for tr in dw.trees {
		push_sprite(
			out_sprites, atlas, .Dw_Tree_Trunk,
			{tr.pos_px.x - tr.trunk_size * 0.5, tr.pos_px.y - tr.trunk_size * 0.5},
			{tr.trunk_size, tr.trunk_size},
			{0.92, 0.88, 0.82}, 1.0, {0, 0, 0}, 0.0,
			{.Solid_Occluder, .No_Emissive}, {1, 1}, trunk_occ,
			tr.rot_rad,
		)
	}

	for fl in dw.flares {
		if !fl.active {
			continue
		}
		fpx := fl.pos * res_f
		pulse := f32(0.86) + 0.14 * math.sin(t * 26.0 + fl.rot * 5.0)
		fade := saturate_f32(fl.life / 2.0)
		push_sprite(
			out_sprites, atlas, .Dw_Flare,
			{fpx.x - 3.0, fpx.y - 1.5}, {6.0, 3.0},
			{1.0, 0.85, 0.85}, 1.0, {1.4 * pulse * fade, 0.28 * pulse * fade, 0.16 * pulse * fade}, 0.0,
			{}, {1, 1}, 0, fl.rot,
		)
	}

	for sv in dw.savages {
		spx := sv.pos * res_f
		eye_pulse := f32(0.78) + 0.22 * math.sin(t * 3.8 + sv.stalk_phase)
		push_sprite(
			out_sprites, atlas, .Dw_Savage,
			{spx.x - 7.0, spx.y - 7.0}, {14.0, 14.0},
			{0.85, 0.82, 0.78}, 1.0, {eye_pulse, eye_pulse * 0.45, eye_pulse * 0.18}, 0.0,
			{}, {1, 1}, 0, sv.facing_rad,
		)
	}

	ppx := state.player.pos * res_f
	p_emi := [3]f32{0.0, 0.0, 0.0}
	if dw.light_mode == .Flashlight {
		p_emi = {1.0, 0.94, 0.82}
	} else if dw.light_mode == .Torch {
		p_emi = {1.0, 0.58, 0.22}
	}
	push_sprite(
		out_sprites, atlas, .Dw_Stranger,
		{ppx.x - 7.0, ppx.y - 7.0}, {14.0, 14.0},
		{1.0, 0.98, 0.94}, 1.0, p_emi, 0.0,
		{}, {1, 1}, 0, dw.aim_angle,
	)

	canopy_occ := pack_sprite_occ(0.60, 0.95)
	for tr in dw.trees {
		push_sprite(
			out_sprites, atlas, .Dw_Tree_Canopy,
			{tr.pos_px.x - tr.canopy_size * 0.5, tr.pos_px.y - tr.canopy_size * 0.5},
			{tr.canopy_size, tr.canopy_size},
			tr.tint, 0.95, {0, 0, 0}, 6.5,
			{.Translucent_Caster, .Wind_Canopy, .No_Emissive}, {1, 1}, canopy_occ,
			tr.rot_rad,
		)
	}

	total_dust := world.dust_count + (state.config.stress_mode ? 24 : 0)
	for d in 0 ..< total_dust {
		fd := f32(d)
		dx := math.mod(0.17 * fd + t * (0.008 + math.mod(fd, 5.0) * 0.002) + math.sin(t * 0.9 + fd) * 0.025, 1.0)
		if dx < 0 { dx += 1.0 }
		dy := math.mod(0.29 * fd + t * 0.006 + math.cos(t * 0.7 + fd * 1.9) * 0.025, 1.0)
		if dy < 0 { dy += 1.0 }
		push_sprite(
			out_sprites, atlas, .Dust_Mote,
			{math.floor(dx * res_f.x), math.floor(dy * res_f.y)}, {2, 2},
			{0.48, 0.58, 0.42}, 0.0, {0.14, 0.20, 0.12}, 0.0, {},
		)
	}

	if dw.light_mode == .Flashlight {
		aspect := f32(INTERNAL_W) / f32(INTERNAL_H)
		origin_uv := state.player.pos + [2]f32{dw.aim_dir.x * 0.024 / aspect, dw.aim_dir.y * 0.024}
		push_spot_light(
			out_lights,
			origin_uv, dw.aim_dir,
			0.90, 0.64,
			0.92, 2.35, {1.0, 0.93, 0.78}, 1.35,
			{.Casts_Shadow, .Use_Normals},
			0.62, 0.55, 22.0,
		)
		push_light(
			out_lights, state.player.pos, 0.15, 0.42,
			{0.82, 0.78, 0.68}, 2.1, {.Use_Normals},
			1.0, 0.15, 12.0,
		)
	} else if dw.light_mode == .Torch {
		tf := f32(0.90) + 0.10 * math.sin(t * 14.0) + 0.05 * math.cos(t * 23.0)
		push_light(
			out_lights, state.player.pos, 0.56, 1.65 * tf,
			{1.0, 0.56, 0.20}, 1.75, {.Casts_Shadow, .Use_Normals},
			1.15, 0.35, 16.0,
		)
	} else {
		push_light(
			out_lights, state.player.pos, 0.12, 0.24,
			{0.55, 0.64, 0.62}, 2.2, {.Use_Normals},
		)
	}

	if dw.generator_on {
		gen_flick := f32(0.94) + 0.06 * math.sin(t * 17.0) + 0.03 * math.cos(t * 31.0)
		push_light(
			out_lights, {0.425, 0.405}, 0.72, 1.95 * gen_flick,
			{1.0, 0.72, 0.34}, 1.55, {.Casts_Shadow, .Use_Normals},
			0.70, 0.42, 18.0,
		)
		push_light(
			out_lights, {0.355, 0.665}, 0.52, 1.30 * gen_flick,
			{1.0, 0.68, 0.30}, 1.75, {.Casts_Shadow, .Use_Normals},
			0.80, 0.28, 16.0,
		)
	}

	push_light(
		out_lights, {0.225, 0.660}, 0.34, 0.92 * oil_flicker,
		{1.0, 0.58, 0.22}, 1.9, {.Casts_Shadow, .Use_Normals},
		0.95, 0.24, 14.0,
	)

	for fl in dw.flares {
		if !fl.active {
			continue
		}
		fade := saturate_f32(fl.life / 2.0)
		ff := (f32(0.88) + 0.12 * math.sin(t * 27.0 + fl.rot * 7.0)) * fade
		push_light(
			out_lights, fl.pos, 0.64, 2.25 * ff,
			{1.0, 0.22, 0.16}, 1.55, {.Casts_Shadow, .Use_Normals},
			0.65, 0.52, 22.0,
		)
		push_impulse(
			out_impulses, .Ambient_Vent,
			fl.pos, 720.0, 0.38 * fade,
			{math.sin(t * 3.1 + fl.rot) * 0.22, -0.35}, 0.0, 0.0,
			{0.92, 0.20, 0.14},
		)
	}

	push_light(
		out_lights, {0.86, 0.16}, 1.15, 0.68,
		{0.38, 0.54, 0.50}, 1.55, {.Casts_Shadow, .Use_Normals},
		1.45, 0.24, 16.0,
	)
	push_light(
		out_lights, {0.10, 0.82}, 0.95, 0.52,
		{0.34, 0.50, 0.46}, 1.65, {.Use_Normals},
	)

	if state.config.stress_mode {
		stress_flags := state.config.stress_shadowed ? Light_Flags{.Casts_Shadow, .Use_Normals} : Light_Flags{.Use_Normals}
		for i in 0 ..< 64 {
			fi := f32(i)
			lx := 0.08 + math.mod(fi * 0.137 + t * 0.015, 0.84)
			ly := 0.08 + math.mod(fi * 0.223 + math.sin(t * 0.6 + fi) * 0.04, 0.84)
			push_light(
				out_lights, {lx, ly}, 0.14, 0.32,
				{0.55, 0.72, 0.38}, 2.2, stress_flags,
			)
		}
	}

	for vt in world.vents {
		push_impulse(
			out_impulses, .Ambient_Vent,
			vt.uv, 460.0, vt.rate,
			{math.sin(t * 0.9 + vt.uv.x * 11.0) * 0.18, math.cos(t * 0.7 + vt.uv.y * 9.0) * 0.14},
			0.0, 0.0, vt.color,
		)
	}

	if dw.generator_on {
		puff := f32(0.28) + 0.18 * math.sin(t * 9.0)
		push_impulse(
			out_impulses, .Ambient_Vent,
			{0.185, 0.265}, 900.0, puff,
			{-0.30, -0.22}, 0.0, 0.0,
			{0.34, 0.32, 0.26},
		)
	}

	for sv in dw.savages {
		push_impulse(
			out_impulses, .Velocity_Density,
			sv.pos, 950.0, 0.16,
			sv.vel * 2.5, 0.0, 0.0,
			{0.18, 0.24, 0.16},
		)
	}

	if state.cursor.is_down || linalg.length(state.cursor.vel) > 0.02 {
		push_impulse(
			out_impulses, .Velocity_Density,
			state.cursor.uv, 620.0, 0.42,
			state.cursor.vel * 1.4, 0.0, 0.0,
			{0.28, 0.36, 0.26},
		)
	}

	if state.input.burst_timer > 0.0 {
		push_impulse(
			out_impulses, .Vortex_Burst,
			world.burst_uv, 240.0, 0.75,
			{0.0, 0.0}, 1.35, 0.12,
			{0.34, 0.42, 0.30},
		)
	}

	for wp in world.water_pools {
		append(out_pools, Water_Pool{
			rect_uv   = wp.rect_uv,
			tint_refl = {wp.tint.r, wp.tint.g, wp.tint.b, wp.refl_scale},
			params    = {wp.wave_amp, wp.caustic, wp.shimmer, wp.is_puddle ? 1.0 : 0.0},
		})
	}
}

saturate_f32 :: proc(v: f32) -> f32 {
	return clamp(v, f32(0.0), f32(1.0))
}

bake_darkwood_atlas_pixels :: proc(px: ^Atlas_Pixels, rects: ^[Sprite_ID]Sprite_Rect) {
	atlas_set_rect(rects, .Dw_Forest_Floor, 0, 128, 32, 32)
	for ly in 0 ..< 32 {
		for lx in 0 ..< 32 {
			h1 := atlas_hash21(f32(lx), f32(ly))
			h2 := atlas_hash21(math.floor(f32(lx) * 0.5) + 17.0, math.floor(f32(ly) * 0.5) + 9.0)
			alb := [3]f32{0.088, 0.098, 0.074} + [3]f32{0.036, 0.038, 0.024} * h2
			nx := (h1 - 0.5) * 0.35
			ny := (h2 - 0.5) * 0.35
			if h1 > 0.84 {
				alb = {0.155, 0.135, 0.088}
				nx += 0.25
			} else if h1 < 0.14 && h2 > 0.45 {
				alb = {0.072, 0.122, 0.068}
				ny -= 0.20
			}
			root_wave := math.sin(f32(lx) * 0.35 + math.sin(f32(ly) * 0.25) * 2.0)
			if abs(root_wave) > 0.93 && (ly % 7) < 3 {
				alb *= 0.68
				ny += 0.35
			}
			atlas_put_px(px, lx, 128 + ly, alb, {0, 0, 0}, {nx, ny, 0.90}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Cabin_Planks, 40, 128, 32, 16)
	for ly in 0 ..< 16 {
		plank_row := ly / 4
		in_plank := ly % 4
		seam_x := (plank_row * 11 + 5) % 32
		for lx in 0 ..< 32 {
			grain := atlas_hash21(math.floor(f32(lx) * 0.25) + f32(plank_row) * 7.0, f32(ly) * 1.3)
			fine := atlas_hash21(f32(lx) + 31.0, f32(ly) + 13.0)
			alb := [3]f32{0.215, 0.162, 0.112} * (0.84 + 0.30 * grain)
			nx := f32(0.0)
			ny := (fine - 0.5) * 0.14
			if in_plank == 0 {
				alb *= 0.44
				ny = -0.58
			} else if in_plank == 3 {
				alb *= 0.86
				ny = 0.28
			}
			if lx == seam_x {
				alb *= 0.46
				nx = -0.52
			} else if (lx == (seam_x + 2) % 32 || lx == (seam_x + 30) % 32) && (in_plank == 1 || in_plank == 2) {
				alb *= 0.55
			}
			atlas_put_px(px, 40 + lx, 128 + ly, alb, {0, 0, 0}, {nx, ny, 0.86}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Rug, 80, 128, 24, 16)
	for ly in 0 ..< 16 {
		for lx in 0 ..< 24 {
			fringe := (lx == 0 || lx == 23) && ((ly & 1) == 1)
			if (lx == 0 || lx == 23) && !fringe {
				continue
			}
			h := atlas_hash21(f32(lx) + 4.0, f32(ly) + 21.0)
			alb := [3]f32{0.34, 0.125, 0.112} * (0.86 + 0.24 * h)
			if fringe {
				alb = {0.36, 0.30, 0.22}
			} else if lx == 2 || lx == 21 || ly == 1 || ly == 14 {
				alb = {0.36, 0.26, 0.15}
			} else if ((lx + ly) & 3) == 0 && lx > 4 && lx < 19 && ly > 3 && ly < 12 {
				alb = {0.26, 0.10, 0.09}
			}
			dx := f32(lx) - 14.5
			dy := f32(ly) - 9.0
			if dx * dx * 0.18 + dy * dy * 0.26 < 3.4 {
				alb = linalg.lerp(alb, [3]f32{0.14, 0.03, 0.03}, f32(0.72))
			}
			atlas_put_px(px, 80 + lx, 128 + ly, alb, {0, 0, 0}, {(h - 0.5) * 0.2, (h - 0.5) * 0.2, 0.95}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Dirt_Path, 112, 128, 16, 16)
	for ly in 0 ..< 16 {
		for lx in 0 ..< 16 {
			dx := (f32(lx) - 7.5) / 7.5
			dy := (f32(ly) - 7.5) / 7.5
			h := atlas_hash21(f32(lx) * 1.7 + 3.0, f32(ly) * 1.9 + 5.0)
			r := math.hypot(dx, dy) + (h - 0.5) * 0.24
			if r < 0.96 {
				alb := [3]f32{0.165, 0.140, 0.102} * (0.82 + 0.32 * h)
				atlas_put_px(px, 112 + lx, 128 + ly, alb, {0, 0, 0}, {(h - 0.5) * 0.35, (h - 0.5) * 0.35, 0.92}, 1.0)
			}
		}
	}

	for mask in 0 ..< 16 {
		id := Sprite_ID(int(Sprite_ID.Dw_Wall_00) + mask)
		ox := mask * 8
		oy := 168
		atlas_set_rect(rects, id, ox, oy, 8, 8)
		air_up := (mask & 1) != 0
		air_down := (mask & 2) != 0
		air_left := (mask & 4) != 0
		air_right := (mask & 8) != 0
		for ly in 0 ..< 8 {
			for lx in 0 ..< 8 {
				h := atlas_hash21(f32(lx + mask * 5), f32(ly + mask * 3))
				alb := [3]f32{0.125, 0.118, 0.105} * (0.85 + 0.28 * h)
				nx := f32(0.0)
				ny := f32(0.0)
				on_edge := false
				if air_up && ly <= 1 {
					ny -= 0.88
					on_edge = true
				}
				if air_down && ly >= 6 {
					ny += 0.88
					on_edge = true
				}
				if air_left && lx <= 1 {
					nx -= 0.88
					on_edge = true
				}
				if air_right && lx >= 6 {
					nx += 0.88
					on_edge = true
				}
				if on_edge {
					alb = [3]f32{0.255, 0.228, 0.188} * (0.88 + 0.22 * h)
				} else if lx == 3 || ly == 4 {
					alb *= 0.72
				}
				atlas_put_px(px, ox + lx, oy + ly, alb, {0, 0, 0}, {nx, ny, 0.55}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Barred_Slat, 136, 168, 8, 3)
	for ly in 0 ..< 3 {
		for lx in 0 ..< 8 {
			alb := [3]f32{0.34, 0.24, 0.15}
			if ly == 0 { alb *= 1.12 }
			if ly == 2 { alb *= 0.72 }
			if (lx == 1 || lx == 6) && ly == 1 {
				alb = {0.58, 0.58, 0.62}
			}
			atlas_put_px(px, 136 + lx, 168 + ly, alb, {0, 0, 0}, {0.0, (f32(ly) - 1.0) * 0.55, 0.82}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Door, 152, 168, 16, 6)
	for ly in 0 ..< 6 {
		for lx in 0 ..< 16 {
			h := atlas_hash21(f32(lx), f32(ly) + 9.0)
			alb := [3]f32{0.38, 0.25, 0.15} * (0.86 + 0.22 * h)
			if lx <= 2 {
				alb = {0.44, 0.46, 0.48}
			} else if lx >= 13 && (ly == 2 || ly == 3) {
				alb = {0.58, 0.54, 0.44}
			} else if ly == 0 || ly == 5 {
				alb *= 0.68
			}
			atlas_put_px(px, 152 + lx, 168 + ly, alb, {0, 0, 0}, {0.0, (f32(ly) - 2.5) * 0.35, 0.85}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Tree_Trunk, 176, 168, 12, 12)
	for ly in 0 ..< 12 {
		for lx in 0 ..< 12 {
			dx := f32(lx) - 5.5
			dy := f32(ly) - 5.5
			r := math.hypot(dx, dy)
			ang := math.atan2(dy, dx)
			root_r := 3.7 + max(f32(0.0), math.cos(ang * 4.0 + 0.5)) * 1.8
			if r <= root_r {
				h := atlas_hash21(f32(lx) + 7.0, f32(ly) + 19.0)
				alb := [3]f32{0.19, 0.14, 0.10} * (0.78 + 0.36 * h)
				if r < 2.2 {
					alb *= 0.76
				}
				atlas_put_px(px, 176 + lx, 168 + ly, alb, {0, 0, 0}, {dx / 5.5, dy / 5.5, 0.65}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Tree_Canopy, 0, 192, 28, 28)
	for ly in 0 ..< 28 {
		for lx in 0 ..< 28 {
			dx := f32(lx) - 13.5
			dy := f32(ly) - 13.5
			r := math.hypot(dx, dy)
			ang := math.atan2(dy, dx)
			bough := 9.2 + 2.8 * math.sin(ang * 7.0 + 0.4) + 1.6 * math.cos(ang * 13.0 - 0.9)
			h := atlas_hash21(f32(lx) * 1.3 + 2.0, f32(ly) * 1.7 + 11.0)
			if r <= bough && !(r > bough - 2.4 && h < 0.34) {
				frac := saturate_f32(r / 13.5)
				alb := linalg.lerp([3]f32{0.085, 0.145, 0.085}, [3]f32{0.195, 0.285, 0.155}, frac) * (0.84 + 0.32 * h)
				if h > 0.78 && frac > 0.35 {
					alb *= 1.28
				}
				atlas_put_px(px, lx, 192 + ly, alb, {0, 0, 0}, {dx / 13.0, dy / 13.0, 0.62}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Generator, 36, 192, 14, 12)
	for ly in 0 ..< 12 {
		for lx in 0 ..< 14 {
			if lx == 0 && (ly < 3 || ly > 8) { continue }
			if lx == 13 && (ly == 0 || ly == 11) { continue }
			h := atlas_hash21(f32(lx), f32(ly))
			alb := [3]f32{0.20, 0.24, 0.19} * (0.85 + 0.25 * h)
			emi := [3]f32{0.0, 0.0, 0.0}
			if lx <= 2 && ly >= 4 && ly <= 7 {
				alb = {0.26, 0.24, 0.23}
			} else if lx >= 4 && lx <= 10 && ly >= 2 && ly <= 5 {
				alb = {0.36, 0.20, 0.14}
			} else if (lx == 11 || lx == 12) && (ly == 3 || ly == 4) {
				alb = {0.95, 0.78, 0.32}
				emi = {0.95, 0.72, 0.26}
			} else if ly == 0 || ly == 11 || lx == 13 {
				alb *= 0.65
			}
			atlas_put_px(px, 36 + lx, 192 + ly, alb, emi, {(f32(lx) - 6.5) * 0.08, (f32(ly) - 5.5) * 0.10, 0.86}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Workbench, 56, 192, 20, 10)
	for ly in 0 ..< 10 {
		for lx in 0 ..< 20 {
			h := atlas_hash21(f32(lx) + 3.0, f32(ly) + 4.0)
			alb := [3]f32{0.31, 0.22, 0.14} * (0.86 + 0.24 * h)
			emi := [3]f32{0.0, 0.0, 0.0}
			if ly == 0 || ly == 9 || lx == 0 || lx == 19 {
				alb *= 0.68
			} else if lx >= 2 && lx <= 5 && ly >= 2 && ly <= 5 {
				alb = {0.42, 0.45, 0.48}
			} else if lx >= 8 && lx <= 12 && ly == 4 {
				alb = {0.52, 0.54, 0.56}
			} else if (lx == 16 || lx == 17) && (ly == 3 || ly == 4) {
				alb = {1.0, 0.88, 0.56}
				emi = {0.95, 0.78, 0.42}
			}
			atlas_put_px(px, 56 + lx, 192 + ly, alb, emi, {0.0, (f32(ly) - 4.5) * 0.10, 0.90}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Table, 84, 192, 16, 10)
	for ly in 0 ..< 10 {
		for lx in 0 ..< 16 {
			h := atlas_hash21(f32(lx) + 12.0, f32(ly) + 2.0)
			alb := [3]f32{0.28, 0.19, 0.12} * (0.86 + 0.24 * h)
			emi := [3]f32{0.0, 0.0, 0.0}
			if ly == 0 || ly == 9 || lx == 0 || lx == 15 {
				alb *= 0.66
			} else if lx >= 2 && lx <= 6 && ly >= 2 && ly <= 6 {
				alb = {0.56, 0.50, 0.38}
			} else if lx >= 10 && lx <= 12 && ly >= 3 && ly <= 5 {
				alb = {1.0, 0.80, 0.38}
				emi = {1.0, 0.68, 0.24}
			}
			atlas_put_px(px, 84 + lx, 192 + ly, alb, emi, {(f32(lx) - 7.5) * 0.05, (f32(ly) - 4.5) * 0.08, 0.92}, 1.0)
		}
	}

	atlas_set_rect(rects, .Dw_Bear_Trap, 108, 192, 8, 8)
	for ly in 0 ..< 8 {
		for lx in 0 ..< 8 {
			dx := f32(lx) - 3.5
			dy := f32(ly) - 3.5
			r := math.hypot(dx, dy)
			if (r >= 2.2 && r <= 3.6) || r <= 1.3 {
				alb := r <= 1.3 ? [3]f32{0.28, 0.22, 0.18} : [3]f32{0.44, 0.42, 0.40}
				if ((lx + ly) & 1) == 0 && r > 2.2 {
					alb *= 1.18
				}
				atlas_put_px(px, 108 + lx, 192 + ly, alb, {0, 0, 0}, {dx * 0.25, dy * 0.25, 0.85}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Stranger, 124, 192, 14, 14)
	for ly in 0 ..< 14 {
		for lx in 0 ..< 14 {
			dx := f32(lx) - 6.0
			dy := f32(ly) - 6.5
			shoulder := (dx * dx) / 14.0 + (dy * dy) / 28.0 <= 1.0
			hood := math.hypot(dx + 0.3, dy) <= 3.6
			arm := lx >= 8 && lx <= 12 && ly >= 7 && ly <= 9
			lamp_tip := lx == 13 && (ly == 7 || ly == 8)
			if lamp_tip {
				atlas_put_px(px, 124 + lx, 192 + ly, {1.0, 0.96, 0.84}, {1.0, 0.94, 0.80}, {0.9, 0.0, 0.4}, 1.0)
			} else if arm {
				alb := lx >= 11 ? [3]f32{0.48, 0.50, 0.52} : [3]f32{0.24, 0.26, 0.19}
				atlas_put_px(px, 124 + lx, 192 + ly, alb, {0, 0, 0}, {0.4, (f32(ly) - 8.0) * 0.4, 0.82}, 1.0)
			} else if hood {
				h := atlas_hash21(f32(lx), f32(ly))
				alb := [3]f32{0.20, 0.22, 0.17} * (0.86 + 0.22 * h)
				if dx > 1.2 && abs(dy) < 2.0 {
					alb = {0.10, 0.10, 0.09}
				}
				atlas_put_px(px, 124 + lx, 192 + ly, alb, {0, 0, 0}, {dx / 3.8, dy / 3.8, 0.78}, 1.0)
			} else if shoulder {
				h := atlas_hash21(f32(lx) + 5.0, f32(ly) + 9.0)
				alb := [3]f32{0.27, 0.28, 0.20} * (0.84 + 0.26 * h)
				atlas_put_px(px, 124 + lx, 192 + ly, alb, {0, 0, 0}, {dx / 5.0, dy / 5.5, 0.74}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Savage, 144, 192, 14, 14)
	for ly in 0 ..< 14 {
		for lx in 0 ..< 14 {
			dx := f32(lx) - 6.0
			dy := f32(ly) - 6.5
			ang := math.atan2(dy, dx)
			rag := math.hypot(dx * 1.15, dy * 0.92) <= 4.6 + math.sin(ang * 5.0) * 0.9
			claw := lx >= 9 && lx <= 12 && (ly == 4 || ly == 9)
			eye := lx == 10 && (ly == 5 || ly == 8)
			if eye {
				atlas_put_px(px, 144 + lx, 192 + ly, {1.0, 0.56, 0.24}, {1.0, 0.42, 0.16}, {0.9, 0.0, 0.4}, 1.0)
			} else if claw {
				atlas_put_px(px, 144 + lx, 192 + ly, {0.22, 0.19, 0.17}, {0, 0, 0}, {0.7, 0.0, 0.7}, 1.0)
			} else if rag {
				h := atlas_hash21(f32(lx) + 13.0, f32(ly) + 7.0)
				alb := [3]f32{0.15, 0.13, 0.12} * (0.76 + 0.36 * h)
				if math.hypot(dx - 0.8, dy) < 2.6 {
					alb = {0.22, 0.18, 0.15}
				}
				atlas_put_px(px, 144 + lx, 192 + ly, alb, {0, 0, 0}, {dx / 5.0, dy / 5.0, 0.72}, 1.0)
			}
		}
	}

	atlas_set_rect(rects, .Dw_Flare, 164, 192, 6, 3)
	for ly in 0 ..< 3 {
		for lx in 0 ..< 6 {
			if lx >= 4 {
				alb := lx == 5 ? [3]f32{1.0, 0.92, 0.85} : [3]f32{1.0, 0.36, 0.22}
				emi := lx == 5 ? [3]f32{1.0, 0.82, 0.65} : [3]f32{1.0, 0.28, 0.16}
				atlas_put_px(px, 164 + lx, 192 + ly, alb, emi, {0.6, 0.0, 0.8}, 1.0)
			} else {
				alb := [3]f32{0.72, 0.14, 0.12}
				if ly == 2 { alb *= 0.70 }
				atlas_put_px(px, 164 + lx, 192 + ly, alb, {0, 0, 0}, {0.0, (f32(ly) - 1.0) * 0.5, 0.85}, 1.0)
			}
		}
	}
}
