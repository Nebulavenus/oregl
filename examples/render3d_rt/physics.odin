package render3d_rt

import "core:math"

Physics_World :: struct {
	bodies:           [MAX_BODIES]Body,
	num_bodies:       int,
	awake_bodies:     int,
	banners:          [NUM_BANNERS]Banner,
	guard:            Guard_State,
	sparks:           [MAX_SPARKS]Spark,
	num_sparks:       int,
	orb_color_toggle: int,
	rng:              RNG,
	sim_time:         f32,
	accum_dt:         f32,
}

physics_init :: proc(pw: ^Physics_World, preset: Preset_Kind = .Courtyard) {
	pw^ = {}
	pw.rng.state = 0x51C0FFEE
	pw.guard.enabled = true
	load_preset(pw, preset)
}

create_banner :: proc(anchor_x, anchor_y, anchor_z, facing_dir: f32) -> Banner {
	b: Banner
	width: f32 = 1.35
	height: f32 = 2.85
	dx := width / f32(CLOTH_COLS - 1)
	dy := height / f32(CLOTH_ROWS - 1)

	for r in 0 ..< CLOTH_ROWS {
		for c in 0 ..< CLOTH_COLS {
			off := (f32(c) - f32(CLOTH_COLS - 1) * 0.5) * dx
			pos := [3]f32{anchor_x, anchor_y - f32(r) * dy, anchor_z + off * facing_dir}
			idx := r * CLOTH_COLS + c
			b.nodes[idx] = Cloth_Node{
				pos        = pos,
				prev       = pos,
				frame_prev = pos,
				inv_mass   = r == 0 ? 0.0 : 1.0,
			}
		}
	}

	add_link :: proc(b: ^Banner, i, j: int, stiffness: f32) {
		if b.num_links >= len(b.links) {
			return
		}
		rest := v3_len(v3_sub(b.nodes[i].pos, b.nodes[j].pos))
		b.links[b.num_links] = Cloth_Link{i = i, j = j, rest = rest, stiffness = stiffness}
		b.num_links += 1
	}

	for r in 0 ..< CLOTH_ROWS {
		for c in 0 ..< CLOTH_COLS {
			idx := r * CLOTH_COLS + c
			if c + 1 < CLOTH_COLS {
				add_link(&b, idx, idx + 1, 0.92)
			}
			if r + 1 < CLOTH_ROWS {
				add_link(&b, idx, idx + CLOTH_COLS, 0.96)
			}
			if c + 1 < CLOTH_COLS && r + 1 < CLOTH_ROWS {
				add_link(&b, idx, idx + CLOTH_COLS + 1, 0.45)
				add_link(&b, idx + 1, idx + CLOTH_COLS, 0.45)
			}
		}
	}
	update_banner_aabb(&b)
	return b
}

reset_banners :: proc(pw: ^Physics_World) {
	pw.banners[0] = create_banner(-6.6, 5.2, -3.5, 1.0)
	pw.banners[1] = create_banner( 6.6, 5.2, -3.5, -1.0)
}

wake_all_bodies :: proc(pw: ^Physics_World) {
	for i in 0 ..< pw.num_bodies {
		pw.bodies[i].sleeping = false
		pw.bodies[i].sleep_timer = 0
	}
}

compute_inv_inertia :: proc(kind: Body_Kind, half: [3]f32, radius: f32, inv_mass: f32) -> [3]f32 {
	if inv_mass <= 0 {
		return {0, 0, 0}
	}
	mass := 1.0 / inv_mass
	if kind == .Orb_Fire || kind == .Orb_Ice || kind == .Slime {
		i_sph := 0.4 * mass * radius * radius
		inv_i := i_sph > 1e-5 ? 1.0 / i_sph : 0.0
		return {inv_i, inv_i, inv_i}
	}
	sx := half[0] * 2.0
	sy := half[1] * 2.0
	sz := half[2] * 2.0
	ix := (1.0 / 12.0) * mass * (sy * sy + sz * sz)
	iy := (1.0 / 12.0) * mass * (sx * sx + sz * sz)
	iz := (1.0 / 12.0) * mass * (sx * sx + sy * sy)
	return {
		ix > 1e-5 ? 1.0 / ix : 0.0,
		iy > 1e-5 ? 1.0 / iy : 0.0,
		iz > 1e-5 ? 1.0 / iz : 0.0,
	}
}

apply_world_angular_impulse :: proc(b: ^Body, r: [3]f32, impulse: [3]f32) {
	torque := v3_cross(r, impulse)
	local_t := q_inv_rot(b.quat, torque)
	local_dw := [3]f32{
		local_t[0] * b.inv_inertia[0],
		local_t[1] * b.inv_inertia[1],
		local_t[2] * b.inv_inertia[2],
	}
	dw := q_rot(b.quat, local_dw)
	b.ang_vel = v3_add(b.ang_vel, dw)
	spd := v3_len(b.ang_vel)
	if spd > 14.0 {
		b.ang_vel = v3_scale(b.ang_vel, 14.0 / spd)
	}
}

spawn_body :: proc(
	pw: ^Physics_World,
	kind: Body_Kind,
	pos: [3]f32,
	vel: [3]f32 = {0, 0, 0},
	ang_vel: Maybe([3]f32) = nil,
	custom_half: Maybe([3]f32) = nil,
) -> ^Body {
	if pw.num_bodies >= MAX_BODIES {
		for i in 1 ..< MAX_BODIES {
			pw.bodies[i - 1] = pw.bodies[i]
		}
		pw.num_bodies = MAX_BODIES - 1
	}

	type_id := kind
	half := [3]f32{0.46, 0.46, 0.46}
	radius: f32 = 0.65
	inv_mass: f32 = 1.0
	restitution: f32 = 0.2
	friction: f32 = 0.72

	switch kind {
	case .Crate:
		if ch, has := custom_half.?; has {
			half = ch
		} else {
			half = {0.48, 0.48, 0.48}
		}
		radius = v3_len(half)
		inv_mass = 1.0
		friction = 0.82
	case .Sword:
		half = {0.10, 0.04, 1.05}
		radius = 1.08
		inv_mass = 1.25
		restitution = 0.25
		friction = 0.55
	case .Orb_Fire, .Orb_Ice:
		type_id = (pw.orb_color_toggle % 2 == 0) ? .Orb_Fire : .Orb_Ice
		pw.orb_color_toggle += 1
		half = {0.34, 0.34, 0.34}
		radius = 0.34
		inv_mass = 1.4
		restitution = 0.52
		friction = 0.35
	case .Slime:
		half = {0.48, 0.48, 0.48}
		radius = 0.48
		inv_mass = 1.1
		restitution = 0.62
		friction = 0.40
	case .Keg:
		half = {0.36, 0.52, 0.36}
		radius = 0.63
		inv_mass = 0.75
		restitution = 0.18
		friction = 0.78
	}

	init_quat := [4]f32{0, 0, 0, 1}
	if kind == .Sword {
		init_quat = q_from_axis_angle({0, 1, 0}, rng_f32(&pw.rng) * math.PI * 2.0)
	}
	av: [3]f32
	if a, has := ang_vel.?; has {
		av = a
	} else {
		av = {
			(rng_f32(&pw.rng) - 0.5) * 1.2,
			(rng_f32(&pw.rng) - 0.5) * 1.2,
			(rng_f32(&pw.rng) - 0.5) * 1.2,
		}
	}

	idx := pw.num_bodies
	pw.num_bodies += 1
	pw.bodies[idx] = Body{
		type_id         = type_id,
		pos             = pos,
		frame_prev_pos  = pos,
		vel             = vel,
		quat            = init_quat,
		frame_prev_quat = init_quat,
		ang_vel         = av,
		half            = half,
		radius          = radius,
		inv_mass        = inv_mass,
		inv_inertia     = compute_inv_inertia(type_id, half, radius, inv_mass),
		restitution     = restitution,
		friction        = friction,
		squash_y        = 1.0,
		squash_vel      = 0.0,
		prev_scale      = half,
		curr_scale      = half,
		sleep_timer     = 0,
		sleeping        = false,
	}

	for i in 0 ..< idx {
		if v3_len(v3_sub(pw.bodies[i].pos, pos)) < pw.bodies[i].radius + radius + 1.8 {
			pw.bodies[i].sleeping = false
			pw.bodies[i].sleep_timer = 0
		}
	}
	return &pw.bodies[idx]
}

load_preset :: proc(pw: ^Physics_World, preset: Preset_Kind) {
	pw.num_bodies = 0
	pw.orb_color_toggle = 0
	pw.num_sparks = 0
	pw.rng.state = 0x51C0FFEE
	pw.sim_time = 0
	pw.accum_dt = 0
	pw.guard.phase = 0
	reset_banners(pw)
	update_guard(pw, 0.0)
	for i in 0 ..< GUARD_BONES {
		pw.guard.bones[i].prev_pos = pw.guard.bones[i].pos
		pw.guard.bones[i].prev_quat = pw.guard.bones[i].quat
	}

	switch preset {
	case .Courtyard:
		spawn_body(pw, .Crate, {-3.4, 0.50, -1.6}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Crate, {-2.4, 0.50, -1.7}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Crate, {-2.9, 1.48, -1.65}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Keg, {3.2, 0.54, -1.2}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Keg, {4.05, 0.54, -1.5}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Keg, {3.6, 1.60, -1.35}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Sword, {-2.0, 1.1, 1.2}, {0, 0, 0}, [3]f32{0.2, 0.1, 0.3})
		spawn_body(pw, .Sword, {1.8, 1.0, 1.7}, {0, 0, 0}, [3]f32{-0.3, 0.2, 0.1})
		spawn_body(pw, .Orb_Fire, {-0.45, 0.75, -0.35}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Orb_Fire, { 0.45, 0.75, -0.25}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Orb_Fire, { 0.0,  1.45, -0.30}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Slime, {-1.5, 1.6, 2.2}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Slime, { 1.3, 1.8, 2.0}, {0, 0, 0}, [3]f32{0, 0, 0})
	case .Jenga:
		layers :: 7
		w: f32 = 0.32
		h: f32 = 0.24
		l: f32 = 0.96
		for y in 0 ..< layers {
			py := 0.25 + f32(y) * (h * 2.01)
			rot := (y % 2) == 1
			for k := -1; k <= 1; k += 1 {
				off := f32(k) * (w * 2.06)
				p := rot ? [3]f32{0, py, -3.5 + off} : [3]f32{off, py, -3.5}
				ch := rot ? [3]f32{l, h, w} : [3]f32{w, h, l}
				b := spawn_body(pw, .Crate, p, {0, 0, 0}, [3]f32{0, 0, 0}, ch)
				b.friction = 0.95
				b.restitution = 0.02
			}
		}
		spawn_body(pw, .Orb_Fire, {-0.4, 0.7, -0.3}, {0, 0, 0}, [3]f32{0, 0, 0})
		spawn_body(pw, .Orb_Fire, { 0.4, 0.7, -0.3}, {0, 0, 0}, [3]f32{0, 0, 0})
	case .Basin:
		for i in 0 ..< 12 {
			ang := (f32(i) / 12.0) * math.PI * 2.0
			r := 0.25 + f32(i % 3) * 0.28
			spawn_body(pw, .Orb_Fire, {math.cos(ang) * r, 0.8 + f32(i) * 0.32, -0.3 + math.sin(ang) * r})
		}
		for i in 0 ..< 4 {
			spawn_body(pw, .Slime, {-2.5 + f32(i) * 1.6, 1.5 + f32(i) * 0.4, 1.8})
		}
		spawn_body(pw, .Sword, {-2.2, 1.4, -0.4})
		spawn_body(pw, .Sword, { 2.2, 1.4, -0.4})
	case .Stress:
		kinds := [5]Body_Kind{.Crate, .Keg, .Slime, .Orb_Fire, .Sword}
		for i in 0 ..< 52 {
			rx := (rng_f32(&pw.rng) - 0.5) * 9.0
			ry := 1.2 + f32(i / 6) * 1.05
			rz := -4.5 + rng_f32(&pw.rng) * 7.5
			spawn_body(pw, kinds[i % 5], {rx, ry, rz})
		}
	}
	pw.awake_bodies = pw.num_bodies
	for _ in 0 ..< 12 {
		step_sparks(pw, FIXED_PHYSICS_DT, 0.60)
	}
}

launch_projectile :: proc(pw: ^Physics_World, cam: ^Camera, kind: Body_Kind) {
	spawn_pos := v3_add(cam.pos, v3_scale(cam.fwd, 1.35))
	launch_vel := v3_add(v3_scale(cam.fwd, 14.5), {0, 2.2, 0})
	spin := [3]f32{
		(rng_f32(&pw.rng) - 0.5) * 6.0,
		(rng_f32(&pw.rng) - 0.5) * 6.0,
		(rng_f32(&pw.rng) - 0.5) * 6.0,
	}
	spawn_body(pw, kind, spawn_pos, launch_vel, spin)
}

drop_eight :: proc(pw: ^Physics_World, kind: Body_Kind) {
	for i in 0 ..< 8 {
		spawn_body(pw, kind, {
			(rng_f32(&pw.rng) - 0.5) * 4.5,
			2.5 + f32(i) * 0.65,
			-1.5 + (rng_f32(&pw.rng) - 0.5) * 3.5,
		})
	}
}

get_obb_extent_along_axis :: proc(b: ^Body, axis: [3]f32) -> f32 {
	if b.type_id == .Orb_Fire || b.type_id == .Orb_Ice || b.type_id == .Slime {
		sy := b.type_id == .Slime ? b.squash_y : 1.0
		return b.radius * (abs(axis[1]) > 0.7 ? sy : (1.0 / math.sqrt(max(f32(0.5), sy))))
	}
	local_axis := q_inv_rot(b.quat, axis)
	return abs(local_axis[0]) * b.half[0] +
	       abs(local_axis[1]) * b.half[1] +
	       abs(local_axis[2]) * b.half[2]
}

collide_body_with_aabb :: proc(b: ^Body, box_c, box_h: [3]f32, dt_sub: f32) {
	is_sphere := b.type_id == .Orb_Fire || b.type_id == .Orb_Ice || b.type_id == .Slime
	dx := b.pos[0] - box_c[0]
	dy := b.pos[1] - box_c[1]
	dz := b.pos[2] - box_c[2]

	cx := clamp(dx, -box_h[0], box_h[0])
	cy := clamp(dy, -box_h[1], box_h[1])
	cz := clamp(dz, -box_h[2], box_h[2])

	px := dx - cx
	py := dy - cy
	pz := dz - cz
	dist_sq := px * px + py * py + pz * pz

	nx: f32 = 0
	ny: f32 = 1
	nz: f32 = 0
	pen: f32 = 0

	if dist_sq > 1e-8 {
		dist := math.sqrt(dist_sq)
		nx = px / dist
		ny = py / dist
		nz = pz / dist
		ext: f32
		if is_sphere {
			ext = b.type_id == .Slime ? b.radius * (abs(ny) > 0.7 ? b.squash_y : 1.0 / math.sqrt(max(f32(0.5), b.squash_y))) : b.radius
		} else {
			ext = get_obb_extent_along_axis(b, {nx, ny, nz})
		}
		pen = ext - dist
	} else {
		ox := box_h[0] - abs(dx)
		oy := box_h[1] - abs(dy)
		oz := box_h[2] - abs(dz)
		if oy <= ox && oy <= oz {
			ny = dy >= 0 ? 1 : -1
			pen = oy + get_obb_extent_along_axis(b, {0, ny, 0})
		} else if ox <= oz {
			nx = dx >= 0 ? 1 : -1
			pen = ox + get_obb_extent_along_axis(b, {nx, 0, 0})
		} else {
			nz = dz >= 0 ? 1 : -1
			pen = oz + get_obb_extent_along_axis(b, {0, 0, nz})
		}
	}

	if pen > 0.0 {
		b.pos[0] += nx * pen
		b.pos[1] += ny * pen
		b.pos[2] += nz * pen

		n := [3]f32{nx, ny, nz}
		ext := get_obb_extent_along_axis(b, n)
		r_arm := v3_scale(n, -ext)
		v_contact := v3_add(b.vel, v3_cross(b.ang_vel, r_arm))
		vn := v3_dot(v_contact, n)
		if vn < 0.0 {
			if b.type_id == .Slime && abs(ny) > 0.6 && vn < -1.2 {
				b.squash_vel -= min(f32(3.5), abs(vn) * 0.55)
			}
			bounce := abs(vn) > 1.0 ? b.restitution : 0.0
			jn := -(1.0 + bounce) * vn
			b.vel[0] += nx * jn
			b.vel[1] += ny * jn
			b.vel[2] += nz * jn

			vn_new := b.vel[0] * nx + b.vel[1] * ny + b.vel[2] * nz
			vtx := b.vel[0] - vn_new * nx
			vty := b.vel[1] - vn_new * ny
			vtz := b.vel[2] - vn_new * nz
			fric := max(f32(0.0), 1.0 - b.friction * 10.0 * dt_sub)
			dv_t := [3]f32{-vtx * (1.0 - fric), -vty * (1.0 - fric), -vtz * (1.0 - fric)}
			b.vel = v3_add(b.vel, dv_t)
			if !is_sphere && abs(vn) > 0.4 {
				apply_world_angular_impulse(b, r_arm, v3_scale(dv_t, 0.35 / max(b.inv_mass, 0.01)))
			}

			if ny > 0.7 && !is_sphere {
				damp := max(f32(0.0), 1.0 - 7.5 * dt_sub)
				b.ang_vel = v3_scale(b.ang_vel, damp)
				up_local := q_rot(b.quat, {0, 1, 0})
				align := v3_cross(up_local, {0, 1, 0})
				if abs(up_local[1]) > 0.72 {
					b.ang_vel[0] += align[0] * 3.5 * dt_sub
					b.ang_vel[2] += align[2] * 3.5 * dt_sub
				}
			} else if is_sphere && ny > 0.7 {
				b.ang_vel[0] = b.vel[2] / b.radius
				b.ang_vel[2] = -b.vel[0] / b.radius
			}
		}
	}
}

collide_body_with_static :: proc(b: ^Body, dt_sub: f32) {
	for i in 0 ..< STATIC_COUNT {
		sb := STATIC_BOXES[i]
		collide_body_with_aabb(b, sb.c, sb.h, dt_sub)
	}
	for bi in 0 ..< MAX_TLAS_INSTS {
		bp := BRAZIER_POSITIONS[bi]
		collide_body_with_aabb(b, {bp[0], bp[1] + 0.54, bp[2]}, {0.42, 0.54, 0.42}, dt_sub)
	}

	b.pos[0] = clamp(b.pos[0], f32(-7.3), f32(7.3))
	b.pos[2] = clamp(b.pos[2], f32(-9.0), f32(8.5))
	if b.pos[1] < 0.05 {
		b.pos[1] = 0.05
	}
}

collide_body_pair :: proc(a, b: ^Body) {
	if a.sleeping && b.sleeping {
		return
	}
	dx := b.pos[0] - a.pos[0]
	dy := b.pos[1] - a.pos[1]
	dz := b.pos[2] - a.pos[2]
	dist_sq := dx * dx + dy * dy + dz * dz
	max_r := a.radius + b.radius
	if dist_sq >= max_r * max_r {
		return
	}

	dist := math.sqrt(dist_sq)
	nx: f32 = 0
	ny: f32 = 1
	nz: f32 = 0
	if dist > 1e-5 {
		nx = dx / dist
		ny = dy / dist
		nz = dz / dist
	}

	n := [3]f32{nx, ny, nz}
	ext_a := get_obb_extent_along_axis(a, n)
	ext_b := get_obb_extent_along_axis(b, v3_scale(n, -1.0))
	pen := (ext_a + ext_b) - dist
	if pen <= 0.0 {
		return
	}

	w_sum := a.inv_mass + b.inv_mass
	if w_sum <= 0.0 {
		return
	}

	if a.sleeping || b.sleeping {
		rv := v3_len(v3_sub(b.vel, a.vel))
		if rv > 0.18 || pen > 0.015 {
			a.sleeping = false
			a.sleep_timer = 0
			b.sleeping = false
			b.sleep_timer = 0
		}
	}

	corr_a := pen * (a.inv_mass / w_sum)
	corr_b := pen * (b.inv_mass / w_sum)
	a.pos = v3_sub(a.pos, v3_scale(n, corr_a))
	b.pos = v3_add(b.pos, v3_scale(n, corr_b))

	ra := v3_scale(n, ext_a)
	rb := v3_scale(n, -ext_b)
	va := v3_add(a.vel, v3_cross(a.ang_vel, ra))
	vb := v3_add(b.vel, v3_cross(b.ang_vel, rb))
	rv := v3_sub(vb, va)
	rvn := v3_dot(rv, n)

	if rvn < 0.0 {
		e := abs(rvn) > 0.8 ? min(a.restitution, b.restitution) : 0.0
		j := -(1.0 + e) * rvn / w_sum
		j_vec := v3_scale(n, j)
		a.vel = v3_sub(a.vel, v3_scale(j_vec, a.inv_mass))
		b.vel = v3_add(b.vel, v3_scale(j_vec, b.inv_mass))

		vt := v3_sub(rv, v3_scale(n, rvn))
		fric := min(a.friction, b.friction) * 0.35
		jt := v3_scale(vt, fric / w_sum)
		a.vel = v3_add(a.vel, v3_scale(jt, a.inv_mass))
		b.vel = v3_sub(b.vel, v3_scale(jt, b.inv_mass))

		if abs(rvn) > 0.6 {
			apply_world_angular_impulse(a, ra, v3_scale(jt, 0.25))
			apply_world_angular_impulse(b, rb, v3_scale(jt, -0.25))
		}

		if a.type_id == .Slime && abs(rvn) > 1.0 {
			a.squash_vel -= 1.2
		}
		if b.type_id == .Slime && abs(rvn) > 1.0 {
			b.squash_vel -= 1.2
		}
	}
}

update_banner_aabb :: proc(b: ^Banner) {
	mn := [3]f32{1e9, 1e9, 1e9}
	mx := [3]f32{-1e9, -1e9, -1e9}
	for n in 0 ..< CLOTH_NODES {
		mn = v3_min(mn, b.nodes[n].pos)
		mx = v3_max(mx, b.nodes[n].pos)
	}
	b.aabb_min = v3_sub(mn, {0.15, 0.15, 0.15})
	b.aabb_max = v3_add(mx, {0.15, 0.15, 0.15})
}

update_guard :: proc(pw: ^Physics_World, dt: f32) {
	g := &pw.guard
	g.phase += dt * 0.65
	t := g.phase
	orbit_x := math.sin(t) * 3.8
	orbit_z := -0.3 + math.cos(t) * 3.4
	vx := math.cos(t) * 3.8
	vz := -math.sin(t) * 3.4
	yaw := math.atan2(vx, vz)
	stride := math.sin(t * 7.5)
	bob := abs(stride) * 0.06

	root_q := q_from_axis_angle({0, 1, 0}, yaw)
	base_pos := [3]f32{orbit_x, 0.92 + bob, orbit_z}

	place_bone :: proc(g: ^Guard_State, idx: int, root_pos: [3]f32, root_q: [4]f32, local_off: [3]f32, local_q: [4]f32, half: [3]f32, mat_mode: i32) {
		g.bones[idx].pos = v3_add(root_pos, q_rot(root_q, local_off))
		g.bones[idx].quat = q_mul(root_q, local_q)
		g.bones[idx].half = half
		g.bones[idx].mat_mode = mat_mode
	}

	id_q := [4]f32{0, 0, 0, 1}
	leg_l_q := q_from_axis_angle({1, 0, 0}, stride * 0.45)
	leg_r_q := q_from_axis_angle({1, 0, 0}, -stride * 0.45)
	arm_l_q := q_from_axis_angle({1, 0, 0}, -stride * 0.40)
	arm_r_q := q_from_axis_angle({1, 0, 0}, -0.35 + stride * 0.25)
	sword_q := q_mul(arm_r_q, q_from_axis_angle({1, 0, 0}, 0.55))

	place_bone(g, 0, base_pos, root_q, {0, 0.0, 0}, id_q, {0.22, 0.16, 0.14}, 12)
	place_bone(g, 1, base_pos, root_q, {0, 0.36, 0}, id_q, {0.26, 0.28, 0.16}, 6)
	place_bone(g, 2, base_pos, root_q, {0, 0.78, 0}, q_from_axis_angle({0, 1, 0}, math.sin(t * 2.0) * 0.2), {0.15, 0.16, 0.15}, 6)
	place_bone(g, 3, base_pos, root_q, {-0.14, -0.45, stride * 0.14}, leg_l_q, {0.10, 0.40, 0.10}, 12)
	place_bone(g, 4, base_pos, root_q, { 0.14, -0.45, -stride * 0.14}, leg_r_q, {0.10, 0.40, 0.10}, 12)
	place_bone(g, 5, base_pos, root_q, {-0.34, 0.30, -stride * 0.10}, arm_l_q, {0.09, 0.32, 0.09}, 6)
	place_bone(g, 6, base_pos, root_q, { 0.34, 0.32, 0.10 + stride * 0.08}, arm_r_q, {0.09, 0.32, 0.09}, 6)
	place_bone(g, 7, base_pos, root_q, { 0.38, 0.45, 0.52}, sword_q, {0.04, 0.03, 0.52}, 6)
	place_bone(g, 8, base_pos, root_q, {-0.36, 0.04, 0.18 - stride * 0.08}, id_q, {0.12, 0.14, 0.12}, 7)

	mn := [3]f32{1e9, 1e9, 1e9}
	mx := [3]f32{-1e9, -1e9, -1e9}
	for i in 0 ..< GUARD_BONES {
		r := v3_len(g.bones[i].half) + 0.08
		mn = v3_min(mn, v3_sub(g.bones[i].pos, {r, r, r}))
		mx = v3_max(mx, v3_add(g.bones[i].pos, {r, r, r}))
	}
	g.aabb_min = mn
	g.aabb_max = mx
}

emit_spark :: proc(pw: ^Physics_World, pos, vel, color: [3]f32, max_life, size: f32) {
	if pw.num_sparks >= MAX_SPARKS {
		return
	}
	pw.sparks[pw.num_sparks] = Spark{
		pos      = pos,
		vel      = vel,
		color    = color,
		life     = max_life,
		max_life = max_life,
		size     = size,
	}
	pw.num_sparks += 1
}

step_sparks :: proc(pw: ^Physics_World, dt: f32, wind: f32) {
	out_idx := 0
	for i in 0 ..< pw.num_sparks {
		sp := pw.sparks[i]
		sp.life -= dt
		if sp.life <= 0 {
			continue
		}
		sp.vel[0] += (wind * 0.55 + math.sin(pw.sim_time * 4.5 + sp.pos[1] * 3.0) * 0.65) * dt
		sp.vel[1] += 0.45 * dt
		sp.pos = v3_add(sp.pos, v3_scale(sp.vel, dt))
		pw.sparks[out_idx] = sp
		out_idx += 1
	}
	pw.num_sparks = out_idx

	for bi in 0 ..< MAX_TLAS_INSTS {
		bp := BRAZIER_POSITIONS[bi]
		if rng_f32(&pw.rng) < dt * 36.0 {
			emit_spark(
				pw,
				{bp[0] + (rng_f32(&pw.rng) - 0.5) * 0.24, bp[1] + 1.06, bp[2] + (rng_f32(&pw.rng) - 0.5) * 0.24},
				{(rng_f32(&pw.rng) - 0.5) * 0.5, 0.9 + rng_f32(&pw.rng) * 1.3, (rng_f32(&pw.rng) - 0.5) * 0.5},
				{1.0, 0.52 + rng_f32(&pw.rng) * 0.35, 0.12},
				0.55 + rng_f32(&pw.rng) * 0.75,
				0.09 + rng_f32(&pw.rng) * 0.08,
			)
		}
		if rng_f32(&pw.rng) < dt * 24.0 {
			emit_spark(
				pw,
				{bp[0] + (rng_f32(&pw.rng) - 0.5) * 0.16, bp[1] + 1.12, bp[2] + (rng_f32(&pw.rng) - 0.5) * 0.16},
				{(rng_f32(&pw.rng) - 0.5) * 0.25, 0.45 + rng_f32(&pw.rng) * 0.4, (rng_f32(&pw.rng) - 0.5) * 0.25},
				{1.0, 0.72, 0.22},
				0.28 + rng_f32(&pw.rng) * 0.22,
				0.18 + rng_f32(&pw.rng) * 0.09,
			)
		}
	}

	if pw.guard.enabled && rng_f32(&pw.rng) < dt * 24.0 {
		lp := pw.guard.bones[8].pos
		emit_spark(
			pw,
			{lp[0], lp[1] + 0.14, lp[2]},
			{(rng_f32(&pw.rng) - 0.5) * 0.4, 0.85 + rng_f32(&pw.rng) * 0.7, (rng_f32(&pw.rng) - 0.5) * 0.4},
			{1.0, 0.65, 0.18},
			0.5 + rng_f32(&pw.rng) * 0.4,
			0.08,
		)
	}

	for i in 0 ..< pw.num_bodies {
		b := &pw.bodies[i]
		if (b.type_id == .Orb_Fire || b.type_id == .Orb_Ice) && rng_f32(&pw.rng) < dt * 16.0 {
			col := b.type_id == .Orb_Fire ? [3]f32{1.0, 0.48, 0.10} : [3]f32{0.25, 0.85, 1.0}
			emit_spark(
				pw,
				v3_add(b.pos, {(rng_f32(&pw.rng) - 0.5) * 0.35, 0.28, (rng_f32(&pw.rng) - 0.5) * 0.35}),
				{(rng_f32(&pw.rng) - 0.5) * 0.55, 0.8 + rng_f32(&pw.rng) * 0.8, (rng_f32(&pw.rng) - 0.5) * 0.55},
				col,
				0.55 + rng_f32(&pw.rng) * 0.5,
				0.085,
			)
		}
	}
}

step_physics_one_fixed :: proc(pw: ^Physics_World, dt, wind_strength: f32, guard_enable: bool) {
	SUBSTEPS :: 6
	dt_sub := dt / f32(SUBSTEPS)
	gravity: f32 = -15.5
	pw.sim_time += dt
	pw.guard.enabled = guard_enable

	if guard_enable {
		update_guard(pw, dt)
	}

	for _ in 0 ..< SUBSTEPS {
		for i in 0 ..< pw.num_bodies {
			b := &pw.bodies[i]
			if b.sleeping {
				continue
			}
			b.vel[1] += gravity * dt_sub
			drag := 1.0 - 0.15 * dt_sub
			b.vel = v3_scale(b.vel, drag)
			b.pos = v3_add(b.pos, v3_scale(b.vel, dt_sub))

			wx, wy, wz := b.ang_vel[0], b.ang_vel[1], b.ang_vel[2]
			dq := [4]f32{
				0.5 * dt_sub * ( wx * b.quat[3] + wy * b.quat[2] - wz * b.quat[1]),
				0.5 * dt_sub * ( wy * b.quat[3] + wz * b.quat[0] - wx * b.quat[2]),
				0.5 * dt_sub * ( wz * b.quat[3] + wx * b.quat[1] - wy * b.quat[0]),
				0.5 * dt_sub * (-wx * b.quat[0] - wy * b.quat[1] - wz * b.quat[2]),
			}
			b.quat = q_norm({
				b.quat[0] + dq[0],
				b.quat[1] + dq[1],
				b.quat[2] + dq[2],
				b.quat[3] + dq[3],
			})

			if b.type_id == .Slime {
				spring_f := (1.0 - b.squash_y) * 85.0 - b.squash_vel * 7.5
				b.squash_vel += spring_f * dt_sub
				b.squash_y = clamp(b.squash_y + b.squash_vel * dt_sub, f32(0.55), f32(1.42))
			}
		}

		for _ in 0 ..< 2 {
			for i in 0 ..< pw.num_bodies {
				for j := i + 1; j < pw.num_bodies; j += 1 {
					collide_body_pair(&pw.bodies[i], &pw.bodies[j])
				}
			}
			for i in 0 ..< pw.num_bodies {
				if !pw.bodies[i].sleeping {
					collide_body_with_static(&pw.bodies[i], dt_sub)
				}
			}
		}

		for bi in 0 ..< NUM_BANNERS {
			banner := &pw.banners[bi]
			wind_dir: f32 = bi == 0 ? 1.0 : -1.0

			for n in 0 ..< CLOTH_NODES {
				nd := &banner.nodes[n]
				if nd.inv_mass == 0.0 {
					continue
				}
				vx := (nd.pos[0] - nd.prev[0]) * 0.992
				vy := (nd.pos[1] - nd.prev[1]) * 0.992
				vz := (nd.pos[2] - nd.prev[2]) * 0.992
				nd.prev = nd.pos

				gust := math.sin(pw.sim_time * 2.8 + nd.pos[1] * 1.4 + nd.pos[2] * 1.2 + f32(bi) * 2.1) * 0.65 + 0.55
				wx := wind_dir * wind_strength * 7.5 * gust
				wz := math.cos(pw.sim_time * 1.9 + nd.pos[1]) * wind_strength * 2.5

				nd.pos[0] += vx + wx * dt_sub * dt_sub
				nd.pos[1] += vy + (gravity * 0.65) * dt_sub * dt_sub
				nd.pos[2] += vz + wz * dt_sub * dt_sub

				for k in 0 ..< pw.num_bodies {
					b := &pw.bodies[k]
					cd := v3_sub(nd.pos, b.pos)
					r := b.radius + 0.14
					d2 := v3_dot(cd, cd)
					if d2 < r * r && d2 > 1e-6 {
						d := math.sqrt(d2)
						push := (r - d) / d
						nd.pos = v3_add(nd.pos, v3_scale(cd, push))
					}
				}
				if nd.pos[1] < 0.08 {
					nd.pos[1] = 0.08
				}
			}

			for li in 0 ..< banner.num_links {
				lk := banner.links[li]
				a := &banner.nodes[lk.i]
				b := &banner.nodes[lk.j]
				w_sum := a.inv_mass + b.inv_mass
				if w_sum == 0.0 {
					continue
				}
				dvec := v3_sub(b.pos, a.pos)
				d := v3_len(dvec)
				if d < 1e-6 {
					continue
				}
				diff := ((d - lk.rest) / d) * lk.stiffness
				wa := a.inv_mass / w_sum
				wb := b.inv_mass / w_sum
				a.pos = v3_add(a.pos, v3_scale(dvec, diff * wa))
				b.pos = v3_sub(b.pos, v3_scale(dvec, diff * wb))
			}
		}
	}

	awake := 0
	for i in 0 ..< pw.num_bodies {
		b := &pw.bodies[i]
		if !b.sleeping {
			lin_spd := v3_len(b.vel)
			ang_spd := v3_len(b.ang_vel)
			squash_idle := b.type_id != .Slime || (abs(b.squash_y - 1.0) < 0.015 && abs(b.squash_vel) < 0.05)
			if lin_spd < 0.06 && ang_spd < 0.08 && squash_idle {
				b.sleep_timer += dt
				if b.sleep_timer > 0.65 {
					b.sleeping = true
					b.vel = {0, 0, 0}
					b.ang_vel = {0, 0, 0}
				}
			} else {
				b.sleep_timer = 0
			}
		}
		if !b.sleeping {
			awake += 1
		}

		if b.type_id == .Slime {
			inv_sq := 1.0 / math.sqrt(max(f32(0.5), b.squash_y))
			b.curr_scale = {b.radius * inv_sq, b.radius * b.squash_y, b.radius * inv_sq}
		} else if b.type_id == .Orb_Fire || b.type_id == .Orb_Ice {
			b.curr_scale = {b.radius, b.radius, b.radius}
		} else {
			b.curr_scale = b.half
		}
	}
	pw.awake_bodies = awake

	for bi in 0 ..< NUM_BANNERS {
		update_banner_aabb(&pw.banners[bi])
	}

	step_sparks(pw, dt, wind_strength)
}

step_physics :: proc(pw: ^Physics_World, dt, wind_strength: f32, guard_enable: bool) {
	for i in 0 ..< pw.num_bodies {
		b := &pw.bodies[i]
		b.frame_prev_pos = b.pos
		b.frame_prev_quat = b.quat
		b.prev_scale = b.curr_scale
	}
	for bi in 0 ..< NUM_BANNERS {
		for n in 0 ..< CLOTH_NODES {
			pw.banners[bi].nodes[n].frame_prev = pw.banners[bi].nodes[n].pos
		}
	}
	for i in 0 ..< GUARD_BONES {
		pw.guard.bones[i].prev_pos = pw.guard.bones[i].pos
		pw.guard.bones[i].prev_quat = pw.guard.bones[i].quat
	}

	pw.accum_dt = min(pw.accum_dt + dt, FIXED_PHYSICS_DT * 6.0)
	for pw.accum_dt >= FIXED_PHYSICS_DT {
		step_physics_one_fixed(pw, FIXED_PHYSICS_DT, wind_strength, guard_enable)
		pw.accum_dt -= FIXED_PHYSICS_DT
	}
}
