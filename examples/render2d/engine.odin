package render2d

import "core:math"
import "core:slice"
import oregl "../../oregl"

Render_Target :: struct {
	tex: oregl.Texture_Handle,
	fbo: oregl.Framebuffer_Handle,
}

Engine :: struct {
	ctx:         ^oregl.Context,
	state:       App_State,
	atlas:       Sprite_Atlas,
	screen_w:    i32,
	screen_h:    i32,
	jfa_fmt:     oregl.Texture_Format,
	hdr_fmt:     oregl.Texture_Format,

	nearest_smp:   oregl.Sampler_Handle,
	linear_smp:    oregl.Sampler_Handle,
	trilinear_smp: oregl.Sampler_Handle,

	vel:          [2]Render_Target,
	vel_tmp:      Render_Target,
	den:          [2]Render_Target,

	albedo_tex:     oregl.Texture_Handle,
	emissive_tex:   oregl.Texture_Handle,
	normal_tex:     oregl.Texture_Handle,
	occluder_tex:   oregl.Texture_Handle,
	scene_mrt_fbo:  oregl.Framebuffer_Handle,
	water_mask_fbo: oregl.Framebuffer_Handle,

	shadow_map:   Render_Target,
	jfa:          [2]Render_Target,
	sdf:          Render_Target,
	rc_scene:     Render_Target,
	rc_cascade:   [2]Render_Target,
	prev_lit:     Render_Target,
	lighting_hdr: Render_Target,
	lighting:     Render_Target,
	composite:    Render_Target,
	water:        Render_Target,
	bloom_a:      Render_Target,
	bloom_b:      Render_Target,
	bloom_half_a: Render_Target,
	bloom_half_b: Render_Target,

	sprite_buf:     oregl.Buffer_Handle,
	sprite_vao:     oregl.VAO_Handle,
	light_buf:      oregl.Buffer_Handle,
	light_vao:      oregl.VAO_Handle,
	water_pool_buf: oregl.Buffer_Handle,
	water_mask_vao: oregl.VAO_Handle,
	water_pool_vao: oregl.VAO_Handle,
	impulse_ubo:    oregl.Buffer_Handle,

	fluid_vel_pass:        oregl.Compute_Pass,
	fluid_project_pass:    oregl.Compute_Pass,
	fluid_den_pass:        oregl.Compute_Pass,
	sprite_mrt_cmd:        oregl.Command_Handle,
	water_mask_cmd:        oregl.Command_Handle,
	shadow_prep_pass:      oregl.Compute_Pass,
	jfa_seed_pass:         oregl.Compute_Pass,
	jfa_step_pass:         oregl.Compute_Pass,
	jfa_sdf_pass:          oregl.Compute_Pass,
	rc_scene_pass:         oregl.Compute_Pass,
	rc_cascade_pass:       oregl.Compute_Pass,
	rc_resolve_pass:       oregl.Compute_Pass,
	light_quad_cmd:        oregl.Command_Handle,
	lighting_resolve_pass: oregl.Compute_Pass,
	composite_pass:        oregl.Compute_Pass,
	water_pool_cmd:        oregl.Command_Handle,
	bloom_extract_pass:    oregl.Compute_Pass,
	bloom_blur_pass:       oregl.Compute_Pass,
	bloom_combine_pass:    oregl.Compute_Pass,
	present_crt_pass:      oregl.Compute_Pass,

	watcher: oregl.Shader_Watcher,
}

@(private="file")
create_rt :: proc(
	ctx:    ^oregl.Context,
	w, h:   i32,
	fmt:    oregl.Texture_Format,
	filter: oregl.Filter_Mode,
	mipmap: bool,
	label:  string,
) -> (Render_Target, bool) {
	rt: Render_Target
	ok: bool
	min_f := mipmap ? oregl.Filter_Mode.Linear_Mipmap_Linear : filter
	rt.tex, ok = oregl.texture_create(ctx, oregl.Texture_Desc{
		format     = fmt,
		width      = w,
		height     = h,
		min_filter = min_f,
		mag_filter = filter,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		mipmap     = mipmap,
		label      = label,
	})
	if !ok {
		return {}, false
	}
	rt.fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = w,
		height = h,
		colors = {{texture = rt.tex}},
		label  = label,
	})
	if !ok {
		oregl.texture_destroy(ctx, rt.tex)
		return {}, false
	}
	return rt, true
}

@(private="file")
destroy_rt :: proc(ctx: ^oregl.Context, rt: ^Render_Target) {
	if rt.fbo.id != 0 { oregl.framebuffer_destroy(ctx, rt.fbo) }
	if rt.tex.id != 0 { oregl.texture_destroy(ctx, rt.tex) }
	rt^ = {}
}

engine_clear_state_textures :: proc(eng: ^Engine) {
	if eng == nil || eng.ctx == nil {
		return
	}
	ctx := eng.ctx
	vel_clr := [4]f32{0.5, 0.5, 0.0, 1.0}
	zero_clr := [4]f32{0.0, 0.0, 0.0, 1.0}
	oregl.clear_color_attachment_f32(ctx, eng.vel[0].fbo, 0, vel_clr)
	oregl.clear_color_attachment_f32(ctx, eng.vel[1].fbo, 0, vel_clr)
	oregl.clear_color_attachment_f32(ctx, eng.vel_tmp.fbo, 0, vel_clr)
	oregl.clear_color_attachment_f32(ctx, eng.den[0].fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.den[1].fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.water_mask_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.prev_lit.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.rc_cascade[0].fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.rc_cascade[1].fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.sdf.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.lighting_hdr.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.lighting.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.composite.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.water.fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.shadow_map.fbo, 0, zero_clr)
}

engine_init :: proc(ctx: ^oregl.Context, width, height: i32, room_id := 0) -> (^Engine, bool) {
	eng := new(Engine)
	eng.ctx = ctx
	eng.screen_w = max(width, 1)
	eng.screen_h = max(height, 1)
	init_app_state(&eng.state, room_id)

	eng.jfa_fmt = .RG16F
	if !ctx.limits.color_buffer_float {
		eng.jfa_fmt = ctx.limits.color_buffer_half_float ? .RGBA16F : .RGBA8
	}
	eng.hdr_fmt = .RGBA16F
	if !ctx.limits.color_buffer_half_float && !ctx.limits.color_buffer_float {
		eng.hdr_fmt = .RGBA8
	}

	ok: bool
	eng.nearest_smp, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		label      = "render2d_nearest",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.linear_smp, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Linear,
		mag_filter = .Linear,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		label      = "render2d_linear",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.trilinear_smp, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Linear_Mipmap_Linear,
		mag_filter = .Linear,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
		min_lod    = f32(0.0),
		max_lod    = f32(SHADOW_MIPS - 1),
		label      = "render2d_trilinear",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.atlas, ok = bake_and_upload_atlas(ctx)
	if !ok { engine_destroy(eng); return nil, false }

	eng.vel[0], ok = create_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_vel0")
	if !ok { engine_destroy(eng); return nil, false }
	eng.vel[1], ok = create_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_vel1")
	if !ok { engine_destroy(eng); return nil, false }
	eng.vel_tmp, ok = create_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_vel_tmp")
	if !ok { engine_destroy(eng); return nil, false }
	eng.den[0], ok = create_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_den0")
	if !ok { engine_destroy(eng); return nil, false }
	eng.den[1], ok = create_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_den1")
	if !ok { engine_destroy(eng); return nil, false }

	mrt_desc := oregl.Texture_Desc{
		format     = .RGBA8,
		width      = INTERNAL_W,
		height     = INTERNAL_H,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	}
	mrt_desc.label = "r2d_albedo"
	eng.albedo_tex, ok = oregl.texture_create(ctx, mrt_desc)
	if !ok { engine_destroy(eng); return nil, false }
	mrt_desc.label = "r2d_emissive"
	eng.emissive_tex, ok = oregl.texture_create(ctx, mrt_desc)
	if !ok { engine_destroy(eng); return nil, false }
	mrt_desc.label = "r2d_normal"
	eng.normal_tex, ok = oregl.texture_create(ctx, mrt_desc)
	if !ok { engine_destroy(eng); return nil, false }
	mrt_desc.label = "r2d_occluder"
	eng.occluder_tex, ok = oregl.texture_create(ctx, mrt_desc)
	if !ok { engine_destroy(eng); return nil, false }

	eng.scene_mrt_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = INTERNAL_W,
		height = INTERNAL_H,
		colors = {
			{texture = eng.albedo_tex},
			{texture = eng.emissive_tex},
			{texture = eng.normal_tex},
			{texture = eng.occluder_tex},
		},
		label = "r2d_scene_mrt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_mask_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = INTERNAL_W,
		height = INTERNAL_H,
		colors = {{texture = eng.occluder_tex}},
		label  = "r2d_water_mask",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.shadow_map, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Linear, true, "r2d_shadow_map")
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa[0], ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.jfa_fmt, .Nearest, false, "r2d_jfa0")
	if !ok { engine_destroy(eng); return nil, false }
	eng.jfa[1], ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.jfa_fmt, .Nearest, false, "r2d_jfa1")
	if !ok { engine_destroy(eng); return nil, false }
	eng.sdf, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.jfa_fmt, .Linear, false, "r2d_sdf")
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_scene, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_rc_scene")
	if !ok { engine_destroy(eng); return nil, false }
	eng.rc_cascade[0], ok = create_rt(ctx, RC_ATLAS_W, RC_ATLAS_H, eng.hdr_fmt, .Nearest, false, "r2d_rc_c0")
	if !ok { engine_destroy(eng); return nil, false }
	eng.rc_cascade[1], ok = create_rt(ctx, RC_ATLAS_W, RC_ATLAS_H, eng.hdr_fmt, .Nearest, false, "r2d_rc_c1")
	if !ok { engine_destroy(eng); return nil, false }
	eng.prev_lit, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_prev_lit")
	if !ok { engine_destroy(eng); return nil, false }

	eng.lighting_hdr, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_light_hdr")
	if !ok { engine_destroy(eng); return nil, false }
	eng.lighting, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_lighting")
	if !ok { engine_destroy(eng); return nil, false }
	eng.composite, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Nearest, false, "r2d_composite")
	if !ok { engine_destroy(eng); return nil, false }
	eng.water, ok = create_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Nearest, false, "r2d_water")
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_a, ok = create_rt(ctx, BLOOM_W, BLOOM_H, .RGBA8, .Linear, false, "r2d_bloom_a")
	if !ok { engine_destroy(eng); return nil, false }
	eng.bloom_b, ok = create_rt(ctx, BLOOM_W, BLOOM_H, .RGBA8, .Linear, false, "r2d_bloom_b")
	if !ok { engine_destroy(eng); return nil, false }
	eng.bloom_half_a, ok = create_rt(ctx, BLOOM_HALF_W, BLOOM_HALF_H, .RGBA8, .Linear, false, "r2d_bloom_ha")
	if !ok { engine_destroy(eng); return nil, false }
	eng.bloom_half_b, ok = create_rt(ctx, BLOOM_HALF_W, BLOOM_HALF_H, .RGBA8, .Linear, false, "r2d_bloom_hb")
	if !ok { engine_destroy(eng); return nil, false }

	eng.sprite_buf, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_SPRITES * size_of(Sprite_Instance),
		label  = "r2d_sprites",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.sprite_vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = eng.sprite_buf, size = 4, type = .F32, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, pos_size), divisor = 1},
			{location = 1, buffer = eng.sprite_buf, size = 4, type = .F32, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, uv_rect), divisor = 1},
			{location = 2, buffer = eng.sprite_buf, size = 4, type = .F32, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, tint), divisor = 1},
			{location = 3, buffer = eng.sprite_buf, size = 4, type = .F32, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, emissive), divisor = 1},
			{location = 4, buffer = eng.sprite_buf, size = 4, type = .F32, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, rot_pivot), divisor = 1},
			{location = 5, buffer = eng.sprite_buf, size = 4, type = .U32, integer = true, stride = size_of(Sprite_Instance), offset = offset_of(Sprite_Instance, flags), divisor = 1},
		},
		label = "r2d_sprite_vao",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.light_buf, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_LIGHTS * size_of(Light_2D),
		label  = "r2d_lights",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.light_vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = eng.light_buf, size = 4, type = .F32, stride = size_of(Light_2D), offset = offset_of(Light_2D, pos_rad_int), divisor = 1},
			{location = 1, buffer = eng.light_buf, size = 4, type = .F32, stride = size_of(Light_2D), offset = offset_of(Light_2D, color_exp), divisor = 1},
			{location = 2, buffer = eng.light_buf, size = 4, type = .F32, stride = size_of(Light_2D), offset = offset_of(Light_2D, shape_params), divisor = 1},
			{location = 3, buffer = eng.light_buf, size = 4, type = .F32, stride = size_of(Light_2D), offset = offset_of(Light_2D, soft_spec), divisor = 1},
			{location = 4, buffer = eng.light_buf, size = 4, type = .U32, integer = true, stride = size_of(Light_2D), offset = offset_of(Light_2D, flags), divisor = 1},
		},
		label = "r2d_light_vao",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_pool_buf, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Array,
		usage  = .Dynamic_Draw,
		size   = MAX_WATER_POOLS * size_of(Water_Pool),
		label  = "r2d_water_pools",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_mask_vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = eng.water_pool_buf, size = 4, type = .F32, stride = size_of(Water_Pool), offset = offset_of(Water_Pool, rect_uv), divisor = 1},
		},
		label = "r2d_water_mask_vao",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_pool_vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = eng.water_pool_buf, size = 4, type = .F32, stride = size_of(Water_Pool), offset = offset_of(Water_Pool, rect_uv), divisor = 1},
			{location = 1, buffer = eng.water_pool_buf, size = 4, type = .F32, stride = size_of(Water_Pool), offset = offset_of(Water_Pool, tint_refl), divisor = 1},
			{location = 2, buffer = eng.water_pool_buf, size = 4, type = .F32, stride = size_of(Water_Pool), offset = offset_of(Water_Pool, params), divisor = 1},
		},
		label = "r2d_water_pool_vao",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.impulse_ubo, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Uniform,
		usage  = .Dynamic_Draw,
		size   = MAX_IMPULSES * size_of(Fluid_Impulse),
		label  = "r2d_impulses_ubo",
	})
	if !ok { engine_destroy(eng); return nil, false }

	if !oregl.shader_register_include(ctx, "render2d_common.glsl", GLSL_COMMON) {
		engine_destroy(eng)
		return nil, false
	}

	eng.fluid_vel_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_FLUID_VELOCITY,
		ubos  = {{block_name = "FluidImpulsesBlock", buffer = eng.impulse_ubo}},
		label = "r2d_fluid_vel",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.fluid_project_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_FLUID_PROJECT,
		label = "r2d_fluid_project",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.fluid_den_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_FLUID_DENSITY,
		ubos  = {{block_name = "FluidImpulsesBlock", buffer = eng.impulse_ubo}},
		label = "r2d_fluid_den",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.sprite_mrt_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_SPRITE_MRT,
		frag  = FRAG_SPRITE_MRT,
		vao   = eng.sprite_vao,
		count = 6,
		uniforms = {
			{name = "u_atlas_albedo", value = eng.atlas.albedo, sampler = eng.nearest_smp},
			{name = "u_atlas_emissive", value = eng.atlas.emissive, sampler = eng.nearest_smp},
			{name = "u_atlas_normal", value = eng.atlas.normal, sampler = eng.nearest_smp},
		},
		state = oregl.State_Overrides{
			framebuffer = eng.scene_mrt_fbo,
			viewport    = oregl.Viewport_State{0, 0, INTERNAL_W, INTERNAL_H, false},
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		label = "r2d_sprite_mrt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_mask_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_WATER_MASK,
		frag  = FRAG_WATER_MASK,
		vao   = eng.water_mask_vao,
		count = 6,
		state = oregl.State_Overrides{
			framebuffer = eng.water_mask_fbo,
			viewport    = oregl.Viewport_State{0, 0, INTERNAL_W, INTERNAL_H, false},
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
			color_mask  = [4]bool{false, true, false, false},
		},
		label = "r2d_water_mask",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.shadow_prep_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_SHADOW_PREP,
		label = "r2d_shadow_prep",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_seed_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_JFA_SEED,
		label = "r2d_jfa_seed",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_step_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_JFA_STEP,
		label = "r2d_jfa_step",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_sdf_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_JFA_SDF,
		label = "r2d_jfa_sdf",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_scene_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_RC_SCENE,
		label = "r2d_rc_scene",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_cascade_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_RC_CASCADE,
		label = "r2d_rc_cascade",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_resolve_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_RC_RESOLVE,
		label = "r2d_rc_resolve",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.light_quad_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_LIGHT_QUAD,
		frag  = FRAG_LIGHT_QUAD,
		vao   = eng.light_vao,
		count = 6,
		uniforms = {
			{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
			{name = "u_normal", value = eng.normal_tex, sampler = eng.nearest_smp},
			{name = "u_sdf", value = eng.sdf.tex, sampler = eng.linear_smp},
			{name = "u_shadow", value = eng.shadow_map.tex, sampler = eng.trilinear_smp},
		},
		state = oregl.State_Overrides{
			framebuffer = eng.lighting_hdr.fbo,
			viewport    = oregl.Viewport_State{0, 0, INTERNAL_W, INTERNAL_H, false},
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.Blend_State{enable = true, src_rgb = .One, dst_rgb = .One, src_alpha = .One, dst_alpha = .One, eq_rgb = .Add, eq_alpha = .Add},
		},
		label = "r2d_light_quad",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.lighting_resolve_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_LIGHTING_RESOLVE,
		label = "r2d_lighting_resolve",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.composite_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_COMPOSITE,
		label = "r2d_composite",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_pool_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = VERT_WATER_POOL,
		frag  = FRAG_WATER_POOL,
		vao   = eng.water_pool_vao,
		count = 6,
		uniforms = {
			{name = "u_scene", value = eng.composite.tex, sampler = eng.nearest_smp},
			{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
		},
		state = oregl.State_Overrides{
			framebuffer = eng.water.fbo,
			viewport    = oregl.Viewport_State{0, 0, INTERNAL_W, INTERNAL_H, false},
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		label = "r2d_water_pool",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_extract_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_BLOOM_EXTRACT,
		label = "r2d_bloom_extract",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_blur_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_BLOOM_BLUR,
		label = "r2d_bloom_blur",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_combine_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_BLOOM_COMBINE,
		label = "r2d_bloom_combine",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.present_crt_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = FRAG_PRESENT_CRT,
		label = "r2d_present_crt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.watcher = oregl.shader_watcher_init(ctx, 0.25)
	oregl.shader_watcher_set_base_dir(&eng.watcher, "examples/render2d/shaders")
	_ = oregl.shader_watcher_watch_include(&eng.watcher, "render2d_common.glsl", "render2d_common.glsl")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.fluid_vel_pass, "fluid_velocity.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.fluid_project_pass, "fluid_project.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.fluid_den_pass, "fluid_density.frag")
	_ = oregl.shader_watcher_watch_command(&eng.watcher, eng.sprite_mrt_cmd, "sprite_mrt.vert", "sprite_mrt.frag")
	_ = oregl.shader_watcher_watch_command(&eng.watcher, eng.water_mask_cmd, "water_mask.vert", "water_mask.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.shadow_prep_pass, "shadow_prep.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.jfa_seed_pass, "jfa_seed.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.jfa_step_pass, "jfa_step.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.jfa_sdf_pass, "jfa_sdf.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.rc_scene_pass, "rc_scene.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.rc_cascade_pass, "rc_cascade.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.rc_resolve_pass, "rc_resolve.frag")
	_ = oregl.shader_watcher_watch_command(&eng.watcher, eng.light_quad_cmd, "light_quad.vert", "light_quad.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.lighting_resolve_pass, "lighting_resolve.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.composite_pass, "composite.frag")
	_ = oregl.shader_watcher_watch_command(&eng.watcher, eng.water_pool_cmd, "water_pool.vert", "water_pool.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.bloom_extract_pass, "bloom_extract.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.bloom_blur_pass, "bloom_blur.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.bloom_combine_pass, "bloom_combine.frag")
	_ = oregl.shader_watcher_watch_compute_pass(&eng.watcher, eng.present_crt_pass, "present_crt.frag")

	engine_clear_state_textures(eng)
	return eng, true
}

engine_destroy :: proc(eng: ^Engine) {
	if eng == nil {
		return
	}
	ctx := eng.ctx
	oregl.shader_watcher_destroy(&eng.watcher)

	if ctx != nil {
		oregl.compute_pass_destroy(ctx, &eng.fluid_vel_pass)
		oregl.compute_pass_destroy(ctx, &eng.fluid_project_pass)
		oregl.compute_pass_destroy(ctx, &eng.fluid_den_pass)
		if eng.sprite_mrt_cmd.id != 0 { oregl.command_destroy(ctx, eng.sprite_mrt_cmd) }
		if eng.water_mask_cmd.id != 0 { oregl.command_destroy(ctx, eng.water_mask_cmd) }
		oregl.compute_pass_destroy(ctx, &eng.shadow_prep_pass)
		oregl.compute_pass_destroy(ctx, &eng.jfa_seed_pass)
		oregl.compute_pass_destroy(ctx, &eng.jfa_step_pass)
		oregl.compute_pass_destroy(ctx, &eng.jfa_sdf_pass)
		oregl.compute_pass_destroy(ctx, &eng.rc_scene_pass)
		oregl.compute_pass_destroy(ctx, &eng.rc_cascade_pass)
		oregl.compute_pass_destroy(ctx, &eng.rc_resolve_pass)
		if eng.light_quad_cmd.id != 0 { oregl.command_destroy(ctx, eng.light_quad_cmd) }
		oregl.compute_pass_destroy(ctx, &eng.lighting_resolve_pass)
		oregl.compute_pass_destroy(ctx, &eng.composite_pass)
		if eng.water_pool_cmd.id != 0 { oregl.command_destroy(ctx, eng.water_pool_cmd) }
		oregl.compute_pass_destroy(ctx, &eng.bloom_extract_pass)
		oregl.compute_pass_destroy(ctx, &eng.bloom_blur_pass)
		oregl.compute_pass_destroy(ctx, &eng.bloom_combine_pass)
		oregl.compute_pass_destroy(ctx, &eng.present_crt_pass)

		if eng.sprite_vao.id != 0 { oregl.vao_destroy(ctx, eng.sprite_vao) }
		if eng.sprite_buf.id != 0 { oregl.buffer_destroy(ctx, eng.sprite_buf) }
		if eng.light_vao.id != 0 { oregl.vao_destroy(ctx, eng.light_vao) }
		if eng.light_buf.id != 0 { oregl.buffer_destroy(ctx, eng.light_buf) }
		if eng.water_mask_vao.id != 0 { oregl.vao_destroy(ctx, eng.water_mask_vao) }
		if eng.water_pool_vao.id != 0 { oregl.vao_destroy(ctx, eng.water_pool_vao) }
		if eng.water_pool_buf.id != 0 { oregl.buffer_destroy(ctx, eng.water_pool_buf) }
		if eng.impulse_ubo.id != 0 { oregl.buffer_destroy(ctx, eng.impulse_ubo) }

		destroy_rt(ctx, &eng.vel[0])
		destroy_rt(ctx, &eng.vel[1])
		destroy_rt(ctx, &eng.vel_tmp)
		destroy_rt(ctx, &eng.den[0])
		destroy_rt(ctx, &eng.den[1])

		if eng.scene_mrt_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.scene_mrt_fbo) }
		if eng.water_mask_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.water_mask_fbo) }
		if eng.albedo_tex.id != 0 { oregl.texture_destroy(ctx, eng.albedo_tex) }
		if eng.emissive_tex.id != 0 { oregl.texture_destroy(ctx, eng.emissive_tex) }
		if eng.normal_tex.id != 0 { oregl.texture_destroy(ctx, eng.normal_tex) }
		if eng.occluder_tex.id != 0 { oregl.texture_destroy(ctx, eng.occluder_tex) }

		destroy_rt(ctx, &eng.shadow_map)
		destroy_rt(ctx, &eng.jfa[0])
		destroy_rt(ctx, &eng.jfa[1])
		destroy_rt(ctx, &eng.sdf)
		destroy_rt(ctx, &eng.rc_scene)
		destroy_rt(ctx, &eng.rc_cascade[0])
		destroy_rt(ctx, &eng.rc_cascade[1])
		destroy_rt(ctx, &eng.prev_lit)
		destroy_rt(ctx, &eng.lighting_hdr)
		destroy_rt(ctx, &eng.lighting)
		destroy_rt(ctx, &eng.composite)
		destroy_rt(ctx, &eng.water)
		destroy_rt(ctx, &eng.bloom_a)
		destroy_rt(ctx, &eng.bloom_b)
		destroy_rt(ctx, &eng.bloom_half_a)
		destroy_rt(ctx, &eng.bloom_half_b)

		destroy_sprite_atlas(ctx, &eng.atlas)

		if eng.nearest_smp.id != 0 { oregl.sampler_destroy(ctx, eng.nearest_smp) }
		if eng.linear_smp.id != 0 { oregl.sampler_destroy(ctx, eng.linear_smp) }
		if eng.trilinear_smp.id != 0 { oregl.sampler_destroy(ctx, eng.trilinear_smp) }
	}

	destroy_app_state(&eng.state)
	free(eng)
}

engine_resize :: proc(eng: ^Engine, width, height: i32) {
	if eng == nil || width <= 0 || height <= 0 {
		return
	}
	eng.screen_w = width
	eng.screen_h = height
	oregl.resize(eng.ctx, width, height)
}

engine_on_context_restored :: proc(eng: ^Engine) {
	if eng == nil {
		return
	}
	eng.state.ping_idx = 0
	eng.state.frame_count = 0
	engine_clear_state_textures(eng)
}

@(private="file")
selected_inspect_texture :: proc(eng: ^Engine) -> (oregl.Texture_Handle, oregl.Sampler_Handle) {
	cur := eng.state.ping_idx
	switch eng.state.config.inspect_pass {
	case .Fluid_Velocity: return eng.vel[cur].tex, eng.linear_smp
	case .Fluid_Density:  return eng.den[cur].tex, eng.linear_smp
	case .Scene_Albedo:   return eng.albedo_tex, eng.nearest_smp
	case .Scene_Emissive: return eng.emissive_tex, eng.nearest_smp
	case .Scene_Normal:   return eng.normal_tex, eng.nearest_smp
	case .Scene_Occluder: return eng.occluder_tex, eng.nearest_smp
	case .Shadow_Map:     return eng.shadow_map.tex, eng.nearest_smp
	case .JFA_SDF:        return eng.sdf.tex, eng.nearest_smp
	case .Lighting_2D:    return eng.lighting.tex, eng.nearest_smp
	case .Lit_Composite:  return eng.composite.tex, eng.nearest_smp
	case .Water_Reflect:  return eng.water.tex, eng.nearest_smp
	case .Bloom_Pyramid:  return eng.bloom_b.tex, eng.linear_smp
	case .Final_CRT:      return eng.water.tex, eng.nearest_smp
	}
	return eng.water.tex, eng.nearest_smp
}

@(private="file")
run_jfa_passes :: proc(eng: ^Engine, include_emissive: bool) -> (int, bool) {
	ctx := eng.ctx
	inc_i := include_emissive ? i32(1) : i32(0)
	if !oregl.compute_pass_dispatch(ctx, eng.jfa_seed_pass, eng.jfa[0].fbo, {
		{name = "u_include_emissive", value = inc_i},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
		{name = "u_emissive", value = eng.emissive_tex, sampler = eng.nearest_smp},
	}) {
		return 0, false
	}

	read_j := 0
	steps := [9]i32{256, 128, 64, 32, 16, 8, 4, 2, 1}
	for s in steps {
		write_j := 1 - read_j
		if !oregl.compute_pass_dispatch(ctx, eng.jfa_step_pass, eng.jfa[write_j].fbo, {
			{name = "u_step_px", value = s},
			{name = "u_jfa", value = eng.jfa[read_j].tex, sampler = eng.nearest_smp},
		}) {
			return 0, false
		}
		read_j = write_j
	}

	if !oregl.compute_pass_dispatch(ctx, eng.jfa_sdf_pass, eng.sdf.fbo, {
		{name = "u_jfa", value = eng.jfa[read_j].tex, sampler = eng.nearest_smp},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
	}) {
		return 0, false
	}

	return 11, true
}

engine_render_present :: proc(eng: ^Engine) -> bool {
	ctx := eng.ctx
	st := &eng.state
	cfg := st.config
	flags_u32 := transmute(u32)config_to_flags(cfg)
	sel_tex, sel_smp := selected_inspect_texture(eng)
	return oregl.compute_pass_present(ctx, eng.present_crt_pass, {
		{name = "u_bloom_strength", value = cfg.bloom_intensity},
		{name = "u_crt_strength", value = cfg.crt_strength},
		{name = "u_time", value = st.time},
		{name = "u_inspect_pass", value = u32(cfg.inspect_pass)},
		{name = "u_screen_size", value = [2]f32{f32(eng.screen_w), f32(eng.screen_h)}},
		{name = "u_flags", value = flags_u32},
		{name = "u_grain_strength", value = cfg.film_grain_strength},
		{name = "u_main", value = sel_tex, sampler = sel_smp},
		{name = "u_bloom", value = eng.bloom_b.tex, sampler = eng.linear_smp},
	}, nil, oregl.Viewport_State{0, 0, eng.screen_w, eng.screen_h, false})
}

engine_render_frame :: proc(eng: ^Engine, dt: f32) -> bool {
	if eng == nil || eng.ctx == nil || eng.ctx.context_lost {
		return false
	}
	ctx := eng.ctx
	st := &eng.state

	oregl.begin_frame(ctx, f64(dt))
	_, _ = oregl.shader_watcher_poll(&eng.watcher, f64(dt))

	build_frame_batches(
		&st.world,
		st,
		&eng.atlas,
		&st.batch_sprites,
		&st.batch_lights,
		&st.batch_impulses,
		&st.batch_pools,
	)
	st.last_sprites = len(st.batch_sprites)
	st.last_lights = len(st.batch_lights)
	st.last_impulses = len(st.batch_impulses)
	st.last_pools = len(st.batch_pools)

	capture_trace := (st.frame_count % 20) == 0
	if capture_trace {
		st.trace_count = 0
		push_trace_line(st, "Upload Buffers (%d sp, %d lt, %d imp, %d wtr)", st.last_sprites, st.last_lights, st.last_impulses, st.last_pools)
	}

	if len(st.batch_sprites) > 0 {
		_ = oregl.buffer_subdata(ctx, eng.sprite_buf, slice.to_bytes(st.batch_sprites[:]), 0)
	}
	if len(st.batch_lights) > 0 {
		_ = oregl.buffer_subdata(ctx, eng.light_buf, slice.to_bytes(st.batch_lights[:]), 0)
	}
	if len(st.batch_pools) > 0 {
		_ = oregl.buffer_subdata(ctx, eng.water_pool_buf, slice.to_bytes(st.batch_pools[:]), 0)
	}
	if len(st.batch_impulses) > 0 {
		_ = oregl.buffer_subdata(ctx, eng.impulse_ubo, slice.to_bytes(st.batch_impulses[:]), 0)
	}

	read_i := st.ping_idx
	write_i := 1 - st.ping_idx
	cfg := st.config
	flags_u32 := transmute(u32)config_to_flags(cfg)
	init_frame_i := st.frame_count == 0 ? i32(1) : i32(0)
	impulse_count_u := u32(len(st.batch_impulses))

	if !oregl.compute_pass_dispatch(ctx, eng.fluid_vel_pass, eng.vel_tmp.fbo, {
		{name = "u_time", value = st.time},
		{name = "u_dt", value = dt},
		{name = "u_flags", value = flags_u32},
		{name = "u_init_frame", value = init_frame_i},
		{name = "u_impulse_count", value = impulse_count_u},
		{name = "u_prev_vel", value = eng.vel[read_i].tex, sampler = eng.linear_smp},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
	}) {
		return false
	}
	if capture_trace { push_trace_line(st, "01A FluidVelocity (160x90) -> FluidVel_Tmp") }

	if !oregl.compute_pass_dispatch(ctx, eng.fluid_project_pass, eng.vel[write_i].fbo, {
		{name = "u_dt", value = dt},
		{name = "u_flags", value = flags_u32},
		{name = "u_init_frame", value = init_frame_i},
		{name = "u_vel", value = eng.vel_tmp.tex, sampler = eng.linear_smp},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
	}) {
		return false
	}
	if capture_trace { push_trace_line(st, "01B FluidProject  (160x90) -> FluidVel_%d", write_i) }

	if !oregl.compute_pass_dispatch(ctx, eng.fluid_den_pass, eng.den[write_i].fbo, {
		{name = "u_dt", value = dt},
		{name = "u_dissipation", value = cfg.smoke_dissipation},
		{name = "u_flags", value = flags_u32},
		{name = "u_init_frame", value = init_frame_i},
		{name = "u_impulse_count", value = impulse_count_u},
		{name = "u_prev_den", value = eng.den[read_i].tex, sampler = eng.linear_smp},
		{name = "u_vel", value = eng.vel[write_i].tex, sampler = eng.linear_smp},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
	}) {
		return false
	}
	if capture_trace { push_trace_line(st, "01C FluidDensity  (160x90) -> FluidDen_%d", write_i) }

	st.ping_idx = write_i

	oregl.clear_color_attachment_f32(ctx, eng.scene_mrt_fbo, 0, {0.055, 0.075, 0.115, 1.0})
	oregl.clear_color_attachment_f32(ctx, eng.scene_mrt_fbo, 1, {0.0, 0.0, 0.0, 1.0})
	oregl.clear_color_attachment_f32(ctx, eng.scene_mrt_fbo, 2, {0.5, 0.5, 1.0, 1.0})
	oregl.clear_color_attachment_f32(ctx, eng.scene_mrt_fbo, 3, {0.0, 0.0, 0.0, 1.0})

	if len(st.batch_sprites) > 0 {
		player_px := [2]f32{st.player.pos.x * f32(INTERNAL_W), st.player.pos.y * f32(INTERNAL_H)}
		inv_res := [2]f32{1.0 / f32(INTERNAL_W), 1.0 / f32(INTERNAL_H)}
		if !oregl.draw(ctx, eng.sprite_mrt_cmd, oregl.Draw_Args{
			uniforms = {
				{name = "u_time", value = st.time},
				{name = "u_camera_px", value = st.camera_px},
				{name = "u_player_px", value = player_px},
				{name = "u_inv_res", value = inv_res},
				{name = "u_vel", value = eng.vel[write_i].tex, sampler = eng.linear_smp},
			},
			instances = i32(len(st.batch_sprites)),
		}) {
			return false
		}
	}

	if len(st.batch_pools) > 0 {
		if !oregl.draw(ctx, eng.water_mask_cmd, oregl.Draw_Args{
			instances = i32(len(st.batch_pools)),
		}) {
			return false
		}
	}
	if capture_trace { push_trace_line(st, "02  SceneMRT x4   (%d sprites + %d pools)", len(st.batch_sprites), len(st.batch_pools)) }

	pass_count := 4

	need_shadow_map := cfg.lighting_mode == .Generic_Raymarch || cfg.inspect_pass == .Shadow_Map
	if need_shadow_map {
		if !oregl.compute_pass_dispatch(ctx, eng.shadow_prep_pass, eng.shadow_map.fbo, {
			{name = "u_albedo", value = eng.albedo_tex, sampler = eng.nearest_smp},
			{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
		}) {
			return false
		}
		if !oregl.texture_generate_mipmaps(ctx, eng.shadow_map.tex) {
			return false
		}
		pass_count += 1
		if capture_trace { push_trace_line(st, "03S ShadowPrepMip (5 mips) -> Shadow_Map") }
	}

	need_jfa := cfg.lighting_mode == .JFA_SDF || cfg.lighting_mode == .Radiance_Cascades || cfg.inspect_pass == .JFA_SDF
	if need_jfa {
		include_emi := cfg.lighting_mode == .Radiance_Cascades
		jfa_passes, jok := run_jfa_passes(eng, include_emi)
		if !jok {
			return false
		}
		pass_count += jfa_passes
		if capture_trace { push_trace_line(st, "03J JFA 2D SDF    (11 passes, emi=%d) -> JFA_SDF", include_emi ? 1 : 0) }
	}

	if cfg.lighting_mode == .Radiance_Cascades {
		has_prev_i := st.frame_count > 1 ? i32(1) : i32(0)
		if !oregl.compute_pass_dispatch(ctx, eng.rc_scene_pass, eng.rc_scene.fbo, {
			{name = "u_emissive_boost", value = cfg.rc_emissive_boost},
			{name = "u_bounce_strength", value = cfg.rc_bounce},
			{name = "u_has_prev_lit", value = has_prev_i},
			{name = "u_albedo", value = eng.albedo_tex, sampler = eng.nearest_smp},
			{name = "u_emissive", value = eng.emissive_tex, sampler = eng.nearest_smp},
			{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
			{name = "u_prev_lit", value = eng.prev_lit.tex, sampler = eng.nearest_smp},
		}) {
			return false
		}
		pass_count += 1

		rc_read := 0
		for c_rev in 0 ..< RC_CASCADES {
			c := u32(RC_CASCADES - 1 - c_rev)
			rc_write := 1 - rc_read
			t_start, t_end := rc_cascade_interval(c)
			up_t_start := t_end
			if c + 1 < u32(RC_CASCADES) {
				up_t_start, _ = rc_cascade_interval(c + 1)
			}
			if !oregl.compute_pass_dispatch(ctx, eng.rc_cascade_pass, eng.rc_cascade[rc_write].fbo, {
				{name = "u_cascade_idx", value = c},
				{name = "u_cascade_count", value = u32(RC_CASCADES)},
				{name = "u_probe_step", value = u32(1) << c},
				{name = "u_angle_dim", value = u32(2) << c},
				{name = "u_t_start", value = t_start},
				{name = "u_t_end", value = t_end},
				{name = "u_up_t_start", value = up_t_start},
				{name = "u_rc_scene", value = eng.rc_scene.tex, sampler = eng.nearest_smp},
				{name = "u_sdf", value = eng.sdf.tex, sampler = eng.linear_smp},
				{name = "u_upper_cascade", value = eng.rc_cascade[rc_read].tex, sampler = eng.nearest_smp},
			}) {
				return false
			}
			rc_read = rc_write
			pass_count += 1
		}

		if !oregl.compute_pass_dispatch(ctx, eng.rc_resolve_pass, eng.lighting_hdr.fbo, {
			{name = "u_ambient", value = cfg.ambient_darkness},
			{name = "u_flags", value = flags_u32},
			{name = "u_c0", value = eng.rc_cascade[rc_read].tex, sampler = eng.nearest_smp},
			{name = "u_occluder", value = eng.occluder_tex, sampler = eng.nearest_smp},
			{name = "u_normal", value = eng.normal_tex, sampler = eng.nearest_smp},
			{name = "u_sdf", value = eng.sdf.tex, sampler = eng.linear_smp},
		}) {
			return false
		}
		pass_count += 1
		if capture_trace { push_trace_line(st, "03R RadianceCasc  (5x 640x384 + resolve) -> Lighting_HDR") }
	} else {
		amb := [4]f32{0.55 * cfg.ambient_darkness, 0.72 * cfg.ambient_darkness, 1.0 * cfg.ambient_darkness, 1.0}
		oregl.clear_color_attachment_f32(ctx, eng.lighting_hdr.fbo, 0, amb)
		if len(st.batch_lights) > 0 {
			if !oregl.draw(ctx, eng.light_quad_cmd, oregl.Draw_Args{
				uniforms = {
					{name = "u_flags", value = flags_u32},
					{name = "u_lighting_mode", value = u32(cfg.lighting_mode)},
					{name = "u_sdf_softness", value = cfg.sdf_softness},
					{name = "u_generic_softness", value = cfg.generic_softness},
					{name = "u_generic_absorption", value = cfg.generic_absorption},
					{name = "u_generic_step_px", value = cfg.generic_step_px},
				},
				instances = i32(len(st.batch_lights)),
			}) {
				return false
			}
		}
		pass_count += 1
		if capture_trace { push_trace_line(st, "03A LightQuadsHDR (%d quads, mode=%d) -> Lighting_HDR", len(st.batch_lights), int(cfg.lighting_mode)) }
	}

	if !oregl.compute_pass_dispatch(ctx, eng.lighting_resolve_pass, eng.lighting.fbo, {
		{name = "u_flags", value = flags_u32},
		{name = "u_lighting_mode", value = u32(cfg.lighting_mode)},
		{name = "u_sdf_ao_strength", value = cfg.sdf_ao_strength},
		{name = "u_light_hdr", value = eng.lighting_hdr.tex, sampler = eng.nearest_smp},
		{name = "u_smoke", value = eng.den[write_i].tex, sampler = eng.linear_smp},
		{name = "u_sdf", value = eng.sdf.tex, sampler = eng.nearest_smp},
	}) {
		return false
	}
	pass_count += 1
	if capture_trace { push_trace_line(st, "03B LightResolve  (320x180F) -> Lighting_2D") }

	half_rad := math.to_radians(cfg.vision_cone_deg * 0.5)
	cone_params := [4]f32{math.cos(half_rad * 0.52), math.cos(half_rad), 0.185, cfg.fog_dim}
	if !oregl.compute_pass_dispatch(ctx, eng.composite_pass, eng.composite.fbo, {
		{name = "u_eye_pos_uv", value = st.player.pos},
		{name = "u_aim_dir", value = st.darkwood.aim_dir},
		{name = "u_cone_params", value = cone_params},
		{name = "u_flags", value = flags_u32},
		{name = "u_albedo", value = eng.albedo_tex, sampler = eng.nearest_smp},
		{name = "u_light", value = eng.lighting.tex, sampler = eng.nearest_smp},
		{name = "u_emissive", value = eng.emissive_tex, sampler = eng.nearest_smp},
		{name = "u_smoke", value = eng.den[write_i].tex, sampler = eng.linear_smp},
		{name = "u_occluder", value = eng.occluder_tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	pass_count += 1
	if capture_trace { push_trace_line(st, "04  Composite     (320x180) -> Lit_Composite") }

	if cfg.lighting_mode == .Radiance_Cascades {
		_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
			src_fbo = eng.lighting_hdr.fbo,
			dst_fbo = eng.prev_lit.fbo,
			color   = true,
			filter  = .Nearest,
		})
	}

	_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
		src_fbo = eng.composite.fbo,
		dst_fbo = eng.water.fbo,
		color   = true,
		filter  = .Nearest,
	})
	if cfg.enable_water && len(st.batch_pools) > 0 {
		if !oregl.draw(ctx, eng.water_pool_cmd, oregl.Draw_Args{
			uniforms = {
				{name = "u_time", value = st.time},
				{name = "u_flags", value = flags_u32},
				{name = "u_vel", value = eng.vel[write_i].tex, sampler = eng.linear_smp},
			},
			instances = i32(len(st.batch_pools)),
		}) {
			return false
		}
	}
	if capture_trace { push_trace_line(st, "05  WaterPools    (%d pools) -> Water_Reflected", len(st.batch_pools)) }

	if !oregl.compute_pass_dispatch(ctx, eng.bloom_extract_pass, eng.bloom_a.fbo, {
		{name = "u_scene", value = eng.water.tex, sampler = eng.linear_smp},
		{name = "u_emissive", value = eng.emissive_tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_b.fbo, {
		{name = "u_dir_texel", value = [2]f32{1.0 / f32(BLOOM_W), 0.0}},
		{name = "u_src", value = eng.bloom_a.tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_a.fbo, {
		{name = "u_dir_texel", value = [2]f32{0.0, 1.0 / f32(BLOOM_H)}},
		{name = "u_src", value = eng.bloom_b.tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_half_a.fbo, {
		{name = "u_dir_texel", value = [2]f32{1.0 / f32(BLOOM_HALF_W), 0.0}},
		{name = "u_src", value = eng.bloom_a.tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_half_b.fbo, {
		{name = "u_dir_texel", value = [2]f32{0.0, 1.0 / f32(BLOOM_HALF_H)}},
		{name = "u_src", value = eng.bloom_half_a.tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_combine_pass, eng.bloom_b.fbo, {
		{name = "u_tight", value = eng.bloom_a.tex, sampler = eng.linear_smp},
		{name = "u_wide", value = eng.bloom_half_b.tex, sampler = eng.linear_smp},
	}) {
		return false
	}
	if capture_trace { push_trace_line(st, "06  BloomPyramid  (160->80->160) -> Bloom_160_B") }

	if !engine_render_present(eng) {
		return false
	}

	st.last_pass_count = pass_count + 8
	if capture_trace {
		push_trace_line(st, "07  PresentCRT    (%dx%d) -> Screen", eng.screen_w, eng.screen_h)
	}
	st.frame_count += 1
	return true
}

engine_step_and_render :: proc(eng: ^Engine, dt: f32) -> bool {
	if eng == nil || eng.ctx == nil || eng.ctx.context_lost {
		return false
	}
	clamped_dt := clamp(dt, f32(0.0005), f32(0.05))
	update_simulation(&eng.state, clamped_dt)
	return engine_render_frame(eng, clamped_dt)
}

engine_run_smoke_verification :: proc(eng: ^Engine) -> (passed: bool, gl_err: u32) {
	if eng == nil || eng.ctx == nil {
		return false, 0
	}
	saved_room := eng.state.config.room_id
	saved_mode := eng.state.config.lighting_mode
	saved_pass := eng.state.config.inspect_pass
	dt := f32(1.0 / 60.0)

	modes := [4]Lighting_Mode{.Raymarch_28, .JFA_SDF, .Radiance_Cascades, .Generic_Raymarch}
	all_ok := true
	pixels: [16 * 16 * 4]u8

	for room in 0 ..< ROOM_COUNT {
		switch_room(&eng.state, eng, room)
		eng.state.config.lighting_mode = modes[room]
		for _ in 0 ..< 4 {
			if !engine_step_and_render(eng, dt) {
				all_ok = false
				break
			}
		}
		if !all_ok {
			break
		}
		if !oregl.read_pixels(eng.ctx, oregl.Read_Options{
			x           = INTERNAL_W / 2 - 8,
			y           = INTERNAL_H / 2 - 8,
			width       = 16,
			height      = 16,
			framebuffer = eng.water.fbo,
		}, pixels[:]) {
			all_ok = false
			break
		}
		nonzero := 0
		for i := 0; i < len(pixels); i += 4 {
			if pixels[i] > 2 || pixels[i + 1] > 2 || pixels[i + 2] > 2 {
				nonzero += 1
			}
		}
		if nonzero == 0 {
			all_ok = false
			break
		}
	}

	if all_ok {
		for p in Inspect_Pass {
			eng.state.config.inspect_pass = p
			if !engine_render_present(eng) {
				all_ok = false
				break
			}
		}
	}

	switch_room(&eng.state, eng, saved_room)
	eng.state.config.lighting_mode = saved_mode
	eng.state.config.inspect_pass = saved_pass
	_ = engine_step_and_render(eng, dt)

	gl_err = u32(oregl.get_error(eng.ctx))
	return all_ok && gl_err == 0, gl_err
}
