package oregl

import "core:slice"

Buffer_Resource :: struct {
	gl_id:      u32,
	target:     Buffer_Target,
	usage:      Buffer_Usage,
	size:       int,
	persistent: bool,
	cpu_data:   []byte,
}

Buffer_Desc :: struct {
	target:     Buffer_Target,
	usage:      Buffer_Usage,
	size:       int,
	data:       []byte,
	persistent: bool,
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
}

Elements_Desc :: struct {
	usage:      Buffer_Usage,
	index_type: Index_Type,
	primitive:  Primitive,
	count:      i32,
	data:       []byte,
	persistent: bool,
}

Transient_Buffer :: struct {
	buffer:   Buffer_Handle,
	target:   Buffer_Target,
	capacity: int,
	offset:   int,
}

buffer_create :: proc(ctx: ^Context, desc: Buffer_Desc) -> (Buffer_Handle, bool) {
	b := &ctx.backend
	gl_id := b.create_buffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create GL buffer")
		return {}, false
	}

	byte_size := len(desc.data)
	if desc.size > byte_size {
		byte_size = desc.size
	}

	gl_target := buffer_target_to_gl(desc.target)
	gl_usage := buffer_usage_to_gl(desc.usage)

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
) -> (Buffer_Handle, bool) {
	return buffer_create(ctx, Buffer_Desc{
		target = target,
		usage  = usage,
		data   = slice.to_bytes(data),
	})
}

buffer_update :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, usage: Maybe(Buffer_Usage) = nil) -> bool {
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		return false
	}
	if u, has_u := usage.?; has_u {
		res.usage = u
	}

	b := &ctx.backend
	gl_target := buffer_target_to_gl(res.target)
	gl_usage := buffer_usage_to_gl(res.usage)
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

buffer_subdata :: proc(ctx: ^Context, handle: Buffer_Handle, data: []byte, byte_offset: uintptr = 0) -> bool {
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		return false
	}
	if int(byte_offset) + len(data) > res.size {
		set_error(ctx, "buffer_subdata exceeds buffer size")
		return false
	}
	if len(data) == 0 {
		return true
	}

	b := &ctx.backend
	gl_target := buffer_target_to_gl(res.target)
	b.bind_buffer(b, gl_target, res.gl_id)
	b.buffer_sub_data(b, gl_target, byte_offset, len(data), raw_data(data))
	b.bind_buffer(b, gl_target, 0)
	if res.persistent && len(res.cpu_data) >= int(byte_offset) + len(data) {
		copy(res.cpu_data[int(byte_offset):int(byte_offset) + len(data)], data)
	}
	return true
}

buffer_subdata_slice :: proc(ctx: ^Context, handle: Buffer_Handle, data: []$T, byte_offset: uintptr = 0) -> bool {
	return buffer_subdata(ctx, handle, slice.to_bytes(data), byte_offset)
}

buffer_copy :: proc(ctx: ^Context, src, dst: Buffer_Handle, src_offset, dst_offset, size: int) -> bool {
	src_res, ok1 := pool_get(&ctx.buffers, Handle(src))
	dst_res, ok2 := pool_get(&ctx.buffers, Handle(dst))
	if !ok1 || !ok2 {
		return false
	}
	if src_offset < 0 || dst_offset < 0 || size < 0 ||
	   src_offset + size > src_res.size || dst_offset + size > dst_res.size {
		set_error(ctx, "buffer_copy range out of bounds")
		return false
	}
	if size == 0 {
		return true
	}

	b := &ctx.backend
	b.bind_buffer(b, GL_COPY_READ_BUFFER, src_res.gl_id)
	b.bind_buffer(b, GL_COPY_WRITE_BUFFER, dst_res.gl_id)
	b.copy_buffer_sub_data(b, GL_COPY_READ_BUFFER, GL_COPY_WRITE_BUFFER, src_offset, dst_offset, size)
	b.bind_buffer(b, GL_COPY_READ_BUFFER, 0)
	b.bind_buffer(b, GL_COPY_WRITE_BUFFER, 0)
	return true
}

buffer_read :: proc(ctx: ^Context, handle: Buffer_Handle, dst: []byte, src_offset: int = 0) -> bool {
	res, ok := pool_get(&ctx.buffers, Handle(handle))
	if !ok {
		return false
	}
	if src_offset < 0 || src_offset + len(dst) > res.size {
		set_error(ctx, "buffer_read range out of bounds")
		return false
	}
	if len(dst) == 0 {
		return true
	}
	b := &ctx.backend
	b.bind_buffer(b, GL_COPY_READ_BUFFER, res.gl_id)
	b.get_buffer_sub_data(b, GL_COPY_READ_BUFFER, src_offset, dst)
	b.bind_buffer(b, GL_COPY_READ_BUFFER, 0)
	return true
}

buffer_size :: proc(ctx: ^Context, handle: Buffer_Handle) -> int {
	if res, ok := pool_get(&ctx.buffers, Handle(handle)); ok {
		return res.size
	}
	return 0
}

buffer_destroy :: proc(ctx: ^Context, handle: Buffer_Handle) {
	res, ok := pool_free(&ctx.buffers, Handle(handle))
	if !ok {
		return
	}
	if res.gl_id != 0 {
		ctx.backend.delete_buffer(&ctx.backend, res.gl_id)
	}
	if len(res.cpu_data) > 0 {
		delete(res.cpu_data, ctx.allocator)
	}
	ctx.stats.buffer_count -= 1
	ctx.stats.buffer_bytes -= res.size
}

elements_create :: proc(ctx: ^Context, desc: Elements_Desc) -> (Elements_Handle, bool) {
	b := &ctx.backend
	gl_id := b.create_buffer(b)
	if gl_id == 0 {
		set_error(ctx, "failed to create elements buffer")
		return {}, false
	}

	elem_size := index_type_size(desc.index_type)
	count := desc.count
	if count <= 0 && len(desc.data) > 0 {
		count = i32(len(desc.data) / elem_size)
	}
	byte_size := max(len(desc.data), int(count) * elem_size)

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
	h := Elements_Handle(pool_alloc(&ctx.elements, res))
	ctx.stats.elements_count += 1
	ctx.stats.buffer_bytes += byte_size
	return h, true
}

elements_create_u16 :: proc(ctx: ^Context, indices: []u16, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw) -> (Elements_Handle, bool) {
	return elements_create(ctx, Elements_Desc{
		usage      = usage,
		index_type = .U16,
		primitive  = primitive,
		count      = i32(len(indices)),
		data       = slice.to_bytes(indices),
	})
}

elements_create_u32 :: proc(ctx: ^Context, indices: []u32, primitive: Primitive = .Triangles, usage: Buffer_Usage = .Static_Draw) -> (Elements_Handle, bool) {
	return elements_create(ctx, Elements_Desc{
		usage      = usage,
		index_type = .U32,
		primitive  = primitive,
		count      = i32(len(indices)),
		data       = slice.to_bytes(indices),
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
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		return false
	}
	if p, has_p := primitive.?; has_p {
		res.primitive = p
	}
	if u, has_u := usage.?; has_u {
		res.usage = u
	}

	elem_size := index_type_size(res.index_type)
	new_count := count
	if new_count < 0 {
		new_count = i32(len(data) / elem_size)
	}

	b := &ctx.backend
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, res.gl_id)
	b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, len(data), len(data) > 0 ? raw_data(data) : nil, buffer_usage_to_gl(res.usage))
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)

	ctx.stats.buffer_bytes += len(data) - res.size
	res.size = len(data)
	res.count = new_count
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

elements_subdata :: proc(ctx: ^Context, handle: Elements_Handle, data: []byte, byte_offset: uintptr = 0) -> bool {
	res, ok := pool_get(&ctx.elements, Handle(handle))
	if !ok {
		return false
	}
	if int(byte_offset) + len(data) > res.size {
		set_error(ctx, "elements_subdata exceeds buffer size")
		return false
	}
	if len(data) == 0 {
		return true
	}
	b := &ctx.backend
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, res.gl_id)
	b.buffer_sub_data(b, GL_ELEMENT_ARRAY_BUFFER, byte_offset, len(data), raw_data(data))
	b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
	if res.persistent && len(res.cpu_data) >= int(byte_offset) + len(data) {
		copy(res.cpu_data[int(byte_offset):int(byte_offset) + len(data)], data)
	}
	return true
}

elements_destroy :: proc(ctx: ^Context, handle: Elements_Handle) {
	res, ok := pool_free(&ctx.elements, Handle(handle))
	if !ok {
		return
	}
	if res.gl_id != 0 {
		ctx.backend.delete_buffer(&ctx.backend, res.gl_id)
	}
	if len(res.cpu_data) > 0 {
		delete(res.cpu_data, ctx.allocator)
	}
	ctx.stats.elements_count -= 1
	ctx.stats.buffer_bytes -= res.size
}

transient_buffer_create :: proc(ctx: ^Context, capacity_bytes: int, target: Buffer_Target = .Array) -> (Transient_Buffer, bool) {
	if capacity_bytes <= 0 {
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
		buffer   = buf,
		target   = target,
		capacity = capacity_bytes,
		offset   = 0,
	}, true
}

transient_alloc :: proc(ctx: ^Context, tb: ^Transient_Buffer, data: []byte, align: int = 16) -> (Buffer_Handle, uintptr, bool) {
	if tb == nil || tb.buffer.id == 0 || len(data) == 0 {
		return {}, 0, false
	}
	a := align > 1 ? align : 1
	aligned_off := (tb.offset + a - 1) & ~(a - 1)
	if aligned_off + len(data) > tb.capacity {
		set_error(ctx, "transient_buffer capacity exceeded")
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

transient_reset :: proc(ctx: ^Context, tb: ^Transient_Buffer) {
	if tb == nil || tb.buffer.id == 0 {
		return
	}
	res, ok := pool_get(&ctx.buffers, Handle(tb.buffer))
	if ok {
		b := &ctx.backend
		gl_target := buffer_target_to_gl(res.target)
		b.bind_buffer(b, gl_target, res.gl_id)
		b.buffer_data(b, gl_target, tb.capacity, nil, GL_STREAM_DRAW)
		b.bind_buffer(b, gl_target, 0)
	}
	tb.offset = 0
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
		b.bind_buffer(b, gl_target, gl_id)
		data_ptr := (buf.persistent && len(buf.cpu_data) > 0) ? raw_data(buf.cpu_data) : nil
		b.buffer_data(b, gl_target, buf.size, data_ptr, gl_usage)
		b.bind_buffer(b, gl_target, 0)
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
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, gl_id)
		data_ptr := (el.persistent && len(el.cpu_data) > 0) ? raw_data(el.cpu_data) : nil
		b.buffer_data(b, GL_ELEMENT_ARRAY_BUFFER, el.size, data_ptr, buffer_usage_to_gl(el.usage))
		b.bind_buffer(b, GL_ELEMENT_ARRAY_BUFFER, 0)
	}
}
