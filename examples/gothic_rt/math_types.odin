package gothic_rt

import "core:math"

MAX_BODIES     :: 64
CLOTH_COLS     :: 5
CLOTH_ROWS     :: 7
CLOTH_NODES    :: CLOTH_COLS * CLOTH_ROWS
NUM_BANNERS    :: 2
STATIC_COUNT   :: 25
MAX_LIGHTS     :: 32
LIGHT_GRID_X   :: 16
LIGHT_GRID_Y   :: 8
LIGHT_GRID_Z   :: 16
LIGHT_GRID_MIN :: [3]f32{-12.0, -1.0, -12.0}
LIGHT_GRID_MAX :: [3]f32{12.0, 9.0, 12.0}
GUARD_BONES    :: 9
MAX_SPARKS     :: 192
MAX_BLAS_TRIS  :: 64
MAX_BLAS_NODES :: 128
MAX_TLAS_INSTS   :: 4
MAX_TLAS_NODES   :: 16
BLUE_NOISE_SZ    :: 64
FIXED_PHYSICS_DT :: f32(1.0 / 60.0)

Body_Kind :: enum i32 {
	Crate = 0,
	Sword = 1,
	Orb_Fire = 2,
	Orb_Ice = 3,
	Slime = 4,
	Keg = 5,
}

Preset_Kind :: enum i32 {
	Courtyard = 0,
	Jenga = 1,
	Basin = 2,
	Stress = 3,
}

View_Mode :: enum i32 {
	Final = 0,
	Albedo = 1,
	Normals = 2,
	Motion = 3,
	RT_Lighting = 4,
	History_Len = 5,
}

GI_Mode :: enum i32 {
	One_Bounce_Feedback = 0,
	One_Bounce_Fast = 1,
	Two_Bounce_Full = 2,
}

Static_Box :: struct {
	c:   [3]f32,
	h:   [3]f32,
	mat: i32,
}

@(rodata)
STATIC_BOXES := [STATIC_COUNT]Static_Box{
	{c = {0, -0.5, 0}, h = {11.0, 0.5, 11.0}, mat = 0},

	{c = {-6.0, 3.5, -7.2}, h = {3.2, 3.5, 0.7}, mat = 1},
	{c = { 6.0, 3.5, -7.2}, h = {3.2, 3.5, 0.7}, mat = 1},
	{c = { 0.0, 5.4, -7.2}, h = {2.9, 1.6, 0.7}, mat = 1},
	{c = { 0.0, 3.5, -9.8}, h = {3.4, 3.5, 0.6}, mat = 1},
	{c = {-3.1, 3.5, -8.5}, h = {0.35, 3.5, 1.4}, mat = 1},
	{c = { 3.1, 3.5, -8.5}, h = {0.35, 3.5, 1.4}, mat = 1},
	{c = { 0.0, 6.8, -8.5}, h = {3.4, 0.35, 1.5}, mat = 2},

	{c = {-8.2, 3.5, -4.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = {-8.2, 3.5, -0.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = {-8.2, 3.5,  3.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = {-8.2, 3.5,  7.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = {-8.2, 6.4,  0.5}, h = {0.75, 0.85, 8.6}, mat = 1},

	{c = { 8.2, 3.5, -4.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = { 8.2, 3.5, -0.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = { 8.2, 3.5,  3.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = { 8.2, 3.5,  7.5}, h = {0.65, 3.5, 0.65}, mat = 2},
	{c = { 8.2, 6.4,  0.5}, h = {0.75, 0.85, 8.6}, mat = 1},
	{c = {10.6, 3.5,  0.5}, h = {0.5, 3.5, 8.5}, mat = 1},
	{c = { 9.4, 6.8,  0.5}, h = {1.4, 0.35, 8.5}, mat = 2},

	{c = { 0.0, 0.42, -1.7}, h = {1.65, 0.42, 0.22}, mat = 3},
	{c = { 0.0, 0.42,  1.1}, h = {1.65, 0.42, 0.22}, mat = 3},
	{c = {-1.45, 0.42, -0.3}, h = {0.22, 0.42, 1.2}, mat = 3},
	{c = { 1.45, 0.42, -0.3}, h = {0.22, 0.42, 1.2}, mat = 3},
	{c = { 0.0, 0.08, -0.3}, h = {1.25, 0.08, 1.2}, mat = 3},
}

@(rodata)
STATIC_GROUP_RANGES := [4][2]int{
	{1, 8},
	{8, 13},
	{13, 20},
	{20, 25},
}

@(rodata)
BRAZIER_POSITIONS := [MAX_TLAS_INSTS][3]f32{
	{-4.4, 0.0, -5.8},
	{ 4.4, 0.0, -5.8},
	{-5.2, 0.0,  3.4},
	{ 5.2, 0.0,  3.4},
}

Body :: struct {
	type_id:         Body_Kind,
	pos:             [3]f32,
	frame_prev_pos:  [3]f32,
	vel:             [3]f32,
	quat:            [4]f32,
	frame_prev_quat: [4]f32,
	ang_vel:         [3]f32,
	half:            [3]f32,
	radius:          f32,
	inv_mass:        f32,
	inv_inertia:     [3]f32,
	restitution:     f32,
	friction:        f32,
	squash_y:        f32,
	squash_vel:      f32,
	prev_scale:      [3]f32,
	curr_scale:      [3]f32,
	sleep_timer:     f32,
	sleeping:        bool,
}

Cloth_Node :: struct {
	pos:        [3]f32,
	prev:       [3]f32,
	frame_prev: [3]f32,
	inv_mass:   f32,
}

Cloth_Link :: struct {
	i:         int,
	j:         int,
	rest:      f32,
	stiffness: f32,
}

Banner :: struct {
	nodes:    [CLOTH_NODES]Cloth_Node,
	links:    [128]Cloth_Link,
	num_links: int,
	aabb_min: [3]f32,
	aabb_max: [3]f32,
}

Guard_Bone :: struct {
	pos:       [3]f32,
	prev_pos:  [3]f32,
	quat:      [4]f32,
	prev_quat: [4]f32,
	half:      [3]f32,
	mat_mode:  i32,
}

Guard_State :: struct {
	phase:    f32,
	bones:    [GUARD_BONES]Guard_Bone,
	aabb_min: [3]f32,
	aabb_max: [3]f32,
	enabled:  bool,
}

Spark :: struct {
	pos:      [3]f32,
	vel:      [3]f32,
	color:    [3]f32,
	life:     f32,
	max_life: f32,
	size:     f32,
}

Light_Entry :: struct {
	pos:       [3]f32,
	radius:    f32,
	color:     [3]f32,
	intensity: f32,
}

Settings :: struct {
	time_of_day:   f32,
	fog_density:   f32,
	wind:          f32,
	target_width:  i32,
	view_mode:     View_Mode,
	gi_mode:       GI_Mode,
	denoise:       f32,
	taa_jitter:    bool,
	restir_enable: bool,
	vfx_enable:    bool,
	guard_enable:  bool,
	dither:        bool,
	slow_mo:       bool,
	spawn_type:    Body_Kind,
}

Camera :: struct {
	target:  [3]f32,
	yaw:     f32,
	pitch:   f32,
	dist:    f32,
	fov_rad: f32,
	pos:     [3]f32,
	fwd:     [3]f32,
	right:   [3]f32,
	up:      [3]f32,
}

Atmosphere :: struct {
	sun_dir:   [3]f32,
	sun_col:   [3]f32,
	sky_top:   [3]f32,
	sky_horiz: [3]f32,
}

Pass_Timings :: struct {
	gbuf_gpu_ms:   f32,
	restir_gpu_ms: f32,
	rt_gpu_ms:     f32,
	taa_gpu_ms:    f32,
	vfx_gpu_ms:    f32,
	disp_gpu_ms:   f32,
	total_gpu_ms:  f32,
	cpu_render_ms: f32,
	physics_ms:    f32,
}

Camera_UBO :: struct #align(16) {
	view_proj:     matrix[4, 4]f32,
	unjittered_vp: matrix[4, 4]f32,
	prev_vp:       matrix[4, 4]f32,
	cam_pos:       [4]f32,
}

RNG :: struct {
	state: u32,
}

rng_next_u32 :: proc(r: ^RNG) -> u32 {
	x := r.state
	if x == 0 {
		x = 0x9E3779B9
	}
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	r.state = x
	return x
}

rng_f32 :: proc(r: ^RNG) -> f32 {
	return f32(rng_next_u32(r) & 0x00FFFFFF) / f32(0x01000000)
}

v3_add :: proc(a, b: [3]f32) -> [3]f32 {
	return {a[0] + b[0], a[1] + b[1], a[2] + b[2]}
}

v3_sub :: proc(a, b: [3]f32) -> [3]f32 {
	return {a[0] - b[0], a[1] - b[1], a[2] - b[2]}
}

v3_scale :: proc(a: [3]f32, s: f32) -> [3]f32 {
	return {a[0] * s, a[1] * s, a[2] * s}
}

v3_dot :: proc(a, b: [3]f32) -> f32 {
	return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

v3_cross :: proc(a, b: [3]f32) -> [3]f32 {
	return {
		a[1] * b[2] - a[2] * b[1],
		a[2] * b[0] - a[0] * b[2],
		a[0] * b[1] - a[1] * b[0],
	}
}

v3_len :: proc(a: [3]f32) -> f32 {
	return math.sqrt(v3_dot(a, a))
}

v3_norm :: proc(a: [3]f32) -> [3]f32 {
	l := v3_len(a)
	if l > 1e-6 {
		return {a[0] / l, a[1] / l, a[2] / l}
	}
	return {0, 1, 0}
}

v3_min :: proc(a, b: [3]f32) -> [3]f32 {
	return {min(a[0], b[0]), min(a[1], b[1]), min(a[2], b[2])}
}

v3_max :: proc(a, b: [3]f32) -> [3]f32 {
	return {max(a[0], b[0]), max(a[1], b[1]), max(a[2], b[2])}
}

q_norm :: proc(q: [4]f32) -> [4]f32 {
	l := math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3])
	if l > 1e-6 {
		return {q[0] / l, q[1] / l, q[2] / l, q[3] / l}
	}
	return {0, 0, 0, 1}
}

q_mul :: proc(a, b: [4]f32) -> [4]f32 {
	return q_norm({
		a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
		a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
		a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
		a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
	})
}

q_rot :: proc(q: [4]f32, v: [3]f32) -> [3]f32 {
	tx := 2.0 * (q[1] * v[2] - q[2] * v[1])
	ty := 2.0 * (q[2] * v[0] - q[0] * v[2])
	tz := 2.0 * (q[0] * v[1] - q[1] * v[0])
	return {
		v[0] + q[3] * tx + (q[1] * tz - q[2] * ty),
		v[1] + q[3] * ty + (q[2] * tx - q[0] * tz),
		v[2] + q[3] * tz + (q[0] * ty - q[1] * tx),
	}
}

q_inv_rot :: proc(q: [4]f32, v: [3]f32) -> [3]f32 {
	return q_rot({-q[0], -q[1], -q[2], q[3]}, v)
}

q_from_axis_angle :: proc(axis: [3]f32, angle: f32) -> [4]f32 {
	s := math.sin(angle * 0.5)
	c := math.cos(angle * 0.5)
	return q_norm({axis[0] * s, axis[1] * s, axis[2] * s, c})
}

halton :: proc(index: int, base: int) -> f32 {
	f: f32 = 1.0
	r: f32 = 0.0
	idx := index
	for idx > 0 {
		f /= f32(base)
		r += f * f32(idx % base)
		idx /= base
	}
	return r
}

build_view_proj_matrix :: proc(pos, fwd, right, up: [3]f32, fov_rad, aspect, near, far: f32) -> matrix[4, 4]f32 {
	f := 1.0 / math.tan(fov_rad * 0.5)
	sx := f / max(aspect, 0.01)
	sy := f
	nf := (far + near) / (far - near)
	nf2 := (2.0 * far * near) / (far - near)

	m: matrix[4, 4]f32
	m[0, 0] = right[0] * sx
	m[1, 0] = up[0] * sy
	m[2, 0] = fwd[0] * nf
	m[3, 0] = fwd[0]

	m[0, 1] = right[1] * sx
	m[1, 1] = up[1] * sy
	m[2, 1] = fwd[1] * nf
	m[3, 1] = fwd[1]

	m[0, 2] = right[2] * sx
	m[1, 2] = up[2] * sy
	m[2, 2] = fwd[2] * nf
	m[3, 2] = fwd[2]

	m[0, 3] = -v3_dot(pos, right) * sx
	m[1, 3] = -v3_dot(pos, up) * sy
	m[2, 3] = -v3_dot(pos, fwd) * nf - nf2
	m[3, 3] = -v3_dot(pos, fwd)
	return m
}

apply_projection_jitter :: proc(vp: matrix[4, 4]f32, jx, jy: f32) -> matrix[4, 4]f32 {
	out := vp
	for c in 0 ..< 4 {
		w_val := out[3, c]
		out[0, c] += w_val * jx
		out[1, c] += w_val * jy
	}
	return out
}

default_settings :: proc() -> Settings {
	return Settings{
		time_of_day   = 0.34,
		fog_density   = 0.35,
		wind          = 0.60,
		target_width  = 320,
		view_mode     = .Final,
		gi_mode       = .One_Bounce_Feedback,
		denoise       = 0.90,
		taa_jitter    = true,
		restir_enable = true,
		vfx_enable    = true,
		guard_enable  = true,
		dither        = false,
		slow_mo       = false,
		spawn_type    = .Crate,
	}
}

default_camera :: proc() -> Camera {
	cam := Camera{
		target  = {0.0, 1.5, -1.0},
		yaw     = 0.18,
		pitch   = 0.24,
		dist    = 9.2,
		fov_rad = 54.0 * math.PI / 180.0,
	}
	update_camera_basis(&cam)
	return cam
}

update_camera_basis :: proc(cam: ^Camera) {
	cp := math.cos(cam.pitch)
	sp := math.sin(cam.pitch)
	cam.pos = {
		cam.target[0] + math.sin(cam.yaw) * cp * cam.dist,
		max(f32(0.45), cam.target[1] + sp * cam.dist),
		cam.target[2] + math.cos(cam.yaw) * cp * cam.dist,
	}
	cam.fwd = v3_norm(v3_sub(cam.target, cam.pos))
	cam.right = v3_norm(v3_cross(cam.fwd, {0, 1, 0}))
	cam.up = v3_cross(cam.right, cam.fwd)
}

get_atmosphere :: proc(time_of_day: f32) -> Atmosphere {
	sun_ang := (time_of_day - 0.05) * math.PI / 0.9
	sun_dir := v3_norm({
		-math.cos(sun_ang) * 0.92,
		max(f32(0.03), math.sin(sun_ang) * 0.92),
		-0.38,
	})
	day_factor := clamp((sun_dir[1] - 0.04) / 0.45, f32(0.0), f32(1.0))
	sunset_factor := max(f32(0.0), 1.0 - abs(sun_dir[1] - 0.22) * 3.5)

	return Atmosphere{
		sun_dir = sun_dir,
		sun_col = {
			1.05 + sunset_factor * 0.35,
			0.76 + day_factor * 0.22 - sunset_factor * 0.25,
			0.48 + day_factor * 0.40 - sunset_factor * 0.32,
		},
		sky_top = {
			0.08 + day_factor * 0.14 + sunset_factor * 0.15,
			0.13 + day_factor * 0.28,
			0.24 + day_factor * 0.46 - sunset_factor * 0.10,
		},
		sky_horiz = {
			0.16 + day_factor * 0.34 + sunset_factor * 0.42,
			0.14 + day_factor * 0.38 + sunset_factor * 0.14,
			0.18 + day_factor * 0.44 - sunset_factor * 0.04,
		},
	}
}
