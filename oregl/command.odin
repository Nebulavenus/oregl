package oregl

import "core:slice"
import "core:strings"
import "core:time"

Command_Desc :: struct {
	vert:             string,
	frag:             string,
	defines:          []Shader_Define,
	attrib_locations: []Attrib_Location_Binding,
	tf_varyings:      []string,
	tf_mode:          Transform_Feedback_Mode,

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
	profile:     Maybe(bool),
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
	program_idx:      int,
	dynamic_prog_idx: int,
	vert_src:         string,
	frag_src:         string,
	defines:          []Shader_Define,
	attrib_locations: []Attrib_Location_Binding,
	tf_varyings:      []string,
	tf_mode:          Transform_Feedback_Mode,
	internal_vao:     VAO_Handle,
	explicit_vao:     VAO_Handle,
	elements:         Elements_Handle,
	attributes:       []Attribute_Desc,
	uniforms:         []Uniform_Binding,
	uniform_locs:     []i32,
	ubos:             []UBO_Binding,
	ubo_indices:      []i32,
	state:            State_Overrides,
	primitive:        Maybe(Primitive),
	count:            Maybe(i32),
	offset:           Maybe(i32),
	instances:        Maybe(i32),
	has_tf:           bool,
	profile:          Maybe(bool),
	stats:            Command_Stats,
}

command_wants_profile :: proc(ctx: ^Context, cmd: ^Command_Resource) -> bool {
	if p, has := cmd.profile.?; has {
		return p
	}
	return ctx.profiling_enabled
}

clone_uniform_value :: proc(ctx: ^Context, val: Uniform_Value) -> Uniform_Value {
	switch v in val {
	case []bool:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][2]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][3]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][4]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []i32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][2]i32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][3]i32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][4]i32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []u32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][2]u32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][3]u32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][4]u32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[2, 2]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[3, 3]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[4, 4]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case f32, [2]f32, [3]f32, [4]f32, i32, [2]i32, [3]i32, [4]i32, u32, [2]u32, [3]u32, [4]u32,
		bool, [2]bool, [3]bool, [4]bool,
		matrix[2, 2]f32, matrix[3, 3]f32, matrix[4, 4]f32,
		matrix[2, 3]f32, matrix[3, 2]f32, matrix[2, 4]f32, matrix[4, 2]f32, matrix[3, 4]f32, matrix[4, 3]f32,
		Texture_Handle, Framebuffer_Handle, Framebuffer_Cube_Handle:
		return val
	}
	return val
}

free_uniform_value :: proc(ctx: ^Context, val: Uniform_Value) {
	switch v in val {
	case []bool:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][2]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][3]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][4]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []i32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][2]i32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][3]i32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][4]i32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []u32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][2]u32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][3]u32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][4]u32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[2, 2]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[3, 3]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[4, 4]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case f32, [2]f32, [3]f32, [4]f32, i32, [2]i32, [3]i32, [4]i32, u32, [2]u32, [3]u32, [4]u32,
		bool, [2]bool, [3]bool, [4]bool,
		matrix[2, 2]f32, matrix[3, 3]f32, matrix[4, 4]f32,
		matrix[2, 3]f32, matrix[3, 2]f32, matrix[2, 4]f32, matrix[4, 2]f32, matrix[3, 4]f32, matrix[4, 3]f32,
		Texture_Handle, Framebuffer_Handle, Framebuffer_Cube_Handle:
	}
}

clone_uniform_bindings :: proc(ctx: ^Context, src: []Uniform_Binding) -> []Uniform_Binding {
	if len(src) == 0 {
		return nil
	}
	dst := make([]Uniform_Binding, len(src), ctx.allocator)
	for u, i in src {
		dst[i] = u
		dst[i].name = strings.clone(u.name, ctx.allocator)
		dst[i].value = clone_uniform_value(ctx, u.value)
	}
	return dst
}

free_uniform_bindings :: proc(ctx: ^Context, list: []Uniform_Binding) {
	if len(list) == 0 {
		return
	}
	for u in list {
		delete(u.name, ctx.allocator)
		free_uniform_value(ctx, u.value)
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
		idx, ok := program_acquire(ctx, desc.vert, desc.frag, desc.tf_varyings, desc.tf_mode, desc.defines, desc.attrib_locations)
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
		vres := VAO_Resource{
			gl_id       = gl_vao,
			elements    = desc.elements,
			program_idx = prog_idx,
			is_internal = true,
		}
		if !configure_vao_attributes(ctx, gl_vao, prog_idx, desc.attributes, desc.elements, &vres.bound_ebo_gl, &vres.const_attribs, &vres.const_attrib_count) {
			ctx.backend.delete_vao(&ctx.backend, gl_vao)
			if prog_idx >= 0 {
				program_release(ctx, prog_idx)
			}
			set_error(ctx, "failed to bind command attributes")
			return {}, false
		}
		vres.attributes = clone_attributes(ctx, desc.attributes)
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

	single_stage := (len(desc.vert) > 0) != (len(desc.frag) > 0)
	saved_vert := single_stage && len(desc.vert) > 0 ? strings.clone(desc.vert, ctx.allocator) : ""
	saved_frag := single_stage && len(desc.frag) > 0 ? strings.clone(desc.frag, ctx.allocator) : ""
	saved_defs: []Shader_Define
	if single_stage && len(desc.defines) > 0 {
		saved_defs = make([]Shader_Define, len(desc.defines), ctx.allocator)
		for d, i in desc.defines {
			saved_defs[i] = Shader_Define{
				name  = strings.clone(d.name, ctx.allocator),
				value = strings.clone(d.value, ctx.allocator),
			}
		}
	}
	saved_alocs: []Attrib_Location_Binding
	if single_stage && len(desc.attrib_locations) > 0 {
		saved_alocs = make([]Attrib_Location_Binding, len(desc.attrib_locations), ctx.allocator)
		for al, i in desc.attrib_locations {
			saved_alocs[i] = Attrib_Location_Binding{
				name     = strings.clone(al.name, ctx.allocator),
				location = al.location,
			}
		}
	}
	saved_varyings: []string
	if single_stage && len(desc.tf_varyings) > 0 {
		saved_varyings = make([]string, len(desc.tf_varyings), ctx.allocator)
		for v, i in desc.tf_varyings {
			saved_varyings[i] = strings.clone(v, ctx.allocator)
		}
	}

	res := Command_Resource{
		program_idx      = prog_idx,
		dynamic_prog_idx = -1,
		vert_src         = saved_vert,
		frag_src         = saved_frag,
		defines          = saved_defs,
		attrib_locations = saved_alocs,
		tf_varyings      = saved_varyings,
		tf_mode          = desc.tf_mode,
		internal_vao     = internal_vao,
		explicit_vao     = desc.vao,
		elements         = desc.elements,
		attributes       = clone_attributes(ctx, desc.attributes),
		uniforms         = uniforms,
		uniform_locs     = uniform_locs,
		ubos             = ubos,
		ubo_indices      = ubo_indices,
		state            = desc.state,
		primitive        = desc.primitive,
		count            = desc.count,
		offset           = desc.offset,
		instances        = desc.instances,
		has_tf           = len(desc.tf_varyings) > 0,
		profile          = desc.profile,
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
	if res.dynamic_prog_idx >= 0 {
		program_release(ctx, res.dynamic_prog_idx)
	}
	if len(res.vert_src) > 0 {
		delete(res.vert_src, ctx.allocator)
	}
	if len(res.frag_src) > 0 {
		delete(res.frag_src, ctx.allocator)
	}
	for d in res.defines {
		delete(d.name, ctx.allocator)
		delete(d.value, ctx.allocator)
	}
	if len(res.defines) > 0 {
		delete(res.defines, ctx.allocator)
	}
	for al in res.attrib_locations {
		delete(al.name, ctx.allocator)
	}
	if len(res.attrib_locations) > 0 {
		delete(res.attrib_locations, ctx.allocator)
	}
	for v in res.tf_varyings {
		delete(v, ctx.allocator)
	}
	if len(res.tf_varyings) > 0 {
		delete(res.tf_varyings, ctx.allocator)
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
		if cmd.dynamic_prog_idx >= 0 {
			if cmd.dynamic_prog_idx >= len(ctx.programs) ||
			   !ctx.programs[cmd.dynamic_prog_idx].alive ||
			   ctx.programs[cmd.dynamic_prog_idx].gl_id == 0 {
				if cmd.dynamic_prog_idx < len(ctx.programs) && ctx.programs[cmd.dynamic_prog_idx].alive {
					program_release(ctx, cmd.dynamic_prog_idx)
				}
				cmd.dynamic_prog_idx = -1
			}
		}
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
					vres.bound_ebo_gl = 0
					vres.const_attrib_count = 0
					if gl_vao != 0 {
						configure_vao_attributes(
							ctx,
							gl_vao,
							cmd.program_idx,
							cmd.attributes,
							cmd.elements,
							&vres.bound_ebo_gl,
							&vres.const_attribs,
							&vres.const_attrib_count,
						)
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

resolve_command_program :: proc(ctx: ^Context, cmd: ^Command_Resource) -> int {
	if cmd.program_idx >= 0 {
		return cmd.program_idx
	}
	v_src := len(cmd.vert_src) > 0 ? cmd.vert_src : ctx.scoped_vert_src
	f_src := len(cmd.frag_src) > 0 ? cmd.frag_src : ctx.scoped_frag_src
	if len(v_src) > 0 && len(f_src) > 0 {
		if cmd.dynamic_prog_idx >= 0 && cmd.dynamic_prog_idx < len(ctx.programs) {
			cur := &ctx.programs[cmd.dynamic_prog_idx]
			if cur.alive && cur.gl_id != 0 && cur.vert_src == v_src && cur.frag_src == f_src &&
			   cur.tf_mode == cmd.tf_mode &&
			   defines_equal(cur.defines, cmd.defines) &&
			   attrib_locations_equal(cur.attrib_locations, cmd.attrib_locations) &&
			   tf_varyings_equal(cur.tf_varyings, cmd.tf_varyings) {
				return cmd.dynamic_prog_idx
			}
		}
		idx, ok := program_acquire(ctx, v_src, f_src, cmd.tf_varyings, cmd.tf_mode, cmd.defines, cmd.attrib_locations)
		if !ok {
			return -1
		}
		if cmd.dynamic_prog_idx >= 0 {
			program_release(ctx, cmd.dynamic_prog_idx)
		}
		cmd.dynamic_prog_idx = idx
		return idx
	}
	return ctx.scoped_program
}

pin_texture_unit_masked :: proc(ctx: ^Context, tex: Texture_Handle, sampler: Sampler_Handle, pinned_mask: ^u32) -> (i32, bool) {
	unit, ok := bind_texture_unit(ctx, tex, sampler)
	if !ok {
		return -1, false
	}
	bit := u32(1) << u32(unit)
	if (pinned_mask^ & bit) != 0 {
		if ctx.texture_units[unit].bind_count > 0 {
			ctx.texture_units[unit].bind_count -= 1
		}
	} else {
		pinned_mask^ |= bit
	}
	return unit, true
}

release_pinned_texture_units :: proc(ctx: ^Context, pinned_mask: u32) {
	if pinned_mask == 0 {
		return
	}
	for i in 0 ..< MAX_TEXTURE_UNITS {
		if (pinned_mask & (u32(1) << u32(i))) != 0 {
			if ctx.texture_units[i].bind_count > 0 {
				ctx.texture_units[i].bind_count -= 1
			}
		}
	}
}

upload_uniform_at_loc :: proc(
	ctx: ^Context,
	prog_idx: int,
	loc: i32,
	u: Uniform_Binding,
	pinned_mask: ^u32,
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
	case [2]bool:
		b.uniform_2i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0)
	case [3]bool:
		b.uniform_3i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0, v[2] ? 1 : 0)
	case [4]bool:
		b.uniform_4i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0, v[2] ? 1 : 0, v[3] ? 1 : 0)
	case []bool:
		if len(v) > 0 {
			stack_i: [64]i32
			vals: []i32
			heap_i: []i32
			if len(v) <= len(stack_i) {
				vals = stack_i[:len(v)]
			} else {
				heap_i = make([]i32, len(v), ctx.allocator)
				vals = heap_i
			}
			defer if len(heap_i) > 0 { delete(heap_i, ctx.allocator) }
			for bv, i in v {
				vals[i] = bv ? 1 : 0
			}
			b.uniform_1iv(b, loc, vals)
		}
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
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_1uiv(b, loc, arr)
	case [][2]u32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_2uiv(b, loc, arr)
	case [][3]u32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_3uiv(b, loc, arr)
	case [][4]u32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_4uiv(b, loc, arr)
	case []matrix[2, 2]f32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat2v(b, loc, arr)
	case []matrix[3, 3]f32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat3v(b, loc, arr)
	case []matrix[4, 4]f32:
		arr := v
		if ctx.limits.is_webgl2 {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat4v(b, loc, arr)
	case Texture_Handle:
		check_texture_feedback_loop(ctx, v)
		if unit, ok := pin_texture_unit_masked(ctx, v, u.sampler, pinned_mask); ok {
			b.uniform_1i(b, loc, unit)
		}
	case Framebuffer_Handle:
		tex := framebuffer_color_texture(ctx, v, 0)
		if tex.id != 0 {
			check_texture_feedback_loop(ctx, tex)
			if unit, ok := pin_texture_unit_masked(ctx, tex, u.sampler, pinned_mask); ok {
				b.uniform_1i(b, loc, unit)
			}
		}
	case Framebuffer_Cube_Handle:
		tex := framebuffer_cube_color_texture(ctx, v, 0)
		if tex.id != 0 {
			check_texture_feedback_loop(ctx, tex)
			if unit, ok := pin_texture_unit_masked(ctx, tex, u.sampler, pinned_mask); ok {
				b.uniform_1i(b, loc, unit)
			}
		}
	}
}

upload_uniform :: proc(
	ctx: ^Context,
	prog_idx: int,
	u: Uniform_Binding,
	pinned_mask: ^u32,
) {
	loc := program_uniform_location(ctx, prog_idx, u.name)
	upload_uniform_at_loc(ctx, prog_idx, loc, u, pinned_mask)
}

UBO_Slot_Tracker :: struct {
	blocks: [MAX_UBO_BINDINGS]i32,
	count:  u32,
}

bind_ubo_at_index :: proc(ctx: ^Context, prog_gl: u32, block_idx: i32, ubo: UBO_Binding, tracker: ^UBO_Slot_Tracker) {
	if block_idx < 0 {
		return
	}
	buf_res, bok := pool_get(&ctx.buffers, Handle(ubo.buffer))
	if !bok {
		return
	}
	max_slots := u32(min(ctx.limits.max_ubo_bindings, i32(MAX_UBO_BINDINGS)))
	slot: u32 = max_slots
	for i in u32(0) ..< tracker.count {
		if tracker.blocks[i] == block_idx {
			slot = i
			break
		}
	}
	if slot == max_slots {
		if tracker.count >= max_slots {
			return
		}
		slot = tracker.count
		tracker.blocks[slot] = block_idx
		tracker.count += 1
	}
	b := &ctx.backend
	b.uniform_block_binding(b, prog_gl, u32(block_idx), slot)
	if ubo.size > 0 {
		b.bind_buffer_range(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id, ubo.offset, ubo.size)
	} else if ubo.offset > 0 && buf_res.size > ubo.offset {
		b.bind_buffer_range(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id, ubo.offset, buf_res.size - ubo.offset)
	} else {
		b.bind_buffer_base(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id)
	}
}

bind_ubo_list :: proc(ctx: ^Context, prog_idx: int, ubos: []UBO_Binding, tracker: ^UBO_Slot_Tracker) {
	if len(ubos) == 0 || prog_idx < 0 {
		return
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	for ubo in ubos {
		block_idx := program_ubo_index(ctx, prog_idx, ubo.block_name)
		bind_ubo_at_index(ctx, prog_gl, block_idx, ubo, tracker)
	}
}

bind_cmd_ubos :: proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, tracker: ^UBO_Slot_Tracker) {
	if len(cmd.ubos) == 0 || prog_idx < 0 {
		return
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	use_cached := prog_idx == cmd.program_idx && len(cmd.ubo_indices) == len(cmd.ubos)
	for ubo, i in cmd.ubos {
		block_idx := use_cached ? cmd.ubo_indices[i] : program_ubo_index(ctx, prog_idx, ubo.block_name)
		bind_ubo_at_index(ctx, prog_gl, block_idx, ubo, tracker)
	}
}

state_overrides_empty :: proc(ov: State_Overrides) -> bool {
	return ov.depth == nil && ov.blend == nil && ov.stencil == nil &&
	       ov.cull == nil && ov.front_face == nil && ov.polygon_offset == nil &&
	       ov.color_mask == nil && ov.dither == nil && ov.line_width == nil &&
	       ov.sample == nil && ov.scissor == nil && ov.viewport == nil &&
	       ov.framebuffer == nil && ov.rasterizer_discard == nil
}

merge_dynamic_attr :: proc(
	ctx: ^Context,
	prog_idx: int,
	dst: ^[MAX_VERTEX_ATTRIBS]Attribute_Desc,
	dst_locs: ^[MAX_VERTEX_ATTRIBS]i32,
	n: ^int,
	a: Attribute_Desc,
) {
	loc := a.location
	if len(a.name) > 0 && prog_idx >= 0 {
		loc = program_attrib_location(ctx, prog_idx, a.name)
	}
	for i in 0 ..< n^ {
		same := (loc >= 0 && dst_locs[i] == loc) || (len(a.name) > 0 && dst[i].name == a.name)
		if same {
			dst[i] = a
			dst_locs[i] = loc
			return
		}
	}
	if n^ < MAX_VERTEX_ATTRIBS {
		dst[n^] = a
		dst_locs[n^] = loc
		n^ += 1
	}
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
		stack_locs: [MAX_VERTEX_ATTRIBS]i32
		n := 0
		for a in ctx.scoped_attribs {
			merge_dynamic_attr(ctx, prog_idx, &stack_attrs, &stack_locs, &n, a)
		}
		if active_vao.id != 0 {
			if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
				for a in vres.attributes {
					merge_dynamic_attr(ctx, prog_idx, &stack_attrs, &stack_locs, &n, a)
				}
			}
		} else if cmd != nil && len(cmd.attributes) > 0 {
			for a in cmd.attributes {
				merge_dynamic_attr(ctx, prog_idx, &stack_attrs, &stack_locs, &n, a)
			}
		}
		if args != nil {
			for a in args.attributes {
				merge_dynamic_attr(ctx, prog_idx, &stack_attrs, &stack_locs, &n, a)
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
		apply_vao_const_attribs(ctx, vres)
		desired_ebo_gl: u32 = 0
		if active_elements.id != 0 {
			el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
			if !eok {
				return {}, {}, false
			}
			desired_ebo_gl = el_res.gl_id
		}
		if desired_ebo_gl != vres.bound_ebo_gl {
			ctx.backend.bind_buffer(&ctx.backend, GL_ELEMENT_ARRAY_BUFFER, desired_ebo_gl)
			vres.bound_ebo_gl = desired_ebo_gl
		}
	} else {
		bind_vao_cached(ctx, ctx.empty_vao)
		ebo_gl: u32 = 0
		if active_elements.id != 0 {
			el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
			if !eok {
				return {}, {}, false
			}
			ebo_gl = el_res.gl_id
		}
		ctx.backend.bind_buffer(&ctx.backend, GL_ELEMENT_ARRAY_BUFFER, ebo_gl)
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
	if active_elements.id != 0 {
		if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
			prim = el_res.primitive
		}
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if p, ok_p := vres.primitive.?; ok_p {
				prim = p
			}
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
	if active_elements.id != 0 {
		if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
			count = el_res.count
		}
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if c, ok_c := vres.count.?; ok_c {
				count = c
			}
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

	has_instances := false
	instances: i32 = -1
	if inst, ok_i := ctx.scoped_instances.?; ok_i {
		instances = inst
		has_instances = true
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if inst, ok_i := vres.instances.?; ok_i {
				instances = inst
				has_instances = true
			}
		}
	}
	if cmd != nil {
		if inst, ok_i := cmd.instances.?; ok_i {
			instances = inst
			has_instances = true
		}
	}
	if args != nil {
		if inst, ok_i := args.instances.?; ok_i {
			instances = inst
			has_instances = true
		}
	}

	if count <= 0 || (has_instances && instances == 0) {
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
		if has_instances && instances > 0 {
			b.draw_elements_instanced(b, gl_mode, count, gl_idx, byte_off, instances)
		} else {
			b.draw_elements(b, gl_mode, count, gl_idx, byte_off)
		}
	} else {
		if has_instances && instances > 0 {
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

	want_cpu := command_wants_profile(ctx, cmd)
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}

	prog_idx := resolve_command_program(ctx, cmd)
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

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &pinned_mask)
	}
	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u, i in cmd.uniforms {
		if use_cached {
			upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[i], u, &pinned_mask)
		} else {
			upload_uniform(ctx, prog_idx, u, &pinned_mask)
		}
	}
	if args != nil {
		for u in args.uniforms {
			upload_uniform(ctx, prog_idx, u, &pinned_mask)
		}
	}

	ubo_tracker: UBO_Slot_Tracker
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_tracker)
	bind_cmd_ubos(ctx, prog_idx, cmd, &ubo_tracker)
	if args != nil {
		bind_ubo_list(ctx, prog_idx, args.ubos, &ubo_tracker)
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

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &pinned_mask)
	}
	if args != nil {
		for u in args.uniforms {
			upload_uniform(ctx, prog_idx, u, &pinned_mask)
		}
	}

	ubo_tracker: UBO_Slot_Tracker
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_tracker)
	if args != nil {
		bind_ubo_list(ctx, prog_idx, args.ubos, &ubo_tracker)
	}

	active_vao, active_elements, gok := bind_geometry_for_draw(ctx, prog_idx, nil, args)
	if !gok {
		return false
	}

	timer_q: u32 = 0
	timer_started := false
	if ctx.profile_scope_depth > 0 {
		timer_q, timer_started = timer_begin_gpu(ctx)
	}
	draw_ok := issue_draw_call(ctx, nil, args, active_vao, active_elements)
	if timer_started {
		timer_end_gpu(ctx, timer_q, {}, false)
	}
	return draw_ok
}

draw_batch_count :: proc(ctx: ^Context, handle: Command_Handle, count: int) -> bool {
	if count <= 0 {
		return true
	}
	stack_items: [64]Draw_Args
	if count <= len(stack_items) {
		return draw_batch(ctx, handle, stack_items[:count])
	}
	heap_items := make([]Draw_Args, count, ctx.allocator)
	defer delete(heap_items, ctx.allocator)
	return draw_batch(ctx, handle, heap_items)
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

	want_cpu := command_wants_profile(ctx, cmd)
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}

	prog_idx := resolve_command_program(ctx, cmd)
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive {
		set_error(ctx, "draw_batch command has no active shader program")
		return false
	}

	base_state := apply_state_overrides(ctx, ctx.next_state, cmd.state)
	sync_pipeline_state(ctx, base_state)
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	base_pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, base_pinned_mask)

	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u in ctx.scoped_uniforms {
		upload_uniform(ctx, prog_idx, u, &base_pinned_mask)
	}
	for u, i in cmd.uniforms {
		if use_cached {
			upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[i], u, &base_pinned_mask)
		} else {
			upload_uniform(ctx, prog_idx, u, &base_pinned_mask)
		}
	}

	restore_base_uniform := proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, use_cached: bool, name: string, mask: ^u32) {
		for k := len(cmd.uniforms) - 1; k >= 0; k -= 1 {
			if cmd.uniforms[k].name == name {
				if use_cached {
					upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[k], cmd.uniforms[k], mask)
				} else {
					upload_uniform(ctx, prog_idx, cmd.uniforms[k], mask)
				}
				return
			}
		}
		for k := len(ctx.scoped_uniforms) - 1; k >= 0; k -= 1 {
			if ctx.scoped_uniforms[k].name == name {
				upload_uniform(ctx, prog_idx, ctx.scoped_uniforms[k], mask)
				return
			}
		}
	}

	restore_base_ubo := proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, block_name: string, base_tracker: ^UBO_Slot_Tracker) {
		prog_gl := ctx.programs[prog_idx].gl_id
		use_cached_ubo := prog_idx == cmd.program_idx && len(cmd.ubo_indices) == len(cmd.ubos)
		for k := len(cmd.ubos) - 1; k >= 0; k -= 1 {
			if cmd.ubos[k].block_name == block_name {
				block_idx := use_cached_ubo ? cmd.ubo_indices[k] : program_ubo_index(ctx, prog_idx, block_name)
				tmp := base_tracker^
				bind_ubo_at_index(ctx, prog_gl, block_idx, cmd.ubos[k], &tmp)
				return
			}
		}
		for k := len(ctx.scoped_ubos) - 1; k >= 0; k -= 1 {
			if ctx.scoped_ubos[k].block_name == block_name {
				block_idx := program_ubo_index(ctx, prog_idx, block_name)
				tmp := base_tracker^
				bind_ubo_at_index(ctx, prog_gl, block_idx, ctx.scoped_ubos[k], &tmp)
				return
			}
		}
	}

	base_ubo_tracker: UBO_Slot_Tracker
	bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &base_ubo_tracker)
	bind_cmd_ubos(ctx, prog_idx, cmd, &base_ubo_tracker)

	base_vao, base_elements, base_gok := bind_geometry_for_draw(ctx, prog_idx, cmd, nil)
	if !base_gok {
		return false
	}

	prev_had_state_override := false
	prev_had_geom_override := false
	prev_uniforms: []Uniform_Binding
	prev_ubos: []UBO_Binding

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

		if len(prev_uniforms) > 0 {
			for pu, pi in prev_uniforms {
				dup := false
				for pj in 0 ..< pi {
					if prev_uniforms[pj].name == pu.name {
						dup = true
						break
					}
				}
				if dup {
					continue
				}
				overridden_now := false
				for cu in item.uniforms {
					if cu.name == pu.name {
						overridden_now = true
						break
					}
				}
				if !overridden_now {
					restore_base_uniform(ctx, prog_idx, cmd, use_cached, pu.name, &base_pinned_mask)
				}
			}
		}

		item_pinned_mask: u32 = 0
		if len(item.uniforms) > 0 {
			for u in item.uniforms {
				upload_uniform(ctx, prog_idx, u, &item_pinned_mask)
			}
		}
		prev_uniforms = item.uniforms

		if len(prev_ubos) > 0 {
			for pubo, pi in prev_ubos {
				dup := false
				for pj in 0 ..< pi {
					if prev_ubos[pj].block_name == pubo.block_name {
						dup = true
						break
					}
				}
				if dup {
					continue
				}
				overridden_now := false
				for cubo in item.ubos {
					if cubo.block_name == pubo.block_name {
						overridden_now = true
						break
					}
				}
				if !overridden_now {
					restore_base_ubo(ctx, prog_idx, cmd, pubo.block_name, &base_ubo_tracker)
				}
			}
		}
		if len(item.ubos) > 0 {
			item_ubo_tracker := base_ubo_tracker
			bind_ubo_list(ctx, prog_idx, item.ubos, &item_ubo_tracker)
		}
		prev_ubos = item.ubos

		has_geom := item.vao != nil || item.elements != nil || len(item.attributes) > 0
		active_vao := base_vao
		active_elements := base_elements
		if has_geom {
			av, ae, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, item)
			if !gok {
				release_pinned_texture_units(ctx, item_pinned_mask)
				return false
			}
			active_vao = av
			active_elements = ae
			prev_had_geom_override = true
		} else if prev_had_geom_override {
			av, ae, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, nil)
			if !gok {
				release_pinned_texture_units(ctx, item_pinned_mask)
				return false
			}
			active_vao = av
			active_elements = ae
			prev_had_geom_override = false
		}

		draw_ok := issue_draw_call(ctx, cmd, item, active_vao, active_elements)
		release_pinned_texture_units(ctx, item_pinned_mask)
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
	if ctx.context_lost {
		return false
	}
	if ctx.scope_depth >= MAX_SCOPE_DEPTH {
		set_error(ctx, "scope stack overflow")
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		return false
	}

	want_scope_profile := command_wants_profile(ctx, cmd)
	frame := &ctx.scope_stack[ctx.scope_depth]
	frame^ = Scope_Frame{
		prev_state          = ctx.next_state,
		prev_program        = ctx.scoped_program,
		prev_vert_src       = ctx.scoped_vert_src,
		prev_frag_src       = ctx.scoped_frag_src,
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
	if len(cmd.vert_src) > 0 {
		ctx.scoped_vert_src = cmd.vert_src
	}
	if len(cmd.frag_src) > 0 {
		ctx.scoped_frag_src = cmd.frag_src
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
	if cmd.explicit_vao.id == 0 && cmd.internal_vao.id == 0 && len(cmd.attributes) > 0 {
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
	ctx.scoped_vert_src = frame.prev_vert_src
	ctx.scoped_frag_src = frame.prev_frag_src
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
		end_q := len(ctx.timer.pending_queries)
		if end_q > frame.profile_query_start {
			append(&ctx.timer.pending_stats, Pending_Timer_Stat{
				cmd         = frame.profile_cmd,
				start_query = frame.profile_query_start,
				end_query   = end_q,
				sum_ns      = frame.profile_sum_ns,
				disjoint    = frame.profile_disjoint,
			})
		} else if frame.profile_had_gpu && !frame.profile_disjoint {
			if scmd, ok := pool_get(&ctx.commands, Handle(frame.profile_cmd)); ok {
				scmd.stats.gpu_time_ns += frame.profile_sum_ns
				scmd.stats.gpu_samples += 1
			}
		}
		if scmd, ok := pool_get(&ctx.commands, Handle(frame.profile_cmd)); ok {
			scmd.stats.draw_count += 1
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
