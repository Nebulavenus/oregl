package render2d

import "core:math"

ROOM_COUNT :: 4
ROOM_NAMES := [ROOM_COUNT]string{
	"0: Cavern (Classic)",
	"1: Multi-Pool Sanctum",
	"2: Generic Light Lab",
	"3: Darkwood Hideout",
}

Tilemap :: struct {
	w:     i32,
	h:     i32,
	solid: []u8,
}

Vine_Def :: struct {
	x_px:   f32,
	top_px: f32,
	len_px: f32,
}

Vent_Def :: struct {
	uv:    [2]f32,
	color: [3]f32,
	rate:  f32,
}

Firefly_Def :: struct {
	base_px:    [2]f32,
	amp_px:     [2]f32,
	freq:       [2]f32,
	phase:      [2]f32,
	sprite_col: [3]f32,
	light_col:  [3]f32,
	light_rad:  f32,
	light_int:  f32,
}

Prop_Def :: struct {
	sprite:     Sprite_ID,
	center_px:  [2]f32,
	tint:       [3]f32,
	emissive:   [3]f32,
	pulse_freq: f32,
	has_light:  bool,
	light_col:  [3]f32,
	light_rad:  f32,
	light_int:  f32,
	casts_shad: bool,
}

Water_Pool_Def :: struct {
	rect_uv:    [4]f32,
	tint:       [3]f32,
	refl_scale: f32,
	wave_amp:   f32,
	caustic:    f32,
	shimmer:    f32,
	is_puddle:  bool,
}

World_State :: struct {
	room_id:     int,
	is_top_down: bool,
	tilemap:     Tilemap,
	vines:       [dynamic]Vine_Def,
	vents:       [dynamic]Vent_Def,
	fireflies:   [dynamic]Firefly_Def,
	props:       [dynamic]Prop_Def,
	water_pools: [dynamic]Water_Pool_Def,
	dust_count:  int,
	spawn_uv:    [2]f32,
	lantern_uv:  [2]f32,
	burst_uv:    [2]f32,
}

tilemap_init :: proc(tm: ^Tilemap, w, h: i32, allocator := context.allocator) {
	delete(tm.solid)
	tm.w = w
	tm.h = h
	tm.solid = make([]u8, int(w * h), allocator)
}

tilemap_destroy :: proc(tm: ^Tilemap) {
	delete(tm.solid)
	tm^ = {}
}

tilemap_set :: proc(tm: ^Tilemap, tx, ty: i32, val: bool) {
	if tx < 0 || ty < 0 || tx >= tm.w || ty >= tm.h {
		return
	}
	tm.solid[int(ty * tm.w + tx)] = val ? 1 : 0
}

tilemap_is_solid :: proc(tm: ^Tilemap, tx, ty: i32) -> bool {
	if tx < 0 || tx >= tm.w || ty < 0 {
		return true
	}
	if ty >= tm.h {
		return false
	}
	return tm.solid[int(ty * tm.w + tx)] != 0
}

tilemap_is_solid_uv :: proc(tm: ^Tilemap, u, v: f32) -> bool {
	tx := i32(math.floor((u * f32(INTERNAL_W)) / f32(TILE_SIZE)))
	ty := i32(math.floor((v * f32(INTERNAL_H)) / f32(TILE_SIZE)))
	return tilemap_is_solid(tm, tx, ty)
}

tilemap_autotile_mask :: proc(tm: ^Tilemap, tx, ty: i32) -> u8 {
	mask: u8 = 0
	if !tilemap_is_solid(tm, tx, ty - 1) { mask |= 1 }
	if !tilemap_is_solid(tm, tx, ty + 1) { mask |= 2 }
	if !tilemap_is_solid(tm, tx - 1, ty) { mask |= 4 }
	if !tilemap_is_solid(tm, tx + 1, ty) { mask |= 8 }
	return mask
}

destroy_world :: proc(w: ^World_State) {
	tilemap_destroy(&w.tilemap)
	delete(w.vines)
	delete(w.vents)
	delete(w.fireflies)
	delete(w.props)
	delete(w.water_pools)
	w^ = {}
}

world_point_in_water :: proc(w: ^World_State, uv: [2]f32) -> (bool, f32) {
	for pool in w.water_pools {
		if uv.x >= pool.rect_uv.x && uv.x <= pool.rect_uv.z && uv.y > pool.rect_uv.y - 0.015 && uv.y <= pool.rect_uv.w {
			return true, pool.rect_uv.y
		}
	}
	return false, 1.0
}

load_room :: proc(w: ^World_State, room_id: int, dw: ^Darkwood_State = nil, allocator := context.allocator) {
	rid := clamp(room_id, 0, ROOM_COUNT - 1)
	w.room_id = rid
	w.is_top_down = false
	clear(&w.vines)
	clear(&w.vents)
	clear(&w.fireflies)
	clear(&w.props)
	clear(&w.water_pools)

	cols := i32(INTERNAL_W / TILE_SIZE)
	rows := i32((INTERNAL_H + TILE_SIZE - 1) / TILE_SIZE)
	tilemap_init(&w.tilemap, cols, rows, allocator)

	if rid == DARKWOOD_ROOM_ID {
		local_dw: Darkwood_State
		target_dw := dw != nil ? dw : &local_dw
		load_darkwood_room(w, target_dw)
		return
	}

	switch rid {
	case 0:
		for ty in i32(0) ..< rows {
			for tx in i32(0) ..< cols {
				solid := false
				if tx <= 1 || tx >= 38 || ty <= 1 { solid = true }
				if ty == 14 && tx >= 2 && tx <= 11 { solid = true }
				if ty >= 15 && tx >= 2 && tx <= 9 { solid = true }
				if ty == 13 && tx >= 15 && tx <= 24 { solid = true }
				if ty == 14 && tx >= 16 && tx <= 23 { solid = true }
				if ty == 12 && tx >= 29 && tx <= 37 { solid = true }
				if ty >= 13 && tx >= 31 && tx <= 37 { solid = true }
				if ty >= 2 && ty <= 6 && (tx == 12 || tx == 13) { solid = true }
				if ty >= 2 && ty <= 5 && (tx == 26 || tx == 27) { solid = true }
				if ty == 8 && tx >= 18 && tx <= 22 { solid = true }
				tilemap_set(&w.tilemap, tx, ty, solid)
			}
		}

		append(&w.vines,
			Vine_Def{x_px = 52,  top_px = 16, len_px = 80},
			Vine_Def{x_px = 148, top_px = 16, len_px = 96},
			Vine_Def{x_px = 234, top_px = 16, len_px = 80},
			Vine_Def{x_px = 276, top_px = 16, len_px = 96},
		)
		append(&w.vents,
			Vent_Def{uv = {0.22, 0.62}, color = {0.10, 0.22, 0.28}, rate = 2.2},
			Vent_Def{uv = {0.78, 0.58}, color = {0.24, 0.14, 0.28}, rate = 2.2},
		)
		for i in 0 ..< 3 {
			fi := f32(i)
			is_green := i == 1
			append(&w.fireflies, Firefly_Def{
				base_px    = {70.0 + fi * 92.0, 58.0},
				amp_px     = {26.0, 18.0},
				freq       = {1.3 + fi * 0.4, 1.7 + fi * 0.3},
				phase      = {fi * 2.0, fi * 1.4},
				sprite_col = is_green ? [3]f32{0.45, 1.0, 0.65} : [3]f32{1.0, 0.35, 0.78},
				light_col  = is_green ? [3]f32{0.35, 1.0, 0.60} : [3]f32{1.0, 0.30, 0.75},
				light_rad  = 0.38,
				light_int  = 0.75,
			})
		}
		append(&w.props, Prop_Def{
			sprite     = .Crystal,
			center_px  = {160.0, 99.0},
			tint       = {1.0, 1.0, 1.0},
			emissive   = {1.0, 1.0, 1.0},
			pulse_freq = 3.8,
			has_light  = true,
			light_col  = {0.22, 0.92, 1.0},
			light_rad  = 0.56,
			light_int  = 1.28,
			casts_shad = true,
		})
		append(&w.water_pools, Water_Pool_Def{
			rect_uv    = {0.0, 0.78, 1.0, 1.0},
			tint       = {0.22, 0.52, 0.68},
			refl_scale = 0.92,
			wave_amp   = 0.0045,
			caustic    = 0.36,
			shimmer    = 0.55,
		})
		w.dust_count = 6
		w.spawn_uv = {0.24, 0.56}
		w.lantern_uv = {0.32, 0.34}
		w.burst_uv = {0.50, 0.52}

	case 1:
		for ty in i32(0) ..< rows {
			for tx in i32(0) ..< cols {
				solid := false
				if tx <= 1 || tx >= 38 || ty <= 1 { solid = true }
				if ty == 10 && tx >= 2 && tx <= 15 { solid = true }
				if ty >= 11 && tx >= 2 && tx <= 5 { solid = true }
				if ty >= 7 && ty <= 10 && (tx == 14 || tx == 15) { solid = true }
				if ty == 15 && tx >= 8 && tx <= 17 { solid = true }
				if ty >= 16 && tx >= 8 && tx <= 13 { solid = true }
				if ty == 12 && tx >= 21 && tx <= 28 { solid = true }
				if ty == 13 && tx >= 22 && tx <= 27 { solid = true }
				if ty == 9 && tx >= 30 && tx <= 37 { solid = true }
				if ty >= 10 && tx >= 33 && tx <= 37 { solid = true }
				if ty >= 2 && ty <= 5 && (tx == 18 || tx == 19) { solid = true }
				if ty >= 2 && ty <= 4 && (tx == 29 || tx == 30) { solid = true }
				tilemap_set(&w.tilemap, tx, ty, solid)
			}
		}

		append(&w.vines,
			Vine_Def{x_px = 44,  top_px = 16, len_px = 60},
			Vine_Def{x_px = 104, top_px = 16, len_px = 56},
			Vine_Def{x_px = 172, top_px = 16, len_px = 92},
			Vine_Def{x_px = 216, top_px = 16, len_px = 76},
			Vine_Def{x_px = 266, top_px = 16, len_px = 88},
			Vine_Def{x_px = 292, top_px = 16, len_px = 52},
		)
		append(&w.vents,
			Vent_Def{uv = {0.26, 0.42}, color = {0.10, 0.28, 0.20}, rate = 2.0},
			Vent_Def{uv = {0.62, 0.56}, color = {0.26, 0.14, 0.30}, rate = 2.2},
			Vent_Def{uv = {0.86, 0.42}, color = {0.12, 0.22, 0.30}, rate = 1.9},
		)
		for i in 0 ..< 6 {
			fi := f32(i)
			col_s, col_l: [3]f32
			switch i % 3 {
			case 0:
				col_s = {1.0, 0.35, 0.78}
				col_l = {1.0, 0.30, 0.75}
			case 1:
				col_s = {0.45, 1.0, 0.65}
				col_l = {0.35, 1.0, 0.60}
			case 2:
				col_s = {1.0, 0.78, 0.35}
				col_l = {1.0, 0.70, 0.28}
			}
			append(&w.fireflies, Firefly_Def{
				base_px    = {54.0 + fi * 44.0, 44.0 + f32(i % 2) * 28.0},
				amp_px     = {20.0, 14.0},
				freq       = {1.2 + fi * 0.25, 1.5 + fi * 0.2},
				phase      = {fi * 1.7, fi * 1.1},
				sprite_col = col_s,
				light_col  = col_l,
				light_rad  = 0.34,
				light_int  = 0.65,
			})
		}
		append(&w.props,
			Prop_Def{
				sprite     = .Crystal,
				center_px  = {196.0, 91.0},
				tint       = {1.0, 1.0, 1.0},
				emissive   = {1.0, 1.0, 1.0},
				pulse_freq = 3.8,
				has_light  = true,
				light_col  = {0.22, 0.92, 1.0},
				light_rad  = 0.54,
				light_int  = 1.25,
				casts_shad = true,
			},
			Prop_Def{
				sprite     = .Glow_Mushroom,
				center_px  = {92.0, 116.0},
				tint       = {1.0, 1.0, 1.0},
				emissive   = {1.0, 1.0, 1.0},
				pulse_freq = 2.6,
				has_light  = true,
				light_col  = {0.88, 0.34, 1.0},
				light_rad  = 0.36,
				light_int  = 0.90,
				casts_shad = true,
			},
			Prop_Def{
				sprite     = .Glow_Mushroom,
				center_px  = {278.0, 68.0},
				tint       = {0.55, 1.0, 0.78},
				emissive   = {0.40, 1.0, 0.72},
				pulse_freq = 3.1,
				has_light  = true,
				light_col  = {0.32, 1.0, 0.65},
				light_rad  = 0.36,
				light_int  = 0.85,
				casts_shad = true,
			},
		)
		append(&w.water_pools,
			Water_Pool_Def{
				rect_uv    = {0.05, 0.37, 0.35, 0.46},
				tint       = {0.16, 0.64, 0.54},
				refl_scale = 0.88,
				wave_amp   = 0.0038,
				caustic    = 0.38,
				shimmer    = 0.62,
			},
			Water_Pool_Def{
				rect_uv    = {0.35, 0.78, 1.0, 1.0},
				tint       = {0.20, 0.48, 0.72},
				refl_scale = 0.92,
				wave_amp   = 0.0045,
				caustic    = 0.36,
				shimmer    = 0.55,
			},
		)
		w.dust_count = 10
		w.spawn_uv = {0.36, 0.62}
		w.lantern_uv = {0.46, 0.36}
		w.burst_uv = {0.56, 0.54}
	case:
		tm := &w.tilemap
		for x in i32(0) ..< 40 {
			tilemap_set(tm, x, 0, true)
			tilemap_set(tm, x, 1, true)
		}
		for y in i32(0) ..< 22 {
			tilemap_set(tm, 0, y, true)
			tilemap_set(tm, 1, y, true)
			tilemap_set(tm, 38, y, true)
			tilemap_set(tm, 39, y, true)
		}
		for x in i32(2) ..< 12 {
			for y in i32(18) ..< 22 { tilemap_set(tm, x, y, true) }
		}
		for x in i32(28) ..< 38 {
			for y in i32(18) ..< 22 { tilemap_set(tm, x, y, true) }
		}
		for x in i32(12) ..= 13 {
			for y in i32(2) ..= 5 { tilemap_set(tm, x, y, true) }
		}
		for x in i32(26) ..= 27 {
			for y in i32(2) ..= 5 { tilemap_set(tm, x, y, true) }
		}
		for x in i32(3) ..= 9 {
			tilemap_set(tm, x, 13, true)
			tilemap_set(tm, x, 14, true)
		}
		for x in i32(17) ..= 22 {
			tilemap_set(tm, x, 14, true)
			tilemap_set(tm, x, 15, true)
		}
		for x in i32(30) ..= 36 {
			tilemap_set(tm, x, 13, true)
			tilemap_set(tm, x, 14, true)
		}
		for x in i32(17) ..= 22 {
			tilemap_set(tm, x, 8, true)
		}
		append(&w.vines,
			Vine_Def{52, 16, 48},
			Vine_Def{268, 16, 52},
		)
		append(&w.vents,
			Vent_Def{{0.50, 0.72}, {0.22, 0.78, 0.92}, 0.55},
		)
		append(&w.fireflies,
			Firefly_Def{{58, 42}, {12, 8}, {0.75, 1.05}, {0.2, 0.8}, {1.0, 0.65, 0.35}, {1.0, 0.62, 0.28}, 0.24, 0.55},
			Firefly_Def{{262, 46}, {12, 9}, {0.82, 0.96}, {2.1, 1.4}, {0.42, 0.95, 1.0}, {0.35, 0.88, 1.0}, 0.24, 0.55},
		)
		append(&w.props,
			Prop_Def{
				sprite     = .Glow_Mushroom,
				center_px  = {52, 100},
				tint       = {1.0, 0.72, 1.0},
				emissive   = {0.95, 0.45, 1.0},
				pulse_freq = 2.6,
				has_light  = true,
				light_col  = {0.95, 0.42, 1.0},
				light_rad  = 0.28,
				light_int  = 0.75,
				casts_shad = true,
			},
			Prop_Def{
				sprite     = .Glow_Mushroom,
				center_px  = {268, 100},
				tint       = {0.55, 1.0, 0.78},
				emissive   = {0.35, 1.0, 0.65},
				pulse_freq = 2.2,
				has_light  = true,
				light_col  = {0.32, 1.0, 0.68},
				light_rad  = 0.28,
				light_int  = 0.75,
				casts_shad = true,
			},
		)
		append(&w.water_pools,
			Water_Pool_Def{
				rect_uv    = {0.30, 0.83, 0.70, 1.0},
				tint       = {0.18, 0.52, 0.78},
				refl_scale = 0.92,
				wave_amp   = 0.0040,
				caustic    = 0.36,
				shimmer    = 0.60,
			},
		)
		w.dust_count = 8
		w.spawn_uv = {0.20, 0.54}
		w.lantern_uv = {0.18, 0.38}
		w.burst_uv = {0.50, 0.50}
	}
}

pack_sprite_occ :: proc(density, receive_bias: f32) -> u32 {
	d := u32(clamp(density, 0.0, 1.0) * 255.0 + 0.5)
	b := u32(clamp(receive_bias, 0.0, 1.0) * 255.0 + 0.5)
	return d | (b << 8)
}

push_sprite :: proc(
	list:       ^[dynamic]Sprite_Instance,
	atlas:      ^Sprite_Atlas,
	id:         Sprite_ID,
	pos_px:     [2]f32,
	size_px:    [2]f32,
	tint:       [3]f32,
	fg:         f32,
	emissive:   [3]f32,
	wind_px:    f32,
	flags:      Sprite_Flags,
	repeat:     [2]f32 = {1.0, 1.0},
	packed_occ: u32 = 0,
	rot_rad:    f32 = 0.0,
	pivot:      [2]f32 = {0.5, 0.5},
) {
	if len(list) >= MAX_SPRITES {
		return
	}
	r := atlas.rects[id]
	rep_x := u32(clamp(repeat.x * 16.0, 1.0, 65535.0))
	rep_y := u32(clamp(repeat.y * 16.0, 1.0, 65535.0))
	append(list, Sprite_Instance{
		pos_size   = {pos_px.x, pos_px.y, size_px.x, size_px.y},
		uv_rect    = {r.uv_min.x, r.uv_min.y, r.uv_size.x, r.uv_size.y},
		tint       = {tint.x, tint.y, tint.z, fg},
		emissive   = {emissive.x, emissive.y, emissive.z, wind_px},
		rot_pivot  = {rot_rad, pivot.x, pivot.y, 0.0},
		flags      = flags,
		packed_occ = packed_occ,
		tile_rep   = {rep_x, rep_y},
	})
}

push_light :: proc(
	list:           ^[dynamic]Light_2D,
	pos_uv:         [2]f32,
	radius:         f32,
	intensity:      f32,
	color:          [3]f32,
	falloff:        f32,
	flags:          Light_Flags,
	softness:       f32 = 1.0,
	spec_strength:  f32 = 0.22,
	spec_shininess: f32 = 24.0,
) {
	if len(list) >= MAX_LIGHTS {
		return
	}
	append(list, Light_2D{
		pos_rad_int  = {pos_uv.x, pos_uv.y, radius, intensity},
		color_exp    = {color.x, color.y, color.z, falloff},
		shape_params = {0, 0, 0, 0},
		soft_spec    = {softness, spec_strength, spec_shininess, 0},
		flags        = flags,
		kind         = .Point,
	})
}

push_spot_light :: proc(
	list:           ^[dynamic]Light_2D,
	pos_uv:         [2]f32,
	dir_xy:         [2]f32,
	cos_inner:      f32,
	cos_outer:      f32,
	radius:         f32,
	intensity:      f32,
	color:          [3]f32,
	falloff:        f32,
	flags:          Light_Flags,
	softness:       f32 = 0.85,
	spec_strength:  f32 = 0.55,
	spec_shininess: f32 = 28.0,
) {
	if len(list) >= MAX_LIGHTS {
		return
	}
	append(list, Light_2D{
		pos_rad_int  = {pos_uv.x, pos_uv.y, radius, intensity},
		color_exp    = {color.x, color.y, color.z, falloff},
		shape_params = {dir_xy.x, dir_xy.y, cos_inner, cos_outer},
		soft_spec    = {softness, spec_strength, spec_shininess, 0},
		flags        = flags,
		kind         = .Spot,
	})
}

push_capsule_light :: proc(
	list:           ^[dynamic]Light_2D,
	pos_a_uv:       [2]f32,
	pos_b_uv:       [2]f32,
	half_width:     f32,
	radius:         f32,
	intensity:      f32,
	color:          [3]f32,
	falloff:        f32,
	flags:          Light_Flags,
	softness:       f32 = 1.35,
	spec_strength:  f32 = 0.65,
	spec_shininess: f32 = 22.0,
) {
	if len(list) >= MAX_LIGHTS {
		return
	}
	append(list, Light_2D{
		pos_rad_int  = {pos_a_uv.x, pos_a_uv.y, radius, intensity},
		color_exp    = {color.x, color.y, color.z, falloff},
		shape_params = {pos_b_uv.x, pos_b_uv.y, half_width, 0.0},
		soft_spec    = {softness, spec_strength, spec_shininess, 0},
		flags        = flags,
		kind         = .Capsule,
	})
}

push_impulse :: proc(
	list:  ^[dynamic]Fluid_Impulse,
	kind:  Fluid_Impulse_Kind,
	pos:   [2]f32,
	sharp: f32,
	scale: f32,
	vel:   [2]f32,
	swirl: f32,
	rad:   f32,
	color: [3]f32,
) {
	if len(list) >= MAX_IMPULSES {
		return
	}
	append(list, Fluid_Impulse{
		pos_sharp_scale = {pos.x, pos.y, sharp, scale},
		vel_swirl_rad   = {vel.x, vel.y, swirl, rad},
		color_pad       = {color.x, color.y, color.z, 0.0},
		kind            = kind,
	})
}

build_frame_batches :: proc(
	world:        ^World_State,
	state:        ^App_State,
	atlas:        ^Sprite_Atlas,
	out_sprites:  ^[dynamic]Sprite_Instance,
	out_lights:   ^[dynamic]Light_2D,
	out_impulses: ^[dynamic]Fluid_Impulse,
	out_pools:    ^[dynamic]Water_Pool,
) {
	clear(out_sprites)
	clear(out_lights)
	clear(out_impulses)
	clear(out_pools)

	if world.room_id == DARKWOOD_ROOM_ID {
		build_darkwood_batches(world, state, atlas, out_sprites, out_lights, out_impulses, out_pools)
		return
	}

	t := state.time
	res_f := [2]f32{f32(INTERNAL_W), f32(INTERNAL_H)}

	push_sprite(
		out_sprites, atlas, .Bg_Brick,
		{0, 0}, res_f,
		{1, 1, 1}, 0.0, {0, 0, 0}, 0.0,
		{.Tile_UV, .No_Emissive},
		{res_f.x / 32.0, res_f.y / 16.0},
	)

	total_dust := world.dust_count + (state.config.stress_mode ? 24 : 0)
	for d in 0 ..< total_dust {
		fd := f32(d)
		dx := math.mod(0.13 * fd + t * (0.012 + math.mod(fd, 7.0) * 0.002) + math.sin(t + fd) * 0.02, 1.0)
		if dx < 0 { dx += 1.0 }
		dy := math.mod(0.27 * fd + t * 0.008 + math.cos(t * 0.8 + fd * 2.1) * 0.03, 1.0)
		if dy < 0 { dy += 1.0 }
		push_sprite(
			out_sprites, atlas, .Dust_Mote,
			{math.floor(dx * res_f.x), math.floor(dy * 140.0)}, {2, 2},
			{0.55, 0.75, 0.85}, 0.0, {0.18, 0.28, 0.35}, 0.0, {},
		)
	}

	for v in world.vines {
		push_sprite(
			out_sprites, atlas, .Vine_Seg,
			{v.x_px - 4.0, v.top_px}, {8.0, v.len_px},
			{1, 1, 1}, 0.5, {0, 0, 0}, 11.0,
			{.Wind_Top_Root, .Tile_UV, .No_Emissive},
			{1.0, v.len_px / 8.0},
		)
	}

	tm := &world.tilemap
	for ty in i32(0) ..< tm.h {
		for tx in i32(0) ..< tm.w {
			if !tilemap_is_solid(tm, tx, ty) && tilemap_is_solid(tm, tx, ty + 1) {
				g_idx := int((tx * 7 + ty * 13) & 3)
				id := Sprite_ID(int(Sprite_ID.Grass_0) + g_idx)
				push_sprite(
					out_sprites, atlas, id,
					{f32(tx * TILE_SIZE), f32(ty * TILE_SIZE)},
					{f32(TILE_SIZE), f32(TILE_SIZE)},
					{1, 1, 1}, 0.7, {0, 0, 0}, 3.5,
					{.Wind_Bot_Root, .No_Emissive},
				)
			}
		}
	}

	for ty in i32(0) ..< tm.h {
		for tx in i32(0) ..< tm.w {
			if !tilemap_is_solid(tm, tx, ty) {
				continue
			}
			mask := tilemap_autotile_mask(tm, tx, ty)
			id := Sprite_ID(int(Sprite_ID.Tile_Solid_00) + int(mask))
			th := atlas_hash21(f32(tx), f32(ty))
			shade := 0.90 + 0.18 * th
			push_sprite(
				out_sprites, atlas, id,
				{f32(tx * TILE_SIZE), f32(ty * TILE_SIZE)},
				{f32(TILE_SIZE), f32(TILE_SIZE)},
				{shade, shade, shade}, 1.0, {0, 0, 0}, 0.0,
				{.Solid_Occluder, .No_Emissive},
			)
		}
	}

	flicker := f32(0.92) + 0.08 * math.sin(t * 11.0) + 0.04 * math.cos(t * 19.3)
	lpos_px := state.lantern * res_f
	chain_top := lpos_px.y - 16.0
	for cy := lpos_px.y - 4.0; cy >= lpos_px.y - 16.0; cy -= 1.0 {
		if tilemap_is_solid_uv(tm, lpos_px.x / res_f.x, cy / res_f.y) {
			chain_top = cy + 1.0
			break
		}
	}
	chain_h := (lpos_px.y - 3.0) - chain_top
	if chain_h > 0.5 {
		push_sprite(
			out_sprites, atlas, .Chain,
			{lpos_px.x - 2.0, chain_top}, {4.0, chain_h},
			{1, 1, 1}, 0.0, {0, 0, 0}, 0.0,
			{.Tile_UV, .No_Emissive},
			{1.0, max(chain_h / 8.0, 1.0)},
		)
	}
	push_sprite(
		out_sprites, atlas, .Lantern,
		{lpos_px.x - 4.0, lpos_px.y - 4.0}, {8.0, 8.0},
		{1, 1, 1}, 1.0, {flicker, flicker, flicker}, 0.0, {},
	)
	push_light(
		out_lights, state.lantern, 0.72, 1.55 * flicker,
		{1.0, 0.66, 0.28}, 1.85, {.Casts_Shadow, .Use_Normals},
	)

	for pr in world.props {
		pulse := pr.pulse_freq > 0 ? (f32(0.85) + 0.15 * math.sin(t * pr.pulse_freq)) : f32(1.0)
		sz := atlas.rects[pr.sprite].px_size
		push_sprite(
			out_sprites, atlas, pr.sprite,
			{pr.center_px.x - sz.x * 0.5, pr.center_px.y - sz.y * 0.5}, sz,
			pr.tint, 1.0, pr.emissive * pulse, 0.0, {},
		)
		if pr.has_light {
			lf := Light_Flags{.Use_Normals}
			if pr.casts_shad { lf += {.Casts_Shadow} }
			push_light(
				out_lights, {pr.center_px.x / res_f.x, pr.center_px.y / res_f.y},
				pr.light_rad, pr.light_int * pulse, pr.light_col, 1.85, lf,
			)
		}
	}

	if world.room_id == 2 {
		glass_occ := pack_sprite_occ(0.84, 1.0)
		push_sprite(
			out_sprites, atlas, .Glass_Pane,
			{102.0, 80.0}, {7.0, 42.0},
			{1.0, 0.08, 0.12}, 1.0, {0.48, 0.04, 0.06}, 0.0,
			{.Translucent_Caster}, {1.0, 1.0}, glass_occ,
		)
		push_sprite(
			out_sprites, atlas, .Glass_Pane,
			{211.0, 80.0}, {7.0, 42.0},
			{0.10, 1.0, 0.28}, 1.0, {0.05, 0.48, 0.12}, 0.0,
			{.Translucent_Caster}, {1.0, 1.0}, glass_occ,
		)

		tube_a := [2]f32{0.40, 0.30}
		tube_b := [2]f32{0.60, 0.30}
		tube_x := tube_a.x * res_f.x - 4.0
		tube_w := (tube_b.x - tube_a.x) * res_f.x + 8.0
		tube_y := tube_a.y * res_f.y - 3.0
		push_sprite(
			out_sprites, atlas, .Neon_Tube,
			{tube_x, tube_y}, {tube_w, 6.0},
			{0.45, 0.96, 1.0}, 1.0, {0.45, 0.95, 1.0}, 0.0, {},
		)
		push_capsule_light(
			out_lights,
			tube_a, tube_b, 0.015,
			0.44, 1.35, {0.28, 0.94, 1.0}, 1.75,
			{.Casts_Shadow, .Use_Normals},
			1.25, 0.70, 20.0,
		)

		sweep := f32(math.PI * 0.5) + math.sin(t * 0.65) * 0.60
		spot_dir := [2]f32{math.cos(sweep), math.sin(sweep)}
		push_spot_light(
			out_lights,
			{0.50, 0.14}, spot_dir,
			0.88, 0.68,
			0.92, 2.50, {1.0, 0.95, 0.85}, 1.40,
			{.Casts_Shadow, .Use_Normals},
			0.75, 0.65, 28.0,
		)
		push_light(
			out_lights, {0.78, 0.56}, 0.46, 1.30,
			{1.0, 0.95, 0.86}, 1.75, {.Casts_Shadow, .Use_Normals},
			0.85, 0.45, 24.0,
		)
	}

	for ff in world.fireflies {
		fx := ff.base_px.x + math.sin(t * ff.freq.x + ff.phase.x) * ff.amp_px.x
		fy := ff.base_px.y + math.cos(t * ff.freq.y + ff.phase.y) * ff.amp_px.y
		push_sprite(
			out_sprites, atlas, .Firefly,
			{math.floor(fx) - 2.0, math.floor(fy) - 2.0}, {4.0, 4.0},
			ff.sprite_col, 1.0, ff.sprite_col * 1.25, 0.0, {},
		)
		push_light(
			out_lights, {fx / res_f.x, fy / res_f.y},
			ff.light_rad, ff.light_int, ff.light_col, 5.5, {.Exp_Falloff},
		)
	}

	if state.config.stress_mode {
		for s in 0 ..< 64 {
			fs := f32(s)
			bx := 28.0 + math.mod(fs * 37.0, 264.0)
			by := 24.0 + math.mod(fs * 23.0, 108.0)
			fx := clamp(bx + math.sin(t * (1.1 + math.mod(fs, 5.0) * 0.25) + fs) * 14.0, 20.0, 298.0)
			fy := clamp(by + math.cos(t * (1.3 + math.mod(fs, 4.0) * 0.30) + fs * 1.3) * 10.0, 20.0, 134.0)
			col: [3]f32
			switch s % 4 {
			case 0: col = {1.0, 0.38, 0.80}
			case 1: col = {0.35, 1.0, 0.65}
			case 2: col = {0.32, 0.85, 1.0}
			case 3: col = {1.0, 0.78, 0.32}
			}
			push_sprite(
				out_sprites, atlas, .Firefly,
				{math.floor(fx) - 2.0, math.floor(fy) - 2.0}, {4.0, 4.0},
				col, 1.0, col * 1.1, 0.0, {},
			)
			s_lflags := Light_Flags{.Exp_Falloff}
			if state.config.stress_shadowed {
				s_lflags += {.Casts_Shadow, .Use_Normals}
			}
			push_light(
				out_lights, {fx / res_f.x, fy / res_f.y},
				0.22, 0.30, col, 8.0, s_lflags,
			)
		}
	}

	p := state.player
	ppos_px := p.pos * res_f
	pw := f32(12.0) / max(1.0 - p.squish * 0.2, 0.6)
	ph := f32(12.0) / max(1.0 + p.squish * 0.25, 0.6)
	pflags := p.facing < 0.0 ? Sprite_Flags{.Flip_X} : Sprite_Flags{}
	push_sprite(
		out_sprites, atlas, .Player_Blob,
		{ppos_px.x - pw * 0.5, ppos_px.y - ph * 0.5}, {pw, ph},
		{1, 1, 1}, 1.0, {1, 1, 1}, 0.0, pflags,
	)
	push_light(
		out_lights, p.pos, 0.34, 0.85,
		{0.78, 0.88, 1.0}, 1.85, {.Casts_Shadow, .Use_Normals},
	)

	for v in world.vents {
		push_impulse(
			out_impulses, .Ambient_Vent,
			v.uv, 420.0, v.rate,
			{0, 0}, 0, 0, v.color,
		)
	}
	cur_speed := math.hypot(state.cursor.vel.x, state.cursor.vel.y)
	if cur_speed > 0.005 {
		ccol := [3]f32{
			0.45 + 0.35 * math.sin(t * 2.1),
			0.65 + 0.25 * math.cos(t * 1.7),
			0.85,
		}
		push_impulse(
			out_impulses, .Velocity_Density,
			state.cursor.uv, 260.0, 2.6,
			state.cursor.vel, 480.0, clamp(cur_speed * 2.5, 0.0, 0.85), ccol,
		)
	}
	ply_vel := p.vel * 2.5
	ply_speed := math.hypot(ply_vel.x, ply_vel.y)
	if ply_speed > 0.01 {
		push_impulse(
			out_impulses, .Velocity_Density,
			{p.pos.x, p.pos.y + 0.015}, 340.0, 2.0,
			ply_vel, 650.0, 0.35, {0.35, 0.65, 0.72},
		)
	}
	if state.input.burst_timer > 0.0 {
		push_impulse(
			out_impulses, .Vortex_Burst,
			world.burst_uv, 40.0, 0.55,
			{165.0, 3.0}, 4.2, 3.0, {0.38, 0.68, 0.82},
		)
	}

	for pool in world.water_pools {
		if len(out_pools) >= MAX_WATER_POOLS {
			break
		}
		append(out_pools, Water_Pool{
			rect_uv   = pool.rect_uv,
			tint_refl = {pool.tint.x, pool.tint.y, pool.tint.z, pool.refl_scale},
			params    = {pool.wave_amp, pool.caustic, pool.shimmer, pool.is_puddle ? 1.0 : 0.0},
		})
	}
}
