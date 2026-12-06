package render2d

import oregl "../../oregl"

SHDC_SHADER_DIR :: "examples/render2d/shaders"

SHDC_INC_RENDER2D_COMMON :: #load("shaders/render2d_common.glsl", string)

shdc_register_includes :: proc(ctx: ^oregl.Context) -> bool {
	if !oregl.shader_register_include(ctx, "render2d_common.glsl", SHDC_INC_RENDER2D_COMMON) {
		return false
	}
	return true
}

shdc_unregister_includes :: proc(ctx: ^oregl.Context) {
	oregl.shader_unregister_include(ctx, "render2d_common.glsl")
}

SHDC_VERT_LIGHT_QUAD :: #load("shaders/light_quad.vert", string)
SHDC_VERT_SPRITE_MRT :: #load("shaders/sprite_mrt.vert", string)
SHDC_VERT_WATER_MASK :: #load("shaders/water_mask.vert", string)
SHDC_VERT_WATER_POOL :: #load("shaders/water_pool.vert", string)

SHDC_FRAG_BLOOM_BLUR :: #load("shaders/bloom_blur.frag", string)
SHDC_FRAG_BLOOM_COMBINE :: #load("shaders/bloom_combine.frag", string)
SHDC_FRAG_BLOOM_EXTRACT :: #load("shaders/bloom_extract.frag", string)
SHDC_FRAG_COMPOSITE :: #load("shaders/composite.frag", string)
SHDC_FRAG_FLUID_DENSITY :: #load("shaders/fluid_density.frag", string)
SHDC_FRAG_FLUID_PROJECT :: #load("shaders/fluid_project.frag", string)
SHDC_FRAG_FLUID_VELOCITY :: #load("shaders/fluid_velocity.frag", string)
SHDC_FRAG_JFA_SDF :: #load("shaders/jfa_sdf.frag", string)
SHDC_FRAG_JFA_SEED :: #load("shaders/jfa_seed.frag", string)
SHDC_FRAG_JFA_STEP :: #load("shaders/jfa_step.frag", string)
SHDC_FRAG_LIGHT_QUAD :: #load("shaders/light_quad.frag", string)
SHDC_FRAG_LIGHTING_RESOLVE :: #load("shaders/lighting_resolve.frag", string)
SHDC_FRAG_PRESENT_CRT :: #load("shaders/present_crt.frag", string)
SHDC_FRAG_RC_CASCADE :: #load("shaders/rc_cascade.frag", string)
SHDC_FRAG_RC_RESOLVE :: #load("shaders/rc_resolve.frag", string)
SHDC_FRAG_RC_SCENE :: #load("shaders/rc_scene.frag", string)
SHDC_FRAG_SHADOW_PREP :: #load("shaders/shadow_prep.frag", string)
SHDC_FRAG_SPRITE_MRT :: #load("shaders/sprite_mrt.frag", string)
SHDC_FRAG_WATER_MASK :: #load("shaders/water_mask.frag", string)
SHDC_FRAG_WATER_POOL :: #load("shaders/water_pool.frag", string)

FluidImpulse_Std140 :: struct #align(16) {
	pos_sharp_scale: [4]f32,
	vel_swirl_rad: [4]f32,
	color_pad: [4]f32,
	kind_pad: [4]u32,
}
#assert(size_of(FluidImpulse_Std140) == 64)
#assert(offset_of(FluidImpulse_Std140, pos_sharp_scale) == 0)
#assert(offset_of(FluidImpulse_Std140, vel_swirl_rad) == 16)
#assert(offset_of(FluidImpulse_Std140, color_pad) == 32)
#assert(offset_of(FluidImpulse_Std140, kind_pad) == 48)

UB_FLUID_IMPULSES_BLOCK :: "FluidImpulsesBlock"
FluidImpulsesBlock_UBO :: struct #align(16) {
	u_impulses: [64]FluidImpulse_Std140,
}
#assert(size_of(FluidImpulsesBlock_UBO) == 4096)
#assert(offset_of(FluidImpulsesBlock_UBO, u_impulses) == 0)

U_FLUID_VELOCITY_U_TIME :: "u_time"
U_FLUID_VELOCITY_U_DT :: "u_dt"
U_FLUID_VELOCITY_U_FLAGS :: "u_flags"
U_FLUID_VELOCITY_U_INIT_FRAME :: "u_init_frame"
U_FLUID_VELOCITY_U_IMPULSE_COUNT :: "u_impulse_count"
U_FLUID_VELOCITY_U_PREV_VEL :: "u_prev_vel"
U_FLUID_VELOCITY_U_OCCLUDER :: "u_occluder"
Fluid_Velocity_Uniforms :: struct {
	u_time: Maybe(f32),
	u_dt: Maybe(f32),
	u_flags: Maybe(u32),
	u_init_frame: Maybe(i32),
	u_impulse_count: Maybe(u32),
	u_prev_vel: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

fluid_velocity_bindings :: proc(u: Fluid_Velocity_Uniforms) -> [7]oregl.Uniform_Binding {
	out: [7]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_time.?; ok {
		out[n] = {name = "u_time", value = v}
		n += 1
	}
	if v, ok := u.u_dt.?; ok {
		out[n] = {name = "u_dt", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_init_frame.?; ok {
		out[n] = {name = "u_init_frame", value = v}
		n += 1
	}
	if v, ok := u.u_impulse_count.?; ok {
		out[n] = {name = "u_impulse_count", value = v}
		n += 1
	}
	if v, ok := u.u_prev_vel.?; ok {
		out[n] = oregl.uniform_sampler("u_prev_vel", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_fluid_velocity_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "fluid_velocity.frag"}
}
shdc_watch_fluid_velocity_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "fluid_velocity.frag"}
}
shdc_watch_fluid_velocity :: proc{shdc_watch_fluid_velocity_pass, shdc_watch_fluid_velocity_cmd}

U_FLUID_PROJECT_U_DT :: "u_dt"
U_FLUID_PROJECT_U_FLAGS :: "u_flags"
U_FLUID_PROJECT_U_INIT_FRAME :: "u_init_frame"
U_FLUID_PROJECT_U_VEL :: "u_vel"
U_FLUID_PROJECT_U_OCCLUDER :: "u_occluder"
Fluid_Project_Uniforms :: struct {
	u_dt: Maybe(f32),
	u_flags: Maybe(u32),
	u_init_frame: Maybe(i32),
	u_vel: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

fluid_project_bindings :: proc(u: Fluid_Project_Uniforms) -> [5]oregl.Uniform_Binding {
	out: [5]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_dt.?; ok {
		out[n] = {name = "u_dt", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_init_frame.?; ok {
		out[n] = {name = "u_init_frame", value = v}
		n += 1
	}
	if v, ok := u.u_vel.?; ok {
		out[n] = oregl.uniform_sampler("u_vel", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_fluid_project_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "fluid_project.frag"}
}
shdc_watch_fluid_project_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "fluid_project.frag"}
}
shdc_watch_fluid_project :: proc{shdc_watch_fluid_project_pass, shdc_watch_fluid_project_cmd}

U_FLUID_DENSITY_U_DT :: "u_dt"
U_FLUID_DENSITY_U_DISSIPATION :: "u_dissipation"
U_FLUID_DENSITY_U_FLAGS :: "u_flags"
U_FLUID_DENSITY_U_INIT_FRAME :: "u_init_frame"
U_FLUID_DENSITY_U_IMPULSE_COUNT :: "u_impulse_count"
U_FLUID_DENSITY_U_PREV_DEN :: "u_prev_den"
U_FLUID_DENSITY_U_VEL :: "u_vel"
U_FLUID_DENSITY_U_OCCLUDER :: "u_occluder"
Fluid_Density_Uniforms :: struct {
	u_dt: Maybe(f32),
	u_dissipation: Maybe(f32),
	u_flags: Maybe(u32),
	u_init_frame: Maybe(i32),
	u_impulse_count: Maybe(u32),
	u_prev_den: Maybe(oregl.Sampled_Texture),
	u_vel: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

fluid_density_bindings :: proc(u: Fluid_Density_Uniforms) -> [8]oregl.Uniform_Binding {
	out: [8]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_dt.?; ok {
		out[n] = {name = "u_dt", value = v}
		n += 1
	}
	if v, ok := u.u_dissipation.?; ok {
		out[n] = {name = "u_dissipation", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_init_frame.?; ok {
		out[n] = {name = "u_init_frame", value = v}
		n += 1
	}
	if v, ok := u.u_impulse_count.?; ok {
		out[n] = {name = "u_impulse_count", value = v}
		n += 1
	}
	if v, ok := u.u_prev_den.?; ok {
		out[n] = oregl.uniform_sampler("u_prev_den", v)
		n += 1
	}
	if v, ok := u.u_vel.?; ok {
		out[n] = oregl.uniform_sampler("u_vel", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_fluid_density_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "fluid_density.frag"}
}
shdc_watch_fluid_density_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "fluid_density.frag"}
}
shdc_watch_fluid_density :: proc{shdc_watch_fluid_density_pass, shdc_watch_fluid_density_cmd}

ATTR_SPRITE_MRT_A_POS_SIZE :: i32(0)
ATTR_SPRITE_MRT_A_UV_RECT :: i32(1)
ATTR_SPRITE_MRT_A_TINT :: i32(2)
ATTR_SPRITE_MRT_A_EMISSIVE :: i32(3)
ATTR_SPRITE_MRT_A_ROT_PIVOT :: i32(4)
ATTR_SPRITE_MRT_A_META :: i32(5)
U_SPRITE_MRT_U_CAMERA_PX :: "u_camera_px"
U_SPRITE_MRT_U_INV_RES :: "u_inv_res"
U_SPRITE_MRT_U_TIME :: "u_time"
U_SPRITE_MRT_U_PLAYER_PX :: "u_player_px"
U_SPRITE_MRT_U_ATLAS_ALBEDO :: "u_atlas_albedo"
U_SPRITE_MRT_U_ATLAS_EMISSIVE :: "u_atlas_emissive"
U_SPRITE_MRT_U_ATLAS_NORMAL :: "u_atlas_normal"
U_SPRITE_MRT_U_VEL :: "u_vel"
Sprite_Mrt_Uniforms :: struct {
	u_camera_px: Maybe([2]f32),
	u_inv_res: Maybe([2]f32),
	u_time: Maybe(f32),
	u_player_px: Maybe([2]f32),
	u_atlas_albedo: Maybe(oregl.Sampled_Texture),
	u_atlas_emissive: Maybe(oregl.Sampled_Texture),
	u_atlas_normal: Maybe(oregl.Sampled_Texture),
	u_vel: Maybe(oregl.Sampled_Texture),
}

sprite_mrt_bindings :: proc(u: Sprite_Mrt_Uniforms) -> [8]oregl.Uniform_Binding {
	out: [8]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_camera_px.?; ok {
		out[n] = {name = "u_camera_px", value = v}
		n += 1
	}
	if v, ok := u.u_inv_res.?; ok {
		out[n] = {name = "u_inv_res", value = v}
		n += 1
	}
	if v, ok := u.u_time.?; ok {
		out[n] = {name = "u_time", value = v}
		n += 1
	}
	if v, ok := u.u_player_px.?; ok {
		out[n] = {name = "u_player_px", value = v}
		n += 1
	}
	if v, ok := u.u_atlas_albedo.?; ok {
		out[n] = oregl.uniform_sampler("u_atlas_albedo", v)
		n += 1
	}
	if v, ok := u.u_atlas_emissive.?; ok {
		out[n] = oregl.uniform_sampler("u_atlas_emissive", v)
		n += 1
	}
	if v, ok := u.u_atlas_normal.?; ok {
		out[n] = oregl.uniform_sampler("u_atlas_normal", v)
		n += 1
	}
	if v, ok := u.u_vel.?; ok {
		out[n] = oregl.uniform_sampler("u_vel", v)
		n += 1
	}
	return out
}

shdc_watch_sprite_mrt_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "sprite_mrt.vert", frag_path = "sprite_mrt.frag"}
}
shdc_watch_sprite_mrt_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "sprite_mrt.vert", frag_path = "sprite_mrt.frag"}
}
shdc_watch_sprite_mrt :: proc{shdc_watch_sprite_mrt_cmd, shdc_watch_sprite_mrt_scatter}

ATTR_WATER_MASK_A_RECT_UV :: i32(0)
shdc_watch_water_mask_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "water_mask.vert", frag_path = "water_mask.frag"}
}
shdc_watch_water_mask_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "water_mask.vert", frag_path = "water_mask.frag"}
}
shdc_watch_water_mask :: proc{shdc_watch_water_mask_cmd, shdc_watch_water_mask_scatter}

U_SHADOW_PREP_U_ALBEDO :: "u_albedo"
U_SHADOW_PREP_U_OCCLUDER :: "u_occluder"
Shadow_Prep_Uniforms :: struct {
	u_albedo: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

shadow_prep_bindings :: proc(u: Shadow_Prep_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_albedo.?; ok {
		out[n] = oregl.uniform_sampler("u_albedo", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_shadow_prep_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "shadow_prep.frag"}
}
shdc_watch_shadow_prep_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "shadow_prep.frag"}
}
shdc_watch_shadow_prep :: proc{shdc_watch_shadow_prep_pass, shdc_watch_shadow_prep_cmd}

U_JFA_SEED_U_INCLUDE_EMISSIVE :: "u_include_emissive"
U_JFA_SEED_U_OCCLUDER :: "u_occluder"
U_JFA_SEED_U_EMISSIVE :: "u_emissive"
Jfa_Seed_Uniforms :: struct {
	u_include_emissive: Maybe(i32),
	u_occluder: Maybe(oregl.Sampled_Texture),
	u_emissive: Maybe(oregl.Sampled_Texture),
}

jfa_seed_bindings :: proc(u: Jfa_Seed_Uniforms) -> [3]oregl.Uniform_Binding {
	out: [3]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_include_emissive.?; ok {
		out[n] = {name = "u_include_emissive", value = v}
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	if v, ok := u.u_emissive.?; ok {
		out[n] = oregl.uniform_sampler("u_emissive", v)
		n += 1
	}
	return out
}

shdc_watch_jfa_seed_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_seed.frag"}
}
shdc_watch_jfa_seed_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_seed.frag"}
}
shdc_watch_jfa_seed :: proc{shdc_watch_jfa_seed_pass, shdc_watch_jfa_seed_cmd}

U_JFA_STEP_U_STEP_PX :: "u_step_px"
U_JFA_STEP_U_JFA :: "u_jfa"
Jfa_Step_Uniforms :: struct {
	u_step_px: Maybe(i32),
	u_jfa: Maybe(oregl.Sampled_Texture),
}

jfa_step_bindings :: proc(u: Jfa_Step_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_step_px.?; ok {
		out[n] = {name = "u_step_px", value = v}
		n += 1
	}
	if v, ok := u.u_jfa.?; ok {
		out[n] = oregl.uniform_sampler("u_jfa", v)
		n += 1
	}
	return out
}

shdc_watch_jfa_step_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_step.frag"}
}
shdc_watch_jfa_step_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_step.frag"}
}
shdc_watch_jfa_step :: proc{shdc_watch_jfa_step_pass, shdc_watch_jfa_step_cmd}

U_JFA_SDF_U_JFA :: "u_jfa"
U_JFA_SDF_U_OCCLUDER :: "u_occluder"
Jfa_Sdf_Uniforms :: struct {
	u_jfa: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

jfa_sdf_bindings :: proc(u: Jfa_Sdf_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_jfa.?; ok {
		out[n] = oregl.uniform_sampler("u_jfa", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_jfa_sdf_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_sdf.frag"}
}
shdc_watch_jfa_sdf_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_sdf.frag"}
}
shdc_watch_jfa_sdf :: proc{shdc_watch_jfa_sdf_pass, shdc_watch_jfa_sdf_cmd}

U_RC_SCENE_U_EMISSIVE_BOOST :: "u_emissive_boost"
U_RC_SCENE_U_BOUNCE_STRENGTH :: "u_bounce_strength"
U_RC_SCENE_U_HAS_PREV_LIT :: "u_has_prev_lit"
U_RC_SCENE_U_ALBEDO :: "u_albedo"
U_RC_SCENE_U_EMISSIVE :: "u_emissive"
U_RC_SCENE_U_OCCLUDER :: "u_occluder"
U_RC_SCENE_U_PREV_LIT :: "u_prev_lit"
Rc_Scene_Uniforms :: struct {
	u_emissive_boost: Maybe(f32),
	u_bounce_strength: Maybe(f32),
	u_has_prev_lit: Maybe(i32),
	u_albedo: Maybe(oregl.Sampled_Texture),
	u_emissive: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
	u_prev_lit: Maybe(oregl.Sampled_Texture),
}

rc_scene_bindings :: proc(u: Rc_Scene_Uniforms) -> [7]oregl.Uniform_Binding {
	out: [7]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_emissive_boost.?; ok {
		out[n] = {name = "u_emissive_boost", value = v}
		n += 1
	}
	if v, ok := u.u_bounce_strength.?; ok {
		out[n] = {name = "u_bounce_strength", value = v}
		n += 1
	}
	if v, ok := u.u_has_prev_lit.?; ok {
		out[n] = {name = "u_has_prev_lit", value = v}
		n += 1
	}
	if v, ok := u.u_albedo.?; ok {
		out[n] = oregl.uniform_sampler("u_albedo", v)
		n += 1
	}
	if v, ok := u.u_emissive.?; ok {
		out[n] = oregl.uniform_sampler("u_emissive", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	if v, ok := u.u_prev_lit.?; ok {
		out[n] = oregl.uniform_sampler("u_prev_lit", v)
		n += 1
	}
	return out
}

shdc_watch_rc_scene_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "rc_scene.frag"}
}
shdc_watch_rc_scene_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "rc_scene.frag"}
}
shdc_watch_rc_scene :: proc{shdc_watch_rc_scene_pass, shdc_watch_rc_scene_cmd}

U_RC_CASCADE_U_CASCADE_IDX :: "u_cascade_idx"
U_RC_CASCADE_U_CASCADE_COUNT :: "u_cascade_count"
U_RC_CASCADE_U_PROBE_STEP :: "u_probe_step"
U_RC_CASCADE_U_ANGLE_DIM :: "u_angle_dim"
U_RC_CASCADE_U_RC_QUALITY :: "u_rc_quality"
U_RC_CASCADE_U_T_START :: "u_t_start"
U_RC_CASCADE_U_T_END :: "u_t_end"
U_RC_CASCADE_U_UP_T_START :: "u_up_t_start"
U_RC_CASCADE_U_RC_SCENE :: "u_rc_scene"
U_RC_CASCADE_U_SDF :: "u_sdf"
U_RC_CASCADE_U_UPPER_CASCADE :: "u_upper_cascade"
Rc_Cascade_Uniforms :: struct {
	u_cascade_idx: Maybe(u32),
	u_cascade_count: Maybe(u32),
	u_probe_step: Maybe(u32),
	u_angle_dim: Maybe(u32),
	u_rc_quality: Maybe(u32),
	u_t_start: Maybe(f32),
	u_t_end: Maybe(f32),
	u_up_t_start: Maybe(f32),
	u_rc_scene: Maybe(oregl.Sampled_Texture),
	u_sdf: Maybe(oregl.Sampled_Texture),
	u_upper_cascade: Maybe(oregl.Sampled_Texture),
}

rc_cascade_bindings :: proc(u: Rc_Cascade_Uniforms) -> [11]oregl.Uniform_Binding {
	out: [11]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_cascade_idx.?; ok {
		out[n] = {name = "u_cascade_idx", value = v}
		n += 1
	}
	if v, ok := u.u_cascade_count.?; ok {
		out[n] = {name = "u_cascade_count", value = v}
		n += 1
	}
	if v, ok := u.u_probe_step.?; ok {
		out[n] = {name = "u_probe_step", value = v}
		n += 1
	}
	if v, ok := u.u_angle_dim.?; ok {
		out[n] = {name = "u_angle_dim", value = v}
		n += 1
	}
	if v, ok := u.u_rc_quality.?; ok {
		out[n] = {name = "u_rc_quality", value = v}
		n += 1
	}
	if v, ok := u.u_t_start.?; ok {
		out[n] = {name = "u_t_start", value = v}
		n += 1
	}
	if v, ok := u.u_t_end.?; ok {
		out[n] = {name = "u_t_end", value = v}
		n += 1
	}
	if v, ok := u.u_up_t_start.?; ok {
		out[n] = {name = "u_up_t_start", value = v}
		n += 1
	}
	if v, ok := u.u_rc_scene.?; ok {
		out[n] = oregl.uniform_sampler("u_rc_scene", v)
		n += 1
	}
	if v, ok := u.u_sdf.?; ok {
		out[n] = oregl.uniform_sampler("u_sdf", v)
		n += 1
	}
	if v, ok := u.u_upper_cascade.?; ok {
		out[n] = oregl.uniform_sampler("u_upper_cascade", v)
		n += 1
	}
	return out
}

shdc_watch_rc_cascade_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "rc_cascade.frag"}
}
shdc_watch_rc_cascade_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "rc_cascade.frag"}
}
shdc_watch_rc_cascade :: proc{shdc_watch_rc_cascade_pass, shdc_watch_rc_cascade_cmd}

U_RC_RESOLVE_U_AMBIENT :: "u_ambient"
U_RC_RESOLVE_U_FLAGS :: "u_flags"
U_RC_RESOLVE_U_C0 :: "u_c0"
U_RC_RESOLVE_U_OCCLUDER :: "u_occluder"
U_RC_RESOLVE_U_NORMAL :: "u_normal"
U_RC_RESOLVE_U_SDF :: "u_sdf"
Rc_Resolve_Uniforms :: struct {
	u_ambient: Maybe(f32),
	u_flags: Maybe(u32),
	u_c0: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
	u_normal: Maybe(oregl.Sampled_Texture),
	u_sdf: Maybe(oregl.Sampled_Texture),
}

rc_resolve_bindings :: proc(u: Rc_Resolve_Uniforms) -> [6]oregl.Uniform_Binding {
	out: [6]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_ambient.?; ok {
		out[n] = {name = "u_ambient", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_c0.?; ok {
		out[n] = oregl.uniform_sampler("u_c0", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	if v, ok := u.u_normal.?; ok {
		out[n] = oregl.uniform_sampler("u_normal", v)
		n += 1
	}
	if v, ok := u.u_sdf.?; ok {
		out[n] = oregl.uniform_sampler("u_sdf", v)
		n += 1
	}
	return out
}

shdc_watch_rc_resolve_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "rc_resolve.frag"}
}
shdc_watch_rc_resolve_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "rc_resolve.frag"}
}
shdc_watch_rc_resolve :: proc{shdc_watch_rc_resolve_pass, shdc_watch_rc_resolve_cmd}

ATTR_LIGHT_QUAD_A_POS_RAD_INT :: i32(0)
ATTR_LIGHT_QUAD_A_COLOR_EXP :: i32(1)
ATTR_LIGHT_QUAD_A_SHAPE_PARAMS :: i32(2)
ATTR_LIGHT_QUAD_A_SOFT_SPEC :: i32(3)
ATTR_LIGHT_QUAD_A_FLAGS_KIND :: i32(4)
U_LIGHT_QUAD_U_FLAGS :: "u_flags"
U_LIGHT_QUAD_U_LIGHTING_MODE :: "u_lighting_mode"
U_LIGHT_QUAD_U_SDF_SOFTNESS :: "u_sdf_softness"
U_LIGHT_QUAD_U_GENERIC_SOFTNESS :: "u_generic_softness"
U_LIGHT_QUAD_U_GENERIC_ABSORPTION :: "u_generic_absorption"
U_LIGHT_QUAD_U_GENERIC_STEP_PX :: "u_generic_step_px"
U_LIGHT_QUAD_U_OCCLUDER :: "u_occluder"
U_LIGHT_QUAD_U_NORMAL :: "u_normal"
U_LIGHT_QUAD_U_SDF :: "u_sdf"
U_LIGHT_QUAD_U_SHADOW :: "u_shadow"
Light_Quad_Uniforms :: struct {
	u_flags: Maybe(u32),
	u_lighting_mode: Maybe(u32),
	u_sdf_softness: Maybe(f32),
	u_generic_softness: Maybe(f32),
	u_generic_absorption: Maybe(f32),
	u_generic_step_px: Maybe(f32),
	u_occluder: Maybe(oregl.Sampled_Texture),
	u_normal: Maybe(oregl.Sampled_Texture),
	u_sdf: Maybe(oregl.Sampled_Texture),
	u_shadow: Maybe(oregl.Sampled_Texture),
}

light_quad_bindings :: proc(u: Light_Quad_Uniforms) -> [10]oregl.Uniform_Binding {
	out: [10]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_lighting_mode.?; ok {
		out[n] = {name = "u_lighting_mode", value = v}
		n += 1
	}
	if v, ok := u.u_sdf_softness.?; ok {
		out[n] = {name = "u_sdf_softness", value = v}
		n += 1
	}
	if v, ok := u.u_generic_softness.?; ok {
		out[n] = {name = "u_generic_softness", value = v}
		n += 1
	}
	if v, ok := u.u_generic_absorption.?; ok {
		out[n] = {name = "u_generic_absorption", value = v}
		n += 1
	}
	if v, ok := u.u_generic_step_px.?; ok {
		out[n] = {name = "u_generic_step_px", value = v}
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	if v, ok := u.u_normal.?; ok {
		out[n] = oregl.uniform_sampler("u_normal", v)
		n += 1
	}
	if v, ok := u.u_sdf.?; ok {
		out[n] = oregl.uniform_sampler("u_sdf", v)
		n += 1
	}
	if v, ok := u.u_shadow.?; ok {
		out[n] = oregl.uniform_sampler("u_shadow", v)
		n += 1
	}
	return out
}

shdc_watch_light_quad_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "light_quad.vert", frag_path = "light_quad.frag"}
}
shdc_watch_light_quad_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "light_quad.vert", frag_path = "light_quad.frag"}
}
shdc_watch_light_quad :: proc{shdc_watch_light_quad_cmd, shdc_watch_light_quad_scatter}

U_LIGHTING_RESOLVE_U_FLAGS :: "u_flags"
U_LIGHTING_RESOLVE_U_LIGHTING_MODE :: "u_lighting_mode"
U_LIGHTING_RESOLVE_U_SDF_AO_STRENGTH :: "u_sdf_ao_strength"
U_LIGHTING_RESOLVE_U_LIGHT_HDR :: "u_light_hdr"
U_LIGHTING_RESOLVE_U_SMOKE :: "u_smoke"
U_LIGHTING_RESOLVE_U_SDF :: "u_sdf"
Lighting_Resolve_Uniforms :: struct {
	u_flags: Maybe(u32),
	u_lighting_mode: Maybe(u32),
	u_sdf_ao_strength: Maybe(f32),
	u_light_hdr: Maybe(oregl.Sampled_Texture),
	u_smoke: Maybe(oregl.Sampled_Texture),
	u_sdf: Maybe(oregl.Sampled_Texture),
}

lighting_resolve_bindings :: proc(u: Lighting_Resolve_Uniforms) -> [6]oregl.Uniform_Binding {
	out: [6]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_lighting_mode.?; ok {
		out[n] = {name = "u_lighting_mode", value = v}
		n += 1
	}
	if v, ok := u.u_sdf_ao_strength.?; ok {
		out[n] = {name = "u_sdf_ao_strength", value = v}
		n += 1
	}
	if v, ok := u.u_light_hdr.?; ok {
		out[n] = oregl.uniform_sampler("u_light_hdr", v)
		n += 1
	}
	if v, ok := u.u_smoke.?; ok {
		out[n] = oregl.uniform_sampler("u_smoke", v)
		n += 1
	}
	if v, ok := u.u_sdf.?; ok {
		out[n] = oregl.uniform_sampler("u_sdf", v)
		n += 1
	}
	return out
}

shdc_watch_lighting_resolve_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "lighting_resolve.frag"}
}
shdc_watch_lighting_resolve_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "lighting_resolve.frag"}
}
shdc_watch_lighting_resolve :: proc{shdc_watch_lighting_resolve_pass, shdc_watch_lighting_resolve_cmd}

U_COMPOSITE_U_EYE_POS_UV :: "u_eye_pos_uv"
U_COMPOSITE_U_AIM_DIR :: "u_aim_dir"
U_COMPOSITE_U_CONE_PARAMS :: "u_cone_params"
U_COMPOSITE_U_FLAGS :: "u_flags"
U_COMPOSITE_U_ALBEDO :: "u_albedo"
U_COMPOSITE_U_LIGHT :: "u_light"
U_COMPOSITE_U_EMISSIVE :: "u_emissive"
U_COMPOSITE_U_SMOKE :: "u_smoke"
U_COMPOSITE_U_OCCLUDER :: "u_occluder"
Composite_Uniforms :: struct {
	u_eye_pos_uv: Maybe([2]f32),
	u_aim_dir: Maybe([2]f32),
	u_cone_params: Maybe([4]f32),
	u_flags: Maybe(u32),
	u_albedo: Maybe(oregl.Sampled_Texture),
	u_light: Maybe(oregl.Sampled_Texture),
	u_emissive: Maybe(oregl.Sampled_Texture),
	u_smoke: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
}

composite_bindings :: proc(u: Composite_Uniforms) -> [9]oregl.Uniform_Binding {
	out: [9]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_eye_pos_uv.?; ok {
		out[n] = {name = "u_eye_pos_uv", value = v}
		n += 1
	}
	if v, ok := u.u_aim_dir.?; ok {
		out[n] = {name = "u_aim_dir", value = v}
		n += 1
	}
	if v, ok := u.u_cone_params.?; ok {
		out[n] = {name = "u_cone_params", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_albedo.?; ok {
		out[n] = oregl.uniform_sampler("u_albedo", v)
		n += 1
	}
	if v, ok := u.u_light.?; ok {
		out[n] = oregl.uniform_sampler("u_light", v)
		n += 1
	}
	if v, ok := u.u_emissive.?; ok {
		out[n] = oregl.uniform_sampler("u_emissive", v)
		n += 1
	}
	if v, ok := u.u_smoke.?; ok {
		out[n] = oregl.uniform_sampler("u_smoke", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	return out
}

shdc_watch_composite_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "composite.frag"}
}
shdc_watch_composite_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "composite.frag"}
}
shdc_watch_composite :: proc{shdc_watch_composite_pass, shdc_watch_composite_cmd}

ATTR_WATER_POOL_A_RECT_UV :: i32(0)
ATTR_WATER_POOL_A_TINT_REFL :: i32(1)
ATTR_WATER_POOL_A_PARAMS :: i32(2)
U_WATER_POOL_U_TIME :: "u_time"
U_WATER_POOL_U_FLAGS :: "u_flags"
U_WATER_POOL_U_SCENE :: "u_scene"
U_WATER_POOL_U_OCCLUDER :: "u_occluder"
U_WATER_POOL_U_VEL :: "u_vel"
Water_Pool_Uniforms :: struct {
	u_time: Maybe(f32),
	u_flags: Maybe(u32),
	u_scene: Maybe(oregl.Sampled_Texture),
	u_occluder: Maybe(oregl.Sampled_Texture),
	u_vel: Maybe(oregl.Sampled_Texture),
}

water_pool_bindings :: proc(u: Water_Pool_Uniforms) -> [5]oregl.Uniform_Binding {
	out: [5]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_time.?; ok {
		out[n] = {name = "u_time", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_scene.?; ok {
		out[n] = oregl.uniform_sampler("u_scene", v)
		n += 1
	}
	if v, ok := u.u_occluder.?; ok {
		out[n] = oregl.uniform_sampler("u_occluder", v)
		n += 1
	}
	if v, ok := u.u_vel.?; ok {
		out[n] = oregl.uniform_sampler("u_vel", v)
		n += 1
	}
	return out
}

shdc_watch_water_pool_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "water_pool.vert", frag_path = "water_pool.frag"}
}
shdc_watch_water_pool_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "water_pool.vert", frag_path = "water_pool.frag"}
}
shdc_watch_water_pool :: proc{shdc_watch_water_pool_cmd, shdc_watch_water_pool_scatter}

U_BLOOM_EXTRACT_U_SCENE :: "u_scene"
U_BLOOM_EXTRACT_U_EMISSIVE :: "u_emissive"
Bloom_Extract_Uniforms :: struct {
	u_scene: Maybe(oregl.Sampled_Texture),
	u_emissive: Maybe(oregl.Sampled_Texture),
}

bloom_extract_bindings :: proc(u: Bloom_Extract_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_scene.?; ok {
		out[n] = oregl.uniform_sampler("u_scene", v)
		n += 1
	}
	if v, ok := u.u_emissive.?; ok {
		out[n] = oregl.uniform_sampler("u_emissive", v)
		n += 1
	}
	return out
}

shdc_watch_bloom_extract_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_extract.frag"}
}
shdc_watch_bloom_extract_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_extract.frag"}
}
shdc_watch_bloom_extract :: proc{shdc_watch_bloom_extract_pass, shdc_watch_bloom_extract_cmd}

U_BLOOM_BLUR_U_DIR_TEXEL :: "u_dir_texel"
U_BLOOM_BLUR_U_SRC :: "u_src"
Bloom_Blur_Uniforms :: struct {
	u_dir_texel: Maybe([2]f32),
	u_src: Maybe(oregl.Sampled_Texture),
}

bloom_blur_bindings :: proc(u: Bloom_Blur_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_dir_texel.?; ok {
		out[n] = {name = "u_dir_texel", value = v}
		n += 1
	}
	if v, ok := u.u_src.?; ok {
		out[n] = oregl.uniform_sampler("u_src", v)
		n += 1
	}
	return out
}

shdc_watch_bloom_blur_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_blur.frag"}
}
shdc_watch_bloom_blur_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_blur.frag"}
}
shdc_watch_bloom_blur :: proc{shdc_watch_bloom_blur_pass, shdc_watch_bloom_blur_cmd}

U_BLOOM_COMBINE_U_TIGHT :: "u_tight"
U_BLOOM_COMBINE_U_WIDE :: "u_wide"
Bloom_Combine_Uniforms :: struct {
	u_tight: Maybe(oregl.Sampled_Texture),
	u_wide: Maybe(oregl.Sampled_Texture),
}

bloom_combine_bindings :: proc(u: Bloom_Combine_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_tight.?; ok {
		out[n] = oregl.uniform_sampler("u_tight", v)
		n += 1
	}
	if v, ok := u.u_wide.?; ok {
		out[n] = oregl.uniform_sampler("u_wide", v)
		n += 1
	}
	return out
}

shdc_watch_bloom_combine_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_combine.frag"}
}
shdc_watch_bloom_combine_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_combine.frag"}
}
shdc_watch_bloom_combine :: proc{shdc_watch_bloom_combine_pass, shdc_watch_bloom_combine_cmd}

U_PRESENT_CRT_U_BLOOM_STRENGTH :: "u_bloom_strength"
U_PRESENT_CRT_U_CRT_STRENGTH :: "u_crt_strength"
U_PRESENT_CRT_U_TIME :: "u_time"
U_PRESENT_CRT_U_INSPECT_PASS :: "u_inspect_pass"
U_PRESENT_CRT_U_SCREEN_SIZE :: "u_screen_size"
U_PRESENT_CRT_U_FLAGS :: "u_flags"
U_PRESENT_CRT_U_GRAIN_STRENGTH :: "u_grain_strength"
U_PRESENT_CRT_U_MAIN :: "u_main"
U_PRESENT_CRT_U_BLOOM :: "u_bloom"
Present_Crt_Uniforms :: struct {
	u_bloom_strength: Maybe(f32),
	u_crt_strength: Maybe(f32),
	u_time: Maybe(f32),
	u_inspect_pass: Maybe(u32),
	u_screen_size: Maybe([2]f32),
	u_flags: Maybe(u32),
	u_grain_strength: Maybe(f32),
	u_main: Maybe(oregl.Sampled_Texture),
	u_bloom: Maybe(oregl.Sampled_Texture),
}

present_crt_bindings :: proc(u: Present_Crt_Uniforms) -> [9]oregl.Uniform_Binding {
	out: [9]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_bloom_strength.?; ok {
		out[n] = {name = "u_bloom_strength", value = v}
		n += 1
	}
	if v, ok := u.u_crt_strength.?; ok {
		out[n] = {name = "u_crt_strength", value = v}
		n += 1
	}
	if v, ok := u.u_time.?; ok {
		out[n] = {name = "u_time", value = v}
		n += 1
	}
	if v, ok := u.u_inspect_pass.?; ok {
		out[n] = {name = "u_inspect_pass", value = v}
		n += 1
	}
	if v, ok := u.u_screen_size.?; ok {
		out[n] = {name = "u_screen_size", value = v}
		n += 1
	}
	if v, ok := u.u_flags.?; ok {
		out[n] = {name = "u_flags", value = v}
		n += 1
	}
	if v, ok := u.u_grain_strength.?; ok {
		out[n] = {name = "u_grain_strength", value = v}
		n += 1
	}
	if v, ok := u.u_main.?; ok {
		out[n] = oregl.uniform_sampler("u_main", v)
		n += 1
	}
	if v, ok := u.u_bloom.?; ok {
		out[n] = oregl.uniform_sampler("u_bloom", v)
		n += 1
	}
	return out
}

shdc_watch_present_crt_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "present_crt.frag"}
}
shdc_watch_present_crt_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "present_crt.frag"}
}
shdc_watch_present_crt :: proc{shdc_watch_present_crt_pass, shdc_watch_present_crt_cmd}

