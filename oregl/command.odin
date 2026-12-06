package oregl

import "core:fmt"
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
	label:       string,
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
	label:            string,
	stats:            Command_Stats,
}

@(private="package")
command_wants_profile :: proc(ctx: ^Context, cmd: ^Command_Resource) -> bool {
	if p, has := cmd.profile.?; has {
		return p
	}
	return ctx.profiling_enabled
}

@(private="package")
clone_uniform_value :: proc(ctx: ^Context, val: Uniform_Value) -> Uniform_Value {
	switch v in val {
	case []bool:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][2]bool:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][3]bool:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case [][4]bool:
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
	case []matrix[2, 3]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[3, 2]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[2, 4]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[4, 2]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[3, 4]f32:
		return len(v) > 0 ? slice.clone(v, ctx.allocator) : nil
	case []matrix[4, 3]f32:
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

@(private="package")
free_uniform_value :: proc(ctx: ^Context, val: Uniform_Value) {
	switch v in val {
	case []bool:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][2]bool:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][3]bool:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case [][4]bool:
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
	case []matrix[2, 3]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[3, 2]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[2, 4]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[4, 2]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[3, 4]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case []matrix[4, 3]f32:
		if len(v) > 0 { delete(v, ctx.allocator) }
	case f32, [2]f32, [3]f32, [4]f32, i32, [2]i32, [3]i32, [4]i32, u32, [2]u32, [3]u32, [4]u32,
		bool, [2]bool, [3]bool, [4]bool,
		matrix[2, 2]f32, matrix[3, 3]f32, matrix[4, 4]f32,
		matrix[2, 3]f32, matrix[3, 2]f32, matrix[2, 4]f32, matrix[4, 2]f32, matrix[3, 4]f32, matrix[4, 3]f32,
		Texture_Handle, Framebuffer_Handle, Framebuffer_Cube_Handle:
	}
}

@(private="package")
clone_uniform_bindings :: proc(ctx: ^Context, src: []Uniform_Binding) -> []Uniform_Binding {
	count := 0
	for u in src {
		if len(u.name) > 0 {
			count += 1
		}
	}
	if count == 0 {
		return nil
	}
	dst := make([]Uniform_Binding, count, ctx.allocator)
	idx := 0
	for u in src {
		if len(u.name) == 0 {
			continue
		}
		dst[idx] = u
		dst[idx].name = strings.clone(u.name, ctx.allocator)
		dst[idx].value = clone_uniform_value(ctx, u.value)
		idx += 1
	}
	return dst
}

@(private="package")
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

@(private="package")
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

@(private="package")
free_ubo_bindings :: proc(ctx: ^Context, list: []UBO_Binding) {
	if len(list) == 0 {
		return
	}
	for u in list {
		delete(u.block_name, ctx.allocator)
	}
	delete(list, ctx.allocator)
}

@(private="package")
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

@(private="package")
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
	if ctx.context_lost {
		set_error(ctx, "cannot create command while context is lost")
		return {}, false
	}
	if desc.vao.id != 0 && len(desc.attributes) > 0 {
		report_misuse(ctx, .Draw, "command_create cannot specify both vao and attributes")
		return {}, false
	}
	if desc.vao.id != 0 {
		if _, vok := pool_get(&ctx.vaos, Handle(desc.vao)); !vok {
			report_misuse(ctx, .Draw, "command_create called with invalid VAO handle")
			return {}, false
		}
	}
	if desc.elements.id != 0 {
		if _, eok := pool_get(&ctx.elements, Handle(desc.elements)); !eok {
			report_misuse(ctx, .Draw, "command_create called with invalid Elements handle")
			return {}, false
		}
	}
	if c, has_c := desc.count.?; has_c && c < 0 {
		report_misuse(ctx, .Draw, "command_create count cannot be negative")
		return {}, false
	}
	if o, has_o := desc.offset.?; has_o && o < 0 {
		report_misuse(ctx, .Draw, "command_create offset cannot be negative")
		return {}, false
	}
	if inst, has_i := desc.instances.?; has_i && inst < 0 {
		report_misuse(ctx, .Draw, "command_create instances cannot be negative")
		return {}, false
	}
	if !validate_shader_defines(ctx, desc.defines) {
		return {}, false
	}
	if len(desc.attributes) > 0 && !validate_vao_attributes(ctx, -1, desc.attributes, desc.elements, true, true) {
		return {}, false
	}

	prog_idx := -1
	if len(desc.vert) > 0 && len(desc.frag) > 0 {
		idx, ok := program_acquire(ctx, desc.vert, desc.frag, desc.tf_varyings, desc.tf_mode, desc.defines, desc.attrib_locations, desc.label)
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
			return {}, false
		}
		vres.attributes = clone_attributes(ctx, desc.attributes)
		if len(desc.label) > 0 {
			apply_object_label(ctx, GL_VERTEX_ARRAY, gl_vao, desc.label)
		}
		internal_vao = VAO_Handle(pool_alloc(&ctx.vaos, vres))
		ctx.stats.vao_count += 1
	}
	if prog_idx >= 0 && len(desc.label) > 0 {
		apply_object_label(ctx, GL_PROGRAM, ctx.programs[prog_idx].gl_id, desc.label)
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

	saved_vert := len(desc.vert) > 0 ? strings.clone(desc.vert, ctx.allocator) : ""
	saved_frag := len(desc.frag) > 0 ? strings.clone(desc.frag, ctx.allocator) : ""
	saved_defs: []Shader_Define
	if len(desc.defines) > 0 {
		saved_defs = make([]Shader_Define, len(desc.defines), ctx.allocator)
		for d, i in desc.defines {
			saved_defs[i] = Shader_Define{
				name  = strings.clone(d.name, ctx.allocator),
				value = strings.clone(d.value, ctx.allocator),
			}
		}
	}
	saved_alocs: []Attrib_Location_Binding
	if len(desc.attrib_locations) > 0 {
		saved_alocs = make([]Attrib_Location_Binding, len(desc.attrib_locations), ctx.allocator)
		for al, i in desc.attrib_locations {
			saved_alocs[i] = Attrib_Location_Binding{
				name     = strings.clone(al.name, ctx.allocator),
				location = al.location,
			}
		}
	}
	saved_varyings: []string
	if len(desc.tf_varyings) > 0 {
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
		label            = len(desc.label) > 0 ? strings.clone(desc.label, ctx.allocator) : "",
	}

	handle := Command_Handle(pool_alloc(&ctx.commands, res))
	ctx.stats.command_count += 1
	return handle, true
}

command_destroy :: proc(ctx: ^Context, handle: Command_Handle) {
	res, ok := pool_free(&ctx.commands, Handle(handle))
	if !ok {
		report_misuse(ctx, .Draw, "command_destroy called with invalid or already-destroyed handle")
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
	if len(res.label) > 0 {
		delete(res.label, ctx.allocator)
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

@(private="package")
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
			if len(cmd.label) > 0 && cmd.program_idx < len(ctx.programs) && ctx.programs[cmd.program_idx].alive {
				apply_object_label(ctx, GL_PROGRAM, ctx.programs[cmd.program_idx].gl_id, cmd.label)
			}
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
						apply_object_label(ctx, GL_VERTEX_ARRAY, gl_vao, cmd.label)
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

@(private="package")
check_texture_feedback_loop :: proc(ctx: ^Context, tex: Texture_Handle) -> bool {
	if effective_validation_mode(ctx) == .Off || ctx.current_state.framebuffer.id == 0 || tex.id == 0 {
		return true
	}
	if fb, ok := pool_get(&ctx.framebuffers, Handle(ctx.current_state.framebuffer)); ok {
		for i in 0 ..< fb.color_count {
			if fb.color_textures[i] == tex {
				report_misuse(ctx, .Framebuffer, "texture feedback loop: texture is bound to active draw framebuffer")
				return false
			}
		}
		if fb.depth_texture == tex {
			report_misuse(ctx, .Framebuffer, "texture feedback loop: depth texture is bound to active draw framebuffer")
			return false
		}
	}
	return true
}

@(private="package")
is_signed_int_texture_format :: proc(fmt: Texture_Format) -> bool {
	return fmt == .R32I || fmt == .RG32I || fmt == .RGBA32I
}

@(private="package")
is_unsigned_int_texture_format :: proc(fmt: Texture_Format) -> bool {
	return fmt == .R32UI || fmt == .RG32UI || fmt == .RGBA32UI || fmt == .RGBA8UI || fmt == .RGBA16UI
}

@(private="package")
validate_sampler_texture_compat :: proc(
	ctx: ^Context,
	gl_type: GL_Enum,
	tex: Texture_Handle,
	sampler: Sampler_Handle,
	uniform_name: string,
) -> bool {
	if effective_validation_mode(ctx) == .Off || gl_type == 0 {
		return true
	}
	tres, tok := pool_get(&ctx.textures, Handle(tex))
	if !tok {
		report_misuse(ctx, .Resource, "invalid texture handle bound to sampler uniform")
		return false
	}

	expected_target: Texture_Target
	want_signed := false
	want_unsigned := false
	want_shadow := false
	is_sampler := true

	switch gl_type {
	case GL_SAMPLER_2D:
		expected_target = .Tex_2D
	case GL_SAMPLER_3D:
		expected_target = .Tex_3D
	case GL_SAMPLER_CUBE:
		expected_target = .Tex_Cube
	case GL_SAMPLER_2D_ARRAY:
		expected_target = .Tex_2D_Array
	case GL_SAMPLER_2D_SHADOW:
		expected_target = .Tex_2D
		want_shadow = true
	case GL_SAMPLER_CUBE_SHADOW:
		expected_target = .Tex_Cube
		want_shadow = true
	case GL_SAMPLER_2D_ARRAY_SHADOW:
		expected_target = .Tex_2D_Array
		want_shadow = true
	case GL_INT_SAMPLER_2D:
		expected_target = .Tex_2D
		want_signed = true
	case GL_INT_SAMPLER_3D:
		expected_target = .Tex_3D
		want_signed = true
	case GL_INT_SAMPLER_CUBE:
		expected_target = .Tex_Cube
		want_signed = true
	case GL_INT_SAMPLER_2D_ARRAY:
		expected_target = .Tex_2D_Array
		want_signed = true
	case GL_UNSIGNED_INT_SAMPLER_2D:
		expected_target = .Tex_2D
		want_unsigned = true
	case GL_UNSIGNED_INT_SAMPLER_3D:
		expected_target = .Tex_3D
		want_unsigned = true
	case GL_UNSIGNED_INT_SAMPLER_CUBE:
		expected_target = .Tex_Cube
		want_unsigned = true
	case GL_UNSIGNED_INT_SAMPLER_2D_ARRAY:
		expected_target = .Tex_2D_Array
		want_unsigned = true
	case:
		is_sampler = false
	}

	if !is_sampler {
		msg := fmt.aprintf("texture bound to non-sampler uniform '%s'", uniform_name, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}
	if tres.target != expected_target {
		msg := fmt.aprintf("texture target mismatch for sampler uniform '%s'", uniform_name, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}

	info := texture_format_info(tres.format)
	if want_signed {
		if !is_signed_int_texture_format(tres.format) {
			msg := fmt.aprintf("signed integer sampler uniform '%s' requires a signed integer texture format", uniform_name, allocator = ctx.allocator)
			defer delete(msg, ctx.allocator)
			report_misuse(ctx, .Shader, msg)
			return false
		}
	} else if want_unsigned {
		if !is_unsigned_int_texture_format(tres.format) {
			msg := fmt.aprintf("unsigned integer sampler uniform '%s' requires an unsigned integer texture format", uniform_name, allocator = ctx.allocator)
			defer delete(msg, ctx.allocator)
			report_misuse(ctx, .Shader, msg)
			return false
		}
	} else if info.is_integer {
		msg := fmt.aprintf("floating-point sampler uniform '%s' cannot sample an integer texture format", uniform_name, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}

	eff_compare := tres.compare_mode
	if sampler.id != 0 {
		if sres, sok := pool_get(&ctx.samplers, Handle(sampler)); sok {
			eff_compare = sres.compare_mode
		}
	}
	if want_shadow {
		if !info.is_depth || !eff_compare {
			msg := fmt.aprintf("shadow sampler uniform '%s' requires a depth texture with compare_mode = true", uniform_name, allocator = ctx.allocator)
			defer delete(msg, ctx.allocator)
			report_misuse(ctx, .Shader, msg)
			return false
		}
	} else if info.is_depth && eff_compare {
		msg := fmt.aprintf("non-shadow sampler uniform '%s' bound to depth texture with compare_mode = true", uniform_name, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}

	return true
}

@(private="package")
validate_uniform_scalar_or_array_type :: proc(
	ctx: ^Context,
	info: Active_Uniform_Info,
	expected_type: GL_Enum,
	count: int,
	uniform_name: string,
	allow_bool_as_int: bool = false,
) -> bool {
	if effective_validation_mode(ctx) == .Off || info.gl_type == 0 {
		return true
	}
	type_ok := info.gl_type == expected_type || (allow_bool_as_int && info.gl_type == GL_BOOL && expected_type == GL_INT)
	if !type_ok {
		msg := fmt.aprintf("uniform '%s' type mismatch with declared shader uniform", uniform_name, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}
	if count > int(info.size) {
		msg := fmt.aprintf("uniform '%s' array length %d exceeds declared shader array size %d", uniform_name, count, info.size, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_misuse(ctx, .Shader, msg)
		return false
	}
	return true
}

@(private="package")
resolve_command_program :: proc(ctx: ^Context, cmd: ^Command_Resource) -> int {
	if cmd.program_idx >= 0 {
		return cmd.program_idx
	}
	v_src := len(cmd.vert_src) > 0 ? cmd.vert_src : ctx.scoped_vert_src
	f_src := len(cmd.frag_src) > 0 ? cmd.frag_src : ctx.scoped_frag_src
	if len(v_src) > 0 && len(f_src) > 0 {
		eff_defs := len(cmd.defines) > 0 ? cmd.defines : ctx.scoped_defines
		eff_alocs := len(cmd.attrib_locations) > 0 ? cmd.attrib_locations : ctx.scoped_attrib_locations
		eff_tf_mode := len(cmd.tf_varyings) > 0 ? cmd.tf_mode : Transform_Feedback_Mode.Interleaved
		if cmd.dynamic_prog_idx >= 0 && cmd.dynamic_prog_idx < len(ctx.programs) {
			cur := &ctx.programs[cmd.dynamic_prog_idx]
			if cur.alive && cur.gl_id != 0 &&
			   cur.raw_vert_src == v_src && cur.raw_frag_src == f_src &&
			   (!cur.uses_includes || cur.include_gen == ctx.include_gen) &&
			   cur.global_define_gen == ctx.global_define_gen &&
			   cur.tf_mode == eff_tf_mode &&
			   effective_defines_equal(cur.defines, ctx.global_defines[:], eff_defs) &&
			   attrib_locations_equal(cur.attrib_locations, eff_alocs) &&
			   tf_varyings_equal(cur.tf_varyings, cmd.tf_varyings) {
				return cmd.dynamic_prog_idx
			}
		}
		idx, ok := program_acquire(ctx, v_src, f_src, cmd.tf_varyings, eff_tf_mode, eff_defs, eff_alocs, cmd.label)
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

@(private="package")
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

@(private="package")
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

@(private="package")
uniform_list_contains :: proc(list: []Uniform_Binding, name: string) -> bool {
	if len(name) == 0 {
		return false
	}
	for u in list {
		if u.name == name {
			return true
		}
	}
	return false
}

@(private="package")
upload_uniform_at_loc :: proc(
	ctx: ^Context,
	prog_idx: int,
	loc: i32,
	u: Uniform_Binding,
	pinned_mask: ^u32,
) -> bool {
	if loc < 0 {
		program_warn_missing_uniform(ctx, prog_idx, u.name)
		return true
	}

	active_info, has_info := program_uniform_info(ctx, prog_idx, u.name)

	b := &ctx.backend
	switch v in u.value {
	case f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT, 1, u.name) {
			return false
		}
		b.uniform_1f(b, loc, v)
	case [2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC2, 1, u.name) {
			return false
		}
		b.uniform_2f(b, loc, v[0], v[1])
	case [3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC3, 1, u.name) {
			return false
		}
		b.uniform_3f(b, loc, v[0], v[1], v[2])
	case [4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC4, 1, u.name) {
			return false
		}
		b.uniform_4f(b, loc, v[0], v[1], v[2], v[3])
	case i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT, 1, u.name, true) {
			return false
		}
		b.uniform_1i(b, loc, v)
	case [2]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC2, 1, u.name) {
			return false
		}
		b.uniform_2i(b, loc, v[0], v[1])
	case [3]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC3, 1, u.name) {
			return false
		}
		b.uniform_3i(b, loc, v[0], v[1], v[2])
	case [4]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC4, 1, u.name) {
			return false
		}
		b.uniform_4i(b, loc, v[0], v[1], v[2], v[3])
	case u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT, 1, u.name) {
			return false
		}
		b.uniform_1ui(b, loc, v)
	case [2]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC2, 1, u.name) {
			return false
		}
		b.uniform_2ui(b, loc, v[0], v[1])
	case [3]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC3, 1, u.name) {
			return false
		}
		b.uniform_3ui(b, loc, v[0], v[1], v[2])
	case [4]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC4, 1, u.name) {
			return false
		}
		b.uniform_4ui(b, loc, v[0], v[1], v[2], v[3])
	case bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL, 1, u.name) {
			return false
		}
		b.uniform_1i(b, loc, v ? 1 : 0)
	case [2]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC2, 1, u.name) {
			return false
		}
		b.uniform_2i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0)
	case [3]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC3, 1, u.name) {
			return false
		}
		b.uniform_3i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0, v[2] ? 1 : 0)
	case [4]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC4, 1, u.name) {
			return false
		}
		b.uniform_4i(b, loc, v[0] ? 1 : 0, v[1] ? 1 : 0, v[2] ? 1 : 0, v[3] ? 1 : 0)
	case []bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL, len(v), u.name) {
			return false
		}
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
	case [][2]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC2, len(v), u.name) {
			return false
		}
		if len(v) > 0 {
			stack_i: [64][2]i32
			vals: [][2]i32
			heap_i: [][2]i32
			if len(v) <= len(stack_i) {
				vals = stack_i[:len(v)]
			} else {
				heap_i = make([][2]i32, len(v), ctx.allocator)
				vals = heap_i
			}
			defer if len(heap_i) > 0 { delete(heap_i, ctx.allocator) }
			for bv, i in v {
				vals[i] = {bv[0] ? 1 : 0, bv[1] ? 1 : 0}
			}
			b.uniform_2iv(b, loc, vals)
		}
	case [][3]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC3, len(v), u.name) {
			return false
		}
		if len(v) > 0 {
			stack_i: [64][3]i32
			vals: [][3]i32
			heap_i: [][3]i32
			if len(v) <= len(stack_i) {
				vals = stack_i[:len(v)]
			} else {
				heap_i = make([][3]i32, len(v), ctx.allocator)
				vals = heap_i
			}
			defer if len(heap_i) > 0 { delete(heap_i, ctx.allocator) }
			for bv, i in v {
				vals[i] = {bv[0] ? 1 : 0, bv[1] ? 1 : 0, bv[2] ? 1 : 0}
			}
			b.uniform_3iv(b, loc, vals)
		}
	case [][4]bool:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_BOOL_VEC4, len(v), u.name) {
			return false
		}
		if len(v) > 0 {
			stack_i: [64][4]i32
			vals: [][4]i32
			heap_i: [][4]i32
			if len(v) <= len(stack_i) {
				vals = stack_i[:len(v)]
			} else {
				heap_i = make([][4]i32, len(v), ctx.allocator)
				vals = heap_i
			}
			defer if len(heap_i) > 0 { delete(heap_i, ctx.allocator) }
			for bv, i in v {
				vals[i] = {bv[0] ? 1 : 0, bv[1] ? 1 : 0, bv[2] ? 1 : 0, bv[3] ? 1 : 0}
			}
			b.uniform_4iv(b, loc, vals)
		}
	case matrix[2, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2, 1, u.name) {
			return false
		}
		b.uniform_mat2(b, loc, v)
	case matrix[3, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3, 1, u.name) {
			return false
		}
		b.uniform_mat3(b, loc, v)
	case matrix[4, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4, 1, u.name) {
			return false
		}
		b.uniform_mat4(b, loc, v)
	case matrix[2, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3x2, 1, u.name) {
			return false
		}
		b.uniform_mat2x3(b, loc, v)
	case matrix[3, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2x3, 1, u.name) {
			return false
		}
		b.uniform_mat3x2(b, loc, v)
	case matrix[2, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4x2, 1, u.name) {
			return false
		}
		b.uniform_mat2x4(b, loc, v)
	case matrix[4, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2x4, 1, u.name) {
			return false
		}
		b.uniform_mat4x2(b, loc, v)
	case matrix[3, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4x3, 1, u.name) {
			return false
		}
		b.uniform_mat3x4(b, loc, v)
	case matrix[4, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3x4, 1, u.name) {
			return false
		}
		b.uniform_mat4x3(b, loc, v)
	case []f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT, len(v), u.name) {
			return false
		}
		b.uniform_1fv(b, loc, v)
	case [][2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC2, len(v), u.name) {
			return false
		}
		b.uniform_2fv(b, loc, v)
	case [][3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC3, len(v), u.name) {
			return false
		}
		b.uniform_3fv(b, loc, v)
	case [][4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_VEC4, len(v), u.name) {
			return false
		}
		b.uniform_4fv(b, loc, v)
	case []i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT, len(v), u.name, true) {
			return false
		}
		b.uniform_1iv(b, loc, v)
	case [][2]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC2, len(v), u.name) {
			return false
		}
		b.uniform_2iv(b, loc, v)
	case [][3]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC3, len(v), u.name) {
			return false
		}
		b.uniform_3iv(b, loc, v)
	case [][4]i32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_INT_VEC4, len(v), u.name) {
			return false
		}
		b.uniform_4iv(b, loc, v)
	case []u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_1uiv(b, loc, arr)
	case [][2]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC2, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_2uiv(b, loc, arr)
	case [][3]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC3, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_3uiv(b, loc, arr)
	case [][4]u32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_UNSIGNED_INT_VEC4, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_4uiv(b, loc, arr)
	case []matrix[2, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat2v(b, loc, arr)
	case []matrix[3, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat3v(b, loc, arr)
	case []matrix[4, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat4v(b, loc, arr)
	case []matrix[2, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3x2, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat2x3v(b, loc, arr)
	case []matrix[3, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2x3, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat3x2v(b, loc, arr)
	case []matrix[2, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4x2, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat2x4v(b, loc, arr)
	case []matrix[4, 2]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT2x4, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat4x2v(b, loc, arr)
	case []matrix[3, 4]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT4x3, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat3x4v(b, loc, arr)
	case []matrix[4, 3]f32:
		if has_info && !validate_uniform_scalar_or_array_type(ctx, active_info, GL_FLOAT_MAT3x4, len(v), u.name) {
			return false
		}
		arr := v
		if ctx.limits.is_webgl2 && !has_info {
			max_len := int(program_uniform_array_len(ctx, prog_idx, u.name))
			if max_len <= 0 {
				return true
			}
			if len(arr) > max_len {
				arr = arr[:max_len]
			}
		}
		b.uniform_mat4x3v(b, loc, arr)
	case Texture_Handle:
		if has_info && !validate_sampler_texture_compat(ctx, active_info.gl_type, v, u.sampler, u.name) {
			return false
		}
		if !check_texture_feedback_loop(ctx, v) {
			return false
		}
		unit, ok := pin_texture_unit_masked(ctx, v, u.sampler, pinned_mask)
		if !ok {
			return false
		}
		b.uniform_1i(b, loc, unit)
	case Framebuffer_Handle:
		tex := framebuffer_color_texture(ctx, v, 0)
		if tex.id == 0 {
			report_misuse(ctx, .Framebuffer, "Framebuffer_Handle uniform has no valid color texture attachment 0")
			return false
		}
		if has_info && !validate_sampler_texture_compat(ctx, active_info.gl_type, tex, u.sampler, u.name) {
			return false
		}
		if !check_texture_feedback_loop(ctx, tex) {
			return false
		}
		unit, ok := pin_texture_unit_masked(ctx, tex, u.sampler, pinned_mask)
		if !ok {
			return false
		}
		b.uniform_1i(b, loc, unit)
	case Framebuffer_Cube_Handle:
		tex := framebuffer_cube_color_texture(ctx, v, 0)
		if tex.id == 0 {
			report_misuse(ctx, .Framebuffer, "Framebuffer_Cube_Handle uniform has no valid cube color texture attachment 0")
			return false
		}
		if has_info && !validate_sampler_texture_compat(ctx, active_info.gl_type, tex, u.sampler, u.name) {
			return false
		}
		if !check_texture_feedback_loop(ctx, tex) {
			return false
		}
		unit, ok := pin_texture_unit_masked(ctx, tex, u.sampler, pinned_mask)
		if !ok {
			return false
		}
		b.uniform_1i(b, loc, unit)
	}
	return true
}

@(private="package")
upload_uniform :: proc(
	ctx: ^Context,
	prog_idx: int,
	u: Uniform_Binding,
	pinned_mask: ^u32,
) -> bool {
	if len(u.name) == 0 {
		return true
	}
	loc := program_uniform_location(ctx, prog_idx, u.name)
	return upload_uniform_at_loc(ctx, prog_idx, loc, u, pinned_mask)
}

@(private="package")
UBO_Slot_Tracker :: struct {
	blocks: [MAX_UBO_BINDINGS]i32,
	count:  u32,
}

@(private="package")
bind_ubo_at_index :: proc(ctx: ^Context, prog_idx: int, prog_gl: u32, block_idx: i32, ubo: UBO_Binding, tracker: ^UBO_Slot_Tracker) -> bool {
	if block_idx < 0 {
		program_warn_missing_ubo(ctx, prog_idx, ubo.block_name)
		return true
	}
	buf_res, bok := pool_get(&ctx.buffers, Handle(ubo.buffer))
	if !bok {
		report_misuse(ctx, .Draw, "UBO_Binding references an invalid buffer handle")
		return false
	}
	if buf_res.target == .Element_Array {
		report_misuse(ctx, .Draw, "Element_Array buffer cannot be bound as a uniform buffer")
		return false
	}
	if ubo.offset < 0 || ubo.size < 0 {
		report_misuse(ctx, .Draw, "UBO_Binding offset and size cannot be negative")
		return false
	}
	if ubo.offset > buf_res.size {
		report_misuse(ctx, .Draw, "UBO_Binding offset exceeds buffer size")
		return false
	}
	align := int(ctx.limits.uniform_buffer_offset_alignment)
	if align > 1 && (ubo.offset % align) != 0 {
		report_misuse(ctx, .Draw, "UBO_Binding offset is not aligned to uniform_buffer_offset_alignment")
		return false
	}
	eff_size := ubo.size > 0 ? ubo.size : buf_res.size - ubo.offset
	if eff_size <= 0 || eff_size > buf_res.size - ubo.offset {
		report_misuse(ctx, .Draw, "UBO_Binding range exceeds buffer size")
		return false
	}
	if effective_validation_mode(ctx) != .Off {
		active_ubo_size := int(program_ubo_data_size(ctx, prog_idx, block_idx))
		if active_ubo_size > 0 && eff_size < active_ubo_size {
			report_misuse(ctx, .Shader, "UBO_Binding size is smaller than shader uniform block data size")
			return false
		}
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
			report_misuse(ctx, .Draw, "UBO binding count exceeds max_ubo_bindings")
			return false
		}
		slot = tracker.count
		tracker.blocks[slot] = block_idx
		tracker.count += 1
	}
	b := &ctx.backend
	b.uniform_block_binding(b, prog_gl, u32(block_idx), slot)
	if ubo.size > 0 || ubo.offset > 0 {
		b.bind_buffer_range(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id, ubo.offset, eff_size)
	} else {
		b.bind_buffer_base(b, GL_UNIFORM_BUFFER, slot, buf_res.gl_id)
	}
	return true
}

@(private="package")
bind_ubo_list :: proc(ctx: ^Context, prog_idx: int, ubos: []UBO_Binding, tracker: ^UBO_Slot_Tracker) -> bool {
	if len(ubos) == 0 || prog_idx < 0 {
		return true
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	for ubo in ubos {
		block_idx := program_ubo_index(ctx, prog_idx, ubo.block_name)
		if !bind_ubo_at_index(ctx, prog_idx, prog_gl, block_idx, ubo, tracker) {
			return false
		}
	}
	return true
}

@(private="package")
bind_cmd_ubos :: proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, tracker: ^UBO_Slot_Tracker) -> bool {
	if len(cmd.ubos) == 0 || prog_idx < 0 {
		return true
	}
	prog_gl := ctx.programs[prog_idx].gl_id
	use_cached := prog_idx == cmd.program_idx && len(cmd.ubo_indices) == len(cmd.ubos)
	for ubo, i in cmd.ubos {
		block_idx := use_cached ? cmd.ubo_indices[i] : program_ubo_index(ctx, prog_idx, ubo.block_name)
		if !bind_ubo_at_index(ctx, prog_idx, prog_gl, block_idx, ubo, tracker) {
			return false
		}
	}
	return true
}

@(private="package")
state_overrides_empty :: proc(ov: State_Overrides) -> bool {
	return ov.depth == nil && ov.blend == nil && ov.stencil == nil &&
	       ov.cull == nil && ov.front_face == nil && ov.polygon_offset == nil &&
	       ov.color_mask == nil && ov.dither == nil && ov.line_width == nil &&
	       ov.sample == nil && ov.scissor == nil && ov.viewport == nil &&
	       ov.framebuffer == nil && ov.rasterizer_discard == nil
}

@(private="package")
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
		if loc < 0 {
			return
		}
	}
	a_cols := a.matrix_cols > 1 ? a.matrix_cols : 1
	for i in 0 ..< n^ {
		d_cols := dst[i].matrix_cols > 1 ? dst[i].matrix_cols : 1
		overlap := loc >= 0 && dst_locs[i] >= 0 && loc < dst_locs[i] + d_cols && dst_locs[i] < loc + a_cols
		same := overlap || (len(a.name) > 0 && dst[i].name == a.name)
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

@(private="package")
bind_geometry_for_draw :: proc(
	ctx: ^Context,
	prog_idx: int,
	cmd: ^Command_Resource,
	args: ^Draw_Args,
) -> (active_vao: VAO_Handle, active_elements: Elements_Handle, ok: bool) {
	has_args_vao := args != nil && args.vao != nil
	has_args_el := args != nil && args.elements != nil

	if cmd != nil {
		active_vao = cmd.explicit_vao
		if active_vao.id == 0 {
			active_vao = cmd.internal_vao
		}
		active_elements = cmd.elements
	}
	if has_args_vao {
		active_vao = args.vao.?
	} else if active_vao.id == 0 {
		active_vao = ctx.scoped_vao
	}

	if has_args_el {
		active_elements = args.elements.?
	} else {
		if active_elements.id == 0 && active_vao.id != 0 {
			if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
				active_elements = vres.elements
			}
		}
		if active_elements.id == 0 {
			active_elements = ctx.scoped_elements
		}
	}

	if active_vao.id != 0 {
		if _, vok := pool_get(&ctx.vaos, Handle(active_vao)); !vok {
			report_misuse(ctx, .Draw, "draw references an invalid VAO handle")
			return {}, {}, false
		}
	}
	if active_elements.id != 0 {
		if _, eok := pool_get(&ctx.elements, Handle(active_elements)); !eok {
			report_misuse(ctx, .Draw, "draw references an invalid Elements handle")
			return {}, {}, false
		}
	}

	cmd_has_unbound_attrs := cmd != nil && cmd.explicit_vao.id == 0 && cmd.internal_vao.id == 0 && len(cmd.attributes) > 0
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
		}
		if cmd_has_unbound_attrs {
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
			report_misuse(ctx, .Draw, "draw references an invalid VAO handle")
			return {}, {}, false
		}
		bind_vao_cached(ctx, vres.gl_id)
		apply_vao_const_attribs(ctx, vres)
		desired_ebo_gl: u32 = 0
		if active_elements.id != 0 {
			el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
			if !eok {
				report_misuse(ctx, .Draw, "draw references an invalid Elements handle")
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
				report_misuse(ctx, .Draw, "draw references an invalid Elements handle")
				return {}, {}, false
			}
			ebo_gl = el_res.gl_id
		}
		ctx.backend.bind_buffer(&ctx.backend, GL_ELEMENT_ARRAY_BUFFER, ebo_gl)
	}

	return active_vao, active_elements, true
}

@(private="package")
Draw_Params_Resolved :: struct {
	prim:          Primitive,
	count:         i32,
	offset:        i32,
	instances:     i32,
	has_instances: bool,
}

@(private="package")
resolve_draw_params :: proc(
	ctx: ^Context,
	cmd: ^Command_Resource,
	args: ^Draw_Args,
	active_vao: VAO_Handle,
	active_elements: Elements_Handle,
) -> (Draw_Params_Resolved, bool) {
	p := Draw_Params_Resolved{
		prim      = .Triangles,
		instances = -1,
	}

	if active_elements.id != 0 {
		if el_res, eok := pool_get(&ctx.elements, Handle(active_elements)); eok {
			p.prim = el_res.primitive
			p.count = el_res.count
		}
	}
	if active_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(active_vao)); vok {
			if vp, ok_p := vres.primitive.?; ok_p {
				p.prim = vp
			}
			if vc, ok_c := vres.count.?; ok_c {
				p.count = vc
			}
			if vo, ok_o := vres.offset.?; ok_o {
				p.offset = vo
			}
			if vi, ok_i := vres.instances.?; ok_i {
				p.instances = vi
				p.has_instances = true
			}
		}
	}
	if sp, ok_p := ctx.scoped_primitive.?; ok_p {
		p.prim = sp
	}
	if sc, ok_c := ctx.scoped_count.?; ok_c {
		p.count = sc
	}
	if so, ok_o := ctx.scoped_offset.?; ok_o {
		p.offset = so
	}
	if si, ok_i := ctx.scoped_instances.?; ok_i {
		p.instances = si
		p.has_instances = true
	}
	if cmd != nil {
		if cp, ok_p := cmd.primitive.?; ok_p {
			p.prim = cp
		}
		if cc, ok_c := cmd.count.?; ok_c {
			p.count = cc
		}
		if co, ok_o := cmd.offset.?; ok_o {
			p.offset = co
		}
		if ci, ok_i := cmd.instances.?; ok_i {
			p.instances = ci
			p.has_instances = true
		}
	}
	if args != nil {
		if ap, ok_p := args.primitive.?; ok_p {
			p.prim = ap
		}
		if ac, ok_c := args.count.?; ok_c {
			p.count = ac
		}
		if ao, ok_o := args.offset.?; ok_o {
			p.offset = ao
		}
		if ai, ok_i := args.instances.?; ok_i {
			p.instances = ai
			p.has_instances = true
		}
	}

	if p.count < 0 {
		report_misuse(ctx, .Draw, "draw count cannot be negative")
		return {}, false
	}
	if p.offset < 0 {
		report_misuse(ctx, .Draw, "draw offset cannot be negative")
		return {}, false
	}
	if p.has_instances && p.instances < 0 {
		report_misuse(ctx, .Draw, "draw instances cannot be negative")
		return {}, false
	}
	if active_elements.id != 0 && p.count > 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
		if !eok {
			report_misuse(ctx, .Draw, "indexed draw references an invalid Elements handle")
			return {}, false
		}
		if i64(p.offset) + i64(p.count) > i64(el_res.count) {
			report_misuse(ctx, .Draw, "indexed draw offset + count exceeds element buffer count")
			return {}, false
		}
	}
	return p, true
}

@(private="package")
issue_resolved_draw :: proc(
	ctx: ^Context,
	p: Draw_Params_Resolved,
	active_elements: Elements_Handle,
) -> bool {
	if p.count == 0 || (p.has_instances && p.instances == 0) {
		return true
	}

	b := &ctx.backend
	gl_mode := primitive_to_gl(p.prim)
	if active_elements.id != 0 {
		el_res, eok := pool_get(&ctx.elements, Handle(active_elements))
		if !eok {
			report_misuse(ctx, .Draw, "indexed draw references an invalid Elements handle")
			return false
		}
		gl_idx := index_type_to_gl(el_res.index_type)
		byte_off := uintptr(p.offset) * uintptr(index_type_size(el_res.index_type))
		if p.has_instances {
			b.draw_elements_instanced(b, gl_mode, p.count, gl_idx, byte_off, p.instances)
		} else {
			b.draw_elements(b, gl_mode, p.count, gl_idx, byte_off)
		}
	} else {
		if p.has_instances {
			b.draw_arrays_instanced(b, gl_mode, p.offset, p.count, p.instances)
		} else {
			b.draw_arrays(b, gl_mode, p.offset, p.count)
		}
	}

	record_draw_call(ctx)
	return true
}

draw :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args = {}) -> bool {
	if ctx.context_lost {
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		report_misuse(ctx, .Draw, "draw called with invalid command handle")
		return false
	}

	want_cpu := command_wants_profile(ctx, cmd)
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}
	defer if want_cpu {
		elapsed := i64(time.tick_since(start_tick))
		cmd.stats.last_cpu_time_ns = elapsed
		cmd.stats.cpu_time_ns += elapsed
	}

	prog_idx := resolve_command_program(ctx, cmd)
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive || ctx.programs[prog_idx].gl_id == 0 {
		report_misuse(ctx, .Draw, "draw command has no active shader program")
		return false
	}

	a := args
	desired := apply_state_overrides(ctx, ctx.next_state, cmd.state)
	desired = apply_state_overrides(ctx, desired, a.state)
	if !sync_pipeline_state(ctx, desired) {
		return false
	}
	if !validate_draw_framebuffer_blend(ctx, desired) {
		return false
	}
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	args_uniforms := a.uniforms
	for u in ctx.scoped_uniforms {
		if uniform_list_contains(cmd.uniforms, u.name) || uniform_list_contains(args_uniforms, u.name) {
			continue
		}
		if !upload_uniform(ctx, prog_idx, u, &pinned_mask) {
			return false
		}
	}
	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u, i in cmd.uniforms {
		if uniform_list_contains(args_uniforms, u.name) {
			continue
		}
		if use_cached {
			if !upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[i], u, &pinned_mask) {
				return false
			}
		} else {
			if !upload_uniform(ctx, prog_idx, u, &pinned_mask) {
				return false
			}
		}
	}
	for u in args_uniforms {
		if !upload_uniform(ctx, prog_idx, u, &pinned_mask) {
			return false
		}
	}

	ubo_tracker: UBO_Slot_Tracker
	if !bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_tracker) {
		return false
	}
	if !bind_cmd_ubos(ctx, prog_idx, cmd, &ubo_tracker) {
		return false
	}
	if !bind_ubo_list(ctx, prog_idx, a.ubos, &ubo_tracker) {
		return false
	}

	active_vao, active_elements, gok := bind_geometry_for_draw(ctx, prog_idx, cmd, &a)
	if !gok {
		return false
	}
	dp, dp_ok := resolve_draw_params(ctx, cmd, &a, active_vao, active_elements)
	if !dp_ok {
		return false
	}

	will_issue := dp.count > 0 && (!dp.has_instances || dp.instances > 0)
	want_gpu := will_issue && (want_cpu || ctx.profile_scope_depth > 0)
	timer_q: u32 = 0
	timer_started := false
	if want_gpu {
		timer_q, timer_started = timer_begin_gpu(ctx)
	}
	draw_ok := issue_resolved_draw(ctx, dp, active_elements)
	if timer_started {
		timer_end_gpu(ctx, timer_q, handle, want_cpu)
	}
	if !draw_ok {
		return false
	}

	cmd.stats.draw_count += 1
	return true
}

draw_u :: proc(ctx: ^Context, handle: Command_Handle, uniforms: ..Uniform_Binding) -> bool {
	return draw(ctx, handle, Draw_Args{uniforms = uniforms})
}

draw_scoped :: proc(ctx: ^Context, args: Draw_Args = {}) -> bool {
	if ctx.context_lost {
		return false
	}
	prog_idx := ctx.scoped_program
	if prog_idx < 0 && len(ctx.scoped_vert_src) > 0 && len(ctx.scoped_frag_src) > 0 {
		idx, ok := program_acquire(ctx, ctx.scoped_vert_src, ctx.scoped_frag_src, nil, .Interleaved, ctx.scoped_defines, ctx.scoped_attrib_locations)
		if !ok {
			return false
		}
		prog_idx = idx
		if ctx.scope_depth > 0 {
			frame := &ctx.scope_stack[ctx.scope_depth - 1]
			if frame.held_prog_idx >= 0 {
				program_release(ctx, frame.held_prog_idx)
			}
			frame.held_prog_idx = idx
			ctx.scoped_program = idx
		} else {
			defer program_release(ctx, idx)
		}
	}
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive || ctx.programs[prog_idx].gl_id == 0 {
		report_misuse(ctx, .Draw, "draw_scoped has no active scoped shader program")
		return false
	}

	a := args
	desired := apply_state_overrides(ctx, ctx.next_state, a.state)
	if !sync_pipeline_state(ctx, desired) {
		return false
	}
	if !validate_draw_framebuffer_blend(ctx, desired) {
		return false
	}
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, pinned_mask)

	args_uniforms := a.uniforms
	for u in ctx.scoped_uniforms {
		if uniform_list_contains(args_uniforms, u.name) {
			continue
		}
		if !upload_uniform(ctx, prog_idx, u, &pinned_mask) {
			return false
		}
	}
	for u in args_uniforms {
		if !upload_uniform(ctx, prog_idx, u, &pinned_mask) {
			return false
		}
	}

	ubo_tracker: UBO_Slot_Tracker
	if !bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &ubo_tracker) {
		return false
	}
	if !bind_ubo_list(ctx, prog_idx, a.ubos, &ubo_tracker) {
		return false
	}

	active_vao, active_elements, gok := bind_geometry_for_draw(ctx, prog_idx, nil, &a)
	if !gok {
		return false
	}
	dp, dp_ok := resolve_draw_params(ctx, nil, &a, active_vao, active_elements)
	if !dp_ok {
		return false
	}

	will_issue := dp.count > 0 && (!dp.has_instances || dp.instances > 0)
	timer_q: u32 = 0
	timer_started := false
	if will_issue && ctx.profile_scope_depth > 0 {
		timer_q, timer_started = timer_begin_gpu(ctx)
	}
	draw_ok := issue_resolved_draw(ctx, dp, active_elements)
	if timer_started {
		timer_end_gpu(ctx, timer_q, {}, false)
	}
	return draw_ok
}

draw_scoped_u :: proc(ctx: ^Context, uniforms: ..Uniform_Binding) -> bool {
	return draw_scoped(ctx, Draw_Args{uniforms = uniforms})
}

draw_batch_count :: proc(ctx: ^Context, handle: Command_Handle, count: int) -> bool {
	if count < 0 {
		report_misuse(ctx, .Draw, "draw_batch_count count cannot be negative")
		return false
	}
	if count == 0 {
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

@(private="package")
check_uniform_binding_feedback :: proc(ctx: ^Context, u: Uniform_Binding) -> bool {
	switch v in u.value {
	case Texture_Handle:
		return check_texture_feedback_loop(ctx, v)
	case Framebuffer_Handle:
		tex := framebuffer_color_texture(ctx, v, 0)
		if tex.id != 0 {
			return check_texture_feedback_loop(ctx, tex)
		}
	case Framebuffer_Cube_Handle:
		tex := framebuffer_cube_color_texture(ctx, v, 0)
		if tex.id != 0 {
			return check_texture_feedback_loop(ctx, tex)
		}
	case f32, [2]f32, [3]f32, [4]f32, i32, [2]i32, [3]i32, [4]i32, u32, [2]u32, [3]u32, [4]u32,
		bool, [2]bool, [3]bool, [4]bool, []bool, [][2]bool, [][3]bool, [][4]bool,
		matrix[2, 2]f32, matrix[3, 3]f32, matrix[4, 4]f32,
		matrix[2, 3]f32, matrix[3, 2]f32, matrix[2, 4]f32, matrix[4, 2]f32, matrix[3, 4]f32, matrix[4, 3]f32,
		[]f32, [][2]f32, [][3]f32, [][4]f32,
		[]i32, [][2]i32, [][3]i32, [][4]i32,
		[]u32, [][2]u32, [][3]u32, [][4]u32,
		[]matrix[2, 2]f32, []matrix[3, 3]f32, []matrix[4, 4]f32,
		[]matrix[2, 3]f32, []matrix[3, 2]f32, []matrix[2, 4]f32, []matrix[4, 2]f32, []matrix[3, 4]f32, []matrix[4, 3]f32:
	}
	return true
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
		report_misuse(ctx, .Draw, "draw_batch called with invalid command handle")
		return false
	}

	want_cpu := command_wants_profile(ctx, cmd)
	start_tick: time.Tick
	if want_cpu {
		start_tick = time.tick_now()
	}
	defer if want_cpu {
		cmd.stats.cpu_time_ns += i64(time.tick_since(start_tick))
	}

	prog_idx := resolve_command_program(ctx, cmd)
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive || ctx.programs[prog_idx].gl_id == 0 {
		report_misuse(ctx, .Draw, "draw_batch command has no active shader program")
		return false
	}

	base_state := apply_state_overrides(ctx, ctx.next_state, cmd.state)
	if !sync_pipeline_state(ctx, base_state) {
		return false
	}
	ctx.state_dirty = true

	prog := &ctx.programs[prog_idx]
	use_program_cached(ctx, prog.gl_id)

	base_pinned_mask: u32 = 0
	defer release_pinned_texture_units(ctx, base_pinned_mask)

	use_cached := prog_idx == cmd.program_idx && len(cmd.uniform_locs) == len(cmd.uniforms)
	for u in ctx.scoped_uniforms {
		if uniform_list_contains(cmd.uniforms, u.name) {
			continue
		}
		if !upload_uniform(ctx, prog_idx, u, &base_pinned_mask) {
			return false
		}
	}
	for u, i in cmd.uniforms {
		if use_cached {
			if !upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[i], u, &base_pinned_mask) {
				return false
			}
		} else {
			if !upload_uniform(ctx, prog_idx, u, &base_pinned_mask) {
				return false
			}
		}
	}

	restore_base_uniform := proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, use_cached: bool, name: string, mask: ^u32) -> bool {
		for k := len(cmd.uniforms) - 1; k >= 0; k -= 1 {
			if cmd.uniforms[k].name == name {
				if use_cached {
					return upload_uniform_at_loc(ctx, prog_idx, cmd.uniform_locs[k], cmd.uniforms[k], mask)
				}
				return upload_uniform(ctx, prog_idx, cmd.uniforms[k], mask)
			}
		}
		for k := len(ctx.scoped_uniforms) - 1; k >= 0; k -= 1 {
			if ctx.scoped_uniforms[k].name == name {
				return upload_uniform(ctx, prog_idx, ctx.scoped_uniforms[k], mask)
			}
		}
		return true
	}

	restore_base_ubo := proc(ctx: ^Context, prog_idx: int, cmd: ^Command_Resource, block_name: string, tracker: ^UBO_Slot_Tracker) -> bool {
		prog_gl := ctx.programs[prog_idx].gl_id
		use_cached_ubo := prog_idx == cmd.program_idx && len(cmd.ubo_indices) == len(cmd.ubos)
		for k := len(cmd.ubos) - 1; k >= 0; k -= 1 {
			if cmd.ubos[k].block_name == block_name {
				block_idx := use_cached_ubo ? cmd.ubo_indices[k] : program_ubo_index(ctx, prog_idx, block_name)
				return bind_ubo_at_index(ctx, prog_idx, prog_gl, block_idx, cmd.ubos[k], tracker)
			}
		}
		for k := len(ctx.scoped_ubos) - 1; k >= 0; k -= 1 {
			if ctx.scoped_ubos[k].block_name == block_name {
				block_idx := program_ubo_index(ctx, prog_idx, block_name)
				return bind_ubo_at_index(ctx, prog_idx, prog_gl, block_idx, ctx.scoped_ubos[k], tracker)
			}
		}
		return true
	}

	batch_ubo_tracker: UBO_Slot_Tracker
	if !bind_ubo_list(ctx, prog_idx, ctx.scoped_ubos[:], &batch_ubo_tracker) {
		return false
	}
	if !bind_cmd_ubos(ctx, prog_idx, cmd, &batch_ubo_tracker) {
		return false
	}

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
		active_item_state := base_state
		if has_state {
			active_item_state = apply_state_overrides(ctx, base_state, item.state)
			if !sync_pipeline_state(ctx, active_item_state) {
				return false
			}
			prev_had_state_override = true
		} else if prev_had_state_override {
			if !sync_pipeline_state(ctx, base_state) {
				return false
			}
			prev_had_state_override = false
		}
		if !validate_draw_framebuffer_blend(ctx, active_item_state) {
			return false
		}

		if item.state.framebuffer != nil {
			for u in ctx.scoped_uniforms {
				if uniform_list_contains(cmd.uniforms, u.name) || uniform_list_contains(item.uniforms, u.name) {
					continue
				}
				if !check_uniform_binding_feedback(ctx, u) {
					return false
				}
			}
			for u in cmd.uniforms {
				if uniform_list_contains(item.uniforms, u.name) {
					continue
				}
				if !check_uniform_binding_feedback(ctx, u) {
					return false
				}
			}
		}

		if len(prev_uniforms) > 0 {
			for pu, pi in prev_uniforms {
				if len(pu.name) == 0 {
					continue
				}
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
					if !restore_base_uniform(ctx, prog_idx, cmd, use_cached, pu.name, &base_pinned_mask) {
						return false
					}
				}
			}
		}

		item_pinned_mask: u32 = 0
		if len(item.uniforms) > 0 {
			for u in item.uniforms {
				if !upload_uniform(ctx, prog_idx, u, &item_pinned_mask) {
					release_pinned_texture_units(ctx, item_pinned_mask)
					return false
				}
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
					if !restore_base_ubo(ctx, prog_idx, cmd, pubo.block_name, &batch_ubo_tracker) {
						release_pinned_texture_units(ctx, item_pinned_mask)
						return false
					}
				}
			}
		}
		if len(item.ubos) > 0 {
			if !bind_ubo_list(ctx, prog_idx, item.ubos, &batch_ubo_tracker) {
				release_pinned_texture_units(ctx, item_pinned_mask)
				return false
			}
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

		dp, dp_ok := resolve_draw_params(ctx, cmd, item, active_vao, active_elements)
		if !dp_ok {
			release_pinned_texture_units(ctx, item_pinned_mask)
			return false
		}
		draw_ok := issue_resolved_draw(ctx, dp, active_elements)
		release_pinned_texture_units(ctx, item_pinned_mask)
		if !draw_ok {
			return false
		}
		cmd.stats.draw_count += 1
	}

	return true
}

scope_begin :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args = {}) -> bool {
	if ctx.context_lost {
		return false
	}
	if ctx.scope_depth >= MAX_SCOPE_DEPTH {
		report_misuse(ctx, .Lifecycle, "scope stack overflow")
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		report_misuse(ctx, .Lifecycle, "scope_begin called with invalid command handle")
		return false
	}

	want_scope_profile := command_wants_profile(ctx, cmd)
	frame := &ctx.scope_stack[ctx.scope_depth]
	frame^ = Scope_Frame{
		prev_state            = ctx.next_state,
		prev_program          = ctx.scoped_program,
		prev_vert_src         = ctx.scoped_vert_src,
		prev_frag_src         = ctx.scoped_frag_src,
		prev_defines          = ctx.scoped_defines,
		prev_attrib_locations = ctx.scoped_attrib_locations,
		prev_vao              = ctx.scoped_vao,
		prev_elements         = ctx.scoped_elements,
		prev_primitive        = ctx.scoped_primitive,
		prev_count            = ctx.scoped_count,
		prev_offset           = ctx.scoped_offset,
		prev_instances        = ctx.scoped_instances,
		uniform_start         = len(ctx.scoped_uniforms),
		ubo_start             = len(ctx.scoped_ubos),
		attrib_start          = len(ctx.scoped_attribs),
		owned_uniform_start   = len(ctx.scope_owned_uniforms),
		owned_ubo_start       = len(ctx.scope_owned_ubos),
		owned_attrib_start    = len(ctx.scope_owned_attribs),
		held_prog_idx         = -1,
		profile_active        = want_scope_profile,
		profile_cmd           = handle,
		profile_query_start   = len(ctx.timer.pending_queries),
		profile_start_tick    = want_scope_profile ? time.tick_now() : {},
	}
	ctx.scope_depth += 1
	if want_scope_profile {
		ctx.profile_scope_depth += 1
	}

	ctx.next_state = apply_state_overrides(ctx, ctx.next_state, cmd.state)
	ctx.next_state = apply_state_overrides(ctx, ctx.next_state, args.state)
	ctx.state_dirty = true

	if cmd.program_idx >= 0 && cmd.program_idx < len(ctx.programs) && ctx.programs[cmd.program_idx].alive {
		pe := &ctx.programs[cmd.program_idx]
		pe.ref_count += 1
		frame.held_prog_idx = cmd.program_idx
		ctx.scoped_program = cmd.program_idx
		ctx.scoped_vert_src = len(cmd.vert_src) > 0 ? cmd.vert_src : pe.raw_vert_src
		ctx.scoped_frag_src = len(cmd.frag_src) > 0 ? cmd.frag_src : pe.raw_frag_src
		ctx.scoped_defines = pe.defines
		ctx.scoped_attrib_locations = pe.attrib_locations
	} else {
		if len(cmd.vert_src) > 0 {
			ctx.scoped_vert_src = cmd.vert_src
			ctx.scoped_program = -1
		}
		if len(cmd.frag_src) > 0 {
			ctx.scoped_frag_src = cmd.frag_src
			ctx.scoped_program = -1
		}
		if len(cmd.defines) > 0 {
			ctx.scoped_defines = cmd.defines
		}
		if len(cmd.attrib_locations) > 0 {
			ctx.scoped_attrib_locations = cmd.attrib_locations
		}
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

	for u in cmd.uniforms {
		cu := u
		cu.name = strings.clone(u.name, ctx.allocator)
		cu.value = clone_uniform_value(ctx, u.value)
		append(&ctx.scope_owned_uniforms, cu)
		append(&ctx.scoped_uniforms, cu)
	}
	for u in cmd.ubos {
		cu := u
		cu.block_name = strings.clone(u.block_name, ctx.allocator)
		append(&ctx.scope_owned_ubos, cu)
		append(&ctx.scoped_ubos, cu)
	}
	if cmd.explicit_vao.id == 0 && cmd.internal_vao.id == 0 {
		for a in cmd.attributes {
			ca := a
			if len(a.name) > 0 {
				ca.name = strings.clone(a.name, ctx.allocator)
			}
			append(&ctx.scope_owned_attribs, ca)
			append(&ctx.scoped_attribs, ca)
		}
	}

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
	for u in args.uniforms {
		if len(u.name) == 0 {
			continue
		}
		cu := u
		cu.name = strings.clone(u.name, ctx.allocator)
		cu.value = clone_uniform_value(ctx, u.value)
		append(&ctx.scope_owned_uniforms, cu)
		append(&ctx.scoped_uniforms, cu)
	}
	for u in args.ubos {
		cu := u
		cu.block_name = strings.clone(u.block_name, ctx.allocator)
		append(&ctx.scope_owned_ubos, cu)
		append(&ctx.scoped_ubos, cu)
	}
	for a in args.attributes {
		ca := a
		if len(a.name) > 0 {
			ca.name = strings.clone(a.name, ctx.allocator)
		}
		append(&ctx.scope_owned_attribs, ca)
		append(&ctx.scoped_attribs, ca)
	}

	return true
}

scope_end :: proc(ctx: ^Context) {
	if ctx.scope_depth <= 0 {
		report_misuse(ctx, .Lifecycle, "scope_end called with no active scope")
		return
	}
	ctx.scope_depth -= 1
	frame := &ctx.scope_stack[ctx.scope_depth]

	ctx.next_state = frame.prev_state
	ctx.scoped_program = frame.prev_program
	ctx.scoped_vert_src = frame.prev_vert_src
	ctx.scoped_frag_src = frame.prev_frag_src
	ctx.scoped_defines = frame.prev_defines
	ctx.scoped_attrib_locations = frame.prev_attrib_locations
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
	for len(ctx.scope_owned_uniforms) > frame.owned_uniform_start {
		u := pop(&ctx.scope_owned_uniforms)
		delete(u.name, ctx.allocator)
		free_uniform_value(ctx, u.value)
	}
	for len(ctx.scope_owned_ubos) > frame.owned_ubo_start {
		u := pop(&ctx.scope_owned_ubos)
		delete(u.block_name, ctx.allocator)
	}
	for len(ctx.scope_owned_attribs) > frame.owned_attrib_start {
		a := pop(&ctx.scope_owned_attribs)
		if len(a.name) > 0 {
			delete(a.name, ctx.allocator)
		}
	}
	if frame.held_prog_idx >= 0 {
		program_release(ctx, frame.held_prog_idx)
		frame.held_prog_idx = -1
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
				scmd.stats.last_gpu_time_ns = frame.profile_sum_ns
				scmd.stats.gpu_time_ns += frame.profile_sum_ns
				scmd.stats.gpu_samples += 1
			}
		}
		if scmd, ok := pool_get(&ctx.commands, Handle(frame.profile_cmd)); ok {
			elapsed := i64(time.tick_since(frame.profile_start_tick))
			scmd.stats.draw_count += 1
			scmd.stats.last_cpu_time_ns = elapsed
			scmd.stats.cpu_time_ns += elapsed
		}
	}
	ctx.state_dirty = true
}

scope_call :: proc(ctx: ^Context, handle: Command_Handle, args: Draw_Args, user_data: rawptr, body: proc(ctx: ^Context, user_data: rawptr)) -> bool {
	if !scope_begin(ctx, handle, args) {
		return false
	}
	defer scope_end(ctx)
	if body != nil {
		body(ctx, user_data)
	}
	return true
}

pass_begin :: proc(ctx: ^Context, desc: Pass_Desc) -> bool {
	if ctx == nil || ctx.context_lost {
		return false
	}
	if ctx.pass_depth >= MAX_PASS_DEPTH {
		report_misuse(ctx, .Lifecycle, "pass_begin stack overflow")
		return false
	}
	if desc.state.framebuffer != nil {
		report_misuse(ctx, .Framebuffer, "pass_begin state.framebuffer cannot be set; use Pass_Desc.framebuffer")
		return false
	}
	fb_res: ^Framebuffer_Resource
	if desc.framebuffer.id != 0 {
		ok: bool
		fb_res, ok = pool_get(&ctx.framebuffers, Handle(desc.framebuffer))
		if !ok {
			report_misuse(ctx, .Framebuffer, "pass_begin called with invalid framebuffer handle")
			return false
		}
	}
	resolve_res: ^Framebuffer_Resource
	if desc.resolve_fbo.id != 0 {
		ok: bool
		resolve_res, ok = pool_get(&ctx.framebuffers, Handle(desc.resolve_fbo))
		if !ok {
			report_misuse(ctx, .Framebuffer, "pass_begin called with invalid resolve_fbo handle")
			return false
		}
		if desc.resolve_fbo == desc.framebuffer {
			report_misuse(ctx, .Framebuffer, "pass_begin resolve_fbo must differ from framebuffer")
			return false
		}
		if desc.resolve_attachment < 0 {
			report_misuse(ctx, .Framebuffer, "pass_begin resolve_attachment cannot be negative")
			return false
		}
		if resolve_res.color_count > 0 && desc.resolve_attachment >= i32(resolve_res.color_count) {
			report_misuse(ctx, .Framebuffer, "pass_begin resolve_attachment out of range for resolve_fbo")
			return false
		}
		if fb_res != nil && fb_res.color_count > 0 && desc.resolve_attachment >= i32(fb_res.color_count) {
			report_misuse(ctx, .Framebuffer, "pass_begin resolve_attachment out of range for framebuffer")
			return false
		}
	}
	if (desc.clear_color_i32 != nil || desc.clear_color_u32 != nil) && desc.framebuffer.id == 0 {
		report_misuse(ctx, .Framebuffer, "pass_begin clear_color_i32/u32 cannot target the default framebuffer")
		return false
	}
	if len(desc.clear_colors) > 0 && desc.framebuffer.id == 0 {
		report_misuse(ctx, .Framebuffer, "pass_begin clear_colors cannot target the default framebuffer")
		return false
	}
	has_float_att := false
	has_signed_int := false
	has_unsigned_int := false
	if fb_res != nil {
		if len(desc.clear_colors) > fb_res.color_count {
			report_misuse(ctx, .Framebuffer, "pass_begin clear_colors length exceeds framebuffer color attachment count")
			return false
		}
		for i in 0 ..< fb_res.color_count {
			att_fmt, has_fmt := framebuffer_attachment_format(ctx, fb_res, i)
			if !has_fmt {
				continue
			}
			if texture_format_info(att_fmt).is_integer {
				if is_signed_int_texture_format(att_fmt) {
					has_signed_int = true
				} else {
					has_unsigned_int = true
				}
			} else {
				has_float_att = true
			}
		}
		for cc, i in desc.clear_colors {
			if cc == nil {
				continue
			}
			att_fmt, has_fmt := framebuffer_attachment_format(ctx, fb_res, i)
			if has_fmt && texture_format_info(att_fmt).is_integer {
				report_misuse(ctx, .Framebuffer, "pass_begin clear_colors cannot target integer attachment; use clear_color_i32 or clear_color_u32")
				return false
			}
		}
		if desc.clear_color != nil && desc.clear_color_i32 == nil && desc.clear_color_u32 == nil && !has_float_att && (has_signed_int || has_unsigned_int) {
			report_misuse(ctx, .Framebuffer, "pass_begin clear_color (float) cannot clear integer attachments; use clear_color_i32 or clear_color_u32")
			return false
		}
		if desc.clear_color_i32 != nil && !has_signed_int {
			report_misuse(ctx, .Framebuffer, "pass_begin clear_color_i32 requires at least one signed integer color attachment")
			return false
		}
		if desc.clear_color_u32 != nil && !has_unsigned_int {
			report_misuse(ctx, .Framebuffer, "pass_begin clear_color_u32 requires at least one unsigned integer color attachment")
			return false
		}
	}

	has_dbg := len(desc.debug_label) > 0
	if has_dbg {
		push_debug_group(ctx, desc.debug_label)
	}

	frame := &ctx.pass_stack[ctx.pass_depth]
	frame^ = Pass_Frame{
		prev_state         = ctx.next_state,
		framebuffer        = desc.framebuffer,
		resolve_fbo        = desc.resolve_fbo,
		resolve_attachment = desc.resolve_attachment,
		resolve_depth      = desc.resolve_depth,
		resolve_filter     = desc.resolve_filter,
		invalidate_color   = desc.invalidate_color,
		invalidate_depth   = desc.invalidate_depth,
		invalidate_stencil = desc.invalidate_stencil,
		has_debug_group    = has_dbg,
		entry_scope_depth  = ctx.scope_depth,
		ubo_start          = len(ctx.scoped_ubos),
		owned_ubo_start    = len(ctx.scope_owned_ubos),
	}
	ctx.pass_depth += 1

	ov := State_Overrides{
		framebuffer = desc.framebuffer,
		viewport    = desc.viewport != nil ? desc.viewport : viewport_full_fb(),
		scissor     = Scissor_State{enable = false},
	}
	ctx.next_state = apply_state_overrides(ctx, ctx.next_state, ov)
	ctx.next_state = apply_state_overrides(ctx, ctx.next_state, desc.state)
	ctx.state_dirty = true

	for u in desc.ubos {
		cu := u
		cu.block_name = strings.clone(u.block_name, ctx.allocator)
		append(&ctx.scope_owned_ubos, cu)
		append(&ctx.scoped_ubos, cu)
	}

	need_per_att_clear := len(desc.clear_colors) > 0 || desc.clear_color_i32 != nil || desc.clear_color_u32 != nil || (fb_res != nil && desc.clear_color != nil && (has_signed_int || has_unsigned_int))
	if need_per_att_clear {
		for i in 0 ..< fb_res.color_count {
			att_fmt, has_fmt := framebuffer_attachment_format(ctx, fb_res, i)
			if !has_fmt {
				continue
			}
			info := texture_format_info(att_fmt)
			if info.is_integer {
				if is_signed_int_texture_format(att_fmt) {
					if ci, has_ci := desc.clear_color_i32.?; has_ci {
						clear_color_attachment_i32(ctx, desc.framebuffer, i32(i), ci)
					}
				} else {
					if cu, has_cu := desc.clear_color_u32.?; has_cu {
						clear_color_attachment_u32(ctx, desc.framebuffer, i32(i), cu)
					}
				}
			} else if i < len(desc.clear_colors) {
				if cf, has_cf := desc.clear_colors[i].?; has_cf {
					clear_color_attachment_f32(ctx, desc.framebuffer, i32(i), cf)
				}
			} else if cf, has_cf := desc.clear_color.?; has_cf {
				clear_color_attachment_f32(ctx, desc.framebuffer, i32(i), cf)
			}
		}
		if desc.clear_depth != nil || desc.clear_stencil != nil {
			clear(ctx, Clear_Options{
				framebuffer = desc.framebuffer,
				depth       = desc.clear_depth,
				stencil     = desc.clear_stencil,
			})
		}
	} else if desc.clear_color != nil || desc.clear_depth != nil || desc.clear_stencil != nil {
		clear(ctx, Clear_Options{
			framebuffer = desc.framebuffer,
			color       = desc.clear_color,
			depth       = desc.clear_depth,
			stencil     = desc.clear_stencil,
		})
	}
	return true
}

pass_end :: proc(ctx: ^Context) {
	if ctx == nil || ctx.pass_depth <= 0 {
		if ctx != nil {
			report_misuse(ctx, .Lifecycle, "pass_end called without matching pass_begin")
		}
		return
	}
	ctx.pass_depth -= 1
	frame := ctx.pass_stack[ctx.pass_depth]

	if ctx.scope_depth != frame.entry_scope_depth {
		report_misuse(ctx, .Lifecycle, "pass_end called with unclosed scope_begin frames opened inside pass")
		for ctx.scope_depth > frame.entry_scope_depth {
			scope_end(ctx)
		}
	}

	for len(ctx.scoped_ubos) > frame.ubo_start {
		pop(&ctx.scoped_ubos)
	}
	for len(ctx.scope_owned_ubos) > frame.owned_ubo_start {
		u := pop(&ctx.scope_owned_ubos)
		delete(u.block_name, ctx.allocator)
	}

	if !ctx.context_lost {
		src_ok := frame.framebuffer.id == 0 || framebuffer_is_valid(ctx, frame.framebuffer)
		if frame.resolve_fbo.id != 0 && src_ok && framebuffer_is_valid(ctx, frame.resolve_fbo) {
			sw, sh: i32
			src_has_color := true
			if frame.framebuffer.id != 0 {
				sw, sh = framebuffer_dimensions(ctx, frame.framebuffer)
				if sfb, sok := pool_get(&ctx.framebuffers, Handle(frame.framebuffer)); sok {
					src_has_color = sfb.color_count > 0
				}
			} else {
				sw, sh = ctx.width, ctx.height
			}
			dw, dh := framebuffer_dimensions(ctx, frame.resolve_fbo)
			dst_has_color := false
			if dfb, dok := pool_get(&ctx.framebuffers, Handle(frame.resolve_fbo)); dok {
				dst_has_color = dfb.color_count > 0
			}
			if sw > 0 && sh > 0 && dw > 0 && dh > 0 {
				if src_has_color && dst_has_color {
					_ = blit_framebuffer(ctx, Blit_Options{
						src_fbo        = frame.framebuffer,
						dst_fbo        = frame.resolve_fbo,
						src_attachment = frame.resolve_attachment,
						dst_attachment = frame.resolve_attachment,
						src_rect       = {0, 0, sw, sh},
						dst_rect       = {0, 0, dw, dh},
						color          = true,
						filter         = frame.resolve_filter,
					})
				}
				if frame.resolve_depth {
					_ = blit_framebuffer(ctx, Blit_Options{
						src_fbo  = frame.framebuffer,
						dst_fbo  = frame.resolve_fbo,
						src_rect = {0, 0, sw, sh},
						dst_rect = {0, 0, dw, dh},
						depth    = true,
						filter   = .Nearest,
					})
				}
			}
		}
		if frame.framebuffer.id != 0 && src_ok && (frame.invalidate_color || frame.invalidate_depth || frame.invalidate_stencil) {
			framebuffer_invalidate(ctx, frame.framebuffer, frame.invalidate_color, frame.invalidate_depth, frame.invalidate_stencil)
		}
	}

	ctx.next_state = frame.prev_state
	ctx.state_dirty = true

	if frame.has_debug_group {
		pop_debug_group(ctx)
	}
}

@(private="package")
invalidate_composed_dynamic_programs :: proc(ctx: ^Context) {
	for &slot in ctx.commands.slots {
		if !slot.alive || slot.item.dynamic_prog_idx < 0 {
			continue
		}
		program_release(ctx, slot.item.dynamic_prog_idx)
		slot.item.dynamic_prog_idx = -1
	}
}

command_reload_shader :: proc(
	ctx: ^Context,
	handle: Command_Handle,
	vert: string = "",
	frag: string = "",
	defines: []Shader_Define = nil,
	replace_defines: bool = false,
) -> bool {
	if ctx == nil || ctx.context_lost {
		if ctx != nil {
			set_error(ctx, "cannot reload shader while context is lost")
		}
		return false
	}
	cmd, ok := pool_get(&ctx.commands, Handle(handle))
	if !ok {
		report_misuse(ctx, .Shader, "command_reload_shader called with invalid Command_Handle")
		return false
	}

	eff_vert := len(vert) > 0 ? vert : cmd.vert_src
	eff_frag := len(frag) > 0 ? frag : cmd.frag_src
	eff_defs := replace_defines ? defines : cmd.defines

	if len(eff_vert) == 0 && len(eff_frag) == 0 {
		report_misuse(ctx, .Shader, "command_reload_shader requires at least one vertex or fragment shader source")
		return false
	}
	if !validate_shader_defines(ctx, eff_defs) {
		return false
	}

	if len(eff_vert) == 0 || len(eff_frag) == 0 {
		active_src := len(eff_vert) > 0 ? eff_vert : eff_frag
		resolved, alloced, inc_ok := resolve_shader_includes(ctx, active_src, ctx.allocator)
		if !inc_ok {
			return false
		}
		if alloced {
			delete(resolved, ctx.allocator)
		}
		if len(vert) > 0 {
			new_vert := strings.clone(vert, ctx.allocator)
			if len(cmd.vert_src) > 0 {
				delete(cmd.vert_src, ctx.allocator)
			}
			cmd.vert_src = new_vert
		}
		if len(frag) > 0 {
			new_frag := strings.clone(frag, ctx.allocator)
			if len(cmd.frag_src) > 0 {
				delete(cmd.frag_src, ctx.allocator)
			}
			cmd.frag_src = new_frag
		}
		if replace_defines {
			new_defs: []Shader_Define
			if len(defines) > 0 {
				new_defs = make([]Shader_Define, len(defines), ctx.allocator)
				for d, i in defines {
					new_defs[i] = Shader_Define{
						name  = strings.clone(d.name, ctx.allocator),
						value = strings.clone(d.value, ctx.allocator),
					}
				}
			}
			for d in cmd.defines {
				delete(d.name, ctx.allocator)
				delete(d.value, ctx.allocator)
			}
			if len(cmd.defines) > 0 {
				delete(cmd.defines, ctx.allocator)
			}
			cmd.defines = new_defs
		}
		invalidate_composed_dynamic_programs(ctx)
		return true
	}

	new_prog_idx, pok := program_acquire(
		ctx,
		eff_vert,
		eff_frag,
		cmd.tf_varyings,
		cmd.tf_mode,
		eff_defs,
		cmd.attrib_locations,
		cmd.label,
	)
	if !pok {
		return false
	}

	if cmd.internal_vao.id != 0 {
		if vres, vok := pool_get(&ctx.vaos, Handle(cmd.internal_vao)); vok {
			old_prog := vres.program_idx
			if !configure_vao_attributes(
				ctx,
				vres.gl_id,
				new_prog_idx,
				cmd.attributes,
				cmd.elements,
				&vres.bound_ebo_gl,
				&vres.const_attribs,
				&vres.const_attrib_count,
			) {
				if old_prog >= 0 {
					_ = configure_vao_attributes(
						ctx,
						vres.gl_id,
						old_prog,
						cmd.attributes,
						cmd.elements,
						&vres.bound_ebo_gl,
						&vres.const_attribs,
						&vres.const_attrib_count,
					)
				}
				program_release(ctx, new_prog_idx)
				return false
			}
			vres.program_idx = new_prog_idx
		}
	}

	old_prog_idx := cmd.program_idx
	old_dyn_idx := cmd.dynamic_prog_idx
	cmd.program_idx = new_prog_idx
	cmd.dynamic_prog_idx = -1

	if old_prog_idx >= 0 {
		program_release(ctx, old_prog_idx)
	}
	if old_dyn_idx >= 0 {
		program_release(ctx, old_dyn_idx)
	}

	if len(vert) > 0 {
		new_vert := strings.clone(vert, ctx.allocator)
		if len(cmd.vert_src) > 0 {
			delete(cmd.vert_src, ctx.allocator)
		}
		cmd.vert_src = new_vert
	}
	if len(frag) > 0 {
		new_frag := strings.clone(frag, ctx.allocator)
		if len(cmd.frag_src) > 0 {
			delete(cmd.frag_src, ctx.allocator)
		}
		cmd.frag_src = new_frag
	}
	if replace_defines {
		new_defs: []Shader_Define
		if len(defines) > 0 {
			new_defs = make([]Shader_Define, len(defines), ctx.allocator)
			for d, i in defines {
				new_defs[i] = Shader_Define{
					name  = strings.clone(d.name, ctx.allocator),
					value = strings.clone(d.value, ctx.allocator),
				}
			}
		}
		for d in cmd.defines {
			delete(d.name, ctx.allocator)
			delete(d.value, ctx.allocator)
		}
		if len(cmd.defines) > 0 {
			delete(cmd.defines, ctx.allocator)
		}
		cmd.defines = new_defs
	}

	if len(cmd.uniforms) > 0 {
		if len(cmd.uniform_locs) != len(cmd.uniforms) {
			if len(cmd.uniform_locs) > 0 {
				delete(cmd.uniform_locs, ctx.allocator)
			}
			cmd.uniform_locs = make([]i32, len(cmd.uniforms), ctx.allocator)
		}
		for u, i in cmd.uniforms {
			cmd.uniform_locs[i] = program_uniform_location(ctx, new_prog_idx, u.name)
		}
	}
	if len(cmd.ubos) > 0 {
		if len(cmd.ubo_indices) != len(cmd.ubos) {
			if len(cmd.ubo_indices) > 0 {
				delete(cmd.ubo_indices, ctx.allocator)
			}
			cmd.ubo_indices = make([]i32, len(cmd.ubos), ctx.allocator)
		}
		for u, i in cmd.ubos {
			cmd.ubo_indices[i] = program_ubo_index(ctx, new_prog_idx, u.block_name)
		}
	}
	if len(cmd.label) > 0 {
		apply_object_label(ctx, GL_PROGRAM, ctx.programs[new_prog_idx].gl_id, cmd.label)
	}

	return true
}

shader_reload_all_using_includes :: proc(ctx: ^Context) -> (reloaded: int, failed: int) {
	if ctx == nil || ctx.context_lost {
		return 0, 0
	}
	for i in 0 ..< len(ctx.commands.slots) {
		slot := &ctx.commands.slots[i]
		if !slot.alive {
			continue
		}
		if len(slot.item.vert_src) == 0 && len(slot.item.frag_src) == 0 {
			continue
		}
		if !strings.contains(slot.item.vert_src, "#include") && !strings.contains(slot.item.frag_src, "#include") {
			continue
		}
		h := Command_Handle{id = u32(i + 1), gen = slot.gen}
		if command_reload_shader(ctx, h) {
			reloaded += 1
		} else {
			failed += 1
		}
	}
	return reloaded, failed
}

shader_reload_all_programs :: proc(ctx: ^Context) -> (reloaded: int, failed: int) {
	if ctx == nil || ctx.context_lost {
		return 0, 0
	}
	for i in 0 ..< len(ctx.commands.slots) {
		slot := &ctx.commands.slots[i]
		if !slot.alive {
			continue
		}
		if len(slot.item.vert_src) == 0 && len(slot.item.frag_src) == 0 {
			continue
		}
		h := Command_Handle{id = u32(i + 1), gen = slot.gen}
		if command_reload_shader(ctx, h) {
			reloaded += 1
		} else {
			failed += 1
		}
	}
	invalidate_composed_dynamic_programs(ctx)
	return reloaded, failed
}
