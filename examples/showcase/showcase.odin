package showcase

import "core:math"
import "core:math/linalg"
import "core:slice"
import "../../oregl"

Scene_Id :: enum i32 {
	Instanced_PBR_Scope = 0,
	MRT_Deferred        = 1,
	Shadow_Samplers     = 2,
	Cubemap_Portal_Occ  = 3,
	Vertex_Pulling      = 4,
	Ping_Pong_RD        = 5,
	Ping_Pong_3D_Vol    = 6,
	TF_Particles        = 7,
	Scatter_Physarum    = 8,
	Prefix_Compaction   = 9,
	MSAA_PBO_Compressed = 10,
}

SCENE_COUNT :: 11

Camera :: struct {
	yaw:    f32,
	pitch:  f32,
	dist:   f32,
	target: [3]f32,
	fov:    f32,
}

Camera_UBO_Data :: struct {
	view:      matrix[4, 4]f32,
	proj:      matrix[4, 4]f32,
	view_proj: matrix[4, 4]f32,
	cam_pos:   [4]f32,
	time_res:  [4]f32,
}

Mesh_Vertex :: struct {
	pos:    [3]f32,
	normal: [3]f32,
	uv:     [2]f32,
}

Mesh_GPU :: struct {
	vbo:         oregl.Buffer_Handle,
	ebo:         oregl.Elements_Handle,
	vao:         oregl.VAO_Handle,
	index_count: i32,
}

Showcase_Params :: struct {
	paused:             bool,
	time_scale:         f32,

	s0_instances:       i32,
	s0_speed:           f32,
	s0_wave:            f32,
	s0_shading:         i32,
	s0_transparent:     bool,
	s0_sort_alpha:      bool,
	s0_cull_mode:       i32,

	s1_view_mode:       i32,
	s1_light_count:     i32,
	s1_exposure:        f32,
	s1_specular:        f32,
	s1_emissive:        f32,

	s2_sun_angle:       f32,
	s2_sun_elev:        f32,
	s2_pcf_mode:        i32,
	s2_bias:            f32,
	s2_show_pip:        bool,
	s2_tex_layer:       i32,
	s2_anisotropy:      f32,
	s2_min_lod:         f32,

	s3_metallic:        f32,
	s3_portal_size:     f32,
	s3_show_portal:     bool,
	s3_live_cubemap:    bool,
	s3_show_occluder:   bool,

	s4_mode:            i32,
	s4_line_width:      f32,
	s4_twist_p:         i32,
	s4_twist_q:         i32,
	s4_morph_speed:     f32,
	s4_palette:         i32,

	s5_preset:          i32,
	s5_feed:            f32,
	s5_kill:            f32,
	s5_substeps:        i32,
	s5_brush_radius:    f32,
	s5_colormap:        i32,
	s5_smooth_display:  bool,

	s6_swirl:           f32,
	s6_decay:           f32,
	s6_emission:        f32,
	s6_steps:           i32,
	s6_palette:         i32,
	s6_slice_view:      bool,
	s6_slice_z:         f32,

	s7_count:           i32,
	s7_curl:            f32,
	s7_attractor:       f32,
	s7_damping:         f32,
	s7_point_size:      f32,
	s7_color_mode:      i32,

	s8_mode:            i32,
	s8_speed:           f32,
	s8_sensor_angle:    f32,
	s8_decay:           f32,
	s8_deposit:         f32,
	s8_show_hist:       bool,

	s9_threshold:       f32,
	s9_anim_speed:      f32,
	s9_pattern:         i32,
	s9_zoom_compacted:  bool,

	s10_split:          f32,
	s10_zoom:           f32,
	s10_spin_speed:     f32,
	s10_show_insets:    bool,
	s10_pbo_animate:    bool,
}

Showcase_Stats :: struct {
	draw_calls:         u64,
	state_changes:      u64,
	gpu_ms:             f32,
	cpu_ms:             f32,
	readback_a:         f32,
	readback_b:         f32,
	last_gl_err:        u32,
	self_test_passed:   bool,
}

Showcase :: struct {
	ctx:           ^oregl.Context,
	width:         i32,
	height:        i32,
	scene:         Scene_Id,
	time:          f32,
	frame_index:   u64,
	cam:           Camera,
	params:        Showcase_Params,
	stats:         Showcase_Stats,

	pointer_uv:    [2]f32,
	pointer_down:  bool,

	cube_mesh:     Mesh_GPU,
	sphere_mesh:   Mesh_GPU,
	plane_mesh:    Mesh_GPU,
	camera_ubo:    oregl.Buffer_Handle,
	cam_scope:     oregl.Command_Handle,
	transient:     oregl.Transient_Buffer,
	ubo_ring:      oregl.Transient_Buffer,
	float_fmt:     oregl.Texture_Format,
	blend_flt_fmt: oregl.Texture_Format,

	s0:            Scene0_State,
	s1:            Scene1_State,
	s2:            Scene2_State,
	s3:            Scene3_State,
	s4:            Scene4_State,
	s5:            Scene5_State,
	s6:            Scene6_State,
	s7:            Scene7_State,
	s8:            Scene8_State,
	s9:            Scene9_State,
	s10:           Scene10_State,
}

default_params :: proc() -> Showcase_Params {
	return Showcase_Params{
		paused            = false,
		time_scale        = 1.0,

		s0_instances      = 1024,
		s0_speed          = 1.0,
		s0_wave           = 0.85,
		s0_shading        = 0,
		s0_transparent    = false,
		s0_sort_alpha     = true,
		s0_cull_mode      = 0,

		s1_view_mode      = 0,
		s1_light_count    = 6,
		s1_exposure       = 1.15,
		s1_specular       = 1.0,
		s1_emissive       = 1.35,

		s2_sun_angle      = 0.65,
		s2_sun_elev       = 0.78,
		s2_pcf_mode       = 2,
		s2_bias           = 0.0025,
		s2_show_pip       = true,
		s2_tex_layer      = 0,
		s2_anisotropy     = 8.0,
		s2_min_lod        = 0.0,

		s3_metallic       = 0.92,
		s3_portal_size    = 0.52,
		s3_show_portal    = true,
		s3_live_cubemap   = true,
		s3_show_occluder  = true,

		s4_mode           = 0,
		s4_line_width     = 3.5,
		s4_twist_p        = 3,
		s4_twist_q        = 5,
		s4_morph_speed    = 0.65,
		s4_palette        = 0,

		s5_preset         = 0,
		s5_feed           = 0.0545,
		s5_kill           = 0.062,
		s5_substeps       = 8,
		s5_brush_radius   = 0.045,
		s5_colormap       = 0,
		s5_smooth_display = true,

		s6_swirl          = 1.15,
		s6_decay          = 0.965,
		s6_emission       = 1.45,
		s6_steps          = 56,
		s6_palette        = 0,
		s6_slice_view     = false,
		s6_slice_z        = 0.5,

		s7_count          = 32768,
		s7_curl           = 1.25,
		s7_attractor      = 1.1,
		s7_damping        = 0.985,
		s7_point_size     = 3.0,
		s7_color_mode     = 0,

		s8_mode           = 0,
		s8_speed          = 1.1,
		s8_sensor_angle   = 0.45,
		s8_decay          = 0.90,
		s8_deposit        = 0.09,
		s8_show_hist      = true,

		s9_threshold      = 0.48,
		s9_anim_speed     = 0.85,
		s9_pattern        = 0,
		s9_zoom_compacted = false,

		s10_split         = 0.5,
		s10_zoom          = 2.2,
		s10_spin_speed    = 0.35,
		s10_show_insets   = true,
		s10_pbo_animate   = true,
	}
}

default_camera_for_scene :: proc(id: Scene_Id) -> Camera {
	switch id {
	case .Instanced_PBR_Scope:
		return Camera{yaw = 0.55, pitch = 0.42, dist = 15.5, target = {0, 0.2, 0}, fov = 48}
	case .MRT_Deferred:
		return Camera{yaw = 0.45, pitch = 0.34, dist = 11.5, target = {0, 1.0, 0}, fov = 46}
	case .Shadow_Samplers:
		return Camera{yaw = 0.72, pitch = 0.48, dist = 12.0, target = {0, 0.8, 0}, fov = 46}
	case .Cubemap_Portal_Occ:
		return Camera{yaw = 0.22, pitch = 0.16, dist = 6.8, target = {0, 0.4, 0}, fov = 48}
	case .Vertex_Pulling:
		return Camera{yaw = 0.4, pitch = 0.25, dist = 5.6, target = {0, 0, 0}, fov = 46}
	case .Ping_Pong_3D_Vol:
		return Camera{yaw = 0.6, pitch = 0.3, dist = 3.65, target = {0, 0, 0}, fov = 45}
	case .TF_Particles:
		return Camera{yaw = 0.35, pitch = 0.22, dist = 6.2, target = {0, 0, 0}, fov = 50}
	case .Ping_Pong_RD, .Scatter_Physarum, .Prefix_Compaction, .MSAA_PBO_Compressed:
		return Camera{yaw = 0, pitch = 0, dist = 5.0, target = {0, 0, 0}, fov = 45}
	}
	return Camera{yaw = 0.5, pitch = 0.35, dist = 10.0, target = {0, 0, 0}, fov = 46}
}

camera_matrices :: proc(cam: Camera, w, h: i32) -> (view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	aspect := f32(max(w, 1)) / f32(max(h, 1))
	cp := math.cos(cam.pitch)
	sp := math.sin(cam.pitch)
	cy := math.cos(cam.yaw)
	sy := math.sin(cam.yaw)
	eye = cam.target + [3]f32{cam.dist * cp * sy, cam.dist * sp, cam.dist * cp * cy}
	view = linalg.matrix4_look_at_f32(eye, cam.target, {0, 1, 0})
	proj = linalg.matrix4_perspective_f32(cam.fov * math.RAD_PER_DEG, aspect, 0.1, 120.0)
	vp = proj * view
	return
}

mat4_trs :: proc(pos: [3]f32, rx, ry, rz: f32, scale: [3]f32) -> matrix[4, 4]f32 {
	t := linalg.matrix4_translate_f32(pos)
	r := linalg.matrix4_rotate_f32(ry, {0, 1, 0}) * linalg.matrix4_rotate_f32(rx, {1, 0, 0}) * linalg.matrix4_rotate_f32(rz, {0, 0, 1})
	s := linalg.matrix4_scale_f32(scale)
	return t * r * s
}

mesh_create_gpu :: proc(ctx: ^oregl.Context, verts: []Mesh_Vertex, indices: []u16) -> (Mesh_GPU, bool) {
	vbo, vok := oregl.buffer_create_slice(ctx, verts, .Array, .Static_Draw, true)
	if !vok {
		return {}, false
	}
	ebo, eok := oregl.elements_create_u16(ctx, indices, .Triangles, .Static_Draw, true)
	if !eok {
		oregl.buffer_destroy(ctx, vbo)
		return {}, false
	}
	vao, aok := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = vbo, size = 3, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, pos)},
			{location = 1, buffer = vbo, size = 3, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, normal)},
			{location = 2, buffer = vbo, size = 2, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, uv)},
		},
		elements = ebo,
	})
	if !aok {
		oregl.elements_destroy(ctx, ebo)
		oregl.buffer_destroy(ctx, vbo)
		return {}, false
	}
	return Mesh_GPU{vbo = vbo, ebo = ebo, vao = vao, index_count = i32(len(indices))}, true
}

mesh_destroy_gpu :: proc(ctx: ^oregl.Context, m: ^Mesh_GPU) {
	if m.vao.id != 0 {
		oregl.vao_destroy(ctx, m.vao)
	}
	if m.ebo.id != 0 {
		oregl.elements_destroy(ctx, m.ebo)
	}
	if m.vbo.id != 0 {
		oregl.buffer_destroy(ctx, m.vbo)
	}
	m^ = {}
}

build_cube_mesh :: proc(ctx: ^oregl.Context) -> (Mesh_GPU, bool) {
	verts := [24]Mesh_Vertex{
		{{-0.5, -0.5,  0.5}, { 0,  0,  1}, {0, 0}},
		{{ 0.5, -0.5,  0.5}, { 0,  0,  1}, {1, 0}},
		{{ 0.5,  0.5,  0.5}, { 0,  0,  1}, {1, 1}},
		{{-0.5,  0.5,  0.5}, { 0,  0,  1}, {0, 1}},

		{{ 0.5, -0.5, -0.5}, { 0,  0, -1}, {0, 0}},
		{{-0.5, -0.5, -0.5}, { 0,  0, -1}, {1, 0}},
		{{-0.5,  0.5, -0.5}, { 0,  0, -1}, {1, 1}},
		{{ 0.5,  0.5, -0.5}, { 0,  0, -1}, {0, 1}},

		{{ 0.5, -0.5,  0.5}, { 1,  0,  0}, {0, 0}},
		{{ 0.5, -0.5, -0.5}, { 1,  0,  0}, {1, 0}},
		{{ 0.5,  0.5, -0.5}, { 1,  0,  0}, {1, 1}},
		{{ 0.5,  0.5,  0.5}, { 1,  0,  0}, {0, 1}},

		{{-0.5, -0.5, -0.5}, {-1,  0,  0}, {0, 0}},
		{{-0.5, -0.5,  0.5}, {-1,  0,  0}, {1, 0}},
		{{-0.5,  0.5,  0.5}, {-1,  0,  0}, {1, 1}},
		{{-0.5,  0.5, -0.5}, {-1,  0,  0}, {0, 1}},

		{{-0.5,  0.5,  0.5}, { 0,  1,  0}, {0, 0}},
		{{ 0.5,  0.5,  0.5}, { 0,  1,  0}, {1, 0}},
		{{ 0.5,  0.5, -0.5}, { 0,  1,  0}, {1, 1}},
		{{-0.5,  0.5, -0.5}, { 0,  1,  0}, {0, 1}},

		{{-0.5, -0.5, -0.5}, { 0, -1,  0}, {0, 0}},
		{{ 0.5, -0.5, -0.5}, { 0, -1,  0}, {1, 0}},
		{{ 0.5, -0.5,  0.5}, { 0, -1,  0}, {1, 1}},
		{{-0.5, -0.5,  0.5}, { 0, -1,  0}, {0, 1}},
	}
	indices: [36]u16
	for f in 0 ..< 6 {
		b := u16(f * 4)
		o := f * 6
		indices[o + 0] = b + 0
		indices[o + 1] = b + 1
		indices[o + 2] = b + 2
		indices[o + 3] = b + 0
		indices[o + 4] = b + 2
		indices[o + 5] = b + 3
	}
	return mesh_create_gpu(ctx, verts[:], indices[:])
}

build_plane_mesh :: proc(ctx: ^oregl.Context) -> (Mesh_GPU, bool) {
	verts := [4]Mesh_Vertex{
		{{-1, 0,  1}, {0, 1, 0}, {0, 0}},
		{{ 1, 0,  1}, {0, 1, 0}, {1, 0}},
		{{ 1, 0, -1}, {0, 1, 0}, {1, 1}},
		{{-1, 0, -1}, {0, 1, 0}, {0, 1}},
	}
	indices := [6]u16{0, 1, 2, 0, 2, 3}
	return mesh_create_gpu(ctx, verts[:], indices[:])
}

build_sphere_mesh :: proc(ctx: ^oregl.Context, seg_u, seg_v: int) -> (Mesh_GPU, bool) {
	verts := make([dynamic]Mesh_Vertex, 0, (seg_u + 1) * (seg_v + 1))
	defer delete(verts)
	indices := make([dynamic]u16, 0, seg_u * seg_v * 6)
	defer delete(indices)

	for iv in 0 ..= seg_v {
		v := f32(iv) / f32(seg_v)
		phi := v * math.PI
		sp := math.sin(phi)
		cp := math.cos(phi)
		for iu in 0 ..= seg_u {
			u := f32(iu) / f32(seg_u)
			theta := u * math.TAU
			nx := sp * math.cos(theta)
			ny := cp
			nz := sp * math.sin(theta)
			append(&verts, Mesh_Vertex{
				pos    = {nx, ny, nz},
				normal = {nx, ny, nz},
				uv     = {u, v},
			})
		}
	}
	stride := seg_u + 1
	for iv in 0 ..< seg_v {
		for iu in 0 ..< seg_u {
			a := u16(iv * stride + iu)
			b := u16((iv + 1) * stride + iu)
			c := u16((iv + 1) * stride + iu + 1)
			d := u16(iv * stride + iu + 1)
			append(&indices, a, d, b)
			append(&indices, d, c, b)
		}
	}
	return mesh_create_gpu(ctx, verts[:], indices[:])
}

update_camera_ubo :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	data := Camera_UBO_Data{
		view      = view,
		proj      = proj,
		view_proj = vp,
		cam_pos   = {eye[0], eye[1], eye[2], 1.0},
		time_res  = {sc.time, f32(sc.width), f32(sc.height), f32(sc.frame_index)},
	}
	oregl.buffer_subdata(sc.ctx, sc.camera_ubo, slice.bytes_from_ptr(&data, size_of(Camera_UBO_Data)), 0)
}

CAMERA_UBO_GLSL :: `layout(std140) uniform CameraUBO {
	mat4 u_view;
	mat4 u_proj;
	mat4 u_view_proj;
	vec4 u_cam_pos;
	vec4 u_time_res;
};
`

showcase_init :: proc(ctx: ^oregl.Context, width, height: i32) -> (^Showcase, bool) {
	sc := new(Showcase)
	sc.ctx = ctx
	sc.width = max(width, 64)
	sc.height = max(height, 64)
	sc.scene = .Instanced_PBR_Scope
	sc.params = default_params()
	sc.cam = default_camera_for_scene(sc.scene)
	sc.params.s2_anisotropy = min(f32(8.0), max(f32(1.0), ctx.limits.max_anisotropy))

	if !oregl.shader_register_include(ctx, "camera_ubo.glsl", CAMERA_UBO_GLSL) {
		free(sc)
		return nil, false
	}

	if ctx.limits.color_buffer_float {
		sc.float_fmt = .RGBA32F
	} else if ctx.limits.color_buffer_half_float {
		sc.float_fmt = .RGBA16F
	} else {
		sc.float_fmt = .RGBA8
	}

	if ctx.limits.color_buffer_float && ctx.limits.float_blend {
		sc.blend_flt_fmt = .RGBA32F
	} else if ctx.limits.color_buffer_half_float || ctx.limits.color_buffer_float {
		sc.blend_flt_fmt = .RGBA16F
	} else {
		sc.blend_flt_fmt = .RGBA8
	}

	ok: bool
	sc.cube_mesh, ok = build_cube_mesh(ctx)
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}
	sc.sphere_mesh, ok = build_sphere_mesh(ctx, 28, 18)
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}
	sc.plane_mesh, ok = build_plane_mesh(ctx)
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}

	sc.camera_ubo, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Uniform,
		usage  = .Dynamic_Draw,
		size   = size_of(Camera_UBO_Data),
	})
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}

	cam_ubo_bind := [1]oregl.UBO_Binding{
		{block_name = "CameraUBO", buffer = sc.camera_ubo, offset = 0, size = size_of(Camera_UBO_Data)},
	}
	sc.cam_scope, ok = oregl.command_create(ctx, oregl.Command_Desc{
		ubos = cam_ubo_bind[:],
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			blend = oregl.blend_disabled(),
		},
	})
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}

	sc.transient, ok = oregl.transient_buffer_create(ctx, 512 * 1024, .Array)
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}

	sc.ubo_ring, ok = oregl.transient_buffer_create(ctx, 16 * 1024, .Uniform)
	if !ok {
		showcase_destroy(sc)
		return nil, false
	}

	if !scene0_init(sc) || !scene1_init(sc) || !scene2_init(sc) || !scene3_init(sc) || !scene4_init(sc) {
		showcase_destroy(sc)
		return nil, false
	}
	if !scene5_init(sc) || !scene6_init(sc) || !scene7_init(sc) || !scene8_init(sc) || !scene9_init(sc) || !scene10_init(sc) {
		showcase_destroy(sc)
		return nil, false
	}

	return sc, true
}

showcase_destroy :: proc(sc: ^Showcase) {
	if sc == nil {
		return
	}
	ctx := sc.ctx
	scene10_destroy(sc)
	scene9_destroy(sc)
	scene8_destroy(sc)
	scene7_destroy(sc)
	scene6_destroy(sc)
	scene5_destroy(sc)
	scene4_destroy(sc)
	scene3_destroy(sc)
	scene2_destroy(sc)
	scene1_destroy(sc)
	scene0_destroy(sc)

	oregl.transient_destroy(ctx, &sc.ubo_ring)
	oregl.transient_destroy(ctx, &sc.transient)
	if sc.cam_scope.id != 0 {
		oregl.command_destroy(ctx, sc.cam_scope)
	}
	if sc.camera_ubo.id != 0 {
		oregl.buffer_destroy(ctx, sc.camera_ubo)
	}
	mesh_destroy_gpu(ctx, &sc.plane_mesh)
	mesh_destroy_gpu(ctx, &sc.sphere_mesh)
	mesh_destroy_gpu(ctx, &sc.cube_mesh)
	free(sc)
}

showcase_resize :: proc(sc: ^Showcase, w, h: i32) {
	if sc == nil || w <= 0 || h <= 0 {
		return
	}
	if sc.width == w && sc.height == h {
		return
	}
	sc.width = w
	sc.height = h
	oregl.resize(sc.ctx, w, h)
	scene1_resize(sc, w, h)
}

showcase_set_scene :: proc(sc: ^Showcase, id: i32) {
	if sc == nil || id < 0 || id >= SCENE_COUNT {
		return
	}
	sc.scene = Scene_Id(id)
	sc.cam = default_camera_for_scene(sc.scene)
	sc.stats.readback_a = 0
	sc.stats.readback_b = 0
}

showcase_reset_camera :: proc(sc: ^Showcase) {
	if sc == nil {
		return
	}
	sc.cam = default_camera_for_scene(sc.scene)
}

showcase_orbit :: proc(sc: ^Showcase, dx, dy: f32) {
	if sc == nil {
		return
	}
	sc.cam.yaw -= dx * 0.007
	sc.cam.pitch = clamp(sc.cam.pitch + dy * 0.007, f32(-1.25), f32(1.35))
}

showcase_zoom :: proc(sc: ^Showcase, delta: f32) {
	if sc == nil {
		return
	}
	sc.cam.dist = clamp(sc.cam.dist * (1.0 + delta * 0.0012), f32(2.0), f32(36.0))
}

showcase_set_pointer :: proc(sc: ^Showcase, u, v: f32, down: bool) {
	if sc == nil {
		return
	}
	sc.pointer_uv = {clamp(u, 0, 1), clamp(v, 0, 1)}
	sc.pointer_down = down
}

showcase_trigger_action :: proc(sc: ^Showcase, action_id: i32) {
	if sc == nil {
		return
	}
	switch action_id {
	case 0:
		showcase_reset_camera(sc)
	case 1:
		scene5_reset(sc)
	case 2:
		scene6_reset(sc)
	case 3:
		scene7_reset(sc)
	case 4:
		scene8_reset(sc)
	case 5:
		scene0_toggle_hot_reload(sc)
	}
}

showcase_on_context_restored :: proc(sc: ^Showcase) {
	if sc == nil {
		return
	}
	scene5_reset(sc)
	scene6_reset(sc)
	scene7_reset(sc)
	scene8_reset(sc)
	scene10_on_restored(sc)
}

showcase_step_and_render :: proc(sc: ^Showcase, raw_dt: f32) {
	if sc == nil || sc.ctx.context_lost {
		return
	}
	dt := clamp(raw_dt, f32(0.001), f32(0.05))
	if !sc.params.paused {
		sc.time += dt * sc.params.time_scale
	}
	sc.frame_index += 1

	oregl.begin_frame(sc.ctx, f64(dt))
	oregl.transient_reset(sc.ctx, &sc.transient)
	oregl.transient_reset(sc.ctx, &sc.ubo_ring)
	draws_start := sc.ctx.stats.draw_calls
	changes_start := sc.ctx.stats.state_changes

	view, proj, vp, eye := camera_matrices(sc.cam, sc.width, sc.height)
	update_camera_ubo(sc, view, proj, vp, eye)

	switch sc.scene {
	case .Instanced_PBR_Scope:
		scene0_render(sc, view, proj, vp, eye)
	case .MRT_Deferred:
		scene1_render(sc, view, proj, vp, eye)
	case .Shadow_Samplers:
		scene2_render(sc, view, proj, vp, eye)
	case .Cubemap_Portal_Occ:
		scene3_render(sc, view, proj, vp, eye)
	case .Vertex_Pulling:
		scene4_render(sc, view, proj, vp, eye)
	case .Ping_Pong_RD:
		scene5_render(sc, dt)
	case .Ping_Pong_3D_Vol:
		scene6_render(sc, view, proj, vp, eye, dt)
	case .TF_Particles:
		scene7_render(sc, view, proj, vp, eye, dt)
	case .Scatter_Physarum:
		scene8_render(sc, dt)
	case .Prefix_Compaction:
		scene9_render(sc)
	case .MSAA_PBO_Compressed:
		scene10_render(sc)
	}

	sc.stats.draw_calls = sc.ctx.stats.draw_calls - draws_start
	sc.stats.state_changes = sc.ctx.stats.state_changes - changes_start
	sc.stats.last_gl_err = u32(oregl.get_error(sc.ctx))
}

showcase_run_smoke_verify :: proc(sc: ^Showcase) -> (bool, u32) {
	if sc == nil {
		return false, 1
	}
	saved_scene := sc.scene
	saved_cam := sc.cam
	passed := true
	first_err: u32 = 0

	for i in 0 ..< SCENE_COUNT {
		showcase_set_scene(sc, i32(i))
		for _ in 0 ..< 2 {
			showcase_step_and_render(sc, 1.0 / 60.0)
			if sc.stats.last_gl_err != 0 {
				passed = false
				if first_err == 0 {
					first_err = sc.stats.last_gl_err
				}
			}
		}
	}

	sc.scene = saved_scene
	sc.cam = saved_cam
	sc.stats.self_test_passed = passed
	return passed, first_err
}
