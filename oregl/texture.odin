package oregl

import "core:math"

Texture_Resource :: struct {
	gl_id:     u32,
	target:    Texture_Target,
	format:    Texture_Format,
	width:     i32,
	height:    i32,
	depth:     i32,
	levels:    i32,
	min_filter: Filter_Mode,
	mag_filter: Filter_Mode,
	wrap_s:       Wrap_Mode,
	wrap_t:       Wrap_Mode,
	wrap_r:       Wrap_Mode,
	anisotropy:   f32,
	compare_mode: bool,
	compare_func: Compare_Func,
	immutable:    bool,
	ref_count:    int,
	bytes:        int,
}

Texture_Desc :: struct {
	target:       Texture_Target,
	format:       Texture_Format,
	width:        i32,
	height:       i32,
	depth:        i32,
	levels:       i32,
	min_filter:   Filter_Mode,
	mag_filter:   Filter_Mode,
	wrap_s:       Wrap_Mode,
	wrap_t:       Wrap_Mode,
	wrap_r:       Wrap_Mode,
	anisotropy:   f32,
	compare_mode: bool,
	compare_func: Compare_Func,
	mipmap:       bool,
	immutable:    bool,
	flip_y:       bool,
	alignment:    i32,
	data:         []byte,
	cube_faces:   [6][]byte,
}

Sampler_Resource :: struct {
	gl_id:        u32,
	min_filter:   Filter_Mode,
	mag_filter:   Filter_Mode,
	wrap_s:       Wrap_Mode,
	wrap_t:       Wrap_Mode,
	wrap_r:       Wrap_Mode,
	anisotropy:   f32,
	compare_mode: bool,
	compare_func: Compare_Func,
	min_lod:      Maybe(f32),
	max_lod:      Maybe(f32),
}

Sampler_Desc :: struct {
	min_filter:   Filter_Mode,
	mag_filter:   Filter_Mode,
	wrap_s:       Wrap_Mode,
	wrap_t:       Wrap_Mode,
	wrap_r:       Wrap_Mode,
	anisotropy:   f32,
	compare_mode: bool,
	compare_func: Compare_Func,
	min_lod:      Maybe(f32),
	max_lod:      Maybe(f32),
}

calc_mip_levels :: proc(w, h, d: i32) -> i32 {
	m := max(w, max(h, d))
	if m <= 1 {
		return 1
	}
	return i32(math.floor(math.log2(f64(m)))) + 1
}

estimate_texture_bytes :: proc(target: Texture_Target, fmt: Texture_Format, w, h, d, levels: i32) -> int {
	info := texture_format_info(fmt)
	layers := d > 0 ? d : 1
	if target == .Tex_Cube {
		layers = 6
	}
	base := int(w) * int(h) * int(layers) * int(info.bytes_per_pixel)
	if levels > 1 {
		return base + base / 3
	}
	return base
}

flip_rows_copy :: proc(ctx: ^Context, src: []byte, row_bytes, rows: int) -> []byte {
	dst := make([]byte, len(src), ctx.allocator)
	for y in 0 ..< rows {
		src_off := y * row_bytes
		dst_off := (rows - 1 - y) * row_bytes
		copy(dst[dst_off:dst_off + row_bytes], src[src_off:src_off + row_bytes])
	}
	return dst
}

unbind_texture_from_units :: proc(ctx: ^Context, gl_id: u32) {
	if gl_id == 0 {
		return
	}
	b := &ctx.backend
	max_units := int(ctx.limits.max_texture_units)
	for i in 0 ..< max_units {
		slot := &ctx.texture_units[i]
		if slot.tex_gl_id == gl_id {
			b.active_texture(b, i32(i))
			ctx.active_tex_unit = i32(i)
			b.bind_texture(b, slot.target, 0)
			slot.tex_gl_id = 0
			slot.bind_count = 0
		}
	}
}

bind_texture_unit :: proc(ctx: ^Context, handle: Texture_Handle, sampler: Sampler_Handle = {}) -> (i32, bool) {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		return -1, false
	}

	sampler_gl: u32 = 0
	if sampler.id != 0 {
		if sres, sok := pool_get(&ctx.samplers, Handle(sampler)); sok {
			sampler_gl = sres.gl_id
		}
	}

	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	max_units := int(ctx.limits.max_texture_units)
	ctx.tex_use_clock += 1

	for i in 0 ..< max_units {
		slot := &ctx.texture_units[i]
		if slot.tex_gl_id == res.gl_id && slot.target == gl_target && slot.sampler_id == sampler_gl {
			slot.bind_count += 1
			slot.last_used = ctx.tex_use_clock
			return i32(i), true
		}
	}

	chosen := -1
	oldest := max(u64)
	for i in 0 ..< max_units {
		slot := &ctx.texture_units[i]
		if slot.bind_count == 0 {
			if slot.tex_gl_id == 0 {
				chosen = i
				break
			}
			if slot.last_used < oldest {
				oldest = slot.last_used
				chosen = i
			}
		}
	}

	if chosen < 0 {
		chosen = 0
	}

	slot := &ctx.texture_units[chosen]
	if ctx.active_tex_unit != i32(chosen) {
		b.active_texture(b, i32(chosen))
		ctx.active_tex_unit = i32(chosen)
	}
	b.bind_texture(b, gl_target, res.gl_id)
	if slot.sampler_id != sampler_gl {
		b.bind_sampler(b, i32(chosen), sampler_gl)
		slot.sampler_id = sampler_gl
	}
	slot.tex_gl_id = res.gl_id
	slot.target = gl_target
	slot.bind_count += 1
	slot.last_used = ctx.tex_use_clock
	ctx.stats.state_changes += 1
	return i32(chosen), true
}

release_texture_units :: proc(ctx: ^Context, units: []i32) {
	for u in units {
		if u >= 0 && int(u) < len(ctx.texture_units) {
			if ctx.texture_units[u].bind_count > 0 {
				ctx.texture_units[u].bind_count -= 1
			}
		}
	}
}

apply_texture_params :: proc(ctx: ^Context, gl_target: GL_Enum, target: Texture_Target, res: ^Texture_Resource) {
	b := &ctx.backend
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_MIN_FILTER, filter_to_gl(res.min_filter))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_MAG_FILTER, mag_filter_to_gl(res.mag_filter))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_S, wrap_to_gl(res.wrap_s))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_T, wrap_to_gl(res.wrap_t))
	if target == .Tex_3D || target == .Tex_Cube {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_R, wrap_to_gl(res.wrap_r))
	}
	if res.anisotropy > 1.0 && ctx.limits.max_anisotropy > 1.0 {
		aniso := min(res.anisotropy, ctx.limits.max_anisotropy)
		b.tex_parameter_f(b, gl_target, GL_TEXTURE_MAX_ANISOTROPY_EXT, aniso)
	}
	if res.compare_mode {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_COMPARE_MODE, i32(GL_COMPARE_REF_TO_TEXTURE))
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_COMPARE_FUNC, i32(compare_to_gl(res.compare_func)))
	}
}

texture_create :: proc(ctx: ^Context, desc: Texture_Desc) -> (Texture_Handle, bool) {
	w := desc.width > 0 ? desc.width : 1
	h := desc.height > 0 ? desc.height : 1
	d := desc.depth > 0 ? desc.depth : 1

	b := &ctx.backend
	gl_id := b.create_texture(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create GL texture")
		return {}, false
	}

	info := texture_format_info(desc.format)
	gl_target := texture_target_to_gl(desc.target)

	levels := desc.levels
	if levels <= 0 {
		if desc.mipmap {
			d_for_mip := desc.target == .Tex_3D ? d : 1
			levels = calc_mip_levels(w, h, d_for_mip)
		} else {
			levels = 1
		}
	}

	min_flt := desc.min_filter
	mag_flt := desc.mag_filter
	if info.is_integer {
		min_flt = .Nearest
		mag_flt = .Nearest
	}

	res := Texture_Resource{
		gl_id      = gl_id,
		target     = desc.target,
		format     = desc.format,
		width      = w,
		height     = h,
		depth      = d,
		levels     = levels,
		min_filter = min_flt,
		mag_filter = mag_flt,
		wrap_s       = desc.wrap_s,
		wrap_t       = desc.wrap_t,
		wrap_r       = desc.wrap_r,
		anisotropy   = desc.anisotropy,
		compare_mode = desc.compare_mode,
		compare_func = desc.compare_func,
		immutable    = desc.immutable,
		ref_count    = 1,
		bytes        = info.is_compressed ? max(len(desc.data), 1) : estimate_texture_bytes(desc.target, desc.format, w, h, d, levels),
	}

	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, gl_id)

	align := desc.alignment > 0 ? desc.alignment : 1
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, align)
	if desc.flip_y && b.kind == .WebGL2 {
		b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 1)
	}

	if desc.immutable {
		switch desc.target {
		case .Tex_2D, .Tex_Cube:
			b.tex_storage_2d(b, gl_target, levels, info.internal_format, info.format, info.pixel_type, w, h)
		case .Tex_2D_Array, .Tex_3D:
			b.tex_storage_3d(b, gl_target, levels, info.internal_format, info.format, info.pixel_type, w, h, d)
		}
	}

	switch desc.target {
	case .Tex_2D:
		upload := desc.data
		flipped: []byte
		if desc.flip_y && b.kind != .WebGL2 && len(upload) > 0 {
			flipped = flip_rows_copy(ctx, upload, int(w) * int(info.bytes_per_pixel), int(h))
			upload = flipped
		}
		defer if len(flipped) > 0 { delete(flipped, ctx.allocator) }

		if info.is_compressed {
			ptr := len(upload) > 0 ? raw_data(upload) : nil
			b.compressed_tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, len(upload), ptr)
		} else if desc.immutable {
			if len(upload) > 0 {
				b.tex_sub_image_2d(b, GL_TEXTURE_2D, 0, 0, 0, w, h, info.format, info.pixel_type, len(upload), raw_data(upload))
			}
		} else {
			ptr := len(upload) > 0 ? raw_data(upload) : nil
			b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, info.format, info.pixel_type, len(upload), ptr)
		}

	case .Tex_Cube:
		for face in 0 ..< 6 {
			face_target := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
			upload := desc.cube_faces[face]
			flipped: []byte
			if desc.flip_y && b.kind != .WebGL2 && len(upload) > 0 {
				flipped = flip_rows_copy(ctx, upload, int(w) * int(info.bytes_per_pixel), int(h))
				upload = flipped
			}
			if desc.immutable {
				if len(upload) > 0 {
					b.tex_sub_image_2d(b, face_target, 0, 0, 0, w, h, info.format, info.pixel_type, len(upload), raw_data(upload))
				}
			} else {
				ptr := len(upload) > 0 ? raw_data(upload) : nil
				b.tex_image_2d(b, face_target, 0, info.internal_format, w, h, info.format, info.pixel_type, len(upload), ptr)
			}
			if len(flipped) > 0 {
				delete(flipped, ctx.allocator)
			}
		}

	case .Tex_2D_Array, .Tex_3D:
		if desc.immutable {
			if len(desc.data) > 0 {
				b.tex_sub_image_3d(b, gl_target, 0, 0, 0, 0, w, h, d, info.format, info.pixel_type, len(desc.data), raw_data(desc.data))
			}
		} else {
			ptr := len(desc.data) > 0 ? raw_data(desc.data) : nil
			b.tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, info.format, info.pixel_type, len(desc.data), ptr)
		}
	}

	if desc.flip_y && b.kind == .WebGL2 {
		b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 0)
	}

	apply_texture_params(ctx, gl_target, desc.target, &res)

	if desc.mipmap && !info.is_integer {
		b.generate_mipmap(b, gl_target)
	}

	b.bind_texture(b, gl_target, 0)

	h_tex := Texture_Handle(pool_alloc(&ctx.textures, res))
	ctx.stats.texture_count += 1
	ctx.stats.texture_bytes += res.bytes
	return h_tex, true
}

texture_subimage :: proc(
	ctx: ^Context,
	handle: Texture_Handle,
	data: []byte,
	x: i32 = 0,
	y: i32 = 0,
	w: i32 = 0,
	h: i32 = 0,
	z: i32 = 0,
	d: i32 = 1,
	level: i32 = 0,
	face: i32 = 0,
) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok || len(data) == 0 {
		return false
	}

	sub_w := w > 0 ? w : res.width - x
	sub_h := h > 0 ? h : res.height - y
	if sub_w <= 0 || sub_h <= 0 {
		return false
	}

	info := texture_format_info(res.format)
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)

	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, 1)

	switch res.target {
	case .Tex_2D:
		if info.is_compressed {
			b.compressed_tex_sub_image_2d(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.internal_format, len(data), raw_data(data))
		} else {
			b.tex_sub_image_2d(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.format, info.pixel_type, len(data), raw_data(data))
		}
	case .Tex_Cube:
		face_target := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		if info.is_compressed {
			b.compressed_tex_sub_image_2d(b, face_target, level, x, y, sub_w, sub_h, info.internal_format, len(data), raw_data(data))
		} else {
			b.tex_sub_image_2d(b, face_target, level, x, y, sub_w, sub_h, info.format, info.pixel_type, len(data), raw_data(data))
		}
	case .Tex_2D_Array, .Tex_3D:
		sub_d := d > 0 ? d : res.depth - z
		b.tex_sub_image_3d(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.format, info.pixel_type, len(data), raw_data(data))
	}

	b.bind_texture(b, gl_target, 0)
	return true
}

texture_subimage_from_buffer :: proc(
	ctx: ^Context,
	handle: Texture_Handle,
	buf: Buffer_Handle,
	byte_offset: uintptr = 0,
	x: i32 = 0,
	y: i32 = 0,
	w: i32 = 0,
	h: i32 = 0,
	z: i32 = 0,
	d: i32 = 1,
	level: i32 = 0,
	face: i32 = 0,
) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		return false
	}
	buf_res, bok := pool_get(&ctx.buffers, Handle(buf))
	if !bok {
		return false
	}

	sub_w := w > 0 ? w : res.width - x
	sub_h := h > 0 ? h : res.height - y
	if sub_w <= 0 || sub_h <= 0 {
		return false
	}

	info := texture_format_info(res.format)
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)

	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, 1)

	switch res.target {
	case .Tex_2D:
		b.tex_sub_image_2d_pbo(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
	case .Tex_Cube:
		face_target := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		b.tex_sub_image_2d_pbo(b, face_target, level, x, y, sub_w, sub_h, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
	case .Tex_2D_Array, .Tex_3D:
		sub_d := d > 0 ? d : res.depth - z
		b.tex_sub_image_3d_pbo(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
	}

	b.bind_texture(b, gl_target, 0)
	return true
}

texture_copy_from_framebuffer :: proc(
	ctx: ^Context,
	handle: Texture_Handle,
	src_fbo: Framebuffer_Handle = {},
	src_x: i32 = 0,
	src_y: i32 = 0,
	w: i32 = 0,
	h: i32 = 0,
	dst_x: i32 = 0,
	dst_y: i32 = 0,
	level: i32 = 0,
	face: i32 = 0,
) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		return false
	}
	copy_w := w > 0 ? w : res.width - dst_x
	copy_h := h > 0 ? h : res.height - dst_y
	if copy_w <= 0 || copy_h <= 0 {
		return false
	}

	b := &ctx.backend
	src_gl: u32 = 0
	if src_fbo.id != 0 {
		fb_res, fok := pool_get(&ctx.framebuffers, Handle(src_fbo))
		if !fok {
			return false
		}
		src_gl = fb_res.gl_id
	}

	b.bind_framebuffer(b, GL_READ_FRAMEBUFFER, src_gl)
	if src_gl != 0 {
		b.read_buffer(b, GL_COLOR_ATTACHMENT0)
	} else {
		b.read_buffer(b, GL_BACK)
	}

	gl_target := texture_target_to_gl(res.target)
	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)

	copy_target := gl_target
	if res.target == .Tex_Cube {
		copy_target = GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
	}
	b.copy_tex_sub_image_2d(b, copy_target, level, dst_x, dst_y, src_x, src_y, copy_w, copy_h)
	b.bind_texture(b, gl_target, 0)

	cur_fb_gl: u32 = 0
	if ctx.current_state.framebuffer.id != 0 {
		if cfb, cok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); cok {
			cur_fb_gl = cfb.gl_id
		}
	}
	b.bind_framebuffer(b, GL_FRAMEBUFFER, cur_fb_gl)
	return true
}

texture_update :: proc(ctx: ^Context, handle: Texture_Handle, desc: Texture_Desc) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		return false
	}
	if res.immutable {
		set_error(ctx, "cannot re-initialize immutable texture")
		return false
	}

	w := desc.width > 0 ? desc.width : res.width
	h := desc.height > 0 ? desc.height : res.height
	d := desc.depth > 0 ? desc.depth : res.depth
	info := texture_format_info(desc.format)

	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, desc.alignment > 0 ? desc.alignment : 1)

	switch res.target {
	case .Tex_2D:
		if info.is_compressed {
			b.compressed_tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, len(desc.data), len(desc.data) > 0 ? raw_data(desc.data) : nil)
		} else {
			b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, info.format, info.pixel_type, len(desc.data), len(desc.data) > 0 ? raw_data(desc.data) : nil)
		}
	case .Tex_Cube:
		for face in 0 ..< 6 {
			ft := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
			fd := desc.cube_faces[face]
			b.tex_image_2d(b, ft, 0, info.internal_format, w, h, info.format, info.pixel_type, len(fd), len(fd) > 0 ? raw_data(fd) : nil)
		}
	case .Tex_2D_Array, .Tex_3D:
		b.tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, info.format, info.pixel_type, len(desc.data), len(desc.data) > 0 ? raw_data(desc.data) : nil)
	}

	res.format = desc.format
	res.width = w
	res.height = h
	res.depth = d
	res.min_filter = info.is_integer ? .Nearest : desc.min_filter
	res.mag_filter = info.is_integer ? .Nearest : desc.mag_filter
	res.wrap_s = desc.wrap_s
	res.wrap_t = desc.wrap_t
	res.wrap_r = desc.wrap_r
	res.anisotropy = desc.anisotropy
	res.compare_mode = desc.compare_mode
	res.compare_func = desc.compare_func
	apply_texture_params(ctx, gl_target, res.target, res)

	if desc.mipmap && !info.is_integer && !info.is_compressed {
		b.generate_mipmap(b, gl_target)
	}

	b.bind_texture(b, gl_target, 0)
	new_bytes := info.is_compressed ? max(len(desc.data), 1) : estimate_texture_bytes(res.target, res.format, w, h, d, res.levels)
	ctx.stats.texture_bytes += new_bytes - res.bytes
	res.bytes = new_bytes
	return true
}

texture_resize :: proc(ctx: ^Context, handle: Texture_Handle, width, height: i32, depth: i32 = 1) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok || width <= 0 || height <= 0 {
		return false
	}
	if res.immutable {
		set_error(ctx, "cannot resize immutable texture")
		return false
	}
	if res.width == width && res.height == height && (res.target != .Tex_3D && res.target != .Tex_2D_Array || res.depth == depth) {
		return true
	}

	info := texture_format_info(res.format)
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)

	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)

	switch res.target {
	case .Tex_2D:
		b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, width, height, info.format, info.pixel_type, 0, nil)
	case .Tex_Cube:
		for face in u32(0) ..< 6 {
			b.tex_image_2d(b, GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + face), 0, info.internal_format, width, height, info.format, info.pixel_type, 0, nil)
		}
	case .Tex_2D_Array, .Tex_3D:
		b.tex_image_3d(b, gl_target, 0, info.internal_format, width, height, depth, info.format, info.pixel_type, 0, nil)
		res.depth = depth
	}

	b.bind_texture(b, gl_target, 0)

	new_bytes := estimate_texture_bytes(res.target, res.format, width, height, res.depth, res.levels)
	ctx.stats.texture_bytes += new_bytes - res.bytes
	res.width = width
	res.height = height
	res.bytes = new_bytes
	return true
}

texture_generate_mipmaps :: proc(ctx: ^Context, handle: Texture_Handle) -> bool {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		return false
	}
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	ctx.texture_units[0].tex_gl_id = 0
	b.bind_texture(b, gl_target, res.gl_id)
	b.generate_mipmap(b, gl_target)
	b.bind_texture(b, gl_target, 0)
	return true
}

texture_size :: proc(ctx: ^Context, handle: Texture_Handle) -> (i32, i32) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		return res.width, res.height
	}
	return 0, 0
}

texture_inc_ref :: proc(ctx: ^Context, handle: Texture_Handle) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		res.ref_count += 1
	}
}

texture_dec_ref :: proc(ctx: ^Context, handle: Texture_Handle) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		res.ref_count -= 1
		if res.ref_count <= 0 {
			texture_destroy_immediate(ctx, handle)
		}
	}
}

texture_destroy_immediate :: proc(ctx: ^Context, handle: Texture_Handle) {
	res, ok := pool_free(&ctx.textures, Handle(handle))
	if !ok {
		return
	}
	unbind_texture_from_units(ctx, res.gl_id)
	if res.gl_id != 0 {
		ctx.backend.delete_texture(&ctx.backend, res.gl_id)
	}
	ctx.stats.texture_count -= 1
	ctx.stats.texture_bytes -= res.bytes
}

texture_destroy :: proc(ctx: ^Context, handle: Texture_Handle) {
	texture_dec_ref(ctx, handle)
}

apply_sampler_params :: proc(ctx: ^Context, gl_id: u32, s: ^Sampler_Resource) {
	b := &ctx.backend
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_MIN_FILTER, filter_to_gl(s.min_filter))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_MAG_FILTER, mag_filter_to_gl(s.mag_filter))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_S, wrap_to_gl(s.wrap_s))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_T, wrap_to_gl(s.wrap_t))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_R, wrap_to_gl(s.wrap_r))
	min_lod := f32(-1000.0)
	if v, ok := s.min_lod.?; ok {
		min_lod = v
	}
	max_lod := f32(1000.0)
	if v, ok := s.max_lod.?; ok {
		max_lod = v
	}
	b.sampler_parameter_f(b, gl_id, GL_TEXTURE_MIN_LOD, min_lod)
	b.sampler_parameter_f(b, gl_id, GL_TEXTURE_MAX_LOD, max_lod)
	if ctx.limits.max_anisotropy > 1.0 {
		aniso := clamp(max(s.anisotropy, f32(1.0)), f32(1.0), ctx.limits.max_anisotropy)
		b.sampler_parameter_f(b, gl_id, GL_TEXTURE_MAX_ANISOTROPY_EXT, aniso)
	}
	if s.compare_mode {
		b.sampler_parameter_i(b, gl_id, GL_TEXTURE_COMPARE_MODE, i32(GL_COMPARE_REF_TO_TEXTURE))
		b.sampler_parameter_i(b, gl_id, GL_TEXTURE_COMPARE_FUNC, i32(compare_to_gl(s.compare_func)))
	} else {
		b.sampler_parameter_i(b, gl_id, GL_TEXTURE_COMPARE_MODE, i32(GL_NONE))
	}
}

sampler_create :: proc(ctx: ^Context, desc: Sampler_Desc) -> (Sampler_Handle, bool) {
	b := &ctx.backend
	gl_id := b.create_sampler(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create sampler")
		return {}, false
	}

	res := Sampler_Resource{
		gl_id        = gl_id,
		min_filter   = desc.min_filter,
		mag_filter   = desc.mag_filter,
		wrap_s       = desc.wrap_s,
		wrap_t       = desc.wrap_t,
		wrap_r       = desc.wrap_r,
		anisotropy   = desc.anisotropy,
		compare_mode = desc.compare_mode,
		compare_func = desc.compare_func,
		min_lod      = desc.min_lod,
		max_lod      = desc.max_lod,
	}
	apply_sampler_params(ctx, gl_id, &res)
	h := Sampler_Handle(pool_alloc(&ctx.samplers, res))
	ctx.stats.sampler_count += 1
	return h, true
}

sampler_update :: proc(ctx: ^Context, handle: Sampler_Handle, desc: Sampler_Desc) -> bool {
	res, ok := pool_get(&ctx.samplers, Handle(handle))
	if !ok {
		return false
	}
	res.min_filter = desc.min_filter
	res.mag_filter = desc.mag_filter
	res.wrap_s = desc.wrap_s
	res.wrap_t = desc.wrap_t
	res.wrap_r = desc.wrap_r
	res.anisotropy = desc.anisotropy
	res.compare_mode = desc.compare_mode
	res.compare_func = desc.compare_func
	res.min_lod = desc.min_lod
	res.max_lod = desc.max_lod
	if !ctx.context_lost && res.gl_id != 0 {
		apply_sampler_params(ctx, res.gl_id, res)
	}
	return true
}

sampler_destroy :: proc(ctx: ^Context, handle: Sampler_Handle) {
	res, ok := pool_free(&ctx.samplers, Handle(handle))
	if !ok {
		return
	}
	max_units := int(ctx.limits.max_texture_units)
	for i in 0 ..< max_units {
		if ctx.texture_units[i].sampler_id == res.gl_id {
			ctx.backend.bind_sampler(&ctx.backend, i32(i), 0)
			ctx.texture_units[i].sampler_id = 0
		}
	}
	if res.gl_id != 0 {
		ctx.backend.delete_sampler(&ctx.backend, res.gl_id)
	}
	ctx.stats.sampler_count -= 1
}

restore_textures_and_samplers :: proc(ctx: ^Context) {
	b := &ctx.backend
	b.active_texture(b, 0)
	ctx.active_tex_unit = 0
	for i in 0 ..< len(ctx.texture_units) {
		ctx.texture_units[i] = {}
	}

	for &slot in ctx.textures.slots {
		if !slot.alive {
			continue
		}
		t := &slot.item
		gl_id := b.create_texture(b)
		t.gl_id = gl_id
		if gl_id == 0 {
			continue
		}
		info := texture_format_info(t.format)
		gl_target := texture_target_to_gl(t.target)
		b.bind_texture(b, gl_target, gl_id)
		if t.immutable {
			switch t.target {
			case .Tex_2D, .Tex_Cube:
				b.tex_storage_2d(b, gl_target, t.levels, info.internal_format, info.format, info.pixel_type, t.width, t.height)
			case .Tex_2D_Array, .Tex_3D:
				b.tex_storage_3d(b, gl_target, t.levels, info.internal_format, info.format, info.pixel_type, t.width, t.height, t.depth)
			}
		} else {
			switch t.target {
			case .Tex_2D:
				if !info.is_compressed {
					b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, t.width, t.height, info.format, info.pixel_type, 0, nil)
				}
			case .Tex_Cube:
				for face in u32(0) ..< 6 {
					b.tex_image_2d(b, GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + face), 0, info.internal_format, t.width, t.height, info.format, info.pixel_type, 0, nil)
				}
			case .Tex_2D_Array, .Tex_3D:
				b.tex_image_3d(b, gl_target, 0, info.internal_format, t.width, t.height, t.depth, info.format, info.pixel_type, 0, nil)
			}
		}
		apply_texture_params(ctx, gl_target, t.target, t)
		b.bind_texture(b, gl_target, 0)
	}

	for &slot in ctx.samplers.slots {
		if !slot.alive {
			continue
		}
		s := &slot.item
		gl_id := b.create_sampler(b)
		s.gl_id = gl_id
		if gl_id == 0 {
			continue
		}
		apply_sampler_params(ctx, gl_id, s)
	}
}
