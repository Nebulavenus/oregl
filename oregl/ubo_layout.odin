package oregl

import "base:runtime"
import "core:fmt"
import "core:reflect"
import "core:strings"

UBO_Layout_Issue_Kind :: enum {
	Field_Offset_Mismatch,
	Array_Element_Stride_Mismatch,
	Matrix_Column_Stride_Mismatch,
	Unsupported_Field_Type,
	Block_Size_Mismatch,
	GPU_Member_Offset_Mismatch,
	Block_Not_Found,
	Invalid_Handle,
}

UBO_Layout_Issue :: struct {
	kind:            UBO_Layout_Issue_Kind,
	field_name:      string,
	expected_offset: int,
	actual_offset:   int,
	expected_size:   int,
	actual_size:     int,
}

UBO_Layout_Report :: struct {
	ok:                bool,
	odin_size:         int,
	std140_size:       int,
	gpu_block_size:    int,
	gpu_members_found: int,
	issues:            [dynamic]UBO_Layout_Issue,
	allocator:         runtime.Allocator,
}

@(private="file")
Odin_UBO_Field :: struct {
	path:       string,
	offset:     int,
	size:       int,
	is_array:   bool,
	elem_size:  int,
	is_matrix:  bool,
	col_stride: int,
}

ubo_layout_report_destroy :: proc(report: ^UBO_Layout_Report) {
	if report == nil {
		return
	}
	for iss in report.issues {
		if len(iss.field_name) > 0 {
			delete(iss.field_name, report.allocator)
		}
	}
	delete(report.issues)
	report^ = {}
}

@(private="file")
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

@(private="file")
std140_unwrap_type :: proc(ti: ^runtime.Type_Info) -> ^runtime.Type_Info {
	cur := ti
	for cur != nil {
		#partial switch v in cur.variant {
		case ^runtime.Type_Info_Named:
			cur = v.base
		case ^runtime.Type_Info_Enum:
			cur = v.base
		case ^runtime.Type_Info_Bit_Set:
			cur = v.underlying
		case:
			return cur
		}
	}
	return cur
}

@(private="file")
is_std140_scalar :: proc(ti: ^runtime.Type_Info) -> bool {
	base := std140_unwrap_type(ti)
	if base == nil {
		return false
	}
	#partial switch v in base.variant {
	case ^runtime.Type_Info_Float:
		return base.size == 4
	case ^runtime.Type_Info_Integer:
		return base.size == 4
	case ^runtime.Type_Info_Boolean:
		return base.size == 4
	}
	return false
}

@(private="file")
std140_type_metrics :: proc(ti: ^runtime.Type_Info) -> (align: int, size: int, is_vec: bool, ok: bool) {
	base := std140_unwrap_type(ti)
	if base == nil {
		return 0, 0, false, false
	}
	if is_std140_scalar(base) {
		return 4, 4, false, true
	}
	#partial switch v in base.variant {
	case ^runtime.Type_Info_Array:
		if v.count <= 0 {
			return 0, 0, false, false
		}
		if is_std140_scalar(v.elem) && v.count >= 2 && v.count <= 4 {
			switch v.count {
			case 2: return 8, 8, true, true
			case 3: return 16, 12, true, true
			case 4: return 16, 16, true, true
			}
		}
		e_align, e_size, _, e_ok := std140_type_metrics(v.elem)
		if !e_ok {
			return 0, 0, false, false
		}
		arr_align := std140_round_up(e_align, 16)
		stride := std140_round_up(e_size, 16)
		return arr_align, stride * v.count, false, true
	case ^runtime.Type_Info_Matrix:
		if v.row_count < 2 || v.row_count > 4 || v.column_count < 2 || v.column_count > 4 {
			return 0, 0, false, false
		}
		eb := std140_unwrap_type(v.elem)
		if eb == nil || eb.size != 4 {
			return 0, 0, false, false
		}
		if _, is_f := eb.variant.(^runtime.Type_Info_Float); !is_f {
			return 0, 0, false, false
		}
		return 16, v.column_count * 16, false, true
	case ^runtime.Type_Info_Struct:
		if v.field_count <= 0 {
			return 16, 0, false, false
		}
		max_align := 16
		cursor := 0
		for i in 0 ..< int(v.field_count) {
			tag := reflect.struct_tag_get(reflect.Struct_Tag(v.tags[i]), "oregl")
			if tag == "pad" {
				end_off := int(v.offsets[i]) + v.types[i].size
				if end_off > cursor {
					cursor = end_off
				}
				continue
			}
			fa, fs, _, fok := std140_type_metrics(v.types[i])
			if !fok {
				return 0, 0, false, false
			}
			if fa > max_align {
				max_align = fa
			}
			off := std140_round_up(cursor, fa)
			cursor = off + fs
		}
		struct_align := std140_round_up(max_align, 16)
		return struct_align, std140_round_up(cursor, struct_align), false, true
	}
	return 0, 0, false, false
}

@(private="file")
join_field_path :: proc(prefix, name: string, allocator: runtime.Allocator) -> string {
	if len(prefix) == 0 {
		return strings.clone(name, allocator)
	}
	return strings.concatenate({prefix, ".", name}, allocator)
}

@(private="file")
append_ubo_issue :: proc(report: ^UBO_Layout_Report, kind: UBO_Layout_Issue_Kind, field_name: string, exp_off, act_off, exp_sz, act_sz: int) {
	report.ok = false
	append(&report.issues, UBO_Layout_Issue{
		kind            = kind,
		field_name      = strings.clone(field_name, report.allocator),
		expected_offset = exp_off,
		actual_offset   = act_off,
		expected_size   = exp_sz,
		actual_size     = act_sz,
	})
}

@(private="file")
verify_std140_struct_fields :: proc(
	ti: ^runtime.Type_Info,
	base_offset: int,
	prefix: string,
	report: ^UBO_Layout_Report,
	fields: ^[dynamic]Odin_UBO_Field,
	scratch_alloc: runtime.Allocator,
) -> int {
	base := std140_unwrap_type(ti)
	si, is_struct := base.variant.(^runtime.Type_Info_Struct)
	if !is_struct || si.field_count <= 0 {
		append_ubo_issue(report, .Unsupported_Field_Type, prefix, base_offset, base_offset, 0, ti != nil ? ti.size : 0)
		return 0
	}

	std_cursor := base_offset
	max_align := 16
	for i in 0 ..< int(si.field_count) {
		tag := reflect.struct_tag_get(reflect.Struct_Tag(si.tags[i]), "oregl")
		fti := si.types[i]
		actual_off := base_offset + int(si.offsets[i])
		if tag == "pad" {
			end_off := actual_off + fti.size
			if end_off > std_cursor {
				std_cursor = end_off
			}
			continue
		}

		glsl_name := si.names[i]
		if strings.has_prefix(tag, "ubo:") && len(tag) > 4 {
			glsl_name = tag[4:]
		}
		path := join_field_path(prefix, glsl_name, scratch_alloc)

		f_align, f_size, is_vec, type_ok := std140_type_metrics(fti)
		if !type_ok {
			append_ubo_issue(report, .Unsupported_Field_Type, path, std_cursor, actual_off, 0, fti.size)
			delete(path, scratch_alloc)
			continue
		}
		if f_align > max_align {
			max_align = f_align
		}

		expected_off := std140_round_up(std_cursor, f_align)
		if actual_off != expected_off {
			append_ubo_issue(report, .Field_Offset_Mismatch, path, expected_off, actual_off, f_size, fti.size)
		}

		fbase := std140_unwrap_type(fti)
		#partial switch fv in fbase.variant {
		case ^runtime.Type_Info_Array:
			if !is_vec {
				_, e_size, _, _ := std140_type_metrics(fv.elem)
				exp_stride := std140_round_up(e_size, 16)
				if fv.elem.size != exp_stride {
					append_ubo_issue(report, .Array_Element_Stride_Mismatch, path, actual_off, actual_off, exp_stride, fv.elem.size)
				}
				ebase := std140_unwrap_type(fv.elem)
				if _, elem_is_struct := ebase.variant.(^runtime.Type_Info_Struct); elem_is_struct {
					arr_prefix := strings.concatenate({path, "[0]"}, scratch_alloc)
					_ = verify_std140_struct_fields(fv.elem, actual_off, arr_prefix, report, fields, scratch_alloc)
					delete(arr_prefix, scratch_alloc)
				} else {
					append(fields, Odin_UBO_Field{
						path      = path,
						offset    = actual_off,
						size      = fti.size,
						is_array  = true,
						elem_size = fv.elem.size,
					})
					path = ""
				}
			} else {
				append(fields, Odin_UBO_Field{
					path   = path,
					offset = actual_off,
					size   = fti.size,
				})
				path = ""
			}
		case ^runtime.Type_Info_Matrix:
			col_stride := fv.elem_stride * fv.elem.size
			if fv.layout != .Column_Major || col_stride != 16 {
				append_ubo_issue(report, .Matrix_Column_Stride_Mismatch, path, actual_off, actual_off, 16, col_stride)
			}
			append(fields, Odin_UBO_Field{
				path       = path,
				offset     = actual_off,
				size       = fti.size,
				is_matrix  = true,
				col_stride = col_stride,
			})
			path = ""
		case ^runtime.Type_Info_Struct:
			sub_std_size := verify_std140_struct_fields(fti, actual_off, path, report, fields, scratch_alloc)
			if fti.size < sub_std_size {
				append_ubo_issue(report, .Block_Size_Mismatch, path, actual_off, actual_off, sub_std_size, fti.size)
			}
		case:
			append(fields, Odin_UBO_Field{
				path   = path,
				offset = actual_off,
				size   = fti.size,
			})
			path = ""
		}

		if len(path) > 0 {
			delete(path, scratch_alloc)
		}
		std_cursor = expected_off + f_size
	}

	struct_align := std140_round_up(max_align, 16)
	return std140_round_up(std_cursor - base_offset, struct_align)
}

ubo_verify_std140_struct :: proc($T: typeid, allocator := context.allocator) -> UBO_Layout_Report {
	report := UBO_Layout_Report{
		ok        = true,
		odin_size = size_of(T),
		issues    = make([dynamic]UBO_Layout_Issue, allocator),
		allocator = allocator,
	}
	fields := make([dynamic]Odin_UBO_Field, allocator)
	defer {
		for f in fields {
			delete(f.path, allocator)
		}
		delete(fields)
	}
	report.std140_size = verify_std140_struct_fields(type_info_of(T), 0, "", &report, &fields, allocator)
	if report.odin_size < report.std140_size {
		append_ubo_issue(&report, .Block_Size_Mismatch, "", 0, 0, report.std140_size, report.odin_size)
	}
	return report
}

@(private="file")
normalize_gpu_ubo_member_name :: proc(member_name: string, block_name: string) -> string {
	s := member_name
	if len(block_name) > 0 && strings.has_prefix(s, block_name) && len(s) > len(block_name) && s[len(block_name)] == '.' {
		s = s[len(block_name) + 1:]
	}
	if strings.has_suffix(s, "[0]") {
		s = s[:len(s) - 3]
	}
	return s
}

command_verify_ubo_layout :: proc(
	ctx: ^Context,
	handle: Command_Handle,
	block_name: string,
	$T: typeid,
	allocator := context.allocator,
) -> UBO_Layout_Report {
	report := UBO_Layout_Report{
		ok        = true,
		odin_size = size_of(T),
		issues    = make([dynamic]UBO_Layout_Issue, allocator),
		allocator = allocator,
	}
	fields := make([dynamic]Odin_UBO_Field, allocator)
	defer {
		for f in fields {
			delete(f.path, allocator)
		}
		delete(fields)
	}

	report.std140_size = verify_std140_struct_fields(type_info_of(T), 0, "", &report, &fields, allocator)
	if report.odin_size < report.std140_size {
		append_ubo_issue(&report, .Block_Size_Mismatch, block_name, 0, 0, report.std140_size, report.odin_size)
	}

	if ctx == nil {
		append_ubo_issue(&report, .Invalid_Handle, block_name, 0, 0, 0, 0)
		return report
	}
	cmd, cmd_ok := pool_get(&ctx.commands, Handle(handle))
	if !cmd_ok {
		append_ubo_issue(&report, .Invalid_Handle, block_name, 0, 0, 0, 0)
		return report
	}
	prog_idx := cmd.program_idx
	if prog_idx < 0 || prog_idx >= len(ctx.programs) || !ctx.programs[prog_idx].alive || ctx.programs[prog_idx].gl_id == 0 {
		append_ubo_issue(&report, .Invalid_Handle, block_name, 0, 0, 0, 0)
		return report
	}

	block_idx := program_ubo_index(ctx, prog_idx, block_name)
	if block_idx < 0 {
		append_ubo_issue(&report, .Block_Not_Found, block_name, 0, 0, 0, 0)
		if effective_validation_mode(ctx) != .Off {
			msg := fmt.aprintf("UBO block '%s' not found in command '%s'", block_name, cmd.label, allocator = ctx.allocator)
			defer delete(msg, ctx.allocator)
			report_warning(ctx, .Shader, msg)
		}
		return report
	}

	gpu_sz := int(program_ubo_data_size(ctx, prog_idx, block_idx))
	report.gpu_block_size = gpu_sz
	if gpu_sz > 0 && report.odin_size < gpu_sz {
		append_ubo_issue(&report, .Block_Size_Mismatch, block_name, 0, 0, gpu_sz, report.odin_size)
	}

	if ctx.backend.get_active_ubo_members != nil {
		entry := &ctx.programs[prog_idx]
		members, m_ok := ctx.backend.get_active_ubo_members(&ctx.backend, entry.gl_id, u32(block_idx), allocator)
		if m_ok {
			defer {
				for m in members {
					delete(m.name, allocator)
				}
				delete(members, allocator)
			}
			report.gpu_members_found = len(members)
			for m in members {
				norm := normalize_gpu_ubo_member_name(m.name, block_name)
				for f in fields {
					if f.path == norm || f.path == m.name {
						if m.offset >= 0 && f.offset != int(m.offset) {
							append_ubo_issue(&report, .GPU_Member_Offset_Mismatch, f.path, int(m.offset), f.offset, 0, f.size)
						}
						if f.is_array && m.array_stride > 0 && f.elem_size != int(m.array_stride) {
							append_ubo_issue(&report, .Array_Element_Stride_Mismatch, f.path, f.offset, f.offset, int(m.array_stride), f.elem_size)
						}
						if f.is_matrix && m.matrix_stride > 0 && f.col_stride != int(m.matrix_stride) {
							append_ubo_issue(&report, .Matrix_Column_Stride_Mismatch, f.path, f.offset, f.offset, int(m.matrix_stride), f.col_stride)
						}
						break
					}
				}
			}
		}
	}

	if !report.ok && effective_validation_mode(ctx) != .Off {
		msg := fmt.aprintf("UBO layout mismatch for block '%s' (%d issue(s), odin=%dB, std140=%dB, gpu=%dB)", block_name, len(report.issues), report.odin_size, report.std140_size, report.gpu_block_size, allocator = ctx.allocator)
		defer delete(msg, ctx.allocator)
		report_warning(ctx, .Shader, msg)
	}

	return report
}

compute_pass_verify_ubo_layout :: proc(
	ctx: ^Context,
	pass: Compute_Pass,
	block_name: string,
	$T: typeid,
	allocator := context.allocator,
) -> UBO_Layout_Report {
	return command_verify_ubo_layout(ctx, pass.cmd, block_name, T, allocator)
}
