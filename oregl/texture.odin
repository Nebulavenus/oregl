package oregl

import "core:math"
import "core:slice"

Texture_Resource :: struct {
	gl_id:          u32,
	target:         Texture_Target,
	format:         Texture_Format,
	width:          i32,
	height:         i32,
	depth:          i32,
	levels:         i32,
	min_filter:     Filter_Mode,
	mag_filter:     Filter_Mode,
	wrap_s:         Wrap_Mode,
	wrap_t:         Wrap_Mode,
	wrap_r:         Wrap_Mode,
	anisotropy:     f32,
	compare_mode:   bool,
	compare_func:   Compare_Func,
	immutable:      bool,
	persistent:     bool,
	flip_y:         bool,
	alignment:      i32,
	cpu_data:       []byte,
	cpu_cube_faces: [6][]byte,
	ref_count:      int,
	user_destroyed: bool,
	bytes:          int,
	label:          string,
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
	persistent:   bool,
	flip_y:       bool,
	alignment:    i32,
	data:         []byte,
	cube_faces:   [6][]byte,
	label:        string,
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
	label:        string,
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
	label:        string,
}

@(private="package")
is_mipmap_filter :: proc(f: Filter_Mode) -> bool {
	return f == .Nearest_Mipmap_Nearest || f == .Linear_Mipmap_Nearest || f == .Nearest_Mipmap_Linear || f == .Linear_Mipmap_Linear
}

@(private="package")
is_linear_filter :: proc(f: Filter_Mode) -> bool {
	return f == .Linear || f == .Linear_Mipmap_Nearest || f == .Nearest_Mipmap_Linear || f == .Linear_Mipmap_Linear
}

@(private="package")
is_float32_color_format :: proc(fmt: Texture_Format) -> bool {
	return fmt == .R32F || fmt == .RG32F || fmt == .RGBA32F
}

@(private="package")
validate_compressed_format_supported :: proc(ctx: ^Context, fmt: Texture_Format) -> bool {
	#partial switch fmt {
	case .BC1_RGB, .BC1_RGBA, .BC3_RGBA:
		if !ctx.limits.compressed_texture_s3tc {
			report_misuse(ctx, .Resource, "S3TC/BC1/BC3 compressed texture format is not supported on this context")
			return false
		}
	case .ETC2_RGB8, .ETC2_RGBA8:
		if !ctx.limits.compressed_texture_etc {
			report_misuse(ctx, .Resource, "ETC2 compressed texture format is not supported on this context")
			return false
		}
	case .ASTC_4x4:
		if !ctx.limits.compressed_texture_astc {
			report_misuse(ctx, .Resource, "ASTC compressed texture format is not supported on this context")
			return false
		}
	}
	return true
}

@(private="package")
calc_mip_levels :: proc(w, h, d: i32) -> i32 {
	m := max(w, max(h, d))
	if m <= 1 {
		return 1
	}
	return i32(math.floor(math.log2(f64(m)))) + 1
}

@(private="package")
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

@(private="package")
aligned_row_stride :: proc(w, bpp, align: i32) -> int {
	a := align > 1 ? int(align) : 1
	raw := int(w) * int(bpp)
	return ((raw + a - 1) / a) * a
}

@(private="package")
expected_uncompressed_bytes :: proc(w, h, slices, bpp, align: i32, full_rows: bool) -> i64 {
	if w <= 0 || h <= 0 || slices <= 0 || bpp <= 0 {
		return 0
	}
	a := align > 1 ? i64(align) : 1
	raw_row := i64(w) * i64(bpp)
	row_stride := ((raw_row + a - 1) / a) * a
	if full_rows {
		return row_stride * i64(h) * i64(slices)
	}
	return i64(slices - 1) * row_stride * i64(h) + i64(h - 1) * row_stride + raw_row
}

@(private="package")
validate_texture_dims :: proc(ctx: ^Context, target: Texture_Target, w, h, d: i32) -> bool {
	if w <= 0 || h <= 0 {
		report_misuse(ctx, .Resource, "texture width and height must be positive")
		return false
	}
	switch target {
	case .Tex_2D:
		if d < 0 {
			report_misuse(ctx, .Resource, "2D texture depth cannot be negative")
			return false
		}
		if w > ctx.limits.max_texture_size || h > ctx.limits.max_texture_size {
			report_misuse(ctx, .Resource, "2D texture dimensions exceed max_texture_size")
			return false
		}
	case .Tex_Cube:
		if d < 0 {
			report_misuse(ctx, .Resource, "cube texture depth cannot be negative")
			return false
		}
		if w != h {
			report_misuse(ctx, .Resource, "cube texture width and height must be equal")
			return false
		}
		if w > ctx.limits.max_cube_map_size {
			report_misuse(ctx, .Resource, "cube texture dimensions exceed max_cube_map_size")
			return false
		}
	case .Tex_2D_Array:
		if d <= 0 {
			report_misuse(ctx, .Resource, "2D array texture depth must be positive")
			return false
		}
		if w > ctx.limits.max_texture_size || h > ctx.limits.max_texture_size {
			report_misuse(ctx, .Resource, "2D array texture dimensions exceed max_texture_size")
			return false
		}
		if d > ctx.limits.max_array_texture_layers {
			report_misuse(ctx, .Resource, "2D array texture depth exceeds max_array_texture_layers")
			return false
		}
	case .Tex_3D:
		if d <= 0 {
			report_misuse(ctx, .Resource, "3D texture depth must be positive")
			return false
		}
		if w > ctx.limits.max_3d_texture_size || h > ctx.limits.max_3d_texture_size || d > ctx.limits.max_3d_texture_size {
			report_misuse(ctx, .Resource, "3D texture dimensions exceed max_3d_texture_size")
			return false
		}
	}
	return true
}

@(private="package")
validate_texture_desc_params :: proc(
	ctx: ^Context,
	target: Texture_Target,
	desc: Texture_Desc,
	w, h, d, levels: i32,
) -> bool {
	if desc.format == .Stencil8 {
		report_misuse(ctx, .Resource, "Stencil8 is renderbuffer-only and cannot be used for textures")
		return false
	}
	if !validate_texture_dims(ctx, target, w, h, d) {
		return false
	}
	if desc.alignment != 0 && desc.alignment != 1 && desc.alignment != 2 && desc.alignment != 4 && desc.alignment != 8 {
		report_misuse(ctx, .Resource, "texture alignment must be 0, 1, 2, 4, or 8")
		return false
	}
	if desc.levels < 0 {
		report_misuse(ctx, .Resource, "texture levels cannot be negative")
		return false
	}
	d_for_mip := target == .Tex_3D ? d : 1
	max_levels := calc_mip_levels(w, h, d_for_mip)
	if desc.levels > max_levels {
		report_misuse(ctx, .Resource, "texture levels exceed maximum mipmap chain for dimensions")
		return false
	}

	info := texture_format_info(desc.format)
	if info.is_compressed && !validate_compressed_format_supported(ctx, desc.format) {
		return false
	}
	if desc.mipmap && (info.is_integer || info.is_depth || info.is_stencil || info.is_compressed) {
		report_misuse(ctx, .Resource, "cannot generate mipmaps for integer, depth, stencil, or compressed texture")
		return false
	}
	if desc.flip_y && info.is_compressed {
		report_misuse(ctx, .Resource, "flip_y is not supported for compressed textures")
		return false
	}
	if desc.compare_mode && !info.is_depth {
		report_misuse(ctx, .Resource, "texture compare_mode is only valid on depth formats")
		return false
	}
	if math.is_nan(desc.anisotropy) || math.is_inf(desc.anisotropy, 0) || desc.anisotropy < 0 {
		report_misuse(ctx, .Resource, "texture anisotropy must be finite and non-negative")
		return false
	}
	if is_mipmap_filter(desc.mag_filter) {
		report_misuse(ctx, .Resource, "texture mag_filter cannot be a mipmap filter")
		return false
	}
	if info.is_integer && (desc.min_filter != .Nearest || desc.mag_filter != .Nearest) {
		report_misuse(ctx, .Resource, "integer textures require Nearest min_filter and mag_filter")
		return false
	}
	if is_mipmap_filter(desc.min_filter) && !desc.mipmap && levels <= 1 {
		report_misuse(ctx, .Resource, "mipmap min_filter requires mipmap = true or levels > 1")
		return false
	}
	if is_float32_color_format(desc.format) && !ctx.limits.texture_float_linear &&
	   (is_linear_filter(desc.min_filter) || is_linear_filter(desc.mag_filter)) {
		report_misuse(ctx, .Resource, "32-bit float texture linear filtering is not supported on this context")
		return false
	}

	align := desc.alignment > 0 ? desc.alignment : 1
	need_full_rows := desc.flip_y && !info.is_compressed && ctx.backend.kind != .WebGL2
	if !info.is_compressed {
		switch target {
		case .Tex_2D:
			if len(desc.data) > 0 {
				min_bytes := expected_uncompressed_bytes(w, h, 1, info.bytes_per_pixel, align, need_full_rows)
				if i64(len(desc.data)) < min_bytes {
					report_misuse(ctx, .Resource, "2D texture data slice is smaller than required image size")
					return false
				}
			}
		case .Tex_Cube:
			min_bytes := expected_uncompressed_bytes(w, h, 1, info.bytes_per_pixel, align, need_full_rows)
			for face in 0 ..< 6 {
				if len(desc.cube_faces[face]) > 0 && i64(len(desc.cube_faces[face])) < min_bytes {
					report_misuse(ctx, .Resource, "cube texture face data slice is smaller than required image size")
					return false
				}
			}
		case .Tex_2D_Array, .Tex_3D:
			if len(desc.data) > 0 {
				min_bytes := expected_uncompressed_bytes(w, h, d, info.bytes_per_pixel, align, need_full_rows)
				if i64(len(desc.data)) < min_bytes {
					report_misuse(ctx, .Resource, "3D/array texture data slice is smaller than required image size")
					return false
				}
			}
		}
	}
	return true
}

@(private="package")
validate_sampler_desc :: proc(ctx: ^Context, desc: Sampler_Desc) -> bool {
	if is_mipmap_filter(desc.mag_filter) {
		report_misuse(ctx, .Resource, "sampler mag_filter cannot be a mipmap filter")
		return false
	}
	if math.is_nan(desc.anisotropy) || math.is_inf(desc.anisotropy, 0) || desc.anisotropy < 0 {
		report_misuse(ctx, .Resource, "sampler anisotropy must be finite and non-negative")
		return false
	}
	min_lod := f32(-1000.0)
	if v, ok := desc.min_lod.?; ok {
		if math.is_nan(v) {
			report_misuse(ctx, .Resource, "sampler min_lod cannot be NaN")
			return false
		}
		min_lod = v
	}
	max_lod := f32(1000.0)
	if v, ok := desc.max_lod.?; ok {
		if math.is_nan(v) {
			report_misuse(ctx, .Resource, "sampler max_lod cannot be NaN")
			return false
		}
		max_lod = v
	}
	if min_lod > max_lod {
		report_misuse(ctx, .Resource, "sampler min_lod cannot exceed max_lod")
		return false
	}
	return true
}

@(private="package")
flip_rows_copy :: proc(ctx: ^Context, src: []byte, row_stride, rows: int) -> []byte {
	if row_stride <= 0 || rows <= 0 || len(src) < row_stride * rows {
		return nil
	}
	dst := make([]byte, len(src), ctx.allocator)
	for y in 0 ..< rows {
		src_off := y * row_stride
		dst_off := (rows - 1 - y) * row_stride
		copy(dst[dst_off:dst_off + row_stride], src[src_off:src_off + row_stride])
	}
	return dst
}

@(private="package")
flip_rows_3d_copy :: proc(ctx: ^Context, src: []byte, row_stride, rows, slices: int) -> []byte {
	slice_bytes := row_stride * rows
	if row_stride <= 0 || rows <= 0 || slices <= 0 || len(src) < slice_bytes * slices {
		return nil
	}
	dst := make([]byte, len(src), ctx.allocator)
	for s in 0 ..< slices {
		base := s * slice_bytes
		for y in 0 ..< rows {
			src_off := base + y * row_stride
			dst_off := base + (rows - 1 - y) * row_stride
			copy(dst[dst_off:dst_off + row_stride], src[src_off:src_off + row_stride])
		}
	}
	return dst
}

@(private="package")
prepare_texture_unit0_for_mutation :: proc(ctx: ^Context, gl_target: GL_Enum) {
	b := &ctx.backend
	max_units := int(ctx.limits.max_texture_units)
	chosen := 0
	if ctx.texture_units[0].bind_count != 0 {
		chosen = -1
		for i in 1 ..< max_units {
			if ctx.texture_units[i].bind_count == 0 {
				chosen = i
				break
			}
		}
		if chosen < 0 {
			report_misuse(ctx, .Resource, "cannot mutate texture while all texture units are pinned")
			chosen = 0
		}
	}
	if ctx.active_tex_unit != i32(chosen) {
		b.active_texture(b, i32(chosen))
		ctx.active_tex_unit = i32(chosen)
	}
	slot := &ctx.texture_units[chosen]
	if slot.tex_gl_id != 0 && slot.target != gl_target {
		b.bind_texture(b, slot.target, 0)
	}
	slot.tex_gl_id = 0
}

@(private="package")
free_texture_cpu_data :: proc(ctx: ^Context, res: ^Texture_Resource) {
	if len(res.cpu_data) > 0 {
		delete(res.cpu_data, ctx.allocator)
		res.cpu_data = nil
	}
	for face in 0 ..< 6 {
		if len(res.cpu_cube_faces[face]) > 0 {
			delete(res.cpu_cube_faces[face], ctx.allocator)
			res.cpu_cube_faces[face] = nil
		}
	}
}

@(private="package")
store_texture_cpu_data :: proc(ctx: ^Context, res: ^Texture_Resource, data: []byte, cube_faces: [6][]byte) {
	free_texture_cpu_data(ctx, res)
	if !res.persistent {
		return
	}
	if res.target == .Tex_Cube {
		for face in 0 ..< 6 {
			if len(cube_faces[face]) > 0 {
				res.cpu_cube_faces[face] = slice.clone(cube_faces[face], ctx.allocator)
			}
		}
	} else if len(data) > 0 {
		res.cpu_data = slice.clone(data, ctx.allocator)
	}
}

@(private="package")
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

@(private="package")
bind_texture_unit :: proc(ctx: ^Context, handle: Texture_Handle, sampler: Sampler_Handle = {}) -> (i32, bool) {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "bind_texture_unit called with invalid texture handle")
		return -1, false
	}
	if res.gl_id == 0 {
		set_error(ctx, "texture has no valid GL object")
		return -1, false
	}

	sampler_gl: u32 = 0
	if sampler.id != 0 {
		sres, sok := pool_get(&ctx.samplers, Handle(sampler))
		if !sok {
			report_misuse(ctx, .Resource, "bind_texture_unit called with invalid sampler handle")
			return -1, false
		}
		info := texture_format_info(res.format)
		if info.is_integer && (sres.min_filter != .Nearest || sres.mag_filter != .Nearest) {
			report_misuse(ctx, .Resource, "integer texture requires Nearest filter on bound sampler")
			return -1, false
		}
		if is_mipmap_filter(sres.min_filter) && res.levels <= 1 {
			report_misuse(ctx, .Resource, "sampler mipmap min_filter used with single-level texture")
			return -1, false
		}
		if sres.compare_mode && !info.is_depth {
			report_misuse(ctx, .Resource, "sampler compare_mode is only valid with depth textures")
			return -1, false
		}
		if is_float32_color_format(res.format) && !ctx.limits.texture_float_linear &&
		   (is_linear_filter(sres.min_filter) || is_linear_filter(sres.mag_filter)) {
			report_misuse(ctx, .Resource, "sampler linear filter used on 32-bit float texture without float linear support")
			return -1, false
		}
		sampler_gl = sres.gl_id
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
		report_misuse(ctx, .Resource, "all texture units are pinned")
		return -1, false
	}

	slot := &ctx.texture_units[chosen]
	if ctx.active_tex_unit != i32(chosen) {
		b.active_texture(b, i32(chosen))
		ctx.active_tex_unit = i32(chosen)
	}
	if slot.tex_gl_id != 0 && slot.target != gl_target {
		b.bind_texture(b, slot.target, 0)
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

@(private="package")
release_texture_units :: proc(ctx: ^Context, units: []i32) {
	for u in units {
		if u >= 0 && int(u) < len(ctx.texture_units) {
			if ctx.texture_units[u].bind_count > 0 {
				ctx.texture_units[u].bind_count -= 1
			}
		}
	}
}

@(private="package")
apply_texture_params :: proc(ctx: ^Context, gl_target: GL_Enum, target: Texture_Target, res: ^Texture_Resource) {
	b := &ctx.backend
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_MIN_FILTER, filter_to_gl(res.min_filter))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_MAG_FILTER, mag_filter_to_gl(res.mag_filter))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_S, wrap_to_gl(res.wrap_s))
	b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_T, wrap_to_gl(res.wrap_t))
	if target == .Tex_3D || target == .Tex_Cube {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_WRAP_R, wrap_to_gl(res.wrap_r))
	}
	if ctx.limits.max_anisotropy > 1.0 {
		aniso := clamp(max(res.anisotropy, f32(1.0)), f32(1.0), ctx.limits.max_anisotropy)
		b.tex_parameter_f(b, gl_target, GL_TEXTURE_MAX_ANISOTROPY_EXT, aniso)
	}
	if res.compare_mode {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_COMPARE_MODE, i32(GL_COMPARE_REF_TO_TEXTURE))
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_COMPARE_FUNC, i32(compare_to_gl(res.compare_func)))
	} else {
		b.tex_parameter_i(b, gl_target, GL_TEXTURE_COMPARE_MODE, i32(GL_NONE))
	}
}

texture_create :: proc(ctx: ^Context, desc: Texture_Desc) -> (Texture_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot create texture while context is lost")
		return {}, false
	}

	w := desc.width
	h := desc.height
	d := desc.depth
	if (desc.target == .Tex_2D || desc.target == .Tex_Cube) && d == 0 {
		d = 1
	}

	info := texture_format_info(desc.format)
	levels := desc.levels
	if levels == 0 {
		if desc.mipmap && !info.is_compressed && !info.is_integer && !info.is_depth && !info.is_stencil {
			d_for_mip := desc.target == .Tex_3D ? max(d, i32(1)) : 1
			levels = calc_mip_levels(max(w, i32(1)), max(h, i32(1)), d_for_mip)
		} else {
			levels = 1
		}
	}

	if !validate_texture_desc_params(ctx, desc.target, desc, w, h, d, levels) {
		return {}, false
	}

	if info.is_compressed && !desc.immutable {
		switch desc.target {
		case .Tex_2D, .Tex_2D_Array, .Tex_3D:
			if len(desc.data) == 0 {
				report_misuse(ctx, .Resource, "mutable compressed texture requires initial data")
				return {}, false
			}
		case .Tex_Cube:
			for face in 0 ..< 6 {
				if len(desc.cube_faces[face]) == 0 {
					report_misuse(ctx, .Resource, "mutable compressed cube texture requires initial data for all 6 faces")
					return {}, false
				}
			}
		}
	}

	b := &ctx.backend
	gl_id := b.create_texture(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create GL texture")
		return {}, false
	}

	gl_target := texture_target_to_gl(desc.target)
	min_flt := desc.min_filter
	mag_flt := desc.mag_filter

	comp_bytes := len(desc.data)
	if info.is_compressed && desc.target == .Tex_Cube {
		comp_bytes = 0
		for face in 0 ..< 6 {
			comp_bytes += len(desc.cube_faces[face])
		}
	}

	res := Texture_Resource{
		gl_id        = gl_id,
		target       = desc.target,
		format       = desc.format,
		width        = w,
		height       = h,
		depth        = d,
		levels       = levels,
		min_filter   = min_flt,
		mag_filter   = mag_flt,
		wrap_s       = desc.wrap_s,
		wrap_t       = desc.wrap_t,
		wrap_r       = desc.wrap_r,
		anisotropy   = desc.anisotropy,
		compare_mode = desc.compare_mode,
		compare_func = desc.compare_func,
		immutable    = desc.immutable,
		persistent   = desc.persistent,
		flip_y       = desc.flip_y,
		alignment    = desc.alignment > 0 ? desc.alignment : 1,
		ref_count    = 1,
		bytes        = info.is_compressed ? max(comp_bytes, 1) : estimate_texture_bytes(desc.target, desc.format, w, h, d, levels),
	}
	store_texture_cpu_data(ctx, &res, desc.data, desc.cube_faces)

	prepare_texture_unit0_for_mutation(ctx, gl_target)
	b.bind_texture(b, gl_target, gl_id)

	align := desc.alignment > 0 ? desc.alignment : 1
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, align)
	do_flip := desc.flip_y && !info.is_compressed
	if do_flip && b.kind == .WebGL2 {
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

	row_stride := aligned_row_stride(w, info.bytes_per_pixel, align)

	switch desc.target {
	case .Tex_2D:
		upload := desc.data
		flipped: []byte
		if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
			flipped = flip_rows_copy(ctx, upload, row_stride, int(h))
			if len(flipped) > 0 {
				upload = flipped
			}
		}
		defer if len(flipped) > 0 { delete(flipped, ctx.allocator) }

		if info.is_compressed {
			if desc.immutable {
				if len(upload) > 0 {
					b.compressed_tex_sub_image_2d(b, GL_TEXTURE_2D, 0, 0, 0, w, h, info.internal_format, len(upload), raw_data(upload))
				}
			} else {
				b.compressed_tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, len(upload), raw_data(upload))
			}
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
			if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
				flipped = flip_rows_copy(ctx, upload, row_stride, int(h))
				if len(flipped) > 0 {
					upload = flipped
				}
			}
			if info.is_compressed {
				if desc.immutable {
					if len(upload) > 0 {
						b.compressed_tex_sub_image_2d(b, face_target, 0, 0, 0, w, h, info.internal_format, len(upload), raw_data(upload))
					}
				} else {
					b.compressed_tex_image_2d(b, face_target, 0, info.internal_format, w, h, len(upload), raw_data(upload))
				}
			} else if desc.immutable {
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
		upload := desc.data
		flipped: []byte
		if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
			flipped = flip_rows_3d_copy(ctx, upload, row_stride, int(h), int(d))
			if len(flipped) > 0 {
				upload = flipped
			}
		}
		defer if len(flipped) > 0 { delete(flipped, ctx.allocator) }

		if info.is_compressed {
			if desc.immutable {
				if len(upload) > 0 {
					b.compressed_tex_sub_image_3d(b, gl_target, 0, 0, 0, 0, w, h, d, info.internal_format, len(upload), raw_data(upload))
				}
			} else {
				b.compressed_tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, len(upload), raw_data(upload))
			}
		} else if desc.immutable {
			if len(upload) > 0 {
				b.tex_sub_image_3d(b, gl_target, 0, 0, 0, 0, w, h, d, info.format, info.pixel_type, len(upload), raw_data(upload))
			}
		} else {
			ptr := len(upload) > 0 ? raw_data(upload) : nil
			b.tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, info.format, info.pixel_type, len(upload), ptr)
		}
	}

	if do_flip && b.kind == .WebGL2 {
		b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 0)
	}

	apply_texture_params(ctx, gl_target, desc.target, &res)

	if desc.mipmap {
		b.generate_mipmap(b, gl_target)
	}

	b.bind_texture(b, gl_target, 0)
	replace_label(ctx, &res.label, desc.label)
	apply_object_label(ctx, GL_TEXTURE, gl_id, res.label)

	h_tex := Texture_Handle(pool_alloc(&ctx.textures, res))
	ctx.stats.texture_count += 1
	ctx.stats.texture_bytes += res.bytes
	return h_tex, true
}

texture_create_slice :: proc(ctx: ^Context, desc: Texture_Desc, data: []$T) -> (Texture_Handle, bool) {
	d := desc
	d.data = slice.to_bytes(data)
	return texture_create(ctx, d)
}

texture_subimage_slice :: proc(
	ctx: ^Context,
	handle: Texture_Handle,
	data: []$T,
	x: i32 = 0,
	y: i32 = 0,
	w: i32 = 0,
	h: i32 = 0,
	z: i32 = 0,
	d: i32 = 1,
	level: i32 = 0,
	face: i32 = 0,
) -> bool {
	return texture_subimage(ctx, handle, slice.to_bytes(data), x, y, w, h, z, d, level, face)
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
	if ctx.context_lost {
		set_error(ctx, "cannot update texture while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_subimage called with invalid texture handle")
		return false
	}
	if len(data) == 0 {
		report_misuse(ctx, .Resource, "texture_subimage requires non-empty data")
		return false
	}
	if level < 0 || level >= res.levels {
		report_misuse(ctx, .Resource, "texture_subimage mip level out of range")
		return false
	}
	if x < 0 || y < 0 || w < 0 || h < 0 {
		report_misuse(ctx, .Resource, "texture_subimage region offset or size cannot be negative")
		return false
	}

	mip_w := max(i32(1), res.width >> u32(level))
	mip_h := max(i32(1), res.height >> u32(level))
	mip_d := res.target == .Tex_3D ? max(i32(1), res.depth >> u32(level)) : res.depth
	sub_w := w > 0 ? w : mip_w - x
	sub_h := h > 0 ? h : mip_h - y
	if sub_w <= 0 || sub_h <= 0 || i64(x) + i64(sub_w) > i64(mip_w) || i64(y) + i64(sub_h) > i64(mip_h) {
		report_misuse(ctx, .Resource, "texture_subimage 2D region out of bounds")
		return false
	}
	sub_d := i32(1)
	if res.target == .Tex_Cube {
		if face < 0 || face >= 6 {
			report_misuse(ctx, .Resource, "texture_subimage cube face out of range 0..5")
			return false
		}
	} else if res.target == .Tex_2D_Array || res.target == .Tex_3D {
		if z < 0 || d < 0 {
			report_misuse(ctx, .Resource, "texture_subimage z or depth cannot be negative")
			return false
		}
		sub_d = d > 0 ? d : mip_d - z
		if sub_d <= 0 || i64(z) + i64(sub_d) > i64(mip_d) {
			report_misuse(ctx, .Resource, "texture_subimage 3D/array depth range out of bounds")
			return false
		}
	}

	info := texture_format_info(res.format)
	if info.is_compressed && (res.target == .Tex_2D_Array || res.target == .Tex_3D) && ctx.backend.kind == .WebGL2 && (x != 0 || y != 0 || z != 0) {
		report_misuse(ctx, .Resource, "compressed 3D/array texture_subimage with non-zero offset is unsupported on WebGL2")
		return false
	}
	if !info.is_compressed {
		min_bytes := expected_uncompressed_bytes(sub_w, sub_h, sub_d, info.bytes_per_pixel, 1, false)
		if i64(len(data)) < min_bytes {
			report_misuse(ctx, .Resource, "texture_subimage data slice is smaller than required region size")
			return false
		}
	}
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)

	prepare_texture_unit0_for_mutation(ctx, gl_target)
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
		if info.is_compressed {
			b.compressed_tex_sub_image_3d(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.internal_format, len(data), raw_data(data))
		} else {
			b.tex_sub_image_3d(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.format, info.pixel_type, len(data), raw_data(data))
		}
	}

	b.bind_texture(b, gl_target, 0)
	if res.persistent && level == 0 && x == 0 && y == 0 && sub_w == res.width && sub_h == res.height {
		if res.target == .Tex_Cube {
			if len(res.cpu_cube_faces[face]) > 0 {
				delete(res.cpu_cube_faces[face], ctx.allocator)
			}
			if res.flip_y && !info.is_compressed {
				row_stride := aligned_row_stride(res.width, info.bytes_per_pixel, 1)
				res.cpu_cube_faces[face] = flip_rows_copy(ctx, data, row_stride, int(res.height))
			} else {
				res.cpu_cube_faces[face] = slice.clone(data, ctx.allocator)
			}
			res.alignment = 1
		} else if res.target == .Tex_2D || (z == 0 && sub_d == res.depth) {
			if len(res.cpu_data) > 0 {
				delete(res.cpu_data, ctx.allocator)
			}
			res.cpu_data = slice.clone(data, ctx.allocator)
			res.flip_y = false
			res.alignment = 1
		}
	}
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
	image_size: int = 0,
) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot update texture from buffer while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer called with invalid texture handle")
		return false
	}
	buf_res, bok := pool_get(&ctx.buffers, Handle(buf))
	if !bok {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer called with invalid buffer handle")
		return false
	}
	if level < 0 || level >= res.levels {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer mip level out of range")
		return false
	}
	if x < 0 || y < 0 || w < 0 || h < 0 {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer region offset or size cannot be negative")
		return false
	}
	if image_size < 0 {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer image_size cannot be negative")
		return false
	}

	mip_w := max(i32(1), res.width >> u32(level))
	mip_h := max(i32(1), res.height >> u32(level))
	mip_d := res.target == .Tex_3D ? max(i32(1), res.depth >> u32(level)) : res.depth
	sub_w := w > 0 ? w : mip_w - x
	sub_h := h > 0 ? h : mip_h - y
	if sub_w <= 0 || sub_h <= 0 || i64(x) + i64(sub_w) > i64(mip_w) || i64(y) + i64(sub_h) > i64(mip_h) {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer 2D region out of bounds")
		return false
	}
	sub_d := i32(1)
	if res.target == .Tex_Cube {
		if face < 0 || face >= 6 {
			report_misuse(ctx, .Resource, "texture_subimage_from_buffer cube face out of range 0..5")
			return false
		}
	} else if res.target == .Tex_2D_Array || res.target == .Tex_3D {
		if z < 0 || d < 0 {
			report_misuse(ctx, .Resource, "texture_subimage_from_buffer z or depth cannot be negative")
			return false
		}
		sub_d = d > 0 ? d : mip_d - z
		if sub_d <= 0 || i64(z) + i64(sub_d) > i64(mip_d) {
			report_misuse(ctx, .Resource, "texture_subimage_from_buffer 3D/array depth range out of bounds")
			return false
		}
	}

	if i64(byte_offset) > i64(buf_res.size) {
		report_misuse(ctx, .Resource, "texture_subimage_from_buffer byte_offset exceeds buffer size")
		return false
	}

	info := texture_format_info(res.format)
	if info.is_compressed && (res.target == .Tex_2D_Array || res.target == .Tex_3D) && ctx.backend.kind == .WebGL2 && (x != 0 || y != 0 || z != 0) {
		report_misuse(ctx, .Resource, "compressed 3D/array texture_subimage_from_buffer with non-zero offset is unsupported on WebGL2")
		return false
	}
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	comp_size := image_size > 0 ? image_size : buf_res.size - int(byte_offset)
	if info.is_compressed {
		if comp_size <= 0 || i64(byte_offset) + i64(comp_size) > i64(buf_res.size) {
			report_misuse(ctx, .Resource, "texture_subimage_from_buffer compressed image_size out of buffer bounds")
			return false
		}
	} else {
		min_bytes := expected_uncompressed_bytes(sub_w, sub_h, sub_d, info.bytes_per_pixel, 1, false)
		if i64(byte_offset) + min_bytes > i64(buf_res.size) {
			report_misuse(ctx, .Resource, "texture_subimage_from_buffer exceeds source buffer size")
			return false
		}
	}

	prepare_texture_unit0_for_mutation(ctx, gl_target)
	b.bind_texture(b, gl_target, res.gl_id)
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, 1)

	switch res.target {
	case .Tex_2D:
		if info.is_compressed {
			b.compressed_tex_sub_image_2d_pbo(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.internal_format, comp_size, buf_res.gl_id, byte_offset)
		} else {
			b.tex_sub_image_2d_pbo(b, GL_TEXTURE_2D, level, x, y, sub_w, sub_h, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
		}
	case .Tex_Cube:
		face_target := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		if info.is_compressed {
			b.compressed_tex_sub_image_2d_pbo(b, face_target, level, x, y, sub_w, sub_h, info.internal_format, comp_size, buf_res.gl_id, byte_offset)
		} else {
			b.tex_sub_image_2d_pbo(b, face_target, level, x, y, sub_w, sub_h, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
		}
	case .Tex_2D_Array, .Tex_3D:
		if info.is_compressed {
			b.compressed_tex_sub_image_3d_pbo(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.internal_format, comp_size, buf_res.gl_id, byte_offset)
		} else {
			b.tex_sub_image_3d_pbo(b, gl_target, level, x, y, z, sub_w, sub_h, sub_d, info.format, info.pixel_type, buf_res.gl_id, byte_offset)
		}
	}

	b.bind_texture(b, gl_target, 0)
	if res.persistent {
		free_texture_cpu_data(ctx, res)
	}
	return true
}

texture_copy_from_framebuffer :: proc(
	ctx: ^Context,
	handle: Texture_Handle,
	src_fbo: Maybe(Framebuffer_Handle) = nil,
	src_x: i32 = 0,
	src_y: i32 = 0,
	w: i32 = 0,
	h: i32 = 0,
	dst_x: i32 = 0,
	dst_y: i32 = 0,
	level: i32 = 0,
	face: i32 = 0,
	dst_z: i32 = 0,
) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot copy framebuffer to texture while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer called with invalid texture handle")
		return false
	}
	info := texture_format_info(res.format)
	if info.is_compressed {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer cannot copy into a compressed texture")
		return false
	}
	if level < 0 || level >= res.levels {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer mip level out of range")
		return false
	}
	if src_x < 0 || src_y < 0 || dst_x < 0 || dst_y < 0 || w < 0 || h < 0 {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer coordinates or dimensions cannot be negative")
		return false
	}
	mip_w := max(i32(1), res.width >> u32(level))
	mip_h := max(i32(1), res.height >> u32(level))
	copy_w := w > 0 ? w : mip_w - dst_x
	copy_h := h > 0 ? h : mip_h - dst_y
	if copy_w <= 0 || copy_h <= 0 || i64(dst_x) + i64(copy_w) > i64(mip_w) || i64(dst_y) + i64(copy_h) > i64(mip_h) {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer destination region out of bounds")
		return false
	}
	if res.target == .Tex_Cube && (face < 0 || face >= 6) {
		report_misuse(ctx, .Resource, "texture_copy_from_framebuffer cube face out of range 0..5")
		return false
	}
	if res.target == .Tex_3D || res.target == .Tex_2D_Array {
		mip_d := res.target == .Tex_3D ? max(i32(1), res.depth >> u32(level)) : res.depth
		if dst_z < 0 || dst_z >= mip_d {
			report_misuse(ctx, .Resource, "texture_copy_from_framebuffer dst_z out of range")
			return false
		}
	}

	target_fbo := ctx.next_state.framebuffer
	if f, has := src_fbo.?; has {
		target_fbo = f
	}

	b := &ctx.backend
	src_gl: u32 = 0
	if target_fbo.id != 0 {
		fb_res, fok := pool_get(&ctx.framebuffers, Handle(target_fbo))
		if !fok {
			report_misuse(ctx, .Framebuffer, "texture_copy_from_framebuffer called with invalid source framebuffer")
			return false
		}
		if fb_res.color_count <= 0 {
			report_misuse(ctx, .Framebuffer, "texture_copy_from_framebuffer source framebuffer has no color attachment")
			return false
		}
		if fb_res.color_rbs[0].id != 0 {
			if rb, rbok := pool_get(&ctx.renderbuffers, Handle(fb_res.color_rbs[0])); rbok && rb.samples > 1 {
				report_misuse(ctx, .Framebuffer, "texture_copy_from_framebuffer cannot read from a multisampled framebuffer")
				return false
			}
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
	prepare_texture_unit0_for_mutation(ctx, gl_target)
	b.bind_texture(b, gl_target, res.gl_id)

	if res.target == .Tex_3D || res.target == .Tex_2D_Array {
		b.copy_tex_sub_image_3d(b, gl_target, level, dst_x, dst_y, dst_z, src_x, src_y, copy_w, copy_h)
	} else {
		copy_target := gl_target
		if res.target == .Tex_Cube {
			copy_target = GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
		}
		b.copy_tex_sub_image_2d(b, copy_target, level, dst_x, dst_y, src_x, src_y, copy_w, copy_h)
	}
	b.bind_texture(b, gl_target, 0)
	if res.persistent {
		free_texture_cpu_data(ctx, res)
	}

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
	if ctx.context_lost {
		set_error(ctx, "cannot update texture while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_update called with invalid texture handle")
		return false
	}
	if res.immutable {
		report_misuse(ctx, .Resource, "cannot re-initialize immutable texture")
		return false
	}
	if desc.width < 0 || desc.height < 0 || desc.depth < 0 {
		report_misuse(ctx, .Resource, "texture_update dimensions cannot be negative")
		return false
	}

	w := desc.width > 0 ? desc.width : res.width
	h := desc.height > 0 ? desc.height : res.height
	d := desc.depth > 0 ? desc.depth : res.depth
	info := texture_format_info(desc.format)

	levels := desc.levels
	if levels == 0 {
		if desc.mipmap && !info.is_compressed && !info.is_integer && !info.is_depth && !info.is_stencil {
			levels = calc_mip_levels(w, h, res.target == .Tex_3D ? d : 1)
		} else {
			levels = 1
		}
	}

	if !validate_texture_desc_params(ctx, res.target, desc, w, h, d, levels) {
		return false
	}

	if info.is_compressed {
		switch res.target {
		case .Tex_2D, .Tex_2D_Array, .Tex_3D:
			if len(desc.data) == 0 {
				report_misuse(ctx, .Resource, "compressed texture_update requires data")
				return false
			}
		case .Tex_Cube:
			for face in 0 ..< 6 {
				if len(desc.cube_faces[face]) == 0 {
					report_misuse(ctx, .Resource, "compressed cube texture_update requires data for all 6 faces")
					return false
				}
			}
		}
	}

	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	prepare_texture_unit0_for_mutation(ctx, gl_target)
	b.bind_texture(b, gl_target, res.gl_id)
	align := desc.alignment > 0 ? desc.alignment : 1
	b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, align)

	do_flip := desc.flip_y && !info.is_compressed
	if do_flip && b.kind == .WebGL2 {
		b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 1)
	}
	row_stride := aligned_row_stride(w, info.bytes_per_pixel, align)

	switch res.target {
	case .Tex_2D:
		upload := desc.data
		flipped: []byte
		if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
			flipped = flip_rows_copy(ctx, upload, row_stride, int(h))
			if len(flipped) > 0 {
				upload = flipped
			}
		}
		defer if len(flipped) > 0 { delete(flipped, ctx.allocator) }
		if info.is_compressed {
			b.compressed_tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, len(upload), raw_data(upload))
		} else {
			b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, w, h, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
		}
	case .Tex_Cube:
		for face in 0 ..< 6 {
			ft := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
			upload := desc.cube_faces[face]
			flipped: []byte
			if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
				flipped = flip_rows_copy(ctx, upload, row_stride, int(h))
				if len(flipped) > 0 {
					upload = flipped
				}
			}
			if info.is_compressed {
				b.compressed_tex_image_2d(b, ft, 0, info.internal_format, w, h, len(upload), raw_data(upload))
			} else {
				b.tex_image_2d(b, ft, 0, info.internal_format, w, h, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
			}
			if len(flipped) > 0 {
				delete(flipped, ctx.allocator)
			}
		}
	case .Tex_2D_Array, .Tex_3D:
		upload := desc.data
		flipped: []byte
		if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
			flipped = flip_rows_3d_copy(ctx, upload, row_stride, int(h), int(d))
			if len(flipped) > 0 {
				upload = flipped
			}
		}
		defer if len(flipped) > 0 { delete(flipped, ctx.allocator) }
		if info.is_compressed {
			b.compressed_tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, len(upload), raw_data(upload))
		} else {
			b.tex_image_3d(b, gl_target, 0, info.internal_format, w, h, d, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
		}
	}

	if do_flip && b.kind == .WebGL2 {
		b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 0)
	}

	res.format = desc.format
	res.width = w
	res.height = h
	res.depth = d
	res.levels = levels
	res.min_filter = desc.min_filter
	res.mag_filter = desc.mag_filter
	res.wrap_s = desc.wrap_s
	res.wrap_t = desc.wrap_t
	res.wrap_r = desc.wrap_r
	res.anisotropy = desc.anisotropy
	res.compare_mode = desc.compare_mode
	res.compare_func = desc.compare_func
	res.flip_y = desc.flip_y
	res.alignment = align
	if desc.persistent {
		res.persistent = true
	}
	store_texture_cpu_data(ctx, res, desc.data, desc.cube_faces)
	apply_texture_params(ctx, gl_target, res.target, res)

	if desc.mipmap {
		b.generate_mipmap(b, gl_target)
	}

	b.bind_texture(b, gl_target, 0)
	if len(desc.label) > 0 {
		replace_label(ctx, &res.label, desc.label)
		apply_object_label(ctx, GL_TEXTURE, res.gl_id, res.label)
	}
	comp_bytes := len(desc.data)
	if info.is_compressed && res.target == .Tex_Cube {
		comp_bytes = 0
		for face in 0 ..< 6 {
			comp_bytes += len(desc.cube_faces[face])
		}
	}
	new_bytes := info.is_compressed ? max(comp_bytes, 1) : estimate_texture_bytes(res.target, res.format, w, h, d, res.levels)
	ctx.stats.texture_bytes += new_bytes - res.bytes
	res.bytes = new_bytes
	return true
}

texture_resize :: proc(ctx: ^Context, handle: Texture_Handle, width, height: i32, depth: i32 = 1) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot resize texture while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_resize called with invalid texture handle")
		return false
	}
	if !validate_texture_dims(ctx, res.target, width, height, depth) {
		return false
	}
	if res.immutable {
		report_misuse(ctx, .Resource, "cannot resize immutable texture")
		return false
	}
	info := texture_format_info(res.format)
	if info.is_compressed {
		report_misuse(ctx, .Resource, "cannot resize compressed texture")
		return false
	}
	if res.width == width && res.height == height && (res.target != .Tex_3D && res.target != .Tex_2D_Array || res.depth == depth) {
		return true
	}

	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)

	prepare_texture_unit0_for_mutation(ctx, gl_target)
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

	if res.levels > 1 && !info.is_integer && !info.is_depth && !info.is_stencil {
		res.levels = calc_mip_levels(width, height, res.target == .Tex_3D ? res.depth : 1)
		b.generate_mipmap(b, gl_target)
	}

	b.bind_texture(b, gl_target, 0)

	new_bytes := estimate_texture_bytes(res.target, res.format, width, height, res.depth, res.levels)
	ctx.stats.texture_bytes += new_bytes - res.bytes
	res.width = width
	res.height = height
	res.bytes = new_bytes
	free_texture_cpu_data(ctx, res)
	return true
}

texture_generate_mipmaps :: proc(ctx: ^Context, handle: Texture_Handle) -> bool {
	if ctx.context_lost {
		set_error(ctx, "cannot generate mipmaps while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_generate_mipmaps called with invalid texture handle")
		return false
	}
	info := texture_format_info(res.format)
	if info.is_integer || info.is_depth || info.is_stencil || info.is_compressed {
		report_misuse(ctx, .Resource, "cannot generate mipmaps for integer, depth, stencil, or compressed texture")
		return false
	}
	b := &ctx.backend
	gl_target := texture_target_to_gl(res.target)
	prepare_texture_unit0_for_mutation(ctx, gl_target)
	b.bind_texture(b, gl_target, res.gl_id)
	b.generate_mipmap(b, gl_target)
	b.bind_texture(b, gl_target, 0)
	if !res.immutable {
		new_levels := calc_mip_levels(res.width, res.height, res.target == .Tex_3D ? res.depth : 1)
		if new_levels != res.levels {
			res.levels = new_levels
			new_bytes := estimate_texture_bytes(res.target, res.format, res.width, res.height, res.depth, res.levels)
			ctx.stats.texture_bytes += new_bytes - res.bytes
			res.bytes = new_bytes
		}
	}
	return true
}

texture_size :: proc(ctx: ^Context, handle: Texture_Handle) -> (i32, i32) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		return res.width, res.height
	}
	return 0, 0
}

texture_dimensions :: proc(ctx: ^Context, handle: Texture_Handle) -> (i32, i32, i32) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		return res.width, res.height, res.depth
	}
	return 0, 0, 0
}

@(private="package")
texture_inc_ref :: proc(ctx: ^Context, handle: Texture_Handle) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		res.ref_count += 1
	}
}

@(private="package")
texture_dec_ref :: proc(ctx: ^Context, handle: Texture_Handle) {
	if res, ok := pool_get(&ctx.textures, Handle(handle)); ok {
		res.ref_count -= 1
		if res.ref_count <= 0 {
			texture_destroy_immediate(ctx, handle)
		}
	}
}

@(private="package")
texture_destroy_immediate :: proc(ctx: ^Context, handle: Texture_Handle) {
	res, ok := pool_free(&ctx.textures, Handle(handle))
	if !ok {
		return
	}
	if !ctx.context_lost && res.gl_id != 0 {
		unbind_texture_from_units(ctx, res.gl_id)
		ctx.backend.delete_texture(&ctx.backend, res.gl_id)
	}
	free_texture_cpu_data(ctx, &res)
	replace_label(ctx, &res.label, "")
	ctx.stats.texture_count -= 1
	ctx.stats.texture_bytes -= res.bytes
}

texture_destroy :: proc(ctx: ^Context, handle: Texture_Handle) {
	res, ok := pool_get(&ctx.textures, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "texture_destroy called with invalid or already-destroyed handle")
		return
	}
	if res.user_destroyed {
		report_misuse(ctx, .Resource, "texture_destroy called twice on texture still referenced by a framebuffer")
		return
	}
	res.user_destroyed = true
	texture_dec_ref(ctx, handle)
}

@(private="package")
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
	if ctx.context_lost {
		set_error(ctx, "cannot create sampler while context is lost")
		return {}, false
	}
	if !validate_sampler_desc(ctx, desc) {
		return {}, false
	}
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
	replace_label(ctx, &res.label, desc.label)
	apply_object_label(ctx, GL_SAMPLER, gl_id, res.label)
	h := Sampler_Handle(pool_alloc(&ctx.samplers, res))
	ctx.stats.sampler_count += 1
	return h, true
}

sampler_update :: proc(ctx: ^Context, handle: Sampler_Handle, desc: Sampler_Desc) -> bool {
	res, ok := pool_get(&ctx.samplers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "sampler_update called with invalid sampler handle")
		return false
	}
	if !validate_sampler_desc(ctx, desc) {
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
		if len(desc.label) > 0 {
			replace_label(ctx, &res.label, desc.label)
			apply_object_label(ctx, GL_SAMPLER, res.gl_id, res.label)
		}
	} else if len(desc.label) > 0 {
		replace_label(ctx, &res.label, desc.label)
	}
	return true
}

sampler_destroy :: proc(ctx: ^Context, handle: Sampler_Handle) {
	res, ok := pool_free(&ctx.samplers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "sampler_destroy called with invalid or already-destroyed handle")
		return
	}
	if !ctx.context_lost && res.gl_id != 0 {
		max_units := int(ctx.limits.max_texture_units)
		for i in 0 ..< max_units {
			if ctx.texture_units[i].sampler_id == res.gl_id {
				ctx.backend.bind_sampler(&ctx.backend, i32(i), 0)
				ctx.texture_units[i].sampler_id = 0
			}
		}
		ctx.backend.delete_sampler(&ctx.backend, res.gl_id)
	}
	replace_label(ctx, &res.label, "")
	ctx.stats.sampler_count -= 1
}

@(private="package")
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
		align := t.alignment > 0 ? t.alignment : 1
		b.pixel_store_i(b, GL_UNPACK_ALIGNMENT, align)
		do_flip := t.flip_y && !info.is_compressed
		if do_flip && b.kind == .WebGL2 {
			b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 1)
		}
		row_stride := aligned_row_stride(t.width, info.bytes_per_pixel, align)

		if t.immutable {
			switch t.target {
			case .Tex_2D, .Tex_Cube:
				b.tex_storage_2d(b, gl_target, t.levels, info.internal_format, info.format, info.pixel_type, t.width, t.height)
			case .Tex_2D_Array, .Tex_3D:
				b.tex_storage_3d(b, gl_target, t.levels, info.internal_format, info.format, info.pixel_type, t.width, t.height, t.depth)
			}
		}

		switch t.target {
		case .Tex_2D:
			upload := t.persistent ? t.cpu_data : nil
			flipped: []byte
			if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
				flipped = flip_rows_copy(ctx, upload, row_stride, int(t.height))
				if len(flipped) > 0 {
					upload = flipped
				}
			}
			if info.is_compressed {
				if len(upload) > 0 {
					if t.immutable {
						b.compressed_tex_sub_image_2d(b, GL_TEXTURE_2D, 0, 0, 0, t.width, t.height, info.internal_format, len(upload), raw_data(upload))
					} else {
						b.compressed_tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, t.width, t.height, len(upload), raw_data(upload))
					}
				}
			} else if t.immutable {
				if len(upload) > 0 {
					b.tex_sub_image_2d(b, GL_TEXTURE_2D, 0, 0, 0, t.width, t.height, info.format, info.pixel_type, len(upload), raw_data(upload))
				}
			} else {
				b.tex_image_2d(b, GL_TEXTURE_2D, 0, info.internal_format, t.width, t.height, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
			}
			if len(flipped) > 0 { delete(flipped, ctx.allocator) }
		case .Tex_Cube:
			for face in 0 ..< 6 {
				ft := GL_Enum(u32(GL_TEXTURE_CUBE_MAP_POSITIVE_X) + u32(face))
				upload := t.persistent ? t.cpu_cube_faces[face] : nil
				flipped: []byte
				if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
					flipped = flip_rows_copy(ctx, upload, row_stride, int(t.height))
					if len(flipped) > 0 {
						upload = flipped
					}
				}
				if info.is_compressed {
					if len(upload) > 0 {
						if t.immutable {
							b.compressed_tex_sub_image_2d(b, ft, 0, 0, 0, t.width, t.height, info.internal_format, len(upload), raw_data(upload))
						} else {
							b.compressed_tex_image_2d(b, ft, 0, info.internal_format, t.width, t.height, len(upload), raw_data(upload))
						}
					}
				} else if t.immutable {
					if len(upload) > 0 {
						b.tex_sub_image_2d(b, ft, 0, 0, 0, t.width, t.height, info.format, info.pixel_type, len(upload), raw_data(upload))
					}
				} else {
					b.tex_image_2d(b, ft, 0, info.internal_format, t.width, t.height, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
				}
				if len(flipped) > 0 { delete(flipped, ctx.allocator) }
			}
		case .Tex_2D_Array, .Tex_3D:
			upload := t.persistent ? t.cpu_data : nil
			flipped: []byte
			if do_flip && b.kind != .WebGL2 && len(upload) > 0 {
				flipped = flip_rows_3d_copy(ctx, upload, row_stride, int(t.height), int(t.depth))
				if len(flipped) > 0 {
					upload = flipped
				}
			}
			if info.is_compressed {
				if len(upload) > 0 {
					if t.immutable {
						b.compressed_tex_sub_image_3d(b, gl_target, 0, 0, 0, 0, t.width, t.height, t.depth, info.internal_format, len(upload), raw_data(upload))
					} else {
						b.compressed_tex_image_3d(b, gl_target, 0, info.internal_format, t.width, t.height, t.depth, len(upload), raw_data(upload))
					}
				}
			} else if t.immutable {
				if len(upload) > 0 {
					b.tex_sub_image_3d(b, gl_target, 0, 0, 0, 0, t.width, t.height, t.depth, info.format, info.pixel_type, len(upload), raw_data(upload))
				}
			} else {
				b.tex_image_3d(b, gl_target, 0, info.internal_format, t.width, t.height, t.depth, info.format, info.pixel_type, len(upload), len(upload) > 0 ? raw_data(upload) : nil)
			}
			if len(flipped) > 0 { delete(flipped, ctx.allocator) }
		}

		if do_flip && b.kind == .WebGL2 {
			b.pixel_store_i(b, GL_UNPACK_FLIP_Y_WEBGL, 0)
		}
		if t.levels > 1 && !info.is_integer && !info.is_depth && !info.is_stencil && !info.is_compressed {
			b.generate_mipmap(b, gl_target)
		}
		apply_texture_params(ctx, gl_target, t.target, t)
		b.bind_texture(b, gl_target, 0)
		apply_object_label(ctx, GL_TEXTURE, gl_id, t.label)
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
		apply_object_label(ctx, GL_SAMPLER, gl_id, s.label)
	}
}
