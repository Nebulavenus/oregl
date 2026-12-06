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

Fluid_Velocity_Uniforms :: struct {
	u_time: f32,
	u_dt: f32,
	u_flags: u32,
	u_init_frame: i32,
	u_impulse_count: u32,
	u_prev_vel: oregl.Texture_Handle,
	u_prev_vel_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

fluid_velocity_bindings :: proc(u: Fluid_Velocity_Uniforms) -> [7]oregl.Uniform_Binding {
	return {
		{name = "u_time", value = u.u_time},
		{name = "u_dt", value = u.u_dt},
		{name = "u_flags", value = u.u_flags},
		{name = "u_init_frame", value = u.u_init_frame},
		{name = "u_impulse_count", value = u.u_impulse_count},
		{name = "u_prev_vel", value = u.u_prev_vel, sampler = u.u_prev_vel_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
}

shdc_watch_fluid_velocity_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "fluid_velocity.frag"}
}
shdc_watch_fluid_velocity_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "fluid_velocity.frag"}
}
shdc_watch_fluid_velocity :: proc{shdc_watch_fluid_velocity_pass, shdc_watch_fluid_velocity_cmd}

Fluid_Project_Uniforms :: struct {
	u_dt: f32,
	u_flags: u32,
	u_init_frame: i32,
	u_vel: oregl.Texture_Handle,
	u_vel_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

fluid_project_bindings :: proc(u: Fluid_Project_Uniforms) -> [5]oregl.Uniform_Binding {
	return {
		{name = "u_dt", value = u.u_dt},
		{name = "u_flags", value = u.u_flags},
		{name = "u_init_frame", value = u.u_init_frame},
		{name = "u_vel", value = u.u_vel, sampler = u.u_vel_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
}

shdc_watch_fluid_project_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "fluid_project.frag"}
}
shdc_watch_fluid_project_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "fluid_project.frag"}
}
shdc_watch_fluid_project :: proc{shdc_watch_fluid_project_pass, shdc_watch_fluid_project_cmd}

Fluid_Density_Uniforms :: struct {
	u_dt: f32,
	u_dissipation: f32,
	u_flags: u32,
	u_init_frame: i32,
	u_impulse_count: u32,
	u_prev_den: oregl.Texture_Handle,
	u_prev_den_sampler: oregl.Sampler_Handle,
	u_vel: oregl.Texture_Handle,
	u_vel_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

fluid_density_bindings :: proc(u: Fluid_Density_Uniforms) -> [8]oregl.Uniform_Binding {
	return {
		{name = "u_dt", value = u.u_dt},
		{name = "u_dissipation", value = u.u_dissipation},
		{name = "u_flags", value = u.u_flags},
		{name = "u_init_frame", value = u.u_init_frame},
		{name = "u_impulse_count", value = u.u_impulse_count},
		{name = "u_prev_den", value = u.u_prev_den, sampler = u.u_prev_den_sampler},
		{name = "u_vel", value = u.u_vel, sampler = u.u_vel_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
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
Sprite_Mrt_Uniforms :: struct {
	u_camera_px: [2]f32,
	u_inv_res: [2]f32,
	u_time: f32,
	u_player_px: [2]f32,
	u_atlas_albedo: oregl.Texture_Handle,
	u_atlas_albedo_sampler: oregl.Sampler_Handle,
	u_atlas_emissive: oregl.Texture_Handle,
	u_atlas_emissive_sampler: oregl.Sampler_Handle,
	u_atlas_normal: oregl.Texture_Handle,
	u_atlas_normal_sampler: oregl.Sampler_Handle,
	u_vel: oregl.Texture_Handle,
	u_vel_sampler: oregl.Sampler_Handle,
}

sprite_mrt_bindings :: proc(u: Sprite_Mrt_Uniforms) -> [8]oregl.Uniform_Binding {
	return {
		{name = "u_camera_px", value = u.u_camera_px},
		{name = "u_inv_res", value = u.u_inv_res},
		{name = "u_time", value = u.u_time},
		{name = "u_player_px", value = u.u_player_px},
		{name = "u_atlas_albedo", value = u.u_atlas_albedo, sampler = u.u_atlas_albedo_sampler},
		{name = "u_atlas_emissive", value = u.u_atlas_emissive, sampler = u.u_atlas_emissive_sampler},
		{name = "u_atlas_normal", value = u.u_atlas_normal, sampler = u.u_atlas_normal_sampler},
		{name = "u_vel", value = u.u_vel, sampler = u.u_vel_sampler},
	}
}

shdc_watch_sprite_mrt :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "sprite_mrt.vert", frag_path = "sprite_mrt.frag"}
}

ATTR_WATER_MASK_A_RECT_UV :: i32(0)
shdc_watch_water_mask :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "water_mask.vert", frag_path = "water_mask.frag"}
}

Shadow_Prep_Uniforms :: struct {
	u_albedo: oregl.Texture_Handle,
	u_albedo_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

shadow_prep_bindings :: proc(u: Shadow_Prep_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_albedo", value = u.u_albedo, sampler = u.u_albedo_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
}

shdc_watch_shadow_prep_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "shadow_prep.frag"}
}
shdc_watch_shadow_prep_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "shadow_prep.frag"}
}
shdc_watch_shadow_prep :: proc{shdc_watch_shadow_prep_pass, shdc_watch_shadow_prep_cmd}

Jfa_Seed_Uniforms :: struct {
	u_include_emissive: i32,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
	u_emissive: oregl.Texture_Handle,
	u_emissive_sampler: oregl.Sampler_Handle,
}

jfa_seed_bindings :: proc(u: Jfa_Seed_Uniforms) -> [3]oregl.Uniform_Binding {
	return {
		{name = "u_include_emissive", value = u.u_include_emissive},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
		{name = "u_emissive", value = u.u_emissive, sampler = u.u_emissive_sampler},
	}
}

shdc_watch_jfa_seed_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_seed.frag"}
}
shdc_watch_jfa_seed_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_seed.frag"}
}
shdc_watch_jfa_seed :: proc{shdc_watch_jfa_seed_pass, shdc_watch_jfa_seed_cmd}

Jfa_Step_Uniforms :: struct {
	u_step_px: i32,
	u_jfa: oregl.Texture_Handle,
	u_jfa_sampler: oregl.Sampler_Handle,
}

jfa_step_bindings :: proc(u: Jfa_Step_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_step_px", value = u.u_step_px},
		{name = "u_jfa", value = u.u_jfa, sampler = u.u_jfa_sampler},
	}
}

shdc_watch_jfa_step_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_step.frag"}
}
shdc_watch_jfa_step_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_step.frag"}
}
shdc_watch_jfa_step :: proc{shdc_watch_jfa_step_pass, shdc_watch_jfa_step_cmd}

Jfa_Sdf_Uniforms :: struct {
	u_jfa: oregl.Texture_Handle,
	u_jfa_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

jfa_sdf_bindings :: proc(u: Jfa_Sdf_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_jfa", value = u.u_jfa, sampler = u.u_jfa_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
}

shdc_watch_jfa_sdf_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "jfa_sdf.frag"}
}
shdc_watch_jfa_sdf_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "jfa_sdf.frag"}
}
shdc_watch_jfa_sdf :: proc{shdc_watch_jfa_sdf_pass, shdc_watch_jfa_sdf_cmd}

Rc_Scene_Uniforms :: struct {
	u_emissive_boost: f32,
	u_bounce_strength: f32,
	u_has_prev_lit: i32,
	u_albedo: oregl.Texture_Handle,
	u_albedo_sampler: oregl.Sampler_Handle,
	u_emissive: oregl.Texture_Handle,
	u_emissive_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
	u_prev_lit: oregl.Texture_Handle,
	u_prev_lit_sampler: oregl.Sampler_Handle,
}

rc_scene_bindings :: proc(u: Rc_Scene_Uniforms) -> [7]oregl.Uniform_Binding {
	return {
		{name = "u_emissive_boost", value = u.u_emissive_boost},
		{name = "u_bounce_strength", value = u.u_bounce_strength},
		{name = "u_has_prev_lit", value = u.u_has_prev_lit},
		{name = "u_albedo", value = u.u_albedo, sampler = u.u_albedo_sampler},
		{name = "u_emissive", value = u.u_emissive, sampler = u.u_emissive_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
		{name = "u_prev_lit", value = u.u_prev_lit, sampler = u.u_prev_lit_sampler},
	}
}

shdc_watch_rc_scene_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "rc_scene.frag"}
}
shdc_watch_rc_scene_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "rc_scene.frag"}
}
shdc_watch_rc_scene :: proc{shdc_watch_rc_scene_pass, shdc_watch_rc_scene_cmd}

Rc_Cascade_Uniforms :: struct {
	u_cascade_idx: u32,
	u_cascade_count: u32,
	u_probe_step: u32,
	u_angle_dim: u32,
	u_t_start: f32,
	u_t_end: f32,
	u_up_t_start: f32,
	u_rc_scene: oregl.Texture_Handle,
	u_rc_scene_sampler: oregl.Sampler_Handle,
	u_sdf: oregl.Texture_Handle,
	u_sdf_sampler: oregl.Sampler_Handle,
	u_upper_cascade: oregl.Texture_Handle,
	u_upper_cascade_sampler: oregl.Sampler_Handle,
}

rc_cascade_bindings :: proc(u: Rc_Cascade_Uniforms) -> [10]oregl.Uniform_Binding {
	return {
		{name = "u_cascade_idx", value = u.u_cascade_idx},
		{name = "u_cascade_count", value = u.u_cascade_count},
		{name = "u_probe_step", value = u.u_probe_step},
		{name = "u_angle_dim", value = u.u_angle_dim},
		{name = "u_t_start", value = u.u_t_start},
		{name = "u_t_end", value = u.u_t_end},
		{name = "u_up_t_start", value = u.u_up_t_start},
		{name = "u_rc_scene", value = u.u_rc_scene, sampler = u.u_rc_scene_sampler},
		{name = "u_sdf", value = u.u_sdf, sampler = u.u_sdf_sampler},
		{name = "u_upper_cascade", value = u.u_upper_cascade, sampler = u.u_upper_cascade_sampler},
	}
}

shdc_watch_rc_cascade_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "rc_cascade.frag"}
}
shdc_watch_rc_cascade_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "rc_cascade.frag"}
}
shdc_watch_rc_cascade :: proc{shdc_watch_rc_cascade_pass, shdc_watch_rc_cascade_cmd}

Rc_Resolve_Uniforms :: struct {
	u_ambient: f32,
	u_flags: u32,
	u_c0: oregl.Texture_Handle,
	u_c0_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
	u_normal: oregl.Texture_Handle,
	u_normal_sampler: oregl.Sampler_Handle,
	u_sdf: oregl.Texture_Handle,
	u_sdf_sampler: oregl.Sampler_Handle,
}

rc_resolve_bindings :: proc(u: Rc_Resolve_Uniforms) -> [6]oregl.Uniform_Binding {
	return {
		{name = "u_ambient", value = u.u_ambient},
		{name = "u_flags", value = u.u_flags},
		{name = "u_c0", value = u.u_c0, sampler = u.u_c0_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
		{name = "u_normal", value = u.u_normal, sampler = u.u_normal_sampler},
		{name = "u_sdf", value = u.u_sdf, sampler = u.u_sdf_sampler},
	}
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
Light_Quad_Uniforms :: struct {
	u_flags: u32,
	u_lighting_mode: u32,
	u_sdf_softness: f32,
	u_generic_softness: f32,
	u_generic_absorption: f32,
	u_generic_step_px: f32,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
	u_normal: oregl.Texture_Handle,
	u_normal_sampler: oregl.Sampler_Handle,
	u_sdf: oregl.Texture_Handle,
	u_sdf_sampler: oregl.Sampler_Handle,
	u_shadow: oregl.Texture_Handle,
	u_shadow_sampler: oregl.Sampler_Handle,
}

light_quad_bindings :: proc(u: Light_Quad_Uniforms) -> [10]oregl.Uniform_Binding {
	return {
		{name = "u_flags", value = u.u_flags},
		{name = "u_lighting_mode", value = u.u_lighting_mode},
		{name = "u_sdf_softness", value = u.u_sdf_softness},
		{name = "u_generic_softness", value = u.u_generic_softness},
		{name = "u_generic_absorption", value = u.u_generic_absorption},
		{name = "u_generic_step_px", value = u.u_generic_step_px},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
		{name = "u_normal", value = u.u_normal, sampler = u.u_normal_sampler},
		{name = "u_sdf", value = u.u_sdf, sampler = u.u_sdf_sampler},
		{name = "u_shadow", value = u.u_shadow, sampler = u.u_shadow_sampler},
	}
}

shdc_watch_light_quad :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "light_quad.vert", frag_path = "light_quad.frag"}
}

Lighting_Resolve_Uniforms :: struct {
	u_flags: u32,
	u_lighting_mode: u32,
	u_sdf_ao_strength: f32,
	u_light_hdr: oregl.Texture_Handle,
	u_light_hdr_sampler: oregl.Sampler_Handle,
	u_smoke: oregl.Texture_Handle,
	u_smoke_sampler: oregl.Sampler_Handle,
	u_sdf: oregl.Texture_Handle,
	u_sdf_sampler: oregl.Sampler_Handle,
}

lighting_resolve_bindings :: proc(u: Lighting_Resolve_Uniforms) -> [6]oregl.Uniform_Binding {
	return {
		{name = "u_flags", value = u.u_flags},
		{name = "u_lighting_mode", value = u.u_lighting_mode},
		{name = "u_sdf_ao_strength", value = u.u_sdf_ao_strength},
		{name = "u_light_hdr", value = u.u_light_hdr, sampler = u.u_light_hdr_sampler},
		{name = "u_smoke", value = u.u_smoke, sampler = u.u_smoke_sampler},
		{name = "u_sdf", value = u.u_sdf, sampler = u.u_sdf_sampler},
	}
}

shdc_watch_lighting_resolve_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "lighting_resolve.frag"}
}
shdc_watch_lighting_resolve_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "lighting_resolve.frag"}
}
shdc_watch_lighting_resolve :: proc{shdc_watch_lighting_resolve_pass, shdc_watch_lighting_resolve_cmd}

Composite_Uniforms :: struct {
	u_eye_pos_uv: [2]f32,
	u_aim_dir: [2]f32,
	u_cone_params: [4]f32,
	u_flags: u32,
	u_albedo: oregl.Texture_Handle,
	u_albedo_sampler: oregl.Sampler_Handle,
	u_light: oregl.Texture_Handle,
	u_light_sampler: oregl.Sampler_Handle,
	u_emissive: oregl.Texture_Handle,
	u_emissive_sampler: oregl.Sampler_Handle,
	u_smoke: oregl.Texture_Handle,
	u_smoke_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
}

composite_bindings :: proc(u: Composite_Uniforms) -> [9]oregl.Uniform_Binding {
	return {
		{name = "u_eye_pos_uv", value = u.u_eye_pos_uv},
		{name = "u_aim_dir", value = u.u_aim_dir},
		{name = "u_cone_params", value = u.u_cone_params},
		{name = "u_flags", value = u.u_flags},
		{name = "u_albedo", value = u.u_albedo, sampler = u.u_albedo_sampler},
		{name = "u_light", value = u.u_light, sampler = u.u_light_sampler},
		{name = "u_emissive", value = u.u_emissive, sampler = u.u_emissive_sampler},
		{name = "u_smoke", value = u.u_smoke, sampler = u.u_smoke_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
	}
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
Water_Pool_Uniforms :: struct {
	u_time: f32,
	u_flags: u32,
	u_scene: oregl.Texture_Handle,
	u_scene_sampler: oregl.Sampler_Handle,
	u_occluder: oregl.Texture_Handle,
	u_occluder_sampler: oregl.Sampler_Handle,
	u_vel: oregl.Texture_Handle,
	u_vel_sampler: oregl.Sampler_Handle,
}

water_pool_bindings :: proc(u: Water_Pool_Uniforms) -> [5]oregl.Uniform_Binding {
	return {
		{name = "u_time", value = u.u_time},
		{name = "u_flags", value = u.u_flags},
		{name = "u_scene", value = u.u_scene, sampler = u.u_scene_sampler},
		{name = "u_occluder", value = u.u_occluder, sampler = u.u_occluder_sampler},
		{name = "u_vel", value = u.u_vel, sampler = u.u_vel_sampler},
	}
}

shdc_watch_water_pool :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "water_pool.vert", frag_path = "water_pool.frag"}
}

Bloom_Extract_Uniforms :: struct {
	u_scene: oregl.Texture_Handle,
	u_scene_sampler: oregl.Sampler_Handle,
	u_emissive: oregl.Texture_Handle,
	u_emissive_sampler: oregl.Sampler_Handle,
}

bloom_extract_bindings :: proc(u: Bloom_Extract_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_scene", value = u.u_scene, sampler = u.u_scene_sampler},
		{name = "u_emissive", value = u.u_emissive, sampler = u.u_emissive_sampler},
	}
}

shdc_watch_bloom_extract_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_extract.frag"}
}
shdc_watch_bloom_extract_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_extract.frag"}
}
shdc_watch_bloom_extract :: proc{shdc_watch_bloom_extract_pass, shdc_watch_bloom_extract_cmd}

Bloom_Blur_Uniforms :: struct {
	u_dir_texel: [2]f32,
	u_src: oregl.Texture_Handle,
	u_src_sampler: oregl.Sampler_Handle,
}

bloom_blur_bindings :: proc(u: Bloom_Blur_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_dir_texel", value = u.u_dir_texel},
		{name = "u_src", value = u.u_src, sampler = u.u_src_sampler},
	}
}

shdc_watch_bloom_blur_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_blur.frag"}
}
shdc_watch_bloom_blur_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_blur.frag"}
}
shdc_watch_bloom_blur :: proc{shdc_watch_bloom_blur_pass, shdc_watch_bloom_blur_cmd}

Bloom_Combine_Uniforms :: struct {
	u_tight: oregl.Texture_Handle,
	u_tight_sampler: oregl.Sampler_Handle,
	u_wide: oregl.Texture_Handle,
	u_wide_sampler: oregl.Sampler_Handle,
}

bloom_combine_bindings :: proc(u: Bloom_Combine_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_tight", value = u.u_tight, sampler = u.u_tight_sampler},
		{name = "u_wide", value = u.u_wide, sampler = u.u_wide_sampler},
	}
}

shdc_watch_bloom_combine_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "bloom_combine.frag"}
}
shdc_watch_bloom_combine_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "bloom_combine.frag"}
}
shdc_watch_bloom_combine :: proc{shdc_watch_bloom_combine_pass, shdc_watch_bloom_combine_cmd}

Present_Crt_Uniforms :: struct {
	u_bloom_strength: f32,
	u_crt_strength: f32,
	u_time: f32,
	u_inspect_pass: u32,
	u_screen_size: [2]f32,
	u_flags: u32,
	u_grain_strength: f32,
	u_main: oregl.Texture_Handle,
	u_main_sampler: oregl.Sampler_Handle,
	u_bloom: oregl.Texture_Handle,
	u_bloom_sampler: oregl.Sampler_Handle,
}

present_crt_bindings :: proc(u: Present_Crt_Uniforms) -> [9]oregl.Uniform_Binding {
	return {
		{name = "u_bloom_strength", value = u.u_bloom_strength},
		{name = "u_crt_strength", value = u.u_crt_strength},
		{name = "u_time", value = u.u_time},
		{name = "u_inspect_pass", value = u.u_inspect_pass},
		{name = "u_screen_size", value = u.u_screen_size},
		{name = "u_flags", value = u.u_flags},
		{name = "u_grain_strength", value = u.u_grain_strength},
		{name = "u_main", value = u.u_main, sampler = u.u_main_sampler},
		{name = "u_bloom", value = u.u_bloom, sampler = u.u_bloom_sampler},
	}
}

shdc_watch_present_crt_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "present_crt.frag"}
}
shdc_watch_present_crt_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "present_crt.frag"}
}
shdc_watch_present_crt :: proc{shdc_watch_present_crt_pass, shdc_watch_present_crt_cmd}

