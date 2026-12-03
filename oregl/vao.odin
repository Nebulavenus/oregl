package oregl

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
}

VAO_Desc :: struct {
	attributes: []Attribute_Desc,
	elements:   Elements_Handle,
	primitive:  Maybe(Primitive),
	count:      Maybe(i32),
	offset:     Maybe(i32),
	instances:  Maybe(i32),
}

bind_vao_cached :: proc(ctx: ^Context, gl_id: u32) {
	if ctx.current_vao != gl_id {
		ctx.backend.bind_vao(&ctx.backend, gl_id)
		ctx.current_vao = gl_id
		ctx.stats.state_changes += 1
	}
}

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
	for attr in attrs {
		if _, has_const := attr.constant.?; has_const {
			continue
		}
		loc := attr.location
		if len(attr.name) > 0 && prog_idx >= 0 {
			loc = program_attrib_location(ctx, prog_idx, attr.name)
		}
		if loc < 0 {
			continue
		}
		if _, bok := pool_get(&ctx.buffers, Handle(attr.buffer)); !bok {
			return false
		}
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
			if out_consts != nil {
				updated := false
				for ci in 0 ..< const_count {
					if out_consts[ci].loc == u32(loc) {
						out_consts[ci].value = c
						updated = true
						break
					}
				}
				if !updated && const_count < MAX_VERTEX_ATTRIBS {
					out_consts[const_count] = Const_Attrib_Entry{loc = u32(loc), value = c}
					const_count += 1
				}
			}
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size > 0 ? attr.size : 4
		cols := attr.matrix_cols > 1 ? min(attr.matrix_cols, i32(4)) : i32(1)
		col_bytes := size * i32(data_type_size(attr.type))
		col_stride := attr.stride > 0 ? attr.stride : (cols > 1 ? col_bytes * cols : 0)
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		for col in i32(0) ..< cols {
			col_loc := loc + col
			if col_loc < 0 || col_loc >= MAX_VERTEX_ATTRIBS {
				continue
			}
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

bind_scratch_vao_attributes :: proc(ctx: ^Context, prog_idx: int, attrs: []Attribute_Desc, elems: Elements_Handle) -> bool {
	for attr in attrs {
		if _, has_const := attr.constant.?; has_const {
			continue
		}
		loc := attr.location
		if len(attr.name) > 0 && prog_idx >= 0 {
			loc = program_attrib_location(ctx, prog_idx, attr.name)
		}
		if loc < 0 || loc >= MAX_VERTEX_ATTRIBS {
			continue
		}
		if _, bok := pool_get(&ctx.buffers, Handle(attr.buffer)); !bok {
			return false
		}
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
		if loc < 0 || loc >= MAX_VERTEX_ATTRIBS {
			continue
		}

		bit := u32(1) << u32(loc)
		if c, has_const := attr.constant.?; has_const {
			if ((ctx.scratch_attrib_mask | new_mask) & bit) != 0 {
				b.disable_vertex_attrib(b, u32(loc))
			}
			new_mask &= ~bit
			b.vertex_attrib_4f(b, u32(loc), c[0], c[1], c[2], c[3])
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size > 0 ? attr.size : 4
		cols := attr.matrix_cols > 1 ? min(attr.matrix_cols, i32(4)) : i32(1)
		col_bytes := size * i32(data_type_size(attr.type))
		col_stride := attr.stride > 0 ? attr.stride : (cols > 1 ? col_bytes * cols : 0)
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		for col in i32(0) ..< cols {
			col_loc := loc + col
			if col_loc < 0 || col_loc >= MAX_VERTEX_ATTRIBS {
				continue
			}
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
		set_error(ctx, "invalid buffer or elements in VAO")
		return {}, false
	}

	res.attributes = clone_attributes(ctx, desc.attributes)
	handle := VAO_Handle(pool_alloc(&ctx.vaos, res))
	ctx.stats.vao_count += 1
	return handle, true
}

vao_update :: proc(ctx: ^Context, handle: VAO_Handle, desc: VAO_Desc) -> bool {
	res, ok := pool_get(&ctx.vaos, Handle(handle))
	if !ok {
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
			set_error(ctx, "invalid buffer or elements in vao_update")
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
	return true
}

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
			configure_vao_attributes(
				ctx,
				gl_id,
				slot.item.program_idx,
				slot.item.attributes,
				slot.item.elements,
				&slot.item.bound_ebo_gl,
				&slot.item.const_attribs,
				&slot.item.const_attrib_count,
			)
		}
	}
}

vao_destroy :: proc(ctx: ^Context, handle: VAO_Handle) {
	res, ok := pool_free(&ctx.vaos, Handle(handle))
	if !ok {
		return
	}
	if ctx.current_vao == res.gl_id {
		ctx.current_vao = 0
	}
	if res.gl_id != 0 {
		ctx.backend.delete_vao(&ctx.backend, res.gl_id)
	}
	free_attributes(ctx, res.attributes)
	ctx.stats.vao_count -= 1
}
