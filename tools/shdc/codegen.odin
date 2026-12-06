package shdc

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

@(private="file")
Manifest_JSON :: struct {
	pkg:          string               `json:"package"`,
	out:          string               `json:"out"`,
	oregl_import: string               `json:"oregl_import"`,
	defines:      []string             `json:"defines"`,
	links:        []Manifest_Link_JSON `json:"links"`,
	tf_shaders:   []Manifest_TF_JSON   `json:"tf_shaders"`,
}

@(private="file")
Manifest_Link_JSON :: struct {
	name:    string   `json:"name"`,
	vert:    string   `json:"vert"`,
	frag:    string   `json:"frag"`,
	defines: []string `json:"defines"`,
}

@(private="file")
Manifest_TF_JSON :: struct {
	name: string `json:"name"`,
	vert: string `json:"vert"`,
}

@(private="package")
to_upper_snake :: proc(s: string, allocator: runtime.Allocator) -> string {
	b := strings.builder_make(allocator)
	for i in 0 ..< len(s) {
		c := s[i]
		if c >= 'A' && c <= 'Z' {
			if i > 0 {
				prev := s[i - 1]
				if prev >= 'a' && prev <= 'z' {
					strings.write_byte(&b, '_')
				} else if prev >= 'A' && prev <= 'Z' && i + 1 < len(s) && s[i + 1] >= 'a' && s[i + 1] <= 'z' {
					strings.write_byte(&b, '_')
				}
			}
			strings.write_byte(&b, c)
		} else if c >= 'a' && c <= 'z' {
			strings.write_byte(&b, c - 'a' + 'A')
		} else if (c >= '0' && c <= '9') || c == '_' {
			strings.write_byte(&b, c)
		} else {
			strings.write_byte(&b, '_')
		}
	}
	return strings.to_string(b)
}

@(private="package")
to_lower_snake :: proc(s: string, allocator: runtime.Allocator) -> string {
	u := to_upper_snake(s, allocator)
	defer delete(u, allocator)
	return strings.to_lower(u, allocator)
}

@(private="package")
to_ada_case :: proc(s: string, allocator: runtime.Allocator) -> string {
	low := to_lower_snake(s, allocator)
	defer delete(low, allocator)
	b := strings.builder_make(allocator)
	cap_next := true
	for i in 0 ..< len(low) {
		c := low[i]
		if c == '_' {
			strings.write_byte(&b, '_')
			cap_next = true
		} else if cap_next && c >= 'a' && c <= 'z' {
			strings.write_byte(&b, c - 'a' + 'A')
			cap_next = false
		} else {
			strings.write_byte(&b, c)
			cap_next = false
		}
	}
	return strings.to_string(b)
}

@(private="package")
glsl_uniform_odin_type :: proc(t: GLSL_Type) -> (string, bool) {
	if t.array_len > 0 {
		switch t.kind {
		case .Float:  return "[]f32", true
		case .Vec2:   return "[][2]f32", true
		case .Vec3:   return "[][3]f32", true
		case .Vec4:   return "[][4]f32", true
		case .Int:    return "[]i32", true
		case .IVec2:  return "[][2]i32", true
		case .IVec3:  return "[][3]i32", true
		case .IVec4:  return "[][4]i32", true
		case .Uint:   return "[]u32", true
		case .UVec2:  return "[][2]u32", true
		case .UVec3:  return "[][3]u32", true
		case .UVec4:  return "[][4]u32", true
		case .Bool:   return "[]bool", true
		case .BVec2:  return "[][2]bool", true
		case .BVec3:  return "[][3]bool", true
		case .BVec4:  return "[][4]bool", true
		case .Mat2:   return "[]matrix[2, 2]f32", true
		case .Mat3:   return "[]matrix[3, 3]f32", true
		case .Mat4:   return "[]matrix[4, 4]f32", true
		case .Mat2x3: return "[]matrix[3, 2]f32", true
		case .Mat3x2: return "[]matrix[2, 3]f32", true
		case .Mat2x4: return "[]matrix[4, 2]f32", true
		case .Mat4x2: return "[]matrix[2, 4]f32", true
		case .Mat3x4: return "[]matrix[4, 3]f32", true
		case .Mat4x3: return "[]matrix[3, 4]f32", true
		case .Sampler, .Struct, .Unknown:
			return "", false
		}
	}
	switch t.kind {
	case .Float:   return "f32", true
	case .Vec2:    return "[2]f32", true
	case .Vec3:    return "[3]f32", true
	case .Vec4:    return "[4]f32", true
	case .Int:     return "i32", true
	case .IVec2:   return "[2]i32", true
	case .IVec3:   return "[3]i32", true
	case .IVec4:   return "[4]i32", true
	case .Uint:    return "u32", true
	case .UVec2:   return "[2]u32", true
	case .UVec3:   return "[3]u32", true
	case .UVec4:   return "[4]u32", true
	case .Bool:    return "bool", true
	case .BVec2:   return "[2]bool", true
	case .BVec3:   return "[3]bool", true
	case .BVec4:   return "[4]bool", true
	case .Mat2:    return "matrix[2, 2]f32", true
	case .Mat3:    return "matrix[3, 3]f32", true
	case .Mat4:    return "matrix[4, 4]f32", true
	case .Mat2x3:  return "matrix[3, 2]f32", true
	case .Mat3x2:  return "matrix[2, 3]f32", true
	case .Mat2x4:  return "matrix[4, 2]f32", true
	case .Mat4x2:  return "matrix[2, 4]f32", true
	case .Mat3x4:  return "matrix[4, 3]f32", true
	case .Mat4x3:  return "matrix[3, 4]f32", true
	case .Sampler: return "oregl.Sampled_Texture", true
	case .Struct, .Unknown:
		return "", false
	}
	return "", false
}

@(private="file")
find_glsl_struct :: proc(all_structs: []GLSL_Struct, name: string) -> (^GLSL_Struct, bool) {
	for &st in all_structs {
		if st.name == name {
			return &st, true
		}
	}
	return nil, false
}

@(private="file")
uniform_field_odin_type :: proc(t: GLSL_Type, allocator: runtime.Allocator) -> (string, bool) {
	if t.kind == .Sampler && t.array_len > 0 {
		return fmt.aprintf("[%d]Maybe(oregl.Sampled_Texture)", t.array_len, allocator = allocator), true
	}
	if t.kind == .Struct {
		if t.array_len > 0 {
			return fmt.aprintf("[%d]%s_Uniforms", t.array_len, t.glsl_name, allocator = allocator), true
		}
		return fmt.aprintf("%s_Uniforms", t.glsl_name, allocator = allocator), true
	}
	if ot, ok := glsl_uniform_odin_type(t); ok {
		return fmt.aprintf("Maybe(%s)", ot, allocator = allocator), true
	}
	return "", false
}

@(private="file")
uniform_binding_slot_count :: proc(t: GLSL_Type, all_structs: []GLSL_Struct) -> (int, bool) {
	if t.kind == .Sampler && t.array_len > 0 {
		return t.array_len, true
	}
	if t.kind == .Struct {
		st, found := find_glsl_struct(all_structs, t.glsl_name)
		if !found {
			return 0, false
		}
		sum := 0
		for f in st.fields {
			fc, fok := uniform_binding_slot_count(f.type, all_structs)
			if !fok {
				return 0, false
			}
			sum += fc
		}
		if t.array_len > 0 {
			return sum * t.array_len, true
		}
		return sum, true
	}
	if _, ok := glsl_uniform_odin_type(t); ok {
		return 1, true
	}
	return 0, false
}

@(private="file")
emit_uniform_pack :: proc(
	b: ^strings.Builder,
	expr_path: string,
	glsl_path: string,
	t: GLSL_Type,
	all_structs: []GLSL_Struct,
	allocator: runtime.Allocator,
) {
	if t.kind == .Sampler && t.array_len > 0 {
		for idx in 0 ..< t.array_len {
			fmt.sbprintf(b, "\tif v, ok := %s[%d].?; ok {{\n", expr_path, idx)
			fmt.sbprintf(b, "\t\tout[n] = oregl.uniform_sampler(\"%s[%d]\", v)\n", glsl_path, idx)
			strings.write_string(b, "\t\tn += 1\n\t}\n")
		}
		return
	}
	if t.kind == .Struct {
		st, found := find_glsl_struct(all_structs, t.glsl_name)
		if !found {
			return
		}
		if t.array_len > 0 {
			for idx in 0 ..< t.array_len {
				sub_expr := fmt.aprintf("%s[%d]", expr_path, idx, allocator = allocator)
				sub_glsl := fmt.aprintf("%s[%d]", glsl_path, idx, allocator = allocator)
				elem_t := GLSL_Type{kind = .Struct, glsl_name = t.glsl_name, array_len = 0}
				emit_uniform_pack(b, sub_expr, sub_glsl, elem_t, all_structs, allocator)
				delete(sub_expr, allocator)
				delete(sub_glsl, allocator)
			}
			return
		}
		for f in st.fields {
			fname := sanitize_odin_ident(f.name, allocator)
			sub_expr := fmt.aprintf("%s.%s", expr_path, fname, allocator = allocator)
			sub_glsl := fmt.aprintf("%s.%s", glsl_path, f.name, allocator = allocator)
			emit_uniform_pack(b, sub_expr, sub_glsl, f.type, all_structs, allocator)
			delete(fname, allocator)
			delete(sub_expr, allocator)
			delete(sub_glsl, allocator)
		}
		return
	}
	fmt.sbprintf(b, "\tif v, ok := %s.?; ok {{\n", expr_path)
	if t.kind == .Sampler {
		fmt.sbprintf(b, "\t\tout[n] = oregl.uniform_sampler(\"%s\", v)\n", glsl_path)
	} else {
		fmt.sbprintf(b, "\t\tout[n] = {{name = \"%s\", value = v}}\n", glsl_path)
	}
	strings.write_string(b, "\t\tn += 1\n\t}\n")
}

@(private="file")
clone_glsl_fields :: proc(src: []GLSL_Field, allocator: runtime.Allocator) -> [dynamic]GLSL_Field {
	out := make([dynamic]GLSL_Field, 0, len(src), allocator)
	for f in src {
		append(&out, GLSL_Field{
			name = strings.clone(f.name, allocator),
			type = GLSL_Type{
				kind      = f.type.kind,
				glsl_name = strings.clone(f.type.glsl_name, allocator),
				array_len = f.type.array_len,
			},
		})
	}
	return out
}

@(private="file")
collect_struct_deps :: proc(
	fields: []GLSL_Field,
	all_structs: []GLSL_Struct,
	needed: ^map[string]bool,
	order: ^[dynamic]string,
	visiting: ^map[string]bool,
	allocator: runtime.Allocator,
) -> (string, bool) {
	for f in fields {
		if f.type.kind != .Struct {
			continue
		}
		sname := f.type.glsl_name
		if needed[sname] {
			continue
		}
		if visiting[sname] {
			return fmt.aprintf("circular GLSL struct dependency: %s", sname, allocator = allocator), false
		}
		found_idx := -1
		for st, idx in all_structs {
			if st.name == sname {
				found_idx = idx
				break
			}
		}
		if found_idx < 0 {
			return fmt.aprintf("unknown GLSL struct '%s' referenced in UBO", sname, allocator = allocator), false
		}
		visiting[sname] = true
		err_msg, ok := collect_struct_deps(all_structs[found_idx].fields[:], all_structs, needed, order, visiting, allocator)
		delete_key(visiting, sname)
		if !ok {
			return err_msg, false
		}
		needed[sname] = true
		append(order, sname)
	}
	return "", true
}

@(private="file")
find_shader_by_file :: proc(list: []Parsed_Shader, file_name: string) -> (^Parsed_Shader, bool) {
	for &s in list {
		if s.file_name == file_name {
			return &s, true
		}
	}
	return nil, false
}

@(private="file")
merge_program_from_stages :: proc(
	prog_name: string,
	vert_file: string,
	frag_file: string,
	is_tf: bool,
	verts: []Parsed_Shader,
	frags: []Parsed_Shader,
	allocator: runtime.Allocator,
) -> (Reflected_Program, string, bool) {
	rp := Reflected_Program{
		name      = strings.clone(prog_name, allocator),
		vert_file = strings.clone(vert_file, allocator),
		frag_file = strings.clone(frag_file, allocator),
		is_tf     = is_tf,
		attrs     = make([dynamic]GLSL_Attr, allocator),
		outputs   = make([dynamic]GLSL_Output, allocator),
		uniforms  = make([dynamic]GLSL_Uniform, allocator),
		ubos      = make([dynamic]string, allocator),
	}

	add_uniforms := proc(dst: ^[dynamic]GLSL_Uniform, src: []GLSL_Uniform, prog_name: string, allocator: runtime.Allocator) -> (string, bool) {
		for u in src {
			found := false
			for ex in dst {
				if ex.name == u.name {
					if ex.type.kind != u.type.kind || ex.type.array_len != u.type.array_len || ex.type.glsl_name != u.type.glsl_name {
						return fmt.aprintf("conflicting uniform '%s' types across stages in program '%s'", u.name, prog_name, allocator = allocator), false
					}
					found = true
					break
				}
			}
			if !found {
				append(dst, GLSL_Uniform{
					name = strings.clone(u.name, allocator),
					type = GLSL_Type{
						kind      = u.type.kind,
						glsl_name = strings.clone(u.type.glsl_name, allocator),
						array_len = u.type.array_len,
					},
					is_sampler = u.is_sampler,
				})
			}
		}
		return "", true
	}

	add_ubos := proc(dst: ^[dynamic]string, src: []GLSL_UBO, allocator: runtime.Allocator) {
		for u in src {
			found := false
			for ex in dst {
				if ex == u.block_name {
					found = true
					break
				}
			}
			if !found {
				append(dst, strings.clone(u.block_name, allocator))
			}
		}
	}

	if len(vert_file) > 0 && vert_file != "@fullscreen" {
		vs, vok := find_shader_by_file(verts, vert_file)
		if !vok {
			reflected_program_destroy(&rp, allocator)
			return {}, fmt.aprintf("program '%s' references missing vertex shader '%s'", prog_name, vert_file, allocator = allocator), false
		}
		for a in vs.attrs {
			append(&rp.attrs, GLSL_Attr{
				name = strings.clone(a.name, allocator),
				type = GLSL_Type{
					kind      = a.type.kind,
					glsl_name = strings.clone(a.type.glsl_name, allocator),
				},
				location = a.location,
			})
		}
		if is_tf {
			for o in vs.outputs {
				append(&rp.outputs, GLSL_Output{
					name = strings.clone(o.name, allocator),
					type = GLSL_Type{
						kind      = o.type.kind,
						glsl_name = strings.clone(o.type.glsl_name, allocator),
					},
				})
			}
		}
		if err_msg, ok := add_uniforms(&rp.uniforms, vs.uniforms[:], prog_name, allocator); !ok {
			reflected_program_destroy(&rp, allocator)
			return {}, err_msg, false
		}
		add_ubos(&rp.ubos, vs.ubos[:], allocator)
	}

	if len(frag_file) > 0 {
		fs, fok := find_shader_by_file(frags, frag_file)
		if !fok {
			reflected_program_destroy(&rp, allocator)
			return {}, fmt.aprintf("program '%s' references missing fragment shader '%s'", prog_name, frag_file, allocator = allocator), false
		}
		if err_msg, ok := add_uniforms(&rp.uniforms, fs.uniforms[:], prog_name, allocator); !ok {
			reflected_program_destroy(&rp, allocator)
			return {}, err_msg, false
		}
		add_ubos(&rp.ubos, fs.ubos[:], allocator)
	}

	slice.sort_by(rp.attrs[:], proc(a, b: GLSL_Attr) -> bool {
		if a.location != b.location {
			return a.location < b.location
		}
		return a.name < b.name
	})

	return rp, "", true
}

@(private="package")
clone_forward_slashes :: proc(s: string, allocator: runtime.Allocator) -> string {
	out, was_alloc := strings.replace_all(s, "\\", "/", allocator)
	if was_alloc {
		return out
	}
	return strings.clone(s, allocator)
}

@(private="package")
load_shader_module :: proc(
	shader_dir: string,
	pkg_override: string,
	out_override: string,
	oregl_override: string,
	allocator: runtime.Allocator,
) -> (Shader_Module, string, bool) {
	mod := Shader_Module{
		shader_dir      = clone_forward_slashes(shader_dir, allocator),
		includes        = make([dynamic]Parsed_Shader, allocator),
		verts           = make([dynamic]Parsed_Shader, allocator),
		frags           = make([dynamic]Parsed_Shader, allocator),
		structs         = make([dynamic]GLSL_Struct, allocator),
		ubos            = make([dynamic]GLSL_UBO, allocator),
		layouts         = make([dynamic]Std140_Layout, allocator),
		uniform_structs = make([dynamic]string, allocator),
		programs        = make([dynamic]Reflected_Program, allocator),
	}

	manifest := Manifest{
		defines    = make([dynamic]string, allocator),
		links      = make([dynamic]Manifest_Link, allocator),
		tf_shaders = make([dynamic]Manifest_TF, allocator),
	}
	defer manifest_destroy(&manifest, allocator)

	manifest_path, _ := filepath.join({shader_dir, "shaders.json"}, allocator)
	defer delete(manifest_path, allocator)
	if mdata, merr := os.read_entire_file_from_path(manifest_path, allocator); merr == nil {
		defer delete(mdata, allocator)
		mj: Manifest_JSON
		if jerr := json.unmarshal(mdata, &mj, allocator = allocator); jerr != nil {
			shader_module_destroy(&mod, allocator)
			return {}, fmt.aprintf("failed to parse %s: %v", manifest_path, jerr, allocator = allocator), false
		}
		defer {
			delete(mj.pkg, allocator)
			delete(mj.out, allocator)
			delete(mj.oregl_import, allocator)
			for d in mj.defines {
				delete(d, allocator)
			}
			delete(mj.defines, allocator)
			for l in mj.links {
				delete(l.name, allocator)
				delete(l.vert, allocator)
				delete(l.frag, allocator)
				for d in l.defines {
					delete(d, allocator)
				}
				delete(l.defines, allocator)
			}
			delete(mj.links, allocator)
			for tf in mj.tf_shaders {
				delete(tf.name, allocator)
				delete(tf.vert, allocator)
			}
			delete(mj.tf_shaders, allocator)
		}
		manifest.pkg = strings.clone(mj.pkg, allocator)
		manifest.out = strings.clone(mj.out, allocator)
		manifest.oregl_import = strings.clone(mj.oregl_import, allocator)
		for d in mj.defines {
			append(&manifest.defines, strings.clone(d, allocator))
		}
		for l in mj.links {
			ml := Manifest_Link{
				name    = strings.clone(l.name, allocator),
				vert    = strings.clone(l.vert, allocator),
				frag    = strings.clone(l.frag, allocator),
				defines = make([dynamic]string, 0, len(l.defines), allocator),
			}
			for d in l.defines {
				append(&ml.defines, strings.clone(d, allocator))
			}
			append(&manifest.links, ml)
		}
		for tf in mj.tf_shaders {
			append(&manifest.tf_shaders, Manifest_TF{
				name = strings.clone(tf.name, allocator),
				vert = strings.clone(tf.vert, allocator),
			})
		}
	}

	parent_dir := filepath.dir(shader_dir)

	if len(pkg_override) > 0 {
		mod.pkg = strings.clone(pkg_override, allocator)
	} else if len(manifest.pkg) > 0 {
		mod.pkg = strings.clone(manifest.pkg, allocator)
	} else {
		mod.pkg = strings.clone(filepath.base(parent_dir), allocator)
	}

	if len(out_override) > 0 {
		mod.out_path = strings.clone(out_override, allocator)
	} else if len(manifest.out) > 0 {
		joined, _ := filepath.join({shader_dir, manifest.out}, allocator)
		mod.out_path, _ = filepath.clean(joined, allocator)
		delete(joined, allocator)
	} else {
		mod.out_path, _ = filepath.join({parent_dir, "shaders_gen.odin"}, allocator)
	}

	if len(oregl_override) > 0 {
		mod.oregl_import = strings.clone(oregl_override, allocator)
	} else if len(manifest.oregl_import) > 0 {
		mod.oregl_import = strings.clone(manifest.oregl_import, allocator)
	} else {
		mod.oregl_import = strings.clone("../../oregl", allocator)
	}

	out_dir := filepath.dir(mod.out_path)
	if rel_dir, rel_err := filepath.rel(out_dir, shader_dir, allocator); rel_err == .None {
		mod.rel_shader_dir = clone_forward_slashes(rel_dir, allocator)
		delete(rel_dir, allocator)
	} else {
		mod.rel_shader_dir = strings.clone("shaders", allocator)
	}

	infos, derr := os.read_all_directory_by_path(shader_dir, allocator)
	if derr != nil {
		shader_module_destroy(&mod, allocator)
		return {}, fmt.aprintf("failed to read shader directory %s", shader_dir, allocator = allocator), false
	}
	defer os.file_info_slice_delete(infos, allocator)

	slice.sort_by(infos, proc(a, b: os.File_Info) -> bool {
		return a.name < b.name
	})

	seed_defines := make([dynamic]string, 0, len(manifest.defines), allocator)
	defer delete(seed_defines)
	for d in manifest.defines {
		append(&seed_defines, d)
	}
	for l in manifest.links {
		for d in l.defines {
			append(&seed_defines, d)
		}
	}

	for fi in infos {
		if fi.type != .Regular {
			continue
		}
		stage: Shader_Stage
		if strings.has_suffix(fi.name, ".glsl") {
			stage = .Include
		} else if strings.has_suffix(fi.name, ".vert") {
			stage = .Vertex
		} else if strings.has_suffix(fi.name, ".frag") {
			stage = .Fragment
		} else {
			continue
		}
		rel_file := strings.concatenate({mod.rel_shader_dir, "/", fi.name}, allocator)
		defer delete(rel_file, allocator)
		ps, perr, pok := parse_glsl_file(fi.fullpath, rel_file, fi.name, stage, shader_dir, allocator, seed_defines[:])
		if !pok {
			shader_module_destroy(&mod, allocator)
			return {}, perr, false
		}
		switch stage {
		case .Include:  append(&mod.includes, ps)
		case .Vertex:   append(&mod.verts, ps)
		case .Fragment: append(&mod.frags, ps)
		}
	}

	all_stage_lists := [3][]Parsed_Shader{mod.includes[:], mod.verts[:], mod.frags[:]}
	for list in all_stage_lists {
		for s in list {
			for st in s.structs {
				found := false
				for ex in mod.structs {
					if ex.name == st.name {
						if !fields_equal(ex.fields[:], st.fields[:]) {
							shader_module_destroy(&mod, allocator)
							return {}, fmt.aprintf("conflicting GLSL struct '%s' between '%s' and '%s'", st.name, ex.source_file, st.source_file, allocator = allocator), false
						}
						found = true
						break
					}
				}
				if !found {
					append(&mod.structs, GLSL_Struct{
						name        = strings.clone(st.name, allocator),
						fields      = clone_glsl_fields(st.fields[:], allocator),
						source_file = strings.clone(st.source_file, allocator),
					})
				}
			}
			for u in s.ubos {
				found := false
				for ex in mod.ubos {
					if ex.block_name == u.block_name {
						if !fields_equal(ex.fields[:], u.fields[:]) {
							shader_module_destroy(&mod, allocator)
							return {}, fmt.aprintf("conflicting GLSL UBO '%s' between '%s' and '%s'", u.block_name, ex.source_file, u.source_file, allocator = allocator), false
						}
						found = true
						break
					}
				}
				if !found {
					append(&mod.ubos, GLSL_UBO{
						block_name    = strings.clone(u.block_name, allocator),
						instance_name = strings.clone(u.instance_name, allocator),
						fields        = clone_glsl_fields(u.fields[:], allocator),
						source_file   = strings.clone(u.source_file, allocator),
					})
				}
			}
		}
	}

	needed_structs := make(map[string]bool, 8, allocator)
	defer delete(needed_structs)
	struct_order := make([dynamic]string, allocator)
	defer delete(struct_order)
	visiting := make(map[string]bool, 8, allocator)
	defer delete(visiting)

	for u in mod.ubos {
		err_msg, ok := collect_struct_deps(u.fields[:], mod.structs[:], &needed_structs, &struct_order, &visiting, allocator)
		if !ok {
			shader_module_destroy(&mod, allocator)
			return {}, err_msg, false
		}
	}

	for sname in struct_order {
		for st in mod.structs {
			if st.name == sname {
				odin_name := strings.concatenate({st.name, "_Std140"}, allocator)
				defer delete(odin_name, allocator)
				l, lerr, lok := compute_std140_layout(st.name, odin_name, false, st.fields[:], mod.layouts[:], allocator)
				if !lok {
					shader_module_destroy(&mod, allocator)
					return {}, lerr, false
				}
				append(&mod.layouts, l)
				break
			}
		}
	}

	for u in mod.ubos {
		odin_name := strings.concatenate({u.block_name, "_UBO"}, allocator)
		defer delete(odin_name, allocator)
		l, lerr, lok := compute_std140_layout(u.block_name, odin_name, true, u.fields[:], mod.layouts[:], allocator)
		if !lok {
			shader_module_destroy(&mod, allocator)
			return {}, lerr, false
		}
		append(&mod.layouts, l)
	}

	linked_verts := make(map[string]bool, 16, allocator)
	defer delete(linked_verts)
	linked_pairs := make(map[string]bool, 16, allocator)
	defer {
		for k in linked_pairs {
			delete(k, allocator)
		}
		delete(linked_pairs)
	}
	seen_progs := make(map[string]bool, 16, allocator)
	defer {
		for k in seen_progs {
			delete(k, allocator)
		}
		delete(seen_progs)
	}

	register_prog_name := proc(seen: ^map[string]bool, name: string, allocator: runtime.Allocator) -> (string, bool) {
		key := to_lower_snake(name, allocator)
		if seen[key] {
			delete(key, allocator)
			return fmt.aprintf("duplicate shader program name '%s'", name, allocator = allocator), false
		}
		seen[key] = true
		return "", true
	}

	for link in manifest.links {
		prog_name := len(link.name) > 0 ? link.name : link.frag
		if dot := strings.last_index_byte(prog_name, '.'); len(link.name) == 0 && dot > 0 {
			prog_name = prog_name[:dot]
		}
		if dup_err, dok := register_prog_name(&seen_progs, prog_name, allocator); !dok {
			shader_module_destroy(&mod, allocator)
			return {}, dup_err, false
		}
		if len(link.vert) > 0 && link.vert != "@fullscreen" {
			linked_verts[link.vert] = true
		}
		pair_key := strings.concatenate({link.vert, "|", link.frag}, allocator)
		if !linked_pairs[pair_key] {
			linked_pairs[pair_key] = true
		} else {
			delete(pair_key, allocator)
		}
		rp, rerr, rok := merge_program_from_stages(prog_name, link.vert, link.frag, false, mod.verts[:], mod.frags[:], allocator)
		if !rok {
			shader_module_destroy(&mod, allocator)
			return {}, rerr, false
		}
		append(&mod.programs, rp)
	}

	for v in mod.verts {
		frag_name := strings.concatenate({v.stem, ".frag"}, allocator)
		pair_key := strings.concatenate({v.file_name, "|", frag_name}, allocator)
		_, has_frag := find_shader_by_file(mod.frags[:], frag_name)
		already := linked_pairs[pair_key]
		delete(pair_key, allocator)
		if has_frag && !already {
			if dup_err, dok := register_prog_name(&seen_progs, v.stem, allocator); !dok {
				delete(frag_name, allocator)
				shader_module_destroy(&mod, allocator)
				return {}, dup_err, false
			}
			linked_verts[v.file_name] = true
			rp, rerr, rok := merge_program_from_stages(v.stem, v.file_name, frag_name, false, mod.verts[:], mod.frags[:], allocator)
			delete(frag_name, allocator)
			if !rok {
				shader_module_destroy(&mod, allocator)
				return {}, rerr, false
			}
			append(&mod.programs, rp)
		} else {
			delete(frag_name, allocator)
		}
	}

	for tf in manifest.tf_shaders {
		linked_verts[tf.vert] = true
		prog_name := len(tf.name) > 0 ? tf.name : tf.vert
		if dot := strings.last_index_byte(prog_name, '.'); len(tf.name) == 0 && dot > 0 {
			prog_name = prog_name[:dot]
		}
		if dup_err, dok := register_prog_name(&seen_progs, prog_name, allocator); !dok {
			shader_module_destroy(&mod, allocator)
			return {}, dup_err, false
		}
		rp, rerr, rok := merge_program_from_stages(prog_name, tf.vert, "", true, mod.verts[:], mod.frags[:], allocator)
		if !rok {
			shader_module_destroy(&mod, allocator)
			return {}, rerr, false
		}
		append(&mod.programs, rp)
	}

	for v in mod.verts {
		if !linked_verts[v.file_name] && len(v.outputs) > 0 {
			if dup_err, dok := register_prog_name(&seen_progs, v.stem, allocator); !dok {
				shader_module_destroy(&mod, allocator)
				return {}, dup_err, false
			}
			rp, rerr, rok := merge_program_from_stages(v.stem, v.file_name, "", true, mod.verts[:], mod.frags[:], allocator)
			if !rok {
				shader_module_destroy(&mod, allocator)
				return {}, rerr, false
			}
			append(&mod.programs, rp)
		}
	}

	needed_u_structs := make(map[string]bool, 8, allocator)
	defer delete(needed_u_structs)
	u_struct_order := make([dynamic]string, allocator)
	defer delete(u_struct_order)
	u_visiting := make(map[string]bool, 8, allocator)
	defer delete(u_visiting)

	for p in mod.programs {
		seen_unames := make(map[string]bool, len(p.uniforms) + 4, allocator)
		defer {
			for k in seen_unames {
				delete(k, allocator)
			}
			delete(seen_unames)
		}
		for u in p.uniforms {
			sname := sanitize_odin_ident(u.name, allocator)
			if seen_unames[sname] {
				delete(sname, allocator)
				shader_module_destroy(&mod, allocator)
				return {}, fmt.aprintf("program '%s': duplicate Odin uniform field name after keyword sanitization for '%s'", p.name, u.name, allocator = allocator), false
			}
			seen_unames[sname] = true
			if u.type.kind == .Struct {
				tmp_fields := [1]GLSL_Field{{name = u.name, type = u.type}}
				dep_err, dep_ok := collect_struct_deps(tmp_fields[:], mod.structs[:], &needed_u_structs, &u_struct_order, &u_visiting, allocator)
				if !dep_ok {
					shader_module_destroy(&mod, allocator)
					return {}, dep_err, false
				}
			}
			if _, sok := uniform_binding_slot_count(u.type, mod.structs[:]); !sok {
				shader_module_destroy(&mod, allocator)
				return {}, fmt.aprintf("program '%s': unsupported uniform '%s' of type '%s'", p.name, u.name, u.type.glsl_name, allocator = allocator), false
			}
		}
	}

	for sname in u_struct_order {
		st, found := find_glsl_struct(mod.structs[:], sname)
		if !found {
			continue
		}
		seen_fnames := make(map[string]bool, len(st.fields) + 4, allocator)
		defer {
			for k in seen_fnames {
				delete(k, allocator)
			}
			delete(seen_fnames)
		}
		for f in st.fields {
			fn := sanitize_odin_ident(f.name, allocator)
			if seen_fnames[fn] {
				delete(fn, allocator)
				shader_module_destroy(&mod, allocator)
				return {}, fmt.aprintf("uniform struct '%s': duplicate Odin field name after keyword sanitization for '%s'", sname, f.name, allocator = allocator), false
			}
			seen_fnames[fn] = true
			if _, sok := uniform_binding_slot_count(f.type, mod.structs[:]); !sok {
				shader_module_destroy(&mod, allocator)
				return {}, fmt.aprintf("uniform struct '%s': unsupported field '%s' of type '%s'", sname, f.name, f.type.glsl_name, allocator = allocator), false
			}
		}
		append(&mod.uniform_structs, strings.clone(sname, allocator))
	}

	return mod, "", true
}

@(private="package")
generate_odin_code :: proc(mod: ^Shader_Module, allocator: runtime.Allocator) -> string {
	b := strings.builder_make(allocator)

	fmt.sbprintf(&b, "package %s\n\n", mod.pkg)
	if len(mod.includes) > 0 || len(mod.programs) > 0 {
		fmt.sbprintf(&b, "import oregl \"%s\"\n\n", mod.oregl_import)
	}

	fmt.sbprintf(&b, "SHDC_SHADER_DIR :: \"%s\"\n\n", mod.shader_dir)

	if len(mod.includes) > 0 {
		for inc in mod.includes {
			u := to_upper_snake(inc.stem, allocator)
			fmt.sbprintf(&b, "SHDC_INC_%s :: #load(\"%s\", string)\n", u, inc.rel_path)
			delete(u, allocator)
		}
		strings.write_byte(&b, '\n')
		strings.write_string(&b, "shdc_register_includes :: proc(ctx: ^oregl.Context) -> bool {\n")
		for inc in mod.includes {
			u := to_upper_snake(inc.stem, allocator)
			fmt.sbprintf(&b, "\tif !oregl.shader_register_include(ctx, \"%s\", SHDC_INC_%s) {{\n\t\treturn false\n\t}}\n", inc.file_name, u)
			delete(u, allocator)
		}
		strings.write_string(&b, "\treturn true\n}\n\n")

		strings.write_string(&b, "shdc_unregister_includes :: proc(ctx: ^oregl.Context) {\n")
		for inc in mod.includes {
			fmt.sbprintf(&b, "\toregl.shader_unregister_include(ctx, \"%s\")\n", inc.file_name)
		}
		strings.write_string(&b, "}\n\n")
	}

	if len(mod.verts) > 0 {
		for v in mod.verts {
			u := to_upper_snake(v.stem, allocator)
			fmt.sbprintf(&b, "SHDC_VERT_%s :: #load(\"%s\", string)\n", u, v.rel_path)
			delete(u, allocator)
		}
		strings.write_byte(&b, '\n')
	}

	if len(mod.frags) > 0 {
		for f in mod.frags {
			u := to_upper_snake(f.stem, allocator)
			fmt.sbprintf(&b, "SHDC_FRAG_%s :: #load(\"%s\", string)\n", u, f.rel_path)
			delete(u, allocator)
		}
		strings.write_byte(&b, '\n')
	}

	for l in mod.layouts {
		if l.is_ubo {
			ub_const := to_upper_snake(l.glsl_name, allocator)
			fmt.sbprintf(&b, "UB_%s :: \"%s\"\n", ub_const, l.glsl_name)
			delete(ub_const, allocator)
		}
		fmt.sbprintf(&b, "%s :: struct #align(%d) {{\n", l.odin_name, l.align)
		for f in l.fields {
			fmt.sbprintf(&b, "\t%s: %s,\n", f.name, f.odin_type)
		}
		strings.write_string(&b, "}\n")
		fmt.sbprintf(&b, "#assert(size_of(%s) == %d)\n", l.odin_name, l.size)
		for f in l.fields {
			if !f.is_pad {
				fmt.sbprintf(&b, "#assert(offset_of(%s, %s) == %d)\n", l.odin_name, f.name, f.offset)
			}
		}
		strings.write_byte(&b, '\n')
	}

	for sname in mod.uniform_structs {
		st, found := find_glsl_struct(mod.structs[:], sname)
		if !found {
			continue
		}
		fmt.sbprintf(&b, "%s_Uniforms :: struct {{\n", st.name)
		for f in st.fields {
			ft, _ := uniform_field_odin_type(f.type, allocator)
			fname := sanitize_odin_ident(f.name, allocator)
			fmt.sbprintf(&b, "\t%s: %s,\n", fname, ft)
			delete(ft, allocator)
			delete(fname, allocator)
		}
		strings.write_string(&b, "}\n\n")
	}

	for p in mod.programs {
		p_upper := to_upper_snake(p.name, allocator)
		p_snake := to_lower_snake(p.name, allocator)
		p_ada := to_ada_case(p.name, allocator)
		defer delete(p_upper, allocator)
		defer delete(p_snake, allocator)
		defer delete(p_ada, allocator)

		for a in p.attrs {
			a_upper := to_upper_snake(a.name, allocator)
			fmt.sbprintf(&b, "ATTR_%s_%s :: i32(%d)\n", p_upper, a_upper, a.location)
			delete(a_upper, allocator)
		}

		if p.is_tf && len(p.outputs) > 0 {
			fmt.sbprintf(&b, "TF_%s_VARYINGS :: [%d]string{{", p_upper, len(p.outputs))
			for o, oi in p.outputs {
				if oi > 0 {
					strings.write_string(&b, ", ")
				}
				fmt.sbprintf(&b, "\"%s\"", o.name)
			}
			strings.write_string(&b, "}\n")
		}

		total_slots := 0
		for u in p.uniforms {
			sc, _ := uniform_binding_slot_count(u.type, mod.structs[:])
			total_slots += sc
		}

		if len(p.uniforms) > 0 && total_slots > 0 {
			for u in p.uniforms {
				u_upper := to_upper_snake(u.name, allocator)
				fmt.sbprintf(&b, "U_%s_%s :: \"%s\"\n", p_upper, u_upper, u.name)
				delete(u_upper, allocator)
			}
			fmt.sbprintf(&b, "%s_Uniforms :: struct {{\n", p_ada)
			for u in p.uniforms {
				ft, _ := uniform_field_odin_type(u.type, allocator)
				fname := sanitize_odin_ident(u.name, allocator)
				fmt.sbprintf(&b, "\t%s: %s,\n", fname, ft)
				delete(ft, allocator)
				delete(fname, allocator)
			}
			strings.write_string(&b, "}\n\n")

			fmt.sbprintf(&b, "%s_bindings :: proc(u: %s_Uniforms) -> [%d]oregl.Uniform_Binding {{\n", p_snake, p_ada, total_slots)
			fmt.sbprintf(&b, "\tout: [%d]oregl.Uniform_Binding\n", total_slots)
			strings.write_string(&b, "\tn := 0\n")
			for u in p.uniforms {
				fname := sanitize_odin_ident(u.name, allocator)
				expr_path := fmt.aprintf("u.%s", fname, allocator = allocator)
				emit_uniform_pack(&b, expr_path, u.name, u.type, mod.structs[:], allocator)
				delete(expr_path, allocator)
				delete(fname, allocator)
			}
			strings.write_string(&b, "\treturn out\n}\n\n")
		}

		if p.is_tf {
			fmt.sbprintf(&b, "shdc_watch_%s :: proc(tf: ^oregl.TF_Ping_Pong) -> oregl.Shader_Watch_Entry {{\n", p_snake)
			fmt.sbprintf(&b, "\treturn {{tf = tf, vert_path = \"%s\"}}\n}\n\n", p.vert_file)
		} else if p.vert_file == "@fullscreen" {
			fmt.sbprintf(&b, "shdc_watch_%s_pass :: proc(pass: oregl.Compute_Pass) -> oregl.Shader_Watch_Entry {{\n", p_snake)
			fmt.sbprintf(&b, "\treturn {{compute_pass = pass, frag_path = \"%s\"}}\n}\n", p.frag_file)
			fmt.sbprintf(&b, "shdc_watch_%s_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {{\n", p_snake)
			fmt.sbprintf(&b, "\treturn {{command = cmd, frag_path = \"%s\"}}\n}\n", p.frag_file)
			fmt.sbprintf(&b, "shdc_watch_%s :: proc{{shdc_watch_%s_pass, shdc_watch_%s_cmd}}\n\n", p_snake, p_snake, p_snake)
		} else {
			fmt.sbprintf(&b, "shdc_watch_%s_cmd :: proc(cmd: oregl.Command_Handle) -> oregl.Shader_Watch_Entry {{\n", p_snake)
			fmt.sbprintf(&b, "\treturn {{command = cmd, vert_path = \"%s\", frag_path = \"%s\"}}\n}\n", p.vert_file, p.frag_file)
			fmt.sbprintf(&b, "shdc_watch_%s_scatter :: proc(pass: oregl.Scatter_Pass) -> oregl.Shader_Watch_Entry {{\n", p_snake)
			fmt.sbprintf(&b, "\treturn {{scatter_pass = pass, vert_path = \"%s\", frag_path = \"%s\"}}\n}\n", p.vert_file, p.frag_file)
			fmt.sbprintf(&b, "shdc_watch_%s :: proc{{shdc_watch_%s_cmd, shdc_watch_%s_scatter}}\n\n", p_snake, p_snake, p_snake)
		}
	}

	return strings.to_string(b)
}

@(private="package")
manifest_destroy :: proc(m: ^Manifest, allocator: runtime.Allocator) {
	delete(m.pkg, allocator)
	delete(m.out, allocator)
	delete(m.oregl_import, allocator)
	for d in m.defines {
		delete(d, allocator)
	}
	delete(m.defines)
	for l in m.links {
		delete(l.name, allocator)
		delete(l.vert, allocator)
		delete(l.frag, allocator)
		for d in l.defines {
			delete(d, allocator)
		}
		delete(l.defines)
	}
	delete(m.links)
	for tf in m.tf_shaders {
		delete(tf.name, allocator)
		delete(tf.vert, allocator)
	}
	delete(m.tf_shaders)
}

@(private="package")
reflected_program_destroy :: proc(p: ^Reflected_Program, allocator: runtime.Allocator) {
	delete(p.name, allocator)
	delete(p.vert_file, allocator)
	delete(p.frag_file, allocator)
	for a in p.attrs {
		delete(a.name, allocator)
		delete(a.type.glsl_name, allocator)
	}
	delete(p.attrs)
	for o in p.outputs {
		delete(o.name, allocator)
		delete(o.type.glsl_name, allocator)
	}
	delete(p.outputs)
	for u in p.uniforms {
		delete(u.name, allocator)
		delete(u.type.glsl_name, allocator)
	}
	delete(p.uniforms)
	for u in p.ubos {
		delete(u, allocator)
	}
	delete(p.ubos)
}

@(private="package")
shader_module_destroy :: proc(m: ^Shader_Module, allocator: runtime.Allocator) {
	delete(m.shader_dir, allocator)
	delete(m.rel_shader_dir, allocator)
	delete(m.pkg, allocator)
	delete(m.out_path, allocator)
	delete(m.oregl_import, allocator)
	for &s in m.includes {
		parsed_shader_destroy(&s, allocator)
	}
	delete(m.includes)
	for &s in m.verts {
		parsed_shader_destroy(&s, allocator)
	}
	delete(m.verts)
	for &s in m.frags {
		parsed_shader_destroy(&s, allocator)
	}
	delete(m.frags)
	for &st in m.structs {
		glsl_struct_destroy(&st, allocator)
	}
	delete(m.structs)
	for &u in m.ubos {
		glsl_ubo_destroy(&u, allocator)
	}
	delete(m.ubos)
	for &l in m.layouts {
		std140_layout_destroy(&l, allocator)
	}
	delete(m.layouts)
	for s in m.uniform_structs {
		delete(s, allocator)
	}
	delete(m.uniform_structs)
	for &p in m.programs {
		reflected_program_destroy(&p, allocator)
	}
	delete(m.programs)
}
