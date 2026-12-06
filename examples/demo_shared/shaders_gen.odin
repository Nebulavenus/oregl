package demo_shared

import oregl "../../oregl"

SHDC_SHADER_DIR :: "examples/demo_shared/shaders"

SHDC_VERT_PARTICLE_DRAW :: #load("shaders/particle_draw.vert", string)
SHDC_VERT_PARTICLE_TF :: #load("shaders/particle_tf.vert", string)

SHDC_FRAG_DISPLAY :: #load("shaders/display.frag", string)
SHDC_FRAG_PARTICLE_DRAW :: #load("shaders/particle_draw.frag", string)
SHDC_FRAG_SIM :: #load("shaders/sim.frag", string)
SHDC_FRAG_TEST_ADD :: #load("shaders/test_add.frag", string)

UB_FRAME_PARAMS :: "FrameParams"
FrameParams_UBO :: struct #align(16) {
	u_time: f32,
	u_aspect: f32,
	u_attractor: [2]f32,
}
#assert(size_of(FrameParams_UBO) == 16)
#assert(offset_of(FrameParams_UBO, u_time) == 0)
#assert(offset_of(FrameParams_UBO, u_aspect) == 4)
#assert(offset_of(FrameParams_UBO, u_attractor) == 8)

Sim_Uniforms :: struct {
	u_state: oregl.Texture_Handle,
	u_state_sampler: oregl.Sampler_Handle,
	u_texel: [2]f32,
	u_dt: f32,
}

sim_bindings :: proc(u: Sim_Uniforms) -> [3]oregl.Uniform_Binding {
	return {
		{name = "u_state", value = u.u_state, sampler = u.u_state_sampler},
		{name = "u_texel", value = u.u_texel},
		{name = "u_dt", value = u.u_dt},
	}
}

shdc_watch_sim_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "sim.frag"}
}
shdc_watch_sim_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "sim.frag"}
}
shdc_watch_sim :: proc{shdc_watch_sim_pass, shdc_watch_sim_cmd}

Display_Uniforms :: struct {
	u_field: oregl.Texture_Handle,
	u_field_sampler: oregl.Sampler_Handle,
}

display_bindings :: proc(u: Display_Uniforms) -> [1]oregl.Uniform_Binding {
	return {
		{name = "u_field", value = u.u_field, sampler = u.u_field_sampler},
	}
}

shdc_watch_display_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "display.frag"}
}
shdc_watch_display_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "display.frag"}
}
shdc_watch_display :: proc{shdc_watch_display_pass, shdc_watch_display_cmd}

Test_Add_Uniforms :: struct {
	u_state: oregl.Texture_Handle,
	u_state_sampler: oregl.Sampler_Handle,
	u_delta: f32,
}

test_add_bindings :: proc(u: Test_Add_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "u_state", value = u.u_state, sampler = u.u_state_sampler},
		{name = "u_delta", value = u.u_delta},
	}
}

shdc_watch_test_add_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "test_add.frag"}
}
shdc_watch_test_add_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "test_add.frag"}
}
shdc_watch_test_add :: proc{shdc_watch_test_add_pass, shdc_watch_test_add_cmd}

ATTR_PARTICLE_DRAW_A_QUAD :: i32(0)
ATTR_PARTICLE_DRAW_A_INST_POS :: i32(1)
ATTR_PARTICLE_DRAW_A_INST_VEL :: i32(2)
shdc_watch_particle_draw :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "particle_draw.vert", frag_path = "particle_draw.frag"}
}

Particle_Tf_Uniforms :: struct {
	u_dt: f32,
}

particle_tf_bindings :: proc(u: Particle_Tf_Uniforms) -> [1]oregl.Uniform_Binding {
	return {
		{name = "u_dt", value = u.u_dt},
	}
}

shdc_watch_particle_tf :: proc(tf: ^oregl.TF_Ping_Pong) -> oregl.Shader_Watch_Entry {
	return {tf = tf, vert_path = "particle_tf.vert"}
}

