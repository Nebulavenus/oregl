package gothic_rt

import oregl "../../oregl"

SHDC_SHADER_DIR :: "examples/gothic_rt/shaders"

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
shdc_watch_gbuffer_inst :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "gbuffer_inst.vert", frag_path = "gbuffer.frag"}
}

ATTR_GBUFFER_CLOTH_A_POS :: i32(0)
ATTR_GBUFFER_CLOTH_A_NORMAL :: i32(1)
ATTR_GBUFFER_CLOTH_A_UV :: i32(2)
ATTR_GBUFFER_CLOTH_A_PREV_POS :: i32(3)
shdc_watch_gbuffer_cloth :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "gbuffer_cloth.vert", frag_path = "gbuffer.frag"}
}

Restir_Temp_Uniforms :: struct {
	uGPosDepth: oregl.Texture_Handle,
	uGPosDepth_sampler: oregl.Sampler_Handle,
	uGNormRough: oregl.Texture_Handle,
	uGNormRough_sampler: oregl.Sampler_Handle,
	uGAlbedoEmiss: oregl.Texture_Handle,
	uGAlbedoEmiss_sampler: oregl.Sampler_Handle,
	uGMotionMeta: oregl.Texture_Handle,
	uGMotionMeta_sampler: oregl.Sampler_Handle,
	uPrevReservoir: oregl.Texture_Handle,
	uPrevReservoir_sampler: oregl.Sampler_Handle,
	uLightTex: oregl.Texture_Handle,
	uLightTex_sampler: oregl.Sampler_Handle,
	uNumLights: i32,
	uRes: [2]f32,
	uFrame: i32,
}

restir_temp_bindings :: proc(u: Restir_Temp_Uniforms) -> [9]oregl.Uniform_Binding {
	return {
		{name = "uGPosDepth", value = u.uGPosDepth, sampler = u.uGPosDepth_sampler},
		{name = "uGNormRough", value = u.uGNormRough, sampler = u.uGNormRough_sampler},
		{name = "uGAlbedoEmiss", value = u.uGAlbedoEmiss, sampler = u.uGAlbedoEmiss_sampler},
		{name = "uGMotionMeta", value = u.uGMotionMeta, sampler = u.uGMotionMeta_sampler},
		{name = "uPrevReservoir", value = u.uPrevReservoir, sampler = u.uPrevReservoir_sampler},
		{name = "uLightTex", value = u.uLightTex, sampler = u.uLightTex_sampler},
		{name = "uNumLights", value = u.uNumLights},
		{name = "uRes", value = u.uRes},
		{name = "uFrame", value = u.uFrame},
	}
}

shdc_watch_restir_temp :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "restir_temp.frag"}
}

Restir_Spatial_Uniforms :: struct {
	uCurrReservoir: oregl.Texture_Handle,
	uCurrReservoir_sampler: oregl.Sampler_Handle,
	uGPosDepth: oregl.Texture_Handle,
	uGPosDepth_sampler: oregl.Sampler_Handle,
	uGNormRough: oregl.Texture_Handle,
	uGNormRough_sampler: oregl.Sampler_Handle,
	uGAlbedoEmiss: oregl.Texture_Handle,
	uGAlbedoEmiss_sampler: oregl.Sampler_Handle,
	uGMotionMeta: oregl.Texture_Handle,
	uGMotionMeta_sampler: oregl.Sampler_Handle,
	uLightTex: oregl.Texture_Handle,
	uLightTex_sampler: oregl.Sampler_Handle,
	uNumLights: i32,
	uRes: [2]f32,
	uFrame: i32,
}

restir_spatial_bindings :: proc(u: Restir_Spatial_Uniforms) -> [9]oregl.Uniform_Binding {
	return {
		{name = "uCurrReservoir", value = u.uCurrReservoir, sampler = u.uCurrReservoir_sampler},
		{name = "uGPosDepth", value = u.uGPosDepth, sampler = u.uGPosDepth_sampler},
		{name = "uGNormRough", value = u.uGNormRough, sampler = u.uGNormRough_sampler},
		{name = "uGAlbedoEmiss", value = u.uGAlbedoEmiss, sampler = u.uGAlbedoEmiss_sampler},
		{name = "uGMotionMeta", value = u.uGMotionMeta, sampler = u.uGMotionMeta_sampler},
		{name = "uLightTex", value = u.uLightTex, sampler = u.uLightTex_sampler},
		{name = "uNumLights", value = u.uNumLights},
		{name = "uRes", value = u.uRes},
		{name = "uFrame", value = u.uFrame},
	}
}

shdc_watch_restir_spatial :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "restir_spatial.frag"}
}

Rt_Uniforms :: struct {
	uGPosDepth: oregl.Texture_Handle,
	uGPosDepth_sampler: oregl.Sampler_Handle,
	uGNormRough: oregl.Texture_Handle,
	uGNormRough_sampler: oregl.Sampler_Handle,
	uGAlbedoEmiss: oregl.Texture_Handle,
	uGAlbedoEmiss_sampler: oregl.Sampler_Handle,
	uGMotionMeta: oregl.Texture_Handle,
	uGMotionMeta_sampler: oregl.Sampler_Handle,
	uPrevRadiTex: oregl.Texture_Handle,
	uPrevRadiTex_sampler: oregl.Sampler_Handle,
	uRestirTex: oregl.Texture_Handle,
	uRestirTex_sampler: oregl.Sampler_Handle,
	uBlueNoise: oregl.Texture_Handle,
	uBlueNoise_sampler: oregl.Sampler_Handle,
	uStaticTex: oregl.Texture_Handle,
	uStaticTex_sampler: oregl.Sampler_Handle,
	uBodyTex: oregl.Texture_Handle,
	uBodyTex_sampler: oregl.Sampler_Handle,
	uClothTex: oregl.Texture_Handle,
	uClothTex_sampler: oregl.Sampler_Handle,
	uBlasNodes: oregl.Texture_Handle,
	uBlasNodes_sampler: oregl.Sampler_Handle,
	uBlasTris: oregl.Texture_Handle,
	uBlasTris_sampler: oregl.Sampler_Handle,
	uTlasTex: oregl.Texture_Handle,
	uTlasTex_sampler: oregl.Sampler_Handle,
	uLightTex: oregl.Texture_Handle,
	uLightTex_sampler: oregl.Sampler_Handle,
	uLightGrid: oregl.Texture_Handle,
	uLightGrid_sampler: oregl.Sampler_Handle,
	uGroupMin: [][3]f32,
	uGroupMax: [][3]f32,
	uTlasMin: [3]f32,
	uTlasMax: [3]f32,
	uDynMin: [3]f32,
	uDynMax: [3]f32,
	uBannerMin: [][3]f32,
	uBannerMax: [][3]f32,
	uGuardMin: [3]f32,
	uGuardMax: [3]f32,
	uGuardEnabled: i32,
	uUseRestir: i32,
	uNumLights: i32,
	uGiMode: i32,
	uNumStatic: i32,
	uNumBodies: i32,
	uNumTlasNodes: i32,
	uRes: [2]f32,
	uFrame: i32,
	uCamPos: [3]f32,
	uPrevCamPos: [3]f32,
	uCamFwd: [3]f32,
	uCamRight: [3]f32,
	uCamUp: [3]f32,
	uTanHalfFov: f32,
	uAspect: f32,
	uJitterNdc: [2]f32,
	uPrevViewProj: matrix[4, 4]f32,
	uSunDir: [3]f32,
	uSunCol: [3]f32,
	uSkyTop: [3]f32,
	uSkyHoriz: [3]f32,
	uFogDensity: f32,
}

rt_bindings :: proc(u: Rt_Uniforms) -> [48]oregl.Uniform_Binding {
	return {
		{name = "uGPosDepth", value = u.uGPosDepth, sampler = u.uGPosDepth_sampler},
		{name = "uGNormRough", value = u.uGNormRough, sampler = u.uGNormRough_sampler},
		{name = "uGAlbedoEmiss", value = u.uGAlbedoEmiss, sampler = u.uGAlbedoEmiss_sampler},
		{name = "uGMotionMeta", value = u.uGMotionMeta, sampler = u.uGMotionMeta_sampler},
		{name = "uPrevRadiTex", value = u.uPrevRadiTex, sampler = u.uPrevRadiTex_sampler},
		{name = "uRestirTex", value = u.uRestirTex, sampler = u.uRestirTex_sampler},
		{name = "uBlueNoise", value = u.uBlueNoise, sampler = u.uBlueNoise_sampler},
		{name = "uStaticTex", value = u.uStaticTex, sampler = u.uStaticTex_sampler},
		{name = "uBodyTex", value = u.uBodyTex, sampler = u.uBodyTex_sampler},
		{name = "uClothTex", value = u.uClothTex, sampler = u.uClothTex_sampler},
		{name = "uBlasNodes", value = u.uBlasNodes, sampler = u.uBlasNodes_sampler},
		{name = "uBlasTris", value = u.uBlasTris, sampler = u.uBlasTris_sampler},
		{name = "uTlasTex", value = u.uTlasTex, sampler = u.uTlasTex_sampler},
		{name = "uLightTex", value = u.uLightTex, sampler = u.uLightTex_sampler},
		{name = "uLightGrid", value = u.uLightGrid, sampler = u.uLightGrid_sampler},
		{name = "uGroupMin", value = u.uGroupMin},
		{name = "uGroupMax", value = u.uGroupMax},
		{name = "uTlasMin", value = u.uTlasMin},
		{name = "uTlasMax", value = u.uTlasMax},
		{name = "uDynMin", value = u.uDynMin},
		{name = "uDynMax", value = u.uDynMax},
		{name = "uBannerMin", value = u.uBannerMin},
		{name = "uBannerMax", value = u.uBannerMax},
		{name = "uGuardMin", value = u.uGuardMin},
		{name = "uGuardMax", value = u.uGuardMax},
		{name = "uGuardEnabled", value = u.uGuardEnabled},
		{name = "uUseRestir", value = u.uUseRestir},
		{name = "uNumLights", value = u.uNumLights},
		{name = "uGiMode", value = u.uGiMode},
		{name = "uNumStatic", value = u.uNumStatic},
		{name = "uNumBodies", value = u.uNumBodies},
		{name = "uNumTlasNodes", value = u.uNumTlasNodes},
		{name = "uRes", value = u.uRes},
		{name = "uFrame", value = u.uFrame},
		{name = "uCamPos", value = u.uCamPos},
		{name = "uPrevCamPos", value = u.uPrevCamPos},
		{name = "uCamFwd", value = u.uCamFwd},
		{name = "uCamRight", value = u.uCamRight},
		{name = "uCamUp", value = u.uCamUp},
		{name = "uTanHalfFov", value = u.uTanHalfFov},
		{name = "uAspect", value = u.uAspect},
		{name = "uJitterNdc", value = u.uJitterNdc},
		{name = "uPrevViewProj", value = u.uPrevViewProj},
		{name = "uSunDir", value = u.uSunDir},
		{name = "uSunCol", value = u.uSunCol},
		{name = "uSkyTop", value = u.uSkyTop},
		{name = "uSkyHoriz", value = u.uSkyHoriz},
		{name = "uFogDensity", value = u.uFogDensity},
	}
}

shdc_watch_rt :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "rt.frag"}
}

Accum_Uniforms :: struct {
	uCurrTex: oregl.Texture_Handle,
	uCurrTex_sampler: oregl.Sampler_Handle,
	uHistTex: oregl.Texture_Handle,
	uHistTex_sampler: oregl.Sampler_Handle,
	uPrevHistLenTex: oregl.Texture_Handle,
	uPrevHistLenTex_sampler: oregl.Sampler_Handle,
	uGPosDepth: oregl.Texture_Handle,
	uGPosDepth_sampler: oregl.Sampler_Handle,
	uGMotionMeta: oregl.Texture_Handle,
	uGMotionMeta_sampler: oregl.Sampler_Handle,
	uRes: [2]f32,
	uDenoiseBlend: f32,
}

accum_bindings :: proc(u: Accum_Uniforms) -> [7]oregl.Uniform_Binding {
	return {
		{name = "uCurrTex", value = u.uCurrTex, sampler = u.uCurrTex_sampler},
		{name = "uHistTex", value = u.uHistTex, sampler = u.uHistTex_sampler},
		{name = "uPrevHistLenTex", value = u.uPrevHistLenTex, sampler = u.uPrevHistLenTex_sampler},
		{name = "uGPosDepth", value = u.uGPosDepth, sampler = u.uGPosDepth_sampler},
		{name = "uGMotionMeta", value = u.uGMotionMeta, sampler = u.uGMotionMeta_sampler},
		{name = "uRes", value = u.uRes},
		{name = "uDenoiseBlend", value = u.uDenoiseBlend},
	}
}

shdc_watch_accum :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "accum.frag"}
}

ATTR_SPARK_A_QUAD :: i32(0)
ATTR_SPARK_A_INST_POS_SIZE :: i32(1)
ATTR_SPARK_A_INST_COLOR_ALPHA :: i32(2)
Spark_Uniforms :: struct {
	uCamRight: [3]f32,
	uCamUp: [3]f32,
}

spark_bindings :: proc(u: Spark_Uniforms) -> [2]oregl.Uniform_Binding {
	return {
		{name = "uCamRight", value = u.uCamRight},
		{name = "uCamUp", value = u.uCamUp},
	}
}

shdc_watch_spark :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "spark.vert", frag_path = "spark.frag"}
}

Display_Uniforms :: struct {
	uAccumTex: oregl.Texture_Handle,
	uAccumTex_sampler: oregl.Sampler_Handle,
	uHistLenTex: oregl.Texture_Handle,
	uHistLenTex_sampler: oregl.Sampler_Handle,
	uGAlbedoEmiss: oregl.Texture_Handle,
	uGAlbedoEmiss_sampler: oregl.Sampler_Handle,
	uGNormRough: oregl.Texture_Handle,
	uGNormRough_sampler: oregl.Sampler_Handle,
	uGMotionMeta: oregl.Texture_Handle,
	uGMotionMeta_sampler: oregl.Sampler_Handle,
	uRes: [2]f32,
	uViewMode: i32,
	uDither: i32,
}

display_bindings :: proc(u: Display_Uniforms) -> [8]oregl.Uniform_Binding {
	return {
		{name = "uAccumTex", value = u.uAccumTex, sampler = u.uAccumTex_sampler},
		{name = "uHistLenTex", value = u.uHistLenTex, sampler = u.uHistLenTex_sampler},
		{name = "uGAlbedoEmiss", value = u.uGAlbedoEmiss, sampler = u.uGAlbedoEmiss_sampler},
		{name = "uGNormRough", value = u.uGNormRough, sampler = u.uGNormRough_sampler},
		{name = "uGMotionMeta", value = u.uGMotionMeta, sampler = u.uGMotionMeta_sampler},
		{name = "uRes", value = u.uRes},
		{name = "uViewMode", value = u.uViewMode},
		{name = "uDither", value = u.uDither},
	}
}

shdc_watch_display :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {
	return {command = cmd, vert_path = "quad.vert", frag_path = "display.frag"}
}

