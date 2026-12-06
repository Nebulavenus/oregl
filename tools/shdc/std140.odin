package shdc

import "base:runtime"
import "core:fmt"
import "core:strings"

@(private="package")
std140_round_up :: proc(v, align: int) -> int {
	if align <= 1 {
		return v
	}
	rem := v % align
	if rem == 0 {
		return v
	}
	return v + (align - rem)
}

@(private="package")
sanitize_odin_ident :: proc(name: string, allocator: runtime.Allocator) -> string {
	switch name {
	case "asm", "auto_cast", "bit_field", "bit_set", "break", "case", "cast",
	     "context", "continue", "defer", "distinct", "do", "dynamic", "else",
	     "enum", "fallthrough", "for", "foreign", "if", "import", "in", "map",
	     "matrix", "not_in", "or_break", "or_continue", "or_else", "or_return",
	     "package", "proc", "return", "struct", "switch", "transmute", "typeid",
	     "union", "using", "when", "where":
		return strings.concatenate({name, "_"}, allocator)
	}
	return strings.clone(name, allocator)
}

@(private="package")
std140_find_layout :: proc(layouts: []Std140_Layout, glsl_name: string) -> (Std140_Layout, bool) {
	for l in layouts {
		if !l.is_ubo && l.glsl_name == glsl_name {
			return l, true
		}
	}
	return {}, false
}

@(private="package")
std140_base_metrics :: proc(
	t: GLSL_Type,
	struct_layouts: []Std140_Layout,
	allocator: runtime.Allocator,
) -> (align: int, size: int, odin_type: string, ok: bool) {
	if t.array_len > 0 {
		elem_t := GLSL_Type{kind = t.kind, glsl_name = t.glsl_name, array_len = 0}
		e_align, e_size, e_odin, e_ok := std140_base_metrics(elem_t, struct_layouts, allocator)
		if !e_ok {
			return 0, 0, "", false
		}
		defer delete(e_odin, allocator)
		arr_align := std140_round_up(e_align, 16)
		stride := std140_round_up(e_size, 16)
		arr_elem_odin := e_odin
		switch t.kind {
		case .Float, .Vec2, .Vec3:
			arr_elem_odin = "[4]f32"
		case .Int, .IVec2, .IVec3:
			arr_elem_odin = "[4]i32"
		case .Uint, .UVec2, .UVec3:
			arr_elem_odin = "[4]u32"
		case .Bool, .BVec2, .BVec3:
			arr_elem_odin = "[4]b32"
		case .Vec4, .IVec4, .UVec4, .BVec4, .Mat2, .Mat3, .Mat4, .Mat2x3, .Mat3x2, .Mat2x4, .Mat4x2, .Mat3x4, .Mat4x3, .Struct:
			arr_elem_odin = e_odin
		case .Unknown, .Sampler:
			return 0, 0, "", false
		}
		return arr_align, stride * t.array_len, fmt.aprintf("[%d]%s", t.array_len, arr_elem_odin, allocator = allocator), true
	}

	switch t.kind {
	case .Float:  return 4, 4, strings.clone("f32", allocator), true
	case .Int:    return 4, 4, strings.clone("i32", allocator), true
	case .Uint:   return 4, 4, strings.clone("u32", allocator), true
	case .Bool:   return 4, 4, strings.clone("b32", allocator), true
	case .Vec2:   return 8, 8, strings.clone("[2]f32", allocator), true
	case .Vec3:   return 16, 12, strings.clone("[3]f32", allocator), true
	case .Vec4:   return 16, 16, strings.clone("[4]f32", allocator), true
	case .IVec2:  return 8, 8, strings.clone("[2]i32", allocator), true
	case .IVec3:  return 16, 12, strings.clone("[3]i32", allocator), true
	case .IVec4:  return 16, 16, strings.clone("[4]i32", allocator), true
	case .UVec2:  return 8, 8, strings.clone("[2]u32", allocator), true
	case .UVec3:  return 16, 12, strings.clone("[3]u32", allocator), true
	case .UVec4:  return 16, 16, strings.clone("[4]u32", allocator), true
	case .BVec2:  return 8, 8, strings.clone("[2]b32", allocator), true
	case .BVec3:  return 16, 12, strings.clone("[3]b32", allocator), true
	case .BVec4:  return 16, 16, strings.clone("[4]b32", allocator), true
	case .Mat2:   return 16, 32, strings.clone("[2][4]f32", allocator), true
	case .Mat3:   return 16, 48, strings.clone("[3][4]f32", allocator), true
	case .Mat4:   return 16, 64, strings.clone("matrix[4, 4]f32", allocator), true
	case .Mat2x3: return 16, 32, strings.clone("[2][4]f32", allocator), true
	case .Mat3x2: return 16, 48, strings.clone("[3][4]f32", allocator), true
	case .Mat2x4: return 16, 32, strings.clone("[2][4]f32", allocator), true
	case .Mat4x2: return 16, 64, strings.clone("[4][4]f32", allocator), true
	case .Mat3x4: return 16, 48, strings.clone("[3][4]f32", allocator), true
	case .Mat4x3: return 16, 64, strings.clone("[4][4]f32", allocator), true
	case .Struct:
		if sub, found := std140_find_layout(struct_layouts, t.glsl_name); found {
			return sub.align, sub.size, strings.clone(sub.odin_name, allocator), true
		}
		return 0, 0, "", false
	case .Unknown, .Sampler:
		return 0, 0, "", false
	}
	return 0, 0, "", false
}

@(private="package")
emit_pad_field :: proc(
	fields: ^[dynamic]Std140_Field,
	pad_idx: ^int,
	used_names: ^map[string]bool,
	offset: int,
	gap: int,
	allocator: runtime.Allocator,
) {
	if gap <= 0 {
		return
	}
	pad_name := fmt.aprintf("_pad%d", pad_idx^, allocator = allocator)
	pad_idx^ += 1
	for used_names[pad_name] {
		delete(pad_name, allocator)
		pad_name = fmt.aprintf("_pad%d", pad_idx^, allocator = allocator)
		pad_idx^ += 1
	}
	used_names[pad_name] = true
	odin_t: string
	if gap == 4 {
		odin_t = strings.clone("u32", allocator)
	} else if gap % 4 == 0 {
		odin_t = fmt.aprintf("[%d]u32", gap / 4, allocator = allocator)
	} else {
		odin_t = fmt.aprintf("[%d]u8", gap, allocator = allocator)
	}
	append(fields, Std140_Field{
		name      = pad_name,
		odin_type = odin_t,
		offset    = offset,
		size      = gap,
		is_pad    = true,
	})
}

@(private="package")
compute_std140_layout :: proc(
	glsl_name: string,
	odin_name: string,
	is_ubo: bool,
	glsl_fields: []GLSL_Field,
	struct_layouts: []Std140_Layout,
	allocator: runtime.Allocator,
) -> (Std140_Layout, string, bool) {
	layout := Std140_Layout{
		glsl_name = strings.clone(glsl_name, allocator),
		odin_name = strings.clone(odin_name, allocator),
		is_ubo    = is_ubo,
		align     = 16,
		fields    = make([dynamic]Std140_Field, allocator),
	}

	used_names := make(map[string]bool, len(glsl_fields) * 2 + 4, allocator)
	defer delete(used_names)

	sanitized_names := make([dynamic]string, 0, len(glsl_fields), allocator)
	defer {
		for s in sanitized_names {
			delete(s, allocator)
		}
		delete(sanitized_names)
	}

	for f in glsl_fields {
		sname := sanitize_odin_ident(f.name, allocator)
		if used_names[sname] {
			delete(sname, allocator)
			std140_layout_destroy(&layout, allocator)
			return {}, fmt.aprintf("duplicate Odin field name after keyword sanitization in %s.%s", glsl_name, f.name, allocator = allocator), false
		}
		used_names[sname] = true
		append(&sanitized_names, sname)
	}

	cursor := 0
	max_align := 16
	pad_idx := 0
	for f, fi in glsl_fields {
		fa, fs, f_odin, fok := std140_base_metrics(f.type, struct_layouts, allocator)
		if !fok {
			std140_layout_destroy(&layout, allocator)
			return {}, fmt.aprintf("unsupported std140 field type '%s' for %s.%s", f.type.glsl_name, glsl_name, f.name, allocator = allocator), false
		}
		if fa > max_align {
			max_align = fa
		}
		aligned_off := std140_round_up(cursor, fa)
		if aligned_off > cursor {
			emit_pad_field(&layout.fields, &pad_idx, &used_names, cursor, aligned_off - cursor, allocator)
		}
		append(&layout.fields, Std140_Field{
			name      = strings.clone(sanitized_names[fi], allocator),
			glsl_name = strings.clone(f.name, allocator),
			odin_type = f_odin,
			offset    = aligned_off,
			size      = fs,
			is_pad    = false,
		})
		cursor = aligned_off + fs
	}

	layout.align = std140_round_up(max_align, 16)
	layout.size = std140_round_up(cursor, layout.align)
	if layout.size > cursor {
		emit_pad_field(&layout.fields, &pad_idx, &used_names, cursor, layout.size - cursor, allocator)
	}
	return layout, "", true
}

@(private="package")
std140_layout_destroy :: proc(l: ^Std140_Layout, allocator: runtime.Allocator) {
	delete(l.glsl_name, allocator)
	delete(l.odin_name, allocator)
	for f in l.fields {
		delete(f.name, allocator)
		delete(f.glsl_name, allocator)
		delete(f.odin_type, allocator)
	}
	delete(l.fields)
}

@(private="package")
fields_equal :: proc(a, b: []GLSL_Field) -> bool {
	if len(a) != len(b) {
		return false
	}
	for i in 0 ..< len(a) {
		if a[i].name != b[i].name || a[i].type.kind != b[i].type.kind || a[i].type.glsl_name != b[i].type.glsl_name || a[i].type.array_len != b[i].type.array_len {
			return false
		}
	}
	return true
}
