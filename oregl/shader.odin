package oregl

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"

Program_Entry :: struct {
	alive:                   bool,
	ref_count:               int,
	gl_id:                   u32,
	vert_src:                string,
	frag_src:                string,
	raw_vert_src:            string,
	raw_frag_src:            string,
	uses_includes:           bool,
	include_gen:             u64,
	global_define_gen:       u64,
	defines:                 []Shader_Define,
	attrib_locations:        []Attrib_Location_Binding,
	tf_varyings:             []string,
	tf_mode:                 Transform_Feedback_Mode,
	uniform_locs:            map[string]i32,
	uniform_array_lens:      map[string]i32,
	active_uniforms:         map[string]Active_Uniform_Info,
	active_ubo_sizes:        map[i32]i32,
	warned_missing_uniforms: map[string]bool,
	warned_missing_ubos:     map[string]bool,
	attrib_locs:             map[string]i32,
	ubo_indices:             map[string]i32,
}

shader_register_include :: proc(ctx: ^Context, name: string, source: string) -> bool {
	if ctx == nil {
		return false
	}
	if len(name) == 0 {
		report_misuse(ctx, .Shader, "shader_register_include requires a non-empty name")
		return false
	}
	for i in 0 ..< len(name) {
		ch := name[i]
		if ch == '\n' || ch == '\r' || ch == '"' || ch == '<' || ch == '>' {
			report_misuse(ctx, .Shader, "shader_register_include name contains invalid characters")
			return false
		}
	}
	if old_val, exists := ctx.shader_includes[name]; exists {
		delete(old_val, ctx.allocator)
		ctx.shader_includes[name] = strings.clone(source, ctx.allocator)
	} else {
		ctx.shader_includes[strings.clone(name, ctx.allocator)] = strings.clone(source, ctx.allocator)
	}
	ctx.include_gen += 1
	return true
}

shader_unregister_include :: proc(ctx: ^Context, name: string) {
	if ctx == nil || len(name) == 0 {
		return
	}
	if name in ctx.shader_includes {
		key, val := delete_key(&ctx.shader_includes, name)
		delete(key, ctx.allocator)
		delete(val, ctx.allocator)
		ctx.include_gen += 1
	}
}

shader_clear_includes :: proc(ctx: ^Context) {
	if ctx == nil {
		return
	}
	if len(ctx.shader_includes) > 0 {
		ctx.include_gen += 1
	}
	for k, v in ctx.shader_includes {
		delete(k, ctx.allocator)
		delete(v, ctx.allocator)
	}
	runtime.clear_map(&ctx.shader_includes)
}

shader_set_global_define :: proc(ctx: ^Context, name: string, value: string = "") -> bool {
	if ctx == nil {
		return false
	}
	if len(name) == 0 {
		report_misuse(ctx, .Shader, "shader_set_global_define requires a non-empty name")
		return false
	}
	check := [1]Shader_Define{{name = name, value = value}}
	if !validate_shader_defines(ctx, check[:]) {
		return false
	}
	for &d in ctx.global_defines {
		if d.name == name {
			if d.value == value {
				return true
			}
			delete(d.value, ctx.allocator)
			d.value = strings.clone(value, ctx.allocator)
			ctx.global_define_gen += 1
			invalidate_composed_dynamic_programs(ctx)
			return true
		}
	}
	append(&ctx.global_defines, Shader_Define{
		name  = strings.clone(name, ctx.allocator),
		value = strings.clone(value, ctx.allocator),
	})
	ctx.global_define_gen += 1
	invalidate_composed_dynamic_programs(ctx)
	return true
}

shader_unset_global_define :: proc(ctx: ^Context, name: string) -> bool {
	if ctx == nil || len(name) == 0 {
		return false
	}
	for d, i in ctx.global_defines {
		if d.name == name {
			delete(d.name, ctx.allocator)
			delete(d.value, ctx.allocator)
			ordered_remove(&ctx.global_defines, i)
			ctx.global_define_gen += 1
			invalidate_composed_dynamic_programs(ctx)
			return true
		}
	}
	return false
}

shader_clear_global_defines :: proc(ctx: ^Context) {
	if ctx == nil || len(ctx.global_defines) == 0 {
		return
	}
	for d in ctx.global_defines {
		delete(d.name, ctx.allocator)
		delete(d.value, ctx.allocator)
	}
	runtime.clear_dynamic_array(&ctx.global_defines)
	ctx.global_define_gen += 1
	invalidate_composed_dynamic_programs(ctx)
}

@(private="package")
merge_shader_defines :: proc(ctx: ^Context, local_defines: []Shader_Define, allocator: runtime.Allocator) -> (merged: []Shader_Define, allocated: bool) {
	if ctx == nil || len(ctx.global_defines) == 0 {
		return local_defines, false
	}
	out := make([dynamic]Shader_Define, 0, len(ctx.global_defines) + len(local_defines), allocator)
	for gd in ctx.global_defines {
		if len(gd.name) == 0 {
			continue
		}
		overridden := false
		for ld in local_defines {
			if ld.name == gd.name {
				overridden = true
				break
			}
		}
		if !overridden {
			append(&out, gd)
		}
	}
	for ld in local_defines {
		if len(ld.name) == 0 {
			continue
		}
		append(&out, ld)
	}
	return out[:], true
}

@(private="package")
effective_defines_equal :: proc(cached: []Shader_Define, global_defs: []Shader_Define, local_defs: []Shader_Define) -> bool {
	if len(global_defs) == 0 {
		return defines_equal(cached, local_defs)
	}
	ci := 0
	for gd in global_defs {
		if len(gd.name) == 0 {
			continue
		}
		overridden := false
		for ld in local_defs {
			if ld.name == gd.name {
				overridden = true
				break
			}
		}
		if overridden {
			continue
		}
		if ci >= len(cached) || cached[ci].name != gd.name || cached[ci].value != gd.value {
			return false
		}
		ci += 1
	}
	for ld in local_defs {
		if len(ld.name) == 0 {
			continue
		}
		if ci >= len(cached) || cached[ci].name != ld.name || cached[ci].value != ld.value {
			return false
		}
		ci += 1
	}
	return ci == len(cached)
}

@(private="package")
Shader_Source_File :: struct {
	name:   string,
	source: string,
}

@(private="package")
Shader_Source_Map :: struct {
	files: [dynamic]Shader_Source_File,
}

@(private="package")
shader_source_map_init :: proc(main_name: string, main_src: string, allocator: runtime.Allocator) -> Shader_Source_Map {
	m := Shader_Source_Map{
		files = make([dynamic]Shader_Source_File, 0, 4, allocator),
	}
	append(&m.files, Shader_Source_File{name = main_name, source = main_src})
	return m
}

@(private="package")
shader_source_map_destroy :: proc(m: ^Shader_Source_Map) {
	delete(m.files)
}

@(private="package")
shader_source_map_intern :: proc(m: ^Shader_Source_Map, name: string, source: string) -> int {
	for f, idx in m.files {
		if idx > 0 && f.name == name {
			return idx
		}
	}
	append(&m.files, Shader_Source_File{name = name, source = source})
	return len(m.files) - 1
}

@(private="package")
shader_source_line :: proc(src: string, line_no: int) -> (string, bool) {
	if line_no < 1 {
		return "", false
	}
	cur := 1
	it := src
	for line in strings.split_lines_iterator(&it) {
		if cur == line_no {
			return strings.trim_right(line, "\r"), true
		}
		cur += 1
	}
	return "", false
}

@(private="package")
is_ascii_digit :: proc(c: byte) -> bool {
	return c >= '0' && c <= '9'
}

@(private="package")
parse_uint_at :: proc(s: string, start: int) -> (val: int, end: int, ok: bool) {
	i := start
	if i >= len(s) || !is_ascii_digit(s[i]) {
		return 0, start, false
	}
	v := 0
	for i < len(s) && is_ascii_digit(s[i]) {
		v = v * 10 + int(s[i] - '0')
		i += 1
	}
	return v, i, true
}

@(private="package")
parse_shader_log_location :: proc(line: string) -> (file_id: int, line_no: int, loc_start: int, loc_end: int, ok: bool) {
	prefix_end := 0
	if strings.has_prefix(line, "ERROR:") {
		prefix_end = len("ERROR:")
	} else if strings.has_prefix(line, "WARNING:") {
		prefix_end = len("WARNING:")
	}
	if prefix_end > 0 {
		i := prefix_end
		for i < len(line) && (line[i] == ' ' || line[i] == '\t') {
			i += 1
		}
		f_id, e1, ok1 := parse_uint_at(line, i)
		if ok1 && e1 < len(line) && line[e1] == ':' {
			l_no, e2, ok2 := parse_uint_at(line, e1 + 1)
			if ok2 && e2 < len(line) && line[e2] == ':' {
				return f_id, l_no, i, e2, true
			}
		}
	}

	i := 0
	for i < len(line) && (line[i] == ' ' || line[i] == '\t') {
		i += 1
	}
	f_id, e1, ok1 := parse_uint_at(line, i)
	if ok1 && e1 < len(line) {
		if line[e1] == '(' {
			l_no, e2, ok2 := parse_uint_at(line, e1 + 1)
			if ok2 && e2 < len(line) && line[e2] == ')' {
				return f_id, l_no, i, e2 + 1, true
			}
		} else if line[e1] == ':' {
			l_no, e2, ok2 := parse_uint_at(line, e1 + 1)
			if ok2 && e2 < len(line) && (line[e2] == '(' || line[e2] == ':') {
				return f_id, l_no, i, e2, true
			}
		}
	}
	return 0, 0, 0, 0, false
}

@(private="package")
format_shader_error_log :: proc(
	stage: string,
	label: string,
	raw_log: string,
	src_map: ^Shader_Source_Map,
	allocator: runtime.Allocator,
) -> string {
	b := strings.builder_make(allocator)
	if len(label) > 0 {
		fmt.sbprintf(&b, "[%s] %s shader compile error: ", label, stage)
	} else {
		fmt.sbprintf(&b, "%s shader compile error: ", stage)
	}
	trimmed_log := strings.trim_space(raw_log)
	if len(trimmed_log) == 0 {
		strings.write_string(&b, "unknown compile error")
		return strings.to_string(b)
	}

	snippets := 0
	line_idx := 0
	it := trimmed_log
	for line in strings.split_lines_iterator(&it) {
		if line_idx > 0 {
			strings.write_byte(&b, '\n')
		}
		line_idx += 1
		if src_map != nil {
			f_id, l_no, l_start, l_end, ok := parse_shader_log_location(line)
			if ok && f_id >= 0 && f_id < len(src_map.files) && l_no >= 1 {
				f := src_map.files[f_id]
				strings.write_string(&b, line[:l_start])
				fmt.sbprintf(&b, "%s:%d", f.name, l_no)
				strings.write_string(&b, line[l_end:])
				if snippets < 4 {
					if src_line, has_src := shader_source_line(f.source, l_no); has_src {
						fmt.sbprintf(&b, "\n    %d | %s", l_no, src_line)
						snippets += 1
					}
				}
				continue
			}
		}
		strings.write_string(&b, line)
	}
	return strings.to_string(b)
}

@(private="package")
update_block_comment_state :: proc(line: string, in_comment: ^bool) {
	i := 0
	for i < len(line) {
		if in_comment^ {
			if i + 1 < len(line) && line[i] == '*' && line[i + 1] == '/' {
				in_comment^ = false
				i += 2
				continue
			}
			i += 1
		} else {
			if i + 1 < len(line) && line[i] == '/' && line[i + 1] == '/' {
				return
			}
			if i + 1 < len(line) && line[i] == '/' && line[i + 1] == '*' {
				in_comment^ = true
				i += 2
				continue
			}
			i += 1
		}
	}
}

@(private="package")
parse_include_directive :: proc(line: string) -> (name: string, trailing_out: string, is_include: bool, valid: bool) {
	lt := strings.trim_left_space(line)
	if !strings.has_prefix(lt, "#include") {
		return "", "", false, true
	}
	rest := lt[len("#include"):]
	if len(rest) > 0 && rest[0] != ' ' && rest[0] != '\t' && rest[0] != '"' && rest[0] != '<' {
		return "", "", false, true
	}
	rest = strings.trim_left_space(rest)
	if len(rest) < 3 {
		return "", "", true, false
	}
	close_ch: byte = 0
	if rest[0] == '"' {
		close_ch = '"'
	} else if rest[0] == '<' {
		close_ch = '>'
	} else {
		return "", "", true, false
	}
	end_idx := strings.index_byte(rest[1:], close_ch)
	if end_idx <= 0 {
		return "", "", true, false
	}
	inc_name := rest[1 : 1 + end_idx]
	trailing := strings.trim_space(rest[2 + end_idx:])
	if len(trailing) > 0 && !strings.has_prefix(trailing, "//") && !strings.has_prefix(trailing, "/*") {
		return "", "", true, false
	}
	return inc_name, trailing, true, true
}

@(private="package")
expand_shader_includes_rec :: proc(
	ctx: ^Context,
	src: string,
	out: ^strings.Builder,
	stack: ^[MAX_SHADER_INCLUDE_DEPTH]string,
	depth: int,
	file_id: int,
	src_map: ^Shader_Source_Map,
) -> bool {
	in_comment := false
	line_no := 0
	it := src
	for line in strings.split_lines_iterator(&it) {
		line_no += 1
		if !in_comment {
			inc_name, trailing, is_inc, valid := parse_include_directive(line)
			if is_inc {
				if !valid {
					report_misuse(ctx, .Shader, "malformed #include directive in shader source")
					return false
				}
				if depth >= MAX_SHADER_INCLUDE_DEPTH {
					report_misuse(ctx, .Shader, "shader #include nesting exceeded MAX_SHADER_INCLUDE_DEPTH")
					return false
				}
				for s_i in 0 ..< depth {
					if stack[s_i] == inc_name {
						buf: [256]byte
						msg := fmt.bprintf(buf[:], "circular shader #include detected: \"%s\"", inc_name)
						report_misuse(ctx, .Shader, msg)
						return false
					}
				}
				inc_src, found := ctx.shader_includes[inc_name]
				if !found {
					buf: [256]byte
					msg := fmt.bprintf(buf[:], "unregistered shader #include: \"%s\"", inc_name)
					report_misuse(ctx, .Shader, msg)
					return false
				}
				inc_file_id := 0
				if src_map != nil {
					inc_file_id = shader_source_map_intern(src_map, inc_name, inc_src)
				}
				fmt.sbprintf(out, "#line 1 %d\n", inc_file_id)
				stack[depth] = inc_name
				if !expand_shader_includes_rec(ctx, inc_src, out, stack, depth + 1, inc_file_id, src_map) {
					return false
				}
				fmt.sbprintf(out, "#line %d %d\n", line_no + 1, file_id)
				if len(trailing) > 0 {
					update_block_comment_state(trailing, &in_comment)
				}
				continue
			}
		}
		strings.write_string(out, line)
		strings.write_byte(out, '\n')
		update_block_comment_state(line, &in_comment)
	}
	return true
}

@(private="package")
resolve_shader_includes_mapped :: proc(
	ctx: ^Context,
	src: string,
	main_name: string,
	allocator: runtime.Allocator,
) -> (resolved: string, src_map: Shader_Source_Map, allocated: bool, ok: bool) {
	src_map = shader_source_map_init(main_name, src, allocator)
	if !strings.contains(src, "#include") {
		return src, src_map, false, true
	}
	b := strings.builder_make(allocator)
	stack: [MAX_SHADER_INCLUDE_DEPTH]string
	if !expand_shader_includes_rec(ctx, src, &b, &stack, 0, 0, &src_map) {
		strings.builder_destroy(&b)
		shader_source_map_destroy(&src_map)
		return "", {}, false, false
	}
	return strings.to_string(b), src_map, true, true
}

@(private="package")
resolve_shader_includes :: proc(ctx: ^Context, src: string, allocator: runtime.Allocator) -> (resolved: string, allocated: bool, ok: bool) {
	res, sm, alloced, ok_res := resolve_shader_includes_mapped(ctx, src, "shader", allocator)
	shader_source_map_destroy(&sm)
	return res, alloced, ok_res
}

@(private="package")
validate_shader_defines :: proc(ctx: ^Context, defines: []Shader_Define) -> bool {
	for d in defines {
		if len(d.name) == 0 {
			continue
		}
		for i in 0 ..< len(d.name) {
			ch := d.name[i]
			if ch == '\n' || ch == '\r' || ch == ' ' || ch == '\t' {
				report_misuse(ctx, .Shader, "Shader_Define name cannot contain whitespace or newlines")
				return false
			}
		}
		for i in 0 ..< len(d.value) {
			ch := d.value[i]
			if ch == '\n' || ch == '\r' {
				report_misuse(ctx, .Shader, "Shader_Define value cannot contain newlines")
				return false
			}
		}
	}
	return true
}

@(private="package")
skip_ws_and_comments :: proc(src: string) -> int {
	i := 0
	n := len(src)
	for i < n {
		c := src[i]
		if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
			i += 1
			continue
		}
		if i + 1 < n && c == '/' && src[i + 1] == '/' {
			i += 2
			for i < n && src[i] != '\n' {
				i += 1
			}
			continue
		}
		if i + 1 < n && c == '/' && src[i + 1] == '*' {
			i += 2
			for i + 1 < n && !(src[i] == '*' && src[i + 1] == '/') {
				i += 1
			}
			if i + 1 < n {
				i += 2
			} else {
				i = n
			}
			continue
		}
		break
	}
	return i
}

@(private="package")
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

@(private="package")
is_google_include_extension :: proc(line: string) -> bool {
	lt := strings.trim_left_space(line)
	if !(strings.has_prefix(lt, "#extension ") || strings.has_prefix(lt, "#extension\t")) {
		return false
	}
	rest := strings.trim_left_space(lt[len("#extension"):])
	if !strings.has_prefix(rest, "GL_GOOGLE_include_directive") {
		return false
	}
	after := rest[len("GL_GOOGLE_include_directive"):]
	if len(after) > 0 && after[0] != ' ' && after[0] != '\t' && after[0] != ':' {
		return false
	}
	return true
}

@(private="package")
count_newlines :: proc(s: string) -> int {
	n := 0
	for i in 0 ..< len(s) {
		if s[i] == '\n' {
			n += 1
		}
	}
	return n
}

prepare_shader_source :: proc(
	src: string,
	backend_kind: Backend_Kind,
	allocator: runtime.Allocator,
	defines: []Shader_Define = nil,
) -> string {
	first_tok := skip_ws_and_comments(src)
	trimmed := src[first_tok:]
	has_version := strings.has_prefix(trimmed, "#version")
	leading_newlines := count_newlines(src[:first_tok])

	if backend_kind == .WebGL2 {
		has_google_ext := strings.contains(trimmed, "GL_GOOGLE_include_directive")
		if has_version && len(defines) == 0 && first_tok == 0 && !has_google_ext {
			return strings.clone(trimmed, allocator)
		}
		b := strings.builder_make(allocator)
		if has_version {
			nl := strings.index_byte(trimmed, '\n')
			if nl >= 0 {
				strings.write_string(&b, trimmed[:nl + 1])
				write_shader_defines(&b, defines)
				if len(defines) > 0 || leading_newlines > 0 {
					fmt.sbprintf(&b, "#line %d 0\n", leading_newlines + 2)
				}
				if !has_google_ext {
					strings.write_string(&b, trimmed[nl + 1:])
				} else {
					it := trimmed[nl + 1:]
					for line in strings.split_lines_iterator(&it) {
						if is_google_include_extension(line) {
							strings.write_byte(&b, '\n')
							continue
						}
						strings.write_string(&b, line)
						strings.write_byte(&b, '\n')
					}
				}
			} else {
				strings.write_string(&b, trimmed)
				strings.write_byte(&b, '\n')
				write_shader_defines(&b, defines)
			}
		} else {
			strings.write_string(&b, "#version 300 es\n")
			ext_body := strings.builder_make(allocator)
			defer strings.builder_destroy(&ext_body)
			it := src
			for line in strings.split_lines_iterator(&it) {
				if is_google_include_extension(line) {
					strings.write_byte(&ext_body, '\n')
					continue
				}
				lt := strings.trim_left_space(line)
				if strings.has_prefix(lt, "#extension ") || strings.has_prefix(lt, "#extension\t") {
					strings.write_string(&b, lt)
					strings.write_byte(&b, '\n')
					strings.write_byte(&ext_body, '\n')
				} else {
					strings.write_string(&ext_body, line)
					strings.write_byte(&ext_body, '\n')
				}
			}
			write_shader_defines(&b, defines)
			strings.write_string(&b, "precision highp float;\nprecision highp int;\nprecision highp sampler2D;\nprecision highp samplerCube;\nprecision highp sampler3D;\nprecision highp sampler2DArray;\nprecision highp isampler2D;\nprecision highp usampler2D;\nprecision highp isamplerCube;\nprecision highp usamplerCube;\nprecision highp isampler3D;\nprecision highp usampler3D;\nprecision highp isampler2DArray;\nprecision highp usampler2DArray;\nprecision highp sampler2DShadow;\nprecision highp samplerCubeShadow;\nprecision highp sampler2DArrayShadow;\n")
			strings.write_string(&b, "#line 1 0\n")
			strings.write_string(&b, strings.to_string(ext_body))
		}
		return strings.to_string(b)
	}

	b := strings.builder_make(allocator)
	strings.write_string(&b, "#version 330 core\n")
	write_shader_defines(&b, defines)

	rest := src
	body_start_line := 1
	if has_version {
		body_start_line = leading_newlines + 2
		nl := strings.index_byte(trimmed, '\n')
		if nl >= 0 {
			rest = trimmed[nl + 1:]
		} else {
			rest = ""
		}
	}
	if len(defines) > 0 || body_start_line != 2 {
		fmt.sbprintf(&b, "#line %d 0\n", body_start_line)
	}

	in_precision := false
	it := rest
	for line in strings.split_lines_iterator(&it) {
		if is_google_include_extension(line) {
			strings.write_byte(&b, '\n')
			continue
		}
		cur := line
		stripped_any := false
		if in_precision {
			semi := strings.index_byte(cur, ';')
			if semi < 0 {
				strings.write_byte(&b, '\n')
				continue
			}
			cur = cur[semi + 1:]
			in_precision = false
			stripped_any = true
		}
		for {
			lt := strings.trim_left_space(cur)
			if !(strings.has_prefix(lt, "precision ") || strings.has_prefix(lt, "precision\t") || lt == "precision") {
				break
			}
			semi := strings.index_byte(lt, ';')
			if semi < 0 {
				in_precision = true
				cur = ""
				stripped_any = true
				break
			}
			cur = lt[semi + 1:]
			stripped_any = true
		}
		if stripped_any && len(strings.trim_space(cur)) == 0 {
			strings.write_byte(&b, '\n')
			continue
		}
		strings.write_string(&b, cur)
		strings.write_byte(&b, '\n')
	}

	return strings.to_string(b)
}

@(private="package")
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

@(private="package")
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

@(private="package")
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

@(private="package")
populate_program_introspection :: proc(ctx: ^Context, entry: ^Program_Entry) {
	b := &ctx.backend
	if entry.gl_id == 0 || b.get_program_active_uniform_count == nil || b.get_active_uniform == nil {
		return
	}
	count := b.get_program_active_uniform_count(b, entry.gl_id)
	if count <= 0 {
		return
	}
	name_buf: [512]byte
	for i in 0 ..< count {
		name, gl_type, size, ok := b.get_active_uniform(b, entry.gl_id, u32(i), name_buf[:])
		if !ok || len(name) == 0 {
			continue
		}
		base_name := name
		if strings.has_suffix(base_name, "[0]") {
			base_name = base_name[:len(base_name) - 3]
		}
		if len(base_name) == 0 {
			continue
		}
		info := Active_Uniform_Info{
			gl_type = gl_type,
			size    = max(size, i32(1)),
		}
		if _, exists := entry.active_uniforms[base_name]; !exists {
			key := strings.clone(base_name, ctx.allocator)
			entry.active_uniforms[key] = info
		}
	}
}

@(private="package")
compile_and_link_program :: proc(
	ctx: ^Context,
	vert_src: string,
	frag_src: string,
	defines: []Shader_Define,
	tf_varyings: []string,
	tf_mode: Transform_Feedback_Mode,
	attrib_locations: []Attrib_Location_Binding = nil,
	vert_map: ^Shader_Source_Map = nil,
	frag_map: ^Shader_Source_Map = nil,
	label: string = "",
) -> (u32, bool) {
	if ctx.context_lost {
		set_error(ctx, "cannot compile shader program while context is lost")
		return 0, false
	}
	if !validate_shader_defines(ctx, defines) {
		return 0, false
	}
	b := &ctx.backend
	vs_src := prepare_shader_source(vert_src, b.kind, ctx.allocator, defines)
	defer delete(vs_src, ctx.allocator)
	fs_src := prepare_shader_source(frag_src, b.kind, ctx.allocator, defines)
	defer delete(fs_src, ctx.allocator)

	vs := b.create_shader(b, GL_VERTEX_SHADER)
	if vs == 0 {
		report_issue(ctx, .Error, .Shader, "failed to create vertex shader", false)
		return 0, false
	}
	b.shader_source(b, vs, vs_src)
	vs_ok, vs_log := b.compile_shader(b, vs)
	if !vs_ok {
		msg := format_shader_error_log("vertex", label, vs_log, vert_map, ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_issue(ctx, .Error, .Shader, msg, false)
		b.delete_shader(b, vs)
		return 0, false
	}

	fs := b.create_shader(b, GL_FRAGMENT_SHADER)
	if fs == 0 {
		report_issue(ctx, .Error, .Shader, "failed to create fragment shader", false)
		b.delete_shader(b, vs)
		return 0, false
	}
	b.shader_source(b, fs, fs_src)
	fs_ok, fs_log := b.compile_shader(b, fs)
	if !fs_ok {
		msg := format_shader_error_log("fragment", label, fs_log, frag_map, ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_issue(ctx, .Error, .Shader, msg, false)
		b.delete_shader(b, vs)
		b.delete_shader(b, fs)
		return 0, false
	}

	prog := b.create_program(b)
	if prog == 0 {
		report_issue(ctx, .Error, .Shader, "failed to create shader program", false)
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
		msg: string
		if len(label) > 0 {
			msg = fmt.aprintf("[%s] program link error: %s", label, link_log, allocator = ctx.allocator)
		} else {
			msg = fmt.aprintf("program link error: %s", link_log, allocator = ctx.allocator)
		}
		defer delete(msg, ctx.allocator)
		report_issue(ctx, .Error, .Shader, msg, false)
		b.delete_program(b, prog)
		return 0, false
	}

	return prog, true
}

@(private="package")
program_acquire :: proc(
	ctx: ^Context,
	vert_src: string,
	frag_src: string,
	tf_varyings: []string = nil,
	tf_mode: Transform_Feedback_Mode = .Interleaved,
	defines: []Shader_Define = nil,
	attrib_locations: []Attrib_Location_Binding = nil,
	label: string = "",
) -> (int, bool) {
	vert_name_buf: [256]byte
	frag_name_buf: [256]byte
	vert_name := len(label) > 0 ? fmt.bprintf(vert_name_buf[:], "%s.vert", label) : "vertex"
	frag_name := len(label) > 0 ? fmt.bprintf(frag_name_buf[:], "%s.frag", label) : "fragment"

	eff_vert, vert_map, v_alloc, v_ok := resolve_shader_includes_mapped(ctx, vert_src, vert_name, ctx.allocator)
	if !v_ok {
		return -1, false
	}
	defer shader_source_map_destroy(&vert_map)
	defer if v_alloc { delete(eff_vert, ctx.allocator) }

	eff_frag, frag_map, f_alloc, f_ok := resolve_shader_includes_mapped(ctx, frag_src, frag_name, ctx.allocator)
	if !f_ok {
		return -1, false
	}
	defer shader_source_map_destroy(&frag_map)
	defer if f_alloc { delete(eff_frag, ctx.allocator) }

	eff_defs, defs_alloc := merge_shader_defines(ctx, defines, ctx.allocator)
	defer if defs_alloc { delete(eff_defs, ctx.allocator) }

	eff_tf_mode := len(tf_varyings) > 0 ? tf_mode : Transform_Feedback_Mode.Interleaved
	for &entry, idx in ctx.programs {
		if !entry.alive || entry.gl_id == 0 {
			continue
		}
		if entry.vert_src == eff_vert && entry.frag_src == eff_frag &&
		   entry.tf_mode == eff_tf_mode &&
		   defines_equal(entry.defines, eff_defs) &&
		   attrib_locations_equal(entry.attrib_locations, attrib_locations) &&
		   tf_varyings_equal(entry.tf_varyings, tf_varyings) {
			entry.ref_count += 1
			return idx, true
		}
	}

	prog, ok := compile_and_link_program(
		ctx,
		eff_vert,
		eff_frag,
		eff_defs,
		tf_varyings,
		eff_tf_mode,
		attrib_locations,
		&vert_map,
		&frag_map,
		label,
	)
	if !ok {
		return -1, false
	}

	cloned_defines: []Shader_Define
	if len(eff_defs) > 0 {
		cloned_defines = make([]Shader_Define, len(eff_defs), ctx.allocator)
		for d, i in eff_defs {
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
		alive                   = true,
		ref_count               = 1,
		gl_id                   = prog,
		vert_src                = strings.clone(eff_vert, ctx.allocator),
		frag_src                = strings.clone(eff_frag, ctx.allocator),
		raw_vert_src            = strings.clone(vert_src, ctx.allocator),
		raw_frag_src            = strings.clone(frag_src, ctx.allocator),
		uses_includes           = v_alloc || f_alloc,
		include_gen             = ctx.include_gen,
		global_define_gen       = ctx.global_define_gen,
		defines                 = cloned_defines,
		attrib_locations        = cloned_alocs,
		tf_varyings             = cloned_varyings,
		tf_mode                 = eff_tf_mode,
		uniform_locs            = make(map[string]i32, 16, ctx.allocator),
		uniform_array_lens      = make(map[string]i32, 8, ctx.allocator),
		active_uniforms         = make(map[string]Active_Uniform_Info, 16, ctx.allocator),
		active_ubo_sizes        = make(map[i32]i32, 4, ctx.allocator),
		warned_missing_uniforms = make(map[string]bool, 8, ctx.allocator),
		warned_missing_ubos     = make(map[string]bool, 4, ctx.allocator),
		attrib_locs             = make(map[string]i32, 8, ctx.allocator),
		ubo_indices             = make(map[string]i32, 4, ctx.allocator),
	}
	populate_program_introspection(ctx, &entry)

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

@(private="package")
clear_program_location_maps :: proc(ctx: ^Context, entry: ^Program_Entry) {
	for k in entry.uniform_locs {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.uniform_locs)
	for k in entry.uniform_array_lens {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.uniform_array_lens)
	for k in entry.active_uniforms {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.active_uniforms)
	runtime.clear_map(&entry.active_ubo_sizes)
	for k in entry.warned_missing_uniforms {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.warned_missing_uniforms)
	for k in entry.warned_missing_ubos {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.warned_missing_ubos)
	for k in entry.attrib_locs {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.attrib_locs)
	for k in entry.ubo_indices {
		delete(k, ctx.allocator)
	}
	runtime.clear_map(&entry.ubo_indices)
}

@(private="package")
restore_programs :: proc(ctx: ^Context) {
	for &entry in ctx.programs {
		if !entry.alive {
			continue
		}
		clear_program_location_maps(ctx, &entry)
		prog, ok := compile_and_link_program(ctx, entry.vert_src, entry.frag_src, entry.defines, entry.tf_varyings, entry.tf_mode, entry.attrib_locations)
		if ok {
			entry.gl_id = prog
			populate_program_introspection(ctx, &entry)
		} else {
			entry.gl_id = 0
		}
	}
}

@(private="package")
destroy_program_entry :: proc(ctx: ^Context, entry: ^Program_Entry) {
	if !entry.alive {
		return
	}
	if ctx.current_program == entry.gl_id {
		ctx.current_program = 0
	}
	if !ctx.context_lost && entry.gl_id != 0 {
		ctx.backend.delete_program(&ctx.backend, entry.gl_id)
	}
	delete(entry.vert_src, ctx.allocator)
	delete(entry.frag_src, ctx.allocator)
	delete(entry.raw_vert_src, ctx.allocator)
	delete(entry.raw_frag_src, ctx.allocator)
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
	delete(entry.active_uniforms)
	delete(entry.active_ubo_sizes)
	delete(entry.warned_missing_uniforms)
	delete(entry.warned_missing_ubos)
	delete(entry.attrib_locs)
	delete(entry.ubo_indices)
	entry^ = {}
	ctx.stats.program_count -= 1
}

@(private="package")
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

@(private="package")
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

@(private="package")
program_uniform_info :: proc(ctx: ^Context, prog_idx: int, name: string) -> (Active_Uniform_Info, bool) {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return {}, false
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 || len(entry.active_uniforms) == 0 {
		return {}, false
	}
	if info, found := entry.active_uniforms[name]; found {
		return info, true
	}
	if len(name) > 2 && name[len(name) - 1] == ']' {
		lb := strings.last_index_byte(name, '[')
		if lb > 0 {
			if parsed, ok := strconv.parse_int(name[lb + 1:len(name) - 1]); ok && parsed >= 0 {
				base := name[:lb]
				if base_info, found := entry.active_uniforms[base]; found {
					rem := base_info.size - i32(parsed)
					if rem > 0 {
						return Active_Uniform_Info{gl_type = base_info.gl_type, size = rem}, true
					}
					return Active_Uniform_Info{gl_type = base_info.gl_type, size = 0}, true
				}
			}
		}
	}
	return {}, false
}

@(private="package")
program_uniform_array_len :: proc(ctx: ^Context, prog_idx: int, name: string) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) {
		return 0
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return 0
	}
	if info, ok := program_uniform_info(ctx, prog_idx, name); ok {
		return info.size
	}
	if !ctx.limits.is_webgl2 {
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

	probe_loc := proc(b: ^GL_Backend, prog: u32, base_name: string, idx: int, alloc: runtime.Allocator) -> i32 {
		s := fmt.aprintf("%s[%d]", base_name, idx, allocator = alloc)
		defer delete(s, alloc)
		return b.get_uniform_location(b, prog, s)
	}

	b := &ctx.backend
	if probe_loc(b, entry.gl_id, base, start_idx, ctx.allocator) < 0 {
		key := strings.clone(name, ctx.allocator)
		entry.uniform_array_lens[key] = 0
		return 0
	}

	lo := 1
	hi := 1
	for hi < 4096 {
		if probe_loc(b, entry.gl_id, base, start_idx + hi, ctx.allocator) < 0 {
			break
		}
		lo = hi + 1
		hi *= 2
	}
	r := hi
	for lo < r {
		mid := lo + (r - lo) / 2
		if probe_loc(b, entry.gl_id, base, start_idx + mid, ctx.allocator) >= 0 {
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

@(private="package")
program_ubo_data_size :: proc(ctx: ^Context, prog_idx: int, block_idx: i32) -> i32 {
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || block_idx < 0 {
		return 0
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive || entry.gl_id == 0 {
		return 0
	}
	if sz, found := entry.active_ubo_sizes[block_idx]; found {
		return sz
	}
	sz: i32 = 0
	if ctx.backend.get_active_ubo_size != nil {
		sz = ctx.backend.get_active_ubo_size(&ctx.backend, entry.gl_id, u32(block_idx))
	}
	entry.active_ubo_sizes[block_idx] = sz
	return sz
}

@(private="package")
program_warn_missing_uniform :: proc(ctx: ^Context, prog_idx: int, name: string) {
	if !ctx.warn_missing_uniforms || prog_idx < 0 || prog_idx >= len(ctx.programs) || len(name) == 0 {
		return
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive {
		return
	}
	if _, warned := entry.warned_missing_uniforms[name]; warned {
		return
	}
	entry.warned_missing_uniforms[strings.clone(name, ctx.allocator)] = true
	msg := fmt.aprintf("uniform '%s' not found or optimized out in shader program", name, allocator = ctx.allocator)
	defer delete(msg, ctx.allocator)
	report_warning(ctx, .Shader, msg)
}

@(private="package")
program_warn_missing_ubo :: proc(ctx: ^Context, prog_idx: int, name: string) {
	if !ctx.warn_missing_uniforms || prog_idx < 0 || prog_idx >= len(ctx.programs) || len(name) == 0 {
		return
	}
	entry := &ctx.programs[prog_idx]
	if !entry.alive {
		return
	}
	if _, warned := entry.warned_missing_ubos[name]; warned {
		return
	}
	entry.warned_missing_ubos[strings.clone(name, ctx.allocator)] = true
	msg := fmt.aprintf("uniform block '%s' not found or optimized out in shader program", name, allocator = ctx.allocator)
	defer delete(msg, ctx.allocator)
	report_warning(ctx, .Shader, msg)
}

@(private="package")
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

@(private="package")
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

@(private="package")
use_program_cached :: proc(ctx: ^Context, gl_id: u32) {
	if ctx.current_program != gl_id {
		ctx.backend.use_program(&ctx.backend, gl_id)
		ctx.current_program = gl_id
		record_state_change(ctx)
	}
}
