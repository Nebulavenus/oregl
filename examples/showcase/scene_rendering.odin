package showcase

import "core:math"
import "core:math/linalg"
import "core:slice"
import "../../oregl"

S0_MAX_INSTANCES :: 4096

S0_Instance :: struct {
	model: matrix[4, 4]f32,
	color: [4]f32,
}

Scene0_State :: struct {
	cmd_pbr:       oregl.Command_Handle,
	cmd_normal:    oregl.Command_Handle,
	cmd_wire:      oregl.Command_Handle,
	cmd_floor:     oregl.Command_Handle,
	cmd_beacon:    oregl.Command_Handle,
	hot_alt:       bool,
	instances_cpu: [S0_MAX_INSTANCES]S0_Instance,
}

S0_INST_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_norm;
layout(location = 2) in vec2 a_uv;
layout(location = 3) in mat4 a_inst_model;
layout(location = 7) in vec4 a_inst_color;

#include "camera_ubo.glsl"

out vec3 v_world_pos;
out vec3 v_normal;
out vec3 v_color;
out vec2 v_uv;

void main() {
	vec4 wp = a_inst_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = normalize(mat3(a_inst_model) * a_norm);
	v_color = a_inst_color.rgb;
	v_uv = a_uv;
	gl_Position = u_view_proj * wp;
}
`

S0_INST_FRAG :: `#version 300 es
precision highp float;

#include "camera_ubo.glsl"

uniform float u_alpha;

in vec3 v_world_pos;
in vec3 v_normal;
in vec3 v_color;
in vec2 v_uv;

out vec4 o_color;

void main() {
	vec3 N = normalize(v_normal);
	#ifdef SHADING_NORMAL
		o_color = vec4(N * 0.5 + 0.5, u_alpha);
		return;
	#endif

	#ifdef SHADING_WIRE
		vec2 g = abs(fract(v_uv - 0.5) - 0.5);
		float edge = smoothstep(0.42, 0.49, max(g.x, g.y));
		if (edge < 0.15) discard;
		o_color = vec4(mix(v_color, vec3(0.95, 0.98, 1.0), 0.7), 1.0);
		return;
	#endif

	vec3 V = normalize(u_cam_pos.xyz - v_world_pos);
	vec3 L1 = normalize(vec3(0.6, 0.9, 0.4));
	vec3 L2 = normalize(vec3(-0.7, 0.4, -0.6));
	vec3 H1 = normalize(L1 + V);

	float diff1 = max(dot(N, L1), 0.0);
	float diff2 = max(dot(N, L2), 0.0) * 0.35;
	float spec = pow(max(dot(N, H1), 0.0), 48.0);
	float fresnel = pow(1.0 - max(dot(N, V), 0.0), 3.0);

	vec3 lit = v_color * (0.16 + diff1 * 0.95 + diff2) + vec3(1.0, 0.95, 0.85) * spec * 0.65 + vec3(0.3, 0.65, 1.0) * fresnel * 0.35;
	lit = lit / (lit + vec3(1.0));
	lit = pow(lit, vec3(1.0 / 2.2));
	o_color = vec4(lit, u_alpha);
}
`

S0_INST_HOT_FRAG :: `#version 300 es
precision highp float;

#include "camera_ubo.glsl"

uniform float u_alpha;

in vec3 v_world_pos;
in vec3 v_normal;
in vec3 v_color;
in vec2 v_uv;

out vec4 o_color;

void main() {
	vec3 N = normalize(v_normal);
	vec3 V = normalize(u_cam_pos.xyz - v_world_pos);
	float rim = pow(1.0 - max(dot(N, V), 0.0), 2.0);
	float scan = 0.55 + 0.45 * sin(v_world_pos.y * 14.0 - u_time_res.x * 5.0);
	vec3 holo = mix(vec3(0.08, 0.92, 1.0), vec3(1.0, 0.28, 0.85), rim) * (0.45 + 0.95 * scan);
	o_color = vec4(holo + v_color * 0.25, u_alpha);
}
`

S0_FLOOR_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_norm;
layout(location = 2) in vec2 a_uv;

#include "camera_ubo.glsl"

uniform mat4 u_model;

out vec3 v_world_pos;
out vec3 v_normal;

void main() {
	vec4 wp = u_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = mat3(u_model) * a_norm;
	gl_Position = u_view_proj * wp;
}
`

S0_FLOOR_FRAG :: `#version 300 es
precision highp float;

uniform vec3 u_tint;

in vec3 v_world_pos;
in vec3 v_normal;
out vec4 o_color;

void main() {
	vec2 p = v_world_pos.xz * 0.65;
	vec2 grid = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	float line = 1.0 - min(min(grid.x, grid.y), 1.0);
	float radial = exp(-length(v_world_pos.xz) * 0.085);
	vec3 col = mix(vec3(0.05, 0.07, 0.11), u_tint, line * 0.45 * radial);
	o_color = vec4(col, 1.0);
}
`

scene0_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	ok: bool
	sc.s0.cmd_pbr, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = S0_INST_VERT,
		frag    = S0_INST_FRAG,
		defines = {{name = "SHADING_PBR", value = "1"}},
	})
	if !ok {
		return false
	}
	sc.s0.cmd_normal, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = S0_INST_VERT,
		frag    = S0_INST_FRAG,
		defines = {{name = "SHADING_NORMAL", value = "1"}},
	})
	if !ok {
		return false
	}
	sc.s0.cmd_wire, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert    = S0_INST_VERT,
		frag    = S0_INST_FRAG,
		defines = {{name = "SHADING_WIRE", value = "1"}},
		state = oregl.State_Overrides{
			polygon_offset = oregl.polygon_offset_state(true, -1.0, -1.0),
			cull           = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}
	sc.s0.cmd_floor, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S0_FLOOR_VERT,
		frag  = S0_FLOOR_FRAG,
		vao   = sc.plane_mesh.vao,
		count = sc.plane_mesh.index_count,
		state = oregl.State_Overrides{
			cull = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}
	sc.s0.cmd_beacon, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S0_FLOOR_VERT,
		frag  = S0_FLOOR_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
	})
	return ok
}

scene0_toggle_hot_reload :: proc(sc: ^Showcase) {
	if sc == nil || sc.s0.cmd_pbr.id == 0 {
		return
	}
	sc.s0.hot_alt = !sc.s0.hot_alt
	frag := sc.s0.hot_alt ? S0_INST_HOT_FRAG : S0_INST_FRAG
	_ = oregl.command_reload_shader(sc.ctx, sc.s0.cmd_pbr, frag = frag)
}

scene0_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if sc.s0.cmd_beacon.id != 0 { oregl.command_destroy(ctx, sc.s0.cmd_beacon) }
	if sc.s0.cmd_floor.id != 0 { oregl.command_destroy(ctx, sc.s0.cmd_floor) }
	if sc.s0.cmd_wire.id != 0 { oregl.command_destroy(ctx, sc.s0.cmd_wire) }
	if sc.s0.cmd_normal.id != 0 { oregl.command_destroy(ctx, sc.s0.cmd_normal) }
	if sc.s0.cmd_pbr.id != 0 { oregl.command_destroy(ctx, sc.s0.cmd_pbr) }
	sc.s0 = {}
}

g_s0_sort_eye: [3]f32

s0_cmp_back_to_front :: proc(a, b: S0_Instance) -> slice.Ordering {
	pa := [3]f32{a.model[3, 0], a.model[3, 1], a.model[3, 2]}
	pb := [3]f32{b.model[3, 0], b.model[3, 1], b.model[3, 2]}
	da := linalg.length2(pa - g_s0_sort_eye)
	db := linalg.length2(pb - g_s0_sort_eye)
	if da > db {
		return .Less
	}
	if da < db {
		return .Greater
	}
	return .Equal
}

scene0_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	ctx := sc.ctx
	oregl.clear(ctx, oregl.Clear_Options{
		color = [4]f32{0.035, 0.045, 0.075, 1.0},
		depth = 1.0,
	})

	count := int(clamp(sc.params.s0_instances, i32(64), i32(S0_MAX_INSTANCES)))
	side := int(math.ceil(math.sqrt(f64(count))))
	half := f32(side - 1) * 0.5
	spacing := f32(11.5) / f32(max(side, 1))
	t := sc.time * sc.params.s0_speed

	for i in 0 ..< count {
		gx := i % side
		gz := i / side
		fx := (f32(gx) - half) * spacing
		fz := (f32(gz) - half) * spacing
		dist := math.sqrt(fx * fx + fz * fz)
		fy := 0.8 + math.sin(dist * 1.15 - t * 2.2) * sc.params.s0_wave + math.cos(fx * 0.6 + t) * 0.25 * sc.params.s0_wave
		scale := clamp(spacing * 0.62, f32(0.12), f32(0.55))

		hue := math.mod(dist * 0.14 - t * 0.12 + 10.0, 1.0)
		r := 0.55 + 0.45 * math.cos(math.TAU * (hue + 0.0))
		g := 0.55 + 0.45 * math.cos(math.TAU * (hue + 0.33))
		b := 0.55 + 0.45 * math.cos(math.TAU * (hue + 0.67))

		spin := sc.time * sc.params.s0_speed * 0.9 + f32(i) * 0.17
		sc.s0.instances_cpu[i] = S0_Instance{
			model = mat4_trs({fx, fy, fz}, 0, spin, 0, {scale, scale, scale}),
			color = {r, g, b, 1.0},
		}
	}

	if sc.params.s0_transparent && sc.params.s0_sort_alpha {
		g_s0_sort_eye = eye
		slice.sort_by_cmp(sc.s0.instances_cpu[:count], s0_cmp_back_to_front)
	}

	inst_buf, inst_off, tok := oregl.transient_alloc_slice(ctx, &sc.transient, sc.s0.instances_cpu[:count], 16)
	if !tok {
		return
	}

	if !oregl.scope_begin(ctx, sc.cam_scope) {
		return
	}
	defer oregl.scope_end(ctx)

	floor_model := mat4_trs({0, -0.65, 0}, 0, 0, 0, {14, 1, 14})
	if oregl.scope_begin(ctx, sc.s0.cmd_floor) {
		oregl.draw_scoped_u(
			ctx,
			{name = "u_model", value = floor_model},
			{name = "u_tint", value = [3]f32{0.25, 0.65, 0.95}},
		)
		oregl.scope_end(ctx)
	}

	beacon_pos := [4][3]f32{{-7, 0.6, -7}, {7, 0.6, -7}, {7, 0.6, 7}, {-7, 0.6, 7}}
	beacon_models: [4]matrix[4, 4]f32
	beacon_u: [4][2]oregl.Uniform_Binding
	beacon_batch: [4]oregl.Draw_Args
	for i in 0 ..< 4 {
		beacon_models[i] = mat4_trs(beacon_pos[i], 0, sc.time * 0.5 + f32(i), 0, {0.35, 2.4, 0.35})
		beacon_u[i] = {
			{name = "u_model", value = beacon_models[i]},
			{name = "u_tint", value = [3]f32{0.95, 0.55, 0.15}},
		}
		beacon_batch[i] = oregl.Draw_Args{uniforms = beacon_u[i][:]}
	}
	oregl.draw_batch(ctx, sc.s0.cmd_beacon, beacon_batch[:])

	cull := oregl.cull_state(true, .Back)
	if sc.params.s0_cull_mode == 1 {
		cull = oregl.cull_state(true, .Front)
	} else if sc.params.s0_cull_mode == 2 {
		cull = oregl.cull_state(false)
	}

	blend := sc.params.s0_transparent ? oregl.blend_alpha() : oregl.blend_disabled()
	depth := oregl.depth_state(true, !sc.params.s0_transparent, .Less)
	alpha: f32 = sc.params.s0_transparent ? 0.52 : 1.0

	inst_attrs := [5]oregl.Attribute_Desc{
		{location = 0, buffer = sc.cube_mesh.vbo, size = 3, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, pos)},
		{location = 1, buffer = sc.cube_mesh.vbo, size = 3, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, normal)},
		{location = 2, buffer = sc.cube_mesh.vbo, size = 2, stride = size_of(Mesh_Vertex), offset = offset_of(Mesh_Vertex, uv)},
		{location = 3, buffer = inst_buf, size = 4, matrix_cols = 4, stride = size_of(S0_Instance), offset = inst_off + offset_of(S0_Instance, model), divisor = 1},
		{location = 7, buffer = inst_buf, size = 4, stride = size_of(S0_Instance), offset = inst_off + offset_of(S0_Instance, color), divisor = 1},
	}
	inst_u := [1]oregl.Uniform_Binding{
		{name = "u_alpha", value = alpha},
	}
	inst_args := oregl.Draw_Args{
		attributes = inst_attrs[:],
		elements   = sc.cube_mesh.ebo,
		count      = sc.cube_mesh.index_count,
		instances  = i32(count),
		uniforms   = inst_u[:],
		state = oregl.State_Overrides{
			depth = depth,
			blend = blend,
			cull  = cull,
		},
	}
	cmd := sc.params.s0_shading == 1 ? sc.s0.cmd_normal : sc.s0.cmd_pbr
	oregl.draw(ctx, cmd, inst_args)

	if sc.params.s0_shading == 2 {
		wire_args := inst_args
		wire_args.state.depth = oregl.depth_state(true, false, .Lequal)
		wire_args.state.blend = oregl.blend_disabled()
		oregl.draw(ctx, sc.s0.cmd_wire, wire_args)
	}
}

Scene1_State :: struct {
	gbuf_fb:      oregl.Framebuffer_Handle,
	cmd_gbuf:     oregl.Command_Handle,
	cmd_gbuf_sph: oregl.Command_Handle,
	pass_light:   oregl.Compute_Pass,
	gbuf_w:       i32,
	gbuf_h:       i32,
}

S1_Light_UBO :: struct {
	cam_time:    [4]f32,
	params_f:    [4]f32,
	view_lights: [4]i32,
}

S1_GBUF_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_norm;
layout(location = 2) in vec2 a_uv;

#include "camera_ubo.glsl"

uniform mat4 u_model;

out vec3 v_world_pos;
out vec3 v_normal;
out vec2 v_uv;

void main() {
	vec4 wp = u_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = normalize(mat3(u_model) * a_norm);
	v_uv = a_uv;
	gl_Position = u_view_proj * wp;
}
`

S1_GBUF_FRAG :: `#version 300 es
precision highp float;

uniform vec4 u_albedo_metal;
uniform vec4 u_emissive_rough;
uniform float u_checker;

in vec3 v_world_pos;
in vec3 v_normal;
in vec2 v_uv;

layout(location = 0) out vec4 o_albedo_metal;
layout(location = 1) out vec4 o_normal_rough;
layout(location = 2) out vec4 o_pos_emissive;

void main() {
	vec3 col = u_albedo_metal.rgb;
	if (u_checker > 0.5) {
		vec2 c = floor(v_world_pos.xz * 1.1);
		float chk = mod(c.x + c.y, 2.0);
		col = mix(col * 0.45, col, chk);
	}
	o_albedo_metal = vec4(col, u_albedo_metal.a);
	o_normal_rough = vec4(normalize(v_normal), u_emissive_rough.a);
	o_pos_emissive = vec4(v_world_pos, u_emissive_rough.r);
}
`

S1_LIGHT_FRAG :: `#version 300 es
precision highp float;

in vec2 v_uv;

layout(std140) uniform S1LightUBO {
	vec4 u_cam_time;
	vec4 u_params_f;
	ivec4 u_view_lights;
};

uniform sampler2D u_rt0;
uniform sampler2D u_rt1;
uniform sampler2D u_rt2;
uniform sampler2D u_depth;

out vec4 o_color;

vec3 aces(vec3 x) {
	return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

vec3 shade_deferred(vec2 uv) {
	float d = texture(u_depth, uv).r;
	if (d >= 0.9999) {
		return mix(vec3(0.02, 0.03, 0.06), vec3(0.07, 0.10, 0.17), uv.y);
	}
	vec4 rt0 = texture(u_rt0, uv);
	vec4 rt1 = texture(u_rt1, uv);
	vec4 rt2 = texture(u_rt2, uv);

	vec3 albedo = rt0.rgb;
	float metal = rt0.a;
	vec3 N = normalize(rt1.rgb);
	float rough = clamp(rt1.a, 0.08, 0.95);
	vec3 wp = rt2.rgb;
	float emissive = rt2.a;

	vec3 u_cam_pos = u_cam_time.xyz;
	float u_time = u_cam_time.w;
	float u_exposure = u_params_f.x;
	float u_specular = u_params_f.y;
	float u_emissive_gain = u_params_f.z;
	int u_light_count = u_view_lights.y;

	vec3 V = normalize(u_cam_pos - wp);
	vec3 F0 = mix(vec3(0.04), albedo, metal);
	vec3 total = albedo * 0.08;

	vec3 lcols[8];
	lcols[0] = vec3(1.0, 0.42, 0.15);
	lcols[1] = vec3(0.18, 0.72, 1.0);
	lcols[2] = vec3(0.95, 0.22, 0.75);
	lcols[3] = vec3(0.28, 1.0, 0.55);
	lcols[4] = vec3(1.0, 0.85, 0.25);
	lcols[5] = vec3(0.55, 0.35, 1.0);
	lcols[6] = vec3(1.0, 0.3, 0.3);
	lcols[7] = vec3(0.3, 0.95, 0.95);

	for (int i = 0; i < 8; i++) {
		if (i >= u_light_count) break;
		float a = u_time * (0.55 + float(i) * 0.11) + float(i) * 0.785398;
		float r = 3.2 + 1.4 * sin(u_time * 0.7 + float(i));
		vec3 lp = vec3(cos(a) * r, 1.8 + 0.9 * sin(u_time * 1.3 + float(i) * 1.7), sin(a) * r);
		vec3 L = lp - wp;
		float dist = length(L);
		L /= max(dist, 0.001);
		float atten = 10.0 / (1.0 + dist * dist * 0.45);
		vec3 H = normalize(L + V);
		float ndl = max(dot(N, L), 0.0);
		float ndh = max(dot(N, H), 0.0);
		float shininess = mix(96.0, 8.0, rough);
		vec3 spec = F0 * pow(ndh, shininess) * u_specular * (1.2 - rough * 0.6);
		vec3 diff = albedo * (1.0 - metal * 0.75) * ndl;
		total += (diff + spec) * lcols[i] * atten;
	}

	total += albedo * emissive * u_emissive_gain * 1.8;
	vec3 mapped = aces(total * u_exposure);
	return pow(mapped, vec3(1.0 / 2.2));
}

void main() {
	int u_view_mode = u_view_lights.x;
	if (u_view_mode == 0) {
		o_color = vec4(shade_deferred(v_uv), 1.0);
		return;
	}
	if (u_view_mode == 1) {
		vec2 q = fract(v_uv * 2.0);
		bool right = v_uv.x >= 0.5;
		bool top = v_uv.y >= 0.5;
		vec3 c;
		if (!right && top) {
			c = texture(u_rt0, q).rgb;
		} else if (right && top) {
			c = texture(u_rt1, q).rgb * 0.5 + 0.5;
		} else if (!right && !top) {
			c = shade_deferred(q);
		} else {
			float d = texture(u_depth, q).r;
			float lin = clamp((2.0 * 0.1) / (40.0 + 0.1 - (d * 2.0 - 1.0) * (40.0 - 0.1)) * 2.5, 0.0, 1.0);
			c = vec3(1.0 - lin);
		}
		if (abs(v_uv.x - 0.5) < 0.0025 || abs(v_uv.y - 0.5) < 0.0025) {
			c = vec3(0.95, 0.7, 0.2);
		}
		o_color = vec4(c, 1.0);
		return;
	}
	if (u_view_mode == 2) {
		o_color = vec4(texture(u_rt0, v_uv).rgb, 1.0);
	} else if (u_view_mode == 3) {
		o_color = vec4(texture(u_rt1, v_uv).rgb * 0.5 + 0.5, 1.0);
	} else if (u_view_mode == 4) {
		float e = texture(u_rt2, v_uv).a;
		o_color = vec4(texture(u_rt0, v_uv).rgb * e * 1.5, 1.0);
	} else {
		float d = texture(u_depth, v_uv).r;
		float lin = clamp((2.0 * 0.1) / (40.0 + 0.1 - (d * 2.0 - 1.0) * (40.0 - 0.1)) * 2.5, 0.0, 1.0);
		o_color = vec4(vec3(1.0 - lin), 1.0);
	}
}
`

scene1_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	sc.s1.gbuf_w = max(sc.width, 64)
	sc.s1.gbuf_h = max(sc.height, 64)

	rt_fmt := (ctx.limits.color_buffer_half_float || ctx.limits.color_buffer_float) ? oregl.Texture_Format.RGBA16F : oregl.Texture_Format.RGBA8
	fmts := [3]oregl.Texture_Format{.RGBA8, rt_fmt, rt_fmt}
	ok: bool
	sc.s1.gbuf_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = sc.s1.gbuf_w,
		height        = sc.s1.gbuf_h,
		color_formats = fmts[:],
		color_filter  = .Nearest,
		color_wrap    = .Clamp_To_Edge,
		depth         = true,
		depth_texture = true,
		depth_format  = .Depth24,
	})
	if !ok {
		return false
	}

	sc.s1.cmd_gbuf, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S1_GBUF_VERT,
		frag  = S1_GBUF_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			blend = oregl.blend_disabled(),
			cull  = oregl.cull_state(true, .Back),
		},
	})
	if !ok {
		return false
	}

	sc.s1.cmd_gbuf_sph, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S1_GBUF_VERT,
		frag  = S1_GBUF_FRAG,
		vao   = sc.sphere_mesh.vao,
		count = sc.sphere_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			blend = oregl.blend_disabled(),
			cull  = oregl.cull_state(true, .Back),
		},
	})
	if !ok {
		return false
	}

	sc.s1.pass_light, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = S1_LIGHT_FRAG,
		label = "s1_light",
	})
	return ok
}

scene1_resize :: proc(sc: ^Showcase, w, h: i32) {
	if sc.s1.gbuf_fb.id == 0 || w <= 0 || h <= 0 {
		return
	}
	sc.s1.gbuf_w = w
	sc.s1.gbuf_h = h
	oregl.framebuffer_resize(sc.ctx, sc.s1.gbuf_fb, w, h)
}

scene1_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s1.pass_light)
	if sc.s1.cmd_gbuf_sph.id != 0 { oregl.command_destroy(ctx, sc.s1.cmd_gbuf_sph) }
	if sc.s1.cmd_gbuf.id != 0 { oregl.command_destroy(ctx, sc.s1.cmd_gbuf) }
	if sc.s1.gbuf_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s1.gbuf_fb) }
	sc.s1 = {}
}

scene1_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	ctx := sc.ctx
	if oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer = sc.s1.gbuf_fb,
		clear_color = [4]f32{0, 0, 0, 0},
		clear_depth = 1.0,
		debug_label = "mrt_gbuffer",
	}) {
		if oregl.scope_begin(ctx, sc.cam_scope) {
			floor_m := mat4_trs({0, -0.25, 0}, 0, 0, 0, {16, 0.5, 16})
			oregl.draw_u(
				ctx,
				sc.s1.cmd_gbuf,
				{name = "u_model", value = floor_m},
				{name = "u_albedo_metal", value = [4]f32{0.58, 0.62, 0.72, 0.25}},
				{name = "u_emissive_rough", value = [4]f32{0.0, 0, 0, 0.42}},
				{name = "u_checker", value = f32(1.0)},
			)

			models: [8]matrix[4, 4]f32
			u_arr: [8][4]oregl.Uniform_Binding
			batch: [8]oregl.Draw_Args
			for i in 0 ..< 8 {
				ang := f32(i) * (math.TAU / 8.0) + sc.time * 0.15
				rad: f32 = 3.6
				models[i] = mat4_trs({math.cos(ang) * rad, 1.35, math.sin(ang) * rad}, 0, -ang, 0, {0.75, 2.7, 0.75})
				em: f32 = (i % 2 == 0) ? 0.55 : 0.0
				col := (i % 2 == 0) ? [4]f32{0.25, 0.85, 0.95, 0.65} : [4]f32{0.82, 0.74, 0.62, 0.35}
				u_arr[i] = {
					{name = "u_model", value = models[i]},
					{name = "u_albedo_metal", value = col},
					{name = "u_emissive_rough", value = [4]f32{em, 0, 0, 0.25}},
					{name = "u_checker", value = f32(0.0)},
				}
				batch[i] = oregl.Draw_Args{uniforms = u_arr[i][:]}
			}
			oregl.draw_batch(ctx, sc.s1.cmd_gbuf, batch[:])

			center_m := mat4_trs({0, 1.35 + math.sin(sc.time * 1.4) * 0.25, 0}, sc.time * 0.3, sc.time * 0.6, 0, {1.2, 1.2, 1.2})
			oregl.draw_u(
				ctx,
				sc.s1.cmd_gbuf_sph,
				{name = "u_model", value = center_m},
				{name = "u_albedo_metal", value = [4]f32{0.95, 0.75, 0.32, 0.92}},
				{name = "u_emissive_rough", value = [4]f32{0.05, 0, 0, 0.14}},
				{name = "u_checker", value = f32(0.0)},
			)

			oregl.scope_end(ctx)
		}
		oregl.pass_end(ctx)
	}

	light_ubo_data := S1_Light_UBO{
		cam_time    = {eye[0], eye[1], eye[2], sc.time},
		params_f    = {sc.params.s1_exposure, sc.params.s1_specular, sc.params.s1_emissive, 0},
		view_lights = {sc.params.s1_view_mode, sc.params.s1_light_count, 0, 0},
	}
	light_ubo, luok := oregl.transient_alloc_ubo(ctx, &sc.ubo_ring, "S1LightUBO", &light_ubo_data)
	if !luok {
		return
	}
	light_ubos := [1]oregl.UBO_Binding{light_ubo}
	light_u := [4]oregl.Uniform_Binding{
		{name = "u_rt0", value = oregl.framebuffer_color_texture(ctx, sc.s1.gbuf_fb, 0)},
		{name = "u_rt1", value = oregl.framebuffer_color_texture(ctx, sc.s1.gbuf_fb, 1)},
		{name = "u_rt2", value = oregl.framebuffer_color_texture(ctx, sc.s1.gbuf_fb, 2)},
		{name = "u_depth", value = oregl.framebuffer_depth_texture(ctx, sc.s1.gbuf_fb)},
	}
	oregl.compute_pass_present(ctx, sc.s1.pass_light, light_u[:], light_ubos[:])
	oregl.framebuffer_invalidate(ctx, sc.s1.gbuf_fb, false, true, false)
}

Scene2_State :: struct {
	shadow_fb:          oregl.Framebuffer_Handle,
	shadow_cmp_sampler: oregl.Sampler_Handle,
	shadow_raw_sampler: oregl.Sampler_Handle,
	tex_array:          oregl.Texture_Handle,
	array_sampler:      oregl.Sampler_Handle,
	last_aniso:         f32,
	last_min_lod:       f32,
	cmd_depth:          oregl.Command_Handle,
	cmd_lit:            oregl.Command_Handle,
	cmd_pip:            oregl.Command_Handle,
}

S2_DEPTH_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
uniform mat4 u_light_vp;
uniform mat4 u_model;
void main() {
	gl_Position = u_light_vp * u_model * vec4(a_pos, 1.0);
}
`

S2_DEPTH_FRAG :: `#version 300 es
precision highp float;
void main() {}
`

S2_LIT_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_norm;
layout(location = 2) in vec2 a_uv;

#include "camera_ubo.glsl"

uniform mat4 u_model;
uniform mat4 u_light_vp;
uniform float u_uv_scale;

out vec3 v_world_pos;
out vec3 v_normal;
out vec2 v_uv;
out vec4 v_light_clip;

void main() {
	vec4 wp = u_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = normalize(mat3(u_model) * a_norm);
	v_uv = a_uv * u_uv_scale;
	v_light_clip = u_light_vp * wp;
	gl_Position = u_view_proj * wp;
}
`

S2_LIT_FRAG :: `#version 300 es
precision highp float;
precision highp sampler2DShadow;
precision highp sampler2DArray;

uniform sampler2DShadow u_shadow_cmp;
uniform sampler2D u_shadow_raw;
uniform sampler2DArray u_albedo_array;
uniform vec3 u_sun_dir;
uniform int u_pcf_mode;
uniform float u_bias;
uniform float u_layer;

in vec3 v_world_pos;
in vec3 v_normal;
in vec2 v_uv;
in vec4 v_light_clip;

out vec4 o_color;

float sample_shadow(vec4 lc, vec3 N) {
	vec3 proj = lc.xyz / lc.w * 0.5 + 0.5;
	if (proj.x < 0.0 || proj.x > 1.0 || proj.y < 0.0 || proj.y > 1.0 || proj.z > 1.0) {
		return 1.0;
	}
	float bias = max(u_bias * (1.0 - dot(N, u_sun_dir)), u_bias * 0.35);
	float z = proj.z - bias;
	if (u_pcf_mode == 0) {
		float d = texture(u_shadow_raw, proj.xy).r;
		return (z <= d) ? 1.0 : 0.0;
	}
	if (u_pcf_mode == 1) {
		return texture(u_shadow_cmp, vec3(proj.xy, z));
	}
	vec2 texel = vec2(1.0 / 1024.0);
	float acc = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			acc += texture(u_shadow_cmp, vec3(proj.xy + vec2(x, y) * texel * 1.4, z));
		}
	}
	return acc / 9.0;
}

void main() {
	vec3 N = normalize(v_normal);
	vec3 albedo = texture(u_albedo_array, vec3(v_uv, u_layer)).rgb;
	float ndl = max(dot(N, u_sun_dir), 0.0);
	float sh = sample_shadow(v_light_clip, N);
	vec3 sky = mix(vec3(0.14, 0.17, 0.24), vec3(0.26, 0.36, 0.52), N.y * 0.5 + 0.5);
	vec3 col = albedo * (sky * 0.55 + vec3(1.15, 1.05, 0.88) * ndl * sh);
	col = col / (col + vec3(1.0));
	col = pow(col, vec3(1.0 / 2.2));
	o_color = vec4(col, 1.0);
}
`

S2_PIP_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_shadow_raw;
out vec4 o_color;
void main() {
	float d = texture(u_shadow_raw, v_uv).r;
	float border = step(0.97, max(abs(v_uv.x - 0.5) * 2.0, abs(v_uv.y - 0.5) * 2.0));
	vec3 col = mix(vec3(d * d, d, pow(d, 0.6)), vec3(0.95, 0.72, 0.2), border);
	o_color = vec4(col, 1.0);
}
`

build_procedural_tex_array :: proc(ctx: ^oregl.Context) -> (oregl.Texture_Handle, bool) {
	W :: 128
	H :: 128
	LAYERS :: 4
	pixels := make([]u8, W * H * LAYERS * 4)
	defer delete(pixels)

	for l in 0 ..< LAYERS {
		for y in 0 ..< H {
			for x in 0 ..< W {
				idx := ((l * H + y) * W + x) * 4
				u := f32(x) / f32(W)
				v := f32(y) / f32(H)
				r, g, b: f32
				switch l {
				case 0:
					chk := ((x / 16) + (y / 16)) & 1
					vein := 0.08 * math.sin(u * 25.0 + math.sin(v * 18.0) * 1.5)
					base := chk == 0 ? f32(0.84) : f32(0.24)
					r = clamp(base + vein, 0, 1)
					g = clamp(base + vein * 0.9, 0, 1)
					b = clamp(base + 0.04 + vein, 0, 1)
				case 1:
					row := y / 16
					bx := (x + (row & 1) * 16) % 32
					by := y % 16
					mortar := bx < 2 || by < 2
					if mortar {
						r, g, b = 0.76, 0.74, 0.70
					} else {
						n := 0.06 * math.sin(f32(x * 7 + y * 13) * 0.2)
						r, g, b = 0.74 + n, 0.36 + n * 0.5, 0.24 + n * 0.4
					}
				case 2:
					streak := 0.5 + 0.5 * math.sin(v * 180.0 + math.sin(u * 12.0) * 2.0)
					plate := (x % 64 < 2 || y % 64 < 2) ? f32(0.35) : f32(1.0)
					base := (0.48 + 0.22 * streak) * plate
					r, g, b = base * 0.92, base * 0.97, base * 1.05
				case 3:
					gx := math.abs(math.mod(u * 8.0, 1.0) - 0.5)
					gy := math.abs(math.mod(v * 8.0, 1.0) - 0.5)
					d := max(gx, gy)
					glow := d > 0.42 ? f32(1.0) : f32(0.0)
					r = 0.12 + glow * 0.12
					g = 0.18 + glow * 0.72
					b = 0.28 + glow * 0.70
				}
				pixels[idx + 0] = u8(clamp(r, 0, 1) * 255.0)
				pixels[idx + 1] = u8(clamp(g, 0, 1) * 255.0)
				pixels[idx + 2] = u8(clamp(b, 0, 1) * 255.0)
				pixels[idx + 3] = 255
			}
		}
	}

	return oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_2D_Array,
		format     = .RGBA8,
		width      = W,
		height     = H,
		depth      = LAYERS,
		min_filter = .Linear_Mipmap_Linear,
		mag_filter = .Linear,
		wrap_s     = .Repeat,
		wrap_t     = .Repeat,
		mipmap     = true,
		persistent = true,
		data       = pixels,
	})
}

scene2_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	ok: bool
	sc.s2.shadow_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 1024,
		height        = 1024,
		no_color      = true,
		depth         = true,
		depth_texture = true,
		depth_format  = .Depth24,
	})
	if !ok {
		return false
	}

	sc.s2.shadow_cmp_sampler, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter   = .Linear,
		mag_filter   = .Linear,
		wrap_s       = .Clamp_To_Edge,
		wrap_t       = .Clamp_To_Edge,
		compare_mode = true,
		compare_func = .Lequal,
	})
	if !ok {
		return false
	}

	sc.s2.shadow_raw_sampler, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter   = .Nearest,
		mag_filter   = .Nearest,
		wrap_s       = .Clamp_To_Edge,
		wrap_t       = .Clamp_To_Edge,
		compare_mode = false,
	})
	if !ok {
		return false
	}

	sc.s2.tex_array, ok = build_procedural_tex_array(ctx)
	if !ok {
		return false
	}

	sc.s2.last_aniso = sc.params.s2_anisotropy
	sc.s2.last_min_lod = sc.params.s2_min_lod
	sc.s2.array_sampler, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Linear_Mipmap_Linear,
		mag_filter = .Linear,
		wrap_s     = .Repeat,
		wrap_t     = .Repeat,
		anisotropy = sc.s2.last_aniso,
		min_lod    = sc.s2.last_min_lod,
		max_lod    = f32(8.0),
	})
	if !ok {
		return false
	}

	sc.s2.cmd_depth, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S2_DEPTH_VERT,
		frag  = S2_DEPTH_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
		state = oregl.State_Overrides{
			framebuffer    = sc.s2.shadow_fb,
			viewport       = oregl.viewport_state(0, 0, 1024, 1024),
			depth          = oregl.depth_state(true, true, .Less),
			cull           = oregl.cull_state(true, .Front),
			polygon_offset = oregl.polygon_offset_state(true, 1.5, 2.0),
			color_mask     = [4]bool{false, false, false, false},
		},
	})
	if !ok {
		return false
	}

	sc.s2.cmd_lit, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S2_LIT_VERT,
		frag  = S2_LIT_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			cull  = oregl.cull_state(true, .Back),
		},
	})
	if !ok {
		return false
	}

	sc.s2.cmd_pip, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = S2_PIP_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			cull  = oregl.cull_state(false),
		},
	})
	return ok
}

scene2_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if sc.s2.cmd_pip.id != 0 { oregl.command_destroy(ctx, sc.s2.cmd_pip) }
	if sc.s2.cmd_lit.id != 0 { oregl.command_destroy(ctx, sc.s2.cmd_lit) }
	if sc.s2.cmd_depth.id != 0 { oregl.command_destroy(ctx, sc.s2.cmd_depth) }
	if sc.s2.array_sampler.id != 0 { oregl.sampler_destroy(ctx, sc.s2.array_sampler) }
	if sc.s2.tex_array.id != 0 { oregl.texture_destroy(ctx, sc.s2.tex_array) }
	if sc.s2.shadow_raw_sampler.id != 0 { oregl.sampler_destroy(ctx, sc.s2.shadow_raw_sampler) }
	if sc.s2.shadow_cmp_sampler.id != 0 { oregl.sampler_destroy(ctx, sc.s2.shadow_cmp_sampler) }
	if sc.s2.shadow_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s2.shadow_fb) }
	sc.s2 = {}
}

scene2_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	ctx := sc.ctx

	if math.abs(sc.params.s2_anisotropy - sc.s2.last_aniso) > 0.05 || math.abs(sc.params.s2_min_lod - sc.s2.last_min_lod) > 0.05 {
		sc.s2.last_aniso = clamp(sc.params.s2_anisotropy, f32(1.0), max(f32(1.0), ctx.limits.max_anisotropy))
		sc.s2.last_min_lod = clamp(sc.params.s2_min_lod, f32(0.0), f32(6.0))
		oregl.sampler_update(ctx, sc.s2.array_sampler, oregl.Sampler_Desc{
			min_filter = .Linear_Mipmap_Linear,
			mag_filter = .Linear,
			wrap_s     = .Repeat,
			wrap_t     = .Repeat,
			anisotropy = sc.s2.last_aniso,
			min_lod    = sc.s2.last_min_lod,
			max_lod    = f32(8.0),
		})
	}

	sa := sc.params.s2_sun_angle
	se := clamp(sc.params.s2_sun_elev, f32(0.25), f32(1.4))
	sun_dir := linalg.normalize([3]f32{math.cos(sa) * math.cos(se), math.sin(se), math.sin(sa) * math.cos(se)})
	light_view := linalg.matrix4_look_at_f32(sun_dir * 16.0, {0, 0.5, 0}, {0, 1, 0})
	light_proj := linalg.matrix_ortho3d_f32(-9.0, 9.0, -9.0, 9.0, 1.0, 34.0)
	light_vp := light_proj * light_view

	models: [10]matrix[4, 4]f32
	uv_scales: [10]f32
	layers: [10]f32
	models[0] = mat4_trs({0, -0.25, 0}, 0, 0, 0, {16, 0.5, 16})
	uv_scales[0] = 6.0
	layers[0] = f32(sc.params.s2_tex_layer)

	for i in 0 ..< 6 {
		ang := f32(i) * (math.TAU / 6.0)
		models[1 + i] = mat4_trs({math.cos(ang) * 3.8, 1.6, math.sin(ang) * 3.8}, 0, -ang, 0, {0.85, 3.2, 0.85})
		uv_scales[1 + i] = 1.5
		layers[1 + i] = f32((int(sc.params.s2_tex_layer) + 1) % 4)
	}
	models[7] = mat4_trs({0, 3.25, 0}, 0, sc.time * 0.45, 0, {5.4, 0.45, 0.9})
	uv_scales[7] = 2.0
	layers[7] = f32((int(sc.params.s2_tex_layer) + 2) % 4)
	models[8] = mat4_trs({math.cos(sc.time * 0.9) * 1.8, 1.3 + math.sin(sc.time * 1.6) * 0.35, math.sin(sc.time * 0.9) * 1.8}, sc.time * 0.7, sc.time * 0.5, 0, {1.0, 1.0, 1.0})
	uv_scales[8] = 1.0
	layers[8] = f32((int(sc.params.s2_tex_layer) + 3) % 4)
	models[9] = mat4_trs({0, 0.65, 0}, 0, -sc.time * 0.35, 0, {1.4, 1.3, 1.4})
	uv_scales[9] = 1.0
	layers[9] = f32((int(sc.params.s2_tex_layer) + 2) % 4)

	oregl.clear(ctx, oregl.Clear_Options{
		framebuffer = sc.s2.shadow_fb,
		depth       = 1.0,
	})
	d_u: [9][2]oregl.Uniform_Binding
	d_batch: [9]oregl.Draw_Args
	for i in 0 ..< 9 {
		d_u[i] = {
			{name = "u_light_vp", value = light_vp},
			{name = "u_model", value = models[1 + i]},
		}
		d_batch[i] = oregl.Draw_Args{uniforms = d_u[i][:]}
	}
	oregl.draw_batch(ctx, sc.s2.cmd_depth, d_batch[:])

	oregl.clear(ctx, oregl.Clear_Options{
		color = [4]f32{0.08, 0.12, 0.20, 1.0},
		depth = 1.0,
	})

	shadow_tex := oregl.framebuffer_depth_texture(ctx, sc.s2.shadow_fb)
	cam_ubo := [1]oregl.UBO_Binding{
		{block_name = "CameraUBO", buffer = sc.camera_ubo, offset = 0, size = size_of(Camera_UBO_Data)},
	}
	lit_u: [10][10]oregl.Uniform_Binding
	lit_batch: [10]oregl.Draw_Args
	for i in 0 ..< 10 {
		lit_u[i] = {
			{name = "u_model", value = models[i]},
			{name = "u_light_vp", value = light_vp},
			{name = "u_uv_scale", value = uv_scales[i]},
			{name = "u_shadow_cmp", value = shadow_tex, sampler = sc.s2.shadow_cmp_sampler},
			{name = "u_shadow_raw", value = shadow_tex, sampler = sc.s2.shadow_raw_sampler},
			{name = "u_albedo_array", value = sc.s2.tex_array, sampler = sc.s2.array_sampler},
			{name = "u_sun_dir", value = sun_dir},
			{name = "u_pcf_mode", value = sc.params.s2_pcf_mode},
			{name = "u_bias", value = sc.params.s2_bias},
			{name = "u_layer", value = layers[i]},
		}
		lit_batch[i] = oregl.Draw_Args{
			ubos     = cam_ubo[:],
			uniforms = lit_u[i][:],
		}
	}
	oregl.draw_batch(ctx, sc.s2.cmd_lit, lit_batch[:])

	if sc.params.s2_show_pip {
		pip_sz := clamp(min(sc.width, sc.height) / 4, i32(96), i32(220))
		pip_u := [1]oregl.Uniform_Binding{
			{name = "u_shadow_raw", value = shadow_tex, sampler = sc.s2.shadow_raw_sampler},
		}
		oregl.draw(ctx, sc.s2.cmd_pip, {
			uniforms = pip_u[:],
			state = oregl.State_Overrides{
				viewport = oregl.viewport_state(sc.width - pip_sz - 16, 54, pip_sz, pip_sz),
			},
		})
	}
}

Scene3_State :: struct {
	cube_fb:       oregl.Framebuffer_Cube_Handle,
	cmd_sky:       oregl.Command_Handle,
	cmd_env_orb:   oregl.Command_Handle,
	cmd_reflect:   oregl.Command_Handle,
	cmd_portal:    oregl.Command_Handle,
	cmd_alt_world: oregl.Command_Handle,
	occ_query:     oregl.Query_Handle,
	occ_visible:   bool,
}

S3_SKY_VERT :: `#version 300 es
out vec3 v_dir;
uniform mat4 u_inv_vp;
void main() {
	vec2 pos = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);
	gl_Position = vec4(pos, 0.9999, 1.0);
	vec4 w = u_inv_vp * vec4(pos, 1.0, 1.0);
	v_dir = w.xyz / w.w;
}
`

S3_SKY_FRAG :: `#version 300 es
precision highp float;
in vec3 v_dir;
uniform float u_time;
uniform int u_alt;
out vec4 o_color;
void main() {
	vec3 d = normalize(v_dir);
	if (u_alt == 1) {
		float lat = abs(fract(d.y * 8.0 + u_time * 0.2) - 0.5);
		float lon = abs(fract(atan(d.z, d.x) * 3.0 / 3.14159) - 0.5);
		float grid = smoothstep(0.42, 0.48, max(lat, lon));
		vec3 bg = mix(vec3(0.05, 0.01, 0.12), vec3(0.16, 0.02, 0.28), d.y * 0.5 + 0.5);
		o_color = vec4(mix(bg, vec3(0.15, 0.95, 0.95), grid), 1.0);
		return;
	}
	vec3 horizon = vec3(0.88, 0.42, 0.22);
	vec3 zenith = vec3(0.07, 0.14, 0.34);
	vec3 ground = vec3(0.05, 0.06, 0.10);
	vec3 col = d.y >= 0.0 ? mix(horizon, zenith, pow(d.y, 0.55)) : mix(horizon * 0.45, ground, pow(-d.y, 0.5));
	vec3 sun = normalize(vec3(cos(u_time * 0.35), 0.38, sin(u_time * 0.35)));
	float s = pow(max(dot(d, sun), 0.0), 64.0);
	col += vec3(1.0, 0.85, 0.55) * s * 2.2;
	o_color = vec4(col, 1.0);
}
`

S3_OBJ_VERT :: `#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_norm;
uniform mat4 u_vp;
uniform mat4 u_model;
out vec3 v_world_pos;
out vec3 v_normal;
void main() {
	vec4 wp = u_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = normalize(mat3(u_model) * a_norm);
	gl_Position = u_vp * wp;
}
`

S3_REFLECT_VERT :: `#version 300 es
in vec3 a_pos;
in vec3 a_norm;
uniform mat4 u_vp;
uniform mat4 u_model;
out vec3 v_world_pos;
out vec3 v_normal;
void main() {
	vec4 wp = u_model * vec4(a_pos, 1.0);
	v_world_pos = wp.xyz;
	v_normal = normalize(mat3(u_model) * a_norm);
	gl_Position = u_vp * wp;
}
`

S3_REFLECT_FRAG :: `#version 300 es
precision highp float;
uniform samplerCube u_env;
uniform vec3 u_cam_pos;
uniform float u_metallic;
in vec3 v_world_pos;
in vec3 v_normal;
out vec4 o_color;
void main() {
	vec3 N = normalize(v_normal);
	vec3 V = normalize(u_cam_pos - v_world_pos);
	vec3 R = reflect(-V, N);
	vec3 env = texture(u_env, R).rgb;
	float fresnel = mix(0.15, 1.0, pow(1.0 - max(dot(N, V), 0.0), 3.0));
	vec3 base = vec3(0.18, 0.26, 0.38) * (0.35 + 0.65 * max(N.y, 0.0));
	vec3 col = mix(base, env * vec3(1.0, 0.96, 0.90), clamp(u_metallic * (0.4 + 0.6 * fresnel), 0.0, 1.0));
	o_color = vec4(col, 1.0);
}
`

S3_FLAT_FRAG :: `#version 300 es
precision highp float;
uniform vec3 u_color;
in vec3 v_normal;
out vec4 o_color;
void main() {
	float l = 0.45 + 0.55 * max(dot(normalize(v_normal), normalize(vec3(0.4, 0.9, 0.5))), 0.0);
	o_color = vec4(u_color * l, 1.0);
}
`

scene3_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	ok: bool
	sc.s3.cube_fb, ok = oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{
		radius       = 128,
		color_format = .RGBA8,
		color_filter = .Linear,
		depth        = true,
	})
	if !ok {
		return false
	}

	sc.s3.cmd_sky, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S3_SKY_VERT,
		frag  = S3_SKY_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s3.cmd_env_orb, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S3_OBJ_VERT,
		frag  = S3_FLAT_FRAG,
		vao   = sc.sphere_mesh.vao,
		count = sc.sphere_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			cull  = oregl.cull_state(true, .Back),
		},
	})
	if !ok {
		return false
	}

	sc.s3.cmd_reflect, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert = S3_REFLECT_VERT,
		frag = S3_REFLECT_FRAG,
		attrib_locations = {
			{name = "a_pos", location = 0},
			{name = "a_norm", location = 1},
		},
		vao   = sc.sphere_mesh.vao,
		count = sc.sphere_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			cull  = oregl.cull_state(true, .Back),
		},
	})
	if !ok {
		return false
	}

	sc.s3.cmd_portal, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S3_OBJ_VERT,
		frag  = S3_FLAT_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
	})
	if !ok {
		return false
	}

	sc.s3.cmd_alt_world, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S3_OBJ_VERT,
		frag  = S3_FLAT_FRAG,
		vao   = sc.cube_mesh.vao,
		count = sc.cube_mesh.index_count,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s3.occ_query, ok = oregl.query_create(ctx, .Any_Samples_Passed_Conservative)
	return ok
}

scene3_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if sc.s3.occ_query.id != 0 { oregl.query_destroy(ctx, sc.s3.occ_query) }
	if sc.s3.cmd_alt_world.id != 0 { oregl.command_destroy(ctx, sc.s3.cmd_alt_world) }
	if sc.s3.cmd_portal.id != 0 { oregl.command_destroy(ctx, sc.s3.cmd_portal) }
	if sc.s3.cmd_reflect.id != 0 { oregl.command_destroy(ctx, sc.s3.cmd_reflect) }
	if sc.s3.cmd_env_orb.id != 0 { oregl.command_destroy(ctx, sc.s3.cmd_env_orb) }
	if sc.s3.cmd_sky.id != 0 { oregl.command_destroy(ctx, sc.s3.cmd_sky) }
	if sc.s3.cube_fb.id != 0 { oregl.framebuffer_cube_destroy(ctx, sc.s3.cube_fb) }
	sc.s3 = {}
}

scene3_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	ctx := sc.ctx

	if sc.params.s3_live_cubemap || sc.frame_index <= 2 {
		face_targets := [6][3]f32{
			{ 1,  0,  0}, {-1,  0,  0},
			{ 0,  1,  0}, { 0, -1,  0},
			{ 0,  0,  1}, { 0,  0, -1},
		}
		face_ups := [6][3]f32{
			{0, -1,  0}, {0, -1,  0},
			{0,  0,  1}, {0,  0, -1},
			{0, -1,  0}, {0, -1,  0},
		}
		cproj := linalg.matrix4_perspective_f32(90.0 * math.RAD_PER_DEG, 1.0, 0.1, 60.0)
		for face in 0 ..< 6 {
			fb := oregl.framebuffer_cube_face(ctx, sc.s3.cube_fb, face)
			oregl.clear(ctx, oregl.Clear_Options{
				framebuffer = fb,
				color       = [4]f32{0.05, 0.08, 0.14, 1.0},
				depth       = 1.0,
			})
			cview := linalg.matrix4_look_at_f32({0, 0.4, 0}, [3]f32{0, 0.4, 0} + face_targets[face], face_ups[face])
			cvp := cproj * cview
			inv_cvp := linalg.matrix4_inverse_f32(cvp)
			sky_u := [3]oregl.Uniform_Binding{
				{name = "u_inv_vp", value = inv_cvp},
				{name = "u_time", value = sc.time},
				{name = "u_alt", value = i32(0)},
			}
			oregl.draw(ctx, sc.s3.cmd_sky, {
				uniforms = sky_u[:],
				state = oregl.State_Overrides{
					framebuffer = fb,
					viewport    = oregl.viewport_state(0, 0, 128, 128),
				},
			})

			for k in 0 ..< 4 {
				a := sc.time * (0.9 + f32(k) * 0.25) + f32(k) * 1.57
				op := [3]f32{math.cos(a) * 3.8, 0.7 + math.sin(a * 1.6) * 1.1, math.sin(a) * 3.8}
				om := mat4_trs(op, 0, 0, 0, {0.42, 0.42, 0.42})
				ocols := [4][3]f32{{1.0, 0.35, 0.2}, {0.2, 0.9, 1.0}, {1.0, 0.85, 0.2}, {0.9, 0.25, 0.95}}
				ou := [3]oregl.Uniform_Binding{
					{name = "u_vp", value = cvp},
					{name = "u_model", value = om},
					{name = "u_color", value = ocols[k]},
				}
				oregl.draw(ctx, sc.s3.cmd_env_orb, {
					uniforms = ou[:],
					state = oregl.State_Overrides{
						framebuffer = fb,
						viewport    = oregl.viewport_state(0, 0, 128, 128),
					},
				})
			}
		}
	}

	oregl.clear(ctx, oregl.Clear_Options{
		color   = [4]f32{0.05, 0.07, 0.12, 1.0},
		depth   = 1.0,
		stencil = 0,
	})

	inv_vp := linalg.matrix4_inverse_f32(vp)
	oregl.draw_u(
		ctx,
		sc.s3.cmd_sky,
		{name = "u_inv_vp", value = inv_vp},
		{name = "u_time", value = sc.time},
		{name = "u_alt", value = i32(0)},
	)

	env_tex := oregl.framebuffer_cube_color_texture(ctx, sc.s3.cube_fb, 0)
	sphere_m := mat4_trs({-1.35, 0.4, 0}, 0, sc.time * 0.25, 0, {1.25, 1.25, 1.25})
	oregl.draw_u(
		ctx,
		sc.s3.cmd_reflect,
		{name = "u_vp", value = vp},
		{name = "u_model", value = sphere_m},
		{name = "u_env", value = env_tex},
		{name = "u_cam_pos", value = eye},
		{name = "u_metallic", value = sc.params.s3_metallic},
	)

	for k in 0 ..< 4 {
		a := sc.time * (0.9 + f32(k) * 0.25) + f32(k) * 1.57
		op := [3]f32{-1.35 + math.cos(a) * 2.4, 0.6 + math.sin(a * 1.6) * 0.7, math.sin(a) * 2.4}
		om := mat4_trs(op, 0, 0, 0, {0.22, 0.22, 0.22})
		ocols := [4][3]f32{{1.0, 0.35, 0.2}, {0.2, 0.9, 1.0}, {1.0, 0.85, 0.2}, {0.9, 0.25, 0.95}}
		oregl.draw_u(
			ctx,
			sc.s3.cmd_env_orb,
			{name = "u_vp", value = vp},
			{name = "u_model", value = om},
			{name = "u_color", value = ocols[k]},
		)
	}

	if sc.params.s3_show_portal {
		ps := sc.params.s3_portal_size * 3.8
		portal_m := mat4_trs({1.65, 0.5, 0.0}, 0, -0.22, 0, {ps, ps * 1.25, 0.04})
		mask_u := [3]oregl.Uniform_Binding{
			{name = "u_vp", value = vp},
			{name = "u_model", value = portal_m},
			{name = "u_color", value = [3]f32{1, 1, 1}},
		}
		oregl.draw(ctx, sc.s3.cmd_portal, {
			uniforms = mask_u[:],
			state = oregl.State_Overrides{
				depth      = oregl.depth_state(true, false, .Less),
				color_mask = [4]bool{false, false, false, false},
				cull       = oregl.cull_state(false),
				stencil    = oregl.stencil_state(true, .Always, 1, 0xFF, 0xFF, .Keep, .Keep, .Replace),
			},
		})

		alt_sky_u := [3]oregl.Uniform_Binding{
			{name = "u_inv_vp", value = inv_vp},
			{name = "u_time", value = sc.time},
			{name = "u_alt", value = i32(1)},
		}
		oregl.draw(ctx, sc.s3.cmd_sky, {
			uniforms = alt_sky_u[:],
			state = oregl.State_Overrides{
				depth   = oregl.depth_state(false, false, .Always),
				stencil = oregl.stencil_state(true, .Equal, 1, 0xFF, 0x00, .Keep, .Keep, .Keep),
			},
		})

		alt_m := mat4_trs({1.65, 0.5, -0.6}, sc.time * 1.1, sc.time * 0.85, 0, {0.95, 0.95, 0.95})
		alt_u := [3]oregl.Uniform_Binding{
			{name = "u_vp", value = vp},
			{name = "u_model", value = alt_m},
			{name = "u_color", value = [3]f32{1.0, 0.22, 0.85}},
		}
		oregl.draw(ctx, sc.s3.cmd_alt_world, {
			uniforms = alt_u[:],
			state = oregl.State_Overrides{
				depth   = oregl.depth_state(false, false, .Always),
				stencil = oregl.stencil_state(true, .Equal, 1, 0xFF, 0x00, .Keep, .Keep, .Keep),
			},
		})

		frame_m := mat4_trs({1.65, 0.5, 0.0}, 0, -0.22, 0, {ps + 0.14, ps * 1.25 + 0.14, 0.06})
		frame_u := [3]oregl.Uniform_Binding{
			{name = "u_vp", value = vp},
			{name = "u_model", value = frame_m},
			{name = "u_color", value = [3]f32{0.2, 0.95, 1.0}},
		}
		oregl.draw(ctx, sc.s3.cmd_portal, {
			uniforms = frame_u[:],
			state = oregl.State_Overrides{
				depth   = oregl.depth_state(true, true, .Less),
				stencil = oregl.stencil_state(true, .Not_Equal, 1, 0xFF, 0x00, .Keep, .Keep, .Keep),
			},
		})
	}

	if sc.params.s3_show_occluder {
		occ_wall := mat4_trs({0.0, -0.8, 1.4}, 0, 0, 0, {1.7, 1.4, 0.35})
		wall_u := [3]oregl.Uniform_Binding{
			{name = "u_vp", value = vp},
			{name = "u_model", value = occ_wall},
			{name = "u_color", value = [3]f32{0.24, 0.28, 0.36}},
		}
		oregl.draw(ctx, sc.s3.cmd_portal, {
			uniforms = wall_u[:],
			state = oregl.State_Overrides{
				depth   = oregl.depth_state(true, true, .Less),
				stencil = oregl.stencil_state(false),
			},
		})
	}

	if oregl.query_is_pending(ctx, sc.s3.occ_query) && oregl.query_result_available(ctx, sc.s3.occ_query) {
		val, ok := oregl.query_result(ctx, sc.s3.occ_query)
		if ok {
			sc.s3.occ_visible = val != 0
			sc.stats.readback_a = sc.s3.occ_visible ? 1.0 : 0.0
		}
	}

	probe_x := math.sin(sc.time * 1.15) * 2.1
	probe_m := mat4_trs({probe_x, -0.8, 0.35}, 0, 0, 0, {0.32, 0.32, 0.32})
	probe_col := sc.s3.occ_visible ? [3]f32{0.25, 1.0, 0.45} : [3]f32{1.0, 0.28, 0.25}
	probe_u := [3]oregl.Uniform_Binding{
		{name = "u_vp", value = vp},
		{name = "u_model", value = probe_m},
		{name = "u_color", value = probe_col},
	}
	begin_q := !oregl.query_is_pending(ctx, sc.s3.occ_query) && oregl.query_begin(ctx, sc.s3.occ_query)
	oregl.draw(ctx, sc.s3.cmd_env_orb, {
		uniforms = probe_u[:],
		state = oregl.State_Overrides{
			depth   = oregl.depth_state(true, true, .Less),
			stencil = oregl.stencil_state(false),
		},
	})
	if begin_q {
		oregl.query_end(ctx, sc.s3.occ_query)
	}
}

S4_TEX_W :: 64
S4_SEG_U :: 128
S4_SEG_V :: 24
S4_RING_U :: S4_SEG_U + 1
S4_RING_V :: S4_SEG_V + 1
S4_VERT_COUNT :: S4_RING_U * S4_RING_V
S4_TRI_COUNT :: S4_SEG_U * S4_SEG_V * 2
S4_IDX_COUNT :: S4_TRI_COUNT * 3

S4_VIS_W :: 640
S4_VIS_H :: 360

Scene4_State :: struct {
	pos_tex:        oregl.Texture_Handle,
	norm_tex:       oregl.Texture_Handle,
	idx_tex:        oregl.Texture_Handle,
	vis_fb:         oregl.Framebuffer_Handle,
	cmd_pull:       oregl.Command_Handle,
	cmd_wire:       oregl.Command_Handle,
	cmd_ribbon:     oregl.Command_Handle,
	cmd_vis_write:  oregl.Command_Handle,
	pass_vis_shade: oregl.Compute_Pass,
	last_p:         i32,
	last_q:         i32,
	pos_h:          i32,
	idx_h:          i32,
}

S4_PULL_VERT :: `#version 300 es
precision highp float;
precision highp usampler2D;

#include "camera_ubo.glsl"

uniform sampler2D u_pos_tex;
uniform sampler2D u_norm_tex;
uniform usampler2D u_idx_tex;
uniform int u_tex_w;
uniform float u_morph;

out vec3 v_world_pos;
out vec3 v_normal;
out vec2 v_uv;
flat out uint v_tri_id;

vec4 fetch_tex(sampler2D s, int idx) {
	return texelFetch(s, ivec2(idx % u_tex_w, idx / u_tex_w), 0);
}

void main() {
	int iid = gl_VertexID;
	uint vi = texelFetch(u_idx_tex, ivec2(iid % u_tex_w, iid / u_tex_w), 0).r;
	vec4 pd = fetch_tex(u_pos_tex, int(vi));
	vec4 nd = fetch_tex(u_norm_tex, int(vi));

	float a = u_time_res.x * u_morph;
	float c = cos(a);
	float s = sin(a);
	mat3 rot = mat3(vec3(c, 0.0, s), vec3(0.0, 1.0, 0.0), vec3(-s, 0.0, c));

	float pulse = 1.0 + 0.08 * sin(pd.w * 25.1327412 - u_time_res.x * 2.5);
	vec3 wp = rot * (pd.xyz * pulse);
	v_world_pos = wp;
	v_normal = normalize(rot * nd.xyz);
	v_uv = vec2(pd.w, nd.w);
	v_tri_id = uint(gl_VertexID / 3);
	gl_Position = u_view_proj * vec4(wp, 1.0);
}
`

S4_PULL_FRAG :: `#version 300 es
precision highp float;

#include "camera_ubo.glsl"

uniform int u_palette;

in vec3 v_world_pos;
in vec3 v_normal;
in vec2 v_uv;
flat in uint v_tri_id;

out vec4 o_color;

void main() {
	vec3 N = normalize(v_normal);
	vec3 V = normalize(u_cam_pos.xyz - v_world_pos);
	vec3 L = normalize(vec3(0.6, 0.9, 0.5));
	vec3 H = normalize(L + V);

	vec3 base;
	if (u_palette == 0) {
		base = 0.55 + 0.45 * cos(6.28318 * (v_uv.x * 2.0 + vec3(0.0, 0.33, 0.67)));
	} else if (u_palette == 1) {
		float h = fract(float(v_tri_id) * 0.6180339);
		base = 0.5 + 0.5 * cos(6.28318 * (h + vec3(0.1, 0.4, 0.7)));
	} else {
		base = mix(vec3(0.12, 0.65, 1.0), vec3(1.0, 0.32, 0.72), 0.5 - 0.5 * cos(v_uv.y * 6.2831853));
	}

	float diff = max(dot(N, L), 0.0);
	float spec = pow(max(dot(N, H), 0.0), 42.0);
	float rim = pow(1.0 - max(dot(N, V), 0.0), 3.0);
	vec3 col = base * (0.2 + diff * 0.9) + vec3(1.0) * spec * 0.55 + vec3(0.3, 0.85, 1.0) * rim * 0.45;
	o_color = vec4(pow(col / (col + vec3(1.0)), vec3(1.0 / 2.2)), 1.0);
}
`

S4_WIRE_VERT :: `#version 300 es
precision highp float;
precision highp usampler2D;

#include "camera_ubo.glsl"

uniform sampler2D u_pos_tex;
uniform usampler2D u_idx_tex;
uniform int u_tex_w;
uniform float u_line_width;
uniform float u_morph;

out float v_edge_v;
out float v_u;

vec4 fetch_pos(int idx) {
	return texelFetch(u_pos_tex, ivec2(idx % u_tex_w, idx / u_tex_w), 0);
}

uint fetch_idx(int idx) {
	return texelFetch(u_idx_tex, ivec2(idx % u_tex_w, idx / u_tex_w), 0).r;
}

void main() {
	int seg_id = gl_VertexID / 6;
	int corner = gl_VertexID % 6;
	int tri = seg_id / 3;
	int e = seg_id % 3;

	uint i0 = fetch_idx(tri * 3 + e);
	uint i1 = fetch_idx(tri * 3 + ((e + 1) % 3));
	vec4 p0d = fetch_pos(int(i0));
	vec4 p1d = fetch_pos(int(i1));

	float a = u_time_res.x * u_morph;
	float c = cos(a);
	float s = sin(a);
	mat3 rot = mat3(vec3(c, 0.0, s), vec3(0.0, 1.0, 0.0), vec3(-s, 0.0, c));

	vec4 c0 = u_view_proj * vec4(rot * p0d.xyz, 1.0);
	vec4 c1 = u_view_proj * vec4(rot * p1d.xyz, 1.0);

	vec2 res = max(u_time_res.yz, vec2(1.0));
	vec2 s0 = (c0.xy / c0.w) * res * 0.5;
	vec2 s1 = (c1.xy / c1.w) * res * 0.5;
	vec2 dir = normalize(s1 - s0 + vec2(1e-5));
	vec2 perp = vec2(-dir.y, dir.x);

	float along = (corner == 1 || corner == 2 || corner == 4) ? 1.0 : 0.0;
	float side = (corner == 2 || corner == 4 || corner == 5) ? 1.0 : -1.0;

	vec4 clip = mix(c0, c1, along);
	vec2 offset_ndc = (perp * side * u_line_width) / res;
	clip.xy += offset_ndc * clip.w;
	gl_Position = clip;
	v_edge_v = side;
	v_u = mix(p0d.w, p1d.w, along);
}
`

S4_WIRE_FRAG :: `#version 300 es
precision highp float;
in float v_edge_v;
in float v_u;
uniform int u_palette;
out vec4 o_color;
void main() {
	float aa = 1.0 - smoothstep(0.65, 1.0, abs(v_edge_v));
	vec3 col = (u_palette == 0)
		? mix(vec3(0.15, 0.9, 1.0), vec3(1.0, 0.35, 0.85), fract(v_u * 3.0))
		: mix(vec3(1.0, 0.78, 0.2), vec3(0.3, 1.0, 0.6), fract(v_u * 2.0));
	o_color = vec4(col, aa * 0.92);
}
`

S4_RIBBON_VERT :: `#version 300 es
precision highp float;

#include "camera_ubo.glsl"

uniform float u_line_width;
uniform float u_morph;
uniform int u_p;
uniform int u_q;

out float v_edge_v;
out float v_u;

vec3 knot_pos(float t) {
	float pf = float(u_p);
	float qf = float(u_q);
	float r = 1.45 + 0.55 * cos(qf * t);
	return vec3(r * cos(pf * t), 0.75 * sin(qf * t), r * sin(pf * t));
}

void main() {
	int seg = gl_VertexID / 6;
	int corner = gl_VertexID % 6;
	int N = 320;
	float t0 = (float(seg) / float(N)) * 6.2831853 + u_time_res.x * u_morph * 0.4;
	float t1 = (float(seg + 1) / float(N)) * 6.2831853 + u_time_res.x * u_morph * 0.4;

	vec4 c0 = u_view_proj * vec4(knot_pos(t0), 1.0);
	vec4 c1 = u_view_proj * vec4(knot_pos(t1), 1.0);

	vec2 res = max(u_time_res.yz, vec2(1.0));
	vec2 s0 = (c0.xy / c0.w) * res * 0.5;
	vec2 s1 = (c1.xy / c1.w) * res * 0.5;
	vec2 dir = normalize(s1 - s0 + vec2(1e-5));
	vec2 perp = vec2(-dir.y, dir.x);

	float along = (corner == 1 || corner == 2 || corner == 4) ? 1.0 : 0.0;
	float side = (corner == 2 || corner == 4 || corner == 5) ? 1.0 : -1.0;

	vec4 clip = mix(c0, c1, along);
	clip.xy += (perp * side * (u_line_width * 4.5)) / res * clip.w;
	gl_Position = clip;
	v_edge_v = side;
	v_u = float(seg) / float(N);
}
`

S4_VIS_FRAG :: `#version 300 es
precision highp float;
flat in uint v_tri_id;
out uint o_tri_id;
void main() {
	o_tri_id = v_tri_id + 1u;
}
`

S4_VIS_SHADE_FRAG :: `#version 300 es
precision highp float;
precision highp usampler2D;
in vec2 v_uv;
uniform usampler2D u_vis;
uniform int u_palette;
out vec4 o_color;
void main() {
	ivec2 sz = textureSize(u_vis, 0);
	ivec2 c = clamp(ivec2(v_uv * vec2(sz)), ivec2(0), sz - ivec2(1));
	uint id = texelFetch(u_vis, c, 0).r;
	if (id == 0u) {
		o_color = vec4(0.025, 0.032, 0.058, 1.0);
		return;
	}
	uint id_r = texelFetch(u_vis, min(c + ivec2(1, 0), sz - ivec2(1)), 0).r;
	uint id_u = texelFetch(u_vis, min(c + ivec2(0, 1), sz - ivec2(1)), 0).r;
	float edge = (id != id_r || id != id_u) ? 1.0 : 0.0;
	float h = fract(float(id) * 0.61803398875);
	vec3 tri_col = (u_palette == 2)
		? mix(vec3(0.12, 0.72, 1.0), vec3(1.0, 0.25, 0.78), h)
		: 0.45 + 0.50 * cos(6.28318 * (h + vec3(0.0, 0.33, 0.67)));
	o_color = vec4(mix(tri_col, vec3(0.05, 0.07, 0.12), edge * 0.65), 1.0);
}
`

build_torus_knot_textures :: proc(sc: ^Showcase, p_in, q_in: i32) {
	ctx := sc.ctx
	pf := f32(max(p_in, 1))
	qf := f32(max(q_in, 1))

	pos_h := (S4_VERT_COUNT + S4_TEX_W - 1) / S4_TEX_W
	idx_h := (S4_IDX_COUNT + S4_TEX_W - 1) / S4_TEX_W
	sc.s4.pos_h = i32(pos_h)
	sc.s4.idx_h = i32(idx_h)

	pos_data := make([][4]f32, S4_TEX_W * pos_h)
	norm_data := make([][4]f32, S4_TEX_W * pos_h)
	idx_data := make([]u32, S4_TEX_W * idx_h)
	defer delete(pos_data)
	defer delete(norm_data)
	defer delete(idx_data)

	knot_eval :: proc(t, pf, qf: f32) -> [3]f32 {
		r := 1.45 + 0.55 * math.cos(qf * t)
		return {r * math.cos(pf * t), 0.72 * math.sin(qf * t), r * math.sin(pf * t)}
	}

	pts: [S4_SEG_U][3]f32
	tans: [S4_SEG_U][3]f32
	norms: [S4_SEG_U][3]f32
	eps :: f32(0.002)
	for iu in 0 ..< S4_SEG_U {
		t := (f32(iu) / f32(S4_SEG_U)) * math.TAU
		pts[iu] = knot_eval(t, pf, qf)
		tans[iu] = linalg.normalize(knot_eval(t + eps, pf, qf) - knot_eval(t - eps, pf, qf))
	}

	init_n := pts[0] - tans[0] * linalg.dot(pts[0], tans[0])
	if linalg.length2(init_n) < 1e-6 {
		up := math.abs(tans[0][1]) < 0.9 ? [3]f32{0, 1, 0} : [3]f32{1, 0, 0}
		init_n = up - tans[0] * linalg.dot(up, tans[0])
	}
	norms[0] = linalg.normalize(init_n)

	for iu in 1 ..< S4_SEG_U {
		prev_n := norms[iu - 1]
		proj_n := prev_n - tans[iu] * linalg.dot(prev_n, tans[iu])
		if linalg.length2(proj_n) < 1e-6 {
			up := math.abs(tans[iu][1]) < 0.9 ? [3]f32{0, 1, 0} : [3]f32{1, 0, 0}
			proj_n = up - tans[iu] * linalg.dot(up, tans[iu])
		}
		norms[iu] = linalg.normalize(proj_n)
	}

	b0 := linalg.cross(tans[0], norms[0])
	close_proj := norms[S4_SEG_U - 1] - tans[0] * linalg.dot(norms[S4_SEG_U - 1], tans[0])
	err_angle: f32 = 0
	if linalg.length2(close_proj) >= 1e-6 {
		n_close := linalg.normalize(close_proj)
		err_angle = math.atan2(linalg.dot(n_close, b0), linalg.dot(n_close, norms[0]))
	}

	tube_r: f32 = 0.28
	for iu in 0 ..< S4_RING_U {
		u := f32(iu) / f32(S4_SEG_U)
		ri := iu == S4_SEG_U ? 0 : iu
		twist := iu == S4_SEG_U ? f32(0.0) : -err_angle * u
		ct := math.cos(twist)
		st := math.sin(twist)
		p0 := pts[ri]
		tangent := tans[ri]
		base_n := norms[ri]
		base_b := linalg.cross(tangent, base_n)
		normal := linalg.normalize(base_n * ct + base_b * st)
		binorm := linalg.cross(tangent, normal)

		for iv in 0 ..< S4_RING_V {
			v := f32(iv) / f32(S4_SEG_V)
			rv := iv == S4_SEG_V ? 0 : iv
			ang := (f32(rv) / f32(S4_SEG_V)) * math.TAU
			ca := math.cos(ang)
			sa := math.sin(ang)
			n := linalg.normalize(normal * ca + binorm * sa)
			wp := p0 + n * tube_r
			vi := iu * S4_RING_V + iv
			pos_data[vi] = {wp[0], wp[1], wp[2], u}
			norm_data[vi] = {n[0], n[1], n[2], v}
		}
	}

	out_i := 0
	for iu in 0 ..< S4_SEG_U {
		for iv in 0 ..< S4_SEG_V {
			a := u32(iu * S4_RING_V + iv)
			b := u32((iu + 1) * S4_RING_V + iv)
			c := u32((iu + 1) * S4_RING_V + (iv + 1))
			d := u32(iu * S4_RING_V + (iv + 1))
			idx_data[out_i + 0] = a
			idx_data[out_i + 1] = b
			idx_data[out_i + 2] = c
			idx_data[out_i + 3] = a
			idx_data[out_i + 4] = c
			idx_data[out_i + 5] = d
			out_i += 6
		}
	}

	if sc.s4.pos_tex.id == 0 {
		sc.s4.pos_tex, _ = oregl.texture_create_slice(ctx, oregl.Texture_Desc{
			width      = S4_TEX_W,
			height     = sc.s4.pos_h,
			format     = .RGBA32F,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = true,
		}, pos_data)
		sc.s4.norm_tex, _ = oregl.texture_create_slice(ctx, oregl.Texture_Desc{
			width      = S4_TEX_W,
			height     = sc.s4.pos_h,
			format     = .RGBA32F,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = true,
		}, norm_data)
		sc.s4.idx_tex, _ = oregl.texture_create_slice(ctx, oregl.Texture_Desc{
			width      = S4_TEX_W,
			height     = sc.s4.idx_h,
			format     = .R32UI,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = true,
		}, idx_data)
	} else {
		oregl.texture_subimage_slice(ctx, sc.s4.pos_tex, pos_data, 0, 0, S4_TEX_W, sc.s4.pos_h)
		oregl.texture_subimage_slice(ctx, sc.s4.norm_tex, norm_data, 0, 0, S4_TEX_W, sc.s4.pos_h)
	}
	sc.s4.last_p = p_in
	sc.s4.last_q = q_in
}

scene4_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	build_torus_knot_textures(sc, sc.params.s4_twist_p, sc.params.s4_twist_q)
	if sc.s4.pos_tex.id == 0 || sc.s4.norm_tex.id == 0 || sc.s4.idx_tex.id == 0 {
		return false
	}

	ok: bool
	sc.s4.cmd_pull, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S4_PULL_VERT,
		frag  = S4_PULL_FRAG,
		count = S4_IDX_COUNT,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, true, .Less),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s4.cmd_wire, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S4_WIRE_VERT,
		frag  = S4_WIRE_FRAG,
		count = S4_TRI_COUNT * 3 * 6,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(true, false, .Less),
			blend = oregl.blend_alpha(),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s4.cmd_ribbon, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S4_RIBBON_VERT,
		frag  = S4_WIRE_FRAG,
		count = 320 * 6,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			blend = oregl.blend_additive(),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s4.vis_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S4_VIS_W,
		height       = S4_VIS_H,
		color_format = .R32UI,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
		depth        = true,
		depth_format = .Depth24,
	})
	if !ok {
		return false
	}

	sc.s4.cmd_vis_write, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S4_PULL_VERT,
		frag  = S4_VIS_FRAG,
		count = S4_IDX_COUNT,
		state = oregl.State_Overrides{
			framebuffer = sc.s4.vis_fb,
			viewport    = oregl.viewport_state(0, 0, S4_VIS_W, S4_VIS_H),
			depth       = oregl.depth_state(true, true, .Less),
			blend       = oregl.blend_disabled(),
			cull        = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s4.pass_vis_shade, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag = S4_VIS_SHADE_FRAG,
	})
	return ok
}

scene4_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s4.pass_vis_shade)
	if sc.s4.cmd_vis_write.id != 0 { oregl.command_destroy(ctx, sc.s4.cmd_vis_write) }
	if sc.s4.vis_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s4.vis_fb) }
	if sc.s4.cmd_ribbon.id != 0 { oregl.command_destroy(ctx, sc.s4.cmd_ribbon) }
	if sc.s4.cmd_wire.id != 0 { oregl.command_destroy(ctx, sc.s4.cmd_wire) }
	if sc.s4.cmd_pull.id != 0 { oregl.command_destroy(ctx, sc.s4.cmd_pull) }
	if sc.s4.idx_tex.id != 0 { oregl.texture_destroy(ctx, sc.s4.idx_tex) }
	if sc.s4.norm_tex.id != 0 { oregl.texture_destroy(ctx, sc.s4.norm_tex) }
	if sc.s4.pos_tex.id != 0 { oregl.texture_destroy(ctx, sc.s4.pos_tex) }
	sc.s4 = {}
}

scene4_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32) {
	ctx := sc.ctx
	if sc.params.s4_twist_p != sc.s4.last_p || sc.params.s4_twist_q != sc.s4.last_q {
		build_torus_knot_textures(sc, sc.params.s4_twist_p, sc.params.s4_twist_q)
	}

	oregl.clear(ctx, oregl.Clear_Options{
		color = [4]f32{0.028, 0.036, 0.062, 1.0},
		depth = 1.0,
	})

	cam_ubo := [1]oregl.UBO_Binding{
		{block_name = "CameraUBO", buffer = sc.camera_ubo, offset = 0, size = size_of(Camera_UBO_Data)},
	}
	if sc.params.s4_mode == 0 {
		u := [6]oregl.Uniform_Binding{
			{name = "u_pos_tex", value = sc.s4.pos_tex},
			{name = "u_norm_tex", value = sc.s4.norm_tex},
			{name = "u_idx_tex", value = sc.s4.idx_tex},
			{name = "u_tex_w", value = i32(S4_TEX_W)},
			{name = "u_morph", value = sc.params.s4_morph_speed},
			{name = "u_palette", value = sc.params.s4_palette},
		}
		oregl.draw(ctx, sc.s4.cmd_pull, {ubos = cam_ubo[:], uniforms = u[:]})
	} else if sc.params.s4_mode == 1 {
		u := [6]oregl.Uniform_Binding{
			{name = "u_pos_tex", value = sc.s4.pos_tex},
			{name = "u_idx_tex", value = sc.s4.idx_tex},
			{name = "u_tex_w", value = i32(S4_TEX_W)},
			{name = "u_line_width", value = sc.params.s4_line_width},
			{name = "u_morph", value = sc.params.s4_morph_speed},
			{name = "u_palette", value = sc.params.s4_palette},
		}
		oregl.draw(ctx, sc.s4.cmd_wire, {ubos = cam_ubo[:], uniforms = u[:]})
	} else if sc.params.s4_mode == 2 {
		u := [5]oregl.Uniform_Binding{
			{name = "u_line_width", value = sc.params.s4_line_width},
			{name = "u_morph", value = sc.params.s4_morph_speed},
			{name = "u_p", value = sc.params.s4_twist_p},
			{name = "u_q", value = sc.params.s4_twist_q},
			{name = "u_palette", value = sc.params.s4_palette},
		}
		oregl.draw(ctx, sc.s4.cmd_ribbon, {ubos = cam_ubo[:], uniforms = u[:]})
	} else {
		if oregl.pass_begin(ctx, oregl.Pass_Desc{
			framebuffer     = sc.s4.vis_fb,
			ubos            = cam_ubo[:],
			clear_color_u32 = [4]u32{0, 0, 0, 0},
			clear_depth     = 1.0,
			debug_label     = "visbuf_r32ui",
		}) {
			oregl.draw_u(
				ctx,
				sc.s4.cmd_vis_write,
				{name = "u_pos_tex", value = sc.s4.pos_tex},
				{name = "u_norm_tex", value = sc.s4.norm_tex},
				{name = "u_idx_tex", value = sc.s4.idx_tex},
				{name = "u_tex_w", value = i32(S4_TEX_W)},
				{name = "u_morph", value = sc.params.s4_morph_speed},
			)
			oregl.pass_end(ctx)
		}

		su := [2]oregl.Uniform_Binding{
			{name = "u_vis", value = oregl.framebuffer_color_texture(ctx, sc.s4.vis_fb, 0)},
			{name = "u_palette", value = sc.params.s4_palette},
		}
		oregl.compute_pass_present(ctx, sc.s4.pass_vis_shade, su[:])
	}
}

S10_RES :: 384
S10_PBO_RES :: 128
S10_COMP_RES :: 64

Scene10_State :: struct {
	msaa_fb:       oregl.Framebuffer_Handle,
	resolve_fb:    oregl.Framebuffer_Handle,
	alias_fb:      oregl.Framebuffer_Handle,
	pbo_buf:       oregl.Buffer_Handle,
	pbo_stage:     oregl.Buffer_Handle,
	pbo_tex:       oregl.Texture_Handle,
	pbo_pixels:    [S10_PBO_RES * S10_PBO_RES * 4]u8,
	copy_tex:      oregl.Texture_Handle,
	comp_tex:      oregl.Texture_Handle,
	comp_kind:     i32,
	msaa_samples:  i32,
	cmd_geo:       oregl.Command_Handle,
	pass_display:  oregl.Compute_Pass,
}

S10_GEO_VERT :: `#version 300 es
uniform float u_angle;
out vec3 v_col;

void main() {
	int bar_id = gl_VertexID / 6;
	int corner = gl_VertexID % 6;

	float u = (corner == 1 || corner == 2 || corner == 4) ? 1.0 : -1.0;
	float v = (corner == 2 || corner == 4 || corner == 5) ? 1.0 : -1.0;

	vec2 lp;
	if (bar_id < 24) {
		float a = (float(bar_id) / 24.0) * 6.2831853 + u_angle;
		float len = 0.88;
		float thick = 0.011;
		vec2 p = vec2(u * len, v * thick);
		float c = cos(a);
		float s = sin(a);
		lp = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
		v_col = 0.55 + 0.45 * cos(6.28318 * (float(bar_id) / 24.0 + vec3(0.0, 0.33, 0.67)));
	} else {
		int ring = bar_id - 24;
		float y = -0.78 + float(ring) * 0.13;
		float a = u_angle * 0.6 + 0.42;
		vec2 p = vec2(u * 0.92, y + v * 0.009);
		float c = cos(a);
		float s = sin(a);
		lp = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
		v_col = vec3(0.95, 0.96, 1.0);
	}
	gl_Position = vec4(lp, 0.0, 1.0);
}
`

S10_GEO_FRAG :: `#version 300 es
precision highp float;
in vec3 v_col;
out vec4 o_color;
void main() {
	o_color = vec4(v_col, 1.0);
}
`

S10_DISPLAY_FRAG :: `#version 300 es
precision highp float;
precision highp sampler2DArray;
in vec2 v_uv;

uniform sampler2D u_alias;
uniform sampler2D u_msaa;
uniform sampler2D u_pbo;
uniform sampler2DArray u_comp;
uniform sampler2D u_copy;
uniform vec2 u_res;
uniform float u_split;
uniform float u_zoom;
uniform int u_show_insets;

out vec4 o_color;

void main() {
	float aspect = u_res.x / max(u_res.y, 1.0);
	vec2 centered = (v_uv - 0.5) * vec2(aspect, 1.0) / max(u_zoom, 0.5) + 0.5;
	vec3 col = vec3(0.03, 0.04, 0.07);
	if (centered.x >= 0.0 && centered.x <= 1.0 && centered.y >= 0.0 && centered.y <= 1.0) {
		col = (v_uv.x < u_split) ? texture(u_alias, centered).rgb : texture(u_msaa, centered).rgb;
	}

	if (abs(v_uv.x - u_split) < 0.002) {
		col = vec3(1.0, 0.78, 0.22);
	}

	if (u_show_insets == 1) {
		vec2 k_min = vec2(0.39, 0.07);
		vec2 k_max = vec2(0.56, 0.31);
		if (v_uv.x >= k_min.x && v_uv.x <= k_max.x && v_uv.y >= k_min.y && v_uv.y <= k_max.y) {
			vec2 iu = (v_uv - k_min) / (k_max - k_min);
			float b = step(0.96, max(abs(iu.x - 0.5) * 2.0, abs(iu.y - 0.5) * 2.0));
			col = mix(texture(u_copy, iu).rgb, vec3(0.25, 0.95, 0.52), b);
		}

		vec2 p_min = vec2(0.58, 0.07);
		vec2 p_max = vec2(0.76, 0.31);
		if (v_uv.x >= p_min.x && v_uv.x <= p_max.x && v_uv.y >= p_min.y && v_uv.y <= p_max.y) {
			vec2 iu = (v_uv - p_min) / (p_max - p_min);
			float b = step(0.96, max(abs(iu.x - 0.5) * 2.0, abs(iu.y - 0.5) * 2.0));
			col = mix(texture(u_pbo, iu).rgb, vec3(0.22, 0.85, 1.0), b);
		}

		vec2 c_min = vec2(0.78, 0.07);
		vec2 c_max = vec2(0.96, 0.31);
		if (v_uv.x >= c_min.x && v_uv.x <= c_max.x && v_uv.y >= c_min.y && v_uv.y <= c_max.y) {
			vec2 iu = (v_uv - c_min) / (c_max - c_min);
			float b = step(0.96, max(abs(iu.x - 0.5) * 2.0, abs(iu.y - 0.5) * 2.0));
			col = mix(texture(u_comp, vec3(iu, 1.0)).rgb, vec3(0.95, 0.52, 1.0), b);
		}
	}

	o_color = vec4(col, 1.0);
}
`

rgb565_pack :: proc(r, g, b: u8) -> u16 {
	return (u16(r >> 3) << 11) | (u16(g >> 2) << 5) | u16(b >> 3)
}

s10_comp_block_size :: proc(kind: i32) -> int {
	switch kind {
	case 1, 2:
		return 8
	case 3:
		return 16
	}
	return 4
}

encode_s10_comp_block :: proc(dst: []u8, kind: i32, r, g, b: u8) {
	switch kind {
	case 1:
		c0 := rgb565_pack(r, g, b)
		c1 := rgb565_pack(r / 2, g / 2, b / 2)
		if c0 <= c1 {
			if c1 > 0 {
				c1 -= 1
			} else {
				c0 = 1
			}
		}
		dst[0] = u8(c0 & 0xFF)
		dst[1] = u8(c0 >> 8)
		dst[2] = u8(c1 & 0xFF)
		dst[3] = u8(c1 >> 8)
		dst[4] = 0
		dst[5] = 0
		dst[6] = 0
		dst[7] = 0
	case 2:
		r4 := r >> 4
		g4 := g >> 4
		b4 := b >> 4
		dst[0] = (r4 << 4) | r4
		dst[1] = (g4 << 4) | g4
		dst[2] = (b4 << 4) | b4
		dst[3] = 0
		dst[4] = 0
		dst[5] = 0
		dst[6] = 0
		dst[7] = 0
	case 3:
		r16 := u16(r) * 257
		g16 := u16(g) * 257
		b16 := u16(b) * 257
		dst[0] = 0xFC
		dst[1] = 0xFD
		dst[2] = 0xFF
		dst[3] = 0xFF
		dst[4] = 0xFF
		dst[5] = 0xFF
		dst[6] = 0xFF
		dst[7] = 0xFF
		dst[8] = u8(r16 & 0xFF)
		dst[9] = u8(r16 >> 8)
		dst[10] = u8(g16 & 0xFF)
		dst[11] = u8(g16 >> 8)
		dst[12] = u8(b16 & 0xFF)
		dst[13] = u8(b16 >> 8)
		dst[14] = 0xFF
		dst[15] = 0xFF
	case:
		dst[0] = r
		dst[1] = g
		dst[2] = b
		dst[3] = 255
	}
}

fill_s10_comp_solid :: proc(dst: []u8, kind: i32, w, h: int, r, g, b: u8) {
	if kind == 0 {
		for i in 0 ..< w * h {
			off := i * 4
			encode_s10_comp_block(dst[off:off + 4], 0, r, g, b)
		}
		return
	}
	bsz := s10_comp_block_size(kind)
	bw := w / 4
	bh := h / 4
	for i in 0 ..< bw * bh {
		off := i * bsz
		encode_s10_comp_block(dst[off:off + bsz], kind, r, g, b)
	}
}

scene10_comp_byte_size :: proc(kind: i32, w, h: int) -> int {
	if kind == 0 {
		return w * h * 4
	}
	return (w / 4) * (h / 4) * s10_comp_block_size(kind)
}

scene10_upload_comp_patches :: proc(ctx: ^oregl.Context, tex: oregl.Texture_Handle, kind: i32) -> bool {
	cpu_w :: 32
	cpu_h :: 32
	cpu_bytes := scene10_comp_byte_size(kind, cpu_w, cpu_h)
	cpu_patch := make([]u8, cpu_bytes)
	defer delete(cpu_patch)
	fill_s10_comp_solid(cpu_patch, kind, cpu_w, cpu_h, 240, 130, 25)
	if !oregl.texture_subimage(ctx, tex, cpu_patch, x = 16, y = 16, w = cpu_w, h = cpu_h, z = 1, d = 1) {
		return false
	}

	pbo_w :: 16
	pbo_h :: 16
	pbo_pad :: 64
	pbo_bytes := scene10_comp_byte_size(kind, pbo_w, pbo_h)
	pbo_data := make([]u8, pbo_pad + pbo_bytes)
	defer delete(pbo_data)
	fill_s10_comp_solid(pbo_data[pbo_pad:], kind, pbo_w, pbo_h, 30, 235, 110)

	pbo, pbo_ok := oregl.buffer_create_slice(ctx, pbo_data, .Pixel_Unpack, .Stream_Draw)
	if !pbo_ok {
		return false
	}
	defer oregl.buffer_destroy(ctx, pbo)

	return oregl.texture_subimage_from_buffer(
		ctx,
		tex,
		pbo,
		byte_offset = pbo_pad,
		x           = 32,
		y           = 32,
		w           = pbo_w,
		h           = pbo_h,
		z           = 1,
		d           = 1,
		image_size  = pbo_bytes,
	)
}

build_s10_compressed_texture :: proc(ctx: ^oregl.Context) -> (oregl.Texture_Handle, i32, bool) {
	BW :: S10_COMP_RES / 4
	BH :: S10_COMP_RES / 4

	if ctx.limits.compressed_texture_s3tc {
		layer_bytes := BW * BH * 8
		blocks := make([]u8, layer_bytes * 2)
		defer delete(blocks)
		for by in 0 ..< BH {
			for bx in 0 ..< BW {
				off := (by * BW + bx) * 8
				chk := ((bx + by) & 1) == 0
				r0 := u8(clamp(int(f32(bx) / f32(BW) * 255.0), 40, 255))
				g0 := u8(chk ? 220 : 75)
				b0 := u8(clamp(int(f32(by) / f32(BH) * 255.0), 60, 255))
				c0 := rgb565_pack(r0, g0, b0)
				c1 := rgb565_pack(r0 / 3, g0 / 3, b0 / 2)
				if c0 <= c1 {
					c0 = c1 + 1
				}
				blocks[off + 0] = u8(c0 & 0xFF)
				blocks[off + 1] = u8(c0 >> 8)
				blocks[off + 2] = u8(c1 & 0xFF)
				blocks[off + 3] = u8(c1 >> 8)
				blocks[off + 4] = 0x1B
				blocks[off + 5] = 0xE4
				blocks[off + 6] = 0x1B
				blocks[off + 7] = 0xE4
			}
		}
		fill_s10_comp_solid(blocks[layer_bytes:], 1, S10_COMP_RES, S10_COMP_RES, 30, 50, 150)
		tex, ok := oregl.texture_create(ctx, oregl.Texture_Desc{
			target     = .Tex_2D_Array,
			width      = S10_COMP_RES,
			height     = S10_COMP_RES,
			depth      = 2,
			format     = .BC1_RGBA,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = false,
			data       = blocks,
		})
		if !ok {
			return {}, 1, false
		}
		if !scene10_upload_comp_patches(ctx, tex, 1) {
			oregl.texture_destroy(ctx, tex)
			return {}, 1, false
		}
		return tex, 1, true
	}

	if ctx.limits.compressed_texture_etc {
		layer_bytes := BW * BH * 8
		blocks := make([]u8, layer_bytes * 2)
		defer delete(blocks)
		for by in 0 ..< BH {
			for bx in 0 ..< BW {
				off := (by * BW + bx) * 8
				chk := ((bx + by) & 1) == 0
				r1 := u8(clamp(bx, 2, 15))
				r2 := u8(clamp(15 - bx, 1, 14))
				g1 := u8(chk ? 14 : 4)
				g2 := u8(chk ? 6 : 13)
				b1 := u8(clamp(by, 3, 15))
				b2 := u8(clamp(15 - by, 2, 14))
				blocks[off + 0] = (r1 << 4) | r2
				blocks[off + 1] = (g1 << 4) | g2
				blocks[off + 2] = (b1 << 4) | b2
				blocks[off + 3] = 0x24
				blocks[off + 4] = 0x00
				blocks[off + 5] = 0xFF
				blocks[off + 6] = 0xAA
				blocks[off + 7] = 0x55
			}
		}
		fill_s10_comp_solid(blocks[layer_bytes:], 2, S10_COMP_RES, S10_COMP_RES, 30, 50, 150)
		tex, ok := oregl.texture_create(ctx, oregl.Texture_Desc{
			target     = .Tex_2D_Array,
			width      = S10_COMP_RES,
			height     = S10_COMP_RES,
			depth      = 2,
			format     = .ETC2_RGB8,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = false,
			data       = blocks,
		})
		if !ok {
			return {}, 2, false
		}
		if !scene10_upload_comp_patches(ctx, tex, 2) {
			oregl.texture_destroy(ctx, tex)
			return {}, 2, false
		}
		return tex, 2, true
	}

	if ctx.limits.compressed_texture_astc {
		layer_bytes := BW * BH * 16
		blocks := make([]u8, layer_bytes * 2)
		defer delete(blocks)
		for by in 0 ..< BH {
			for bx in 0 ..< BW {
				off := (by * BW + bx) * 16
				chk := ((bx + by) & 1) == 0
				r16 := u16(clamp(int(f32(bx) / f32(BW) * 255.0), 40, 255)) * 257
				g16 := u16(chk ? 225 : 70) * 257
				b16 := u16(clamp(int(f32(by) / f32(BH) * 255.0), 50, 255)) * 257
				blocks[off + 0] = 0xFC
				blocks[off + 1] = 0xFD
				blocks[off + 2] = 0xFF
				blocks[off + 3] = 0xFF
				blocks[off + 4] = 0xFF
				blocks[off + 5] = 0xFF
				blocks[off + 6] = 0xFF
				blocks[off + 7] = 0xFF
				blocks[off + 8] = u8(r16 & 0xFF)
				blocks[off + 9] = u8(r16 >> 8)
				blocks[off + 10] = u8(g16 & 0xFF)
				blocks[off + 11] = u8(g16 >> 8)
				blocks[off + 12] = u8(b16 & 0xFF)
				blocks[off + 13] = u8(b16 >> 8)
				blocks[off + 14] = 0xFF
				blocks[off + 15] = 0xFF
			}
		}
		fill_s10_comp_solid(blocks[layer_bytes:], 3, S10_COMP_RES, S10_COMP_RES, 30, 50, 150)
		tex, ok := oregl.texture_create(ctx, oregl.Texture_Desc{
			target     = .Tex_2D_Array,
			width      = S10_COMP_RES,
			height     = S10_COMP_RES,
			depth      = 2,
			format     = .ASTC_4x4,
			min_filter = .Nearest,
			mag_filter = .Nearest,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			persistent = false,
			data       = blocks,
		})
		if !ok {
			return {}, 3, false
		}
		if !scene10_upload_comp_patches(ctx, tex, 3) {
			oregl.texture_destroy(ctx, tex)
			return {}, 3, false
		}
		return tex, 3, true
	}

	layer_bytes := S10_COMP_RES * S10_COMP_RES * 4
	pixels := make([]u8, layer_bytes * 2)
	defer delete(pixels)
	for y in 0 ..< S10_COMP_RES {
		for x in 0 ..< S10_COMP_RES {
			off := (y * S10_COMP_RES + x) * 4
			chk := (((x / 8) + (y / 8)) & 1) == 0
			pixels[off + 0] = u8(x * 4)
			pixels[off + 1] = chk ? 210 : 70
			pixels[off + 2] = u8(y * 4)
			pixels[off + 3] = 255
		}
	}
	fill_s10_comp_solid(pixels[layer_bytes:], 0, S10_COMP_RES, S10_COMP_RES, 30, 50, 150)
	tex, ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_2D_Array,
		width      = S10_COMP_RES,
		height     = S10_COMP_RES,
		depth      = 2,
		format     = .RGBA8,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		persistent = false,
		data       = pixels,
	})
	if !ok {
		return {}, 0, false
	}
	if !scene10_upload_comp_patches(ctx, tex, 0) {
		oregl.texture_destroy(ctx, tex)
		return {}, 0, false
	}
	return tex, 0, true
}

scene10_verify_compressed_array :: proc(sc: ^Showcase) -> bool {
	if sc == nil || sc.s10.comp_tex.id == 0 {
		return false
	}
	ctx := sc.ctx
	fb, fb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S10_COMP_RES,
		height       = S10_COMP_RES,
		color_format = .RGBA8,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !fb_ok {
		return false
	}
	defer oregl.framebuffer_destroy(ctx, fb)

	verify_frag := `#version 300 es
precision highp float;
precision highp sampler2DArray;
in vec2 v_uv;
uniform sampler2DArray u_comp;
out vec4 o_color;
void main() {
	o_color = texture(u_comp, vec3(v_uv, 1.0));
}
`
	pass, pass_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = verify_frag,
		label = "s10_comp_verify",
	})
	if !pass_ok {
		return false
	}
	defer oregl.compute_pass_destroy(ctx, &pass)

	u := [1]oregl.Uniform_Binding{{name = "u_comp", value = sc.s10.comp_tex}}
	if !oregl.compute_pass_dispatch(ctx, pass, fb, u[:]) {
		return false
	}

	px := make([]u8, S10_COMP_RES * S10_COMP_RES * 4)
	defer delete(px)
	if !oregl.read_pixels(ctx, oregl.Read_Options{
		framebuffer = fb,
		width       = S10_COMP_RES,
		height      = S10_COMP_RES,
		format      = .RGBA8,
	}, px) {
		return false
	}

	base_off := (4 * S10_COMP_RES + 4) * 4
	cpu_off := (20 * S10_COMP_RES + 20) * 4
	pbo_off := (40 * S10_COMP_RES + 40) * 4

	base_ok := int(px[base_off + 2]) > int(px[base_off + 0]) + 40 && int(px[base_off + 2]) > int(px[base_off + 1]) + 30
	cpu_ok := int(px[cpu_off + 0]) > 170 && int(px[cpu_off + 0]) > int(px[cpu_off + 2]) + 90
	pbo_ok := int(px[pbo_off + 1]) > 170 && int(px[pbo_off + 1]) > int(px[pbo_off + 0]) + 70
	gl_ok := oregl.get_error(ctx) == oregl.GL_NO_ERROR

	return base_ok && cpu_ok && pbo_ok && gl_ok
}

scene10_upload_pbo :: proc(sc: ^Showcase, t: f32) {
	ctx := sc.ctx
	for y in 0 ..< S10_PBO_RES {
		fy := f32(y) / f32(S10_PBO_RES)
		for x in 0 ..< S10_PBO_RES {
			fx := f32(x) / f32(S10_PBO_RES)
			w1 := math.sin(fx * 18.0 + t * 2.4)
			w2 := math.cos(fy * 16.0 - t * 1.9)
			w3 := math.sin((fx + fy) * 14.0 + t * 2.1)
			v := (w1 + w2 + w3) * 0.166 + 0.5
			r := clamp(0.5 + 0.5 * math.cos(math.TAU * (v + 0.0)), 0, 1)
			g := clamp(0.5 + 0.5 * math.cos(math.TAU * (v + 0.33)), 0, 1)
			b := clamp(0.5 + 0.5 * math.cos(math.TAU * (v + 0.67)), 0, 1)
			off := (y * S10_PBO_RES + x) * 4
			sc.s10.pbo_pixels[off + 0] = u8(r * 255.0)
			sc.s10.pbo_pixels[off + 1] = u8(g * 255.0)
			sc.s10.pbo_pixels[off + 2] = u8(b * 255.0)
			sc.s10.pbo_pixels[off + 3] = 255
		}
	}
	oregl.buffer_subdata(ctx, sc.s10.pbo_buf, sc.s10.pbo_pixels[:], 0)
	oregl.buffer_copy(ctx, sc.s10.pbo_buf, sc.s10.pbo_stage, 0, 0, len(sc.s10.pbo_pixels))
	oregl.texture_subimage_from_buffer(ctx, sc.s10.pbo_tex, sc.s10.pbo_stage, 0, 0, 0, S10_PBO_RES, S10_PBO_RES)
}

scene10_on_restored :: proc(sc: ^Showcase) {
	if sc.s10.pbo_buf.id != 0 && sc.s10.pbo_stage.id != 0 && sc.s10.pbo_tex.id != 0 {
		scene10_upload_pbo(sc, sc.time)
	}
	if sc.s10.comp_tex.id != 0 {
		oregl.texture_destroy(sc.ctx, sc.s10.comp_tex)
		sc.s10.comp_tex = {}
	}
	tex, kind, ok := build_s10_compressed_texture(sc.ctx)
	if ok {
		sc.s10.comp_tex = tex
		sc.s10.comp_kind = kind
	}
}

scene10_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	sc.s10.msaa_samples = min(i32(4), max(i32(0), ctx.limits.max_samples))
	ok: bool
	sc.s10.msaa_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S10_RES,
		height       = S10_RES,
		color_format = .RGBA8,
		samples      = sc.s10.msaa_samples,
		depth        = true,
	})
	if !ok {
		return false
	}
	sc.s10.resolve_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S10_RES,
		height       = S10_RES,
		color_format = .RGBA8,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}
	sc.s10.alias_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S10_RES,
		height       = S10_RES,
		color_format = .RGBA8,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
		depth        = true,
	})
	if !ok {
		return false
	}

	sc.s10.pbo_buf, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Copy_Read,
		usage  = .Stream_Draw,
		size   = len(sc.s10.pbo_pixels),
	})
	if !ok {
		return false
	}
	sc.s10.pbo_stage, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Pixel_Unpack,
		usage  = .Stream_Copy,
		size   = len(sc.s10.pbo_pixels),
	})
	if !ok {
		return false
	}
	sc.s10.pbo_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = S10_PBO_RES,
		height     = S10_PBO_RES,
		format     = .RGBA8,
		min_filter = .Linear,
		mag_filter = .Linear,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}
	sc.s10.copy_tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = S10_PBO_RES,
		height     = S10_PBO_RES,
		format     = .RGBA8,
		min_filter = .Linear,
		mag_filter = .Linear,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}
	scene10_upload_pbo(sc, 0.0)

	sc.s10.comp_tex, sc.s10.comp_kind, ok = build_s10_compressed_texture(ctx)
	if !ok {
		return false
	}

	sc.s10.cmd_geo, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = S10_GEO_VERT,
		frag  = S10_GEO_FRAG,
		count = 36 * 6,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			cull  = oregl.cull_state(false),
		},
	})
	if !ok {
		return false
	}

	sc.s10.pass_display, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag = S10_DISPLAY_FRAG,
	})
	return ok
}

scene10_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s10.pass_display)
	if sc.s10.cmd_geo.id != 0 { oregl.command_destroy(ctx, sc.s10.cmd_geo) }
	if sc.s10.comp_tex.id != 0 { oregl.texture_destroy(ctx, sc.s10.comp_tex) }
	if sc.s10.copy_tex.id != 0 { oregl.texture_destroy(ctx, sc.s10.copy_tex) }
	if sc.s10.pbo_tex.id != 0 { oregl.texture_destroy(ctx, sc.s10.pbo_tex) }
	if sc.s10.pbo_stage.id != 0 { oregl.buffer_destroy(ctx, sc.s10.pbo_stage) }
	if sc.s10.pbo_buf.id != 0 { oregl.buffer_destroy(ctx, sc.s10.pbo_buf) }
	if sc.s10.alias_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s10.alias_fb) }
	if sc.s10.resolve_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s10.resolve_fb) }
	if sc.s10.msaa_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s10.msaa_fb) }
	sc.s10 = {}
}

scene10_render :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if !sc.params.paused && sc.params.s10_pbo_animate {
		scene10_upload_pbo(sc, sc.time)
	}

	angle := sc.time * sc.params.s10_spin_speed

	if oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer = sc.s10.alias_fb,
		clear_color = [4]f32{0.04, 0.055, 0.095, 1.0},
		debug_label = "alias_1x",
	}) {
		oregl.draw_u(ctx, sc.s10.cmd_geo, {name = "u_angle", value = angle})
		oregl.pass_end(ctx)
	}

	if oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer      = sc.s10.msaa_fb,
		clear_color      = [4]f32{0.04, 0.055, 0.095, 1.0},
		resolve_fbo      = sc.s10.resolve_fb,
		resolve_filter   = .Nearest,
		invalidate_depth = true,
		debug_label      = "msaa_4x_resolve",
	}) {
		oregl.draw_u(ctx, sc.s10.cmd_geo, {name = "u_angle", value = angle})
		oregl.pass_end(ctx)
	}

	oregl.texture_copy_from_framebuffer(
		ctx,
		sc.s10.copy_tex,
		sc.s10.resolve_fb,
		(S10_RES - S10_PBO_RES) / 2,
		(S10_RES - S10_PBO_RES) / 2,
		S10_PBO_RES,
		S10_PBO_RES,
	)

	sc.stats.readback_a = f32(sc.s10.comp_kind)
	sc.stats.readback_b = f32(sc.s10.msaa_samples)

	du := [9]oregl.Uniform_Binding{
		{name = "u_alias", value = oregl.framebuffer_color_texture(ctx, sc.s10.alias_fb, 0)},
		{name = "u_msaa", value = oregl.framebuffer_color_texture(ctx, sc.s10.resolve_fb, 0)},
		{name = "u_pbo", value = sc.s10.pbo_tex},
		{name = "u_comp", value = sc.s10.comp_tex},
		{name = "u_copy", value = sc.s10.copy_tex},
		{name = "u_res", value = [2]f32{f32(sc.width), f32(sc.height)}},
		{name = "u_split", value = sc.params.s10_split},
		{name = "u_zoom", value = sc.params.s10_zoom},
		{name = "u_show_insets", value = sc.params.s10_show_insets ? i32(1) : i32(0)},
	}
	oregl.compute_pass_present(ctx, sc.s10.pass_display, du[:])
}
