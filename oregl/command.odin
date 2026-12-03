package oregl

import "core:strings"
import "core:time"

Command_Desc :: struct {
	vert:        string,
	frag:        string,
	defines:     []Shader_Define,
	tf_varyings: []string,
	tf_mode:     Transform_Feedback_Mode,

	vao:         VAO_Handle,
	attributes:  []Attribute_Desc,
	elements:    Elements_Handle,

	uniforms:    []Uniform_Binding,
	ubos:        []UBO_Binding,

	state:       State_Overrides,

	primitive:   Maybe(Primitive),
	count:       Maybe(i32),
	offset:      Maybe(i32),
	instances:   Maybe(i32),
	profile:     bool,
}

Draw_Args :: struct {
	uniforms:   []Uniform_Binding,
	ubos:       []UBO_Binding,
	attributes: []Attribute_Desc,
	vao:        Maybe(VAO_Handle),
	elements:   Maybe(Elements_Handle),
	state:      State_Overrides,
	primitive:  Maybe(Primitive),
	count:      Maybe(i32),
	offset:     Maybe(i32),
	instances:  Maybe(i32),
}

Command_Resource :: struct {
	program_idx:    int,
	internal_vao:   VAO_Handle,
	explicit_vao:   VAO_Handle,
	elements:       Elements_Handle,
	attributes:     []Attribute_Desc,
	uniforms:       []Uniform_Binding,
	uniform_locs:   []i32,
	ubos:           []UBO_Binding,
	ubo_indices:    []i32,
	state:          State_Overrides,
	primitive:      Maybe(Primitive),
	count:          Maybe(i32),
	offset:         Maybe(i32),
	instances:      Maybe(i32),
	has_tf:         bool,
	profile:        bool,
	stats:          Command_Stats,
}

clone_uniform_bindings :: proc(ctx: ^Context, src: []Uniform_Binding) -> []Uniform_Binding {
	if len(src) == 0 {
		return nil
	}
	dst := make([]Uniform_Binding, len(src), ctx.allocator)
	for u, i in src {
		dst[i] = u
		dst[i].name = strings.clone(u.name, ctx.allocator)
	}
	return dst
}

free_uniform_bindings :: proc(ctx: ^Context, list: []Uniform_Binding) {
	if len(list) == 0 {
		return
	}
	for u in list {
		delete(u.name, ctx.allocator)
	}
	delete(list, ctx.allocator)
}

clone_ubo_bindings :: proc(ctx: ^Context, src: []UBO_Binding) -> []UBO_Binding {
	if len(src) == 0 {
		return nil
	}
	dst := make([]UBO_Binding, len(src), ctx.allocator)
	for u, i in src {
		dst[i] = u
		dst[i].block_name = strings.clone(u.block_name, ctx.allocator)
	}
	return dst
}

free_ubo_bindings :: proc(ctx: ^Context, list: []UBO_Binding) {
	if len(list) == 0 {
		return
	}
	for u in list {
		delete(u.block_name, ctx.allocator)
	}
	delete(list, ctx.allocator)
}

clone_attributes :: proc(ctx: ^Context, src: []Attribute_Desc) -> []Attribute_Desc {
	if len(src) == 0 {
		return nil
	}
	dst := make([]Attribute_Desc, len(src), ctx.allocator)
	for a, i in src {
		dst[i] = a
		if len(a.name) > 0 {
			dst[i].name = strings.clone(a.name, ctx.allocator)
		}
	}
	return dst
}

free_attributes :: proc(ctx: ^Context, list: []Attribute_Desc) {
	if len(list) == 0 {
		return
	}
	for a in list {
		if len(a.name) > 0 {
			delete(a.name, ctx.allocator)
		}
	}
	delete(list, ctx.allocator)
}

command_create :: proc(ctx: ^Context, desc: Command_Desc) -> (Command_Handle, bool) {
	prog_idx := -1
	if len(desc.vert) > 0 && len(desc.frag) > 0 {
		idx, ok := program_acquire(ctx, desc.vert, desc.frag, desc.tf_varyings, desc.tf_mode, desc.defines)
		if !ok {
			return {}, false
		}
		prog_idx = idx
	}

	internal_vao: VAO_Handle
	if desc.vao.id == 0 && prog_idx >= 0 && (len(desc.attributes) > 0 || desc.elements.id != 0) {
		gl_vao := ctx.backend.create_vao(&ctx.backend)
		if gl_vao == 0 {
			if prog_idx >= 0 {
				program_release(ctx, prog_idx)
			}
			set_error(ctx, "failed to create internal command VAO")
			return {}, false
		}
		if !configure_vao_attributes(ctx, gl_vao, prog_idx, desc.attributes, desc.elements) {
			ctx.backend.delete_vao(&ctx.backend, gl_vao)
			if prog_idx >= 0 {
				program_release(ctx, prog_idx)
			}
			set_error(ctx, "failed to bind command attributes")
			return {}, false
		}
		vres := VAO_Resource{
			gl_id       = gl_vao,
			elements    = desc.elements,
			is_internal = true,
		}
		internal_vao = VAO_Handle(pool_alloc(&ctx.vaos, vres))
		ctx.stats.vao_count += 1
	}

	uniforms := clone_uniform_bindings(ctx, desc.uniforms)
	uniform_locs: []i32
	if prog_idx >= 0 && len(uniforms) > 0 {
		uniform_locs = make([]i32, len(uniforms), ctx.allocator)
		for u, i in uniforms {
			uniform_locs[i] = program_uniform_location(ctx, prog_idx, u.name)
		}
	}

	ubos := clone_ubo_bindings(ctx, desc.ubos)
	ubo_indices: []i32
	if prog_idx >= 0 && len(ubos) > 0 {
		ubo_indices = make([]i32, len(ubos), ctx.allocator)
		for u, i in ubos {
			ubo_indices[i] = program_ubo_index(ctx, prog_idx, u.block_name)
		}
	}

	res := Command_Resource{
		program_idx  = prog_idx,
		internal_vao = internal_vao,
		explicit_vao = desc.vao,
		elements     = desc.elements,
		attributes   = clone_attributes(ctx, desc.attributes),
		uniforms     = uniforms,
		uniform_locs = uniform_locs,
		ubos         = ubos,
		ubo_indices  = ubo_indices,
		state        = desc.state,
		primitive    = desc.primitive,
		count        = desc.count,
		offset       = desc.offset,
		instances    = desc.instances,
		has_tf       = len(desc.tf_varyings) > 0,
		profile      = desc.profile,
	}

	handle := Command_Handle(pool_alloc(&ctx.commands, res))
	ctx.stats.command_count += 1
	return handle, true
}

command_destroy :: proc(ctx: ^Context, handle: Command_Handle) {
	res, ok := pool_free(&ctx.commands, Handle(handle))
	if !ok {
		return
	}
	if res.internal_vao.id != 0 {
		vao_destroy(ctx, res.internal_vao)
	}
	if res.program_idx >= 0 {
		program_release(ctx, res.program_idx)
	}
	free_attributes(ctx, res.attributes)
	free_uniform_bindings(ctx, res.uniforms)
	if len(res.uniform_locs) > 0 {
		delete(res.uniform_locs, ctx.allocator)
	}
	free_ubo_bindings(ctx, res.ubos)
	if len(res.ubo_indices) > 0 {
		delete(res.ubo_indices, ctx.allocator)
	}
	ctx.stats.command_count -= 1
}

command_stats :: proc(ctx: ^Context, handle: Command_Handle) -> Command_Stats {
	if res, ok := pool_get(&ctx.commands, Handle(handle)); ok {
		return res.stats
	}
	return {}
}

command_reset_stats :: proc(ctx: ^Context, handle: Command_Handle) {
	if res, ok := pool_get(&ctx.commands, Handle(handle)); ok {
		res.stats = {}
	}
}

restore_commands :: proc(ctx: ^Context) {
	b := &ctx.backend
	for &slot in ctx.commands.slots {
		if !slot.alive {
			continue
		}
		cmd := &slot.item
		if cmd.program_idx >= 0 {
			for u, i in cmd.uniforms {
				if i < len(cmd.uniform_locs) {
					cmd.uniform_locs[i] = program_uniform_location(ctx, cmd.program_idx, u.name)
				}
			}
			for u, i in cmd.ubos {
				if i < len(cmd.ubo_indices) {
					cmd.ubo_indices[i] = program_ubo_index(ctx, cmd.program_idx, u.block_name)
				}
			}
			if cmd.internal_vao.id != 0 {
				if vres, vok := pool_get(&ctx.vaos, Handle(cmd.internal_vao)); vok {
					gl_vao := b.create_vao(b)
					vres.gl_id = gl_vao
					if gl_vao != 0 {
						configure_vao_attributes(ctx, gl_vao, cmd.program_idx, cmd.attributes, cmd.elements)
					}
				}
			}
		}
	}
}

check_texture_feedback_loop :: proc(ctx: ^Context, tex: Texture_Handle) {
	when ODIN_DEBUG {
		if ctx.current_state.framebuffer.id == 0 || tex.id == 0 {
			return
		}
		if fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
			for i in 0 ..< fb.color_count {
				if fb.color_textures[i] == tex {
					set_error(ctx, "texture feedback loop: texture is bound to active draw framebuffer")
					return
				}
			}
			if fb.depth_texture == tex {
				set_error(ctx, "texture feedback loop: depth texture is bound to active draw framebuffer")
			}
		}
	}
}

upload_uniform_at_loc :: proc(
	ctx: ^Context,
	loc: i32,
	u: Uniform_Binding,
	bound_units: ^[MAX_TEXTURE_UNITS]i32,
	bound_count: ^int,
) {
	if loc < 0 {
		return
	}

	b := &ctx.backend
	switch v in u.value {
	case f32:
		b.uniform_1f(b, loc, v)
	case [2]f32:
		b.uniform_2f(b, loc, v[0], v[1])
	case [3]f32:
		b.uniform_3f(b, loc, v[0], v[1], v[2])
	case [4]f32:
		b.uniform_4f(b, loc, v[0], v[1], v[2], v[3])
	case i32:
		b.uniform_1i(b, loc, v)
	case [2]i32:
		b.uniform_2i(b, loc, v[0], v[1])
	case [3]i32:
		b.uniform_3i(b, loc, v[0], v[1], v[2])
	case [4]i32:
		b.uniform_4i(b, loc, v[0], v[1], v[2], v[3])
	case u32:
		b.uniform_1ui(b, loc, v)
	case [2]u32:
		b.uniform_2ui(b, loc, v[0], v[1])
	case [3]u32:
		b.uniform_3ui(b, loc, v[0], v[1], v[2])
	case [4]u32:
		b.uniform_4ui(b, loc, v[0], v[1], v[2], v[3])
	case bool:
		b.uniform_1i(b, loc, v ? 1 : 0)
	case matrix[2, 2]f32:
		b.uniform_mat2(b, loc, v)
	case matrix[3, 3]f32:
		b.uniform_mat3(b, loc, v)
	case matrix[4, 4]f32:
		b.uniform_mat4(b, loc, v)
	case matrix[2, 3]f32:
		b.uniform_mat2x3(b, loc, v)
	case matrix[3, 2]f32:
		b.uniform_mat3x2(b, loc, v)
	case matrix[2, 4]f32:
		b.uniform_mat2x4(b, loc, v)
	case matrix[4, 2]f32:
		b.uniform_mat4x2(b, loc, v)
	case matrix[3, 4]f32:
		b.uniform_mat3x4(b, loc, v)
	case matrix[4, 3]f32:
		b.uniform_mat4x3(b, loc, v)
	case []f32:
		b.uniform_1fv(b, loc, v)
	case [][2]f32:
		b.uniform_2fv(b, loc, v)
	case [][3]f32:
		b.uniform_3fv(b, loc, v)
	case [][4]f32:
		b.uniform_4fv(b, loc, v)
	case []i32:
		b.uniform_1iv(b, loc, v)
	case [][2]i32:
		b.uniform_2iv(b, loc, v)
	case [][3]i32:
		b.uniform_3iv(b, loc, v)
	case [][4]i32:
		b.uniform_4iv(b, loc, v)
	case []u32:
		b.uniform_1uiv(b, loc, v)
	case []matrix[3, 3]f32:
		b.uniform_mat3v(b, loc, v)
	case []matrix[4, 4]f32:
		b.uniform_mat4v(b, loc, v)
	case Texture_Handle:
		check_texture_feedback_loop(ctx, v)
		if unit, ok := bind_texture_unit(ctx, v, u.sampler); ok {
			b.uniform_1i(b, loc, unit)
			if bound_count^ < MAX_TEXTURE_UNITS {
				bound_units[bound_count^] = unit
				bound_count^ += 1
			}
		}
	case Framebuffer_Handle:
		tex := framebuffer_color_texture(ctx, v, 0)
		if tex.id != 0 {
			check_texture_feedback_loop(ctx, tex)
			if unit, ok := bind_texture_unit(ctx, tex, u.sampler); ok {
				b.uniform_1i(b, loc, unit)
				if bound_count^ < MAX_TEXTURE_UNITS {
					bound_units[bound_count^] = unit
					bound_count^ += 1
				}
			}
		}
	case Framebuffer_Cube_Handle:
		tex := framebuffer_cube_color_texture(ctx, v, 0)
		if tex.id != 0 {
			check_texture_feedback_loop(ctx, tex)
			if unit, ok := bind_texture_unit(ctx, tex, u.sampler); ok {
				b.uniform_1i(b, loc, unit)
				if bound_count^ < MAX_TEXTURE_UNITS {
					bound_units[bound_count^] = unit
					bound_count^ += 1
				}
			}
		}
	}
}

upload_uniform :: proc(
	ctx: ^Context,
	prog_idx: int,
	u: Uniform_Binding,
	bound_units: ^[MAX_TEXTURE_UNITS]i32,
	bound_count: ^int,
) {
	loc := program_uniform_location(ctx, prog_idx, u.name)
	upload_uniform_at_loc(ctx, loc, u, bound_units, bound_count)
}

bind_ubo_at_index :: proc(ctx: ^Context, prog_gl: u32, block_idx: i32, ubo: UBO_Binding, next_slot: ^u32) {
	if block_idx < 0 {
		return
	}
	max_slots := u32(ctx.limits.max_ubo_bindings)
	if next_slot^ >= max_slots {
		return
	}
	buf_res, bok := pool_get(&ctx.buffers, Handle(ubo.buffer))
	if !bok {
		return
	}
	b := &ctx.backend
	slot := next_slot^
	next_slot^ += 1
	b.uniform_block_binding(b, prog_gl, u32(block_idx), slot)
	if ubo.size > 0 {
		b.bind_buffer_range(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id, ubo.offset, ubo.size)
	} else {
		b.bind_buffer_base(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id)
	}
}

bind_ubo_list :: proc(ctx: ^Context, prog_idx: int, ubos: []UBO_Binding, next_slot: ^u32) {
	if len(ubos) == 0 || prog_idx < 0 {
		return
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	for ubo in ubos {
		block_idx := program_ubo_index(ctx, prog_idx, ubo.block_name)
		bind_ubo_at_index(ctx, prog_gl, block_idx, ubo, next_slot)
	}
}

bind_cmd_ubos :: proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, next_slot: ^u32) {
	if len(cmd.ubos) == 0 || prog_idx < 0 {
		return
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	use_cached := prog_idx == cmd.program_idx && len(cmd.ubo_indices) == len(cmd.ubos)
	for ubo, i in cmd.ubos {
		block_idx := use_cached ? cmd.ubo_indices[i] : program_ubo_index(ctx, prog_idx, ubo.block_name)
		bind_ubo_at_index(ctx, prog_gl, block_idx, ubo, next_slot)
	}
}

state_overrides_empty :: proc(ov: State_Overrides) -> bool {
	return ov.depth == nil && ov.blend == nil && ov.stencil == nil &&
	       ov.cull == nil && ov.front_face == nil && ov.polygon_offset == nil &&
	       ov.color_mask == nil && ov.dither == nil && ov.line_width == nil &&
	       ov.sample == nil && ov.scissor == nil && ov.viewport == nil &&
	       ov.framebuffer == nil && ov.rasterizer_discard == nil
}

bind_geometry_for_draw :: proc(
	ctx: ^Context,
	prog_idx: int,
	cmd: ^Command_Resource,
	args: ^Draw_Args,
) -> (active_vao: VAO_Handle, active_elements: Elements_Handle, ok: bool) {
	if cmd != nil {
		active_vao = cmd.explicit_vao
		if active_vao.id == 0 {
			active_vao = cmd.internal_vao
		}
		active_elements = cmd.elements
	}
	if args != nil {
		if av, has_av := args.vao.?; has_av {
			active_vao = av
		}
		if ae, has_ae := args.elements.?; has_ae {
			active_elements = ae
		}
	}
	if active_vao.id == 0 {
		active_vao = ctx.scoped_vao
	}
	if active_elements.id == 0 && active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			active_elements = vres.elements
		}
	}
	if active_elements.id == 0 {
		active_elements = ctx.scoped_elements
	}

	cmd_has_unbound_attrs := cmd != nil && active_vao.id == 0 && len(cmd.attributes) > 0
	has_dynamic_attrs := len(ctx.scoped_attribs) > 0 || (args != nil && len(args.attributes) > 0) || cmd_has_unbound_attrs

	if has_dynamic_attrs {
		stack_attrs: [MAX_VERTEX_ATTRIBS]Attribute_Desc
		n := 0
		for a in ctx.scoped_attribs {
			if n < MAX_VERTEX_ATTRIBS {
				stack_attrs[n] = a
				n += 1
			}
		}
		if cmd_has_unbound_attrs {
			for a in cmd.attributes {
				if n < MAX_VERTEX_ATTRIBS {
					stack_attrs[n] = a
					n += 1
				}
			}
		}
		if args != nil {
			for a in args.attributes {
				if n < MAX_VERTEX_ATTRIBS {
					stack_attrs[n] = a
					n += 1
				}
			}
		}
		if !bind_scratch_vao_attributes(ctx, prog_idx, stack_attrs[:n], active_elements) {
			return {}, {}, false
		}
	} else if active_vao.id != 0 {
		vres, vok := pool_get(&ctx.vaos, Handle(active_vao))
		if !vok {
			return {}, {}, false
		}
		bind_vao_cached(ctx, vres.gl_id)
		if active_elements.id != 0 && active_elements != vres.elements {
			if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
				ctx.backend.bind_buffer(&ctx.backend, GL_ELEMENT_ARRAY_BUFFER, el_res.gl_id)
			}
		}
	} else {
		bind_vao_cached(ctx, ctx.empty_vao)
	}

	return active_vao, active_elements, true
}

issue_draw_call :: proc(
	ctx: ^Context,
	cmd: ^Command_Resource,
	args: ^Draw_Args,
	active_vao: VAO_Handle,
	active_elements: Elements_Handle,
) -> bool {
	prim := Primitive.Triangles
	if p, ok_p := ctx.scoped_primitive.?; ok_p {
		prim = p
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if p, ok_p := vres.primitive.?; ok_p {
				prim = p
			}
		}
	}
	if active_elements.id != 0 {
		if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
			prim = el_res.primitive
		}
	}
	if cmd != nil {
		if p, ok_p := cmd.primitive.?; ok_p {
			prim = p
		}
	}
	if args != nil {
		if p, ok_p := args.primitive.?; ok_p {
			prim = p
		}
	}

	count: i32 = 0
	if c, ok_c := ctx.scoped_count.?; ok_c {
		count = c
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if c, ok_c := vres.count.?; ok_c {
				count = c
			}
		}
	}
	if active_elements.id != 0 {
		if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
			count = el_res.count
		}
	}
	if cmd != nil {
		if c, ok_c := cmd.count.?; ok_c {
			count = c
		}
	}
	if args != nil {
		if c, ok_c := args.count.?; ok_c {
			count = c
		}
	}

	offset: i32 = 0
	if o, ok_o := ctx.scoped_offset.?; ok_o {
		offset = o
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if o, ok_o := vres.offset.?; ok_o {
				offset = o
			}
		}
	}
	if cmd != nil {
		if o, ok_o := cmd.offset.?; ok_o {
			offset = o
		}
	}
	if args != nil {
		if o, ok_o := args.offset.?; ok_o {
			offset = o
		}
	}

	instances: i32 = -1
	if inst, ok_i := ctx.scoped_instances.?; ok_i {
		instances = inst
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if inst, ok_i := vres.instances.?; ok_i {
				instances = inst
			}
		}
	}
	if cmd != nil {
		if inst, ok_i := cmd.instances.?; ok_i {
			instances = inst
		}
	}
	if args != nil {
		if inst, ok_i := args.instances.?; ok_i {
			instances = inst
		}
	}

	if count <= 0 {
		return true
	}

	b := &ctx.backend
	gl_mode := primitive_to_gl(prim)
	if active_elements.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
		if !eok {
			return false
		}
		gl_idx := index_type_to_gl(el_res.index_type)
		byte_off := uintptr(offset) * uintptr(index_type_size(el_res.index_type))
		if instances > 0 {
			b.draw_elements_instanced(b, gl_mode, count, gl_idx, byte_off, instances)
		} else {
			b.draw_elements(b, gl_mode, count, gl_idx, byte_off)
		}
	} else {
		if instances > 0 {
			b.draw_arrays_instanced(b, gl_mode, offset, count, instances)
		} else {
			b.draw_arrays(b, gl_mode, offset, count)
		}
	}

	ctx.stats.draw_calls += 1
	return true
}

draw :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args = nil) -> bool {
	if ctx.context_lost {
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		return false
	}

	want_cpu := ctx.profiling_enabled || cmd.profile
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}

	prog_idx := cmd.program_idx
	if prog_idx < 0 {
		prog_idx = ctx.scoped_program
	}
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive {
		set_error(ctx, "draw command has no active shader program")
		return false
	}

	desired := apply_state_overrides(ctx, ctx.next_state, cmd.state)
	if args != nil {
		desired = apply_state_overrides(ctx, desired, args.state)
	}
	sync_pipeline_state(ctx, desired)
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	bound_units: [MAX_TEXTURE_UNITS]i32
	bound_count := 0
	defer release_texture_units(ctx, bound_units[:bound_count])

	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &bound_units, &bound_count)
	}
	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u, i in cmd.uniforms {
		if use_cached {
			upload_uniform_at_loc(ctx, cmd.uniform_locs[i], u, &bound_units, &bound_count)
		} else {
			upload_uniform(ctx, prog_idx, u, &bound_units, &bound_count)
		}
	}
	if args != nil {
		for u in args.uniforms {
			upload_uniform(ctx, prog_idx, u, &bound_units, &bound_count)
		}
	}

	ubo_slot: u32 = 0
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_slot)
	bind_cmd_ubos(ctx, prog_idx, cmd, &ubo_slot)
	if args != nil {
		bind_ubo_list(ctx, prog_idx, args.ubos, &ubo_slot)
	}

	active_vao, active_elements, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, args)
	if !gok {
		return false
	}

	want_gpu := want_cpu || ctx.profile_scope_depth > 0
	timer_q: u32 = 0
	timer_started := false
	if want_gpu {
		timer_q, timer_started = timer_begin_gpu(ctx)
	}
	draw_ok := issue_draw_call(ctx, cmd, args, active_vao, active_elements)
	if timer_started {
		timer_end_gpu(ctx, timer_q, handle, want_cpu)
	}
	if !draw_ok {
		return false
	}

	cmd.stats.draw_count += 1
	if want_cpu {
		cmd.stats.cpu_time_ns += i64(time.tick_since(start_tick))
	}
	return true
}

draw_scoped :: proc(ctx: ^Context, args: ^Draw_Args = nil) -> bool {
	if ctx.context_lost {
		return false
	}
	prog_idx := ctx.scoped_program
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive {
		set_error(ctx, "draw_scoped has no active scoped shader program")
		return false
	}

	desired := ctx.next_state
	if args != nil {
		desired = apply_state_overrides(ctx, desired, args.state)
	}
	sync_pipeline_state(ctx, desired)
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	bound_units: [MAX_TEXTURE_UNITS]i32
	bound_count := 0
	defer release_texture_units(ctx, bound_units[:bound_count])

	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &bound_units, &bound_count)
	}
	if args != nil {
		for u in args.uniforms {
			upload_uniform(ctx, prog_idx, u, &bound_units, &bound_count)
		}
	}

	ubo_slot: u32 = 0
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_slot)
	if args != nil {
		bind_ubo_list(ctx, prog_idx, args.ubos, &ubo_slot)
	}

	active_vao, active_elements, gok := bind_geometry_for_draw(ctx, prog_idx, nil, args)
	if !gok {
		return false
	}

	return issue_draw_call(ctx, nil, args, active_vao, active_elements)
}

draw_batch :: proc(ctx: ^Context, handle: Command_Handle, items: []Draw_Args) -> bool {
	if ctx.context_lost {
		return false
	}
	if len(items) == 0 {
		return true
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		return false
	}

	want_cpu := ctx.profiling_enabled || cmd.profile
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}

	prog_idx := cmd.program_idx
	if prog_idx < 0 {
		prog_idx = ctx.scoped_program
	}
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive {
		set_error(ctx, "draw_batch command has no active shader program")
		return false
	}

	base_state := apply_state_overrides(ctx, ctx.next_state, cmd.state)
	sync_pipeline_state(ctx, base_state)
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	base_units: [MAX_TEXTURE_UNITS]i32
	base_unit_count := 0
	defer release_texture_units(ctx, base_units[:base_unit_count])

	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &base_units, &base_unit_count)
	}
	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u, i in cmd.uniforms {
		if use_cached {
			upload_uniform_at_loc(ctx, cmd.uniform_locs[i], u, &base_units, &base_unit_count)
		} else {
			upload_uniform(ctx, prog_idx, u, &base_units, &base_unit_count)
		}
	}

	base_ubo_slot: u32 = 0
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &base_ubo_slot)
	bind_cmd_ubos(ctx, prog_idx, cmd, &base_ubo_slot)

	base_vao, base_elements, base_gok := bind_geometry_for_draw(ctx, prog_idx, cmd, nil)
	if !base_gok {
		return false
	}

	prev_had_state_override := false
	prev_had_geom_override := false

	want_gpu := want_cpu || ctx.profile_scope_depth > 0
	timer_q: u32 = 0
	timer_started := false
	if want_gpu {
		timer_q, timer_started = timer_begin_gpu(ctx)
	}
	defer if timer_started {
		timer_end_gpu(ctx, timer_q, handle, want_cpu)
	}

	for i in 0 ..< len(items) {
		item := &items[i]

		has_state := !state_overrides_empty(item.state)
		if has_state {
			item_state := apply_state_overrides(ctx, base_state, item.state)
			sync_pipeline_state(ctx, item_state)
			prev_had_state_override = true
		} else if prev_had_state_override {
			sync_pipeline_state(ctx, base_state)
			prev_had_state_override = false
		}

		item_units: [MAX_TEXTURE_UNITS]i32
		item_unit_count := 0
		for u in item.uniforms {
			upload_uniform(ctx, prog_idx, u, &item_units, &item_unit_count)
		}

		if len(item.ubos) > 0 {
			slot := base_ubo_slot
			bind_ubo_list(ctx, prog_idx, item.ubos, &slot)
		}

		has_geom := item.vao != nil || item.elements != nil || len(item.attributes) > 0
		active_vao := base_vao
		active_elements := base_elements
		if has_geom {
			av, ae, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, item)
			if !gok {
				release_texture_units(ctx, item_units[:item_unit_count])
				return false
			}
			active_vao = av
			active_elements = ae
			prev_had_geom_override = true
		} else if prev_had_geom_override {
			av, ae, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, nil)
			if !gok {
				release_texture_units(ctx, item_units[:item_unit_count])
				return false
			}
			active_vao = av
			active_elements = ae
			prev_had_geom_override = false
		}

		draw_ok := issue_draw_call(ctx, cmd, item, active_vao, active_elements)
		release_texture_units(ctx, item_units[:item_unit_count])
		if !draw_ok {
			return false
		}
		cmd.stats.draw_count += 1
	}

	if want_cpu {
		cmd.stats.cpu_time_ns += i64(time.tick_since(start_tick))
	}
	return true
}

scope_begin :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args = nil) -> bool {
	if ctx.scope_depth >= MAX_SCOPE_DEPTH {
		set_error(ctx, "scope stack overflow")
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		return false
	}

	want_scope_profile := ctx.profiling_enabled || cmd.profile
	frame := &ctx.scope_stack[ctx.scope_depth]
	frame^ = Scope_Frame{
		prev_state          = ctx.next_state,
		prev_program        = ctx.scoped_program,
		prev_vao            = ctx.scoped_vao,
		prev_elements       = ctx.scoped_elements,
		prev_primitive      = ctx.scoped_primitive,
		prev_count          = ctx.scoped_count,
		prev_offset         = ctx.scoped_offset,
		prev_instances      = ctx.scoped_instances,
		uniform_start       = len(ctx.scoped_uniforms),
		ubo_start           = len(ctx.scoped_ubos),
		attrib_start        = len(ctx.scoped_attribs),
		profile_active      = want_scope_profile,
		profile_cmd         = handle,
		profile_query_start = len(ctx.timer.pending_queries),
		profile_start_tick  = want_scope_profile ? time.tick_now() : {},
	}
	ctx.scope_depth += 1
	if want_scope_profile {
		ctx.profile_scope_depth += 1
	}

	ctx.next_state = apply_state_overrides(ctx, ctx.next_state, cmd.state)
	if args != nil {
		ctx.next_state = apply_state_overrides(ctx, ctx.next_state, args.state)
	}
	ctx.state_dirty = true

	if cmd.program_idx >= 0 {
		ctx.scoped_program = cmd.program_idx
	}
	if cmd.explicit_vao.id != 0 {
		ctx.scoped_vao = cmd.explicit_vao
	} else if cmd.internal_vao.id != 0 {
		ctx.scoped_vao = cmd.internal_vao
	}
	if cmd.elements.id != 0 {
		ctx.scoped_elements = cmd.elements
	}
	if p, has := cmd.primitive.?; has {
		ctx.scoped_primitive = p
	}
	if c, has := cmd.count.?; has {
		ctx.scoped_count = c
	}
	if o, has := cmd.offset.?; has {
		ctx.scoped_offset = o
	}
	if inst, has := cmd.instances.?; has {
		ctx.scoped_instances = inst
	}

	append(&ctx.scoped_uniforms, ..cmd.uniforms)
	append(&ctx.scoped_ubos, ..cmd.ubos)
	if cmd.internal_vao.id == 0 && len(cmd.attributes) > 0 {
		append(&ctx.scoped_attribs, ..cmd.attributes)
	}

	if args != nil {
		if av, has := args.vao.?; has {
			ctx.scoped_vao = av
		}
		if ae, has := args.elements.?; has {
			ctx.scoped_elements = ae
		}
		if p, has := args.primitive.?; has {
			ctx.scoped_primitive = p
		}
		if c, has := args.count.?; has {
			ctx.scoped_count = c
		}
		if o, has := args.offset.?; has {
			ctx.scoped_offset = o
		}
		if inst, has := args.instances.?; has {
			ctx.scoped_instances = inst
		}
		append(&ctx.scoped_uniforms, ..args.uniforms)
		append(&ctx.scoped_ubos, ..args.ubos)
		append(&ctx.scoped_attribs, ..args.attributes)
	}

	return true
}

scope_end :: proc(ctx: ^Context) {
	if ctx.scope_depth <= 0 {
		return
	}
	ctx.scope_depth -= 1
	frame := &ctx.scope_stack[ctx.scope_depth]

	ctx.next_state = frame.prev_state
	ctx.scoped_program = frame.prev_program
	ctx.scoped_vao = frame.prev_vao
	ctx.scoped_elements = frame.prev_elements
	ctx.scoped_primitive = frame.prev_primitive
	ctx.scoped_count = frame.prev_count
	ctx.scoped_offset = frame.prev_offset
	ctx.scoped_instances = frame.prev_instances
	for len(ctx.scoped_uniforms) > frame.uniform_start {
		pop(&ctx.scoped_uniforms)
	}
	for len(ctx.scoped_ubos) > frame.ubo_start {
		pop(&ctx.scoped_ubos)
	}
	for len(ctx.scoped_attribs) > frame.attrib_start {
		pop(&ctx.scoped_attribs)
	}
	if frame.profile_active {
		if ctx.profile_scope_depth > 0 {
			ctx.profile_scope_depth -= 1
		}
		timer_push_scope_stat(ctx, frame.profile_cmd, frame.profile_query_start, len(ctx.timer.pending_queries))
		if scmd, ok := pool_get(&ctx.commands, Handle(frame.profile_cmd)); ok {
			scmd.stats.cpu_time_ns += i64(time.tick_since(frame.profile_start_tick))
		}
	}
	ctx.state_dirty = true
}

scope_call :: proc(ctx: ^Context, handle: Command_Handle, args: ^Draw_Args, user_data: rawptr, body: proc(ctx: ^Context, user_data: rawptr)) -> bool {
	if !scope_begin(ctx, handle, args) {
		return false
	}
	defer scope_end(ctx)
	if body != nil {
		body(ctx, user_data)
	}
	return true
}
