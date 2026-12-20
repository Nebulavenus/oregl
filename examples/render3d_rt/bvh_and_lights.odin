package render3d_rt

import "core:math"

Mesh_Vertex :: struct {
	pos:  [3]f32,
	norm: [3]f32,
	uv:   [2]f32,
}

BLAS_Tri :: struct {
	v0: [3]f32,
	v1: [3]f32,
	v2: [3]f32,
}

BLAS_Node :: struct {
	aabb_min:      [3]f32,
	left_or_first: i32,
	aabb_max:      [3]f32,
	tri_count:     i32,
}

TLAS_Inst :: struct {
	pos:      [3]f32,
	yaw:      f32,
	scale:    f32,
	mat_mode: i32,
	aabb_min: [3]f32,
	aabb_max: [3]f32,
}

TLAS_Node :: struct {
	aabb_min:      [3]f32,
	left_or_first: i32,
	aabb_max:      [3]f32,
	inst_count:    i32,
}

Brazier_BLAS :: struct {
	verts:     [128]Mesh_Vertex,
	num_verts: int,
	indices:   [MAX_BLAS_TRIS * 3]u16,
	num_idx:   int,
	tris:      [MAX_BLAS_TRIS]BLAS_Tri,
	num_tris:  int,
	nodes:     [MAX_BLAS_NODES]BLAS_Node,
	num_nodes: int,
	local_min: [3]f32,
	local_max: [3]f32,
	node_tex:  [MAX_BLAS_NODES * 2][4]f32,
	tri_tex:   [MAX_BLAS_TRIS * 3][4]f32,
}

Scene_TLAS :: struct {
	insts:     [MAX_TLAS_INSTS]TLAS_Inst,
	num_insts: int,
	nodes:     [MAX_TLAS_NODES]TLAS_Node,
	num_nodes: int,
	root_min:  [3]f32,
	root_max:  [3]f32,
	node_tex:  [MAX_TLAS_NODES * 2][4]f32,
	inst_tex:  [MAX_TLAS_INSTS * 2][4]f32,
}

brazier_add_quad :: proc(
	b: ^Brazier_BLAS,
	p0, p1, p2, p3: [3]f32,
	u0, v0, u1, v1: f32,
) {
	n := v3_norm(v3_cross(v3_sub(p1, p0), v3_sub(p2, p0)))
	base := u16(b.num_verts)
	b.verts[b.num_verts + 0] = {pos = p0, norm = n, uv = {u0, v0}}
	b.verts[b.num_verts + 1] = {pos = p1, norm = n, uv = {u1, v0}}
	b.verts[b.num_verts + 2] = {pos = p2, norm = n, uv = {u1, v1}}
	b.verts[b.num_verts + 3] = {pos = p3, norm = n, uv = {u0, v1}}
	b.num_verts += 4

	b.indices[b.num_idx + 0] = base
	b.indices[b.num_idx + 1] = base + 1
	b.indices[b.num_idx + 2] = base + 2
	b.indices[b.num_idx + 3] = base
	b.indices[b.num_idx + 4] = base + 2
	b.indices[b.num_idx + 5] = base + 3
	b.num_idx += 6

	if b.num_tris + 2 <= MAX_BLAS_TRIS {
		b.tris[b.num_tris + 0] = {v0 = p0, v1 = p1, v2 = p2}
		b.tris[b.num_tris + 1] = {v0 = p0, v1 = p2, v2 = p3}
		b.num_tris += 2
	}
}

build_brazier_blas :: proc(b: ^Brazier_BLAS) {
	b^ = {}
	sides :: 6
	rings := [4][2]f32{
		{0.34, 0.00},
		{0.18, 0.72},
		{0.44, 1.08},
		{0.26, 0.96},
	}

	ring_pts: [4][sides][3]f32
	for ri in 0 ..< 4 {
		r := rings[ri][0]
		y := rings[ri][1]
		for si in 0 ..< sides {
			ang := -f32(si) * (2.0 * math.PI / f32(sides))
			ring_pts[ri][si] = {math.cos(ang) * r, y, math.sin(ang) * r}
		}
	}

	for ri in 0 ..< 3 {
		for si in 0 ..< sides {
			sn := (si + 1) % sides
			p0 := ring_pts[ri][si]
			p1 := ring_pts[ri][sn]
			p2 := ring_pts[ri + 1][sn]
			p3 := ring_pts[ri + 1][si]
			u0 := f32(si) / f32(sides)
			u1 := f32(si + 1) / f32(sides)
			v0 := f32(ri) / 3.0
			v1 := f32(ri + 1) / 3.0
			brazier_add_quad(b, p0, p1, p2, p3, u0, v0, u1, v1)
		}
	}

	brazier_add_quad(
		b,
		ring_pts[3][0], ring_pts[3][1], ring_pts[3][2], ring_pts[3][3],
		0, 0, 1, 1,
	)
	brazier_add_quad(
		b,
		ring_pts[3][0], ring_pts[3][3], ring_pts[3][4], ring_pts[3][5],
		0, 0, 1, 1,
	)

	b.num_nodes = 1
	b.nodes[0] = BLAS_Node{left_or_first = 0, tri_count = i32(b.num_tris)}
	blas_update_bounds(b, 0)
	blas_subdivide(b, 0)

	b.local_min = b.nodes[0].aabb_min
	b.local_max = b.nodes[0].aabb_max

	for i in 0 ..< b.num_nodes {
		nd := b.nodes[i]
		b.node_tex[i] = {nd.aabb_min[0], nd.aabb_min[1], nd.aabb_min[2], f32(nd.left_or_first)}
		b.node_tex[MAX_BLAS_NODES + i] = {nd.aabb_max[0], nd.aabb_max[1], nd.aabb_max[2], f32(nd.tri_count)}
	}
	for i in 0 ..< b.num_tris {
		tr := b.tris[i]
		e1 := v3_sub(tr.v1, tr.v0)
		e2 := v3_sub(tr.v2, tr.v0)
		b.tri_tex[i] = {tr.v0[0], tr.v0[1], tr.v0[2], 0}
		b.tri_tex[MAX_BLAS_TRIS + i] = {e1[0], e1[1], e1[2], 0}
		b.tri_tex[MAX_BLAS_TRIS * 2 + i] = {e2[0], e2[1], e2[2], 0}
	}
}

blas_update_bounds :: proc(b: ^Brazier_BLAS, node_idx: int) {
	nd := &b.nodes[node_idx]
	mn := [3]f32{1e9, 1e9, 1e9}
	mx := [3]f32{-1e9, -1e9, -1e9}
	first := int(nd.left_or_first)
	count := int(nd.tri_count)
	for i in 0 ..< count {
		tr := b.tris[first + i]
		mn = v3_min(mn, v3_min(tr.v0, v3_min(tr.v1, tr.v2)))
		mx = v3_max(mx, v3_max(tr.v0, v3_max(tr.v1, tr.v2)))
	}
	nd.aabb_min = mn
	nd.aabb_max = mx
}

aabb_surface_area :: proc(mn, mx: [3]f32) -> f32 {
	e := v3_sub(mx, mn)
	return max(f32(0.0), e[0] * e[1] + e[1] * e[2] + e[2] * e[0])
}

blas_subdivide :: proc(b: ^Brazier_BLAS, node_idx: int) {
	nd := &b.nodes[node_idx]
	if nd.tri_count <= 4 || b.num_nodes + 2 > MAX_BLAS_NODES {
		return
	}

	first := int(nd.left_or_first)
	count := int(nd.tri_count)
	parent_cost := f32(count) * aabb_surface_area(nd.aabb_min, nd.aabb_max)

	best_axis := -1
	best_pos: f32 = 0
	best_cost := parent_cost

	BINS :: 8
	for axis in 0 ..< 3 {
		c_min: f32 = 1e9
		c_max: f32 = -1e9
		for i in 0 ..< count {
			tr := b.tris[first + i]
			cent := (tr.v0[axis] + tr.v1[axis] + tr.v2[axis]) / 3.0
			c_min = min(c_min, cent)
			c_max = max(c_max, cent)
		}
		if c_max - c_min < 1e-5 {
			continue
		}
		for bi in 1 ..< BINS {
			split := c_min + (c_max - c_min) * (f32(bi) / f32(BINS))
			l_mn := [3]f32{1e9, 1e9, 1e9}
			l_mx := [3]f32{-1e9, -1e9, -1e9}
			r_mn := [3]f32{1e9, 1e9, 1e9}
			r_mx := [3]f32{-1e9, -1e9, -1e9}
			l_cnt := 0
			r_cnt := 0
			for i in 0 ..< count {
				tr := b.tris[first + i]
				cent := (tr.v0[axis] + tr.v1[axis] + tr.v2[axis]) / 3.0
				if cent < split {
					l_mn = v3_min(l_mn, v3_min(tr.v0, v3_min(tr.v1, tr.v2)))
					l_mx = v3_max(l_mx, v3_max(tr.v0, v3_max(tr.v1, tr.v2)))
					l_cnt += 1
				} else {
					r_mn = v3_min(r_mn, v3_min(tr.v0, v3_min(tr.v1, tr.v2)))
					r_mx = v3_max(r_mx, v3_max(tr.v0, v3_max(tr.v1, tr.v2)))
					r_cnt += 1
				}
			}
			if l_cnt == 0 || r_cnt == 0 {
				continue
			}
			cost := f32(l_cnt) * aabb_surface_area(l_mn, l_mx) + f32(r_cnt) * aabb_surface_area(r_mn, r_mx)
			if cost < best_cost {
				best_cost = cost
				best_axis = axis
				best_pos = split
			}
		}
	}

	if best_axis < 0 {
		return
	}

	i := first
	j := first + count - 1
	for i <= j {
		tr := b.tris[i]
		cent := (tr.v0[best_axis] + tr.v1[best_axis] + tr.v2[best_axis]) / 3.0
		if cent < best_pos {
			i += 1
		} else {
			b.tris[i], b.tris[j] = b.tris[j], b.tris[i]
			j -= 1
		}
	}
	left_count := i - first
	if left_count <= 0 || left_count >= count {
		return
	}

	left_idx := b.num_nodes
	right_idx := b.num_nodes + 1
	b.num_nodes += 2

	b.nodes[left_idx] = BLAS_Node{left_or_first = i32(first), tri_count = i32(left_count)}
	b.nodes[right_idx] = BLAS_Node{left_or_first = i32(i), tri_count = i32(count - left_count)}
	nd.left_or_first = i32(left_idx)
	nd.tri_count = 0

	blas_update_bounds(b, left_idx)
	blas_update_bounds(b, right_idx)
	blas_subdivide(b, left_idx)
	blas_subdivide(b, right_idx)
}

build_scene_tlas :: proc(tlas: ^Scene_TLAS, blas: ^Brazier_BLAS) {
	tlas^ = {}
	tlas.num_insts = MAX_TLAS_INSTS
	for i in 0 ..< MAX_TLAS_INSTS {
		pos := BRAZIER_POSITIONS[i]
		tlas.insts[i] = TLAS_Inst{
			pos      = pos,
			yaw      = f32(i) * 0.52,
			scale    = 1.0,
			mat_mode = 12,
			aabb_min = v3_add(pos, blas.local_min),
			aabb_max = v3_add(pos, blas.local_max),
		}
	}

	tlas.num_nodes = 1
	tlas.nodes[0] = TLAS_Node{left_or_first = 0, inst_count = i32(tlas.num_insts)}
	tlas_update_bounds(tlas, 0)
	tlas_subdivide(tlas, 0)

	tlas.root_min = tlas.nodes[0].aabb_min
	tlas.root_max = tlas.nodes[0].aabb_max

	for i in 0 ..< tlas.num_nodes {
		nd := tlas.nodes[i]
		tlas.node_tex[i] = {nd.aabb_min[0], nd.aabb_min[1], nd.aabb_min[2], f32(nd.left_or_first)}
		tlas.node_tex[MAX_TLAS_NODES + i] = {nd.aabb_max[0], nd.aabb_max[1], nd.aabb_max[2], f32(nd.inst_count)}
	}
	for i in 0 ..< tlas.num_insts {
		inst := tlas.insts[i]
		tlas.inst_tex[i] = {inst.pos[0], inst.pos[1], inst.pos[2], inst.scale}
		tlas.inst_tex[MAX_TLAS_INSTS + i] = {f32(inst.mat_mode), inst.yaw, 0, 0}
	}
}

tlas_update_bounds :: proc(tlas: ^Scene_TLAS, node_idx: int) {
	nd := &tlas.nodes[node_idx]
	mn := [3]f32{1e9, 1e9, 1e9}
	mx := [3]f32{-1e9, -1e9, -1e9}
	first := int(nd.left_or_first)
	count := int(nd.inst_count)
	for i in 0 ..< count {
		inst := tlas.insts[first + i]
		mn = v3_min(mn, inst.aabb_min)
		mx = v3_max(mx, inst.aabb_max)
	}
	nd.aabb_min = mn
	nd.aabb_max = mx
}

tlas_subdivide :: proc(tlas: ^Scene_TLAS, node_idx: int) {
	nd := &tlas.nodes[node_idx]
	if nd.inst_count <= 1 || tlas.num_nodes + 2 > MAX_TLAS_NODES {
		return
	}
	ext := v3_sub(nd.aabb_max, nd.aabb_min)
	axis := 0
	if ext[1] > ext[axis] {
		axis = 1
	}
	if ext[2] > ext[axis] {
		axis = 2
	}
	split := (nd.aabb_min[axis] + nd.aabb_max[axis]) * 0.5
	first := int(nd.left_or_first)
	count := int(nd.inst_count)
	i := first
	j := first + count - 1
	for i <= j {
		cent := (tlas.insts[i].aabb_min[axis] + tlas.insts[i].aabb_max[axis]) * 0.5
		if cent < split {
			i += 1
		} else {
			tlas.insts[i], tlas.insts[j] = tlas.insts[j], tlas.insts[i]
			j -= 1
		}
	}
	left_count := i - first
	if left_count <= 0 || left_count >= count {
		left_count = count / 2
		i = first + left_count
	}
	left_idx := tlas.num_nodes
	right_idx := tlas.num_nodes + 1
	tlas.num_nodes += 2
	tlas.nodes[left_idx] = TLAS_Node{left_or_first = i32(first), inst_count = i32(left_count)}
	tlas.nodes[right_idx] = TLAS_Node{left_or_first = i32(i), inst_count = i32(count - left_count)}
	nd.left_or_first = i32(left_idx)
	nd.inst_count = 0
	tlas_update_bounds(tlas, left_idx)
	tlas_update_bounds(tlas, right_idx)
	tlas_subdivide(tlas, left_idx)
	tlas_subdivide(tlas, right_idx)
}

build_light_grid :: proc(
	lights: []Light_Entry,
	light_tex_out: ^[MAX_LIGHTS * 2][4]f32,
	grid_out: ^[LIGHT_GRID_X * LIGHT_GRID_Y * LIGHT_GRID_Z][4]u8,
) -> int {
	n := min(len(lights), MAX_LIGHTS)
	for i in 0 ..< MAX_LIGHTS {
		if i < n {
			l := lights[i]
			light_tex_out[i] = {l.pos[0], l.pos[1], l.pos[2], l.radius}
			light_tex_out[MAX_LIGHTS + i] = {l.color[0], l.color[1], l.color[2], l.intensity}
		} else {
			light_tex_out[i] = {}
			light_tex_out[MAX_LIGHTS + i] = {}
		}
	}

	grid_ext := v3_sub(LIGHT_GRID_MAX, LIGHT_GRID_MIN)
	cell_sz := [3]f32{
		grid_ext[0] / f32(LIGHT_GRID_X),
		grid_ext[1] / f32(LIGHT_GRID_Y),
		grid_ext[2] / f32(LIGHT_GRID_Z),
	}

	for gz in 0 ..< LIGHT_GRID_Z {
		cz := LIGHT_GRID_MIN[2] + (f32(gz) + 0.5) * cell_sz[2]
		for gy in 0 ..< LIGHT_GRID_Y {
			cy := LIGHT_GRID_MIN[1] + (f32(gy) + 0.5) * cell_sz[1]
			for gx in 0 ..< LIGHT_GRID_X {
				cx := LIGHT_GRID_MIN[0] + (f32(gx) + 0.5) * cell_sz[0]
				best_ids := [4]u8{255, 255, 255, 255}
				best_w := [4]f32{0, 0, 0, 0}

				for li in 0 ..< n {
					l := lights[li]
					dx := l.pos[0] - cx
					dy := l.pos[1] - cy
					dz := l.pos[2] - cz
					d2 := dx * dx + dy * dy + dz * dz
					if d2 > l.radius * l.radius {
						continue
					}
					w := l.intensity / (1.0 + d2 * 0.45)
					if w > best_w[3] {
						best_w[3] = w
						best_ids[3] = u8(li)
						for k := 3; k > 0; k -= 1 {
							if best_w[k] > best_w[k - 1] {
								best_w[k], best_w[k - 1] = best_w[k - 1], best_w[k]
								best_ids[k], best_ids[k - 1] = best_ids[k - 1], best_ids[k]
							} else {
								break
							}
						}
					}
				}
				idx := (gz * LIGHT_GRID_Y + gy) * LIGHT_GRID_X + gx
				grid_out[idx] = best_ids
			}
		}
	}
	return n
}

blue_noise_hash_u32 :: proc(v: u32) -> u32 {
	x := v * 747796405 + 2891336453
	w := ((x >> ((x >> 28) + 4)) ~ x) * 277803737
	return (w >> 22) ~ w
}

generate_blue_noise_channel :: proc(out: ^[BLUE_NOISE_SZ * BLUE_NOISE_SZ][4]u8, channel: int, seed: u32) {
	N :: BLUE_NOISE_SZ
	TOTAL :: N * N
	vals: [TOTAL]f32
	for i in 0 ..< TOTAL {
		vals[i] = f32(blue_noise_hash_u32(u32(i) * 1664525 + seed) & 0x00FFFFFF) / f32(0x01000000)
	}

	rng := RNG{state = seed ~ 0xA511E9B3}
	for _ in 0 ..< 4 {
		for y in 0 ..< N {
			for x in 0 ..< N {
				i0 := y * N + x
				ox := int(rng_next_u32(&rng) % N)
				oy := int(rng_next_u32(&rng) % N)
				i1 := oy * N + ox
				if i0 == i1 {
					continue
				}

				avg0: f32 = 0
				avg1: f32 = 0
				for dy := -1; dy <= 1; dy += 1 {
					ny0 := (y + dy + N) % N
					ny1 := (oy + dy + N) % N
					for dx := -1; dx <= 1; dx += 1 {
						if dx == 0 && dy == 0 {
							continue
						}
						nx0 := (x + dx + N) % N
						nx1 := (ox + dx + N) % N
						avg0 += vals[ny0 * N + nx0]
						avg1 += vals[ny1 * N + nx1]
					}
				}
				avg0 *= 0.125
				avg1 *= 0.125

				v0 := vals[i0]
				v1 := vals[i1]
				before := abs(v0 - avg0) + abs(v1 - avg1)
				after := abs(v1 - avg0) + abs(v0 - avg1)
				if after > before {
					vals[i0] = v1
					vals[i1] = v0
				}
			}
		}
	}

	for i in 0 ..< TOTAL {
		out[i][channel] = u8(clamp(vals[i] * 255.0, f32(0.0), f32(255.0)))
	}
}

generate_blue_noise_64x64 :: proc(out: ^[BLUE_NOISE_SZ * BLUE_NOISE_SZ][4]u8) {
	generate_blue_noise_channel(out, 0, 0x1337BEEF)
	generate_blue_noise_channel(out, 1, 0xCAFEBABE)
	generate_blue_noise_channel(out, 2, 0xDEADBEEF)
	generate_blue_noise_channel(out, 3, 0x8BADF00D)
}
