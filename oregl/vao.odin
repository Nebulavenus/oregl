package oregl

VAO_Resource :: struct {
	gl_id:      u32,
	elements:   Elements_Handle,
	attributes: []Attribute_Desc,
	primitive:  Maybe(Primitive),
	count:      Maybe(i32),
	offset:     Maybe(i32),
	instances:  Maybe(i32),
	is_internal: bool,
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

configure_vao_attributes :: proc(ctx: ^Context, vao_gl: u32, prog_idx: int, attrs: []Attribute_Desc, elems: Elements_Handle) -> bool {
	b := &ctx.backend
	b.bind_vao(b, vao_gl)
	ctx.current_vao = vao_gl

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
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size > 0 ? attr.size : 4
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		b.enable_vertex_attrib(b, u32(loc))
		if attr.integer {
			b.vertex_attrib_i_pointer(b, u32(loc), size, data_type_to_gl(attr.type), attr.stride, attr.offset)
		} else {
			b.vertex_attrib_pointer(b, u32(loc), size, data_type_to_gl(attr.type), attr.normalized, attr.stride, attr.offset)
		}
		b.vertex_attrib_divisor(b, u32(loc), attr.divisor)
	}

	b.bind_buffer(b, GL_ARRAY_BUFFER, 0)

	if elems.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(elems))
		if !eok {
			return false
		}
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, el_res.gl_id)
	}

	b.bind_vao(b, ctx.empty_vao)
	ctx.current_vao = ctx.empty_vao
	return true
}

bind_scratch_vao_attributes :: proc(ctx: ^Context, prog_idx: int, attrs: []Attribute_Desc, elems: Elements_Handle) -> bool {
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
			if (ctx.scratch_attrib_mask & bit) != 0 {
				b.disable_vertex_attrib(b, u32(loc))
			}
			b.vertex_attrib_4f(b, u32(loc), c[0], c[1], c[2], c[3])
			continue
		}

		buf_res, bok := pool_get(&ctx.buffers, Handle(attr.buffer))
		if !bok {
			return false
		}

		size := attr.size > 0 ? attr.size : 4
		b.bind_buffer(b, GL_ARRAY_BUFFER, buf_res.gl_id)
		b.enable_vertex_attrib(b, u32(loc))
		if attr.integer {
			b.vertex_attrib_i_pointer(b, u32(loc), size, data_type_to_gl(attr.type), attr.stride, attr.offset)
		} else {
			b.vertex_attrib_pointer(b, u32(loc), size, data_type_to_gl(attr.type), attr.normalized, attr.stride, attr.offset)
		}
		b.vertex_attrib_divisor(b, u32(loc), attr.divisor)
		new_mask |= bit
	}

	stale := ctx.scratch_attrib_mask & ~new_mask
	for loc in u32(0) ..< MAX_VERTEX_ATTRIBS {
		if (stale & (u32(1) << loc)) != 0 {
			b.disable_vertex_attrib(b, loc)
		}
	}
	ctx.scratch_attrib_mask = new_mask

	b.bind_buffer(b, GL_ARRAY_BUFFER, 0)

	if elems.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(elems))
		if !eok {
			return false
		}
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, el_res.gl_id)
	} else {
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
	}

	return true
}

vao_create :: proc(ctx: ^Context, desc: VAO_Desc) -> (VAO_Handle, bool) {
	b := &ctx.backend
	gl_id := b.create_vao(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create VAO")
		return {}, false
	}

	if !configure_vao_attributes(ctx, gl_id, -1, desc.attributes, desc.elements) {
		b.delete_vao(b, gl_id)
		set_error(ctx, "invalid buffer or elements in VAO")
		return {}, false
	}

	res := VAO_Resource{
		gl_id      = gl_id,
		elements   = desc.elements,
		attributes = clone_attributes(ctx, desc.attributes),
		primitive  = desc.primitive,
		count      = desc.count,
		offset     = desc.offset,
		instances  = desc.instances,
	}
	handle := VAO_Handle(pool_alloc(&ctx.vaos, res))
	ctx.stats.vao_count += 1
	return handle, true
}

restore_vaos :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.vaos.slots {
		if !slot.alive || slot.item.is_internal {
			continue
		}
		gl_id := b.create_vao(b)
		slot.item.gl_id = gl_id
		if gl_id != 0 {
			configure_vao_attributes(ctx, gl_id, -1, slot.item.attributes, slot.item.elements)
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
