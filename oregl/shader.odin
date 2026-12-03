package oregl

import "base:runtime"
import "core:strings"

Program_Entry :: struct {
	alive:          bool,
	ref_count:      int,
	gl_id:          u32,
	vert_src:       string,
	frag_src:       string,
	tf_varyings:    []string,
	tf_mode:        Transform_Feedback_Mode,
	uniform_locs:   map[string]i32,
	attrib_locs:    map[string]i32,
	ubo_indices:    map[string]i32,
}

prepare_shader_source :: proc(src: string, backend_kind: Backend_Kind, allocator: runtime.Allocator) -> string {
	trimmed := strings.trim_left_space(src)
	has_version := strings.has_prefix(trimmed, "#version")

	if backend_kind == .WebGL2 {
		if has_version {
			return strings.clone(src, allocator)
		}
		b := strings.builder_make(allocator)
		strings.write_string(&b, "#version 300 es\nprecision highp float;\nprecision highp int;\n")
		strings.write_string(&b, src)
		return strings.to_string(b)
	}

	b := strings.builder_make(allocator)
	strings.write_string(&b, "#version 330 core\n")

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
		lt := strings.trim_left_space(line)
		if strings.has_prefix(lt, "precision ") && strings.has_suffix(strings.trim_right_space(lt), ";") {
			continue
		}
		strings.write_string(&b, line)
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

program_acquire :: proc(
	ctx: ^Context,
	vert_src: string,
	frag_src: string,
	tf_varyings: []string = nil,
	tf_mode: Transform_Feedback_Mode = .Interleaved,
) -> (int, bool) {
	for &entry, idx in ctx.programs {
		if !entry.alive {
			continue
		}
		if entry.vert_src == vert_src && entry.frag_src == frag_src &&
		   entry.tf_mode == tf_mode && tf_varyings_equal(entry.tf_varyings, tf_varyings) {
			entry.ref_count += 1
			return idx, true
		}
	}

	b := &ctx.backend
	vs_src := prepare_shader_source(vert_src, b.kind, ctx.allocator)
	defer delete(vs_src, ctx.allocator)
	fs_src := prepare_shader_source(frag_src, b.kind, ctx.allocator)
	defer delete(fs_src, ctx.allocator)

	vs := b.create_shader(b, GL_VERTEX_SHADER)
	if vs == 0 {
		set_error(ctx, "failed to create vertex shader")
		return -1, false
	}
	b.shader_source(b, vs, vs_src)
	vs_ok, vs_log := b.compile_shader(b, vs)
	if !vs_ok {
		set_error(ctx, vs_log)
		b.delete_shader(b, vs)
		return -1, false
	}

	fs := b.create_shader(b, GL_FRAGMENT_SHADER)
	if fs == 0 {
		set_error(ctx, "failed to create fragment shader")
		b.delete_shader(b, vs)
		return -1, false
	}
	b.shader_source(b, fs, fs_src)
	fs_ok, fs_log := b.compile_shader(b, fs)
	if !fs_ok {
		set_error(ctx, fs_log)
		b.delete_shader(b, vs)
		b.delete_shader(b, fs)
		return -1, false
	}

	prog := b.create_program(b)
	if prog == 0 {
		set_error(ctx, "failed to create shader program")
		b.delete_shader(b, vs)
		b.delete_shader(b, fs)
		return -1, false
	}

	b.attach_shader(b, prog, vs)
	b.attach_shader(b, prog, fs)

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
		return -1, false
	}

	cloned_varyings: []string
	if len(tf_varyings) > 0 {
		cloned_varyings = make([]string, len(tf_varyings), ctx.allocator)
		for v, i in tf_varyings {
			cloned_varyings[i] = strings.clone(v, ctx.allocator)
		}
	}

	entry := Program_Entry{
		alive        = true,
		ref_count    = 1,
		gl_id        = prog,
		vert_src     = strings.clone(vert_src, ctx.allocator),
		frag_src     = strings.clone(frag_src, ctx.allocator),
		tf_varyings  = cloned_varyings,
		tf_mode      = tf_mode,
		uniform_locs = make(map[string]i32, 16, ctx.allocator),
		attrib_locs  = make(map[string]i32, 8, ctx.allocator),
		ubo_indices  = make(map[string]i32, 4, ctx.allocator),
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
	for v in entry.tf_varyings {
		delete(v, ctx.allocator)
	}
	if len(entry.tf_varyings) > 0 {
		delete(entry.tf_varyings, ctx.allocator)
	}
	for k in entry.uniform_locs {
		delete(k, ctx.allocator)
	}
	delete(entry.uniform_locs)
	for k in entry.attrib_locs {
		delete(k, ctx.allocator)
	}
	delete(entry.attrib_locs)
	for k in entry.ubo_indices {
		delete(k, ctx.allocator)
	}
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
	if !entry.alive {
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

program_attrib_location :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return -1
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive {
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
	if !entry.alive {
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
