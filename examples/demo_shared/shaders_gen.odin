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

U_SIM_U_STATE :: "u_state"
U_SIM_U_TEXEL :: "u_texel"
U_SIM_U_DT :: "u_dt"
Sim_Uniforms :: struct {
	u_state: Maybe(oregl.Sampled_Texture),
	u_texel: Maybe([2]f32),
	u_dt: Maybe(f32),
}

sim_bindings :: proc(u: Sim_Uniforms) -> [3]oregl.Uniform_Binding {
	out: [3]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_state.?; ok {
		out[n] = oregl.uniform_sampler("u_state", v)
		n += 1
	}
	if v, ok := u.u_texel.?; ok {
		out[n] = {name = "u_texel", value = v}
		n += 1
	}
	if v, ok := u.u_dt.?; ok {
		out[n] = {name = "u_dt", value = v}
		n += 1
	}
	return out
}

shdc_watch_sim_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "sim.frag"}
}
shdc_watch_sim_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "sim.frag"}
}
shdc_watch_sim :: proc{shdc_watch_sim_pass, shdc_watch_sim_cmd}

U_DISPLAY_U_FIELD :: "u_field"
Display_Uniforms :: struct {
	u_field: Maybe(oregl.Sampled_Texture),
}

display_bindings :: proc(u: Display_Uniforms) -> [1]oregl.Uniform_Binding {
	out: [1]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_field.?; ok {
		out[n] = oregl.uniform_sampler("u_field", v)
		n += 1
	}
	return out
}

shdc_watch_display_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {
	return {compute_pass = pass, frag_path = "display.frag"}
}
shdc_watch_display_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, frag_path = "display.frag"}
}
shdc_watch_display :: proc{shdc_watch_display_pass, shdc_watch_display_cmd}

U_TEST_ADD_U_STATE :: "u_state"
U_TEST_ADD_U_DELTA :: "u_delta"
Test_Add_Uniforms :: struct {
	u_state: Maybe(oregl.Sampled_Texture),
	u_delta: Maybe(f32),
}

test_add_bindings :: proc(u: Test_Add_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_state.?; ok {
		out[n] = oregl.uniform_sampler("u_state", v)
		n += 1
	}
	if v, ok := u.u_delta.?; ok {
		out[n] = {name = "u_delta", value = v}
		n += 1
	}
	return out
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
shdc_watch_particle_draw_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "particle_draw.vert", frag_path = "particle_draw.frag"}
}
shdc_watch_particle_draw_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "particle_draw.vert", frag_path = "particle_draw.frag"}
}
shdc_watch_particle_draw :: proc{shdc_watch_particle_draw_cmd, shdc_watch_particle_draw_scatter}

TF_PARTICLE_TF_VARYINGS :: [2]string{"v_pos", "v_vel"}
U_PARTICLE_TF_U_DT :: "u_dt"
Particle_Tf_Uniforms :: struct {
	u_dt: Maybe(f32),
}

particle_tf_bindings :: proc(u: Particle_Tf_Uniforms) -> [1]oregl.Uniform_Binding {
	out: [1]oregl.Uniform_Binding
	n := 0
	if v, ok := u.u_dt.?; ok {
		out[n] = {name = "u_dt", value = v}
		n += 1
	}
	return out
}

shdc_watch_particle_tf :: proc(tf: ^oregl.TF_Ping_Pong) -> oregl.Shader_Watch_Entry {
	return {tf = tf, vert_path = "particle_tf.vert"}
}

