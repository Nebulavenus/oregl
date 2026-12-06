package shdc

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"

MAX_INCLUDE_DEPTH :: 16

Token_Kind :: enum {
	EOF,
	Ident,
	Int,
	LBrace,
	RBrace,
	LParen,
	RParen,
	LBracket,
	RBracket,
	Semi,
	Comma,
	Equal,
	Other,
}

Token :: struct {
	kind: Token_Kind,
	text: string,
	val:  int,
}

@(private="package")
is_ident_start :: proc(c: byte) -> bool {
	return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

@(private="package")
is_ident_char :: proc(c: byte) -> bool {
	return is_ident_start(c) || (c >= '0' && c <= '9')
}

@(private="package")
is_digit :: proc(c: byte) -> bool {
	return c >= '0' && c <= '9'
}

@(private="package")
strip_glsl_comments :: proc(src: string, allocator: runtime.Allocator) -> string {
	b := strings.builder_make(allocator)
	i := 0
	n := len(src)
	for i < n {
		if i + 1 < n && src[i] == '/' && src[i + 1] == '/' {
			i += 2
			for i < n && src[i] != '\n' {
				i += 1
			}
			continue
		}
		if i + 1 < n && src[i] == '/' && src[i + 1] == '*' {
			i += 2
			for i + 1 < n && !(src[i] == '*' && src[i + 1] == '/') {
				if src[i] == '\n' {
					strings.write_byte(&b, '\n')
				}
				i += 1
			}
			if i + 1 < n {
				i += 2
			} else {
				i = n
			}
			continue
		}
		strings.write_byte(&b, src[i])
		i += 1
	}
	return strings.to_string(b)
}

@(private="package")
expand_includes_from_disk :: proc(
	src: string,
	base_dir: string,
	stack: ^[MAX_INCLUDE_DEPTH]string,
	depth: int,
	allocator: runtime.Allocator,
) -> (string, string, bool) {
	if depth >= MAX_INCLUDE_DEPTH {
		return "", "shader #include nesting exceeded MAX_INCLUDE_DEPTH", false
	}
	clean := strip_glsl_comments(src, allocator)
	defer delete(clean, allocator)

	out := strings.builder_make(allocator)
	it := clean
	for line in strings.split_lines_iterator(&it) {
		lt := strings.trim_left_space(line)
		if strings.has_prefix(lt, "#include") {
			rest := strings.trim_left_space(lt[len("#include"):])
			if len(rest) >= 3 && (rest[0] == '"' || rest[0] == '<') {
				close_ch: byte = rest[0] == '"' ? '"' : '>'
				end_idx := strings.index_byte(rest[1:], close_ch)
				if end_idx > 0 {
					inc_name := rest[1 : 1 + end_idx]
					for s_i in 0 ..< depth {
						if stack[s_i] == inc_name {
							strings.builder_destroy(&out)
							return "", fmt.aprintf("circular #include detected: %s", inc_name, allocator = allocator), false
						}
					}
					inc_path, _ := filepath.join({base_dir, inc_name}, allocator)
					defer delete(inc_path, allocator)
					data, rerr := os.read_entire_file_from_path(inc_path, allocator)
					if rerr != nil {
						strings.builder_destroy(&out)
						return "", fmt.aprintf("missing #include file: %s", inc_path, allocator = allocator), false
					}
					defer delete(data, allocator)
					stack[depth] = inc_name
					expanded, err_msg, ok := expand_includes_from_disk(string(data), base_dir, stack, depth + 1, allocator)
					if !ok {
						strings.builder_destroy(&out)
						return "", err_msg, false
					}
					defer delete(expanded, allocator)
					strings.write_string(&out, expanded)
					strings.write_byte(&out, '\n')
					continue
				}
			}
		}
		strings.write_string(&out, line)
		strings.write_byte(&out, '\n')
	}
	return strings.to_string(out), "", true
}

@(private="file")
Expr_Parser :: struct {
	s:         string,
	pos:       int,
	constants: ^map[string]int,
}

@(private="file")
expr_skip_ws :: proc(p: ^Expr_Parser) {
	for p.pos < len(p.s) && (p.s[p.pos] == ' ' || p.s[p.pos] == '\t' || p.s[p.pos] == '\r' || p.s[p.pos] == '\n') {
		p.pos += 1
	}
}

@(private="file")
expr_parse_shift :: proc(p: ^Expr_Parser) -> (int, bool) {
	lhs, ok := expr_parse_add(p)
	if !ok {
		return 0, false
	}
	for {
		expr_skip_ws(p)
		if p.pos + 1 >= len(p.s) {
			break
		}
		if p.s[p.pos] == '<' && p.s[p.pos + 1] == '<' {
			p.pos += 2
			rhs, rok := expr_parse_add(p)
			if !rok || rhs < 0 || rhs >= 63 {
				return 0, false
			}
			lhs = lhs << uint(rhs)
		} else if p.s[p.pos] == '>' && p.s[p.pos + 1] == '>' {
			p.pos += 2
			rhs, rok := expr_parse_add(p)
			if !rok || rhs < 0 || rhs >= 63 {
				return 0, false
			}
			lhs = lhs >> uint(rhs)
		} else {
			break
		}
	}
	return lhs, true
}

@(private="file")
expr_parse_add :: proc(p: ^Expr_Parser) -> (int, bool) {
	lhs, ok := expr_parse_mul(p)
	if !ok {
		return 0, false
	}
	for {
		expr_skip_ws(p)
		if p.pos >= len(p.s) {
			break
		}
		op := p.s[p.pos]
		if op != '+' && op != '-' {
			break
		}
		p.pos += 1
		rhs, rok := expr_parse_mul(p)
		if !rok {
			return 0, false
		}
		if op == '+' {
			lhs += rhs
		} else {
			lhs -= rhs
		}
	}
	return lhs, true
}

@(private="file")
expr_parse_mul :: proc(p: ^Expr_Parser) -> (int, bool) {
	lhs, ok := expr_parse_unary(p)
	if !ok {
		return 0, false
	}
	for {
		expr_skip_ws(p)
		if p.pos >= len(p.s) {
			break
		}
		op := p.s[p.pos]
		if op != '*' && op != '/' && op != '%' {
			break
		}
		p.pos += 1
		rhs, rok := expr_parse_unary(p)
		if !rok {
			return 0, false
		}
		if op == '*' {
			lhs *= rhs
		} else if op == '/' {
			if rhs == 0 {
				return 0, false
			}
			lhs /= rhs
		} else {
			if rhs == 0 {
				return 0, false
			}
			lhs %= rhs
		}
	}
	return lhs, true
}

@(private="file")
expr_parse_unary :: proc(p: ^Expr_Parser) -> (int, bool) {
	expr_skip_ws(p)
	if p.pos < len(p.s) && p.s[p.pos] == '-' {
		p.pos += 1
		v, ok := expr_parse_unary(p)
		return -v, ok
	}
	if p.pos < len(p.s) && p.s[p.pos] == '+' {
		p.pos += 1
		return expr_parse_unary(p)
	}
	return expr_parse_primary(p)
}

@(private="file")
expr_parse_primary :: proc(p: ^Expr_Parser) -> (int, bool) {
	expr_skip_ws(p)
	if p.pos >= len(p.s) {
		return 0, false
	}
	if p.s[p.pos] == '(' {
		p.pos += 1
		v, ok := expr_parse_shift(p)
		if !ok {
			return 0, false
		}
		expr_skip_ws(p)
		if p.pos >= len(p.s) || p.s[p.pos] != ')' {
			return 0, false
		}
		p.pos += 1
		return v, true
	}
	if is_digit(p.s[p.pos]) {
		start := p.pos
		if p.pos + 1 < len(p.s) && p.s[p.pos] == '0' && (p.s[p.pos + 1] == 'x' || p.s[p.pos + 1] == 'X') {
			p.pos += 2
			for p.pos < len(p.s) && (is_digit(p.s[p.pos]) || (p.s[p.pos] >= 'a' && p.s[p.pos] <= 'f') || (p.s[p.pos] >= 'A' && p.s[p.pos] <= 'F')) {
				p.pos += 1
			}
		} else {
			for p.pos < len(p.s) && is_digit(p.s[p.pos]) {
				p.pos += 1
			}
		}
		num_str := p.s[start:p.pos]
		if p.pos < len(p.s) && (p.s[p.pos] == 'u' || p.s[p.pos] == 'U') {
			p.pos += 1
		}
		v, ok := strconv.parse_int(num_str)
		return v, ok
	}
	if is_ident_start(p.s[p.pos]) {
		start := p.pos
		for p.pos < len(p.s) && is_ident_char(p.s[p.pos]) {
			p.pos += 1
		}
		name := p.s[start:p.pos]
		if p.constants != nil {
			if val, found := p.constants[name]; found {
				return val, true
			}
		}
		return 0, false
	}
	return 0, false
}

@(private="package")
eval_int_expr :: proc(expr: string, constants: ^map[string]int) -> (int, bool) {
	p := Expr_Parser{s = expr, pos = 0, constants = constants}
	v, ok := expr_parse_shift(&p)
	if !ok {
		return 0, false
	}
	expr_skip_ws(&p)
	if p.pos != len(p.s) {
		return 0, false
	}
	return v, true
}

@(private="package")
extract_define_constants :: proc(src: string, constants: ^map[string]int, allocator: runtime.Allocator) {
	it := src
	for line in strings.split_lines_iterator(&it) {
		lt := strings.trim_left_space(line)
		if !strings.has_prefix(lt, "#") {
			continue
		}
		after_hash := strings.trim_left_space(lt[1:])
		if !(strings.has_prefix(after_hash, "define ") || strings.has_prefix(after_hash, "define\t")) {
			continue
		}
		rest := strings.trim_left_space(after_hash[len("define"):])
		if len(rest) == 0 || !is_ident_start(rest[0]) {
			continue
		}
		i := 0
		for i < len(rest) && is_ident_char(rest[i]) {
			i += 1
		}
		name := rest[:i]
		if i < len(rest) && rest[i] == '(' {
			continue
		}
		val_str := strings.trim_space(rest[i:])
		if len(val_str) == 0 {
			continue
		}
		if v, ok := eval_int_expr(val_str, constants); ok {
			if _, exists := constants[name]; !exists {
				constants[strings.clone(name, allocator)] = v
			} else {
				constants[name] = v
			}
		}
	}
}

@(private="package")
tokenize_glsl :: proc(src: string, allocator: runtime.Allocator) -> [dynamic]Token {
	toks := make([dynamic]Token, 0, 256, allocator)
	i := 0
	n := len(src)
	at_line_start := true
	for i < n {
		c := src[i]
		if c == '\n' {
			at_line_start = true
			i += 1
			continue
		}
		if c == ' ' || c == '\t' || c == '\r' {
			i += 1
			continue
		}
		if at_line_start && c == '#' {
			for i < n && src[i] != '\n' {
				if src[i] == '\\' {
					if i + 1 < n && src[i + 1] == '\n' {
						i += 2
						continue
					}
					if i + 2 < n && src[i + 1] == '\r' && src[i + 2] == '\n' {
						i += 3
						continue
					}
				}
				i += 1
			}
			continue
		}
		at_line_start = false
		if is_ident_start(c) {
			start := i
			for i < n && is_ident_char(src[i]) {
				i += 1
			}
			append(&toks, Token{kind = .Ident, text = src[start:i]})
			continue
		}
		if is_digit(c) {
			start := i
			if i + 1 < n && c == '0' && (src[i + 1] == 'x' || src[i + 1] == 'X') {
				i += 2
				for i < n && (is_digit(src[i]) || (src[i] >= 'a' && src[i] <= 'f') || (src[i] >= 'A' && src[i] <= 'F')) {
					i += 1
				}
			} else {
				for i < n && is_digit(src[i]) {
					i += 1
				}
			}
			num_slice := src[start:i]
			if i < n && (src[i] == 'u' || src[i] == 'U') {
				i += 1
			} else if i < n && src[i] == '.' {
				i += 1
				for i < n && is_digit(src[i]) {
					i += 1
				}
				append(&toks, Token{kind = .Other, text = src[start:i]})
				continue
			}
			v, _ := strconv.parse_int(num_slice)
			append(&toks, Token{kind = .Int, text = num_slice, val = v})
			continue
		}
		switch c {
		case '{': append(&toks, Token{kind = .LBrace, text = "{"})
		case '}': append(&toks, Token{kind = .RBrace, text = "}"})
		case '(': append(&toks, Token{kind = .LParen, text = "("})
		case ')': append(&toks, Token{kind = .RParen, text = ")"})
		case '[': append(&toks, Token{kind = .LBracket, text = "["})
		case ']': append(&toks, Token{kind = .RBracket, text = "]"})
		case ';': append(&toks, Token{kind = .Semi, text = ";"})
		case ',': append(&toks, Token{kind = .Comma, text = ","})
		case '=': append(&toks, Token{kind = .Equal, text = "="})
		case:     append(&toks, Token{kind = .Other, text = src[i : i + 1]})
		}
		i += 1
	}
	append(&toks, Token{kind = .EOF})
	return toks
}

@(private="package")
glsl_type_from_name :: proc(name: string) -> (GLSL_Base_Kind, bool) {
	switch name {
	case "float":  return .Float, false
	case "int":    return .Int, false
	case "uint":   return .Uint, false
	case "bool":   return .Bool, false
	case "vec2":   return .Vec2, false
	case "vec3":   return .Vec3, false
	case "vec4":   return .Vec4, false
	case "ivec2":  return .IVec2, false
	case "ivec3":  return .IVec3, false
	case "ivec4":  return .IVec4, false
	case "uvec2":  return .UVec2, false
	case "uvec3":  return .UVec3, false
	case "uvec4":  return .UVec4, false
	case "bvec2":  return .BVec2, false
	case "bvec3":  return .BVec3, false
	case "bvec4":  return .BVec4, false
	case "mat2", "mat2x2": return .Mat2, false
	case "mat3", "mat3x3": return .Mat3, false
	case "mat4", "mat4x4": return .Mat4, false
	case "mat2x3": return .Mat2x3, false
	case "mat3x2": return .Mat3x2, false
	case "mat2x4": return .Mat2x4, false
	case "mat4x2": return .Mat4x2, false
	case "mat3x4": return .Mat3x4, false
	case "mat4x3": return .Mat4x3, false
	case "sampler2D", "sampler3D", "samplerCube", "sampler2DArray",
	     "isampler2D", "isampler3D", "isamplerCube", "isampler2DArray",
	     "usampler2D", "usampler3D", "usamplerCube", "usampler2DArray",
	     "sampler2DShadow", "samplerCubeShadow", "sampler2DArrayShadow":
		return .Sampler, true
	}
	return .Struct, false
}

@(private="file")
is_qualifier_keyword :: proc(s: string) -> bool {
	switch s {
	case "highp", "mediump", "lowp", "flat", "smooth", "centroid", "invariant", "readonly", "writeonly", "coherent", "volatile", "restrict":
		return true
	}
	return false
}

@(private="file")
Parser :: struct {
	toks:      []Token,
	pos:       int,
	constants: ^map[string]int,
	allocator: runtime.Allocator,
}

@(private="file")
p_cur :: proc(p: ^Parser) -> Token {
	if p.pos >= len(p.toks) {
		return Token{kind = .EOF}
	}
	return p.toks[p.pos]
}

@(private="file")
p_next :: proc(p: ^Parser) -> Token {
	t := p_cur(p)
	if p.pos < len(p.toks) {
		p.pos += 1
	}
	return t
}

@(private="file")
p_skip_qualifiers :: proc(p: ^Parser) {
	for p_cur(p).kind == .Ident && is_qualifier_keyword(p_cur(p).text) {
		p.pos += 1
	}
}

@(private="file")
p_skip_balanced :: proc(p: ^Parser, open_k, close_k: Token_Kind) {
	if p_cur(p).kind != open_k {
		return
	}
	depth := 0
	for p_cur(p).kind != .EOF {
		k := p_next(p).kind
		if k == open_k {
			depth += 1
		} else if k == close_k {
			depth -= 1
			if depth <= 0 {
				return
			}
		}
	}
}

@(private="file")
p_skip_to_semi :: proc(p: ^Parser) {
	for p_cur(p).kind != .EOF {
		t := p_cur(p)
		if t.kind == .LBrace {
			p_skip_balanced(p, .LBrace, .RBrace)
			return
		}
		p.pos += 1
		if t.kind == .Semi {
			return
		}
	}
}

@(private="file")
p_parse_array_len :: proc(p: ^Parser) -> (int, bool) {
	if p_cur(p).kind != .LBracket {
		return 0, true
	}
	p.pos += 1
	eb := strings.builder_make(p.allocator)
	defer strings.builder_destroy(&eb)
	depth := 1
	for p_cur(p).kind != .EOF && depth > 0 {
		t := p_next(p)
		if t.kind == .LBracket {
			depth += 1
			strings.write_byte(&eb, '[')
		} else if t.kind == .RBracket {
			depth -= 1
			if depth > 0 {
				strings.write_byte(&eb, ']')
			}
		} else {
			strings.write_string(&eb, t.text)
			strings.write_byte(&eb, ' ')
		}
	}
	expr := strings.trim_space(strings.to_string(eb))
	if len(expr) == 0 {
		return 0, false
	}
	val, ok := eval_int_expr(expr, p.constants)
	if !ok || val <= 0 {
		return 0, false
	}
	return val, true
}

@(private="file")
p_parse_field_list :: proc(p: ^Parser, out_fields: ^[dynamic]GLSL_Field) -> bool {
	if p_cur(p).kind != .LBrace {
		return false
	}
	p.pos += 1
	for p_cur(p).kind != .EOF && p_cur(p).kind != .RBrace {
		p_skip_qualifiers(p)
		if p_cur(p).kind == .Ident && p_cur(p).text == "layout" {
			p.pos += 1
			p_skip_balanced(p, .LParen, .RParen)
			p_skip_qualifiers(p)
		}
		if p_cur(p).kind != .Ident {
			p_skip_to_semi(p)
			continue
		}
		type_name := p_next(p).text
		base_kind, _ := glsl_type_from_name(type_name)
		type_arr_len, tok_ok := p_parse_array_len(p)
		if !tok_ok {
			return false
		}
		for {
			if p_cur(p).kind != .Ident {
				break
			}
			field_name := p_next(p).text
			arr_len := type_arr_len
			if p_cur(p).kind == .LBracket {
				al, al_ok := p_parse_array_len(p)
				if !al_ok {
					return false
				}
				arr_len = al
			}
			append(out_fields, GLSL_Field{
				name = strings.clone(field_name, p.allocator),
				type = GLSL_Type{
					kind      = base_kind,
					glsl_name = strings.clone(type_name, p.allocator),
					array_len = arr_len,
				},
			})
			if p_cur(p).kind == .Comma {
				p.pos += 1
				continue
			}
			break
		}
		if p_cur(p).kind == .Semi {
			p.pos += 1
		}
	}
	if p_cur(p).kind == .RBrace {
		p.pos += 1
		return true
	}
	return false
}

@(private="file")
p_parse_layout_qualifiers :: proc(p: ^Parser) -> (has_loc: bool, loc: int, is_std140: bool, non_std140_qual: string) {
	if p_cur(p).kind != .Ident || p_cur(p).text != "layout" {
		return false, -1, false, ""
	}
	p.pos += 1
	if p_cur(p).kind != .LParen {
		return false, -1, false, ""
	}
	p.pos += 1
	depth := 1
	for p_cur(p).kind != .EOF && depth > 0 {
		t := p_next(p)
		if t.kind == .LParen {
			depth += 1
		} else if t.kind == .RParen {
			depth -= 1
		} else if t.kind == .Ident && t.text == "std140" {
			is_std140 = true
		} else if t.kind == .Ident && (t.text == "shared" || t.text == "packed" || t.text == "row_major") {
			non_std140_qual = t.text
		} else if t.kind == .Ident && t.text == "location" {
			if p_cur(p).kind == .Equal {
				p.pos += 1
				eb := strings.builder_make(p.allocator)
				expr_depth := 0
				for p_cur(p).kind != .EOF {
					cur := p_cur(p)
					if cur.kind == .Comma && expr_depth == 0 {
						break
					}
					if cur.kind == .RParen && expr_depth == 0 {
						break
					}
					if cur.kind == .LParen {
						expr_depth += 1
					} else if cur.kind == .RParen {
						expr_depth -= 1
					}
					strings.write_string(&eb, p_next(p).text)
					strings.write_byte(&eb, ' ')
				}
				if v, vok := eval_int_expr(strings.trim_space(strings.to_string(eb)), p.constants); vok {
					loc = v
					has_loc = true
				}
				strings.builder_destroy(&eb)
			}
		}
	}
	return has_loc, loc, is_std140, non_std140_qual
}

@(private="package")
seed_define_constants :: proc(defines: []string, constants: ^map[string]int, allocator: runtime.Allocator) {
	for def in defines {
		eq := strings.index_byte(def, '=')
		if eq <= 0 {
			continue
		}
		name := strings.trim_space(def[:eq])
		val_str := strings.trim_space(def[eq + 1:])
		if len(name) == 0 || len(val_str) == 0 {
			continue
		}
		if v, ok := eval_int_expr(val_str, constants); ok {
			if _, exists := constants[name]; !exists {
				constants[strings.clone(name, allocator)] = v
			} else {
				constants[name] = v
			}
		}
	}
}

@(private="package")
parse_glsl_file :: proc(
	full_path: string,
	rel_path: string,
	file_name: string,
	stage: Shader_Stage,
	shader_dir: string,
	allocator: runtime.Allocator,
	seed_defines: []string = nil,
) -> (Parsed_Shader, string, bool) {
	data, rerr := os.read_entire_file_from_path(full_path, allocator)
	if rerr != nil {
		return {}, fmt.aprintf("failed to read %s", full_path, allocator = allocator), false
	}
	defer delete(data, allocator)

	return parse_glsl_source(string(data), rel_path, file_name, stage, shader_dir, allocator, seed_defines)
}

@(private="package")
parse_glsl_source :: proc(
	raw_src: string,
	rel_path: string,
	file_name: string,
	stage: Shader_Stage,
	shader_dir: string,
	allocator: runtime.Allocator,
	seed_defines: []string = nil,
) -> (Parsed_Shader, string, bool) {
	stem := file_name
	if dot := strings.last_index_byte(stem, '.'); dot > 0 {
		stem = stem[:dot]
	}
	res := Parsed_Shader{
		file_name = strings.clone(file_name, allocator),
		rel_path  = strings.clone(rel_path, allocator),
		stem      = strings.clone(stem, allocator),
		stage     = stage,
		constants = make(map[string]int, 16, allocator),
		structs   = make([dynamic]GLSL_Struct, allocator),
		ubos      = make([dynamic]GLSL_UBO, allocator),
		uniforms  = make([dynamic]GLSL_Uniform, allocator),
		attrs     = make([dynamic]GLSL_Attr, allocator),
		outputs   = make([dynamic]GLSL_Output, allocator),
	}

	stack: [MAX_INCLUDE_DEPTH]string
	expanded, exp_err, exp_ok := expand_includes_from_disk(raw_src, shader_dir, &stack, 0, allocator)
	if !exp_ok {
		parsed_shader_destroy(&res, allocator)
		return {}, exp_err, false
	}
	defer delete(expanded, allocator)

	seed_define_constants(seed_defines, &res.constants, allocator)
	extract_define_constants(expanded, &res.constants, allocator)

	toks := tokenize_glsl(expanded, allocator)
	defer delete(toks)

	p := Parser{
		toks      = toks[:],
		pos       = 0,
		constants = &res.constants,
		allocator = allocator,
	}

	for p_cur(&p).kind != .EOF {
		has_loc := false
		loc := -1
		non_std140_qual := ""
		if p_cur(&p).kind == .Ident && p_cur(&p).text == "layout" {
			has_loc, loc, _, non_std140_qual = p_parse_layout_qualifiers(&p)
		}
		p_skip_qualifiers(&p)
		t := p_cur(&p)
		if t.kind == .EOF {
			break
		}

		if t.kind == .Ident && t.text == "const" {
			p.pos += 1
			p_skip_qualifiers(&p)
			if p_cur(&p).kind == .Ident && (p_cur(&p).text == "int" || p_cur(&p).text == "uint") {
				p.pos += 1
				if p_cur(&p).kind == .Ident {
					cname := p_next(&p).text
					if p_cur(&p).kind == .Equal {
						p.pos += 1
						eb := strings.builder_make(allocator)
						for p_cur(&p).kind != .EOF && p_cur(&p).kind != .Semi {
							strings.write_string(&eb, p_next(&p).text)
							strings.write_byte(&eb, ' ')
						}
						if p_cur(&p).kind == .Semi {
							p.pos += 1
						}
						if cv, cok := eval_int_expr(strings.trim_space(strings.to_string(eb)), &res.constants); cok {
							if _, ex := res.constants[cname]; !ex {
								res.constants[strings.clone(cname, allocator)] = cv
							} else {
								res.constants[cname] = cv
							}
						}
						strings.builder_destroy(&eb)
						continue
					}
				}
			}
			p_skip_to_semi(&p)
			continue
		}

		if t.kind == .Ident && t.text == "struct" {
			p.pos += 1
			if p_cur(&p).kind == .Ident {
				sname := p_next(&p).text
				if p_cur(&p).kind == .LBrace {
					gs := GLSL_Struct{
						name        = strings.clone(sname, allocator),
						fields      = make([dynamic]GLSL_Field, allocator),
						source_file = strings.clone(file_name, allocator),
					}
					if p_parse_field_list(&p, &gs.fields) {
						append(&res.structs, gs)
					} else {
						glsl_struct_destroy(&gs, allocator)
					}
					p_skip_to_semi(&p)
					continue
				}
			}
			p_skip_to_semi(&p)
			continue
		}

		if t.kind == .Ident && t.text == "uniform" {
			p.pos += 1
			p_skip_qualifiers(&p)
			if p_cur(&p).kind != .Ident {
				p_skip_to_semi(&p)
				continue
			}
			first_id := p_next(&p).text
			if p_cur(&p).kind == .LBrace {
				if len(non_std140_qual) > 0 {
					parsed_shader_destroy(&res, allocator)
					return {}, fmt.aprintf("%s: UBO '%s' uses unsupported layout(%s); only std140 column-major is supported", file_name, first_id, non_std140_qual, allocator = allocator), false
				}
				ubo := GLSL_UBO{
					block_name  = strings.clone(first_id, allocator),
					fields      = make([dynamic]GLSL_Field, allocator),
					source_file = strings.clone(file_name, allocator),
				}
				if p_parse_field_list(&p, &ubo.fields) {
					if p_cur(&p).kind == .Ident {
						ubo.instance_name = strings.clone(p_next(&p).text, allocator)
					}
					append(&res.ubos, ubo)
				} else {
					glsl_ubo_destroy(&ubo, allocator)
					if stage != .Include {
						parsed_shader_destroy(&res, allocator)
						return {}, fmt.aprintf("%s: failed to parse UBO '%s' fields (check field syntax and array length constants)", file_name, first_id, allocator = allocator), false
					}
				}
				p_skip_to_semi(&p)
				continue
			}

			base_kind, is_smp := glsl_type_from_name(first_id)
			type_arr_len, arr_ok := p_parse_array_len(&p)
			if !arr_ok {
				p_skip_to_semi(&p)
				continue
			}
			for {
				if p_cur(&p).kind != .Ident {
					break
				}
				uname := p_next(&p).text
				arr_len := type_arr_len
				if p_cur(&p).kind == .LBracket {
					if al, al_ok := p_parse_array_len(&p); al_ok {
						arr_len = al
					}
				}
				if p_cur(&p).kind == .Equal {
					p.pos += 1
					for p_cur(&p).kind != .EOF && p_cur(&p).kind != .Comma && p_cur(&p).kind != .Semi {
						if p_cur(&p).kind == .LParen {
							p_skip_balanced(&p, .LParen, .RParen)
						} else {
							p.pos += 1
						}
					}
				}
				dup := false
				for existing in res.uniforms {
					if existing.name == uname {
						dup = true
						break
					}
				}
				if !dup {
					append(&res.uniforms, GLSL_Uniform{
						name = strings.clone(uname, allocator),
						type = GLSL_Type{
							kind      = base_kind,
							glsl_name = strings.clone(first_id, allocator),
							array_len = arr_len,
						},
						is_sampler = is_smp,
					})
				}
				if p_cur(&p).kind == .Comma {
					p.pos += 1
					continue
				}
				break
			}
			if p_cur(&p).kind == .Semi {
				p.pos += 1
			}
			continue
		}

		if t.kind == .Ident && t.text == "in" && stage == .Vertex && has_loc {
			p.pos += 1
			p_skip_qualifiers(&p)
			if p_cur(&p).kind == .Ident {
				type_name := p_next(&p).text
				base_kind, _ := glsl_type_from_name(type_name)
				if p_cur(&p).kind == .Ident {
					aname := p_next(&p).text
					append(&res.attrs, GLSL_Attr{
						name = strings.clone(aname, allocator),
						type = GLSL_Type{
							kind      = base_kind,
							glsl_name = strings.clone(type_name, allocator),
						},
						location = loc,
					})
				}
			}
			p_skip_to_semi(&p)
			continue
		}

		if t.kind == .Ident && t.text == "out" && stage == .Vertex {
			p.pos += 1
			p_skip_qualifiers(&p)
			if p_cur(&p).kind == .Ident {
				type_name := p_next(&p).text
				if p_cur(&p).kind == .LBrace {
					p_skip_balanced(&p, .LBrace, .RBrace)
					p_skip_to_semi(&p)
					continue
				}
				base_kind, _ := glsl_type_from_name(type_name)
				type_arr_len, _ := p_parse_array_len(&p)
				for p_cur(&p).kind == .Ident {
					oname := p_next(&p).text
					arr_len := type_arr_len
					if p_cur(&p).kind == .LBracket {
						if al, al_ok := p_parse_array_len(&p); al_ok {
							arr_len = al
						}
					}
					append(&res.outputs, GLSL_Output{
						name = strings.clone(oname, allocator),
						type = GLSL_Type{
							kind      = base_kind,
							glsl_name = strings.clone(type_name, allocator),
							array_len = arr_len,
						},
					})
					if p_cur(&p).kind == .Comma {
						p.pos += 1
						continue
					}
					break
				}
			}
			p_skip_to_semi(&p)
			continue
		}

		if t.kind == .LParen {
			p_skip_balanced(&p, .LParen, .RParen)
			continue
		}

		if t.kind == .LBrace {
			p_skip_balanced(&p, .LBrace, .RBrace)
			continue
		}
		p.pos += 1
	}

	return res, "", true
}

@(private="package")
glsl_field_destroy :: proc(f: ^GLSL_Field, allocator: runtime.Allocator) {
	delete(f.name, allocator)
	delete(f.type.glsl_name, allocator)
}

@(private="package")
glsl_struct_destroy :: proc(s: ^GLSL_Struct, allocator: runtime.Allocator) {
	delete(s.name, allocator)
	delete(s.source_file, allocator)
	for &f in s.fields {
		glsl_field_destroy(&f, allocator)
	}
	delete(s.fields)
}

@(private="package")
glsl_ubo_destroy :: proc(u: ^GLSL_UBO, allocator: runtime.Allocator) {
	delete(u.block_name, allocator)
	delete(u.instance_name, allocator)
	delete(u.source_file, allocator)
	for &f in u.fields {
		glsl_field_destroy(&f, allocator)
	}
	delete(u.fields)
}

@(private="package")
parsed_shader_destroy :: proc(s: ^Parsed_Shader, allocator: runtime.Allocator) {
	delete(s.file_name, allocator)
	delete(s.rel_path, allocator)
	delete(s.stem, allocator)
	for k in s.constants {
		delete(k, allocator)
	}
	delete(s.constants)
	for &st in s.structs {
		glsl_struct_destroy(&st, allocator)
	}
	delete(s.structs)
	for &u in s.ubos {
		glsl_ubo_destroy(&u, allocator)
	}
	delete(s.ubos)
	for u in s.uniforms {
		delete(u.name, allocator)
		delete(u.type.glsl_name, allocator)
	}
	delete(s.uniforms)
	for a in s.attrs {
		delete(a.name, allocator)
		delete(a.type.glsl_name, allocator)
	}
	delete(s.attrs)
	for o in s.outputs {
		delete(o.name, allocator)
		delete(o.type.glsl_name, allocator)
	}
	delete(s.outputs)
}
