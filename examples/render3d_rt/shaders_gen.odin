package render3d_rt

import oregl "../../oregl"

SHDC_SHADER_DIR :: "examples/render3d_rt/shaders"

SHDC_INC_GOTHIC_MATERIALS :: #load("shaders/gothic_materials.glsl", string)
SHDC_INC_PCG3D :: #load("shaders/pcg3d.glsl", string)

shdc_register_includes :: proc(ctx: ^oregl.Context) -> bool {
	if !oregl.shader_register_include(ctx, "gothic_materials.glsl", SHDC_INC_GOTHIC_MATERIALS) {
		return false
	}
	if !oregl.shader_register_include(ctx, "pcg3d.glsl", SHDC_INC_PCG3D) {
		return false
	}
	return true
}

shdc_unregister_includes :: proc(ctx: ^oregl.Context) {
	oregl.shader_unregister_include(ctx, "gothic_materials.glsl")
	oregl.shader_unregister_include(ctx, "pcg3d.glsl")
}

SHDC_VERT_GBUFFER_CLOTH :: #load("shaders/gbuffer_cloth.vert", string)
SHDC_VERT_GBUFFER_INST :: #load("shaders/gbuffer_inst.vert", string)
SHDC_VERT_QUAD :: #load("shaders/quad.vert", string)
SHDC_VERT_SPARK :: #load("shaders/spark.vert", string)

SHDC_FRAG_ACCUM :: #load("shaders/accum.frag", string)
SHDC_FRAG_DISPLAY :: #load("shaders/display.frag", string)
SHDC_FRAG_GBUFFER :: #load("shaders/gbuffer.frag", string)
SHDC_FRAG_RESTIR_SPATIAL :: #load("shaders/restir_spatial.frag", string)
SHDC_FRAG_RESTIR_TEMP :: #load("shaders/restir_temp.frag", string)
SHDC_FRAG_RT :: #load("shaders/rt.frag", string)
SHDC_FRAG_SPARK :: #load("shaders/spark.frag", string)

UB_CAMERA_BLOCK :: "CameraBlock"
CameraBlock_UBO :: struct #align(16) {
	uViewProj: matrix[4, 4]f32,
	uUnjitteredVP: matrix[4, 4]f32,
	uPrevViewProj: matrix[4, 4]f32,
	uCamPos: [4]f32,
}
#assert(size_of(CameraBlock_UBO) == 208)
#assert(offset_of(CameraBlock_UBO, uViewProj) == 0)
#assert(offset_of(CameraBlock_UBO, uUnjitteredVP) == 64)
#assert(offset_of(CameraBlock_UBO, uPrevViewProj) == 128)
#assert(offset_of(CameraBlock_UBO, uCamPos) == 192)

ATTR_GBUFFER_INST_A_POS :: i32(0)
ATTR_GBUFFER_INST_A_NORMAL :: i32(1)
ATTR_GBUFFER_INST_A_UV :: i32(2)
ATTR_GBUFFER_INST_A_INST_POS_MAT :: i32(4)
ATTR_GBUFFER_INST_A_INST_QUAT :: i32(5)
ATTR_GBUFFER_INST_A_INST_SCALE :: i32(6)
ATTR_GBUFFER_INST_A_INST_LOCAL_OFF :: i32(7)
ATTR_GBUFFER_INST_A_INST_PREV_POS :: i32(8)
ATTR_GBUFFER_INST_A_INST_PREV_QUAT :: i32(9)
ATTR_GBUFFER_INST_A_INST_PREV_SCALE :: i32(10)
shdc_watch_gbuffer_inst_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "gbuffer_inst.vert", frag_path = "gbuffer.frag"}
}
shdc_watch_gbuffer_inst_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "gbuffer_inst.vert", frag_path = "gbuffer.frag"}
}
shdc_watch_gbuffer_inst :: proc{shdc_watch_gbuffer_inst_cmd, shdc_watch_gbuffer_inst_scatter}

ATTR_GBUFFER_CLOTH_A_POS :: i32(0)
ATTR_GBUFFER_CLOTH_A_NORMAL :: i32(1)
ATTR_GBUFFER_CLOTH_A_UV :: i32(2)
ATTR_GBUFFER_CLOTH_A_PREV_POS :: i32(3)
shdc_watch_gbuffer_cloth_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "gbuffer_cloth.vert", frag_path = "gbuffer.frag"}
}
shdc_watch_gbuffer_cloth_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "gbuffer_cloth.vert", frag_path = "gbuffer.frag"}
}
shdc_watch_gbuffer_cloth :: proc{shdc_watch_gbuffer_cloth_cmd, shdc_watch_gbuffer_cloth_scatter}

U_RESTIR_TEMP_U_G_POS_DEPTH :: "uGPosDepth"
U_RESTIR_TEMP_U_G_NORM_ROUGH :: "uGNormRough"
U_RESTIR_TEMP_U_G_ALBEDO_EMISS :: "uGAlbedoEmiss"
U_RESTIR_TEMP_U_G_MOTION_META :: "uGMotionMeta"
U_RESTIR_TEMP_U_PREV_RESERVOIR :: "uPrevReservoir"
U_RESTIR_TEMP_U_LIGHT_TEX :: "uLightTex"
U_RESTIR_TEMP_U_NUM_LIGHTS :: "uNumLights"
U_RESTIR_TEMP_U_RES :: "uRes"
U_RESTIR_TEMP_U_FRAME :: "uFrame"
Restir_Temp_Uniforms :: struct {
	uGPosDepth: Maybe(oregl.Sampled_Texture),
	uGNormRough: Maybe(oregl.Sampled_Texture),
	uGAlbedoEmiss: Maybe(oregl.Sampled_Texture),
	uGMotionMeta: Maybe(oregl.Sampled_Texture),
	uPrevReservoir: Maybe(oregl.Sampled_Texture),
	uLightTex: Maybe(oregl.Sampled_Texture),
	uNumLights: Maybe(i32),
	uRes: Maybe([2]f32),
	uFrame: Maybe(i32),
}

restir_temp_bindings :: proc(u: Restir_Temp_Uniforms) -> [9]oregl.Uniform_Binding {
	out: [9]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uGPosDepth.?; ok {
		out[n] = oregl.uniform_sampler("uGPosDepth", v)
		n += 1
	}
	if v, ok := u.uGNormRough.?; ok {
		out[n] = oregl.uniform_sampler("uGNormRough", v)
		n += 1
	}
	if v, ok := u.uGAlbedoEmiss.?; ok {
		out[n] = oregl.uniform_sampler("uGAlbedoEmiss", v)
		n += 1
	}
	if v, ok := u.uGMotionMeta.?; ok {
		out[n] = oregl.uniform_sampler("uGMotionMeta", v)
		n += 1
	}
	if v, ok := u.uPrevReservoir.?; ok {
		out[n] = oregl.uniform_sampler("uPrevReservoir", v)
		n += 1
	}
	if v, ok := u.uLightTex.?; ok {
		out[n] = oregl.uniform_sampler("uLightTex", v)
		n += 1
	}
	if v, ok := u.uNumLights.?; ok {
		out[n] = {name = "uNumLights", value = v}
		n += 1
	}
	if v, ok := u.uRes.?; ok {
		out[n] = {name = "uRes", value = v}
		n += 1
	}
	if v, ok := u.uFrame.?; ok {
		out[n] = {name = "uFrame", value = v}
		n += 1
	}
	return out
}

shdc_watch_restir_temp_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "restir_temp.frag"}
}
shdc_watch_restir_temp_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "quad.vert", frag_path = "restir_temp.frag"}
}
shdc_watch_restir_temp :: proc{shdc_watch_restir_temp_cmd, shdc_watch_restir_temp_scatter}

U_RESTIR_SPATIAL_U_CURR_RESERVOIR :: "uCurrReservoir"
U_RESTIR_SPATIAL_U_G_POS_DEPTH :: "uGPosDepth"
U_RESTIR_SPATIAL_U_G_NORM_ROUGH :: "uGNormRough"
U_RESTIR_SPATIAL_U_G_ALBEDO_EMISS :: "uGAlbedoEmiss"
U_RESTIR_SPATIAL_U_G_MOTION_META :: "uGMotionMeta"
U_RESTIR_SPATIAL_U_LIGHT_TEX :: "uLightTex"
U_RESTIR_SPATIAL_U_NUM_LIGHTS :: "uNumLights"
U_RESTIR_SPATIAL_U_RES :: "uRes"
U_RESTIR_SPATIAL_U_FRAME :: "uFrame"
Restir_Spatial_Uniforms :: struct {
	uCurrReservoir: Maybe(oregl.Sampled_Texture),
	uGPosDepth: Maybe(oregl.Sampled_Texture),
	uGNormRough: Maybe(oregl.Sampled_Texture),
	uGAlbedoEmiss: Maybe(oregl.Sampled_Texture),
	uGMotionMeta: Maybe(oregl.Sampled_Texture),
	uLightTex: Maybe(oregl.Sampled_Texture),
	uNumLights: Maybe(i32),
	uRes: Maybe([2]f32),
	uFrame: Maybe(i32),
}

restir_spatial_bindings :: proc(u: Restir_Spatial_Uniforms) -> [9]oregl.Uniform_Binding {
	out: [9]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uCurrReservoir.?; ok {
		out[n] = oregl.uniform_sampler("uCurrReservoir", v)
		n += 1
	}
	if v, ok := u.uGPosDepth.?; ok {
		out[n] = oregl.uniform_sampler("uGPosDepth", v)
		n += 1
	}
	if v, ok := u.uGNormRough.?; ok {
		out[n] = oregl.uniform_sampler("uGNormRough", v)
		n += 1
	}
	if v, ok := u.uGAlbedoEmiss.?; ok {
		out[n] = oregl.uniform_sampler("uGAlbedoEmiss", v)
		n += 1
	}
	if v, ok := u.uGMotionMeta.?; ok {
		out[n] = oregl.uniform_sampler("uGMotionMeta", v)
		n += 1
	}
	if v, ok := u.uLightTex.?; ok {
		out[n] = oregl.uniform_sampler("uLightTex", v)
		n += 1
	}
	if v, ok := u.uNumLights.?; ok {
		out[n] = {name = "uNumLights", value = v}
		n += 1
	}
	if v, ok := u.uRes.?; ok {
		out[n] = {name = "uRes", value = v}
		n += 1
	}
	if v, ok := u.uFrame.?; ok {
		out[n] = {name = "uFrame", value = v}
		n += 1
	}
	return out
}

shdc_watch_restir_spatial_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "restir_spatial.frag"}
}
shdc_watch_restir_spatial_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "quad.vert", frag_path = "restir_spatial.frag"}
}
shdc_watch_restir_spatial :: proc{shdc_watch_restir_spatial_cmd, shdc_watch_restir_spatial_scatter}

U_RT_U_G_POS_DEPTH :: "uGPosDepth"
U_RT_U_G_NORM_ROUGH :: "uGNormRough"
U_RT_U_G_ALBEDO_EMISS :: "uGAlbedoEmiss"
U_RT_U_G_MOTION_META :: "uGMotionMeta"
U_RT_U_PREV_RADI_TEX :: "uPrevRadiTex"
U_RT_U_RESTIR_TEX :: "uRestirTex"
U_RT_U_BLUE_NOISE :: "uBlueNoise"
U_RT_U_STATIC_TEX :: "uStaticTex"
U_RT_U_BODY_TEX :: "uBodyTex"
U_RT_U_CLOTH_TEX :: "uClothTex"
U_RT_U_BLAS_NODES :: "uBlasNodes"
U_RT_U_BLAS_TRIS :: "uBlasTris"
U_RT_U_TLAS_TEX :: "uTlasTex"
U_RT_U_LIGHT_TEX :: "uLightTex"
U_RT_U_LIGHT_GRID :: "uLightGrid"
U_RT_U_GROUP_MIN :: "uGroupMin"
U_RT_U_GROUP_MAX :: "uGroupMax"
U_RT_U_TLAS_MIN :: "uTlasMin"
U_RT_U_TLAS_MAX :: "uTlasMax"
U_RT_U_DYN_MIN :: "uDynMin"
U_RT_U_DYN_MAX :: "uDynMax"
U_RT_U_BANNER_MIN :: "uBannerMin"
U_RT_U_BANNER_MAX :: "uBannerMax"
U_RT_U_GUARD_MIN :: "uGuardMin"
U_RT_U_GUARD_MAX :: "uGuardMax"
U_RT_U_GUARD_ENABLED :: "uGuardEnabled"
U_RT_U_USE_RESTIR :: "uUseRestir"
U_RT_U_NUM_LIGHTS :: "uNumLights"
U_RT_U_GI_MODE :: "uGiMode"
U_RT_U_NUM_STATIC :: "uNumStatic"
U_RT_U_NUM_BODIES :: "uNumBodies"
U_RT_U_NUM_TLAS_NODES :: "uNumTlasNodes"
U_RT_U_RES :: "uRes"
U_RT_U_FRAME :: "uFrame"
U_RT_U_CAM_POS :: "uCamPos"
U_RT_U_PREV_CAM_POS :: "uPrevCamPos"
U_RT_U_CAM_FWD :: "uCamFwd"
U_RT_U_CAM_RIGHT :: "uCamRight"
U_RT_U_CAM_UP :: "uCamUp"
U_RT_U_TAN_HALF_FOV :: "uTanHalfFov"
U_RT_U_ASPECT :: "uAspect"
U_RT_U_JITTER_NDC :: "uJitterNdc"
U_RT_U_PREV_VIEW_PROJ :: "uPrevViewProj"
U_RT_U_SUN_DIR :: "uSunDir"
U_RT_U_SUN_COL :: "uSunCol"
U_RT_U_SKY_TOP :: "uSkyTop"
U_RT_U_SKY_HORIZ :: "uSkyHoriz"
U_RT_U_FOG_DENSITY :: "uFogDensity"
Rt_Uniforms :: struct {
	uGPosDepth: Maybe(oregl.Sampled_Texture),
	uGNormRough: Maybe(oregl.Sampled_Texture),
	uGAlbedoEmiss: Maybe(oregl.Sampled_Texture),
	uGMotionMeta: Maybe(oregl.Sampled_Texture),
	uPrevRadiTex: Maybe(oregl.Sampled_Texture),
	uRestirTex: Maybe(oregl.Sampled_Texture),
	uBlueNoise: Maybe(oregl.Sampled_Texture),
	uStaticTex: Maybe(oregl.Sampled_Texture),
	uBodyTex: Maybe(oregl.Sampled_Texture),
	uClothTex: Maybe(oregl.Sampled_Texture),
	uBlasNodes: Maybe(oregl.Sampled_Texture),
	uBlasTris: Maybe(oregl.Sampled_Texture),
	uTlasTex: Maybe(oregl.Sampled_Texture),
	uLightTex: Maybe(oregl.Sampled_Texture),
	uLightGrid: Maybe(oregl.Sampled_Texture),
	uGroupMin: Maybe([][3]f32),
	uGroupMax: Maybe([][3]f32),
	uTlasMin: Maybe([3]f32),
	uTlasMax: Maybe([3]f32),
	uDynMin: Maybe([3]f32),
	uDynMax: Maybe([3]f32),
	uBannerMin: Maybe([][3]f32),
	uBannerMax: Maybe([][3]f32),
	uGuardMin: Maybe([3]f32),
	uGuardMax: Maybe([3]f32),
	uGuardEnabled: Maybe(i32),
	uUseRestir: Maybe(i32),
	uNumLights: Maybe(i32),
	uGiMode: Maybe(i32),
	uNumStatic: Maybe(i32),
	uNumBodies: Maybe(i32),
	uNumTlasNodes: Maybe(i32),
	uRes: Maybe([2]f32),
	uFrame: Maybe(i32),
	uCamPos: Maybe([3]f32),
	uPrevCamPos: Maybe([3]f32),
	uCamFwd: Maybe([3]f32),
	uCamRight: Maybe([3]f32),
	uCamUp: Maybe([3]f32),
	uTanHalfFov: Maybe(f32),
	uAspect: Maybe(f32),
	uJitterNdc: Maybe([2]f32),
	uPrevViewProj: Maybe(matrix[4, 4]f32),
	uSunDir: Maybe([3]f32),
	uSunCol: Maybe([3]f32),
	uSkyTop: Maybe([3]f32),
	uSkyHoriz: Maybe([3]f32),
	uFogDensity: Maybe(f32),
}

rt_bindings :: proc(u: Rt_Uniforms) -> [48]oregl.Uniform_Binding {
	out: [48]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uGPosDepth.?; ok {
		out[n] = oregl.uniform_sampler("uGPosDepth", v)
		n += 1
	}
	if v, ok := u.uGNormRough.?; ok {
		out[n] = oregl.uniform_sampler("uGNormRough", v)
		n += 1
	}
	if v, ok := u.uGAlbedoEmiss.?; ok {
		out[n] = oregl.uniform_sampler("uGAlbedoEmiss", v)
		n += 1
	}
	if v, ok := u.uGMotionMeta.?; ok {
		out[n] = oregl.uniform_sampler("uGMotionMeta", v)
		n += 1
	}
	if v, ok := u.uPrevRadiTex.?; ok {
		out[n] = oregl.uniform_sampler("uPrevRadiTex", v)
		n += 1
	}
	if v, ok := u.uRestirTex.?; ok {
		out[n] = oregl.uniform_sampler("uRestirTex", v)
		n += 1
	}
	if v, ok := u.uBlueNoise.?; ok {
		out[n] = oregl.uniform_sampler("uBlueNoise", v)
		n += 1
	}
	if v, ok := u.uStaticTex.?; ok {
		out[n] = oregl.uniform_sampler("uStaticTex", v)
		n += 1
	}
	if v, ok := u.uBodyTex.?; ok {
		out[n] = oregl.uniform_sampler("uBodyTex", v)
		n += 1
	}
	if v, ok := u.uClothTex.?; ok {
		out[n] = oregl.uniform_sampler("uClothTex", v)
		n += 1
	}
	if v, ok := u.uBlasNodes.?; ok {
		out[n] = oregl.uniform_sampler("uBlasNodes", v)
		n += 1
	}
	if v, ok := u.uBlasTris.?; ok {
		out[n] = oregl.uniform_sampler("uBlasTris", v)
		n += 1
	}
	if v, ok := u.uTlasTex.?; ok {
		out[n] = oregl.uniform_sampler("uTlasTex", v)
		n += 1
	}
	if v, ok := u.uLightTex.?; ok {
		out[n] = oregl.uniform_sampler("uLightTex", v)
		n += 1
	}
	if v, ok := u.uLightGrid.?; ok {
		out[n] = oregl.uniform_sampler("uLightGrid", v)
		n += 1
	}
	if v, ok := u.uGroupMin.?; ok {
		out[n] = {name = "uGroupMin", value = v}
		n += 1
	}
	if v, ok := u.uGroupMax.?; ok {
		out[n] = {name = "uGroupMax", value = v}
		n += 1
	}
	if v, ok := u.uTlasMin.?; ok {
		out[n] = {name = "uTlasMin", value = v}
		n += 1
	}
	if v, ok := u.uTlasMax.?; ok {
		out[n] = {name = "uTlasMax", value = v}
		n += 1
	}
	if v, ok := u.uDynMin.?; ok {
		out[n] = {name = "uDynMin", value = v}
		n += 1
	}
	if v, ok := u.uDynMax.?; ok {
		out[n] = {name = "uDynMax", value = v}
		n += 1
	}
	if v, ok := u.uBannerMin.?; ok {
		out[n] = {name = "uBannerMin", value = v}
		n += 1
	}
	if v, ok := u.uBannerMax.?; ok {
		out[n] = {name = "uBannerMax", value = v}
		n += 1
	}
	if v, ok := u.uGuardMin.?; ok {
		out[n] = {name = "uGuardMin", value = v}
		n += 1
	}
	if v, ok := u.uGuardMax.?; ok {
		out[n] = {name = "uGuardMax", value = v}
		n += 1
	}
	if v, ok := u.uGuardEnabled.?; ok {
		out[n] = {name = "uGuardEnabled", value = v}
		n += 1
	}
	if v, ok := u.uUseRestir.?; ok {
		out[n] = {name = "uUseRestir", value = v}
		n += 1
	}
	if v, ok := u.uNumLights.?; ok {
		out[n] = {name = "uNumLights", value = v}
		n += 1
	}
	if v, ok := u.uGiMode.?; ok {
		out[n] = {name = "uGiMode", value = v}
		n += 1
	}
	if v, ok := u.uNumStatic.?; ok {
		out[n] = {name = "uNumStatic", value = v}
		n += 1
	}
	if v, ok := u.uNumBodies.?; ok {
		out[n] = {name = "uNumBodies", value = v}
		n += 1
	}
	if v, ok := u.uNumTlasNodes.?; ok {
		out[n] = {name = "uNumTlasNodes", value = v}
		n += 1
	}
	if v, ok := u.uRes.?; ok {
		out[n] = {name = "uRes", value = v}
		n += 1
	}
	if v, ok := u.uFrame.?; ok {
		out[n] = {name = "uFrame", value = v}
		n += 1
	}
	if v, ok := u.uCamPos.?; ok {
		out[n] = {name = "uCamPos", value = v}
		n += 1
	}
	if v, ok := u.uPrevCamPos.?; ok {
		out[n] = {name = "uPrevCamPos", value = v}
		n += 1
	}
	if v, ok := u.uCamFwd.?; ok {
		out[n] = {name = "uCamFwd", value = v}
		n += 1
	}
	if v, ok := u.uCamRight.?; ok {
		out[n] = {name = "uCamRight", value = v}
		n += 1
	}
	if v, ok := u.uCamUp.?; ok {
		out[n] = {name = "uCamUp", value = v}
		n += 1
	}
	if v, ok := u.uTanHalfFov.?; ok {
		out[n] = {name = "uTanHalfFov", value = v}
		n += 1
	}
	if v, ok := u.uAspect.?; ok {
		out[n] = {name = "uAspect", value = v}
		n += 1
	}
	if v, ok := u.uJitterNdc.?; ok {
		out[n] = {name = "uJitterNdc", value = v}
		n += 1
	}
	if v, ok := u.uPrevViewProj.?; ok {
		out[n] = {name = "uPrevViewProj", value = v}
		n += 1
	}
	if v, ok := u.uSunDir.?; ok {
		out[n] = {name = "uSunDir", value = v}
		n += 1
	}
	if v, ok := u.uSunCol.?; ok {
		out[n] = {name = "uSunCol", value = v}
		n += 1
	}
	if v, ok := u.uSkyTop.?; ok {
		out[n] = {name = "uSkyTop", value = v}
		n += 1
	}
	if v, ok := u.uSkyHoriz.?; ok {
		out[n] = {name = "uSkyHoriz", value = v}
		n += 1
	}
	if v, ok := u.uFogDensity.?; ok {
		out[n] = {name = "uFogDensity", value = v}
		n += 1
	}
	return out
}

shdc_watch_rt_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "rt.frag"}
}
shdc_watch_rt_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "quad.vert", frag_path = "rt.frag"}
}
shdc_watch_rt :: proc{shdc_watch_rt_cmd, shdc_watch_rt_scatter}

U_ACCUM_U_CURR_TEX :: "uCurrTex"
U_ACCUM_U_HIST_TEX :: "uHistTex"
U_ACCUM_U_PREV_HIST_LEN_TEX :: "uPrevHistLenTex"
U_ACCUM_U_G_POS_DEPTH :: "uGPosDepth"
U_ACCUM_U_G_MOTION_META :: "uGMotionMeta"
U_ACCUM_U_RES :: "uRes"
U_ACCUM_U_DENOISE_BLEND :: "uDenoiseBlend"
Accum_Uniforms :: struct {
	uCurrTex: Maybe(oregl.Sampled_Texture),
	uHistTex: Maybe(oregl.Sampled_Texture),
	uPrevHistLenTex: Maybe(oregl.Sampled_Texture),
	uGPosDepth: Maybe(oregl.Sampled_Texture),
	uGMotionMeta: Maybe(oregl.Sampled_Texture),
	uRes: Maybe([2]f32),
	uDenoiseBlend: Maybe(f32),
}

accum_bindings :: proc(u: Accum_Uniforms) -> [7]oregl.Uniform_Binding {
	out: [7]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uCurrTex.?; ok {
		out[n] = oregl.uniform_sampler("uCurrTex", v)
		n += 1
	}
	if v, ok := u.uHistTex.?; ok {
		out[n] = oregl.uniform_sampler("uHistTex", v)
		n += 1
	}
	if v, ok := u.uPrevHistLenTex.?; ok {
		out[n] = oregl.uniform_sampler("uPrevHistLenTex", v)
		n += 1
	}
	if v, ok := u.uGPosDepth.?; ok {
		out[n] = oregl.uniform_sampler("uGPosDepth", v)
		n += 1
	}
	if v, ok := u.uGMotionMeta.?; ok {
		out[n] = oregl.uniform_sampler("uGMotionMeta", v)
		n += 1
	}
	if v, ok := u.uRes.?; ok {
		out[n] = {name = "uRes", value = v}
		n += 1
	}
	if v, ok := u.uDenoiseBlend.?; ok {
		out[n] = {name = "uDenoiseBlend", value = v}
		n += 1
	}
	return out
}

shdc_watch_accum_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "accum.frag"}
}
shdc_watch_accum_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "quad.vert", frag_path = "accum.frag"}
}
shdc_watch_accum :: proc{shdc_watch_accum_cmd, shdc_watch_accum_scatter}

ATTR_SPARK_A_QUAD :: i32(0)
ATTR_SPARK_A_INST_POS_SIZE :: i32(1)
ATTR_SPARK_A_INST_COLOR_ALPHA :: i32(2)
U_SPARK_U_CAM_RIGHT :: "uCamRight"
U_SPARK_U_CAM_UP :: "uCamUp"
Spark_Uniforms :: struct {
	uCamRight: Maybe([3]f32),
	uCamUp: Maybe([3]f32),
}

spark_bindings :: proc(u: Spark_Uniforms) -> [2]oregl.Uniform_Binding {
	out: [2]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uCamRight.?; ok {
		out[n] = {name = "uCamRight", value = v}
		n += 1
	}
	if v, ok := u.uCamUp.?; ok {
		out[n] = {name = "uCamUp", value = v}
		n += 1
	}
	return out
}

shdc_watch_spark_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "spark.vert", frag_path = "spark.frag"}
}
shdc_watch_spark_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "spark.vert", frag_path = "spark.frag"}
}
shdc_watch_spark :: proc{shdc_watch_spark_cmd, shdc_watch_spark_scatter}

U_DISPLAY_U_ACCUM_TEX :: "uAccumTex"
U_DISPLAY_U_HIST_LEN_TEX :: "uHistLenTex"
U_DISPLAY_U_G_ALBEDO_EMISS :: "uGAlbedoEmiss"
U_DISPLAY_U_G_NORM_ROUGH :: "uGNormRough"
U_DISPLAY_U_G_MOTION_META :: "uGMotionMeta"
U_DISPLAY_U_RES :: "uRes"
U_DISPLAY_U_VIEW_MODE :: "uViewMode"
U_DISPLAY_U_DITHER :: "uDither"
Display_Uniforms :: struct {
	uAccumTex: Maybe(oregl.Sampled_Texture),
	uHistLenTex: Maybe(oregl.Sampled_Texture),
	uGAlbedoEmiss: Maybe(oregl.Sampled_Texture),
	uGNormRough: Maybe(oregl.Sampled_Texture),
	uGMotionMeta: Maybe(oregl.Sampled_Texture),
	uRes: Maybe([2]f32),
	uViewMode: Maybe(i32),
	uDither: Maybe(i32),
}

display_bindings :: proc(u: Display_Uniforms) -> [8]oregl.Uniform_Binding {
	out: [8]oregl.Uniform_Binding
	n := 0
	if v, ok := u.uAccumTex.?; ok {
		out[n] = oregl.uniform_sampler("uAccumTex", v)
		n += 1
	}
	if v, ok := u.uHistLenTex.?; ok {
		out[n] = oregl.uniform_sampler("uHistLenTex", v)
		n += 1
	}
	if v, ok := u.uGAlbedoEmiss.?; ok {
		out[n] = oregl.uniform_sampler("uGAlbedoEmiss", v)
		n += 1
	}
	if v, ok := u.uGNormRough.?; ok {
		out[n] = oregl.uniform_sampler("uGNormRough", v)
		n += 1
	}
	if v, ok := u.uGMotionMeta.?; ok {
		out[n] = oregl.uniform_sampler("uGMotionMeta", v)
		n += 1
	}
	if v, ok := u.uRes.?; ok {
		out[n] = {name = "uRes", value = v}
		n += 1
	}
	if v, ok := u.uViewMode.?; ok {
		out[n] = {name = "uViewMode", value = v}
		n += 1
	}
	if v, ok := u.uDither.?; ok {
		out[n] = {name = "uDither", value = v}
		n += 1
	}
	return out
}

shdc_watch_display_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "display.frag"}
}
shdc_watch_display_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {
	return {scatter_pass = pass, vert_path = "quad.vert", frag_path = "display.frag"}
}
shdc_watch_display :: proc{shdc_watch_display_cmd, shdc_watch_display_scatter}

