package render2d

import "core:fmt"
import "core:math"
import oregl "../../oregl"

Engine :: struct {
	ctx:      ^oregl.Context,
	state:    App_State,
	atlas:    Sprite_Atlas,
	screen_w: i32,
	screen_h: i32,
	jfa_fmt:  oregl.Texture_Format,
	hdr_fmt:  oregl.Texture_Format,

	nearest_smp:   oregl.Sampler_Handle,
	linear_smp:    oregl.Sampler_Handle,
	trilinear_smp: oregl.Sampler_Handle,

	vel:         oregl.Ping_Pong,
	vel_tmp_fbo: oregl.Framebuffer_Handle,
	den:         oregl.Ping_Pong,

	scene_mrt_fbo:  oregl.Framebuffer_Handle,
	water_mask_fbo: oregl.Framebuffer_Handle,

	shadow_map_fbo:   oregl.Framebuffer_Handle,
	jfa:              oregl.Ping_Pong,
	sdf_fbo:          oregl.Framebuffer_Handle,
	rc_scene_fbo:     oregl.Framebuffer_Handle,
	rc_cascade:       oregl.Ping_Pong,
	prev_lit_fbo:     oregl.Framebuffer_Handle,
	lighting_hdr_fbo: oregl.Framebuffer_Handle,
	lighting_fbo:     oregl.Framebuffer_Handle,
	composite_fbo:    oregl.Framebuffer_Handle,
	water_fbo:        oregl.Framebuffer_Handle,
	bloom_a_fbo:      oregl.Framebuffer_Handle,
	bloom_b_fbo:      oregl.Framebuffer_Handle,
	bloom_half_a_fbo: oregl.Framebuffer_Handle,
	bloom_half_b_fbo: oregl.Framebuffer_Handle,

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

	fluid_accum: f32,
	watcher:     oregl.Shader_Watcher,
}

@(private="file")
create_fbo_rt :: proc(
	ctx:    ^oregl.Context,
	w, h:   i32,
	fmt:    oregl.Texture_Format,
	filter: oregl.Filter_Mode,
	mipmap: bool,
	label:  string,
) -> (oregl.Framebuffer_Handle, bool) {
	return oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = w,
		height       = h,
		color_format = fmt,
		color_filter = filter,
		color_wrap   = .Clamp_To_Edge,
		color_mipmap = mipmap,
		label        = label,
	})
}

@(private="file")
render2d_on_shader_reload :: proc(ev: oregl.Shader_Reload_Event, user_data: rawptr) {
	if !ev.ok {
		fmt.eprintfln("[render2d] shader reload failed (%v %s %s): %s", ev.kind, ev.label, ev.path, ev.error)
	}
}

engine_clear_state_textures :: proc(eng: ^Engine) {
	if eng == nil || eng.ctx == nil {
		return
	}
	ctx := eng.ctx
	vel_clr := [4]f32{0.5, 0.5, 0.0, 1.0}
	zero_clr := [4]f32{0.0, 0.0, 0.0, 1.0}
	oregl.ping_pong_clear(ctx, &eng.vel, vel_clr)
	oregl.clear_color_attachment_f32(ctx, eng.vel_tmp_fbo, 0, vel_clr)
	oregl.ping_pong_clear(ctx, &eng.den, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.water_mask_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.prev_lit_fbo, 0, zero_clr)
	oregl.ping_pong_clear(ctx, &eng.rc_cascade, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.sdf_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.lighting_hdr_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.lighting_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.composite_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.water_fbo, 0, zero_clr)
	oregl.clear_color_attachment_f32(ctx, eng.shadow_map_fbo, 0, zero_clr)
	eng.fluid_accum = 0.0
}

engine_init :: proc(ctx: ^oregl.Context, width, height: i32, room_id := 0) -> (^Engine, bool) {
	eng := new(Engine)
	eng.ctx = ctx
	eng.screen_w = max(width, 1)
	eng.screen_h = max(height, 1)
	init_app_state(&eng.state, room_id)

	eng.jfa_fmt, _ = oregl.choose_color_format(ctx, .RG16F, .RGBA16F, .RGBA8)
	eng.hdr_fmt, _ = oregl.choose_color_format(ctx, .RGBA16F, .RGBA8)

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

	eng.vel, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = FLUID_W,
		height = FLUID_H,
		format = .RGBA8,
		filter = .Linear,
		wrap   = .Clamp_To_Edge,
		label  = "r2d_vel",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.vel_tmp_fbo, ok = create_fbo_rt(ctx, FLUID_W, FLUID_H, .RGBA8, .Linear, false, "r2d_vel_tmp")
	if !ok { engine_destroy(eng); return nil, false }

	eng.den, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = FLUID_W,
		height = FLUID_H,
		format = .RGBA8,
		filter = .Linear,
		wrap   = .Clamp_To_Edge,
		label  = "r2d_den",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.scene_mrt_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = INTERNAL_W,
		height       = INTERNAL_H,
		color_count  = 4,
		color_format = .RGBA8,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
		label        = "r2d_scene_mrt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_mask_fbo, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = INTERNAL_W,
		height = INTERNAL_H,
		colors = {{texture = oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 3)}},
		label  = "r2d_water_mask",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.shadow_map_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Linear, true, "r2d_shadow_map")
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = INTERNAL_W,
		height = INTERNAL_H,
		format = eng.jfa_fmt,
		filter = .Nearest,
		wrap   = .Clamp_To_Edge,
		label  = "r2d_jfa",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.sdf_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, eng.jfa_fmt, .Linear, false, "r2d_sdf")
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_scene_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_rc_scene")
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_cascade, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = RC_ATLAS_W,
		height = RC_ATLAS_H,
		format = eng.hdr_fmt,
		filter = .Nearest,
		wrap   = .Clamp_To_Edge,
		label  = "r2d_rc_cascade",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.prev_lit_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_prev_lit")
	if !ok { engine_destroy(eng); return nil, false }

	eng.lighting_hdr_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_light_hdr")
	if !ok { engine_destroy(eng); return nil, false }

	eng.lighting_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, eng.hdr_fmt, .Nearest, false, "r2d_lighting")
	if !ok { engine_destroy(eng); return nil, false }

	eng.composite_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Nearest, false, "r2d_composite")
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_fbo, ok = create_fbo_rt(ctx, INTERNAL_W, INTERNAL_H, .RGBA8, .Nearest, false, "r2d_water")
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_a_fbo, ok = create_fbo_rt(ctx, BLOOM_W, BLOOM_H, .RGBA8, .Linear, false, "r2d_bloom_a")
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_b_fbo, ok = create_fbo_rt(ctx, BLOOM_W, BLOOM_H, .RGBA8, .Linear, false, "r2d_bloom_b")
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_half_a_fbo, ok = create_fbo_rt(ctx, BLOOM_HALF_W, BLOOM_HALF_H, .RGBA8, .Linear, false, "r2d_bloom_ha")
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_half_b_fbo, ok = create_fbo_rt(ctx, BLOOM_HALF_W, BLOOM_HALF_H, .RGBA8, .Linear, false, "r2d_bloom_hb")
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

	wp_attrs, wp_ok := oregl.attributes_from_struct(Water_Pool, eng.water_pool_buf, 0, 1)
	if !wp_ok { engine_destroy(eng); return nil, false }
	eng.water_pool_vao, ok = oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = wp_attrs,
		label      = "r2d_water_pool_vao",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.impulse_ubo, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Uniform,
		usage  = .Dynamic_Draw,
		size   = size_of(FluidImpulsesBlock_UBO),
		label  = "r2d_impulses_ubo",
	})
	if !ok { engine_destroy(eng); return nil, false }

	if !shdc_register_includes(ctx) {
		engine_destroy(eng)
		return nil, false
	}

	eng.fluid_vel_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_FLUID_VELOCITY,
		ubos  = {{block_name = UB_FLUID_IMPULSES_BLOCK, buffer = eng.impulse_ubo}},
		label = "r2d_fluid_vel",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.fluid_project_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_FLUID_PROJECT,
		label = "r2d_fluid_project",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.fluid_den_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_FLUID_DENSITY,
		ubos  = {{block_name = UB_FLUID_IMPULSES_BLOCK, buffer = eng.impulse_ubo}},
		label = "r2d_fluid_den",
	})
	if !ok { engine_destroy(eng); return nil, false }

	sprite_static := sprite_mrt_bindings({
		u_atlas_albedo   = {eng.atlas.albedo, eng.nearest_smp},
		u_atlas_emissive = {eng.atlas.emissive, eng.nearest_smp},
		u_atlas_normal   = {eng.atlas.normal, eng.nearest_smp},
	})
	eng.sprite_mrt_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert     = SHDC_VERT_SPRITE_MRT,
		frag     = SHDC_FRAG_SPRITE_MRT,
		vao      = eng.sprite_vao,
		count    = 6,
		uniforms = sprite_static[:],
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = false, mask = false),
			cull  = oregl.cull_state(enable = false),
			blend = oregl.blend_disabled(),
		},
		label = "r2d_sprite_mrt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.water_mask_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert  = SHDC_VERT_WATER_MASK,
		frag  = SHDC_FRAG_WATER_MASK,
		vao   = eng.water_mask_vao,
		count = 6,
		state = oregl.State_Overrides{
			framebuffer = eng.water_mask_fbo,
			viewport    = oregl.viewport_state(0, 0, INTERNAL_W, INTERNAL_H),
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
			color_mask  = [4]bool{false, true, false, false},
		},
		label = "r2d_water_mask",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.shadow_prep_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_SHADOW_PREP,
		label = "r2d_shadow_prep",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_seed_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_JFA_SEED,
		label = "r2d_jfa_seed",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_step_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_JFA_STEP,
		label = "r2d_jfa_step",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.jfa_sdf_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_JFA_SDF,
		label = "r2d_jfa_sdf",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_scene_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_RC_SCENE,
		label = "r2d_rc_scene",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_cascade_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_RC_CASCADE,
		label = "r2d_rc_cascade",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.rc_resolve_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_RC_RESOLVE,
		label = "r2d_rc_resolve",
	})
	if !ok { engine_destroy(eng); return nil, false }

	normal_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 2)
	occluder_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 3)

	light_static := light_quad_bindings({
		u_occluder = {occluder_tex, eng.nearest_smp},
		u_normal   = {normal_tex, eng.nearest_smp},
		u_sdf      = {eng.sdf_fbo, eng.linear_smp},
		u_shadow   = {eng.shadow_map_fbo, eng.trilinear_smp},
	})
	eng.light_quad_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert     = SHDC_VERT_LIGHT_QUAD,
		frag     = SHDC_FRAG_LIGHT_QUAD,
		vao      = eng.light_vao,
		count    = 6,
		uniforms = light_static[:],
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = false, mask = false),
			cull  = oregl.cull_state(enable = false),
			blend = oregl.blend_additive_one(),
		},
		label = "r2d_light_quad",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.lighting_resolve_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_LIGHTING_RESOLVE,
		label = "r2d_lighting_resolve",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.composite_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_COMPOSITE,
		label = "r2d_composite",
	})
	if !ok { engine_destroy(eng); return nil, false }

	water_static := water_pool_bindings({
		u_scene    = {eng.composite_fbo, eng.nearest_smp},
		u_occluder = {occluder_tex, eng.nearest_smp},
	})
	eng.water_pool_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert     = SHDC_VERT_WATER_POOL,
		frag     = SHDC_FRAG_WATER_POOL,
		vao      = eng.water_pool_vao,
		count    = 6,
		uniforms = water_static[:],
		state = oregl.State_Overrides{
			framebuffer = eng.water_fbo,
			viewport    = oregl.viewport_state(0, 0, INTERNAL_W, INTERNAL_H),
			depth       = oregl.depth_state(enable = false, mask = false),
			cull        = oregl.cull_state(enable = false),
			blend       = oregl.blend_disabled(),
		},
		label = "r2d_water_pool",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_extract_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_BLOOM_EXTRACT,
		label = "r2d_bloom_extract",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_blur_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_BLOOM_BLUR,
		label = "r2d_bloom_blur",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.bloom_combine_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_BLOOM_COMBINE,
		label = "r2d_bloom_combine",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.present_crt_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = SHDC_FRAG_PRESENT_CRT,
		label = "r2d_present_crt",
	})
	if !ok { engine_destroy(eng); return nil, false }

	eng.watcher = oregl.shader_watcher_init(ctx, 0.25)
	oregl.shader_watcher_set_base_dir(&eng.watcher, SHDC_SHADER_DIR)
	oregl.shader_watcher_set_callback(&eng.watcher, render2d_on_shader_reload)
	_ = oregl.shader_watcher_watch_includes_dir(&eng.watcher)
	_ = oregl.shader_watcher_watch_batch(&eng.watcher, {
		shdc_watch_fluid_velocity(eng.fluid_vel_pass),
		shdc_watch_fluid_project(eng.fluid_project_pass),
		shdc_watch_fluid_density(eng.fluid_den_pass),
		shdc_watch_sprite_mrt(eng.sprite_mrt_cmd),
		shdc_watch_water_mask(eng.water_mask_cmd),
		shdc_watch_shadow_prep(eng.shadow_prep_pass),
		shdc_watch_jfa_seed(eng.jfa_seed_pass),
		shdc_watch_jfa_step(eng.jfa_step_pass),
		shdc_watch_jfa_sdf(eng.jfa_sdf_pass),
		shdc_watch_rc_scene(eng.rc_scene_pass),
		shdc_watch_rc_cascade(eng.rc_cascade_pass),
		shdc_watch_rc_resolve(eng.rc_resolve_pass),
		shdc_watch_light_quad(eng.light_quad_cmd),
		shdc_watch_lighting_resolve(eng.lighting_resolve_pass),
		shdc_watch_composite(eng.composite_pass),
		shdc_watch_water_pool(eng.water_pool_cmd),
		shdc_watch_bloom_extract(eng.bloom_extract_pass),
		shdc_watch_bloom_blur(eng.bloom_blur_pass),
		shdc_watch_bloom_combine(eng.bloom_combine_pass),
		shdc_watch_present_crt(eng.present_crt_pass),
	})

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
		shdc_unregister_includes(ctx)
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

		oregl.ping_pong_destroy(ctx, &eng.vel)
		if eng.vel_tmp_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.vel_tmp_fbo) }
		oregl.ping_pong_destroy(ctx, &eng.den)

		if eng.water_mask_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.water_mask_fbo) }
		if eng.scene_mrt_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.scene_mrt_fbo) }

		if eng.shadow_map_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.shadow_map_fbo) }
		oregl.ping_pong_destroy(ctx, &eng.jfa)
		if eng.sdf_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.sdf_fbo) }
		if eng.rc_scene_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.rc_scene_fbo) }
		oregl.ping_pong_destroy(ctx, &eng.rc_cascade)
		if eng.prev_lit_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.prev_lit_fbo) }
		if eng.lighting_hdr_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.lighting_hdr_fbo) }
		if eng.lighting_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.lighting_fbo) }
		if eng.composite_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.composite_fbo) }
		if eng.water_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.water_fbo) }
		if eng.bloom_a_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.bloom_a_fbo) }
		if eng.bloom_b_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.bloom_b_fbo) }
		if eng.bloom_half_a_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.bloom_half_a_fbo) }
		if eng.bloom_half_b_fbo.id != 0 { oregl.framebuffer_destroy(ctx, eng.bloom_half_b_fbo) }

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
	ctx := eng.ctx
	switch eng.state.config.inspect_pass {
	case .Fluid_Velocity: return oregl.ping_pong_read_texture(ctx, &eng.vel), eng.linear_smp
	case .Fluid_Density:  return oregl.ping_pong_read_texture(ctx, &eng.den), eng.linear_smp
	case .Scene_Albedo:   return oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 0), eng.nearest_smp
	case .Scene_Emissive: return oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 1), eng.nearest_smp
	case .Scene_Normal:   return oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 2), eng.nearest_smp
	case .Scene_Occluder: return oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 3), eng.nearest_smp
	case .Shadow_Map:     return oregl.framebuffer_color_texture(ctx, eng.shadow_map_fbo), eng.nearest_smp
	case .JFA_SDF:        return oregl.framebuffer_color_texture(ctx, eng.sdf_fbo), eng.nearest_smp
	case .Lighting_2D:    return oregl.framebuffer_color_texture(ctx, eng.lighting_fbo), eng.nearest_smp
	case .Lit_Composite:  return oregl.framebuffer_color_texture(ctx, eng.composite_fbo), eng.nearest_smp
	case .Water_Reflect:  return oregl.framebuffer_color_texture(ctx, eng.water_fbo), eng.nearest_smp
	case .Bloom_Pyramid:  return oregl.framebuffer_color_texture(ctx, eng.bloom_b_fbo), eng.linear_smp
	case .Final_CRT:      return oregl.framebuffer_color_texture(ctx, eng.water_fbo), eng.nearest_smp
	}
	return oregl.framebuffer_color_texture(ctx, eng.water_fbo), eng.nearest_smp
}

@(private="file")
run_jfa_passes :: proc(eng: ^Engine, include_emissive: bool) -> (int, bool) {
	ctx := eng.ctx
	emissive_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 1)
	occluder_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 3)
	inc_i := include_emissive ? i32(1) : i32(0)

	seed_u := jfa_seed_bindings({
		u_include_emissive = inc_i,
		u_occluder         = {occluder_tex, eng.nearest_smp},
		u_emissive         = {emissive_tex, eng.nearest_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.jfa_seed_pass, oregl.ping_pong_write_fbo(&eng.jfa), seed_u[:]) {
		return 0, false
	}
	oregl.ping_pong_swap(&eng.jfa)

	steps := [9]i32{256, 128, 64, 32, 16, 8, 4, 2, 1}
	for s in steps {
		step_u := jfa_step_bindings({u_step_px = s})
		if !oregl.compute_pass_step(ctx, eng.jfa_step_pass, &eng.jfa, U_JFA_STEP_U_JFA, step_u[:], nil, eng.nearest_smp) {
			return 0, false
		}
	}

	sdf_u := jfa_sdf_bindings({
		u_jfa      = {oregl.ping_pong_read_texture(ctx, &eng.jfa), eng.nearest_smp},
		u_occluder = {occluder_tex, eng.nearest_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.jfa_sdf_pass, eng.sdf_fbo, sdf_u[:]) {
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
	pres_u := present_crt_bindings({
		u_bloom_strength = cfg.bloom_intensity,
		u_crt_strength   = cfg.crt_strength,
		u_time           = st.time,
		u_inspect_pass   = u32(cfg.inspect_pass),
		u_screen_size    = [2]f32{f32(eng.screen_w), f32(eng.screen_h)},
		u_flags          = flags_u32,
		u_grain_strength = cfg.film_grain_strength,
		u_main           = {sel_tex, sel_smp},
		u_bloom          = {eng.bloom_b_fbo, eng.linear_smp},
	})
	return oregl.compute_pass_present(ctx, eng.present_crt_pass, pres_u[:], nil, oregl.viewport_state(0, 0, eng.screen_w, eng.screen_h))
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
		_ = oregl.buffer_subdata_slice(ctx, eng.sprite_buf, st.batch_sprites[:])
	}
	if len(st.batch_lights) > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.light_buf, st.batch_lights[:])
	}
	if len(st.batch_pools) > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.water_pool_buf, st.batch_pools[:])
	}
	if len(st.batch_impulses) > 0 {
		_ = oregl.buffer_subdata_slice(ctx, eng.impulse_ubo, st.batch_impulses[:])
	}

	albedo_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 0)
	emissive_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 1)
	normal_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 2)
	occluder_tex := oregl.framebuffer_color_texture(ctx, eng.scene_mrt_fbo, 3)

	cfg := st.config
	flags_u32 := transmute(u32)config_to_flags(cfg)
	init_frame_i := st.frame_count == 0 ? i32(1) : i32(0)
	impulse_count_u := u32(len(st.batch_impulses))

	fluid_steps := 0
	if st.frame_count == 0 {
		fluid_steps = 1
		eng.fluid_accum = 0.0
	} else {
		eng.fluid_accum = min(eng.fluid_accum + dt, SIM_FIXED_DT * f32(MAX_FLUID_STEPS))
		for eng.fluid_accum >= SIM_FIXED_DT && fluid_steps < MAX_FLUID_STEPS {
			eng.fluid_accum -= SIM_FIXED_DT
			fluid_steps += 1
		}
	}

	fluid_pass_count := 0
	for fs in 0 ..< fluid_steps {
		step_init_i := (init_frame_i != 0 && fs == 0) ? i32(1) : i32(0)
		vel_u := fluid_velocity_bindings({
			u_time          = st.time,
			u_dt            = SIM_FIXED_DT,
			u_flags         = flags_u32,
			u_init_frame    = step_init_i,
			u_impulse_count = impulse_count_u,
			u_prev_vel      = {oregl.ping_pong_read_texture(ctx, &eng.vel), eng.linear_smp},
			u_occluder      = {occluder_tex, eng.nearest_smp},
		})
		if !oregl.compute_pass_dispatch(ctx, eng.fluid_vel_pass, eng.vel_tmp_fbo, vel_u[:]) {
			return false
		}

		proj_u := fluid_project_bindings({
			u_dt         = SIM_FIXED_DT,
			u_flags      = flags_u32,
			u_init_frame = step_init_i,
			u_vel        = {eng.vel_tmp_fbo, eng.linear_smp},
			u_occluder   = {occluder_tex, eng.nearest_smp},
		})
		if !oregl.compute_pass_dispatch(ctx, eng.fluid_project_pass, oregl.ping_pong_write_fbo(&eng.vel), proj_u[:]) {
			return false
		}
		oregl.ping_pong_swap(&eng.vel)

		den_u := fluid_density_bindings({
			u_dt            = SIM_FIXED_DT,
			u_dissipation   = cfg.smoke_dissipation,
			u_flags         = flags_u32,
			u_init_frame    = step_init_i,
			u_impulse_count = impulse_count_u,
			u_vel           = {oregl.ping_pong_read_texture(ctx, &eng.vel), eng.linear_smp},
			u_occluder      = {occluder_tex, eng.nearest_smp},
		})
		if !oregl.compute_pass_step(ctx, eng.fluid_den_pass, &eng.den, U_FLUID_DENSITY_U_PREV_DEN, den_u[:], nil, eng.linear_smp) {
			return false
		}
		fluid_pass_count += 3
	}
	vel_tex := oregl.ping_pong_read_texture(ctx, &eng.vel)
	den_tex := oregl.ping_pong_read_texture(ctx, &eng.den)
	if capture_trace {
		push_trace_line(st, "01  FluidFixed60  (%d steps, 160x90) -> FluidVel/Den", fluid_steps)
	}

	mrt_clears := [4]Maybe([4]f32){
		[4]f32{0.055, 0.075, 0.115, 1.0},
		[4]f32{0.0, 0.0, 0.0, 1.0},
		[4]f32{0.5, 0.5, 1.0, 1.0},
		[4]f32{0.0, 0.0, 0.0, 1.0},
	}
	if !oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer  = eng.scene_mrt_fbo,
		clear_colors = mrt_clears[:],
		debug_label  = "r2d_scene_mrt",
	}) {
		return false
	}
	if len(st.batch_sprites) > 0 {
		player_px := [2]f32{st.player.pos.x * f32(INTERNAL_W), st.player.pos.y * f32(INTERNAL_H)}
		inv_res := [2]f32{1.0 / f32(INTERNAL_W), 1.0 / f32(INTERNAL_H)}
		spr_u := sprite_mrt_bindings({
			u_time      = st.time,
			u_camera_px = st.camera_px,
			u_player_px = player_px,
			u_inv_res   = inv_res,
			u_vel       = {vel_tex, eng.linear_smp},
		})
		if !oregl.draw(ctx, eng.sprite_mrt_cmd, oregl.Draw_Args{
			uniforms  = spr_u[:],
			instances = i32(len(st.batch_sprites)),
		}) {
			oregl.pass_end(ctx)
			return false
		}
	}
	oregl.pass_end(ctx)

	if len(st.batch_pools) > 0 {
		if !oregl.draw(ctx, eng.water_mask_cmd, oregl.Draw_Args{
			instances = i32(len(st.batch_pools)),
		}) {
			return false
		}
	}
	if capture_trace { push_trace_line(st, "02  SceneMRT x4   (%d sprites + %d pools)", len(st.batch_sprites), len(st.batch_pools)) }

	pass_count := fluid_pass_count + 1

	need_shadow_map := cfg.lighting_mode == .Generic_Raymarch || cfg.inspect_pass == .Shadow_Map
	if need_shadow_map {
		sh_u := shadow_prep_bindings({
			u_albedo   = {albedo_tex, eng.nearest_smp},
			u_occluder = {occluder_tex, eng.nearest_smp},
		})
		if !oregl.compute_pass_dispatch(ctx, eng.shadow_prep_pass, eng.shadow_map_fbo, sh_u[:]) {
			return false
		}
		if !oregl.framebuffer_generate_mipmaps(ctx, eng.shadow_map_fbo) {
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
		rcs_u := rc_scene_bindings({
			u_emissive_boost  = cfg.rc_emissive_boost,
			u_bounce_strength = cfg.rc_bounce,
			u_has_prev_lit    = has_prev_i,
			u_albedo          = {albedo_tex, eng.nearest_smp},
			u_emissive        = {emissive_tex, eng.nearest_smp},
			u_occluder        = {occluder_tex, eng.nearest_smp},
			u_prev_lit        = {eng.prev_lit_fbo, eng.nearest_smp},
		})
		if !oregl.compute_pass_dispatch(ctx, eng.rc_scene_pass, eng.rc_scene_fbo, rcs_u[:]) {
			return false
		}
		pass_count += 1

		for c_rev in 0 ..< RC_CASCADES {
			c := u32(RC_CASCADES - 1 - c_rev)
			t_start, t_end := rc_cascade_interval(c)
			up_t_start := t_end
			if c + 1 < u32(RC_CASCADES) {
				up_t_start, _ = rc_cascade_interval(c + 1)
			}
			rcc_u := rc_cascade_bindings({
				u_cascade_idx   = c,
				u_cascade_count = u32(RC_CASCADES),
				u_probe_step    = u32(1) << c,
				u_angle_dim     = u32(2) << c,
				u_rc_quality    = cfg.rc_bilinear_fix ? u32(1) : u32(0),
				u_t_start       = t_start,
				u_t_end         = t_end,
				u_up_t_start    = up_t_start,
				u_rc_scene      = {eng.rc_scene_fbo, eng.nearest_smp},
				u_sdf           = {eng.sdf_fbo, eng.linear_smp},
			})
			if !oregl.compute_pass_step(ctx, eng.rc_cascade_pass, &eng.rc_cascade, U_RC_CASCADE_U_UPPER_CASCADE, rcc_u[:], nil, eng.nearest_smp) {
				return false
			}
			pass_count += 1
		}

		rcr_u := rc_resolve_bindings({
			u_ambient  = cfg.ambient_darkness,
			u_flags    = flags_u32,
			u_c0       = {oregl.ping_pong_read_texture(ctx, &eng.rc_cascade), eng.nearest_smp},
			u_occluder = {occluder_tex, eng.nearest_smp},
			u_normal   = {normal_tex, eng.nearest_smp},
			u_sdf      = {eng.sdf_fbo, eng.linear_smp},
		})
		if !oregl.compute_pass_dispatch(ctx, eng.rc_resolve_pass, eng.lighting_hdr_fbo, rcr_u[:]) {
			return false
		}
		pass_count += 1
		if capture_trace { push_trace_line(st, "03R RadianceCasc  (5x 640x384 + resolve) -> Lighting_HDR") }
	} else {
		amb := [4]f32{0.55 * cfg.ambient_darkness, 0.72 * cfg.ambient_darkness, 1.0 * cfg.ambient_darkness, 1.0}
		if !oregl.pass_begin(ctx, oregl.Pass_Desc{
			framebuffer = eng.lighting_hdr_fbo,
			clear_color = amb,
			debug_label = "r2d_light_quads",
		}) {
			return false
		}
		if len(st.batch_lights) > 0 {
			lq_u := light_quad_bindings({
				u_flags              = flags_u32,
				u_lighting_mode      = u32(cfg.lighting_mode),
				u_sdf_softness       = cfg.sdf_softness,
				u_generic_softness   = cfg.generic_softness,
				u_generic_absorption = cfg.generic_absorption,
				u_generic_step_px    = cfg.generic_step_px,
			})
			if !oregl.draw(ctx, eng.light_quad_cmd, oregl.Draw_Args{
				uniforms  = lq_u[:],
				instances = i32(len(st.batch_lights)),
			}) {
				oregl.pass_end(ctx)
				return false
			}
		}
		oregl.pass_end(ctx)
		pass_count += 1
		if capture_trace { push_trace_line(st, "03A LightQuadsHDR (%d quads, mode=%d) -> Lighting_HDR", len(st.batch_lights), int(cfg.lighting_mode)) }
	}

	lr_u := lighting_resolve_bindings({
		u_flags           = flags_u32,
		u_lighting_mode   = u32(cfg.lighting_mode),
		u_sdf_ao_strength = cfg.sdf_ao_strength,
		u_light_hdr       = {eng.lighting_hdr_fbo, eng.nearest_smp},
		u_smoke           = {den_tex, eng.linear_smp},
		u_sdf             = {eng.sdf_fbo, eng.nearest_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.lighting_resolve_pass, eng.lighting_fbo, lr_u[:]) {
		return false
	}
	pass_count += 1
	if capture_trace { push_trace_line(st, "03B LightResolve  (320x180F) -> Lighting_2D") }

	half_rad := math.to_radians(cfg.vision_cone_deg * 0.5)
	cone_params := [4]f32{math.cos(half_rad * 0.52), math.cos(half_rad), 0.185, cfg.fog_dim}
	comp_u := composite_bindings({
		u_eye_pos_uv  = st.player.pos,
		u_aim_dir     = st.darkwood.aim_dir,
		u_cone_params = cone_params,
		u_flags       = flags_u32,
		u_albedo      = {albedo_tex, eng.nearest_smp},
		u_light       = {eng.lighting_fbo, eng.nearest_smp},
		u_emissive    = {emissive_tex, eng.nearest_smp},
		u_smoke       = {den_tex, eng.linear_smp},
		u_occluder    = {occluder_tex, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.composite_pass, eng.composite_fbo, comp_u[:]) {
		return false
	}
	pass_count += 1
	if capture_trace { push_trace_line(st, "04  Composite     (320x180) -> Lit_Composite") }

	if cfg.lighting_mode == .Radiance_Cascades {
		_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
			src_fbo = eng.lighting_hdr_fbo,
			dst_fbo = eng.prev_lit_fbo,
			color   = true,
			filter  = .Nearest,
		})
	}

	_ = oregl.blit_framebuffer(ctx, oregl.Blit_Options{
		src_fbo = eng.composite_fbo,
		dst_fbo = eng.water_fbo,
		color   = true,
		filter  = .Nearest,
	})
	if cfg.enable_water && len(st.batch_pools) > 0 {
		wp_u := water_pool_bindings({
			u_time  = st.time,
			u_flags = flags_u32,
			u_vel   = {vel_tex, eng.linear_smp},
		})
		if !oregl.draw(ctx, eng.water_pool_cmd, oregl.Draw_Args{
			uniforms  = wp_u[:],
			instances = i32(len(st.batch_pools)),
		}) {
			return false
		}
	}
	if capture_trace { push_trace_line(st, "05  WaterPools    (%d pools) -> Water_Reflected", len(st.batch_pools)) }

	be_u := bloom_extract_bindings({
		u_scene    = {eng.water_fbo, eng.linear_smp},
		u_emissive = {emissive_tex, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_extract_pass, eng.bloom_a_fbo, be_u[:]) {
		return false
	}
	bb0 := bloom_blur_bindings({
		u_dir_texel = [2]f32{1.0 / f32(BLOOM_W), 0.0},
		u_src       = {eng.bloom_a_fbo, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_b_fbo, bb0[:]) {
		return false
	}
	bb1 := bloom_blur_bindings({
		u_dir_texel = [2]f32{0.0, 1.0 / f32(BLOOM_H)},
		u_src       = {eng.bloom_b_fbo, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_a_fbo, bb1[:]) {
		return false
	}
	bb2 := bloom_blur_bindings({
		u_dir_texel = [2]f32{1.0 / f32(BLOOM_HALF_W), 0.0},
		u_src       = {eng.bloom_a_fbo, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_half_a_fbo, bb2[:]) {
		return false
	}
	bb3 := bloom_blur_bindings({
		u_dir_texel = [2]f32{0.0, 1.0 / f32(BLOOM_HALF_H)},
		u_src       = {eng.bloom_half_a_fbo, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_blur_pass, eng.bloom_half_b_fbo, bb3[:]) {
		return false
	}
	bc_u := bloom_combine_bindings({
		u_tight = {eng.bloom_a_fbo, eng.linear_smp},
		u_wide  = {eng.bloom_half_b_fbo, eng.linear_smp},
	})
	if !oregl.compute_pass_dispatch(ctx, eng.bloom_combine_pass, eng.bloom_b_fbo, bc_u[:]) {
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
	clamped_dt := clamp(dt, f32(0.0), MAX_FRAME_DT)
	_ = step_simulation_fixed(&eng.state, clamped_dt)
	return engine_render_frame(eng, clamped_dt)
}

engine_run_smoke_verification :: proc(eng: ^Engine) -> (passed: bool, gl_err: u32) {
	if eng == nil || eng.ctx == nil {
		return false, 0
	}
	saved_room := eng.state.config.room_id
	saved_mode := eng.state.config.lighting_mode
	saved_pass := eng.state.config.inspect_pass
	saved_rc_bilinear := eng.state.config.rc_bilinear_fix
	dt := f32(1.0 / 60.0)

	modes := [4]Lighting_Mode{.Raymarch_28, .JFA_SDF, .Radiance_Cascades, .Generic_Raymarch}
	all_ok := true
	pixels: [16 * 16 * 4]u8

	for room in 0 ..< ROOM_COUNT {
		switch_room(&eng.state, eng, room)
		eng.state.config.lighting_mode = modes[room]
		eng.state.config.rc_bilinear_fix = false
		for _ in 0 ..< 4 {
			if !engine_step_and_render(eng, dt) {
				all_ok = false
				break
			}
		}
		if all_ok && modes[room] == .Radiance_Cascades {
			eng.state.config.rc_bilinear_fix = true
			if !engine_step_and_render(eng, dt) {
				all_ok = false
			}
			eng.state.config.rc_bilinear_fix = false
		}
		if !all_ok {
			break
		}
		if !oregl.read_pixels(eng.ctx, oregl.Read_Options{
			x           = INTERNAL_W / 2 - 8,
			y           = INTERNAL_H / 2 - 8,
			width       = 16,
			height      = 16,
			framebuffer = eng.water_fbo,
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
	eng.state.config.rc_bilinear_fix = saved_rc_bilinear
	_ = engine_step_and_render(eng, dt)

	gl_err = u32(oregl.get_error(eng.ctx))
	return all_ok && gl_err == 0, gl_err
}
