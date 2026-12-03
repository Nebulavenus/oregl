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
	wrap_s:    Wrap_Mode,
	wrap_t:    Wrap_Mode,
	wrap_r:    Wrap_Mode,
	immutable: bool,
	ref_count: int,
	bytes:     int,
}

Texture_Desc :: struct {
	target:     Texture_Target,
	format:     Texture_Format,
	width:      i32,
	height:     i32,
	depth:      i32,
	levels:     i32,
	min_filter: Filter_Mode,
	mag_filter: Filter_Mode,
	wrap_s:     Wrap_Mode,
	wrap_t:     Wrap_Mode,
	wrap_r:     Wrap_Mode,
	mipmap:     bool,
	immutable:  bool,
	flip_y:     bool,
	alignment:  i32,
	data:       []byte,
	cube_faces: [6][]byte,
}

Sampler_Resource :: struct {
	gl_id:      u32,
	min_filter: Filter_Mode,
	mag_filter: Filter_Mode,
	wrap_s:     Wrap_Mode,
	wrap_t:     Wrap_Mode,
	wrap_r:     Wrap_Mode,
}

Sampler_Desc :: struct {
	min_filter: Filter_Mode,
	mag_filter: Filter_Mode,
	wrap_s:     Wrap_Mode,
	wrap_t:     Wrap_Mode,
	wrap_r:     Wrap_Mode,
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
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_MAG_FILTER, filter_to_gl(res.mag_filter))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_S, wrap_to_gl(res.wrap_s))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_T, wrap_to_gl(res.wrap_t))
	if target == .Tex_3D || target == .Tex_Cube {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_R, wrap_to_gl(res.wrap_r))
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
		wrap_s     = desc.wrap_s,
		wrap_t     = desc.wrap_t,
		wrap_r     = desc.wrap_r,
		immutable  = desc.immutable,
		ref_count  = 1,
		bytes      = estimate_texture_bytes(desc.target, desc.format, w, h, d, levels),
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

		if desc.immutable {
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
		b.tex_sub_image_2d(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.format, info.pixel_type, len(data), raw_data(data))
	case .Tex_Cube:
		face_target := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		b.tex_sub_image_2d(b, face_target, level, x, y, sub_w, sub_h, info.format, info.pixel_type, len(data), raw_data(data))
	case .Tex_2D_Array, .Tex_3D:
		sub_d := d > 0 ? d : res.depth - z
		b.tex_sub_image_3d(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.format, info.pixel_type, len(data), raw_data(data))
	}

	b.bind_texture(b, gl_target, 0)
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

sampler_create :: proc(ctx: ^Context, desc: Sampler_Desc) -> (Sampler_Handle, bool) {
	b := &ctx.backend
	gl_id := b.create_sampler(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create sampler")
		return {}, false
	}

	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_MIN_FILTER, filter_to_gl(desc.min_filter))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_MAG_FILTER, filter_to_gl(desc.mag_filter))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_S, wrap_to_gl(desc.wrap_s))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_T, wrap_to_gl(desc.wrap_t))
	b.sampler_parameter_i(b, gl_id, GL_TEXTURE_WRAP_R, wrap_to_gl(desc.wrap_r))

	res := Sampler_Resource{
		gl_id      = gl_id,
		min_filter = desc.min_filter,
		mag_filter = desc.mag_filter,
		wrap_s     = desc.wrap_s,
		wrap_t     = desc.wrap_t,
		wrap_r     = desc.wrap_r,
	}
	h := Sampler_Handle(pool_alloc(&ctx.samplers, res))
	ctx.stats.sampler_count += 1
	return h, true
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
