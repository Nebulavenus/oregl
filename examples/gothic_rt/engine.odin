package gothic_rt

import "core:math"
import "core:slice"
import "core:time"
import "../../oregl"

MAX_BATCH_BOXES    :: STATIC_COUNT + MAX_BODIES * 3 + GUARD_BONES
MAX_BATCH_SPHERES  :: MAX_BODIES
MAX_BATCH_BRAZIERS :: MAX_TLAS_INSTS
BODY_TEX_W          :: MAX_BODIES + GUARD_BONES
TLAS_TEX_W          :: MAX_TLAS_NODES + MAX_TLAS_INSTS
MIN_INTERNAL_WIDTH  :: i32(160)
MAX_INTERNAL_WIDTH  :: i32(1920)
MIN_INTERNAL_HEIGHT :: i32(90)
MAX_INTERNAL_HEIGHT :: i32(1080)

GBuf_Instance :: struct {
	pos_mat:    [4]f32,
	quat:       [4]f32,
	scale:      [4]f32,
	local_off:  [4]f32,
	prev_pos:   [4]f32,
	prev_quat:  [4]f32,
	prev_scale: [4]f32,
}

Spark_Instance :: struct {
	pos_size:    [4]f32,
	color_alpha: [4]f32,
}

Cloth_Vertex :: struct {
	pos:      [3]f32,
	norm:     [3]f32,
	uv:       [2]f32,
	prev_pos: [3]f32,
}

Pass_Timer_Prev :: struct {
	samples: u64,
	ns:      u64,
}

Engine :: struct {
	ctx:      ^oregl.Context,
	settings: Settings,
	cam:      Camera,
	pw:       Physics_World,
	blas:     Brazier_BLAS,
	tlas:     Scene_TLAS,
	timings:  Pass_Timings,

	canvas_w:    i32,
	canvas_h:    i32,
	internal_w:  i32,
	internal_h:  i32,
	frame_count: int,

	has_prev_vp:    bool,
	prev_vp:        matrix[4, 4]f32,
	prev_cam_pos:   [3]f32,
	static_grp_min: [4][3]f32,
	static_grp_max: [4][3]f32,

	box_vbo:       oregl.Buffer_Handle,
	box_ebo:       oregl.Elements_Handle,
	box_inst_vbo:  oregl.Buffer_Handle,
	box_vao:       oregl.VAO_Handle,
	sphere_vbo:    oregl.Buffer_Handle,
	sphere_ebo:    oregl.Elements_Handle,
	sph_inst_vbo:  oregl.Buffer_Handle,
	sphere_vao:    oregl.VAO_Handle,
	brazier_vbo:   oregl.Buffer_Handle,
	brazier_ebo:   oregl.Elements_Handle,
	braz_inst_vbo: oregl.Buffer_Handle,
	brazier_vao:   oregl.VAO_Handle,
	cloth_vbo:     oregl.Buffer_Handle,
	cloth_ebo:     oregl.Elements_Handle,
	cloth_vao:     oregl.VAO_Handle,
	spark_q_vbo:   oregl.Buffer_Handle,
	spark_ring:    oregl.Transient_Buffer,
	cam_ubo:       oregl.Buffer_Handle,

	nearest_clamp:  oregl.Sampler_Handle,
	nearest_repeat: oregl.Sampler_Handle,

	static_tex:     oregl.Texture_Handle,
	blue_noise_tex: oregl.Texture_Handle,
	blas_nodes_tex: oregl.Texture_Handle,
	blas_tris_tex:  oregl.Texture_Handle,
	tlas_tex:       oregl.Texture_Handle,
	body_tex:       oregl.Texture_Handle,
	cloth_tex:      oregl.Texture_Handle,
	light_tex:      oregl.Texture_Handle,
	light_grid_tex: oregl.Texture_Handle,

	gbuf_fbo:        oregl.Framebuffer_Handle,
	restir_temp_fbo: oregl.Framebuffer_Handle,
	restir_pp:       oregl.Ping_Pong,
	rt_fbo:          oregl.Framebuffer_Handle,
	accum_pp:        oregl.Ping_Pong,
	vfx_fbo:         oregl.Framebuffer_Handle,

	gbuf_scope:          oregl.Command_Handle,
	gbuf_box_cmd:        oregl.Command_Handle,
	gbuf_sphere_cmd:     oregl.Command_Handle,
	gbuf_brazier_cmd:    oregl.Command_Handle,
	gbuf_cloth_cmd:      oregl.Command_Handle,
	restir_temp_cmd:     oregl.Command_Handle,
	restir_spatial_cmd:  oregl.Command_Handle,
	rt_cmd:              oregl.Command_Handle,
	accum_cmd:           oregl.Command_Handle,
	spark_cmd:           oregl.Command_Handle,
	display_cmd:         oregl.Command_Handle,
	watcher:             oregl.Shader_Watcher,

	cloth_verts:   [NUM_BANNERS * CLOTH_NODES]Cloth_Vertex,
	body_data:     [BODY_TEX_W * 3][4]f32,
	cloth_data:    [NUM_BANNERS * CLOTH_NODES][4]f32,
	light_entries: [MAX_LIGHTS]Light_Entry,
	light_data:   [MAX_LIGHTS * 2][4]f32,
	light_grid:   [LIGHT_GRID_X * LIGHT_GRID_Y * LIGHT_GRID_Z][4]u8,
	spark_insts:  [MAX_SPARKS]Spark_Instance,
	box_insts:    [MAX_BATCH_BOXES]GBuf_Instance,
	sph_insts:    [MAX_BATCH_SPHERES]GBuf_Instance,
	braz_insts:   [MAX_BATCH_BRAZIERS]GBuf_Instance,

	prev_timers: [6]Pass_Timer_Prev,
}

create_instanced_mesh_vao :: proc(
	ctx: ^oregl.Context,
	vbo: oregl.Buffer_Handle,
	ebo: oregl.Elements_Handle,
	inst_vbo: oregl.Buffer_Handle,
) -> (oregl.VAO_Handle, bool) {
	return oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = vbo, size = 3, type = .F32, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, pos)},
			{location = 1, buffer = vbo, size = 3, type = .F32, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, norm)},
			{location = 2, buffer = vbo, size = 2, type = .F32, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, uv)},
			{location = 4, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, pos_mat), divisor = 1},
			{location = 5, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, quat), divisor = 1},
			{location = 6, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, scale), divisor = 1},
			{location = 7, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, local_off), divisor = 1},
			{location = 8, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, prev_pos), divisor = 1},
			{location = 9, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, prev_quat), divisor = 1},
			{location = 10, buffer = inst_vbo, size = 4, type = .F32, stride = size_of(GBuf_Instance), offset = offset_of(GBuf_Instance, prev_scale), divisor = 1},
		},
		elements = ebo,
	})
}

create_box_geometry :: proc(ctx: ^oregl.Context) -> (oregl.Buffer_Handle, oregl.Elements_Handle, oregl.Buffer_Handle, oregl.VAO_Handle, bool) {
	Face :: struct {
		n: [3]f32,
		p: [4][3]f32,
	}
	faces := [6]Face{
		{n = { 0,  0,  1}, p = {{-1, -1,  1}, { 1, -1,  1}, { 1,  1,  1}, {-1,  1,  1}}},
		{n = { 0,  0, -1}, p = {{ 1, -1, -1}, {-1, -1, -1}, {-1,  1, -1}, { 1,  1, -1}}},
		{n = { 1,  0,  0}, p = {{ 1, -1,  1}, { 1, -1, -1}, { 1,  1, -1}, { 1,  1,  1}}},
		{n = {-1,  0,  0}, p = {{-1, -1, -1}, {-1, -1,  1}, {-1,  1,  1}, {-1,  1, -1}}},
		{n = { 0,  1,  0}, p = {{-1,  1,  1}, { 1,  1,  1}, { 1,  1, -1}, {-1,  1, -1}}},
		{n = { 0, -1,  0}, p = {{-1, -1, -1}, { 1, -1, -1}, { 1, -1,  1}, {-1, -1,  1}}},
	}
	uvs := [4][2]f32{{0, 0}, {1, 0}, {1, 1}, {0, 1}}
	verts: [24]Mesh_Vertex
	idx: [36]u16
	vc := 0
	ic := 0
	for f in faces {
		base := u16(vc)
		for i in 0 ..< 4 {
			verts[vc] = {pos = f.p[i], norm = f.n, uv = uvs[i]}
			vc += 1
		}
		idx[ic + 0] = base
		idx[ic + 1] = base + 1
		idx[ic + 2] = base + 2
		idx[ic + 3] = base
		idx[ic + 4] = base + 2
		idx[ic + 5] = base + 3
		ic += 6
	}

	vbo, vok := oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, true)
	if !vok {
		return {}, {}, {}, {}, false
	}
	ebo, eok := oregl.elements_create_u16(ctx, idx[:], .Triangles, .Static_Draw, true)
	if !eok {
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	inst_vbo, iok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_BATCH_BOXES * size_of(GBuf_Instance),
	})
	if !iok {
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	vao, aok := create_instanced_mesh_vao(ctx, vbo, ebo, inst_vbo)
	if !aok {
		oregl.buffer_destroy(ctx, inst_vbo)
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	return vbo, ebo, inst_vbo, vao, true
}

create_sphere_geometry :: proc(ctx: ^oregl.Context) -> (oregl.Buffer_Handle, oregl.Elements_Handle, oregl.Buffer_Handle, oregl.VAO_Handle, bool) {
	SEG_U :: 24
	SEG_V :: 16
	verts: [(SEG_U + 1) * (SEG_V + 1)]Mesh_Vertex
	idx: [SEG_U * SEG_V * 6]u16

	vc := 0
	for y in 0 ..= SEG_V {
		v := f32(y) / f32(SEG_V)
		theta := v * math.PI
		sin_t := math.sin(theta)
		cos_t := math.cos(theta)
		for x in 0 ..= SEG_U {
			u := f32(x) / f32(SEG_U)
			phi := u * math.PI * 2.0
			n := [3]f32{math.cos(phi) * sin_t, cos_t, math.sin(phi) * sin_t}
			verts[vc] = {pos = n, norm = n, uv = {u, v}}
			vc += 1
		}
	}

	stride := SEG_U + 1
	ic := 0
	for y in 0 ..< SEG_V {
		for x in 0 ..< SEG_U {
			a := u16(y * stride + x)
			b := a + 1
			c := u16(int(a) + stride)
			d := c + 1
			idx[ic + 0] = a
			idx[ic + 1] = b
			idx[ic + 2] = d
			idx[ic + 3] = a
			idx[ic + 4] = d
			idx[ic + 5] = c
			ic += 6
		}
	}

	vbo, vok := oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, true)
	if !vok {
		return {}, {}, {}, {}, false
	}
	ebo, eok := oregl.elements_create_u16(ctx, idx[:], .Triangles, .Static_Draw, true)
	if !eok {
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	inst_vbo, iok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_BATCH_SPHERES * size_of(GBuf_Instance),
	})
	if !iok {
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	vao, aok := create_instanced_mesh_vao(ctx, vbo, ebo, inst_vbo)
	if !aok {
		oregl.buffer_destroy(ctx, inst_vbo)
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	return vbo, ebo, inst_vbo, vao, true
}

create_brazier_geometry :: proc(ctx: ^oregl.Context, blas: ^Brazier_BLAS) -> (oregl.Buffer_Handle, oregl.Elements_Handle, oregl.Buffer_Handle, oregl.VAO_Handle, bool) {
	vbo, vok := oregl.buffer_create_slice(ctx, blas.verts[:blas.num_verts], .Array, .Static_Draw, true)
	if !vok {
		return {}, {}, {}, {}, false
	}
	ebo, eok := oregl.elements_create_u16(ctx, blas.indices[:blas.num_idx], .Triangles, .Static_Draw, true)
	if !eok {
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	inst_vbo, iok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_BATCH_BRAZIERS * size_of(GBuf_Instance),
	})
	if !iok {
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	vao, aok := create_instanced_mesh_vao(ctx, vbo, ebo, inst_vbo)
	if !aok {
		oregl.buffer_destroy(ctx, inst_vbo)
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, {}, false
	}
	return vbo, ebo, inst_vbo, vao, true
}

create_cloth_geometry :: proc(ctx: ^oregl.Context) -> (oregl.Buffer_Handle, oregl.Elements_Handle, oregl.VAO_Handle, bool) {
	idx: [NUM_BANNERS * (CLOTH_ROWS - 1) * (CLOTH_COLS - 1) * 6]u16
	ic := 0
	for bi in 0 ..< NUM_BANNERS {
		base := bi * CLOTH_NODES
		for r in 0 ..< CLOTH_ROWS - 1 {
			for c in 0 ..< CLOTH_COLS - 1 {
				i00 := u16(base + r * CLOTH_COLS + c)
				i10 := i00 + 1
				i01 := u16(int(i00) + CLOTH_COLS)
				i11 := i01 + 1
				idx[ic + 0] = i00
				idx[ic + 1] = i10
				idx[ic + 2] = i11
				idx[ic + 3] = i00
				idx[ic + 4] = i11
				idx[ic + 5] = i01
				ic += 6
			}
		}
	}

	vbo, vok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = NUM_BANNERS * CLOTH_NODES * size_of(Cloth_Vertex),
	})
	if !vok {
		return {}, {}, {}, false
	}
	ebo, eok := oregl.elements_create_u16(ctx, idx[:], .Triangles, .Static_Draw, true)
	if !eok {
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, false
	}
	vao, aok := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = vbo, size = 3, type = .F32, stride = size_of(Cloth_Vertex), offset = offset_of(Cloth_Vertex, pos)},
			{location = 1, buffer = vbo, size = 3, type = .F32, stride = size_of(Cloth_Vertex), offset = offset_of(Cloth_Vertex, norm)},
			{location = 2, buffer = vbo, size = 2, type = .F32, stride = size_of(Cloth_Vertex), offset = offset_of(Cloth_Vertex, uv)},
			{location = 3, buffer = vbo, size = 3, type = .F32, stride = size_of(Cloth_Vertex), offset = offset_of(Cloth_Vertex, prev_pos)},
		},
		elements = ebo,
	})
	if !aok {
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, {}, {}, false
	}
	return vbo, ebo, vao, true
}

compute_internal_dims :: proc(canvas_w, canvas_h, target_w: i32) -> (i32, i32) {
	cw := max(i32(1), canvas_w)
	ch := max(i32(1), canvas_h)
	aspect := max(f32(cw) / f32(ch), f32(0.2))
	iw := clamp(target_w, MIN_INTERNAL_WIDTH, MAX_INTERNAL_WIDTH)
	ih := i32(math.round(f32(iw) / aspect))
	if ih > MAX_INTERNAL_HEIGHT {
		ih = MAX_INTERNAL_HEIGHT
		iw = clamp(i32(math.round(f32(ih) * aspect)), MIN_INTERNAL_WIDTH, MAX_INTERNAL_WIDTH)
	}
	ih = max(MIN_INTERNAL_HEIGHT, ih)
	return iw, ih
}

engine_init :: proc(ctx: ^oregl.Context, canvas_w, canvas_h: i32) -> (^Engine, bool) {
	eng := new(Engine, ctx.allocator)
	eng.ctx = ctx
	eng.settings = default_settings()
	eng.cam = default_camera()
	eng.canvas_w = max(i32(1), canvas_w)
	eng.canvas_h = max(i32(1), canvas_h)
	eng.internal_w, eng.internal_h = compute_internal_dims(eng.canvas_w, eng.canvas_h, eng.settings.target_width)

	physics_init(&eng.pw, .Courtyard)
	build_brazier_blas(&eng.blas)
	build_scene_tlas(&eng.tlas, &eng.blas)

	for g in 0 ..< 4 {
		mn := [3]f32{1e9, 1e9, 1e9}
		mx := [3]f32{-1e9, -1e9, -1e9}
		for i := STATIC_GROUP_RANGES[g][0]; i < STATIC_GROUP_RANGES[g][1]; i += 1 {
			sb := STATIC_BOXES[i]
			mn = v3_min(mn, v3_sub(sb.c, sb.h))
			mx = v3_max(mx, v3_add(sb.c, sb.h))
		}
		eng.static_grp_min[g] = mn
		eng.static_grp_max[g] = mx
	}

	ok: bool
	eng.box_vbo, eng.box_ebo, eng.box_inst_vbo, eng.box_vao, ok = create_box_geometry(ctx)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.sphere_vbo, eng.sphere_ebo, eng.sph_inst_vbo, eng.sphere_vao, ok = create_sphere_geometry(ctx)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.brazier_vbo, eng.brazier_ebo, eng.braz_inst_vbo, eng.brazier_vao, ok = create_brazier_geometry(ctx, &eng.blas)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.cloth_vbo, eng.cloth_ebo, eng.cloth_vao, ok = create_cloth_geometry(ctx)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	spark_quad := [6][2]f32{{-1, -1}, {1, -1}, {1, 1}, {-1, -1}, {1, 1}, {-1, 1}}
	eng.spark_q_vbo, ok = oregl.buffer_create_slice(ctx, spark_quad[:], .Array, .Static_Draw, true)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.spark_ring, ok = oregl.transient_buffer_create(ctx, MAX_SPARKS * size_of(Spark_Instance) * 2, .Array)
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.cam_ubo, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Uniform,
		usage  = .Dynamic_Draw,
		size   = size_of(Camera_UBO),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.nearest_clamp, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		wrap_r     = .Clamp_To_Edge,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.nearest_repeat, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Repeat,
		wrap_t     = .Repeat,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	static_data: [STATIC_COUNT * 2][4]f32
	for i in 0 ..< STATIC_COUNT {
		sb := STATIC_BOXES[i]
		static_data[i] = {sb.c[0], sb.c[1], sb.c[2], f32(sb.mat)}
		static_data[STATIC_COUNT + i] = {sb.h[0], sb.h[1], sb.h[2], 0}
	}
	eng.static_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = STATIC_COUNT,
		height     = 2,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = true,
		data       = slice.to_bytes(static_data[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	bn_pixels: [BLUE_NOISE_SZ * BLUE_NOISE_SZ][4]u8
	generate_blue_noise_64x64(&bn_pixels)
	eng.blue_noise_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = BLUE_NOISE_SZ,
		height     = BLUE_NOISE_SZ,
		format     = .RGBA8,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Repeat,
		wrap_t     = .Repeat,
		persistent = true,
		data       = slice.to_bytes(bn_pixels[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.blas_nodes_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = MAX_BLAS_NODES,
		height     = 2,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = true,
		data       = slice.to_bytes(eng.blas.node_tex[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.blas_tris_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = MAX_BLAS_TRIS,
		height     = 3,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = true,
		data       = slice.to_bytes(eng.blas.tri_tex[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	tlas_packed: [TLAS_TEX_W * 2][4]f32
	for i in 0 ..< MAX_TLAS_NODES {
		tlas_packed[i] = eng.tlas.node_tex[i]
		tlas_packed[TLAS_TEX_W + i] = eng.tlas.node_tex[MAX_TLAS_NODES + i]
	}
	for i in 0 ..< MAX_TLAS_INSTS {
		tlas_packed[MAX_TLAS_NODES + i] = eng.tlas.inst_tex[i]
		tlas_packed[TLAS_TEX_W + MAX_TLAS_NODES + i] = eng.tlas.inst_tex[MAX_TLAS_INSTS + i]
	}
	eng.tlas_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = TLAS_TEX_W,
		height     = 2,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = true,
		data       = slice.to_bytes(tlas_packed[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	for i in 0 ..< len(eng.light_grid) {
		eng.light_grid[i] = {255, 255, 255, 255}
	}
	eng.body_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = BODY_TEX_W,
		height     = 3,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		data       = slice.to_bytes(eng.body_data[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.cloth_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = NUM_BANNERS * CLOTH_NODES,
		height     = 1,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		data       = slice.to_bytes(eng.cloth_data[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.light_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = MAX_LIGHTS,
		height     = 2,
		format     = .RGBA32F,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		data       = slice.to_bytes(eng.light_data[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	eng.light_grid_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_3D,
		width      = LIGHT_GRID_X,
		height     = LIGHT_GRID_Y,
		depth      = LIGHT_GRID_Z,
		format     = .RGBA8UI,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		wrap_r     = .Clamp_To_Edge,
		data       = slice.to_bytes(eng.light_grid[:]),
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	gbuf_fmts := [4]oregl.Texture_Format{.RGBA32F, .RGBA16F, .RGBA16F, .RGBA16F}
	eng.gbuf_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = eng.internal_w,
		height        = eng.internal_h,
		color_formats = gbuf_fmts[:],
		color_filter  = .Nearest,
		color_wrap    = .Clamp_To_Edge,
		depth         = true,
		depth_format  = .Depth24,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.restir_temp_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = eng.internal_w,
		height       = eng.internal_h,
		color_format = .RGBA32F,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.restir_pp, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = eng.internal_w,
		height = eng.internal_h,
		format = .RGBA32F,
		filter = .Nearest,
		wrap   = .Clamp_To_Edge,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	oregl.ping_pong_clear(ctx, &eng.restir_pp, {-1, 0, 0, 0})

	eng.rt_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = eng.internal_w,
		height       = eng.internal_h,
		color_format = .RGBA16F,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	accum_fmts := [2]oregl.Texture_Format{.RGBA16F, .R16F}
	eng.accum_pp, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width   = eng.internal_w,
		height  = eng.internal_h,
		formats = accum_fmts[:],
		filter  = .Nearest,
		wrap    = .Clamp_To_Edge,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}
	oregl.ping_pong_clear(ctx, &eng.accum_pp, {0, 0, 0, 0})

	shared_depth_rb := oregl.framebuffer_depth_renderbuffer(ctx, eng.gbuf_fbo)
	eng.vfx_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width            = eng.internal_w,
		height           = eng.internal_h,
		color_format     = .RGBA16F,
		color_filter     = .Nearest,
		color_wrap       = .Clamp_To_Edge,
		depth_attachment = {renderbuffer = shared_depth_rb},
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	if !oregl.shader_register_include(ctx, "gothic_materials.glsl", GLSL_GOTHIC_MATERIALS) ||
	   !oregl.shader_register_include(ctx, "pcg3d.glsl", GLSL_PCG3D) {
		engine_destroy(eng)
		return nil, false
	}

	eng.gbuf_scope, ok = oregl.command_create(ctx, oregl.Command_Desc{
		ubos = {{block_name = "CameraBlock", buffer = eng.cam_ubo}},
		state = oregl.State_Overrides{
			framebuffer = eng.gbuf_fbo,
			depth       = oregl.depth_state(enable = true, mask = true, func = .Less),
			cull        = oregl.cull_state(enable = true, face = .Back),
			blend       = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.gbuf_box_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = VERT_GBUFFER_INST,
		frag    = FRAG_GBUFFER,
		vao     = eng.box_vao,
		profile = false,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.gbuf_sphere_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = VERT_GBUFFER_INST,
		frag    = FRAG_GBUFFER,
		vao     = eng.sphere_vao,
		profile = false,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.gbuf_brazier_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = VERT_GBUFFER_INST,
		frag    = FRAG_GBUFFER,
		vao     = eng.brazier_vao,
		profile = false,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.gbuf_cloth_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_GBUFFER_CLOTH,
		frag  = FRAG_GBUFFER,
		vao   = eng.cloth_vao,
		state = oregl.State_Overrides{
			cull = oregl.cull_state(enable = false),
		},
		profile = false,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.restir_temp_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_QUAD,
		frag  = FRAG_RESTIR_TEMP,
		count = 3,
		uniforms = {
			{name = "uLightTex", value = eng.light_tex, sampler = eng.nearest_clamp},
		},
		state = oregl.State_Overrides{
			framebuffer = eng.restir_temp_fbo,
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.restir_spatial_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_QUAD,
		frag  = FRAG_RESTIR_SPATIAL,
		count = 3,
		uniforms = {
			{name = "uLightTex", value = eng.light_tex, sampler = eng.nearest_clamp},
		},
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = false, mask = false),
			cull  = oregl.cull_state(enable = false),
			blend = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.rt_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_QUAD,
		frag  = FRAG_RT,
		count = 3,
		uniforms = {
			{name = "uStaticTex", value = eng.static_tex, sampler = eng.nearest_clamp},
			{name = "uBlueNoise", value = eng.blue_noise_tex, sampler = eng.nearest_repeat},
			{name = "uBlasNodes", value = eng.blas_nodes_tex, sampler = eng.nearest_clamp},
			{name = "uBlasTris", value = eng.blas_tris_tex, sampler = eng.nearest_clamp},
			{name = "uTlasTex", value = eng.tlas_tex, sampler = eng.nearest_clamp},
			{name = "uBodyTex", value = eng.body_tex, sampler = eng.nearest_clamp},
			{name = "uClothTex", value = eng.cloth_tex, sampler = eng.nearest_clamp},
			{name = "uLightTex", value = eng.light_tex, sampler = eng.nearest_clamp},
			{name = "uLightGrid", value = eng.light_grid_tex, sampler = eng.nearest_clamp},
			{name = "uGroupMin", value = eng.static_grp_min[:]},
			{name = "uGroupMax", value = eng.static_grp_max[:]},
			{name = "uTlasMin", value = eng.tlas.root_min},
			{name = "uTlasMax", value = eng.tlas.root_max},
			{name = "uNumStatic", value = i32(STATIC_COUNT)},
			{name = "uNumTlasNodes", value = i32(eng.tlas.num_nodes)},
		},
		state = oregl.State_Overrides{
			framebuffer = eng.rt_fbo,
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.accum_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_QUAD,
		frag  = FRAG_ACCUM,
		count = 3,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = false, mask = false),
			cull  = oregl.cull_state(enable = false),
			blend = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.spark_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_SPARK,
		frag  = FRAG_SPARK,
		count = 6,
		ubos  = {{block_name = "CameraBlock", buffer = eng.cam_ubo}},
		state = oregl.State_Overrides{
			framebuffer = eng.vfx_fbo,
			depth       = oregl.depth_state(enable = true, mask = false, func = .Less),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_additive(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.display_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_QUAD,
		frag  = FRAG_DISPLAY,
		count = 3,
		state = oregl.State_Overrides{
			framebuffer = oregl.Framebuffer_Handle{},
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		profile = true,
	})
	if !ok {
		engine_destroy(eng)
		return nil, false
	}

	eng.watcher = oregl.shader_watcher_init(ctx, 0.25)
	oregl.shader_watcher_watch_include(&eng.watcher, "gothic_materials.glsl", "examples/gothic_rt/shaders/gothic_materials.glsl")
	oregl.shader_watcher_watch_include(&eng.watcher, "pcg3d.glsl", "examples/gothic_rt/shaders/pcg3d.glsl")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.gbuf_box_cmd, "examples/gothic_rt/shaders/gbuffer_inst.vert", "examples/gothic_rt/shaders/gbuffer.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.gbuf_sphere_cmd, "examples/gothic_rt/shaders/gbuffer_inst.vert", "examples/gothic_rt/shaders/gbuffer.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.gbuf_brazier_cmd, "examples/gothic_rt/shaders/gbuffer_inst.vert", "examples/gothic_rt/shaders/gbuffer.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.gbuf_cloth_cmd, "examples/gothic_rt/shaders/gbuffer_cloth.vert", "examples/gothic_rt/shaders/gbuffer.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.restir_temp_cmd, "examples/gothic_rt/shaders/quad.vert", "examples/gothic_rt/shaders/restir_temp.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.restir_spatial_cmd, "examples/gothic_rt/shaders/quad.vert", "examples/gothic_rt/shaders/restir_spatial.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.rt_cmd, "examples/gothic_rt/shaders/quad.vert", "examples/gothic_rt/shaders/rt.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.accum_cmd, "examples/gothic_rt/shaders/quad.vert", "examples/gothic_rt/shaders/accum.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.spark_cmd, "examples/gothic_rt/shaders/spark.vert", "examples/gothic_rt/shaders/spark.frag")
	oregl.shader_watcher_watch_command(&eng.watcher, eng.display_cmd, "examples/gothic_rt/shaders/quad.vert", "examples/gothic_rt/shaders/display.frag")

	oregl.set_profiling(ctx, true)
	return eng, true
}

engine_destroy :: proc(eng: ^Engine) {
	if eng == nil {
		return
	}
	ctx := eng.ctx
	if ctx == nil {
		return
	}
	alloc := ctx.allocator
	oregl.shader_watcher_destroy(&eng.watcher)
	oregl.shader_unregister_include(ctx, "gothic_materials.glsl")
	oregl.shader_unregister_include(ctx, "pcg3d.glsl")
	oregl.command_destroy(ctx, eng.display_cmd)
	oregl.command_destroy(ctx, eng.spark_cmd)
	oregl.command_destroy(ctx, eng.accum_cmd)
	oregl.command_destroy(ctx, eng.rt_cmd)
	oregl.command_destroy(ctx, eng.restir_spatial_cmd)
	oregl.command_destroy(ctx, eng.restir_temp_cmd)
	oregl.command_destroy(ctx, eng.gbuf_cloth_cmd)
	oregl.command_destroy(ctx, eng.gbuf_brazier_cmd)
	oregl.command_destroy(ctx, eng.gbuf_sphere_cmd)
	oregl.command_destroy(ctx, eng.gbuf_box_cmd)
	oregl.command_destroy(ctx, eng.gbuf_scope)

	oregl.framebuffer_destroy(ctx, eng.vfx_fbo)
	oregl.ping_pong_destroy(ctx, &eng.accum_pp)
	oregl.framebuffer_destroy(ctx, eng.rt_fbo)
	oregl.ping_pong_destroy(ctx, &eng.restir_pp)
	oregl.framebuffer_destroy(ctx, eng.restir_temp_fbo)
	oregl.framebuffer_destroy(ctx, eng.gbuf_fbo)

	oregl.texture_destroy(ctx, eng.light_grid_tex)
	oregl.texture_destroy(ctx, eng.light_tex)
	oregl.texture_destroy(ctx, eng.cloth_tex)
	oregl.texture_destroy(ctx, eng.body_tex)
	oregl.texture_destroy(ctx, eng.tlas_tex)
	oregl.texture_destroy(ctx, eng.blas_tris_tex)
	oregl.texture_destroy(ctx, eng.blas_nodes_tex)
	oregl.texture_destroy(ctx, eng.blue_noise_tex)
	oregl.texture_destroy(ctx, eng.static_tex)

	oregl.sampler_destroy(ctx, eng.nearest_repeat)
	oregl.sampler_destroy(ctx, eng.nearest_clamp)

	oregl.buffer_destroy(ctx, eng.cam_ubo)
	oregl.transient_destroy(ctx, &eng.spark_ring)
	oregl.buffer_destroy(ctx, eng.spark_q_vbo)

	oregl.vao_destroy(ctx, eng.cloth_vao)
	oregl.elements_destroy(ctx, eng.cloth_ebo)
	oregl.buffer_destroy(ctx, eng.cloth_vbo)
	oregl.vao_destroy(ctx, eng.brazier_vao)
	oregl.buffer_destroy(ctx, eng.braz_inst_vbo)
	oregl.elements_destroy(ctx, eng.brazier_ebo)
	oregl.buffer_destroy(ctx, eng.brazier_vbo)
	oregl.vao_destroy(ctx, eng.sphere_vao)
	oregl.buffer_destroy(ctx, eng.sph_inst_vbo)
	oregl.elements_destroy(ctx, eng.sphere_ebo)
	oregl.buffer_destroy(ctx, eng.sphere_vbo)
	oregl.vao_destroy(ctx, eng.box_vao)
	oregl.buffer_destroy(ctx, eng.box_inst_vbo)
	oregl.elements_destroy(ctx, eng.box_ebo)
	oregl.buffer_destroy(ctx, eng.box_vbo)

	eng.ctx = nil
	free(eng, alloc)
}

engine_rebuild_render_targets :: proc(eng: ^Engine) -> bool {
	ctx := eng.ctx
	iw, ih := compute_internal_dims(eng.canvas_w, eng.canvas_h, eng.settings.target_width)
	if iw == eng.internal_w && ih == eng.internal_h {
		return true
	}
	eng.internal_w = iw
	eng.internal_h = ih

	if !oregl.framebuffer_resize(ctx, eng.gbuf_fbo, iw, ih) {
		return false
	}
	if !oregl.framebuffer_resize(ctx, eng.restir_temp_fbo, iw, ih) {
		return false
	}
	if !oregl.ping_pong_resize(ctx, &eng.restir_pp, iw, ih) {
		return false
	}
	if !oregl.framebuffer_resize(ctx, eng.rt_fbo, iw, ih) {
		return false
	}
	if !oregl.ping_pong_resize(ctx, &eng.accum_pp, iw, ih) {
		return false
	}
	if !oregl.framebuffer_resize(ctx, eng.vfx_fbo, iw, ih) {
		return false
	}
	oregl.ping_pong_clear(ctx, &eng.restir_pp, {-1, 0, 0, 0})
	oregl.ping_pong_clear(ctx, &eng.accum_pp, {0, 0, 0, 0})
	eng.has_prev_vp = false
	return true
}

engine_resize :: proc(eng: ^Engine, canvas_w, canvas_h: i32) {
	eng.canvas_w = max(i32(1), canvas_w)
	eng.canvas_h = max(i32(1), canvas_h)
	oregl.resize(eng.ctx, eng.canvas_w, eng.canvas_h)
	_ = engine_rebuild_render_targets(eng)
}

engine_set_render_scale :: proc(eng: ^Engine, target_width: i32) {
	eng.settings.target_width = clamp(target_width, MIN_INTERNAL_WIDTH, MAX_INTERNAL_WIDTH)
	_ = engine_rebuild_render_targets(eng)
}

engine_on_context_restored :: proc(eng: ^Engine) {
	oregl.ping_pong_clear(eng.ctx, &eng.restir_pp, {-1, 0, 0, 0})
	oregl.ping_pong_clear(eng.ctx, &eng.accum_pp, {0, 0, 0, 0})
	eng.has_prev_vp = false
}

upload_cloth_mesh :: proc(eng: ^Engine) {
	off := 0
	for bi in 0 ..< NUM_BANNERS {
		nodes := &eng.pw.banners[bi].nodes
		for r in 0 ..< CLOTH_ROWS {
			for c in 0 ..< CLOTH_COLS {
				i := r * CLOTH_COLS + c
				p := nodes[i].pos
				pp := nodes[i].frame_prev
				p_l := nodes[r * CLOTH_COLS + max(0, c - 1)].pos
				p_r := nodes[r * CLOTH_COLS + min(CLOTH_COLS - 1, c + 1)].pos
				p_u := nodes[max(0, r - 1) * CLOTH_COLS + c].pos
				p_d := nodes[min(CLOTH_ROWS - 1, r + 1) * CLOTH_COLS + c].pos
				t := v3_sub(p_r, p_l)
				b := v3_sub(p_d, p_u)
				n := v3_norm(v3_cross(t, b))
				eng.cloth_verts[off] = Cloth_Vertex{
					pos      = p,
					norm     = n,
					uv       = {f32(c) / f32(CLOTH_COLS - 1), f32(r) / f32(CLOTH_ROWS - 1)},
					prev_pos = pp,
				}
				off += 1
			}
		}
	}
	_ = oregl.buffer_subdata_slice(eng.ctx, eng.cloth_vbo, eng.cloth_verts[:])
}

upload_dynamic_scene_textures :: proc(eng: ^Engine) -> (dyn_min, dyn_max: [3]f32, banner_min, banner_max: [2][3]f32, num_lights: int) {
	dyn_min = {1e9, 1e9, 1e9}
	dyn_max = {-1e9, -1e9, -1e9}
	n_lights := 0

	flicker_base := eng.pw.sim_time
	for bi in 0 ..< MAX_TLAS_INSTS {
		if n_lights >= MAX_LIGHTS {
			break
		}
		bp := BRAZIER_POSITIONS[bi]
		flk := 0.88 + 0.16 * math.sin(flicker_base * 9.5 + f32(bi) * 2.3) + 0.08 * math.cos(flicker_base * 16.3 + f32(bi))
		eng.light_entries[n_lights] = Light_Entry{
			pos       = {bp[0], bp[1] + 1.38, bp[2]},
			radius    = 9.5,
			color     = {1.0, 0.45, 0.12},
			intensity = 3.2 * flk,
		}
		n_lights += 1
	}

	if eng.pw.guard.enabled && n_lights < MAX_LIGHTS {
		lp := eng.pw.guard.bones[8].pos
		flk := 0.90 + 0.14 * math.sin(flicker_base * 11.2)
		eng.light_entries[n_lights] = Light_Entry{
			pos       = lp,
			radius    = 8.0,
			color     = {1.0, 0.52, 0.16},
			intensity = 2.6 * flk,
		}
		n_lights += 1
	}

	for i in 0 ..< eng.pw.num_bodies {
		b := &eng.pw.bodies[i]
		eng.body_data[i] = {b.pos[0], b.pos[1], b.pos[2], f32(b.type_id)}
		eng.body_data[BODY_TEX_W + i] = b.quat
		eng.body_data[BODY_TEX_W * 2 + i] = {b.curr_scale[0], b.curr_scale[1], b.curr_scale[2], b.radius}

		pad := b.radius + 0.1
		dyn_min = v3_min(dyn_min, v3_sub(b.pos, {pad, pad, pad}))
		dyn_max = v3_max(dyn_max, v3_add(b.pos, {pad, pad, pad}))

		if (b.type_id == .Orb_Fire || b.type_id == .Orb_Ice) && n_lights < MAX_LIGHTS {
			col := b.type_id == .Orb_Fire ? [3]f32{1.0, 0.44, 0.10} : [3]f32{0.20, 0.78, 1.0}
			eng.light_entries[n_lights] = Light_Entry{
				pos       = b.pos,
				radius    = 9.2,
				color     = col,
				intensity = 3.8,
			}
			n_lights += 1
		}
	}
	if eng.pw.guard.enabled {
		for i in 0 ..< GUARD_BONES {
			gb := eng.pw.guard.bones[i]
			gx := MAX_BODIES + i
			eng.body_data[gx] = {gb.pos[0], gb.pos[1], gb.pos[2], f32(gb.mat_mode)}
			eng.body_data[BODY_TEX_W + gx] = gb.quat
			eng.body_data[BODY_TEX_W * 2 + gx] = {gb.half[0], gb.half[1], gb.half[2], v3_len(gb.half)}
		}
	}
	_ = oregl.texture_subimage(eng.ctx, eng.body_tex, slice.to_bytes(eng.body_data[:]))

	coff := 0
	for bi in 0 ..< NUM_BANNERS {
		for n in 0 ..< CLOTH_NODES {
			p := eng.pw.banners[bi].nodes[n].pos
			eng.cloth_data[coff] = {p[0], p[1], p[2], 1.0}
			coff += 1
		}
		banner_min[bi] = eng.pw.banners[bi].aabb_min
		banner_max[bi] = eng.pw.banners[bi].aabb_max
	}
	_ = oregl.texture_subimage(eng.ctx, eng.cloth_tex, slice.to_bytes(eng.cloth_data[:]))

	num_lights = build_light_grid(eng.light_entries[:n_lights], &eng.light_data, &eng.light_grid)
	_ = oregl.texture_subimage(eng.ctx, eng.light_tex, slice.to_bytes(eng.light_data[:]))
	_ = oregl.texture_subimage(eng.ctx, eng.light_grid_tex, slice.to_bytes(eng.light_grid[:]))
	return
}

push_box_inst :: proc(
	eng: ^Engine,
	count: ^int,
	pos: [3]f32,
	quat: [4]f32,
	scale: [3]f32,
	offset: [3]f32,
	prev_pos: [3]f32,
	prev_quat: [4]f32,
	prev_scale: [3]f32,
	mat_mode: i32,
) {
	idx := count^
	if idx >= MAX_BATCH_BOXES {
		return
	}
	eng.box_insts[idx] = GBuf_Instance{
		pos_mat    = {pos[0], pos[1], pos[2], f32(mat_mode)},
		quat       = quat,
		scale      = {scale[0], scale[1], scale[2], 0},
		local_off  = {offset[0], offset[1], offset[2], 0},
		prev_pos   = {prev_pos[0], prev_pos[1], prev_pos[2], 0},
		prev_quat  = prev_quat,
		prev_scale = {prev_scale[0], prev_scale[1], prev_scale[2], 0},
	}
	count^ = idx + 1
}

update_pass_timings :: proc(eng: ^Engine) {
	sample_cmd_ms :: proc(ctx: ^oregl.Context, cmd: oregl.Command_Handle, prev: ^Pass_Timer_Prev) -> f32 {
		st := oregl.command_stats(ctx, cmd)
		if st.gpu_samples > prev.samples {
			ds := st.gpu_samples - prev.samples
			dn := st.gpu_time_ns - prev.ns
			prev.samples = st.gpu_samples
			prev.ns = st.gpu_time_ns
			return f32(f64(dn) / f64(ds) / 1e6)
		}
		if st.gpu_samples > 0 {
			return f32(f64(st.gpu_time_ns) / f64(st.gpu_samples) / 1e6)
		}
		return 0
	}
	blend_ema :: proc(old_v, new_v: f32) -> f32 {
		if new_v <= 0 {
			return old_v
		}
		if old_v <= 0 {
			return new_v
		}
		return old_v * 0.85 + new_v * 0.15
	}

	gbuf_ms := sample_cmd_ms(eng.ctx, eng.gbuf_scope, &eng.prev_timers[0])
	r0_ms := sample_cmd_ms(eng.ctx, eng.restir_temp_cmd, &eng.prev_timers[1])
	r1_ms := sample_cmd_ms(eng.ctx, eng.restir_spatial_cmd, &eng.prev_timers[2])
	rt_ms := sample_cmd_ms(eng.ctx, eng.rt_cmd, &eng.prev_timers[3])
	taa_ms := sample_cmd_ms(eng.ctx, eng.accum_cmd, &eng.prev_timers[4])
	vfx_ms := sample_cmd_ms(eng.ctx, eng.spark_cmd, &eng.prev_timers[5])

	eng.timings.gbuf_gpu_ms = blend_ema(eng.timings.gbuf_gpu_ms, gbuf_ms)
	eng.timings.restir_gpu_ms = blend_ema(eng.timings.restir_gpu_ms, r0_ms + r1_ms)
	eng.timings.rt_gpu_ms = blend_ema(eng.timings.rt_gpu_ms, rt_ms)
	eng.timings.taa_gpu_ms = blend_ema(eng.timings.taa_gpu_ms, taa_ms)
	eng.timings.vfx_gpu_ms = blend_ema(eng.timings.vfx_gpu_ms, vfx_ms)
	eng.timings.total_gpu_ms = eng.timings.gbuf_gpu_ms + eng.timings.restir_gpu_ms +
		eng.timings.rt_gpu_ms + eng.timings.taa_gpu_ms + eng.timings.vfx_gpu_ms
}

engine_step_and_render :: proc(eng: ^Engine, raw_dt: f32) {
	ctx := eng.ctx
	if ctx == nil || ctx.context_lost {
		return
	}

	dt := clamp(raw_dt, f32(0.001), f32(0.04))
	sim_dt := eng.settings.slow_mo ? dt * 0.25 : dt

	oregl.begin_frame(ctx, f64(dt))
	_, _ = oregl.shader_watcher_poll(&eng.watcher, f64(dt))
	oregl.transient_reset(ctx, &eng.spark_ring)
	update_camera_basis(&eng.cam)

	phys_t0 := time.tick_now()
	step_physics(&eng.pw, sim_dt, eng.settings.wind, eng.settings.guard_enable)
	eng.timings.physics_ms = f32(f64(time.tick_since(phys_t0)) / 1e6)

	render_t0 := time.tick_now()
	upload_cloth_mesh(eng)
	dyn_min, dyn_max, banner_min, banner_max, num_lights := upload_dynamic_scene_textures(eng)

	aspect := f32(eng.internal_w) / f32(max(i32(1), eng.internal_h))
	unjittered_vp := build_view_proj_matrix(
		eng.cam.pos, eng.cam.fwd, eng.cam.right, eng.cam.up,
		eng.cam.fov_rad, aspect, 0.15, 65.0,
	)
	if !eng.has_prev_vp {
		eng.prev_vp = unjittered_vp
		eng.prev_cam_pos = eng.cam.pos
		eng.has_prev_vp = true
	}
	curr_vp := unjittered_vp
	jitter_ndc := [2]f32{0, 0}
	view_uses_taa := eng.settings.view_mode == .Final || eng.settings.view_mode == .History_Len
	jitter_scale := clamp((eng.settings.denoise - 0.45) / 0.40, f32(0.0), f32(1.0))
	if eng.settings.taa_jitter && view_uses_taa && jitter_scale > 0.0 {
		j_idx := (eng.frame_count % 8) + 1
		jitter_ndc[0] = (halton(j_idx, 2) - 0.5) * (2.0 / f32(eng.internal_w)) * jitter_scale
		jitter_ndc[1] = (halton(j_idx, 3) - 0.5) * (2.0 / f32(eng.internal_h)) * jitter_scale
		curr_vp = apply_projection_jitter(unjittered_vp, jitter_ndc[0], jitter_ndc[1])
	}

	cam_ubo_data := Camera_UBO{
		view_proj     = curr_vp,
		unjittered_vp = unjittered_vp,
		prev_vp       = eng.prev_vp,
		cam_pos       = {eng.cam.pos[0], eng.cam.pos[1], eng.cam.pos[2], 1.0},
	}
	_ = oregl.buffer_subdata(ctx, eng.cam_ubo, slice.bytes_from_ptr(&cam_ubo_data, size_of(Camera_UBO)))

	id_quat := [4]f32{0, 0, 0, 1}
	zero_off := [3]f32{0, 0, 0}

	box_count := 0
	for i in 0 ..< STATIC_COUNT {
		sb := STATIC_BOXES[i]
		push_box_inst(eng, &box_count, sb.c, id_quat, sb.h, zero_off, sb.c, id_quat, sb.h, sb.mat)
	}
	sph_count := 0
	for i in 0 ..< eng.pw.num_bodies {
		b := &eng.pw.bodies[i]
		#partial switch b.type_id {
		case .Crate, .Keg:
			mat := b.type_id == .Keg ? i32(5) : i32(4)
			push_box_inst(eng, &box_count, b.pos, b.quat, b.curr_scale, zero_off, b.frame_prev_pos, b.frame_prev_quat, b.prev_scale, mat)
		case .Sword:
			push_box_inst(eng, &box_count, b.pos, b.quat, {0.07, 0.02, 0.75}, {0, 0, 0.30}, b.frame_prev_pos, b.frame_prev_quat, {0.07, 0.02, 0.75}, 6)
			push_box_inst(eng, &box_count, b.pos, b.quat, {0.30, 0.045, 0.05}, {0, 0, -0.48}, b.frame_prev_pos, b.frame_prev_quat, {0.30, 0.045, 0.05}, 11)
			push_box_inst(eng, &box_count, b.pos, b.quat, {0.045, 0.045, 0.21}, {0, 0, -0.74}, b.frame_prev_pos, b.frame_prev_quat, {0.045, 0.045, 0.21}, 11)
		case .Orb_Fire, .Orb_Ice, .Slime:
			if sph_count < MAX_BATCH_SPHERES {
				m := b.type_id == .Orb_Fire ? i32(7) : (b.type_id == .Orb_Ice ? i32(8) : i32(9))
				eng.sph_insts[sph_count] = GBuf_Instance{
					pos_mat    = {b.pos[0], b.pos[1], b.pos[2], f32(m)},
					quat       = b.quat,
					scale      = {b.curr_scale[0], b.curr_scale[1], b.curr_scale[2], 0},
					local_off  = {0, 0, 0, 0},
					prev_pos   = {b.frame_prev_pos[0], b.frame_prev_pos[1], b.frame_prev_pos[2], 0},
					prev_quat  = b.frame_prev_quat,
					prev_scale = {b.prev_scale[0], b.prev_scale[1], b.prev_scale[2], 0},
				}
				sph_count += 1
			}
		}
	}
	if eng.pw.guard.enabled {
		for i in 0 ..< GUARD_BONES {
			gb := eng.pw.guard.bones[i]
			push_box_inst(eng, &box_count, gb.pos, gb.quat, gb.half, zero_off, gb.prev_pos, gb.prev_quat, gb.half, gb.mat_mode)
		}
	}

	for i in 0 ..< eng.tlas.num_insts {
		inst := eng.tlas.insts[i]
		iq := q_from_axis_angle({0, 1, 0}, inst.yaw)
		eng.braz_insts[i] = GBuf_Instance{
			pos_mat    = {inst.pos[0], inst.pos[1], inst.pos[2], f32(inst.mat_mode)},
			quat       = iq,
			scale      = {inst.scale, inst.scale, inst.scale, 0},
			local_off  = {0, 0, 0, 0},
			prev_pos   = {inst.pos[0], inst.pos[1], inst.pos[2], 0},
			prev_quat  = iq,
			prev_scale = {inst.scale, inst.scale, inst.scale, 0},
		}
	}

	if box_count > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.box_inst_vbo, eng.box_insts[:box_count])
	}
	if sph_count > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.sph_inst_vbo, eng.sph_insts[:sph_count])
	}
	if eng.tlas.num_insts > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.braz_inst_vbo, eng.braz_insts[:eng.tlas.num_insts])
	}

	if oregl.scope_begin(ctx, eng.gbuf_scope) {
		oregl.clear(ctx, oregl.Clear_Options{
			color = [4]f32{0, 0, 0, 0},
			depth = f32(1.0),
		})
		if box_count > 0 {
			args := oregl.Draw_Args{instances = i32(box_count)}
			_ = oregl.draw(ctx, eng.gbuf_box_cmd, &args)
		}
		if eng.tlas.num_insts > 0 {
			args := oregl.Draw_Args{instances = i32(eng.tlas.num_insts)}
			_ = oregl.draw(ctx, eng.gbuf_brazier_cmd, &args)
		}
		if sph_count > 0 {
			args := oregl.Draw_Args{instances = i32(sph_count)}
			_ = oregl.draw(ctx, eng.gbuf_sphere_cmd, &args)
		}
		_ = oregl.draw(ctx, eng.gbuf_cloth_cmd)
		oregl.scope_end(ctx)
	}

	g_pos_depth := oregl.framebuffer_color_texture(ctx, eng.gbuf_fbo, 0)
	g_norm_rough := oregl.framebuffer_color_texture(ctx, eng.gbuf_fbo, 1)
	g_albedo_emiss := oregl.framebuffer_color_texture(ctx, eng.gbuf_fbo, 2)
	g_motion_meta := oregl.framebuffer_color_texture(ctx, eng.gbuf_fbo, 3)

	res_v := [2]f32{f32(eng.internal_w), f32(eng.internal_h)}

	if eng.settings.restir_enable {
		prev_restir_tex := oregl.ping_pong_read_texture(ctx, &eng.restir_pp, 0)
		rtmp_u := [8]oregl.Uniform_Binding{
			{name = "uGPosDepth", value = g_pos_depth, sampler = eng.nearest_clamp},
			{name = "uGNormRough", value = g_norm_rough, sampler = eng.nearest_clamp},
			{name = "uGAlbedoEmiss", value = g_albedo_emiss, sampler = eng.nearest_clamp},
			{name = "uGMotionMeta", value = g_motion_meta, sampler = eng.nearest_clamp},
			{name = "uPrevReservoir", value = prev_restir_tex, sampler = eng.nearest_clamp},
			{name = "uNumLights", value = i32(num_lights)},
			{name = "uRes", value = res_v},
			{name = "uFrame", value = i32(eng.frame_count)},
		}
		rtmp_args := oregl.Draw_Args{uniforms = rtmp_u[:]}
		_ = oregl.draw(ctx, eng.restir_temp_cmd, &rtmp_args)

		restir_temp_tex := oregl.framebuffer_color_texture(ctx, eng.restir_temp_fbo, 0)
		restir_write_fbo := oregl.ping_pong_write_fbo(&eng.restir_pp)
		rsp_u := [8]oregl.Uniform_Binding{
			{name = "uCurrReservoir", value = restir_temp_tex, sampler = eng.nearest_clamp},
			{name = "uGPosDepth", value = g_pos_depth, sampler = eng.nearest_clamp},
			{name = "uGNormRough", value = g_norm_rough, sampler = eng.nearest_clamp},
			{name = "uGAlbedoEmiss", value = g_albedo_emiss, sampler = eng.nearest_clamp},
			{name = "uGMotionMeta", value = g_motion_meta, sampler = eng.nearest_clamp},
			{name = "uNumLights", value = i32(num_lights)},
			{name = "uRes", value = res_v},
			{name = "uFrame", value = i32(eng.frame_count)},
		}
		rsp_args := oregl.Draw_Args{
			uniforms = rsp_u[:],
			state    = oregl.State_Overrides{framebuffer = restir_write_fbo},
		}
		_ = oregl.draw(ctx, eng.restir_spatial_cmd, &rsp_args)
		oregl.ping_pong_swap(&eng.restir_pp)
	}

	restir_final_tex := oregl.ping_pong_read_texture(ctx, &eng.restir_pp, 0)
	hist_read_tex := oregl.ping_pong_read_texture(ctx, &eng.accum_pp, 0)
	hist_len_read_tex := oregl.ping_pong_read_texture(ctx, &eng.accum_pp, 1)

	tan_half_fov := math.tan(eng.cam.fov_rad * 0.5)
	atmo := get_atmosphere(eng.settings.time_of_day)
	rt_u := [33]oregl.Uniform_Binding{
		{name = "uGPosDepth", value = g_pos_depth, sampler = eng.nearest_clamp},
		{name = "uGNormRough", value = g_norm_rough, sampler = eng.nearest_clamp},
		{name = "uGAlbedoEmiss", value = g_albedo_emiss, sampler = eng.nearest_clamp},
		{name = "uGMotionMeta", value = g_motion_meta, sampler = eng.nearest_clamp},
		{name = "uPrevRadiTex", value = hist_read_tex, sampler = eng.nearest_clamp},
		{name = "uRestirTex", value = restir_final_tex, sampler = eng.nearest_clamp},
		{name = "uDynMin", value = dyn_min},
		{name = "uDynMax", value = dyn_max},
		{name = "uBannerMin", value = banner_min[:]},
		{name = "uBannerMax", value = banner_max[:]},
		{name = "uGuardMin", value = eng.pw.guard.aabb_min},
		{name = "uGuardMax", value = eng.pw.guard.aabb_max},
		{name = "uGuardEnabled", value = eng.pw.guard.enabled ? i32(1) : i32(0)},
		{name = "uUseRestir", value = eng.settings.restir_enable ? i32(1) : i32(0)},
		{name = "uNumLights", value = i32(num_lights)},
		{name = "uGiMode", value = i32(eng.settings.gi_mode)},
		{name = "uNumBodies", value = i32(eng.pw.num_bodies)},
		{name = "uRes", value = res_v},
		{name = "uFrame", value = i32(eng.frame_count)},
		{name = "uCamPos", value = eng.cam.pos},
		{name = "uPrevCamPos", value = eng.prev_cam_pos},
		{name = "uCamFwd", value = eng.cam.fwd},
		{name = "uCamRight", value = eng.cam.right},
		{name = "uCamUp", value = eng.cam.up},
		{name = "uTanHalfFov", value = tan_half_fov},
		{name = "uAspect", value = aspect},
		{name = "uJitterNdc", value = jitter_ndc},
		{name = "uPrevViewProj", value = eng.prev_vp},
		{name = "uSunDir", value = atmo.sun_dir},
		{name = "uSunCol", value = atmo.sun_col},
		{name = "uSkyTop", value = atmo.sky_top},
		{name = "uSkyHoriz", value = atmo.sky_horiz},
		{name = "uFogDensity", value = eng.settings.fog_density},
	}
	rt_args := oregl.Draw_Args{uniforms = rt_u[:]}
	_ = oregl.draw(ctx, eng.rt_cmd, &rt_args)

	rt_tex := oregl.framebuffer_color_texture(ctx, eng.rt_fbo, 0)
	accum_write_fbo := oregl.ping_pong_write_fbo(&eng.accum_pp)
	accum_u := [7]oregl.Uniform_Binding{
		{name = "uCurrTex", value = rt_tex, sampler = eng.nearest_clamp},
		{name = "uHistTex", value = hist_read_tex, sampler = eng.nearest_clamp},
		{name = "uPrevHistLenTex", value = hist_len_read_tex, sampler = eng.nearest_clamp},
		{name = "uGPosDepth", value = g_pos_depth, sampler = eng.nearest_clamp},
		{name = "uGMotionMeta", value = g_motion_meta, sampler = eng.nearest_clamp},
		{name = "uRes", value = res_v},
		{name = "uDenoiseBlend", value = eng.settings.denoise},
	}
	accum_args := oregl.Draw_Args{
		uniforms = accum_u[:],
		state    = oregl.State_Overrides{framebuffer = accum_write_fbo},
	}
	_ = oregl.draw(ctx, eng.accum_cmd, &accum_args)
	oregl.ping_pong_swap(&eng.accum_pp)

	hist_len_out_tex := oregl.ping_pong_read_texture(ctx, &eng.accum_pp, 1)
	final_hdr_tex := oregl.ping_pong_read_texture(ctx, &eng.accum_pp, 0)

	if eng.settings.vfx_enable && eng.pw.num_sparks > 0 {
		_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
			src_fbo = oregl.ping_pong_read_fbo(&eng.accum_pp),
			dst_fbo = eng.vfx_fbo,
			color   = true,
		})
		ns := eng.pw.num_sparks
		for i in 0 ..< ns {
			sp := eng.pw.sparks[i]
			alpha := clamp(sp.life / max(sp.max_life, 0.01), f32(0.0), f32(1.0))
			eng.spark_insts[i] = Spark_Instance{
				pos_size    = {sp.pos[0], sp.pos[1], sp.pos[2], sp.size * (0.45 + 0.55 * alpha)},
				color_alpha = {sp.color[0], sp.color[1], sp.color[2], alpha},
			}
		}
		if s_buf, s_off, s_ok := oregl.transient_alloc_slice(ctx, &eng.spark_ring, eng.spark_insts[:ns], 16); s_ok {
			spark_u := [2]oregl.Uniform_Binding{
				{name = "uCamRight", value = eng.cam.right},
				{name = "uCamUp", value = eng.cam.up},
			}
			spark_attrs := [3]oregl.Attribute_Desc{
				{location = 0, buffer = eng.spark_q_vbo, size = 2, type = .F32, stride = size_of([2]f32)},
				{location = 1, buffer = s_buf, size = 4, type = .F32, stride = size_of(Spark_Instance), offset = s_off + offset_of(Spark_Instance, pos_size), divisor = 1},
				{location = 2, buffer = s_buf, size = 4, type = .F32, stride = size_of(Spark_Instance), offset = s_off + offset_of(Spark_Instance, color_alpha), divisor = 1},
			}
			spark_args := oregl.Draw_Args{
				attributes = spark_attrs[:],
				uniforms   = spark_u[:],
				instances  = i32(ns),
			}
			_ = oregl.draw(ctx, eng.spark_cmd, &spark_args)
		}
		final_hdr_tex = oregl.framebuffer_color_texture(ctx, eng.vfx_fbo, 0)
	}

	disp_u := [8]oregl.Uniform_Binding{
		{name = "uAccumTex", value = final_hdr_tex, sampler = eng.nearest_clamp},
		{name = "uHistLenTex", value = hist_len_out_tex, sampler = eng.nearest_clamp},
		{name = "uGAlbedoEmiss", value = g_albedo_emiss, sampler = eng.nearest_clamp},
		{name = "uGNormRough", value = g_norm_rough, sampler = eng.nearest_clamp},
		{name = "uGMotionMeta", value = g_motion_meta, sampler = eng.nearest_clamp},
		{name = "uRes", value = res_v},
		{name = "uViewMode", value = i32(eng.settings.view_mode)},
		{name = "uDither", value = eng.settings.dither ? i32(1) : i32(0)},
	}
	disp_args := oregl.Draw_Args{uniforms = disp_u[:]}
	_ = oregl.draw(ctx, eng.display_cmd, &disp_args)

	eng.prev_vp = unjittered_vp
	eng.prev_cam_pos = eng.cam.pos
	eng.frame_count += 1

	cpu_r := f32(f64(time.tick_since(render_t0)) / 1e6)
	eng.timings.cpu_render_ms = eng.timings.cpu_render_ms <= 0 ? cpu_r : (eng.timings.cpu_render_ms * 0.85 + cpu_r * 0.15)

	_ = oregl.poll_timers(ctx)
	update_pass_timings(eng)
}

engine_run_smoke_verification :: proc(eng: ^Engine) -> (bool, u32) {
	ctx := eng.ctx
	saved_settings := eng.settings

	presets := [4]Preset_Kind{.Courtyard, .Jenga, .Basin, .Stress}
	for p in presets {
		load_preset(&eng.pw, p)
		for _ in 0 ..< 4 {
			engine_step_and_render(eng, 1.0 / 60.0)
		}
	}

	load_preset(&eng.pw, .Courtyard)
	launch_projectile(&eng.pw, &eng.cam, .Orb_Fire)
	drop_eight(&eng.pw, .Slime)

	gi_modes := [3]GI_Mode{.One_Bounce_Feedback, .One_Bounce_Fast, .Two_Bounce_Full}
	for gm in gi_modes {
		eng.settings.gi_mode = gm
		eng.settings.restir_enable = (gm != .One_Bounce_Fast)
		engine_step_and_render(eng, 1.0 / 60.0)
	}

	eng.settings.restir_enable = true
	eng.settings.taa_jitter = false
	eng.settings.gi_mode = .One_Bounce_Feedback
	engine_set_render_scale(eng, 480)
	for _ in 0 ..< 3 {
		engine_step_and_render(eng, 1.0 / 60.0)
	}
	eng.settings.taa_jitter = true
	engine_set_render_scale(eng, MAX_INTERNAL_WIDTH)
	engine_step_and_render(eng, 1.0 / 60.0)
	engine_set_render_scale(eng, 320)

	for vm in View_Mode {
		eng.settings.view_mode = vm
		eng.settings.dither = (vm == .Final)
		engine_step_and_render(eng, 1.0 / 60.0)
	}

	eng.settings = saved_settings
	for _ in 0 ..< 4 {
		engine_step_and_render(eng, 1.0 / 60.0)
	}

	read_fbo := eng.settings.vfx_enable && eng.pw.num_sparks > 0 ? eng.vfx_fbo : oregl.ping_pong_read_fbo(&eng.accum_pp)
	hdr_px: [4 * 4 * 4]f32
	hdr_ok := oregl.read_pixels(ctx, oregl.Read_Options{
		x           = eng.internal_w / 2 - 2,
		y           = eng.internal_h / 2 - 2,
		width       = 4,
		height      = 4,
		framebuffer = read_fbo,
		format      = .RGBA32F,
	}, slice.to_bytes(hdr_px[:]))

	non_zero := false
	for i in 0 ..< 16 {
		if hdr_px[i * 4 + 0] > 0.001 || hdr_px[i * 4 + 1] > 0.001 || hdr_px[i * 4 + 2] > 0.001 {
			non_zero = true
			break
		}
	}

	gl_err := u32(oregl.get_error(ctx))
	load_preset(&eng.pw, .Courtyard)
	oregl.ping_pong_clear(ctx, &eng.restir_pp, {-1, 0, 0, 0})
	oregl.ping_pong_clear(ctx, &eng.accum_pp, {0, 0, 0, 0})
	eng.has_prev_vp = false
	return hdr_ok && non_zero && gl_err == 0, gl_err
}
