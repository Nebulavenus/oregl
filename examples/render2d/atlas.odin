package render2d

import "core:math"
import "core:math/linalg"
import "core:slice"
import oregl "../../oregl"

Sprite_ID :: enum {
	Bg_Brick,
	Tile_Solid_00,
	Tile_Solid_01,
	Tile_Solid_02,
	Tile_Solid_03,
	Tile_Solid_04,
	Tile_Solid_05,
	Tile_Solid_06,
	Tile_Solid_07,
	Tile_Solid_08,
	Tile_Solid_09,
	Tile_Solid_10,
	Tile_Solid_11,
	Tile_Solid_12,
	Tile_Solid_13,
	Tile_Solid_14,
	Tile_Solid_15,
	Grass_0,
	Grass_1,
	Grass_2,
	Grass_3,
	Vine_Seg,
	Crystal,
	Lantern,
	Chain,
	Player_Blob,
	Firefly,
	Dust_Mote,
	Glow_Mushroom,
	Glass_Pane,
	Neon_Tube,
	Dw_Forest_Floor,
	Dw_Cabin_Planks,
	Dw_Rug,
	Dw_Dirt_Path,
	Dw_Wall_00,
	Dw_Wall_01,
	Dw_Wall_02,
	Dw_Wall_03,
	Dw_Wall_04,
	Dw_Wall_05,
	Dw_Wall_06,
	Dw_Wall_07,
	Dw_Wall_08,
	Dw_Wall_09,
	Dw_Wall_10,
	Dw_Wall_11,
	Dw_Wall_12,
	Dw_Wall_13,
	Dw_Wall_14,
	Dw_Wall_15,
	Dw_Barred_Slat,
	Dw_Door,
	Dw_Tree_Trunk,
	Dw_Tree_Canopy,
	Dw_Generator,
	Dw_Workbench,
	Dw_Table,
	Dw_Bear_Trap,
	Dw_Stranger,
	Dw_Savage,
	Dw_Flare,
}

Sprite_Rect :: struct {
	uv_min:  [2]f32,
	uv_size: [2]f32,
	px_size: [2]f32,
}

Sprite_Atlas :: struct {
	albedo:   oregl.Texture_Handle,
	emissive: oregl.Texture_Handle,
	normal:   oregl.Texture_Handle,
	rects:    [Sprite_ID]Sprite_Rect,
}

Atlas_Pixels :: struct {
	albedo:   [][4]u8,
	emissive: [][4]u8,
	normal:   [][4]u8,
}

atlas_hash21 :: proc(x, y: f32) -> f32 {
	p3 := [3]f32{x, y, x} * 0.1031
	p3.x -= math.floor(p3.x)
	p3.y -= math.floor(p3.y)
	p3.z -= math.floor(p3.z)
	d := p3.x * (p3.y + 33.33) + p3.y * (p3.z + 33.33) + p3.z * (p3.x + 33.33)
	v := (p3.x + p3.y) * d
	return v - math.floor(v)
}

to_u8_rgba :: proc(rgb: [3]f32, a: f32) -> [4]u8 {
	return {
		u8(clamp(rgb.x, 0.0, 1.0) * 255.0 + 0.5),
		u8(clamp(rgb.y, 0.0, 1.0) * 255.0 + 0.5),
		u8(clamp(rgb.z, 0.0, 1.0) * 255.0 + 0.5),
		u8(clamp(a, 0.0, 1.0) * 255.0 + 0.5),
	}
}

atlas_put_px :: proc(p: ^Atlas_Pixels, x, y: int, alb, emi, nrm: [3]f32, alpha: f32) {
	if x < 0 || y < 0 || x >= ATLAS_W || y >= ATLAS_H {
		return
	}
	idx := y * ATLAS_W + x
	n := linalg.normalize(nrm)
	p.albedo[idx] = to_u8_rgba(alb, alpha)
	p.emissive[idx] = to_u8_rgba(emi, 1.0)
	p.normal[idx] = to_u8_rgba(n * 0.5 + 0.5, 1.0)
}

atlas_set_rect :: proc(rects: ^[Sprite_ID]Sprite_Rect, id: Sprite_ID, x, y, w, h: int) {
	rects[id] = Sprite_Rect{
		uv_min  = {f32(x) / f32(ATLAS_W), f32(y) / f32(ATLAS_H)},
		uv_size = {f32(w) / f32(ATLAS_W), f32(h) / f32(ATLAS_H)},
		px_size = {f32(w), f32(h)},
	}
}

bake_atlas_pixels :: proc(allocator := context.allocator) -> (Atlas_Pixels, [Sprite_ID]Sprite_Rect) {
	total := ATLAS_W * ATLAS_H
	px := Atlas_Pixels{
		albedo   = make([][4]u8, total, allocator),
		emissive = make([][4]u8, total, allocator),
		normal   = make([][4]u8, total, allocator),
	}
	for i in 0 ..< total {
		px.albedo[i] = {0, 0, 0, 0}
		px.emissive[i] = {0, 0, 0, 255}
		px.normal[i] = {128, 128, 255, 255}
	}

	rects: [Sprite_ID]Sprite_Rect

	atlas_set_rect(&rects, .Bg_Brick, 0, 0, 32, 16)
	for ly in 0 ..< 16 {
		for lx in 0 ..< 32 {
			alb := [3]f32{0.055, 0.075, 0.115}
			nrm := [3]f32{0.0, 0.0, 1.0}
			bg_x := (lx + (ly / 8) * 4) % 16
			bg_y := ly % 8
			if bg_x == 0 || bg_y == 0 {
				alb *= 0.72
				nrm = {0.0, -0.3, 0.95}
			} else {
				n := atlas_hash21(math.floor(f32(lx) * 0.5), math.floor(f32(ly) * 0.5))
				alb += [3]f32{0.015, 0.02, 0.03} * n
			}
			atlas_put_px(&px, lx, ly, alb, {0, 0, 0}, nrm, 1.0)
		}
	}

	for mask in 0 ..< 16 {
		id := Sprite_ID(int(Sprite_ID.Tile_Solid_00) + mask)
		ox := (mask % 16) * 8
		oy := 24
		atlas_set_rect(&rects, id, ox, oy, 8, 8)
		air_up := (mask & 1) != 0
		air_down := (mask & 2) != 0
		air_left := (mask & 4) != 0
		air_right := (mask & 8) != 0

		for ly in 0 ..< 8 {
			for lx in 0 ..< 8 {
				alb := [3]f32{0.195, 0.215, 0.295}
				nx := f32(0.0)
				ny := f32(0.0)
				if air_up && ly <= 1 { ny -= 0.85 }
				if air_down && ly >= 6 { ny += 0.85 }
				if air_left && lx <= 1 { nx -= 0.85 }
				if air_right && lx >= 6 { nx += 0.85 }

				if ly == 0 || ly == 4 {
					ny -= 0.25
					alb *= 0.62
				} else if (ly < 4 && lx == 0) || (ly >= 4 && lx == 4) {
					nx -= 0.25
					alb *= 0.62
				}

				if air_up && ly <= 1 {
					alb = {0.14, 0.46, 0.34}
					if ly == 0 && ((lx & 1) == 0) {
						alb = {0.22, 0.62, 0.44}
					}
				}
				atlas_put_px(&px, ox + lx, oy + ly, alb, {0, 0, 0}, {nx, ny, 0.65}, 1.0)
			}
		}
	}

	for g in 0 ..< 4 {
		id := Sprite_ID(int(Sprite_ID.Grass_0) + g)
		ox := g * 8
		oy := 40
		atlas_set_rect(&rects, id, ox, oy, 8, 8)
		for ly in 4 ..< 8 {
			for lx in 0 ..< 8 {
				if (lx & 1) == 0 {
					bh := int(atlas_hash21(f32(g * 13 + lx), f32(g + 7)) * 4.0)
					if (8 - ly) <= bh + 1 {
						alb := [3]f32{0.18, 0.55, 0.38}
						if (8 - ly) == bh + 1 {
							alb = {0.23, 0.64, 0.44}
						}
						atlas_put_px(&px, ox + lx, oy + ly, alb, {0, 0, 0}, {0.0, -0.75, 0.6}, 1.0)
					}
				}
			}
		}
	}

	atlas_set_rect(&rects, .Vine_Seg, 40, 40, 8, 8)
	for ly in 0 ..< 8 {
		for lx in 0 ..< 8 {
			dx := f32(lx) - 3.5
			if abs(dx) < 1.15 {
				alb := [3]f32{0.11, 0.36, 0.26}
				if (ly == 2 && lx == 3) || (ly == 6 && lx == 4) {
					alb = {0.16, 0.46, 0.32}
				}
				sgn := dx < 0 ? f32(-1.0) : f32(1.0)
				atlas_put_px(&px, 40 + lx, 40 + ly, alb, {0, 0, 0}, {sgn * 0.5, -0.2, 0.85}, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Crystal, 56, 40, 8, 12)
	for ly in 0 ..< 12 {
		for lx in 0 ..< 8 {
			cx := f32(lx) - 3.5
			cy := f32(ly) - 6.5
			if abs(cx) < 4.0 && cy > -6.0 && cy <= 4.5 {
				if abs(cx) + max(f32(0.0), -cy) * 0.6 < 4.1 {
					alb := [3]f32{0.4, 0.95, 1.0}
					emi := [3]f32{0.35, 0.95, 1.0}
					nrm := [3]f32{cx * 0.25, -0.4, 0.85}
					atlas_put_px(&px, 56 + lx, 40 + ly, alb, emi, nrm, 1.0)
				}
			}
		}
	}

	atlas_set_rect(&rects, .Lantern, 72, 40, 8, 8)
	for ly in 0 ..< 8 {
		for lx in 0 ..< 8 {
			dx := f32(lx) - 3.5
			dy := f32(ly) - 3.5
			if abs(dx) <= 2.5 && abs(dy) <= 3.5 {
				alb := [3]f32{1.0, 0.82, 0.38}
				emi := [3]f32{1.0, 0.72, 0.25}
				nrm := [3]f32{dx * 0.3, dy * 0.2, 0.9}
				atlas_put_px(&px, 72 + lx, 40 + ly, alb, emi, nrm, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Chain, 88, 40, 4, 8)
	for ly in 0 ..< 8 {
		for lx in 0 ..< 4 {
			if lx == 1 || lx == 2 {
				shade := (ly & 1) == 0 ? f32(1.0) : f32(0.82)
				atlas_put_px(&px, 88 + lx, 40 + ly, [3]f32{0.35, 0.38, 0.45} * shade, {0, 0, 0}, {0.0, 0.0, 1.0}, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Player_Blob, 96, 40, 12, 12)
	for ly in 0 ..< 12 {
		for lx in 0 ..< 12 {
			dx := f32(lx) - 5.5
			dy := f32(ly) - 5.5
			if math.hypot(dx, dy) < 5.2 {
				alb := [3]f32{0.96, 0.94, 0.92}
				emi := [3]f32{0.22, 0.25, 0.32}
				nrm := [3]f32{dx / 5.2, dy / 5.2, 0.8}
				eye_l := abs(dx - (-0.4)) < 0.9 && abs(dy - (-0.8)) < 1.1
				eye_r := abs(dx - (3.0)) < 0.9 && abs(dy - (-0.8)) < 1.1
				if eye_l || eye_r {
					alb = {0.08, 0.08, 0.14}
					emi = {0, 0, 0}
				}
				atlas_put_px(&px, 96 + lx, 40 + ly, alb, emi, nrm, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Firefly, 112, 40, 4, 4)
	for ly in 0 ..< 4 {
		for lx in 0 ..< 4 {
			dx := f32(lx) - 1.5
			dy := f32(ly) - 1.5
			if math.hypot(dx, dy) < 1.6 {
				atlas_put_px(&px, 112 + lx, 40 + ly, {1.0, 1.0, 1.0}, {1.0, 1.0, 1.0}, {0.0, 0.0, 1.0}, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Dust_Mote, 120, 40, 2, 2)
	atlas_put_px(&px, 120, 40, {1.0, 1.0, 1.0}, {1.0, 1.0, 1.0}, {0.0, 0.0, 1.0}, 1.0)

	atlas_set_rect(&rects, .Glow_Mushroom, 128, 40, 8, 8)
	for ly in 0 ..< 8 {
		for lx in 0 ..< 8 {
			dx := f32(lx) - 3.5
			if ly <= 4 {
				dy := f32(ly) - 3.5
				if dx * dx / 11.0 + dy * dy / 7.5 <= 1.0 && ly <= 4 {
					alb := [3]f32{0.85, 0.42, 0.95}
					emi := [3]f32{0.75, 0.30, 0.90}
					if ly == 2 && (lx == 2 || lx == 5) {
						alb = {1.0, 0.85, 1.0}
						emi = {1.0, 0.78, 1.0}
					}
					atlas_put_px(&px, 128 + lx, 40 + ly, alb, emi, {dx * 0.25, -0.5, 0.82}, 1.0)
				}
			} else if lx == 3 || lx == 4 {
				atlas_put_px(&px, 128 + lx, 40 + ly, {0.55, 0.62, 0.72}, {0.10, 0.16, 0.22}, {dx * 0.4, 0.0, 0.9}, 1.0)
			}
		}
	}

	atlas_set_rect(&rects, .Glass_Pane, 144, 40, 8, 24)
	for ly in 0 ..< 24 {
		for lx in 0 ..< 8 {
			edge := lx == 0 || lx == 7 || ly == 0 || ly == 23
			rib := ly == 8 || ly == 16
			alb := [3]f32{0.92, 0.96, 1.0}
			emi := [3]f32{0.28, 0.30, 0.34}
			nx := lx == 0 ? f32(-0.65) : (lx == 7 ? f32(0.65) : (f32(lx) - 3.5) * 0.10)
			ny := ly == 0 ? f32(-0.65) : (ly == 23 ? f32(0.65) : f32(0.0))
			if edge || rib {
				alb = {0.72, 0.78, 0.86}
				emi = {0.10, 0.12, 0.15}
			} else if lx == 2 || lx == 3 {
				alb = {1.0, 1.0, 1.0}
				emi = {0.42, 0.45, 0.50}
			}
			atlas_put_px(&px, 144 + lx, 40 + ly, alb, emi, {nx, ny, 0.85}, 1.0)
		}
	}

	atlas_set_rect(&rects, .Neon_Tube, 160, 40, 24, 6)
	for ly in 0 ..< 6 {
		for lx in 0 ..< 24 {
			cap := lx <= 1 || lx >= 22
			ny := (f32(ly) - 2.5) * 0.35
			if cap {
				atlas_put_px(&px, 160 + lx, 40 + ly, {0.26, 0.30, 0.38}, {0.0, 0.0, 0.0}, {lx <= 1 ? -0.6 : 0.6, ny, 0.75}, 1.0)
			} else {
				core := ly == 2 || ly == 3
				alb := core ? [3]f32{0.96, 1.0, 1.0} : [3]f32{0.62, 0.90, 0.98}
				emi := core ? [3]f32{1.0, 1.0, 1.0} : [3]f32{0.58, 0.78, 0.85}
				atlas_put_px(&px, 160 + lx, 40 + ly, alb, emi, {0.0, ny, 0.90}, 1.0)
			}
		}
	}

	bake_darkwood_atlas_pixels(&px, &rects)
	return px, rects
}

destroy_atlas_pixels :: proc(px: ^Atlas_Pixels) {
	delete(px.albedo)
	delete(px.emissive)
	delete(px.normal)
	px^ = {}
}

upload_atlas_texture :: proc(ctx: ^oregl.Context, data: [][4]u8, label: string) -> (oregl.Texture_Handle, bool) {
	return oregl.texture_create(ctx, oregl.Texture_Desc{
		format     = .RGBA8,
		width      = ATLAS_W,
		height     = ATLAS_H,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = true,
		data       = slice.to_bytes(data),
		label      = label,
	})
}

bake_and_upload_atlas :: proc(ctx: ^oregl.Context) -> (Sprite_Atlas, bool) {
	px, rects := bake_atlas_pixels()
	defer destroy_atlas_pixels(&px)

	atlas := Sprite_Atlas{rects = rects}
	ok: bool
	atlas.albedo, ok = upload_atlas_texture(ctx, px.albedo, "render2d_atlas_albedo")
	if !ok {
		return {}, false
	}
	atlas.emissive, ok = upload_atlas_texture(ctx, px.emissive, "render2d_atlas_emissive")
	if !ok {
		destroy_sprite_atlas(ctx, &atlas)
		return {}, false
	}
	atlas.normal, ok = upload_atlas_texture(ctx, px.normal, "render2d_atlas_normal")
	if !ok {
		destroy_sprite_atlas(ctx, &atlas)
		return {}, false
	}
	return atlas, true
}

destroy_sprite_atlas :: proc(ctx: ^oregl.Context, atlas: ^Sprite_Atlas) {
	if ctx == nil {
		return
	}
	if atlas.albedo.id != 0 { oregl.texture_destroy(ctx, atlas.albedo) }
	if atlas.emissive.id != 0 { oregl.texture_destroy(ctx, atlas.emissive) }
	if atlas.normal.id != 0 { oregl.texture_destroy(ctx, atlas.normal) }
	atlas^ = {}
}
