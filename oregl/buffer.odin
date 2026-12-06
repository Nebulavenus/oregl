package oregl

import "core:slice"

Buffer_Resource :: struct {
	gl_id:      u32,
	target:     Buffer_Target,
	usage:      Buffer_Usage,
	size:       int,
	persistent: bool,
	cpu_data:   []byte,
	label:      string,
}

Buffer_Desc :: struct {
	target:     Buffer_Target,
	usage:      Buffer_Usage,
	size:       int,
	data:       []byte,
	persistent: bool,
	label:      string,
}

Elements_Resource :: struct {
	gl_id:      u32,
	usage:      Buffer_Usage,
	index_type: Index_Type,
	primitive:  Primitive,
	count:      i32,
	size:       int,
	persistent: bool,
	cpu_data:   []byte,
	label:      string,
}

Elements_Desc :: struct {
	usage:      Buffer_Usage,
	index_type: Index_Type,
	primitive:  Primitive,
	count:      i32,
	data:       []byte,
	persistent: bool,
	label:      string,
}

Transient_Buffer :: struct {
	buffer:          Buffer_Handle,
	target:          Buffer_Target,
	capacity:        int,
	offset:          int,
	last_reset_tick: u64,
}

@(private="package")
guard_element_array_vao :: proc(ctx: ^Context, gl_target: GL_Enum) {
	if gl_target == GL_ELEMENT_ARRAY_BUFFER && ctx.empty_vao != 0 {
		bind_vao_cached(ctx, ctx.empty_vao)
	}
}

buffer_create :: proc(ctx: ^Context, desc: Buffer_Desc) -> (Buffer_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "buffer_create called while context is lost")
		return {}, false
	}
	if desc.size < 0 {
		report_misuse(ctx, .Resource, "buffer_create size must be non-negative")
		return {}, false
	}
	if desc.size > 0 && len(desc.data) > desc.size {
		report_misuse(ctx, .Resource, "buffer_create data length exceeds explicit desc.size")
		return {}, false
	}

	b := &ctx.backend
	gl_id := b.create_buffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create GL buffer")
		return {}, false
	}

	byte_size := max(len(desc.data), desc.size)

	gl_target := buffer_target_to_gl(desc.target)
	gl_usage := buffer_usage_to_gl(desc.usage)

	guard_element_array_vao(ctx, gl_target)
	b.bind_buffer(b, gl_target, gl_id)
	if len(desc.data) > 0 && len(desc.data) == byte_size {
		b.buffer_data(b, gl_target, byte_size, raw_data(desc.data), gl_usage)
	} else {
		b.buffer_data(b, gl_target, byte_size, nil, gl_usage)
		if len(desc.data) > 0 {
			b.buffer_sub_data(b, gl_target, 0, len(desc.data), raw_data(desc.data))
		}
	}
	b.bind_buffer(b, gl_target, 0)
	apply_object_label(ctx, GL_BUFFER, gl_id, desc.label)

	cpu_copy: []byte
	if desc.persistent && byte_size > 0 {
		cpu_copy = make([]byte, byte_size, ctx.allocator)
		if len(desc.data) > 0 {
			copy(cpu_copy[:len(desc.data)], desc.data)
		}
	}

	res := Buffer_Resource{
		gl_id      = gl_id,
		target     = desc.target,
		usage      = desc.usage,
		size       = byte_size,
		persistent = desc.persistent,
		cpu_data   = cpu_copy,
	}
	replace_label(ctx, &res.label, desc.label)
	h := Buffer_Handle(pool_alloc(&ctx.buffers, res))
	ctx.stats.buffer_count += 1
	ctx.stats.buffer_bytes += byte_size
	return h, true
}

buffer_create_slice :: proc(
	ctx: ^Context,
	data: []$T,
	target: Buffer_Target = .Array,
	usage: Buffer_Usage = .Static_Draw,
	persistent: bool = false,
	label: string = "",
) -> (Buffer_Handle, bool) {
	return buffer_create(ctx, Buffer_Desc{
		target     = target,
		usage      = usage,
		data       = slice.to_bytes(data),
		persistent = persistent,
		label      = label,
	})
}

buffer_create_value :: proc(
	ctx: ^Context,
	data: ^$T,
	target: Buffer_Target = .Uniform,
	usage: Buffer_Usage = .Dynamic_Draw,
	persistent: bool = false,
	label: string = "",
) -> (Buffer_Handle, bool) {
	if data == nil {
		report_misuse(ctx, .Resource, "buffer_create_value called with nil pointer")
		return {}, false
	}
	return buffer_create(ctx, Buffer_Desc{
		target     = target,
		usage      = usage,
		data       = slice.bytes_from_ptr(data, size_of(T)),
		persistent = persistent,
		label      = label,
	})
}

buffer_update :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, usage: Maybe(Buffer_Usage) = nil) -> bool {
	if ctx.context_lost {
		set_error(ctx, "buffer_update called while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "buffer_update called with invalid Buffer_Handle")
		return false
	}
	if u, has_u := usage.?; has_u {
		res.usage = u
	}

	b := &ctx.backend
	gl_target := buffer_target_to_gl(res.target)
	gl_usage := buffer_usage_to_gl(res.usage)
	guard_element_array_vao(ctx, gl_target)
	b.bind_buffer(b, gl_target, res.gl_id)
	b.buffer_data(b, gl_target, len(data), len(data) > 0 ? raw_data(data) : nil, gl_usage)
	b.bind_buffer(b, gl_target, 0)

	ctx.stats.buffer_bytes += len(data) - res.size
	res.size = len(data)
	if res.persistent {
		if len(res.cpu_data) > 0 {
			delete(res.cpu_data, ctx.allocator)
			res.cpu_data = nil
		}
		if len(data) > 0 {
			res.cpu_data = make([]byte, len(data), ctx.allocator)
			copy(res.cpu_data, data)
		}
	}
	return true
}

buffer_update_slice :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, usage: Maybe(Buffer_Usage) = nil) -> bool {
	return buffer_update(ctx, handle, slice.to_bytes(data), usage)
}

buffer_subdata :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, byte_offset: uintptr = 0) -> bool {
	if ctx.context_lost {
		set_error(ctx, "buffer_subdata called while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "buffer_subdata called with invalid Buffer_Handle")
		return false
	}
	off := int(byte_offset)
	if off < 0 || off > res.size || len(data) > res.size - off {
		report_misuse(ctx, .Resource, "buffer_subdata exceeds buffer size")
		return false
	}
	if len(data) == 0 {
		return true
	}

	b := &ctx.backend
	gl_target := buffer_target_to_gl(res.target)
	guard_element_array_vao(ctx, gl_target)
	b.bind_buffer(b, gl_target, res.gl_id)
	b.buffer_sub_data(b, gl_target, byte_offset, len(data), raw_data(data))
	b.bind_buffer(b, gl_target, 0)
	if res.persistent && len(res.cpu_data) >= off + len(data) {
		copy(res.cpu_data[off:off + len(data)], data)
	}
	return true
}

buffer_subdata_slice :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, byte_offset: uintptr = 0) -> bool {
	return buffer_subdata(ctx, handle, slice.to_bytes(data), byte_offset)
}

buffer_subdata_value :: proc(ctx: ^Context, handle: Buffer_Handle, data: ^$T, byte_offset: uintptr = 0) -> bool {
	if data == nil {
		report_misuse(ctx, .Resource, "buffer_subdata_value called with nil pointer")
		return false
	}
	return buffer_subdata(ctx, handle, slice.bytes_from_ptr(data, size_of(T)), byte_offset)
}

buffer_copy :: proc(ctx: ^Context, src, dst: Buffer_Handle, src_offset, dst_offset, size: int) -> bool {
	if ctx.context_lost {
		set_error(ctx, "buffer_copy called while context is lost")
		return false
	}
	src_res, ok1 := pool_get(&ctx.buffers, Handle(src))
	dst_res, ok2 := pool_get(&ctx.buffers, Handle(dst))
	if !ok1 || !ok2 {
		report_misuse(ctx, .Resource, "buffer_copy called with invalid Buffer_Handle")
		return false
	}
	if src_offset < 0 || dst_offset < 0 || size < 0 ||
	   src_offset > src_res.size || dst_offset > dst_res.size ||
	   size > src_res.size - src_offset || size > dst_res.size - dst_offset {
		report_misuse(ctx, .Resource, "buffer_copy range out of bounds")
		return false
	}
	if size == 0 {
		return true
	}
	if src == dst && src_offset < dst_offset + size && dst_offset < src_offset + size {
		report_misuse(ctx, .Resource, "buffer_copy overlapping self-copy range is invalid in OpenGL/WebGL2")
		return false
	}

	if ctx.limits.is_webgl2 && (src_res.target == .Element_Array || dst_res.target == .Element_Array) {
		tmp := make([]byte, size, ctx.allocator)
		defer delete(tmp, ctx.allocator)
		if !buffer_read(ctx, src, tmp, src_offset) {
			return false
		}
		return buffer_subdata(ctx, dst, tmp, uintptr(dst_offset))
	}

	b := &ctx.backend
	b.bind_buffer(b, GL_COPY_READ_BUFFER, src_res.gl_id)
	b.bind_buffer(b, GL_COPY_WRITE_BUFFER, dst_res.gl_id)
	b.copy_buffer_sub_data(b, GL_COPY_READ_BUFFER, GL_COPY_WRITE_BUFFER, src_offset, dst_offset, size)
	b.bind_buffer(b, GL_COPY_READ_BUFFER, 0)
	b.bind_buffer(b, GL_COPY_WRITE_BUFFER, 0)

	if dst_res.persistent && len(dst_res.cpu_data) >= dst_offset + size {
		if src_res.persistent && len(src_res.cpu_data) >= src_offset + size {
			copy(dst_res.cpu_data[dst_offset:dst_offset + size], src_res.cpu_data[src_offset:src_offset + size])
		} else {
			if !buffer_read(ctx, dst, dst_res.cpu_data[dst_offset:dst_offset + size], dst_offset) {
				return false
			}
		}
	}
	return true
}

buffer_read :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []byte, src_offset: int = 0) -> bool {
	if ctx.context_lost {
		set_error(ctx, "buffer_read called while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "buffer_read called with invalid Buffer_Handle")
		return false
	}
	if src_offset < 0 || src_offset > res.size || len(dst) > res.size - src_offset {
		report_misuse(ctx, .Resource, "buffer_read range out of bounds")
		return false
	}
	if len(dst) == 0 {
		return true
	}
	b := &ctx.backend
	read_target: GL_Enum
	switch res.target {
	case .Element_Array:
		read_target = GL_ELEMENT_ARRAY_BUFFER
	case .Pixel_Pack:
		read_target = GL_PIXEL_PACK_BUFFER
	case .Array, .Uniform, .Copy_Read, .Copy_Write, .Pixel_Unpack, .Transform_Feedback:
		read_target = GL_COPY_READ_BUFFER
	}
	guard_element_array_vao(ctx, read_target)
	b.bind_buffer(b, read_target, res.gl_id)
	b.get_buffer_sub_data(b, read_target, src_offset, dst)
	b.bind_buffer(b, read_target, 0)
	return true
}

buffer_read_slice :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []$T, src_offset: int = 0) -> bool {
	return buffer_read(ctx, handle, slice.to_bytes(dst), src_offset)
}

buffer_size :: proc(ctx: ^Context, handle: Buffer_Handle) -> int {
	if res, ok := pool_get(&ctx.buffers, Handle(handle)); ok {
		return res.size
	}
	return 0
}

buffer_usage :: proc(ctx: ^Context, handle: Buffer_Handle) -> Buffer_Usage {
	if res, ok := pool_get(&ctx.buffers, Handle(handle)); ok {
		return res.usage
	}
	return .Static_Draw
}

buffer_destroy :: proc(ctx: ^Context, handle: Buffer_Handle) {
	if handle.id == 0 {
		return
	}
	res, ok := pool_free(&ctx.buffers, Handle(handle))
	if !ok {
		return
	}
	if res.gl_id != 0 && !ctx.context_lost {
		ctx.backend.delete_buffer(&ctx.backend, res.gl_id)
	}
	if len(res.cpu_data) > 0 {
		delete(res.cpu_data, ctx.allocator)
	}
	replace_label(ctx, &res.label, "")
	ctx.stats.buffer_count -= 1
	ctx.stats.buffer_bytes -= res.size
}

elements_create :: proc(ctx: ^Context, desc: Elements_Desc) -> (Elements_Handle, bool) {
	if ctx.context_lost {
		set_error(ctx, "elements_create called while context is lost")
		return {}, false
	}
	if desc.count < 0 {
		report_misuse(ctx, .Resource, "elements_create count must be non-negative")
		return {}, false
	}
	elem_size := index_type_size(desc.index_type)
	if len(desc.data) % elem_size != 0 {
		report_misuse(ctx, .Resource, "elements_create data byte length must be a multiple of index_type size")
		return {}, false
	}
	if desc.count > 0 && len(desc.data) > int(desc.count) * elem_size {
		report_misuse(ctx, .Resource, "elements_create data exceeds count * index_type size")
		return {}, false
	}

	b := &ctx.backend
	gl_id := b.create_buffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create elements buffer")
		return {}, false
	}

	count := desc.count
	if count == 0 && len(desc.data) > 0 {
		count = i32(len(desc.data) / elem_size)
	}
	byte_size := max(len(desc.data), int(count) * elem_size)

	guard_element_array_vao(ctx, GL_ELEMENT_ARRAY_BUFFER)
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, gl_id)
	if len(desc.data) > 0 && len(desc.data) == byte_size {
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_size, raw_data(desc.data), buffer_usage_to_gl(desc.usage))
	} else {
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_size, nil, buffer_usage_to_gl(desc.usage))
		if len(desc.data) > 0 {
			b.buffer_sub_data(b, GL_ELEMENT_ARRAY_BUFFER, 0, len(desc.data), raw_data(desc.data))
		}
	}
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
	apply_object_label(ctx, GL_BUFFER, gl_id, desc.label)

	cpu_copy: []byte
	if desc.persistent && byte_size > 0 {
		cpu_copy = make([]byte, byte_size, ctx.allocator)
		if len(desc.data) > 0 {
			copy(cpu_copy[:len(desc.data)], desc.data)
		}
	}

	res := Elements_Resource{
		gl_id      = gl_id,
		usage      = desc.usage,
		index_type = desc.index_type,
		primitive  = desc.primitive,
		count      = count,
		size       = byte_size,
		persistent = desc.persistent,
		cpu_data   = cpu_copy,
	}
	replace_label(ctx, &res.label, desc.label)
	h := Elements_Handle(pool_alloc(&ctx.elements, res))
	ctx.stats.elements_count += 1
	ctx.stats.buffer_bytes += byte_size
	return h, true
}

elements_create_u8 :: proc(ctx: ^Context, indices: []u8, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool) {
	return elements_create(ctx, Elements_Desc{
		usage      = usage,
		index_type = .U8,
		primitive  = primitive,
		count      = i32(len(indices)),
		data       = indices,
		persistent = persistent,
		label      = label,
	})
}

elements_create_u16 :: proc(ctx: ^Context, indices: []u16, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool) {
	return elements_create(ctx, Elements_Desc{
		usage      = usage,
		index_type = .U16,
		primitive  = primitive,
		count      = i32(len(indices)),
		data       = slice.to_bytes(indices),
		persistent = persistent,
		label      = label,
	})
}

elements_create_u32 :: proc(ctx: ^Context, indices: []u32, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw, persistent: bool = false, label: string = "") -> (Elements_Handle, bool) {
	return elements_create(ctx, Elements_Desc{
		usage      = usage,
		index_type = .U32,
		primitive  = primitive,
		count      = i32(len(indices)),
		data       = slice.to_bytes(indices),
		persistent = persistent,
		label      = label,
	})
}

elements_update :: proc(
	ctx: ^Context,
	handle: Elements_Handle,
	data: []byte,
	count: i32 = -1,
	primitive: Maybe(Primitive) = nil,
	usage: Maybe(Buffer_Usage) = nil,
) -> bool {
	if ctx.context_lost {
		set_error(ctx, "elements_update called while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "elements_update called with invalid Elements_Handle")
		return false
	}
	if count < -1 {
		report_misuse(ctx, .Resource, "elements_update count must be >= -1")
		return false
	}
	elem_size := index_type_size(res.index_type)
	if len(data) % elem_size != 0 {
		report_misuse(ctx, .Resource, "elements_update data byte length must be a multiple of index_type size")
		return false
	}
	if count > 0 && len(data) > int(count) * elem_size {
		report_misuse(ctx, .Resource, "elements_update data exceeds count * index_type size")
		return false
	}
	if p, has_p := primitive.?; has_p {
		res.primitive = p
	}
	if u, has_u := usage.?; has_u {
		res.usage = u
	}

	new_count := count
	if new_count == -1 {
		new_count = i32(len(data) / elem_size)
	}
	byte_size := max(len(data), int(new_count) * elem_size)

	b := &ctx.backend
	guard_element_array_vao(ctx, GL_ELEMENT_ARRAY_BUFFER)
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, res.gl_id)
	if len(data) > 0 && len(data) == byte_size {
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_size, raw_data(data), buffer_usage_to_gl(res.usage))
	} else {
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_size, nil, buffer_usage_to_gl(res.usage))
		if len(data) > 0 {
			b.buffer_sub_data(b, GL_ELEMENT_ARRAY_BUFFER, 0, len(data), raw_data(data))
		}
	}
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)

	ctx.stats.buffer_bytes += byte_size - res.size
	res.size = byte_size
	res.count = new_count
	if res.persistent {
		if len(res.cpu_data) > 0 {
			delete(res.cpu_data, ctx.allocator)
			res.cpu_data = nil
		}
		if byte_size > 0 {
			res.cpu_data = make([]byte, byte_size, ctx.allocator)
			if len(data) > 0 {
				copy(res.cpu_data[:len(data)], data)
			}
		}
	}
	return true
}

elements_update_slice :: proc(
	ctx: ^Context,
	handle: Elements_Handle,
	indices: []$T,
	primitive: Maybe(Primitive) = nil,
	usage: Maybe(Buffer_Usage) = nil,
) -> bool {
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "elements_update_slice called with invalid Elements_Handle")
		return false
	}
	if size_of(T) != index_type_size(res.index_type) {
		report_misuse(ctx, .Resource, "elements_update_slice element type size does not match Elements_Handle index_type")
		return false
	}
	return elements_update(ctx, handle, slice.to_bytes(indices), i32(len(indices)), primitive, usage)
}

elements_subdata :: proc(ctx: ^Context, handle: Elements_Handle, data: []byte, byte_offset: uintptr = 0) -> bool {
	if ctx.context_lost {
		set_error(ctx, "elements_subdata called while context is lost")
		return false
	}
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "elements_subdata called with invalid Elements_Handle")
		return false
	}
	elem_size := index_type_size(res.index_type)
	off := int(byte_offset)
	if off < 0 || off > res.size || len(data) > res.size - off {
		report_misuse(ctx, .Resource, "elements_subdata exceeds buffer size")
		return false
	}
	if off % elem_size != 0 || len(data) % elem_size != 0 {
		report_misuse(ctx, .Resource, "elements_subdata offset and data length must be aligned to index_type size")
		return false
	}
	if len(data) == 0 {
		return true
	}
	b := &ctx.backend
	guard_element_array_vao(ctx, GL_ELEMENT_ARRAY_BUFFER)
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, res.gl_id)
	b.buffer_sub_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_offset, len(data), raw_data(data))
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
	if res.persistent && len(res.cpu_data) >= off + len(data) {
		copy(res.cpu_data[off:off + len(data)], data)
	}
	return true
}

elements_subdata_slice :: proc(ctx: ^Context, handle: Elements_Handle, indices: []$T, byte_offset: uintptr = 0) -> bool {
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		report_misuse(ctx, .Resource, "elements_subdata_slice called with invalid Elements_Handle")
		return false
	}
	if size_of(T) != index_type_size(res.index_type) {
		report_misuse(ctx, .Resource, "elements_subdata_slice element type size does not match Elements_Handle index_type")
		return false
	}
	return elements_subdata(ctx, handle, slice.to_bytes(indices), byte_offset)
}

elements_count :: proc(ctx: ^Context, handle: Elements_Handle) -> i32 {
	if res, ok := pool_get(&ctx.elements, Handle(handle)); ok {
		return res.count
	}
	return 0
}

elements_size :: proc(ctx: ^Context, handle: Elements_Handle) -> int {
	if res, ok := pool_get(&ctx.elements, Handle(handle)); ok {
		return res.size
	}
	return 0
}

elements_destroy :: proc(ctx: ^Context, handle: Elements_Handle) {
	if handle.id == 0 {
		return
	}
	res, ok := pool_free(&ctx.elements, Handle(handle))
	if !ok {
		return
	}
	if res.gl_id != 0 {
		for &vslot in ctx.vaos.slots {
			if vslot.alive && vslot.item.bound_ebo_gl == res.gl_id {
				vslot.item.bound_ebo_gl = 0
			}
		}
		if !ctx.context_lost {
			ctx.backend.delete_buffer(&ctx.backend, res.gl_id)
		}
	}
	if len(res.cpu_data) > 0 {
		delete(res.cpu_data, ctx.allocator)
	}
	replace_label(ctx, &res.label, "")
	ctx.stats.elements_count -= 1
	ctx.stats.buffer_bytes -= res.size
}

transient_buffer_create :: proc(ctx: ^Context, capacity_bytes: int, target: Buffer_Target = .Array) -> (Transient_Buffer, bool) {
	if capacity_bytes <= 0 {
		report_misuse(ctx, .Resource, "transient_buffer_create requires positive capacity_bytes")
		return {}, false
	}
	buf, ok := buffer_create(ctx, Buffer_Desc{
		target = target,
		usage  = .Stream_Draw,
		size   = capacity_bytes,
	})
	if !ok {
		return {}, false
	}
	return Transient_Buffer{
		buffer          = buf,
		target          = target,
		capacity        = capacity_bytes,
		offset          = 0,
		last_reset_tick = ctx.tick,
	}, true
}

transient_alloc :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []byte, align: int = 16) -> (Buffer_Handle, uintptr, bool) {
	if tb == nil || tb.buffer.id == 0 {
		report_misuse(ctx, .Resource, "transient_alloc called on uninitialized Transient_Buffer")
		return {}, 0, false
	}
	if len(data) == 0 {
		report_misuse(ctx, .Resource, "transient_alloc requires non-empty data")
		return {}, 0, false
	}
	if align <= 0 {
		report_misuse(ctx, .Resource, "transient_alloc align must be positive")
		return {}, 0, false
	}
	if tb.offset > 0 && ctx.tick > 0 && tb.last_reset_tick != ctx.tick {
		report_warning(ctx, .Resource, "transient_alloc used across frames without calling transient_reset")
	}
	a := align
	if tb.target == .Uniform {
		ubo_align := int(ctx.limits.uniform_buffer_offset_alignment)
		if ubo_align > a {
			a = ubo_align
		}
	}
	rem := tb.offset % a
	pad := rem == 0 ? 0 : (a - rem)
	if pad > tb.capacity - tb.offset {
		report_misuse(ctx, .Resource, "transient_buffer capacity exceeded")
		return {}, 0, false
	}
	aligned_off := tb.offset + pad
	if len(data) > tb.capacity - aligned_off {
		report_misuse(ctx, .Resource, "transient_buffer capacity exceeded")
		return {}, 0, false
	}
	if !buffer_subdata(ctx, tb.buffer, data, uintptr(aligned_off)) {
		return {}, 0, false
	}
	tb.offset = aligned_off + len(data)
	return tb.buffer, uintptr(aligned_off), true
}

transient_alloc_slice :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []$T, align: int = 16) -> (Buffer_Handle, uintptr, bool) {
	return transient_alloc(ctx, tb, slice.to_bytes(data), align)
}

transient_alloc_ubo_bytes :: proc(
	ctx: ^Context,
	tb: ^Transient_Buffer,
	block_name: string,
	data: []byte,
) -> (UBO_Binding, bool) {
	if tb == nil || tb.buffer.id == 0 {
		report_misuse(ctx, .Resource, "transient_alloc_ubo called on uninitialized Transient_Buffer")
		return {}, false
	}
	if tb.target != .Uniform {
		report_misuse(ctx, .Resource, "transient_alloc_ubo requires a Transient_Buffer created with target = .Uniform")
		return {}, false
	}
	if len(block_name) == 0 {
		report_misuse(ctx, .Resource, "transient_alloc_ubo requires a non-empty block_name")
		return {}, false
	}
	if len(data) == 0 {
		report_misuse(ctx, .Resource, "transient_alloc_ubo requires non-empty data")
		return {}, false
	}
	align := max(16, int(ctx.limits.uniform_buffer_offset_alignment))
	buf, off, ok := transient_alloc(ctx, tb, data, align)
	if !ok {
		return {}, false
	}
	return UBO_Binding{
		block_name = block_name,
		buffer     = buf,
		offset     = int(off),
		size       = len(data),
	}, true
}

transient_alloc_ubo :: proc(
	ctx: ^Context,
	tb: ^Transient_Buffer,
	block_name: string,
	data: ^$T,
) -> (UBO_Binding, bool) {
	if data == nil || size_of(T) == 0 {
		report_misuse(ctx, .Resource, "transient_alloc_ubo requires a non-nil pointer to a non-zero-sized struct")
		return {}, false
	}
	return transient_alloc_ubo_bytes(ctx, tb, block_name, slice.bytes_from_ptr(data, size_of(T)))
}

transient_reset :: proc(ctx: ^Context, tb: ^Transient_Buffer) {
	if tb == nil || tb.buffer.id == 0 {
		return
	}
	res, ok := pool_get(&ctx.buffers, Handle(tb.buffer))
	if !ok {
		report_misuse(ctx, .Resource, "transient_reset called with destroyed underlying buffer")
		tb.offset = 0
		return
	}
	if !ctx.context_lost {
		b := &ctx.backend
		gl_target := buffer_target_to_gl(res.target)
		guard_element_array_vao(ctx, gl_target)
		b.bind_buffer(b, gl_target, res.gl_id)
		b.buffer_data(b, gl_target, tb.capacity, nil, GL_STREAM_DRAW)
		b.bind_buffer(b, gl_target, 0)
	}
	ctx.stats.buffer_bytes += tb.capacity - res.size
	res.size = tb.capacity
	res.usage = .Stream_Draw
	tb.offset = 0
	tb.last_reset_tick = ctx.tick
}

transient_destroy :: proc(ctx: ^Context, tb: ^Transient_Buffer) {
	if tb == nil {
		return
	}
	if tb.buffer.id != 0 {
		buffer_destroy(ctx, tb.buffer)
	}
	tb^ = {}
}

@(private="package")
restore_buffers_and_elements :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.buffers.slots {
		if !slot.alive {
			continue
		}
		buf := &slot.item
		gl_id := b.create_buffer(b)
		buf.gl_id = gl_id
		if gl_id == 0 {
			continue
		}
		gl_target := buffer_target_to_gl(buf.target)
		gl_usage := buffer_usage_to_gl(buf.usage)
		guard_element_array_vao(ctx, gl_target)
		b.bind_buffer(b, gl_target, gl_id)
		data_ptr := (buf.persistent && len(buf.cpu_data) > 0) ? raw_data(buf.cpu_data) : nil
		b.buffer_data(b, gl_target, buf.size, data_ptr, gl_usage)
		b.bind_buffer(b, gl_target, 0)
		apply_object_label(ctx, GL_BUFFER, gl_id, buf.label)
	}

	for &slot in ctx.elements.slots {
		if !slot.alive {
			continue
		}
		el := &slot.item
		gl_id := b.create_buffer(b)
		el.gl_id = gl_id
		if gl_id == 0 {
			continue
		}
		guard_element_array_vao(ctx, GL_ELEMENT_ARRAY_BUFFER)
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, gl_id)
		data_ptr := (el.persistent && len(el.cpu_data) > 0) ? raw_data(el.cpu_data) : nil
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, el.size, data_ptr, buffer_usage_to_gl(el.usage))
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
		apply_object_label(ctx, GL_BUFFER, gl_id, el.label)
	}
}
