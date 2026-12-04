package oregl

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"

Program_Entry :: struct {
	alive:              bool,
	ref_count:          int,
	gl_id:              u32,
	vert_src:           string,
	frag_src:           string,
	defines:            []Shader_Define,
	attrib_locations:   []Attrib_Location_Binding,
	tf_varyings:        []string,
	tf_mode:            Transform_Feedback_Mode,
	uniform_locs:       map[string]i32,
	uniform_array_lens: map[string]i32,
	attrib_locs:        map[string]i32,
	ubo_indices:        map[string]i32,
}

write_shader_defines :: proc(b: ^strings.Builder, defines: []Shader_Define) {
	for d in defines {
		if len(d.name) == 0 {
			continue
		}
		strings.write_string(b, "#define ")
		strings.write_string(b, d.name)
		if len(d.value) > 0 {
			strings.write_byte(b, ' ')
			strings.write_string(b, d.value)
		}
		strings.write_byte(b, '\n')
	}
}

prepare_shader_source :: proc(
	src: string,
	backend_kind: Backend_Kind,
	allocator: runtime.Allocator,
	defines: []Shader_Define = nil,
) -> string {
	trimmed := strings.trim_left_space(src)
	has_version := strings.has_prefix(trimmed, "#version")

	if backend_kind == .WebGL2 {
		if has_version && len(defines) == 0 {
			return strings.clone(trimmed, allocator)
		}
		b := strings.builder_make(allocator)
		if has_version {
			nl := strings.index_byte(trimmed, '\n')
			if nl >= 0 {
				strings.write_string(&b, trimmed[:nl + 1])
				write_shader_defines(&b, defines)
				strings.write_string(&b, trimmed[nl + 1:])
			} else {
				strings.write_string(&b, trimmed)
				strings.write_byte(&b, '\n')
				write_shader_defines(&b, defines)
			}
		} else {
			strings.write_string(&b, "#version 300 es\n")
			write_shader_defines(&b, defines)
			strings.write_string(&b, "precision highp float;\nprecision highp int;\nprecision highp sampler3D;\nprecision highp sampler2DArray;\nprecision highp isampler2D;\nprecision highp usampler2D;\nprecision highp isampler3D;\nprecision highp usampler3D;\nprecision highp isampler2DArray;\nprecision highp usampler2DArray;\nprecision highp sampler2DShadow;\nprecision highp samplerCubeShadow;\nprecision highp sampler2DArrayShadow;\n")
			strings.write_string(&b, src)
		}
		return strings.to_string(b)
	}

	b := strings.builder_make(allocator)
	strings.write_string(&b, "#version 330 core\n")
	write_shader_defines(&b, defines)

	rest := src
	if has_version {
		nl := strings.index_byte(trimmed, '\n')
		if nl >= 0 {
			rest = trimmed[nl + 1:]
		} else {
			rest = ""
		}
	}

	it := rest
	for line in strings.split_lines_iterator(&it) {
		cur := line
		stripped_any := false
		for {
			lt := strings.trim_left_space(cur)
			if !(strings.has_prefix(lt, "precision ") || strings.has_prefix(lt, "precision\t")) {
				break
			}
			semi := strings.index_byte(lt, ';')
			if semi < 0 {
				break
			}
			cur = lt[semi + 1:]
			stripped_any = true
		}
		if stripped_any && len(strings.trim_space(cur)) == 0 {
			continue
		}
		strings.write_string(&b, cur)
		strings.write_byte(&b, '\n')
	}

	return strings.to_string(b)
}

tf_varyings_equal :: proc(a, b: []string) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

defines_equal :: proc(a, b: []Shader_Define) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		if a[i].name != b[i].name || a[i].value != b[i].value {
			return false
		}
	}
	return true
}

attrib_locations_equal :: proc(a, b: []Attrib_Location_Binding) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		if a[i].name != b[i].name || a[i].location != b[i].location {
			return false
		}
	}
	return true
}

compile_and_link_program :: proc(
	ctx: ^Context,
	vert_src: string,
	frag_src: string,
	defines: []Shader_Define,
	tf_varyings: []string,
	tf_mode: Transform_Feedback_Mode,
	attrib_locations: []Attrib_Location_Binding = nil,
) -> (u32, bool) {
	b := &ctx.backend
	vs_src := prepare_shader_source(vert_src, b.kind, ctx.allocator, defines)
	defer delete(vs_src, ctx.allocator)
	fs_src := prepare_shader_source(frag_src, b.kind, ctx.allocator, defines)
	defer delete(fs_src, ctx.allocator)

	vs := b.create_shader(b, GL_VERTEX_SHADER)
	if vs == 0 {
		set_error(ctx, "failed to create vertex shader")
		return 0, false
	}
	b.shader_source(b, vs, vs_src)
	vs_ok, vs_log := b.compile_shader(b, vs)
	if !vs_ok {
		set_error(ctx, vs_log)
		b.delete_shader(b, vs)
		return 0, false
	}

	fs := b.create_shader(b, GL_FRAGMENT_SHADER)
	if fs == 0 {
		set_error(ctx, "failed to create fragment shader")
		b.delete_shader(b, vs)
		return 0, false
	}
	b.shader_source(b, fs, fs_src)
	fs_ok, fs_log := b.compile_shader(b, fs)
	if !fs_ok {
		set_error(ctx, fs_log)
		b.delete_shader(b, vs)
		b.delete_shader(b, fs)
		return 0, false
	}

	prog := b.create_program(b)
	if prog == 0 {
		set_error(ctx, "failed to create shader program")
		b.delete_shader(b, vs)
		b.delete_shader(b, fs)
		return 0, false
	}

	b.attach_shader(b, prog, vs)
	b.attach_shader(b, prog, fs)

	for al in attrib_locations {
		if len(al.name) > 0 {
			b.bind_attrib_location(b, prog, al.location, al.name)
		}
	}

	if len(tf_varyings) > 0 {
		gl_mode := tf_mode == .Separate ? GL_SEPARATE_ATTRIBS : GL_INTERLEAVED_ATTRIBS
		b.transform_feedback_varyings(b, prog, tf_varyings, gl_mode)
	}

	link_ok, link_log := b.link_program(b, prog)
	b.detach_shader(b, prog, vs)
	b.detach_shader(b, prog, fs)
	b.delete_shader(b, vs)
	b.delete_shader(b, fs)

	if !link_ok {
		set_error(ctx, link_log)
		b.delete_program(b, prog)
		return 0, false
	}

	return prog, true
}

program_acquire :: proc(
	ctx: ^Context,
	vert_src: string,
	frag_src: string,
	tf_varyings: []string = nil,
	tf_mode: Transform_Feedback_Mode = .Interleaved,
	defines: []Shader_Define = nil,
	attrib_locations: []Attrib_Location_Binding = nil,
) -> (int, bool) {
	for &entry, idx in ctx.programs {
		if !entry.alive {
			continue
		}
		if entry.vert_src == vert_src && entry.frag_src == frag_src &&
		   entry.tf_mode == tf_mode &&
		   defines_equal(entry.defines, defines) &&
		   attrib_locations_equal(entry.attrib_locations, attrib_locations) &&
		   tf_varyings_equal(entry.tf_varyings, tf_varyings) {
			entry.ref_count += 1
			return idx, true
		}
	}

	prog, ok := compile_and_link_program(ctx, vert_src, frag_src, defines, tf_varyings, tf_mode, attrib_locations)
	if !ok {
		return -1, false
	}

	cloned_defines: []Shader_Define
	if len(defines) > 0 {
		cloned_defines = make([]Shader_Define, len(defines), ctx.allocator)
		for d, i in defines {
			cloned_defines[i] = Shader_Define{
				name  = strings.clone(d.name, ctx.allocator),
				value = strings.clone(d.value, ctx.allocator),
			}
		}
	}

	cloned_alocs: []Attrib_Location_Binding
	if len(attrib_locations) > 0 {
		cloned_alocs = make([]Attrib_Location_Binding, len(attrib_locations), ctx.allocator)
		for al, i in attrib_locations {
			cloned_alocs[i] = Attrib_Location_Binding{
				name     = strings.clone(al.name, ctx.allocator),
				location = al.location,
			}
		}
	}

	cloned_varyings: []string
	if len(tf_varyings) > 0 {
		cloned_varyings = make([]string, len(tf_varyings), ctx.allocator)
		for v, i in tf_varyings {
			cloned_varyings[i] = strings.clone(v, ctx.allocator)
		}
	}

	entry := Program_Entry{
		alive              = true,
		ref_count          = 1,
		gl_id              = prog,
		vert_src           = strings.clone(vert_src, ctx.allocator),
		frag_src           = strings.clone(frag_src, ctx.allocator),
		defines            = cloned_defines,
		attrib_locations   = cloned_alocs,
		tf_varyings        = cloned_varyings,
		tf_mode      = tf_mode,
		uniform_locs       = make(map[string]i32, 16, ctx.allocator),
		uniform_array_lens = make(map[string]i32, 8, ctx.allocator),
		attrib_locs        = make(map[string]i32, 8, ctx.allocator),
		ubo_indices        = make(map[string]i32, 4, ctx.allocator),
	}

	ctx.stats.program_count += 1

	for &slot, idx in ctx.programs {
		if !slot.alive {
			slot = entry
			return idx, true
		}
	}

	append(&ctx.programs, entry)
	return len(ctx.programs) - 1, true
}

clear_program_location_maps :: proc(ctx: ^Context, entry: ^Program_Entry) {
	for k in entry.uniform_locs {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.uniform_locs)
	for k in entry.uniform_array_lens {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.uniform_array_lens)
	for k in entry.attrib_locs {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.attrib_locs)
	for k in entry.ubo_indices {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.ubo_indices)
}

restore_programs :: proc(ctx: ^Context) {
	for &entry in ctx.programs {
		if !entry.alive {
			continue
		}
		clear_program_location_maps(ctx, &entry)
		prog, ok := compile_and_link_program(ctx, entry.vert_src, entry.frag_src, entry.defines, entry.tf_varyings, entry.tf_mode, entry.attrib_locations)
		if ok {
			entry.gl_id = prog
		} else {
			entry.gl_id = 0
		}
	}
}

destroy_program_entry :: proc(ctx: ^Context, entry: ^Program_Entry) {
	if !entry.alive {
		return
	}
	if ctx.current_program == entry.gl_id {
		ctx.current_program = 0
	}
	if entry.gl_id != 0 {
		ctx.backend.delete_program(&ctx.backend, entry.gl_id)
	}
	delete(entry.vert_src, ctx.allocator)
	delete(entry.frag_src, ctx.allocator)
	for d in entry.defines {
		delete(d.name, ctx.allocator)
		delete(d.value, ctx.allocator)
	}
	if len(entry.defines) > 0 {
		delete(entry.defines, ctx.allocator)
	}
	for al in entry.attrib_locations {
		delete(al.name, ctx.allocator)
	}
	if len(entry.attrib_locations) > 0 {
		delete(entry.attrib_locations, ctx.allocator)
	}
	for v in entry.tf_varyings {
		delete(v, ctx.allocator)
	}
	if len(entry.tf_varyings) > 0 {
		delete(entry.tf_varyings, ctx.allocator)
	}
	clear_program_location_maps(ctx, entry)
	delete(entry.uniform_locs)
	delete(entry.uniform_array_lens)
	delete(entry.attrib_locs)
	delete(entry.ubo_indices)
	entry^ = {}
	ctx.stats.program_count -= 1
}

program_release :: proc(ctx: ^Context, idx: int) {
	if idx < 0 || idx >= len(ctx.programs) {
		return
	}
	entry := &ctx.programs[idx]
	if !entry.alive {
		return
	}
	entry.ref_count -= 1
	if entry.ref_count <= 0 {
		destroy_program_entry(ctx, entry)
	}
}

program_uniform_location :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return -1
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return -1
	}
	if loc, found := entry.uniform_locs[name]; found {
		return loc
	}
	loc := ctx.backend.get_uniform_location(&ctx.backend, entry.gl_id, name)
	key := strings.clone(name, ctx.allocator)
	entry.uniform_locs[key] = loc
	return loc
}

program_uniform_array_len :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if !ctx.limits.is_webgl2 || prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return 0
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return 0
	}
	if cached, found := entry.uniform_array_lens[name]; found {
		return cached
	}

	base := name
	start_idx := 0
	if len(name) > 2 && name[len(name) - 1] == ']' {
		lb := strings.last_index_byte(name, '[')
		if lb >= 0 {
			if parsed, ok := strconv.parse_int(name[lb + 1:len(name) - 1]); ok && parsed >= 0 {
				start_idx = parsed
				base = name[:lb]
			}
		}
	}

	probe_buf: [256]byte
	probe_loc := proc(b: ^GL_Backend, prog: u32, base_name: string, idx: int, buf: []byte) -> i32 {
		s := fmt.bprintf(buf, "%s[%d]", base_name, idx)
		return b.get_uniform_location(b, prog, s)
	}

	b := &ctx.backend
	if probe_loc(b, entry.gl_id, base, start_idx, probe_buf[:]) < 0 {
		key := strings.clone(name, ctx.allocator)
		entry.uniform_array_lens[key] = 0
		return 0
	}

	lo := 1
	hi := 1
	for hi < 4096 {
		if probe_loc(b, entry.gl_id, base, start_idx + hi, probe_buf[:]) < 0 {
			break
		}
		lo = hi + 1
		hi *= 2
	}
	r := hi
	for lo < r {
		mid := lo + (r - lo) / 2
		if probe_loc(b, entry.gl_id, base, start_idx + mid, probe_buf[:]) >= 0 {
			lo = mid + 1
		} else {
			r = mid
		}
	}

	count := i32(lo)
	key := strings.clone(name, ctx.allocator)
	entry.uniform_array_lens[key] = count
	return count
}

program_attrib_location :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return -1
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return -1
	}
	if loc, found := entry.attrib_locs[name]; found {
		return loc
	}
	loc := ctx.backend.get_attrib_location(&ctx.backend, entry.gl_id, name)
	key := strings.clone(name, ctx.allocator)
	entry.attrib_locs[key] = loc
	return loc
}

program_ubo_index :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return -1
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return -1
	}
	if idx, found := entry.ubo_indices[name]; found {
		return idx
	}
	idx := ctx.backend.get_uniform_block_index(&ctx.backend, entry.gl_id, name)
	key := strings.clone(name, ctx.allocator)
	entry.ubo_indices[key] = idx
	return idx
}

use_program_cached :: proc(ctx: ^Context, gl_id: u32) {
	if ctx.current_program != gl_id {
		ctx.backend.use_program(&ctx.backend, gl_id)
		ctx.current_program = gl_id
		ctx.stats.state_changes += 1
	}
}
