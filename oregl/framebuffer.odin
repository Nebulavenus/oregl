package oregl

Renderbuffer_Resource :: struct {
	gl_id:     u32,
	format:    Texture_Format,
	width:     i32,
	height:    i32,
	samples:   i32,
	ref_count: int,
	bytes:     int,
}

Renderbuffer_Desc :: struct {
	format:  Texture_Format,
	width:   i32,
	height:  i32,
	samples: i32,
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
	colors:           []Framebuffer_Attachment,
	depth:            bool,
	stencil:          bool,
	depth_texture:    bool,
	depth_format:     Texture_Format,
	depth_attachment: Framebuffer_Attachment,
	samples:          i32,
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
}

renderbuffer_create :: proc(ctx: ^Context, desc: Renderbuffer_Desc) -> (Renderbuffer_Handle, bool) {
	w := desc.width > 0 ? desc.width : 1
	h := desc.height > 0 ? desc.height : 1

	b := &ctx.backend
	gl_id := b.create_renderbuffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create renderbuffer")
		return {}, false
	}

	info := texture_format_info(desc.format)
	samples := desc.samples
	if samples > 0 && ctx.limits.max_samples > 0 {
		samples = min(samples, ctx.limits.max_samples)
	}
	b.bind_renderbuffer(b, gl_id)
	if samples > 0 {
		b.renderbuffer_storage_multisample(b, samples, info.internal_format, w, h)
	} else {
		b.renderbuffer_storage(b, info.internal_format, w, h)
	}
	b.bind_renderbuffer(b, 0)

	res := Renderbuffer_Resource{
		gl_id     = gl_id,
		format    = desc.format,
		width     = w,
		height    = h,
		samples   = samples,
		ref_count = 1,
		bytes     = int(w) * int(h) * int(info.bytes_per_pixel) * int(max(samples, 1)),
	}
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
	res, ok := pool_get(&ctx.renderbuffers, Handle(handle))
	if !ok {
		return false
	}
	w := desc.width > 0 ? desc.width : res.width
	h := desc.height > 0 ? desc.height : res.height
	samples := desc.samples
	if samples > 0 && ctx.limits.max_samples > 0 {
		samples = min(samples, ctx.limits.max_samples)
	}
	info := texture_format_info(desc.format)
	b := &ctx.backend
	b.bind_renderbuffer(b, res.gl_id)
	if samples > 0 {
		b.renderbuffer_storage_multisample(b, samples, info.internal_format, w, h)
	} else {
		b.renderbuffer_storage(b, info.internal_format, w, h)
	}
	b.bind_renderbuffer(b, 0)

	new_bytes := int(w) * int(h) * int(info.bytes_per_pixel) * int(max(samples, 1))
	ctx.stats.renderbuffer_bytes += new_bytes - res.bytes
	res.format = desc.format
	res.width = w
	res.height = h
	res.samples = samples
	res.bytes = new_bytes
	return true
}

renderbuffer_resize :: proc(ctx: ^Context, handle: Renderbuffer_Handle, width, height: i32) -> bool {
	res, ok := pool_get(&ctx.renderbuffers, Handle(handle))
	if !ok || width <= 0 || height <= 0 {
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

renderbuffer_inc_ref :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	if res, ok := pool_get(&ctx.renderbuffers, Handle(handle)); ok {
		res.ref_count += 1
	}
}

renderbuffer_dec_ref :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	if res, ok := pool_get(&ctx.renderbuffers, Handle(handle)); ok {
		res.ref_count -= 1
		if res.ref_count <= 0 {
			renderbuffer_destroy_immediate(ctx, handle)
		}
	}
}

renderbuffer_destroy_immediate :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	res, ok := pool_free(&ctx.renderbuffers, Handle(handle))
	if !ok {
		return
	}
	if res.gl_id != 0 {
		ctx.backend.delete_renderbuffer(&ctx.backend, res.gl_id)
	}
	ctx.stats.renderbuffer_count -= 1
	ctx.stats.renderbuffer_bytes -= res.bytes
}

renderbuffer_destroy :: proc(ctx: ^Context, handle: Renderbuffer_Handle) {
	renderbuffer_dec_ref(ctx, handle)
}

attach_texture_to_fbo :: proc(ctx: ^Context, attachment: GL_Enum, tex: Texture_Handle, level, layer, face: i32) -> bool {
	tres, ok := pool_get(&ctx.textures, Handle(tex))
	if !ok {
		return false
	}
	b := &ctx.backend
	switch tres.target {
	case .Tex_2D:
		b.framebuffer_texture_2d(b, GL_FRAMEBUFFER, attachment, GL_TEXTURE_2D, tres.gl_id, level)
	case .Tex_Cube:
		ft := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		b.framebuffer_texture_2d(b, GL_FRAMEBUFFER, attachment, ft, tres.gl_id, level)
	case .Tex_2D_Array, .Tex_3D:
		b.framebuffer_texture_layer(b, GL_FRAMEBUFFER, attachment, tres.gl_id, level, layer)
	}
	return true
}

build_framebuffer_resource :: proc(ctx: ^Context, desc: Framebuffer_Desc) -> (Framebuffer_Resource, bool) {
	b := &ctx.backend
	gl_id := b.create_framebuffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create framebuffer")
		return {}, false
	}

	w := desc.width
	h := desc.height
	if w <= 0 || h <= 0 {
		if len(desc.colors) > 0 && desc.colors[0].texture.id != 0 {
			tw, th := texture_size(ctx, desc.colors[0].texture)
			lvl := max(desc.colors[0].level, i32(0))
			w = max(i32(1), tw >> u32(lvl))
			h = max(i32(1), th >> u32(lvl))
		} else if len(desc.colors) > 0 && desc.colors[0].renderbuffer.id != 0 {
			if rb, ok := pool_get(&ctx.renderbuffers, Handle(desc.colors[0].renderbuffer)); ok {
				w = rb.width
				h = rb.height
			}
		} else if desc.depth_attachment.texture.id != 0 {
			tw, th := texture_size(ctx, desc.depth_attachment.texture)
			lvl := max(desc.depth_attachment.level, i32(0))
			w = max(i32(1), tw >> u32(lvl))
			h = max(i32(1), th >> u32(lvl))
		} else if desc.depth_attachment.renderbuffer.id != 0 {
			if rb, ok := pool_get(&ctx.renderbuffers, Handle(desc.depth_attachment.renderbuffer)); ok {
				w = rb.width
				h = rb.height
			}
		}
	}
	if w <= 0 {
		w = ctx.width
	}
	if h <= 0 {
		h = ctx.height
	}

	res := Framebuffer_Resource{
		gl_id  = gl_id,
		width  = w,
		height = h,
	}

	b.bind_framebuffer(b, GL_FRAMEBUFFER, gl_id)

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
		color_count = max_color
	}

	failed := false
	for i in 0 ..< color_count {
		att_enum := GL_Enum(u32(GL_COLOR_ATTACHMENT0) + u32(i))
		res.draw_bufs[i] = att_enum

		if i < len(desc.colors) && (desc.colors[i].texture.id != 0 || desc.colors[i].renderbuffer.id != 0) {
			att := desc.colors[i]
			if att.texture.id != 0 {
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
			} else if att.renderbuffer.id != 0 {
				rb, rok := pool_get(&ctx.renderbuffers, Handle(att.renderbuffer))
				if !rok {
					failed = true
					break
				}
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
				tex_h, tok := texture_create(ctx, Texture_Desc{
					target     = .Tex_2D,
					format     = cfmt,
					width      = w,
					height     = h,
					min_filter = desc.color_filter,
					mag_filter = desc.color_filter,
					wrap_s     = desc.color_wrap,
					wrap_t     = desc.color_wrap,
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
			if dt_res, dtok := pool_get(&ctx.textures, Handle(desc.depth_attachment.texture)); dtok {
				dinfo := texture_format_info(dt_res.format)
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
			} else {
				failed = true
			}
		} else if desc.depth_attachment.renderbuffer.id != 0 {
			if rb, rok := pool_get(&ctx.renderbuffers, Handle(desc.depth_attachment.renderbuffer)); rok {
				dinfo := texture_format_info(rb.format)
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
			} else {
				failed = true
			}
		} else if desc.depth || desc.stencil {
			dfmt := desc.depth_format
			if desc.depth && desc.stencil {
				if dfmt != .Depth24_Stencil8 {
					dfmt = .Depth24_Stencil8
				}
			} else if desc.depth {
				if dfmt != .Depth16 && dfmt != .Depth24 && dfmt != .Depth32F && dfmt != .Depth24_Stencil8 {
					dfmt = .Depth24
				}
			} else {
				dfmt = .Stencil8
			}

			att_enum := GL_DEPTH_ATTACHMENT
			if desc.depth && desc.stencil {
				att_enum = GL_DEPTH_STENCIL_ATTACHMENT
			} else if !desc.depth && desc.stencil {
				att_enum = GL_STENCIL_ATTACHMENT
			}

			if desc.depth_texture && desc.samples == 0 && desc.depth {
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
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok {
		return false
	}
	new_res, nok := build_framebuffer_resource(ctx, desc)
	if !nok {
		return false
	}

	old := res^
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
	if old.gl_id != 0 {
		ctx.backend.delete_framebuffer(&ctx.backend, old.gl_id)
	}

	if ctx.current_state.framebuffer == fb {
		bind_framebuffer_internal(ctx, fb)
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
	res, ok := pool_get(&ctx.framebuffers, Handle(fb))
	if !ok || width <= 0 || height <= 0 {
		return false
	}
	if res.width == width && res.height == height {
		return true
	}

	for i in 0 ..< res.color_count {
		if res.color_textures[i].id != 0 {
			tres, tok := pool_get(&ctx.textures, Handle(res.color_textures[i]))
			if !tok || tres.immutable || texture_format_info(tres.format).is_compressed {
				return false
			}
		}
		if res.color_rbs[i].id != 0 {
			if _, rok := pool_get(&ctx.renderbuffers, Handle(res.color_rbs[i])); !rok {
				return false
			}
		}
	}
	if res.depth_texture.id != 0 {
		tres, tok := pool_get(&ctx.textures, Handle(res.depth_texture))
		if !tok || tres.immutable || texture_format_info(tres.format).is_compressed {
			return false
		}
	}
	if res.depth_rb.id != 0 {
		if _, rok := pool_get(&ctx.renderbuffers, Handle(res.depth_rb)); !rok {
			return false
		}
	}

	for i in 0 ..< res.color_count {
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
		return
	}

	if ctx.current_state.framebuffer == fb {
		ctx.current_state.framebuffer = {}
		ctx.backend.bind_framebuffer(&ctx.backend, GL_FRAMEBUFFER, 0)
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

	if res.gl_id != 0 {
		ctx.backend.delete_framebuffer(&ctx.backend, res.gl_id)
	}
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
}

Framebuffer_Cube_Resource :: struct {
	radius:         i32,
	color_count:    int,
	color_textures: [MAX_COLOR_ATTACHMENTS]Texture_Handle,
	depth_rb:       Renderbuffer_Handle,
	faces:          [6]Framebuffer_Handle,
}

framebuffer_cube_create :: proc(ctx: ^Context, desc: Framebuffer_Cube_Desc) -> (Framebuffer_Cube_Handle, bool) {
	radius := desc.radius > 0 ? desc.radius : 256
	count := len(desc.color_formats) > 0 ? len(desc.color_formats) : (desc.color_count > 0 ? desc.color_count : 1)
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		count = max_color
	}

	res := Framebuffer_Cube_Resource{
		radius      = radius,
		color_count = count,
	}

	failed := false
	for i in 0 ..< count {
		cfmt := i < len(desc.color_formats) ? desc.color_formats[i] : desc.color_format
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
		})
		if !tok {
			failed = true
			break
		}
		res.color_textures[i] = tex
	}

	if !failed && (desc.depth || desc.stencil) {
		dfmt := desc.depth_format
		if desc.depth && desc.stencil {
			dfmt = .Depth24_Stencil8
		} else if desc.depth {
			if dfmt != .Depth16 && dfmt != .Depth24 && dfmt != .Depth32F && dfmt != .Depth24_Stencil8 {
				dfmt = .Depth24
			}
		} else {
			dfmt = .Stencil8
		}
		rb, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
			format = dfmt,
			width  = radius,
			height = radius,
		})
		if !rok {
			failed = true
		} else {
			res.depth_rb = rb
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
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok || radius <= 0 {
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
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
		return false
	}
	radius := desc.radius > 0 ? desc.radius : res.radius
	count := len(desc.color_formats) > 0 ? len(desc.color_formats) : (desc.color_count > 0 ? desc.color_count : 1)
	max_color := min(MAX_COLOR_ATTACHMENTS, int(ctx.limits.max_color_attachments), int(ctx.limits.max_draw_buffers))
	if count > max_color {
		count = max_color
	}

	new_textures: [MAX_COLOR_ATTACHMENTS]Texture_Handle
	new_depth_rb: Renderbuffer_Handle
	failed := false

	for i in 0 ..< count {
		cfmt := i < len(desc.color_formats) ? desc.color_formats[i] : desc.color_format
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
		})
		if !tok {
			failed = true
			break
		}
		new_textures[i] = tex
	}

	if !failed && (desc.depth || desc.stencil) {
		dfmt := desc.depth_format
		if desc.depth && desc.stencil {
			dfmt = .Depth24_Stencil8
		} else if desc.depth {
			if dfmt != .Depth16 && dfmt != .Depth24 && dfmt != .Depth32F && dfmt != .Depth24_Stencil8 {
				dfmt = .Depth24
			}
		} else {
			dfmt = .Stencil8
		}
		rb, rok := renderbuffer_create(ctx, Renderbuffer_Desc{
			format = dfmt,
			width  = radius,
			height = radius,
		})
		if !rok {
			failed = true
		} else {
			new_depth_rb = rb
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
			}
			if new_depth_rb.id != 0 {
				fb_desc.depth_attachment = Framebuffer_Attachment{renderbuffer = new_depth_rb}
			}
			if !framebuffer_update(ctx, res.faces[face], fb_desc) {
				failed = true
				break
			}
		}
	}

	if failed {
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
	res, ok := pool_get(&ctx.framebuffer_cubes, Handle(cube))
	if !ok {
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
}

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
		}
	}
}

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
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, 0)
}
