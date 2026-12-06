package oregl

import "base:runtime"
import "core:reflect"

Const_Attrib_Entry :: struct {
	loc:   u32,
	value: [4]f32,
}

VAO_Resource :: struct {
	gl_id:              u32,
	elements:           Elements_Handle,
	bound_ebo_gl:       u32,
	attributes:         []Attribute_Desc,
	const_attribs:      [MAX_VERTEX_ATTRIBS]Const_Attrib_Entry,
	const_attrib_count: int,
	program_idx:        int,
	primitive:          Maybe(Primitive),
	count:              Maybe(i32),
	offset:             Maybe(i32),
	instances:          Maybe(i32),
	is_internal:        bool,
	label:              string,
}

VAO_Desc :: struct {
	attributes: []Attribute_Desc,
	elements:   Elements_Handle,
	primitive:  Maybe(Primitive),
	count:      Maybe(i32),
	offset:     Maybe(i32),
	instances:  Maybe(i32),
	label:      string,
}

@(private="package")
scalar_type_to_attrib :: proc(ti: ^runtime.Type_Info) -> (Data_Type, bool, bool) {
	base := runtime.type_info_base(ti)
	#partial switch info in base.variant {
	case ^runtime.Type_Info_Enum:
		return scalar_type_to_attrib(info.base)
	case ^runtime.Type_Info_Bit_Set:
		if info.underlying != nil {
			return scalar_type_to_attrib(info.underlying)
		}
	case ^runtime.Type_Info_Float:
		if base.size == 4 {
			return .F32, false, true
		}
	case ^runtime.Type_Info_Integer:
		if info.signed {
			switch base.size {
			case 1: return .I8, true, true
			case 2: return .I16, true, true
			case 4: return .I32, true, true
			}
		} else {
			switch base.size {
			case 1: return .U8, true, true
			case 2: return .U16, true, true
			case 4: return .U32, true, true
			}
		}
	}
	return .F32, false, false
}

attributes_from_struct :: proc(
	$T: typeid,
	buffer: Buffer_Handle,
	start_location: i32 = 0,
	divisor: u32 = 0,
	base_offset: uintptr = 0,
	allocator := context.temp_allocator,
) -> ([]Attribute_Desc, bool) {
	base := runtime.type_info_base(type_info_of(T))
	si, is_struct := base.variant.(^runtime.Type_Info_Struct)
	if !is_struct || si.field_count <= 0 {
		return nil, false
	}
	n := int(si.field_count)
	keep_count := 0
	for i in 0 ..< n {
		tag := reflect.struct_tag_get(reflect.Struct_Tag(si.tags[i]), "oregl")
		if tag == "skip" || tag == "-" {
			continue
		}
		keep_count += 1
	}
	if keep_count == 0 {
		return nil, false
	}
	out := make([]Attribute_Desc, keep_count, allocator)
	out_idx := 0
	loc := start_location
	stride := i32(size_of(T))
	for i in 0 ..< n {
		tag := reflect.struct_tag_get(reflect.Struct_Tag(si.tags[i]), "oregl")
		if tag == "skip" || tag == "-" {
			continue
		}
		fti := runtime.type_info_base(si.types[i])
		off := base_offset + si.offsets[i]
		#partial switch fv in fti.variant {
		case ^runtime.Type_Info_Array:
			if fv.count < 1 || fv.count > 4 {
				delete(out, allocator)
				return nil, false
			}
			dt, is_int, dt_ok := scalar_type_to_attrib(fv.elem)
			if !dt_ok {
				delete(out, allocator)
				return nil, false
			}
			out[out_idx] = Attribute_Desc{
				location = loc,
				buffer   = buffer,
				size     = i32(fv.count),
				type     = dt,
				integer  = is_int,
				stride   = stride,
				offset   = off,
				divisor  = divisor,
			}
			out_idx += 1
			loc += 1
		case ^runtime.Type_Info_Matrix:
			if fv.row_count < 2 || fv.row_count > 4 || fv.column_count < 2 || fv.column_count > 4 {
				delete(out, allocator)
				return nil, false
			}
			if fv.layout != .Column_Major || fv.elem_stride != fv.row_count {
				delete(out, allocator)
				return nil, false
			}
			dt, is_int, dt_ok := scalar_type_to_attrib(fv.elem)
			if !dt_ok || dt != .F32 || is_int {
				delete(out, allocator)
				return nil, false
			}
			out[out_idx] = Attribute_Desc{
				location    = loc,
				buffer      = buffer,
				size        = i32(fv.row_count),
				type        = .F32,
				stride      = stride,
				offset      = off,
				divisor     = divisor,
				matrix_cols = i32(fv.column_count),
			}
			out_idx += 1
			loc += i32(fv.column_count)
		case:
			dt, is_int, dt_ok := scalar_type_to_attrib(fti)
			if !dt_ok {
				delete(out, allocator)
				return nil, false
			}
			out[out_idx] = Attribute_Desc{
				location = loc,
				buffer   = buffer,
				size     = 1,
				type     = dt,
				integer  = is_int,
				stride   = stride,
				offset   = off,
				divisor  = divisor,
			}
			out_idx += 1
			loc += 1
		}
	}
	return out, true
}

@(private="package")
bind_vao_cached :: proc(ctx: ^Context, gl_id: u32) {
	if ctx.current_vao != gl_id {
		ctx.backend.bind_vao(&ctx.backend, gl_id)
		ctx.current_vao = gl_id
		record_state_change(ctx)
	}
}

@(private="package")
apply_vao_const_attribs :: proc(ctx: ^Context, vres: ^VAO_Resource) {
	if vres.const_attrib_count <= 0 {
		return
	}
	b := &ctx.backend
	for i in 0 ..< vres.const_attrib_count {
		c := vres.const_attribs[i]
		b.vertex_attrib_4f(b, c.loc, c.value[0], c.value[1], c.value[2], c.value[3])
	}
}

@(private="package")
validate_vao_attributes :: proc(
	ctx: ^Context,
	prog_idx: int,
	attrs: []Attribute_Desc,
	elems: Elements_Handle,
	check_duplicates: bool,
	allow_unresolved_names: bool = false,
) -> bool {
	max_a := min(ctx.limits.max_vertex_attribs, i32(MAX_VERTEX_ATTRIBS))
	used_mask: u32 = 0
	for attr in attrs {
		if len(attr.name) > 0 && prog_idx < 0 && !allow_unresolved_names {
			report_misuse(ctx, .Resource, "named Attribute_Desc cannot be resolved in standalone vao_create (use explicit location or Command_Desc.attributes)")
			return false
		}
		loc := attr.location
		has_resolved_loc := true
		if len(attr.name) > 0 {
			if prog_idx >= 0 {
				loc = program_attrib_location(ctx, prog_idx, attr.name)
				if loc < 0 {
					continue
				}
			} else {
				has_resolved_loc = false
			}
		} else if loc < 0 {
			report_misuse(ctx, .Resource, "Attribute_Desc location must be non-negative when name is empty")
			return false
		}
		if has_resolved_loc && loc >= max_a {
			report_misuse(ctx, .Resource, "Attribute_Desc location exceeds max_vertex_attribs")
			return false
		}

		if _, has_const := attr.constant.?; has_const {
			if has_resolved_loc {
				bit := u32(1) << u32(loc)
				if check_duplicates && (used_mask & bit) != 0 {
					report_misuse(ctx, .Resource, "duplicate Attribute_Desc location in VAO")
					return false
				}
				used_mask |= bit
			}
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			report_misuse(ctx, .Resource, "Attribute_Desc references invalid or destroyed Buffer_Handle")
			return false
		}
		if buf_res.target == .Element_Array || buf_res.target == .Uniform ||
		   buf_res.target == .Pixel_Pack || buf_res.target == .Pixel_Unpack {
			report_misuse(ctx, .Resource, "Attribute_Desc buffer target is incompatible with GL_ARRAY_BUFFER")
			return false
		}
		if attr.size < 1 || attr.size > 4 {
			report_misuse(ctx, .Resource, "Attribute_Desc size must be in 1..4")
			return false
		}
		if attr.matrix_cols < 0 || attr.matrix_cols > 4 {
			report_misuse(ctx, .Resource, "Attribute_Desc matrix_cols must be in 0..4")
			return false
		}
		if attr.stride < 0 {
			report_misuse(ctx, .Resource, "Attribute_Desc stride must be non-negative")
			return false
		}
		if attr.integer {
			if attr.type == .F32 || attr.type == .F16 {
				report_misuse(ctx, .Resource, "Attribute_Desc integer=true cannot use float Data_Type")
				return false
			}
			if attr.normalized {
				report_misuse(ctx, .Resource, "Attribute_Desc cannot set both integer=true and normalized=true")
				return false
			}
		}
		cols := attr.matrix_cols > 1 ? attr.matrix_cols : i32(1)
		if has_resolved_loc {
			if loc + cols > max_a {
				report_misuse(ctx, .Resource, "Attribute_Desc matrix columns exceed max_vertex_attribs")
				return false
			}
			for col in i32(0) ..< cols {
				bit := u32(1) << u32(loc + col)
				if check_duplicates && (used_mask & bit) != 0 {
					report_misuse(ctx, .Resource, "overlapping Attribute_Desc locations in VAO")
					return false
				}
				used_mask |= bit
			}
		}
	}

	if elems.id != 0 {
		if _, eok := pool_get(&ctx.elements, Handle(elems)); !eok {
			report_misuse(ctx, .Resource, "VAO references invalid or destroyed Elements_Handle")
			return false
		}
	}
	return true
}

@(private="package")
configure_vao_attributes :: proc(
	ctx: ^Context,
	vao_gl: u32,
	prog_idx: int,
	attrs: []Attribute_Desc,
	elems: Elements_Handle,
	out_ebo_gl: ^u32 = nil,
	out_consts: ^[MAX_VERTEX_ATTRIBS]Const_Attrib_Entry = nil,
	out_const_count: ^int = nil,
	reset_existing: bool = false,
) -> bool {
	if !validate_vao_attributes(ctx, prog_idx, attrs, elems, true) {
		return false
	}

	ebo_gl: u32 = 0
	if elems.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(elems))
		if !eok {
			return false
		}
		ebo_gl = el_res.gl_id
	}

	b := &ctx.backend
	b.bind_vao(b, vao_gl)
	ctx.current_vao = vao_gl
	defer {
		b.bind_buffer(b, GL_ARRAY_BUFFER, 0)
		b.bind_vao(b, ctx.empty_vao)
		ctx.current_vao = ctx.empty_vao
	}

	if reset_existing {
		max_a := min(ctx.limits.max_vertex_attribs, i32(MAX_VERTEX_ATTRIBS))
		for loc in u32(0) ..< u32(max_a) {
			b.disable_vertex_attrib(b, loc)
		}
	}

	const_count := 0
	for attr in attrs {
		loc := attr.location
		if len(attr.name) > 0 && prog_idx >= 0 {
			loc = program_attrib_location(ctx, prog_idx, attr.name)
		}
		if loc < 0 {
			continue
		}

		if c, has_const := attr.constant.?; has_const {
			b.disable_vertex_attrib(b, u32(loc))
			b.vertex_attrib_4f(b, u32(loc), c[0], c[1], c[2], c[3])
			if out_consts != nil && const_count < MAX_VERTEX_ATTRIBS {
				out_consts[const_count] = Const_Attrib_Entry{loc = u32(loc), value = c}
				const_count += 1
			}
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size
		cols := attr.matrix_cols > 1 ? attr.matrix_cols : i32(1)
		col_bytes := size * i32(data_type_size(attr.type))
		col_stride := attr.stride > 0 ? attr.stride : (cols > 1 ? col_bytes * cols : 0)
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		for col in i32(0) ..< cols {
			col_loc := loc + col
			col_off := attr.offset + uintptr(col) * uintptr(col_bytes)
			b.enable_vertex_attrib(b, u32(col_loc))
			if attr.integer {
				b.vertex_attrib_i_pointer(b, u32(col_loc), size, data_type_to_gl(attr.type), col_stride, col_off)
			} else {
				b.vertex_attrib_pointer(b, u32(col_loc), size, data_type_to_gl(attr.type), attr.normalized, col_stride, col_off)
			}
			b.vertex_attrib_divisor(b, u32(col_loc), attr.divisor)
		}
	}

	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, ebo_gl)
	if out_ebo_gl != nil {
		out_ebo_gl^ = ebo_gl
	}
	if out_const_count != nil {
		out_const_count^ = const_count
	}
	return true
}

@(private="package")
bind_scratch_vao_attributes :: proc(ctx: ^Context, prog_idx: int, attrs: []Attribute_Desc, elems: Elements_Handle) -> bool {
	if !validate_vao_attributes(ctx, prog_idx, attrs, elems, false) {
		return false
	}

	ebo_gl: u32 = 0
	if elems.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(elems))
		if !eok {
			return false
		}
		ebo_gl = el_res.gl_id
	}

	b := &ctx.backend
	bind_vao_cached(ctx, ctx.scratch_vao)

	new_mask: u32 = 0
	for attr in attrs {
		loc := attr.location
		if len(attr.name) > 0 && prog_idx >= 0 {
			loc = program_attrib_location(ctx, prog_idx, attr.name)
		}
		if loc < 0 {
			continue
		}

		bit := u32(1) << u32(loc)
		if c, has_const := attr.constant.?; has_const {
			new_mask &= ~bit
			b.vertex_attrib_4f(b, u32(loc), c[0], c[1], c[2], c[3])
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size
		cols := attr.matrix_cols > 1 ? attr.matrix_cols : i32(1)
		col_bytes := size * i32(data_type_size(attr.type))
		col_stride := attr.stride > 0 ? attr.stride : (cols > 1 ? col_bytes * cols : 0)
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		for col in i32(0) ..< cols {
			col_loc := loc + col
			col_off := attr.offset + uintptr(col) * uintptr(col_bytes)
			b.enable_vertex_attrib(b, u32(col_loc))
			if attr.integer {
				b.vertex_attrib_i_pointer(b, u32(col_loc), size, data_type_to_gl(attr.type), col_stride, col_off)
			} else {
				b.vertex_attrib_pointer(b, u32(col_loc), size, data_type_to_gl(attr.type), attr.normalized, col_stride, col_off)
			}
			b.vertex_attrib_divisor(b, u32(col_loc), attr.divisor)
			new_mask |= u32(1) << u32(col_loc)
		}
	}

	stale := ctx.scratch_attrib_mask & ~new_mask
	for loc in u32(0) ..< MAX_VERTEX_ATTRIBS {
		if (stale & (u32(1) << loc)) != 0 {
			b.disable_vertex_attrib(b, loc)
		}
	}
	ctx.scratch_attrib_mask = new_mask

	b.bind_buffer(b, GL_ARRAY_BUFFER, 0)
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, ebo_gl)
	return true
}

vao_create :: proc(ctx: ^Context, desc: VAO_Desc) -> (VAO_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "vao_create called while context is lost")
		return {}, false
	}
	if !validate_vao_attributes(ctx, -1, desc.attributes, desc.elements, true) {
		return {}, false
	}
	b := &ctx.backend
	gl_id := b.create_vao(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create VAO")
		return {}, false
	}

	res := VAO_Resource{
		gl_id       = gl_id,
		elements    = desc.elements,
		program_idx = -1,
		primitive   = desc.primitive,
		count       = desc.count,
		offset      = desc.offset,
		instances   = desc.instances,
	}
	if !configure_vao_attributes(ctx, gl_id, -1, desc.attributes, desc.elements, &res.bound_ebo_gl, &res.const_attribs, &res.const_attrib_count) {
		b.delete_vao(b, gl_id)
		return {}, false
	}

	res.attributes = clone_attributes(ctx, desc.attributes)
	replace_label(ctx, &res.label, desc.label)
	apply_object_label(ctx, GL_VERTEX_ARRAY, gl_id, res.label)
	handle := VAO_Handle(pool_alloc(&ctx.vaos, res))
	ctx.stats.vao_count += 1
	return handle, true
}

vao_update :: proc(ctx: ^Context, handle: VAO_Handle, desc: VAO_Desc) -> bool {
	res, ok := pool_get(&ctx.vaos, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "vao_update called with invalid VAO_Handle")
		return false
	}
	if !validate_vao_attributes(ctx, res.program_idx, desc.attributes, desc.elements, true) {
		return false
	}
	new_ebo_gl: u32 = 0
	new_consts: [MAX_VERTEX_ATTRIBS]Const_Attrib_Entry
	new_const_count := 0
	if !ctx.context_lost && res.gl_id != 0 {
		if !configure_vao_attributes(
			ctx,
			res.gl_id,
			res.program_idx,
			desc.attributes,
			desc.elements,
			&new_ebo_gl,
			&new_consts,
			&new_const_count,
			true,
		) {
			return false
		}
	}
	free_attributes(ctx, res.attributes)
	res.attributes = clone_attributes(ctx, desc.attributes)
	res.elements = desc.elements
	res.bound_ebo_gl = new_ebo_gl
	res.const_attribs = new_consts
	res.const_attrib_count = new_const_count
	res.primitive = desc.primitive
	res.count = desc.count
	res.offset = desc.offset
	res.instances = desc.instances
	if len(desc.label) > 0 {
		replace_label(ctx, &res.label, desc.label)
		if !ctx.context_lost && res.gl_id != 0 {
			apply_object_label(ctx, GL_VERTEX_ARRAY, res.gl_id, res.label)
		}
	}
	return true
}

@(private="package")
restore_vaos :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.vaos.slots {
		if !slot.alive || slot.item.is_internal {
			continue
		}
		gl_id := b.create_vao(b)
		slot.item.gl_id = gl_id
		slot.item.bound_ebo_gl = 0
		slot.item.const_attrib_count = 0
		if gl_id != 0 {
			apply_object_label(ctx, GL_VERTEX_ARRAY, gl_id, slot.item.label)
			if !configure_vao_attributes(
				ctx,
				gl_id,
				slot.item.program_idx,
				slot.item.attributes,
				slot.item.elements,
				&slot.item.bound_ebo_gl,
				&slot.item.const_attribs,
				&slot.item.const_attrib_count,
			) {
				report_warning(ctx, .Lifecycle, "failed to restore VAO attributes during context restore")
			}
		}
	}
}

vao_destroy :: proc(ctx: ^Context, handle: VAO_Handle) {
	if handle.id == 0 {
		return
	}
	res, ok := pool_free(&ctx.vaos, Handle(handle))
	if !ok {
		return
	}
	if ctx.current_vao == res.gl_id {
		ctx.current_vao = 0
	}
	if res.gl_id != 0 && !ctx.context_lost {
		ctx.backend.delete_vao(&ctx.backend, res.gl_id)
	}
	free_attributes(ctx, res.attributes)
	replace_label(ctx, &res.label, "")
	ctx.stats.vao_count -= 1
}
