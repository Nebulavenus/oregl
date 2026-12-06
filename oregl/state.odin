package oregl

import "core:math"

depth_state :: proc(
	enable: bool = true,
	mask: bool = true,
	func: Compare_Func = .Less,
	range_near: f32 = 0.0,
	range_far: f32 = 1.0,
) -> Depth_State {
	return Depth_State{
		enable     = enable,
		mask       = mask,
		func       = func,
		range_near = range_near,
		range_far  = range_far,
	}
}

blend_disabled :: proc() -> Blend_State {
	return Blend_State{
		enable    = false,
		src_rgb   = .One,
		dst_rgb   = .Zero,
		src_alpha = .One,
		dst_alpha = .Zero,
		eq_rgb    = .Add,
		eq_alpha  = .Add,
	}
}

blend_alpha :: proc() -> Blend_State {
	return Blend_State{
		enable    = true,
		src_rgb   = .Src_Alpha,
		dst_rgb   = .One_Minus_Src_Alpha,
		src_alpha = .One,
		dst_alpha = .One_Minus_Src_Alpha,
		eq_rgb    = .Add,
		eq_alpha  = .Add,
	}
}

blend_state :: proc(
	enable:    bool = true,
	src_rgb:   Blend_Factor = .One,
	dst_rgb:   Blend_Factor = .Zero,
	src_alpha: Blend_Factor = .One,
	dst_alpha: Blend_Factor = .Zero,
	eq_rgb:    Blend_Equation = .Add,
	eq_alpha:  Blend_Equation = .Add,
	color:     [4]f32 = {},
) -> Blend_State {
	return Blend_State{
		enable    = enable,
		src_rgb   = src_rgb,
		dst_rgb   = dst_rgb,
		src_alpha = src_alpha,
		dst_alpha = dst_alpha,
		eq_rgb    = eq_rgb,
		eq_alpha  = eq_alpha,
		color     = color,
	}
}

blend_additive :: proc() -> Blend_State {
	return Blend_State{
		enable    = true,
		src_rgb   = .Src_Alpha,
		dst_rgb   = .One,
		src_alpha = .One,
		dst_alpha = .One,
		eq_rgb    = .Add,
		eq_alpha  = .Add,
	}
}

blend_additive_one :: proc() -> Blend_State {
	return Blend_State{
		enable    = true,
		src_rgb   = .One,
		dst_rgb   = .One,
		src_alpha = .One,
		dst_alpha = .One,
		eq_rgb    = .Add,
		eq_alpha  = .Add,
	}
}

blend_premultiplied :: proc() -> Blend_State {
	return Blend_State{
		enable    = true,
		src_rgb   = .One,
		dst_rgb   = .One_Minus_Src_Alpha,
		src_alpha = .One,
		dst_alpha = .One_Minus_Src_Alpha,
		eq_rgb    = .Add,
		eq_alpha  = .Add,
	}
}

cull_state :: proc(enable: bool = true, face: Cull_Face = .Back) -> Cull_State {
	return Cull_State{enable = enable, face = face}
}

scissor_state :: proc(x, y, w, h: i32, enable: bool = true) -> Scissor_State {
	return Scissor_State{enable = enable, box = Rect{x, y, w, h}, use_full_fb = false}
}

viewport_state :: proc(x, y, w, h: i32) -> Viewport_State {
	return Viewport_State{x = x, y = y, w = w, h = h, use_full_fb = false}
}

viewport_full_fb :: proc() -> Viewport_State {
	return Viewport_State{use_full_fb = true}
}

polygon_offset_state :: proc(enable: bool = true, factor: f32 = 0.0, units: f32 = 0.0) -> Polygon_Offset_State {
	return Polygon_Offset_State{enable = enable, factor = factor, units = units}
}

sample_state :: proc(
	alpha_to_coverage: bool = false,
	coverage_enable: bool = false,
	coverage_value: f32 = 1.0,
	coverage_invert: bool = false,
) -> Sample_State {
	return Sample_State{
		alpha_to_coverage = alpha_to_coverage,
		coverage_enable   = coverage_enable,
		coverage_value    = coverage_value,
		coverage_invert   = coverage_invert,
	}
}

stencil_state :: proc(
	enable: bool = true,
	cmp: Compare_Func = .Always,
	ref: i32 = 0,
	func_mask: u32 = 0xFFFFFFFF,
	write_mask: u32 = 0xFFFFFFFF,
	fail: Stencil_Op = .Keep,
	zfail: Stencil_Op = .Keep,
	zpass: Stencil_Op = .Keep,
) -> Stencil_State {
	fn := Stencil_Func_State{cmp = cmp, ref = ref, mask = func_mask}
	op := Stencil_Op_State{fail = fail, zfail = zfail, zpass = zpass}
	return Stencil_State{
		enable     = enable,
		mask_front = write_mask,
		mask_back  = write_mask,
		func_front = fn,
		func_back  = fn,
		op_front   = op,
		op_back    = op,
	}
}

default_pipeline_state :: proc(width, height: i32) -> Pipeline_State {
	return Pipeline_State{
		depth = Depth_State{
			enable     = true,
			mask       = true,
			func       = .Less,
			range_near = 0.0,
			range_far  = 1.0,
		},
		blend = Blend_State{
			enable    = false,
			src_rgb   = .One,
			dst_rgb   = .Zero,
			src_alpha = .One,
			dst_alpha = .Zero,
			eq_rgb    = .Add,
			eq_alpha  = .Add,
			color     = {0, 0, 0, 0},
		},
		stencil = Stencil_State{
			enable     = false,
			mask_front = 0xFFFFFFFF,
			mask_back  = 0xFFFFFFFF,
			func_front = {cmp = .Always, ref = 0, mask = 0xFFFFFFFF},
			func_back  = {cmp = .Always, ref = 0, mask = 0xFFFFFFFF},
			op_front   = {fail = .Keep, zfail = .Keep, zpass = .Keep},
			op_back    = {fail = .Keep, zfail = .Keep, zpass = .Keep},
		},
		cull = Cull_State{
			enable = false,
			face   = .Back,
		},
		front_face = .CCW,
		polygon_offset = Polygon_Offset_State{
			enable = false,
			factor = 0,
			units  = 0,
		},
		color_mask = {true, true, true, true},
		dither     = false,
		line_width = 1.0,
		sample = Sample_State{
			alpha_to_coverage = false,
			coverage_enable   = false,
			coverage_value    = 1.0,
			coverage_invert   = false,
		},
		scissor = Scissor_State{
			enable      = false,
			box         = Rect{0, 0, width, height},
			use_full_fb = true,
		},
		viewport = Viewport_State{
			x           = 0,
			y           = 0,
			w           = width,
			h           = height,
			use_full_fb = true,
		},
		framebuffer        = {},
		rasterizer_discard = false,
	}
}

@(private="package")
apply_state_overrides :: proc(ctx: ^Context, base: Pipeline_State, ov: State_Overrides) -> Pipeline_State {
	out := base
	fb_changed := false
	if v, ok := ov.framebuffer.?; ok {
		fb_changed = v != base.framebuffer
		out.framebuffer = v
	}
	if v, ok := ov.viewport.?; ok {
		out.viewport = v
	} else if fb_changed {
		out.viewport.use_full_fb = true
	}
	if out.viewport.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, out.framebuffer)
		out.viewport.x = 0
		out.viewport.y = 0
		out.viewport.w = fw
		out.viewport.h = fh
	}
	if v, ok := ov.depth.?; ok {
		out.depth = v
	}
	if v, ok := ov.blend.?; ok {
		out.blend = v
	}
	if v, ok := ov.stencil.?; ok {
		out.stencil = v
	}
	if v, ok := ov.cull.?; ok {
		out.cull = v
	}
	if v, ok := ov.front_face.?; ok {
		out.front_face = v
	}
	if v, ok := ov.polygon_offset.?; ok {
		out.polygon_offset = v
	}
	if v, ok := ov.color_mask.?; ok {
		out.color_mask = v
	}
	if v, ok := ov.dither.?; ok {
		out.dither = v
	}
	if v, ok := ov.line_width.?; ok {
		out.line_width = v
	}
	if v, ok := ov.sample.?; ok {
		out.sample = v
	}
	if v, ok := ov.scissor.?; ok {
		out.scissor = v
	} else if fb_changed {
		out.scissor.use_full_fb = true
	}
	if out.scissor.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, out.framebuffer)
		out.scissor.box = Rect{0, 0, fw, fh}
	}
	if v, ok := ov.rasterizer_discard.?; ok {
		out.rasterizer_discard = v
	}
	return out
}

@(private="package")
validate_pipeline_state :: proc(ctx: ^Context, s: Pipeline_State) -> bool {
	if s.framebuffer.id != 0 && !pool_is_valid(&ctx.framebuffers, Handle(s.framebuffer)) {
		report_misuse(ctx, .Framebuffer, "pipeline state references an invalid or destroyed Framebuffer_Handle")
		return false
	}
	if !s.viewport.use_full_fb && (s.viewport.w <= 0 || s.viewport.h <= 0) {
		report_misuse(ctx, .State, "invalid non-positive viewport dimensions (use viewport_state() or viewport_full_fb())")
		return false
	}
	if s.scissor.enable && !s.scissor.use_full_fb && (s.scissor.box.w <= 0 || s.scissor.box.h <= 0) {
		report_misuse(ctx, .State, "invalid non-positive scissor box dimensions (use scissor_state())")
		return false
	}
	if s.depth.enable && s.depth.range_near == 0.0 && s.depth.range_far == 0.0 {
		report_misuse(ctx, .State, "Depth_State has range [0, 0] (likely zero-initialized; use depth_state())")
		return false
	}
	if math.is_nan(s.depth.range_near) || math.is_nan(s.depth.range_far) ||
	   s.depth.range_near < 0.0 || s.depth.range_far > 1.0 || s.depth.range_near > s.depth.range_far {
		report_misuse(ctx, .State, "invalid depth range (must satisfy 0 <= near <= far <= 1)")
		return false
	}
	if s.stencil.enable && s.stencil.mask_front == 0 && s.stencil.mask_back == 0 &&
	   s.stencil.func_front.mask == 0 && s.stencil.func_back.mask == 0 {
		report_misuse(ctx, .State, "Stencil_State has all masks zero (likely zero-initialized; use stencil_state())")
		return false
	}
	if math.is_nan(s.line_width) || s.line_width <= 0.0 {
		report_misuse(ctx, .State, "line_width must be positive and finite")
		return false
	}
	if math.is_nan(s.sample.coverage_value) || s.sample.coverage_value < 0.0 || s.sample.coverage_value > 1.0 {
		report_misuse(ctx, .State, "sample coverage_value must be in [0, 1]")
		return false
	}
	return true
}

@(private="package")
validate_draw_framebuffer_blend :: proc(ctx: ^Context, s: Pipeline_State) -> bool {
	if !s.blend.enable || s.rasterizer_discard || s.framebuffer.id == 0 {
		return true
	}
	fb, ok := pool_get(&ctx.framebuffers, Handle(s.framebuffer))
	if !ok {
		return true
	}
	for i in 0 ..< fb.color_count {
		fmt: Texture_Format
		has_fmt := false
		if fb.color_textures[i].id != 0 {
			if tres, tok := pool_get(&ctx.textures, Handle(fb.color_textures[i])); tok {
				fmt = tres.format
				has_fmt = true
			}
		} else if fb.color_rbs[i].id != 0 {
			if rb, rok := pool_get(&ctx.renderbuffers, Handle(fb.color_rbs[i])); rok {
				fmt = rb.format
				has_fmt = true
			}
		}
		if !has_fmt {
			continue
		}
		info := texture_format_info(fmt)
		if info.is_integer {
			report_misuse(ctx, .State, "hardware blending cannot be enabled when drawing to an integer framebuffer attachment")
			return false
		}
		if is_float32_color_format(fmt) && !ctx.limits.float_blend {
			report_misuse(ctx, .State, "blending into a 32-bit float framebuffer attachment requires EXT_float_blend (limits.float_blend)")
			return false
		}
	}
	return true
}

@(private="package")
bind_framebuffer_internal :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> bool {
	b := &ctx.backend
	if fb.id == 0 {
		b.bind_framebuffer(b, GL_FRAMEBUFFER, 0)
		b.draw_buffers(b, nil, true)
		return true
	}

	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		report_misuse(ctx, .Framebuffer, "attempted to bind invalid or destroyed Framebuffer_Handle")
		return false
	}

	b.bind_framebuffer(b, GL_FRAMEBUFFER, res.gl_id)
	if res.color_count > 0 {
		b.draw_buffers(b, res.draw_bufs[:res.color_count], false)
	} else {
		none := [1]GL_Enum{GL_NONE}
		b.draw_buffers(b, none[:], false)
	}
	return true
}

@(private="package")
set_cap :: proc(ctx: ^Context, cap: GL_Enum, enable: bool) {
	if enable {
		ctx.backend.enable(&ctx.backend, cap)
	} else {
		ctx.backend.disable(&ctx.backend, cap)
	}
	record_state_change(ctx)
}

@(private="package")
force_refresh_state :: proc(ctx: ^Context) {
	b := &ctx.backend
	s := ctx.next_state
	if s.framebuffer.id != 0 && !pool_is_valid(&ctx.framebuffers, Handle(s.framebuffer)) {
		s.framebuffer = {}
		ctx.next_state.framebuffer = {}
	}
	if s.viewport.use_full_fb || s.scissor.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, s.framebuffer)
		if s.viewport.use_full_fb {
			s.viewport.x = 0
			s.viewport.y = 0
			s.viewport.w = fw
			s.viewport.h = fh
		}
		if s.scissor.use_full_fb {
			s.scissor.box = Rect{0, 0, fw, fh}
		}
	}

	_ = bind_framebuffer_internal(ctx, s.framebuffer)
	b.viewport(b, s.viewport.x, s.viewport.y, s.viewport.w, s.viewport.h)

	set_cap(ctx, GL_DEPTH_TEST, s.depth.enable)
	b.depth_mask(b, s.depth.mask)
	b.depth_func(b, compare_to_gl(s.depth.func))
	b.depth_range(b, s.depth.range_near, s.depth.range_far)

	set_cap(ctx, GL_BLEND, s.blend.enable)
	b.blend_func_separate(
		b,
		blend_factor_to_gl(s.blend.src_rgb),
		blend_factor_to_gl(s.blend.dst_rgb),
		blend_factor_to_gl(s.blend.src_alpha),
		blend_factor_to_gl(s.blend.dst_alpha),
	)
	b.blend_equation_separate(b, blend_eq_to_gl(s.blend.eq_rgb), blend_eq_to_gl(s.blend.eq_alpha))
	b.blend_color(b, s.blend.color[0], s.blend.color[1], s.blend.color[2], s.blend.color[3])

	set_cap(ctx, GL_STENCIL_TEST, s.stencil.enable)
	b.stencil_mask_separate(b, GL_FRONT, s.stencil.mask_front)
	b.stencil_mask_separate(b, GL_BACK, s.stencil.mask_back)
	b.stencil_func_separate(b, GL_FRONT, compare_to_gl(s.stencil.func_front.cmp), s.stencil.func_front.ref, s.stencil.func_front.mask)
	b.stencil_func_separate(b, GL_BACK, compare_to_gl(s.stencil.func_back.cmp), s.stencil.func_back.ref, s.stencil.func_back.mask)
	b.stencil_op_separate(b, GL_FRONT, stencil_op_to_gl(s.stencil.op_front.fail), stencil_op_to_gl(s.stencil.op_front.zfail), stencil_op_to_gl(s.stencil.op_front.zpass))
	b.stencil_op_separate(b, GL_BACK, stencil_op_to_gl(s.stencil.op_back.fail), stencil_op_to_gl(s.stencil.op_back.zfail), stencil_op_to_gl(s.stencil.op_back.zpass))

	set_cap(ctx, GL_CULL_FACE, s.cull.enable)
	b.cull_face(b, cull_face_to_gl(s.cull.face))
	b.front_face(b, front_face_to_gl(s.front_face))

	set_cap(ctx, GL_POLYGON_OFFSET_FILL, s.polygon_offset.enable)
	b.polygon_offset(b, s.polygon_offset.factor, s.polygon_offset.units)

	b.color_mask(b, s.color_mask[0], s.color_mask[1], s.color_mask[2], s.color_mask[3])
	set_cap(ctx, GL_DITHER, s.dither)
	b.line_width(b, s.line_width)

	set_cap(ctx, GL_SAMPLE_ALPHA_TO_COVERAGE, s.sample.alpha_to_coverage)
	set_cap(ctx, GL_SAMPLE_COVERAGE, s.sample.coverage_enable)
	b.sample_coverage(b, s.sample.coverage_value, s.sample.coverage_invert)

	set_cap(ctx, GL_SCISSOR_TEST, s.scissor.enable)
	b.scissor(b, s.scissor.box.x, s.scissor.box.y, s.scissor.box.w, s.scissor.box.h)

	set_cap(ctx, GL_RASTERIZER_DISCARD, s.rasterizer_discard)

	ctx.current_state = s
	ctx.state_dirty = false
}

@(private="package")
sync_pipeline_state :: proc(ctx: ^Context, desired_in: Pipeline_State) -> bool {
	if !validate_pipeline_state(ctx, desired_in) {
		return false
	}
	b := &ctx.backend
	cur := &ctx.current_state
	s := desired_in

	if s.viewport.use_full_fb || s.scissor.use_full_fb {
		fw, fh := framebuffer_dimensions(ctx, s.framebuffer)
		if s.viewport.use_full_fb {
			s.viewport.x = 0
			s.viewport.y = 0
			s.viewport.w = fw
			s.viewport.h = fh
		}
		if s.scissor.use_full_fb {
			s.scissor.box = Rect{0, 0, fw, fh}
		}
	}

	if cur.framebuffer != s.framebuffer {
		if !bind_framebuffer_internal(ctx, s.framebuffer) {
			return false
		}
		cur.framebuffer = s.framebuffer
		record_state_change(ctx)
	}

	if cur.viewport.x != s.viewport.x || cur.viewport.y != s.viewport.y ||
	   cur.viewport.w != s.viewport.w || cur.viewport.h != s.viewport.h {
		b.viewport(b, s.viewport.x, s.viewport.y, s.viewport.w, s.viewport.h)
		cur.viewport = s.viewport
		record_state_change(ctx)
	}

	if cur.depth != s.depth {
		if cur.depth.enable != s.depth.enable {
			set_cap(ctx, GL_DEPTH_TEST, s.depth.enable)
		}
		if cur.depth.mask != s.depth.mask {
			b.depth_mask(b, s.depth.mask)
			record_state_change(ctx)
		}
		if cur.depth.func != s.depth.func {
			b.depth_func(b, compare_to_gl(s.depth.func))
			record_state_change(ctx)
		}
		if cur.depth.range_near != s.depth.range_near || cur.depth.range_far != s.depth.range_far {
			b.depth_range(b, s.depth.range_near, s.depth.range_far)
			record_state_change(ctx)
		}
		cur.depth = s.depth
	}

	if cur.blend != s.blend {
		if cur.blend.enable != s.blend.enable {
			set_cap(ctx, GL_BLEND, s.blend.enable)
		}
		if cur.blend.src_rgb != s.blend.src_rgb || cur.blend.dst_rgb != s.blend.dst_rgb ||
		   cur.blend.src_alpha != s.blend.src_alpha || cur.blend.dst_alpha != s.blend.dst_alpha {
			b.blend_func_separate(
				b,
				blend_factor_to_gl(s.blend.src_rgb),
				blend_factor_to_gl(s.blend.dst_rgb),
				blend_factor_to_gl(s.blend.src_alpha),
				blend_factor_to_gl(s.blend.dst_alpha),
			)
			record_state_change(ctx)
		}
		if cur.blend.eq_rgb != s.blend.eq_rgb || cur.blend.eq_alpha != s.blend.eq_alpha {
			b.blend_equation_separate(b, blend_eq_to_gl(s.blend.eq_rgb), blend_eq_to_gl(s.blend.eq_alpha))
			record_state_change(ctx)
		}
		if cur.blend.color != s.blend.color {
			b.blend_color(b, s.blend.color[0], s.blend.color[1], s.blend.color[2], s.blend.color[3])
			record_state_change(ctx)
		}
		cur.blend = s.blend
	}

	if cur.stencil != s.stencil {
		if cur.stencil.enable != s.stencil.enable {
			set_cap(ctx, GL_STENCIL_TEST, s.stencil.enable)
		}
		if cur.stencil.mask_front != s.stencil.mask_front {
			b.stencil_mask_separate(b, GL_FRONT, s.stencil.mask_front)
			record_state_change(ctx)
		}
		if cur.stencil.mask_back != s.stencil.mask_back {
			b.stencil_mask_separate(b, GL_BACK, s.stencil.mask_back)
			record_state_change(ctx)
		}
		if cur.stencil.func_front != s.stencil.func_front {
			b.stencil_func_separate(b, GL_FRONT, compare_to_gl(s.stencil.func_front.cmp), s.stencil.func_front.ref, s.stencil.func_front.mask)
			record_state_change(ctx)
		}
		if cur.stencil.func_back != s.stencil.func_back {
			b.stencil_func_separate(b, GL_BACK, compare_to_gl(s.stencil.func_back.cmp), s.stencil.func_back.ref, s.stencil.func_back.mask)
			record_state_change(ctx)
		}
		if cur.stencil.op_front != s.stencil.op_front {
			b.stencil_op_separate(b, GL_FRONT, stencil_op_to_gl(s.stencil.op_front.fail), stencil_op_to_gl(s.stencil.op_front.zfail), stencil_op_to_gl(s.stencil.op_front.zpass))
			record_state_change(ctx)
		}
		if cur.stencil.op_back != s.stencil.op_back {
			b.stencil_op_separate(b, GL_BACK, stencil_op_to_gl(s.stencil.op_back.fail), stencil_op_to_gl(s.stencil.op_back.zfail), stencil_op_to_gl(s.stencil.op_back.zpass))
			record_state_change(ctx)
		}
		cur.stencil = s.stencil
	}

	if cur.cull != s.cull {
		if cur.cull.enable != s.cull.enable {
			set_cap(ctx, GL_CULL_FACE, s.cull.enable)
		}
		if cur.cull.face != s.cull.face {
			b.cull_face(b, cull_face_to_gl(s.cull.face))
			record_state_change(ctx)
		}
		cur.cull = s.cull
	}

	if cur.front_face != s.front_face {
		b.front_face(b, front_face_to_gl(s.front_face))
		cur.front_face = s.front_face
		record_state_change(ctx)
	}

	if cur.polygon_offset != s.polygon_offset {
		if cur.polygon_offset.enable != s.polygon_offset.enable {
			set_cap(ctx, GL_POLYGON_OFFSET_FILL, s.polygon_offset.enable)
		}
		if cur.polygon_offset.factor != s.polygon_offset.factor || cur.polygon_offset.units != s.polygon_offset.units {
			b.polygon_offset(b, s.polygon_offset.factor, s.polygon_offset.units)
			record_state_change(ctx)
		}
		cur.polygon_offset = s.polygon_offset
	}

	if cur.color_mask != s.color_mask {
		b.color_mask(b, s.color_mask[0], s.color_mask[1], s.color_mask[2], s.color_mask[3])
		cur.color_mask = s.color_mask
		record_state_change(ctx)
	}

	if cur.dither != s.dither {
		set_cap(ctx, GL_DITHER, s.dither)
		cur.dither = s.dither
	}

	if cur.line_width != s.line_width {
		b.line_width(b, s.line_width)
		cur.line_width = s.line_width
		record_state_change(ctx)
	}

	if cur.sample != s.sample {
		if cur.sample.alpha_to_coverage != s.sample.alpha_to_coverage {
			set_cap(ctx, GL_SAMPLE_ALPHA_TO_COVERAGE, s.sample.alpha_to_coverage)
		}
		if cur.sample.coverage_enable != s.sample.coverage_enable {
			set_cap(ctx, GL_SAMPLE_COVERAGE, s.sample.coverage_enable)
		}
		if cur.sample.coverage_value != s.sample.coverage_value || cur.sample.coverage_invert != s.sample.coverage_invert {
			b.sample_coverage(b, s.sample.coverage_value, s.sample.coverage_invert)
			record_state_change(ctx)
		}
		cur.sample = s.sample
	}

	if cur.scissor != s.scissor {
		if cur.scissor.enable != s.scissor.enable {
			set_cap(ctx, GL_SCISSOR_TEST, s.scissor.enable)
		}
		if cur.scissor.box != s.scissor.box {
			b.scissor(b, s.scissor.box.x, s.scissor.box.y, s.scissor.box.w, s.scissor.box.h)
			record_state_change(ctx)
		}
		cur.scissor = s.scissor
	}

	if cur.rasterizer_discard != s.rasterizer_discard {
		set_cap(ctx, GL_RASTERIZER_DISCARD, s.rasterizer_discard)
		cur.rasterizer_discard = s.rasterizer_discard
	}
	return true
}
