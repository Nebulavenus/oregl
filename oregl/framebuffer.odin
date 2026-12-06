package oregl

Renderbuffer_Resource :: struct {
	gl_id:          u32,
	format:         Texture_Format,
	width:          i32,
	height:         i32,
	samples:        i32,
	ref_count:      int,
	user_destroyed: bool,
	bytes:          int,
	label:          string,
}

Renderbuffer_Desc :: struct {
	format:  Texture_Format,
	width:   i32,
	height:  i32,
	samples: i32,
	label:   string,
}

Framebuffer_Attachment :: struct {
	texture:      Texture_Handle,
	renderbuffer: Renderbuffer_Handle,
	level:        i32,
	layer:        i32,
	face:         i32,
}

Framebuffer_Desc :: struct {
	width:            i32,
	height:           i32,
	color_count:      int,
	no_color:         bool,
	color_format:     Texture_Format,
	color_formats:    []Texture_Format,
	color_filter:     Filter_Mode,
	color_wrap:       Wrap_Mode,
	color_mipmap:     bool,
	colors:           []Framebuffer_Attachment,
	depth:            bool,
	stencil:          bool,
	depth_texture:    bool,
	depth_format:     Texture_Format,
	depth_attachment: Framebuffer_Attachment,
	samples:          i32,
	label:            string,
}

Framebuffer_Resource :: struct {
	gl_id:           u32,
	width:           i32,
	height:          i32,
	color_count:     int,
	color_textures:  [MAX_COLOR_ATTACHMENTS]Texture_Handle,
	color_rbs:       [MAX_COLOR_ATTACHMENTS]Renderbuffer_Handle,
	color_owned:     [MAX_COLOR_ATTACHMENTS]bool,
	color_levels:    [MAX_COLOR_ATTACHMENTS]i32,
	color_layers:    [MAX_COLOR_ATTACHMENTS]i32,
	color_faces:     [MAX_COLOR_ATTACHMENTS]i32,
	draw_bufs:       [MAX_COLOR_ATTACHMENTS]GL_Enum,
	depth_texture:   Texture_Handle,
	depth_rb:        Renderbuffer_Handle,
	depth_level:     i32,
	depth_layer:     i32,
	depth_face:      i32,
	depth_owned:     bool,
	has_depth:       bool,
	has_stencil:     bool,
	samples:         i32,
	label:           string,
}

@(private="package")
validate_renderbuffer_params :: proc(ctx: ^Context, fmt: Texture_Format, w, h, samples: i32) -> bool {
	if w <= 0 || h <= 0 {
		report_misuse(ctx, .Framebuffer, "renderbuffer width and height must be positive")
		return false
	}
	if w > ctx.limits.max_renderbuffer_size || h > ctx.limits.max_renderbuffer_size {
		report_misuse(ctx, .Framebuffer, "renderbuffer dimensions exceed max_renderbuffer_size")
		return false
	}
	if samples < 0 {
		report_misuse(ctx, .Framebuffer, "renderbuffer samples cannot be negative")
		return false
	}
	if samples > 0 && ctx.limits.max_samples > 0 && samples > ctx.limits.max_samples {
		report_misuse(ctx, .Framebuffer, "renderbuffer samples exceed max_samples")
		return false
	}
	info := texture_format_info(fmt)
	if info.is_compressed {
		report_misuse(ctx, .Framebuffer, "compressed formats cannot be used for renderbuffers")
		return false
	}
	if info.is_float && !info.is_depth {
		if fmt == .RGBA16F {
			if !ctx.limits.color_buffer_half_float && !ctx.limits.color_buffer_float {
				report_misuse(ctx, .Framebuffer, "RGBA16F renderbuffer requires color_buffer_half_float or color_buffer_float support")
				return false
			}
		} else if !ctx.limits.color_buffer_float {
			report_misuse(ctx, .Framebuffer, "floating-point color renderbuffer requires color_buffer_float support")
			return false
		}
	}
	return true
}

format_is_color_renderable :: proc(ctx: ^Context, fmt: Texture_Format) -> bool {
	if ctx == nil {
		return false
	}
	info := texture_format_info(fmt)
	if info.is_compressed || info.is_depth || info.is_stencil {
		return false
	}
	if info.is_float {
		if fmt == .RGBA16F {
			return ctx.limits.color_buffer_half_float || ctx.limits.color_buffer_float
		}
		return ctx.limits.color_buffer_float
	}
	return true
}

choose_color_format :: proc(ctx: ^Context, candidates: ..Texture_Format) -> (Texture_Format, bool) {
	for fmt in candidates {
		if format_is_color_renderable(ctx, fmt) {
			return fmt, true
		}
	}
	return .RGBA8, false
}

@(private="package")
validate_color_renderable :: proc(ctx: ^Context, fmt: Texture_Format) -> bool {
	info := texture_format_info(fmt)
	if info.is_compressed || info.is_depth || info.is_stencil {
		report_misuse(ctx, .Framebuffer, "compressed, depth, or stencil format cannot be used as a color attachment")
		return false
	}
	if info.is_float {
		if fmt == .RGBA16F {
			if !ctx.limits.color_buffer_half_float && !ctx.limits.color_buffer_float {
				report_misuse(ctx, .Framebuffer, "RGBA16F color attachment requires color_buffer_half_float or color_buffer_float support")
				return false
			}
		} else if !ctx.limits.color_buffer_float {
			report_misuse(ctx, .Framebuffer, "floating-point color attachment requires color_buffer_float support")
			return false
		}
	}
	return true
}

@(private="package")
resolve_depth_stencil_format :: proc(ctx: ^Context, depth, stencil: bool, explicit_fmt: Texture_Format) -> (Texture_Format, bool) {
	if depth && stencil {
		if explicit_fmt == .RGBA8 {
			return .Depth24_Stencil8, true
		}
		if explicit_fmt != .Depth24_Stencil8 {
			report_misuse(ctx, .Framebuffer, "depth+stencil framebuffer requires Depth24_Stencil8 format")
			return .Depth24_Stencil8, false
		}
		return explicit_fmt, true
	}
	if depth {
		if explicit_fmt == .RGBA8 {
			return .Depth24, true
		}
		if explicit_fmt != .Depth16 && explicit_fmt != .Depth24 && explicit_fmt != .Depth32F && explicit_fmt != .Depth24_Stencil8 {
			report_misuse(ctx, .Framebuffer, "depth framebuffer requires a depth texture format")
			return .Depth24, false
		}
		return explicit_fmt, true
	}
	if explicit_fmt == .RGBA8 {
		return .Stencil8, true
	}
	if explicit_fmt != .Stencil8 && explicit_fmt != .Depth24_Stencil8 {
		report_misuse(ctx, .Framebuffer, "stencil framebuffer requires Stencil8 or Depth24_Stencil8 format")
		return .Stencil8, false
	}
	return explicit_fmt, true
}

renderbuffer_create :: proc(ctx: ^Context, desc: Renderbuffer_Desc) -> (Renderbuffer_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create renderbuffer while context is lost")
		return {}, false
	}
	if !validate_renderbuffer_params(ctx, desc.format, desc.width, desc.height, desc.samples) {
		return {}, false
	}

	b := &ctx.backend
	gl_id := b.create_renderbuffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create renderbuffer")
		return {}, false
	}

	info := texture_format_info(desc.format)
	b.bind_renderbuffer(b, gl_id)
	if desc.samples > 0 {
		b.renderbuffer_storage_multisample(b, desc.samples, info.internal_format, desc.width, desc.height)
	} else {
		b.renderbuffer_storage(b, info.internal_format, desc.width, desc.height)
	}
	b.bind_renderbuffer(b, 0)
	apply_object_label(ctx, GL_RENDERBUFFER, gl_id, desc.label)

	res := Renderbuffer_Resource{
		gl_id     = gl_id,
		format    = desc.format,
		width     = desc.width,
		height    = desc.height,
		samples   = desc.samples,
		ref_count = 1,
		bytes     = int(desc.width) * int(desc.height) * int(info.bytes_per_pixel) * int(max(desc.samples, 1)),
	}
	replace_label(ctx, &res.label, desc.label)
	handle := Renderbuffer_Handle(pool_alloc(&ctx.renderbuffers, res))
	ctx.stats.renderbuffer_count += 1
	ctx.stats.renderbuffer_bytes += res.bytes
	return handle, true
}

renderbuffer_size :: proc(ctx: ^Context, handle: Renderbuffer_Handle) -> (i32, i32) {
	if res, ok := pool_get(&ctx.renderbuffers, Handle(handle)); ok {
		return res.width, res.height
	}
	return 0, 0
}

renderbuffer_update :: proc(ctx: ^Context, handle: Renderbuffer_Handle, desc: Renderbuffer_Desc) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot update renderbuffer while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.renderbuffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Framebuffer, "renderbuffer_update called with invalid renderbuffer handle")
		return false
	}
	if desc.width < 0 || desc.height < 0 {
		report_misuse(ctx, .Framebuffer, "renderbuffer_update dimensions cannot be negative")
		return false
	}
	w := desc.width > 0 ? desc.width : res.width
	h := desc.height > 0 ? desc.height : res.height
	if !validate_renderbuffer_params(ctx, desc.format, w, h, desc.samples) {
		return false
	}
	info := texture_format_info(desc.format)
	b := &ctx.backend
	b.bind_renderbuffer(b, res.gl_id)
	if desc.samples > 0 {
		b.renderbuffer_storage_multisample(b, desc.samples, info.internal_format, w, h)
	} else {
		b.renderbuffer_storage(b, info.internal_format, w, h)
	}
	b.bind_renderbuffer(b, 0)

	new_bytes := int(w) * int(h) * int(info.bytes_per_pixel) * int(max(desc.samples, 1))
	ctx.stats.renderbuffer_bytes += new_bytes - res.bytes
	res.format = desc.format
	res.width = w
	res.height = h
	res.samples = desc.samples
	res.bytes = new_bytes
	if len(desc.label) > 0 {
		replace_label(ctx, &res.label, desc.label)
		apply_object_label(ctx, GL_RENDERBUFFER, res.gl_id, res.label)
	}
	return true
}

renderbuffer_resize :: proc(ctx: ^Context, handle: Renderbuffer_Handle, width, height: i32) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot resize renderbuffer while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.renderbuffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Framebuffer, "renderbuffer_resize called with invalid renderbuffer handle")
		return false
	}
	if !validate_renderbuffer_params(ctx, res.format, width, height, res.samples) {
		return false
	}
	if res.width == width && res.height == height {
		return true
	}
	info := texture_format_info(res.format)
	b := &ctx.backend
	b.bind_renderbuffer(b, res.gl_id)
	if res.samples > 0 {
		b.renderbuffer_storage_multisample(b, res.samples, info.internal_format, width, height)
	} else {
		b.renderbuffer_storage(b, info.internal_format, width, height)
	}
	b.bind_renderbuffer(b, 0)
	new_bytes := int(width) * int(height) * int(info.bytes_per_pixel) * int(max(res.samples, 1))
	ctx.stats.renderbuffer_bytes += new_bytes - res.bytes
	res.width = width
	res.height = height
	res.bytes = new_bytes
	return true
}

@(private="package")
renderbuffer_inc_ref :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	if res, ok := pool_get(&ctx.renderbuffers, Handle(handle)); ok {
		res.ref_count += 1
	}
}

@(private="package")
renderbuffer_dec_ref :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	if res, ok := pool_get(&ctx.renderbuffers, Handle(handle)); ok {
		res.ref_count -= 1
		if res.ref_count <= 0 {
			renderbuffer_destroy_immediate(ctx, handle)
		}
	}
}

@(private="package")
renderbuffer_destroy_immediate :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	res, ok := pool_free(&ctx.renderbuffers, Handle(handle))
	if !ok {
		return
	}
	if !ctx.context_lost && res.gl_id != 0 {
		ctx.backend.delete_renderbuffer(&ctx.backend, res.gl_id)
	}
	replace_label(ctx, &res.label, "")
	ctx.stats.renderbuffer_count -= 1
	ctx.stats.renderbuffer_bytes -= res.bytes
}

renderbuffer_destroy :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	res, ok := pool_get(&ctx.renderbuffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Framebuffer, "renderbuffer_destroy called with invalid or already-destroyed handle")
		return
	}
	if res.user_destroyed {
		report_misuse(ctx, .Framebuffer, "renderbuffer_destroy called twice on renderbuffer still referenced by a framebuffer")
		return
	}
	res.user_destroyed = true
	renderbuffer_dec_ref(ctx, handle)
}

@(private="package")
attach_texture_to_fbo :: proc(ctx: ^Context, attachment: GL_Enum, tex: Texture_Handle, level, layer, face: i32) -> bool {
	tres, ok := pool_get(&ctx.textures, Handle(tex))
	if !ok {
		report_misuse(ctx, .Framebuffer, "invalid texture handle in framebuffer attachment")
		return false
	}
	if level < 0 || level >= tres.levels {
		report_misuse(ctx, .Framebuffer, "framebuffer texture attachment mip level out of range")
		return false
	}
	b := &ctx.backend
	switch tres.target {
	case .Tex_2D:
		b.framebuffer_texture_2d(b, GL_FRAMEBUFFER, attachment, GL_TEXTURE_2D, tres.gl_id, level)
	case .Tex_Cube:
		if face < 0 || face >= 6 {
			report_misuse(ctx, .Framebuffer, "framebuffer cube attachment face out of range 0..5")
			return false
		}
		ft := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		b.framebuffer_texture_2d(b, GL_FRAMEBUFFER, attachment, ft, tres.gl_id, level)
	case .Tex_2D_Array, .Tex_3D:
		mip_d := tres.target == .Tex_3D ? max(i32(1), tres.depth >> u32(level)) : tres.depth
		if layer < 0 || layer >= mip_d {
			report_misuse(ctx, .Framebuffer, "framebuffer 3D/array attachment layer out of range")
			return false
		}
		b.framebuffer_texture_layer(b, GL_FRAMEBUFFER, attachment, tres.gl_id, level, layer)
	}
	return true
}

@(private="package")
build_framebuffer_resource :: proc(ctx: ^Context, desc: Framebuffer_Desc) -> (Framebuffer_Resource, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create framebuffer while context is lost")
		return {}, false
	}
	if desc.width < 0 || desc.height < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer width and height cannot be negative")
		return {}, false
	}
	if desc.color_count < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer color_count cannot be negative")
		return {}, false
	}
	if desc.no_color && len(desc.colors) > 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer cannot specify both no_color = true and explicit colors")
		return {}, false
	}
	if desc.color_count > 0 && len(desc.color_formats) > 0 && desc.color_count != len(desc.color_formats) {
		report_misuse(ctx, .Framebuffer, "framebuffer color_count conflicts with len(color_formats)")
		return {}, false
	}
	if desc.samples < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer samples cannot be negative")
		return {}, false
	}
	if desc.samples > 0 && ctx.limits.max_samples > 0 && desc.samples > ctx.limits.max_samples {
		report_misuse(ctx, .Framebuffer, "framebuffer samples exceed max_samples")
		return {}, false
	}
	if desc.depth_texture && desc.samples > 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer depth_texture cannot be combined with multisampling")
		return {}, false
	}
	if desc.color_mipmap && desc.samples > 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer color_mipmap cannot be combined with multisampling")
		return {}, false
	}
	if desc.depth_texture && !desc.depth && desc.stencil {
		report_misuse(ctx, .Framebuffer, "Stencil8 cannot be created as a depth texture")
		return {}, false
	}
	if desc.depth_attachment.texture.id != 0 && desc.depth_attachment.renderbuffer.id != 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer depth_attachment cannot specify both texture and renderbuffer")
		return {}, false
	}

	color_count := len(desc.colors)
	if color_count == 0 && !desc.no_color {
		if len(desc.color_formats) > 0 {
			color_count = len(desc.color_formats)
		} else if desc.color_count > 0 {
			color_count = desc.color_count
		} else {
			color_count = 1
		}
	}
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if color_count > max_color {
		report_misuse(ctx, .Framebuffer, "framebuffer color attachment count exceeds hardware limit")
		return {}, false
	}
	has_any_depth := desc.depth || desc.stencil || desc.depth_attachment.texture.id != 0 || desc.depth_attachment.renderbuffer.id != 0
	if color_count == 0 && !has_any_depth {
		report_misuse(ctx, .Framebuffer, "framebuffer must have at least one color, depth, or stencil attachment")
		return {}, false
	}

	w := desc.width
	h := desc.height
	if w <= 0 || h <= 0 {
		if len(desc.colors) > 0 && desc.colors[0].texture.id != 0 {
			tres, tok := pool_get(&ctx.textures, Handle(desc.colors[0].texture))
			if !tok {
				report_misuse(ctx, .Framebuffer, "invalid color texture attachment")
				return {}, false
			}
			if desc.colors[0].level < 0 || desc.colors[0].level >= tres.levels {
				report_misuse(ctx, .Framebuffer, "color texture attachment mip level out of range")
				return {}, false
			}
			w = max(i32(1), tres.width >> u32(desc.colors[0].level))
			h = max(i32(1), tres.height >> u32(desc.colors[0].level))
		} else if len(desc.colors) > 0 && desc.colors[0].renderbuffer.id != 0 {
			rb, rok := pool_get(&ctx.renderbuffers, Handle(desc.colors[0].renderbuffer))
			if !rok {
				report_misuse(ctx, .Framebuffer, "invalid color renderbuffer attachment")
				return {}, false
			}
			w = rb.width
			h = rb.height
		} else if desc.depth_attachment.texture.id != 0 {
			tres, tok := pool_get(&ctx.textures, Handle(desc.depth_attachment.texture))
			if !tok {
				report_misuse(ctx, .Framebuffer, "invalid depth texture attachment")
				return {}, false
			}
			if desc.depth_attachment.level < 0 || desc.depth_attachment.level >= tres.levels {
				report_misuse(ctx, .Framebuffer, "depth texture attachment mip level out of range")
				return {}, false
			}
			w = max(i32(1), tres.width >> u32(desc.depth_attachment.level))
			h = max(i32(1), tres.height >> u32(desc.depth_attachment.level))
		} else if desc.depth_attachment.renderbuffer.id != 0 {
			rb, rok := pool_get(&ctx.renderbuffers, Handle(desc.depth_attachment.renderbuffer))
			if !rok {
				report_misuse(ctx, .Framebuffer, "invalid depth renderbuffer attachment")
				return {}, false
			}
			w = rb.width
			h = rb.height
		}
	}
	if w <= 0 {
		w = ctx.width
	}
	if h <= 0 {
		h = ctx.height
	}
	if w <= 0 || h <= 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer dimensions must be positive")
		return {}, false
	}

	b := &ctx.backend
	gl_id := b.create_framebuffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create framebuffer")
		return {}, false
	}

	res := Framebuffer_Resource{
		gl_id  = gl_id,
		width  = w,
		height = h,
	}

	b.bind_framebuffer(b, GL_FRAMEBUFFER, gl_id)

	expected_samples: i32 = -1
	failed := false
	for i in 0 ..< color_count {
		att_enum := GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(i))
		res.draw_bufs[i] = att_enum

		if len(desc.colors) > 0 {
			att := desc.colors[i]
			if att.texture.id == 0 && att.renderbuffer.id == 0 {
				report_misuse(ctx, .Framebuffer, "empty Framebuffer_Attachment in desc.colors")
				failed = true
				break
			}
			if att.texture.id != 0 && att.renderbuffer.id != 0 {
				report_misuse(ctx, .Framebuffer, "Framebuffer_Attachment cannot specify both texture and renderbuffer")
				failed = true
				break
			}
			if att.texture.id != 0 {
				tres, tok := pool_get(&ctx.textures, Handle(att.texture))
				if !tok {
					report_misuse(ctx, .Framebuffer, "invalid color texture handle in framebuffer")
					failed = true
					break
				}
				if !validate_color_renderable(ctx, tres.format) {
					failed = true
					break
				}
				if att.level < 0 || att.level >= tres.levels {
					report_misuse(ctx, .Framebuffer, "color texture attachment mip level out of range")
					failed = true
					break
				}
				aw := max(i32(1), tres.width >> u32(att.level))
				ah := max(i32(1), tres.height >> u32(att.level))
				if aw != w || ah != h {
					report_misuse(ctx, .Framebuffer, "color texture attachment dimensions do not match framebuffer dimensions")
					failed = true
					break
				}
				if expected_samples >= 0 && expected_samples != 0 {
					report_misuse(ctx, .Framebuffer, "framebuffer attachment sample counts do not match")
					failed = true
					break
				}
				expected_samples = 0
				if !attach_texture_to_fbo(ctx, att_enum, att.texture, att.level, att.layer, att.face) {
					failed = true
					break
				}
				texture_inc_ref(ctx, att.texture)
				res.color_textures[i] = att.texture
				res.color_levels[i] = att.level
				res.color_layers[i] = att.layer
				res.color_faces[i] = att.face
				res.color_owned[i] = false
			} else {
				rb, rok := pool_get(&ctx.renderbuffers, Handle(att.renderbuffer))
				if !rok {
					report_misuse(ctx, .Framebuffer, "invalid color renderbuffer handle in framebuffer")
					failed = true
					break
				}
				if !validate_color_renderable(ctx, rb.format) {
					failed = true
					break
				}
				if rb.width != w || rb.height != h {
					report_misuse(ctx, .Framebuffer, "color renderbuffer attachment dimensions do not match framebuffer dimensions")
					failed = true
					break
				}
				if expected_samples >= 0 && expected_samples != rb.samples {
					report_misuse(ctx, .Framebuffer, "framebuffer attachment sample counts do not match")
					failed = true
					break
				}
				expected_samples = rb.samples
				b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
				renderbuffer_inc_ref(ctx, att.renderbuffer)
				res.color_rbs[i] = att.renderbuffer
				res.color_owned[i] = false
			}
		} else {
			cfmt := desc.color_format
			if i < len(desc.color_formats) {
				cfmt = desc.color_formats[i]
			}
			if !validate_color_renderable(ctx, cfmt) {
				failed = true
				break
			}
			if expected_samples >= 0 && expected_samples != desc.samples {
				report_misuse(ctx, .Framebuffer, "framebuffer attachment sample counts do not match")
				failed = true
				break
			}
			expected_samples = desc.samples
			if desc.samples > 0 {
				rb_h, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
					format  = cfmt,
					width   = w,
					height  = h,
					samples = desc.samples,
				})
				if !rok {
					failed = true
					break
				}
				rb, _ := pool_get(&ctx.renderbuffers, Handle(rb_h))
				b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
				res.color_rbs[i] = rb_h
				res.color_owned[i] = true
			} else {
				if desc.color_mipmap && texture_format_info(cfmt).is_integer {
					report_misuse(ctx, .Framebuffer, "framebuffer color_mipmap cannot be used with integer color formats")
					failed = true
					break
				}
				min_f := desc.color_filter
				mag_f := desc.color_filter
				if desc.color_mipmap {
					if min_f == .Linear {
						min_f = .Linear_Mipmap_Linear
					} else if min_f == .Nearest {
						min_f = .Nearest_Mipmap_Nearest
					}
					if mag_f != .Nearest && mag_f != .Linear {
						mag_f = (mag_f == .Linear_Mipmap_Nearest || mag_f == .Linear_Mipmap_Linear) ? .Linear : .Nearest
					}
				}
				tex_h, tok := texture_create(ctx, Texture_Desc{
					target     = .Tex_2D,
					format     = cfmt,
					width      = w,
					height     = h,
					min_filter = min_f,
					mag_filter = mag_f,
					wrap_s     = desc.color_wrap,
					wrap_t     = desc.color_wrap,
					mipmap     = desc.color_mipmap,
				})
				if !tok {
					failed = true
					break
				}
				attach_texture_to_fbo(ctx, att_enum, tex_h, 0, 0, 0)
				res.color_textures[i] = tex_h
				res.color_owned[i] = true
			}
		}
		res.color_count += 1
	}

	if !failed {
		if desc.depth_attachment.texture.id != 0 {
			dt_res, dtok := pool_get(&ctx.textures, Handle(desc.depth_attachment.texture))
			if !dtok {
				report_misuse(ctx, .Framebuffer, "invalid depth texture handle in framebuffer")
				failed = true
			} else {
				dinfo := texture_format_info(dt_res.format)
				if (!dinfo.is_depth && !dinfo.is_stencil) || dinfo.is_compressed {
					report_misuse(ctx, .Framebuffer, "depth_attachment texture must use a depth or depth-stencil format")
					failed = true
				} else if desc.depth_attachment.level < 0 || desc.depth_attachment.level >= dt_res.levels {
					report_misuse(ctx, .Framebuffer, "depth texture attachment mip level out of range")
					failed = true
				} else {
					aw := max(i32(1), dt_res.width >> u32(desc.depth_attachment.level))
					ah := max(i32(1), dt_res.height >> u32(desc.depth_attachment.level))
					if aw != w || ah != h {
						report_misuse(ctx, .Framebuffer, "depth texture attachment dimensions do not match framebuffer dimensions")
						failed = true
					} else if expected_samples >= 0 && expected_samples != 0 {
						report_misuse(ctx, .Framebuffer, "depth texture attachment cannot be combined with multisampled color attachments")
						failed = true
					} else {
						att_enum := GL_DEPTH_ATTACHMENT
						if dinfo.is_depth && dinfo.is_stencil {
							att_enum = GL_DEPTH_STENCIL_ATTACHMENT
						} else if dinfo.is_stencil && !dinfo.is_depth {
							att_enum = GL_STENCIL_ATTACHMENT
						}
						if attach_texture_to_fbo(ctx, att_enum, desc.depth_attachment.texture, desc.depth_attachment.level, desc.depth_attachment.layer, desc.depth_attachment.face) {
							texture_inc_ref(ctx, desc.depth_attachment.texture)
							res.depth_texture = desc.depth_attachment.texture
							res.depth_level = desc.depth_attachment.level
							res.depth_layer = desc.depth_attachment.layer
							res.depth_face = desc.depth_attachment.face
							res.depth_owned = false
							res.has_depth = dinfo.is_depth
							res.has_stencil = dinfo.is_stencil
						} else {
							failed = true
						}
					}
				}
			}
		} else if desc.depth_attachment.renderbuffer.id != 0 {
			rb, rok := pool_get(&ctx.renderbuffers, Handle(desc.depth_attachment.renderbuffer))
			if !rok {
				report_misuse(ctx, .Framebuffer, "invalid depth renderbuffer handle in framebuffer")
				failed = true
			} else {
				dinfo := texture_format_info(rb.format)
				if !dinfo.is_depth && !dinfo.is_stencil {
					report_misuse(ctx, .Framebuffer, "depth_attachment renderbuffer must use a depth or stencil format")
					failed = true
				} else if rb.width != w || rb.height != h {
					report_misuse(ctx, .Framebuffer, "depth renderbuffer attachment dimensions do not match framebuffer dimensions")
					failed = true
				} else if expected_samples >= 0 && expected_samples != rb.samples {
					report_misuse(ctx, .Framebuffer, "depth renderbuffer sample count does not match color attachments")
					failed = true
				} else {
					att_enum := GL_DEPTH_ATTACHMENT
					if dinfo.is_depth && dinfo.is_stencil {
						att_enum = GL_DEPTH_STENCIL_ATTACHMENT
					} else if dinfo.is_stencil && !dinfo.is_depth {
						att_enum = GL_STENCIL_ATTACHMENT
					}
					b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
					renderbuffer_inc_ref(ctx, desc.depth_attachment.renderbuffer)
					res.depth_rb = desc.depth_attachment.renderbuffer
					res.depth_owned = false
					res.has_depth = dinfo.is_depth
					res.has_stencil = dinfo.is_stencil
				}
			}
		} else if desc.depth || desc.stencil {
			dfmt, dfmt_ok := resolve_depth_stencil_format(ctx, desc.depth, desc.stencil, desc.depth_format)
			if !dfmt_ok {
				failed = true
			} else if expected_samples >= 0 && expected_samples != desc.samples {
				report_misuse(ctx, .Framebuffer, "owned depth attachment sample count does not match color attachments")
				failed = true
			} else {
				att_enum := GL_DEPTH_ATTACHMENT
				if desc.depth && desc.stencil {
					att_enum = GL_DEPTH_STENCIL_ATTACHMENT
				} else if !desc.depth && desc.stencil {
					att_enum = GL_STENCIL_ATTACHMENT
				}

				if desc.depth_texture {
					tex_h, tok := texture_create(ctx, Texture_Desc{
						target     = .Tex_2D,
						format     = dfmt,
						width      = w,
						height     = h,
						min_filter = .Nearest,
						mag_filter = .Nearest,
						wrap_s     = .Clamp_To_Edge,
						wrap_t     = .Clamp_To_Edge,
					})
					if !tok {
						failed = true
					} else {
						attach_texture_to_fbo(ctx, att_enum, tex_h, 0, 0, 0)
						res.depth_texture = tex_h
						res.depth_owned = true
						res.has_depth = desc.depth
						res.has_stencil = desc.stencil
					}
				} else {
					rb_h, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
						format  = dfmt,
						width   = w,
						height  = h,
						samples = desc.samples,
					})
					if !rok {
						failed = true
					} else {
						rb, _ := pool_get(&ctx.renderbuffers, Handle(rb_h))
						b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
						res.depth_rb = rb_h
						res.depth_owned = true
						res.has_depth = desc.depth
						res.has_stencil = desc.stencil
					}
				}
			}
		}
	}

	if !failed {
		if res.color_count > 0 {
			b.draw_buffers(b, res.draw_bufs[:res.color_count], false)
		} else {
			none := [1]GL_Enum{GL_NONE}
			b.draw_buffers(b, none[:], false)
		}
		status := b.check_framebuffer_status(b, GL_FRAMEBUFFER)
		if status != GL_FRAMEBUFFER_COMPLETE {
			set_error(ctx, "framebuffer incomplete")
			failed = true
		}
	}

	cur_fb_gl: u32 = 0
	if ctx.current_state.framebuffer.id != 0 {
		if cfb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
			cur_fb_gl = cfb.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_gl)

	if failed {
		for i in 0 ..< res.color_count {
			if res.color_textures[i].id != 0 {
				texture_dec_ref(ctx, res.color_textures[i])
			}
			if res.color_rbs[i].id != 0 {
				renderbuffer_dec_ref(ctx, res.color_rbs[i])
			}
		}
		if res.depth_texture.id != 0 {
			texture_dec_ref(ctx, res.depth_texture)
		}
		if res.depth_rb.id != 0 {
			renderbuffer_dec_ref(ctx, res.depth_rb)
		}
		b.delete_framebuffer(b, gl_id)
		return {}, false
	}

	res.samples = expected_samples > 0 ? expected_samples : 0
	replace_label(ctx, &res.label, desc.label)
	apply_object_label(ctx, GL_FRAMEBUFFER, gl_id, res.label)
	return res, true
}

framebuffer_create :: proc(ctx: ^Context, desc: Framebuffer_Desc) -> (Framebuffer_Handle, bool) {
	res, ok := build_framebuffer_resource(ctx, desc)
	if !ok {
		return {}, false
	}
	handle := Framebuffer_Handle(pool_alloc(&ctx.framebuffers, res))
	ctx.stats.framebuffer_count += 1
	return handle, true
}

framebuffer_update :: proc(ctx: ^Context, fb: Framebuffer_Handle, desc: Framebuffer_Desc) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot update framebuffer while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_update called with invalid framebuffer handle")
		return false
	}
	new_res, nok := build_framebuffer_resource(ctx, desc)
	if !nok {
		return false
	}

	old := res^
	if len(new_res.label) == 0 && len(old.label) > 0 {
		new_res.label = old.label
		old.label = ""
		apply_object_label(ctx, GL_FRAMEBUFFER, new_res.gl_id, new_res.label)
	} else {
		replace_label(ctx, &old.label, "")
	}
	res^ = new_res

	for i in 0 ..< old.color_count {
		if old.color_textures[i].id != 0 {
			texture_dec_ref(ctx, old.color_textures[i])
		}
		if old.color_rbs[i].id != 0 {
			renderbuffer_dec_ref(ctx, old.color_rbs[i])
		}
	}
	if old.depth_texture.id != 0 {
		texture_dec_ref(ctx, old.depth_texture)
	}
	if old.depth_rb.id != 0 {
		renderbuffer_dec_ref(ctx, old.depth_rb)
	}
	if !ctx.context_lost && old.gl_id != 0 {
		ctx.backend.delete_framebuffer(&ctx.backend, old.gl_id)
	}

	if ctx.current_state.framebuffer == fb {
		_ = bind_framebuffer_internal(ctx, fb)
		ctx.state_dirty = true
	} else if ctx.next_state.framebuffer == fb {
		ctx.state_dirty = true
	}
	return true
}

framebuffer_color_texture :: proc(ctx: ^Context, fb: Framebuffer_Handle, index: int = 0) -> Texture_Handle {
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok || index < 0 || index >= res.color_count {
		return {}
	}
	return res.color_textures[index]
}

framebuffer_generate_mipmaps :: proc(ctx: ^Context, fb: Framebuffer_Handle, attachment: int = 0) -> bool {
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_generate_mipmaps called with invalid framebuffer handle")
		return false
	}
	if attachment < 0 || attachment >= res.color_count || res.color_textures[attachment].id == 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_generate_mipmaps color attachment has no texture")
		return false
	}
	return texture_generate_mipmaps(ctx, res.color_textures[attachment])
}

framebuffer_depth_texture :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Texture_Handle {
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		return {}
	}
	return res.depth_texture
}

framebuffer_depth_renderbuffer :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> Renderbuffer_Handle {
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		return {}
	}
	return res.depth_rb
}

framebuffer_size :: proc(ctx: ^Context, fb: Framebuffer_Handle) -> (i32, i32) {
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		return 0, 0
	}
	return res.width, res.height
}

framebuffer_resize :: proc(ctx: ^Context, fb: Framebuffer_Handle, width, height: i32) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot resize framebuffer while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_resize called with invalid framebuffer handle")
		return false
	}
	if width <= 0 || height <= 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_resize dimensions must be positive")
		return false
	}
	if res.width == width && res.height == height {
		return true
	}

	for i in 0 ..< res.color_count {
		if res.color_textures[i].id != 0 {
			tres, tok := pool_get(&ctx.textures, Handle(res.color_textures[i]))
			if !tok {
				report_misuse(ctx, .Framebuffer, "framebuffer color texture handle is invalid")
				return false
			}
			if !res.color_owned[i] {
				aw := max(i32(1), tres.width >> u32(res.color_levels[i]))
				ah := max(i32(1), tres.height >> u32(res.color_levels[i]))
				if aw != width || ah != height {
					report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with external color texture of different size; resize attachment first")
					return false
				}
			} else {
				if tres.immutable || texture_format_info(tres.format).is_compressed {
					report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with immutable or compressed color texture")
					return false
				}
				if !validate_texture_dims(ctx, tres.target, width, height, tres.depth) {
					return false
				}
			}
		}
		if res.color_rbs[i].id != 0 {
			rb, rok := pool_get(&ctx.renderbuffers, Handle(res.color_rbs[i]))
			if !rok {
				report_misuse(ctx, .Framebuffer, "framebuffer color renderbuffer handle is invalid")
				return false
			}
			if !res.color_owned[i] {
				if rb.width != width || rb.height != height {
					report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with external color renderbuffer of different size; resize attachment first")
					return false
				}
			} else if !validate_renderbuffer_params(ctx, rb.format, width, height, rb.samples) {
				return false
			}
		}
	}
	if res.depth_texture.id != 0 {
		tres, tok := pool_get(&ctx.textures, Handle(res.depth_texture))
		if !tok {
			report_misuse(ctx, .Framebuffer, "framebuffer depth texture handle is invalid")
			return false
		}
		if !res.depth_owned {
			aw := max(i32(1), tres.width >> u32(res.depth_level))
			ah := max(i32(1), tres.height >> u32(res.depth_level))
			if aw != width || ah != height {
				report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with external depth texture of different size; resize attachment first")
				return false
			}
		} else {
			if tres.immutable || texture_format_info(tres.format).is_compressed {
				report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with immutable or compressed depth texture")
				return false
			}
			if !validate_texture_dims(ctx, tres.target, width, height, tres.depth) {
				return false
			}
		}
	}
	if res.depth_rb.id != 0 {
		rb, rok := pool_get(&ctx.renderbuffers, Handle(res.depth_rb))
		if !rok {
			report_misuse(ctx, .Framebuffer, "framebuffer depth renderbuffer handle is invalid")
			return false
		}
		if !res.depth_owned {
			if rb.width != width || rb.height != height {
				report_misuse(ctx, .Framebuffer, "cannot resize framebuffer with external depth renderbuffer of different size; resize attachment first")
				return false
			}
		} else if !validate_renderbuffer_params(ctx, rb.format, width, height, rb.samples) {
			return false
		}
	}

	for i in 0 ..< res.color_count {
		if res.color_owned[i] {
			if res.color_textures[i].id != 0 {
				_, _, td := texture_dimensions(ctx, res.color_textures[i])
				if !texture_resize(ctx, res.color_textures[i], width, height, max(td, i32(1))) {
					return false
				}
			}
			if res.color_rbs[i].id != 0 {
				if !renderbuffer_resize(ctx, res.color_rbs[i], width, height) {
					return false
				}
			}
		}
	}
	if res.depth_owned {
		if res.depth_texture.id != 0 {
			_, _, td := texture_dimensions(ctx, res.depth_texture)
			if !texture_resize(ctx, res.depth_texture, width, height, max(td, i32(1))) {
				return false
			}
		}
		if res.depth_rb.id != 0 {
			if !renderbuffer_resize(ctx, res.depth_rb, width, height) {
				return false
			}
		}
	}

	res.width = width
	res.height = height
	if ctx.current_state.framebuffer == fb || ctx.next_state.framebuffer == fb {
		ctx.state_dirty = true
	}
	return true
}

framebuffer_destroy :: proc(ctx: ^Context, fb: Framebuffer_Handle) {
	res, ok := pool_free(&ctx.framebuffers, Handle(fb))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_destroy called with invalid or already-destroyed handle")
		return
	}

	if ctx.current_state.framebuffer == fb {
		ctx.current_state.framebuffer = {}
		if !ctx.context_lost {
			ctx.backend.bind_framebuffer(&ctx.backend, GL_FRAMEBUFFER, 0)
		}
		ctx.state_dirty = true
	}
	if ctx.next_state.framebuffer == fb {
		ctx.next_state.framebuffer = {}
		ctx.state_dirty = true
	}

	for i in 0 ..< res.color_count {
		if res.color_textures[i].id != 0 {
			texture_dec_ref(ctx, res.color_textures[i])
		}
		if res.color_rbs[i].id != 0 {
			renderbuffer_dec_ref(ctx, res.color_rbs[i])
		}
	}
	if res.depth_texture.id != 0 {
		texture_dec_ref(ctx, res.depth_texture)
	}
	if res.depth_rb.id != 0 {
		renderbuffer_dec_ref(ctx, res.depth_rb)
	}

	if !ctx.context_lost && res.gl_id != 0 {
		ctx.backend.delete_framebuffer(&ctx.backend, res.gl_id)
	}
	replace_label(ctx, &res.label, "")
	ctx.stats.framebuffer_count -= 1
}

Framebuffer_Cube_Desc :: struct {
	radius:        i32,
	color_count:   int,
	color_format:  Texture_Format,
	color_formats: []Texture_Format,
	color_filter:  Filter_Mode,
	depth:         bool,
	stencil:       bool,
	depth_format:  Texture_Format,
	label:         string,
}

Framebuffer_Cube_Resource :: struct {
	radius:         i32,
	color_count:    int,
	color_textures: [MAX_COLOR_ATTACHMENTS]Texture_Handle,
	depth_rb:       Renderbuffer_Handle,
	faces:          [6]Framebuffer_Handle,
}

framebuffer_cube_create :: proc(ctx: ^Context, desc: Framebuffer_Cube_Desc) -> (Framebuffer_Cube_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create framebuffer cube while context is lost")
		return {}, false
	}
	if desc.radius <= 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_create radius must be positive")
		return {}, false
	}
	if desc.color_count < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_create color_count cannot be negative")
		return {}, false
	}
	if desc.color_count > 0 && len(desc.color_formats) > 0 && desc.color_count != len(desc.color_formats) {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_create color_count conflicts with len(color_formats)")
		return {}, false
	}
	radius := desc.radius
	count := len(desc.color_formats) > 0 ? len(desc.color_formats) : (desc.color_count > 0 ? desc.color_count : 1)
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_create color attachment count exceeds hardware limit")
		return {}, false
	}

	res := Framebuffer_Cube_Resource{
		radius      = radius,
		color_count = count,
	}

	failed := false
	for i in 0 ..< count {
		cfmt := i < len(desc.color_formats) ? desc.color_formats[i] : desc.color_format
		if !validate_color_renderable(ctx, cfmt) {
			failed = true
			break
		}
		tex, tok := texture_create(ctx, Texture_Desc{
			target     = .Tex_Cube,
			format     = cfmt,
			width      = radius,
			height     = radius,
			min_filter = desc.color_filter,
			mag_filter = desc.color_filter,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			wrap_r     = .Clamp_To_Edge,
			label      = desc.label,
		})
		if !tok {
			failed = true
			break
		}
		res.color_textures[i] = tex
	}

	if !failed && (desc.depth || desc.stencil) {
		dfmt, dfmt_ok := resolve_depth_stencil_format(ctx, desc.depth, desc.stencil, desc.depth_format)
		if !dfmt_ok {
			failed = true
		} else {
			rb, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
				format = dfmt,
				width  = radius,
				height = radius,
				label  = desc.label,
			})
			if !rok {
				failed = true
			} else {
				res.depth_rb = rb
			}
		}
	}

	if !failed {
		for face in 0 ..< 6 {
			atts: [MAX_COLOR_ATTACHMENTS]Framebuffer_Attachment
			for i in 0 ..< count {
				atts[i] = Framebuffer_Attachment{
					texture = res.color_textures[i],
					face    = i32(face),
				}
			}
			fb_desc := Framebuffer_Desc{
				width   = radius,
				height  = radius,
				colors  = atts[:count],
				stencil = desc.stencil,
				label   = desc.label,
			}
			if res.depth_rb.id != 0 {
				fb_desc.depth_attachment = Framebuffer_Attachment{renderbuffer = res.depth_rb}
			}
			fb, fok := framebuffer_create(ctx, fb_desc)
			if !fok {
				failed = true
				break
			}
			res.faces[face] = fb
		}
	}

	if failed {
		for face in 0 ..< 6 {
			if res.faces[face].id != 0 {
				framebuffer_destroy(ctx, res.faces[face])
			}
		}
		for i in 0 ..< count {
			if res.color_textures[i].id != 0 {
				texture_destroy(ctx, res.color_textures[i])
			}
		}
		if res.depth_rb.id != 0 {
			renderbuffer_destroy(ctx, res.depth_rb)
		}
		return {}, false
	}

	h := Framebuffer_Cube_Handle(pool_alloc(&ctx.framebuffer_cubes, res))
	ctx.stats.framebuffer_cube_count += 1
	return h, true
}

framebuffer_cube_face :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, face: int) -> Framebuffer_Handle {
	if face < 0 || face >= 6 {
		return {}
	}
	if res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube)); ok {
		return res.faces[face]
	}
	return {}
}

framebuffer_cube_color_texture :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, index: int = 0) -> Texture_Handle {
	if res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube)); ok {
		if index >= 0 && index < res.color_count {
			return res.color_textures[index]
		}
	}
	return {}
}

framebuffer_cube_resize :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, radius: i32) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot resize framebuffer cube while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_resize called with invalid cube handle")
		return false
	}
	if radius <= 0 || radius > ctx.limits.max_cube_map_size {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_resize radius out of range")
		return false
	}
	if res.depth_rb.id != 0 && radius > ctx.limits.max_renderbuffer_size {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_resize radius exceeds max_renderbuffer_size")
		return false
	}
	if res.radius == radius {
		return true
	}
	for i in 0 ..< res.color_count {
		if !texture_resize(ctx, res.color_textures[i], radius, radius) {
			return false
		}
	}
	if res.depth_rb.id != 0 {
		if !renderbuffer_resize(ctx, res.depth_rb, radius, radius) {
			return false
		}
	}
	for face in 0 ..< 6 {
		if f, fok := pool_get(&ctx.framebuffers, Handle(res.faces[face])); fok {
			f.width = radius
			f.height = radius
		}
		if ctx.current_state.framebuffer == res.faces[face] || ctx.next_state.framebuffer == res.faces[face] {
			ctx.state_dirty = true
		}
	}
	res.radius = radius
	return true
}

framebuffer_cube_radius :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle) -> i32 {
	if res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube)); ok {
		return res.radius
	}
	return 0
}

framebuffer_cube_update :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, desc: Framebuffer_Cube_Desc) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot update framebuffer cube while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_update called with invalid cube handle")
		return false
	}
	if desc.radius < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_update radius cannot be negative")
		return false
	}
	if desc.color_count < 0 {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_update color_count cannot be negative")
		return false
	}
	if desc.color_count > 0 && len(desc.color_formats) > 0 && desc.color_count != len(desc.color_formats) {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_update color_count conflicts with len(color_formats)")
		return false
	}
	radius := desc.radius > 0 ? desc.radius : res.radius
	count := len(desc.color_formats) > 0 ? len(desc.color_formats) : (desc.color_count > 0 ? desc.color_count : 1)
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_update color attachment count exceeds hardware limit")
		return false
	}

	new_textures: [MAX_COLOR_ATTACHMENTS]Texture_Handle
	new_depth_rb: Renderbuffer_Handle
	new_face_res: [6]Framebuffer_Resource
	built_faces := 0
	failed := false

	for i in 0 ..< count {
		cfmt := i < len(desc.color_formats) ? desc.color_formats[i] : desc.color_format
		if !validate_color_renderable(ctx, cfmt) {
			failed = true
			break
		}
		tex, tok := texture_create(ctx, Texture_Desc{
			target     = .Tex_Cube,
			format     = cfmt,
			width      = radius,
			height     = radius,
			min_filter = desc.color_filter,
			mag_filter = desc.color_filter,
			wrap_s     = .Clamp_To_Edge,
			wrap_t     = .Clamp_To_Edge,
			wrap_r     = .Clamp_To_Edge,
			label      = desc.label,
		})
		if !tok {
			failed = true
			break
		}
		new_textures[i] = tex
	}

	if !failed && (desc.depth || desc.stencil) {
		dfmt, dfmt_ok := resolve_depth_stencil_format(ctx, desc.depth, desc.stencil, desc.depth_format)
		if !dfmt_ok {
			failed = true
		} else {
			rb, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
				format = dfmt,
				width  = radius,
				height = radius,
				label  = desc.label,
			})
			if !rok {
				failed = true
			} else {
				new_depth_rb = rb
			}
		}
	}

	if !failed {
		for face in 0 ..< 6 {
			atts: [MAX_COLOR_ATTACHMENTS]Framebuffer_Attachment
			for i in 0 ..< count {
				atts[i] = Framebuffer_Attachment{
					texture = new_textures[i],
					face    = i32(face),
				}
			}
			fb_desc := Framebuffer_Desc{
				width   = radius,
				height  = radius,
				colors  = atts[:count],
				stencil = desc.stencil,
				label   = desc.label,
			}
			if new_depth_rb.id != 0 {
				fb_desc.depth_attachment = Framebuffer_Attachment{renderbuffer = new_depth_rb}
			}
			fres, fok := build_framebuffer_resource(ctx, fb_desc)
			if !fok {
				failed = true
				break
			}
			new_face_res[face] = fres
			built_faces += 1
		}
	}

	if failed {
		for f in 0 ..< built_faces {
			fr := new_face_res[f]
			for i in 0 ..< fr.color_count {
				if fr.color_textures[i].id != 0 {
					texture_dec_ref(ctx, fr.color_textures[i])
				}
				if fr.color_rbs[i].id != 0 {
					renderbuffer_dec_ref(ctx, fr.color_rbs[i])
				}
			}
			if fr.depth_texture.id != 0 {
				texture_dec_ref(ctx, fr.depth_texture)
			}
			if fr.depth_rb.id != 0 {
				renderbuffer_dec_ref(ctx, fr.depth_rb)
			}
			if !ctx.context_lost && fr.gl_id != 0 {
				ctx.backend.delete_framebuffer(&ctx.backend, fr.gl_id)
			}
		}
		for i in 0 ..< count {
			if new_textures[i].id != 0 {
				texture_destroy(ctx, new_textures[i])
			}
		}
		if new_depth_rb.id != 0 {
			renderbuffer_destroy(ctx, new_depth_rb)
		}
		return false
	}

	for face in 0 ..< 6 {
		fres, fok := pool_get(&ctx.framebuffers, Handle(res.faces[face]))
		if !fok {
			continue
		}
		old := fres^
		fres^ = new_face_res[face]
		for i in 0 ..< old.color_count {
			if old.color_textures[i].id != 0 {
				texture_dec_ref(ctx, old.color_textures[i])
			}
			if old.color_rbs[i].id != 0 {
				renderbuffer_dec_ref(ctx, old.color_rbs[i])
			}
		}
		if old.depth_texture.id != 0 {
			texture_dec_ref(ctx, old.depth_texture)
		}
		if old.depth_rb.id != 0 {
			renderbuffer_dec_ref(ctx, old.depth_rb)
		}
		if !ctx.context_lost && old.gl_id != 0 {
			ctx.backend.delete_framebuffer(&ctx.backend, old.gl_id)
		}
		if ctx.current_state.framebuffer == res.faces[face] {
			_ = bind_framebuffer_internal(ctx, res.faces[face])
			ctx.state_dirty = true
		} else if ctx.next_state.framebuffer == res.faces[face] {
			ctx.state_dirty = true
		}
	}

	for i in 0 ..< res.color_count {
		if res.color_textures[i].id != 0 {
			texture_destroy(ctx, res.color_textures[i])
		}
	}
	if res.depth_rb.id != 0 {
		renderbuffer_destroy(ctx, res.depth_rb)
	}

	res.radius = radius
	res.color_count = count
	res.color_textures = new_textures
	res.depth_rb = new_depth_rb
	return true
}

framebuffer_cube_clear :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle, opts: Clear_Options) {
	if ctx.context_lost {
		return
	}
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_clear called with invalid cube handle")
		return
	}
	for face in 0 ..< 6 {
		c := opts
		c.framebuffer = res.faces[face]
		clear(ctx, c)
	}
}

framebuffer_cube_destroy :: proc(ctx: ^Context, cube: Framebuffer_Cube_Handle) {
	res, ok := pool_free(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
		report_misuse(ctx, .Framebuffer, "framebuffer_cube_destroy called with invalid or already-destroyed handle")
		return
	}
	for face in 0 ..< 6 {
		if res.faces[face].id != 0 {
			framebuffer_destroy(ctx, res.faces[face])
		}
	}
	for i in 0 ..< res.color_count {
		if res.color_textures[i].id != 0 {
			texture_destroy(ctx, res.color_textures[i])
		}
	}
	if res.depth_rb.id != 0 {
		renderbuffer_destroy(ctx, res.depth_rb)
	}
	ctx.stats.framebuffer_cube_count -= 1
}

@(private="package")
restore_renderbuffers :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.renderbuffers.slots {
		if !slot.alive {
			continue
		}
		rb := &slot.item
		gl_id := b.create_renderbuffer(b)
		rb.gl_id = gl_id
		if gl_id != 0 {
			info := texture_format_info(rb.format)
			b.bind_renderbuffer(b, gl_id)
			if rb.samples > 0 {
				b.renderbuffer_storage_multisample(b, rb.samples, info.internal_format, rb.width, rb.height)
			} else {
				b.renderbuffer_storage(b, info.internal_format, rb.width, rb.height)
			}
			b.bind_renderbuffer(b, 0)
			apply_object_label(ctx, GL_RENDERBUFFER, gl_id, rb.label)
		}
	}
}

@(private="package")
restore_framebuffers :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.framebuffers.slots {
		if !slot.alive {
			continue
		}
		fb := &slot.item
		gl_id := b.create_framebuffer(b)
		fb.gl_id = gl_id
		if gl_id == 0 {
			continue
		}
		b.bind_framebuffer(b, GL_FRAMEBUFFER, gl_id)
		for i in 0 ..< fb.color_count {
			att_enum := GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(i))
			if fb.color_textures[i].id != 0 {
				attach_texture_to_fbo(ctx, att_enum, fb.color_textures[i], fb.color_levels[i], fb.color_layers[i], fb.color_faces[i])
			} else if fb.color_rbs[i].id != 0 {
				if rb, ok := pool_get(&ctx.renderbuffers, Handle(fb.color_rbs[i])); ok {
					b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
				}
			}
		}
		if fb.depth_texture.id != 0 {
			att_enum := fb.has_stencil ? GL_DEPTH_STENCIL_ATTACHMENT : GL_DEPTH_ATTACHMENT
			attach_texture_to_fbo(ctx, att_enum, fb.depth_texture, fb.depth_level, fb.depth_layer, fb.depth_face)
		} else if fb.depth_rb.id != 0 {
			att_enum := GL_DEPTH_ATTACHMENT
			if fb.has_depth && fb.has_stencil {
				att_enum = GL_DEPTH_STENCIL_ATTACHMENT
			} else if !fb.has_depth && fb.has_stencil {
				att_enum = GL_STENCIL_ATTACHMENT
			}
			if rb, ok := pool_get(&ctx.renderbuffers, Handle(fb.depth_rb)); ok {
				b.framebuffer_renderbuffer(b, GL_FRAMEBUFFER, att_enum, rb.gl_id)
			}
		}
		if fb.color_count > 0 {
			b.draw_buffers(b, fb.draw_bufs[:fb.color_count], false)
		} else {
			none := [1]GL_Enum{GL_NONE}
			b.draw_buffers(b, none[:], false)
		}
		apply_object_label(ctx, GL_FRAMEBUFFER, gl_id, fb.label)
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, 0)
}
