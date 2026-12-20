package shdc

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

@(private="package")
discover_shader_dirs_rec :: proc(dir: string, out: ^[dynamic]string, allocator: runtime.Allocator) {
	infos, err := os.read_all_directory_by_path(dir, allocator)
	if err != nil {
		return
	}
	defer os.file_info_slice_delete(infos, allocator)

	slice.sort_by(infos, proc(a, b: os.File_Info) -> bool {
		return a.name < b.name
	})

	for fi in infos {
		if fi.type != .Directory {
			continue
		}
		if strings.has_prefix(fi.name, ".") || fi.name == "build" || fi.name == "ref" || fi.name == "node_modules" {
			continue
		}
		if fi.name == "shaders" {
			mpath, _ := filepath.join({fi.fullpath, "shaders.json"}, allocator)
			exists := os.exists(mpath)
			delete(mpath, allocator)
			if exists {
				append(out, clone_forward_slashes(fi.fullpath, allocator))
				continue
			}
		}
		discover_shader_dirs_rec(fi.fullpath, out, allocator)
	}
}

@(private="file")
normalize_rel_dir :: proc(dir: string, allocator: runtime.Allocator) -> string {
	cwd, err := os.get_working_directory(allocator)
	if err != nil {
		return clone_forward_slashes(dir, allocator)
	}
	defer delete(cwd, allocator)
	if rel, rerr := filepath.rel(cwd, dir, allocator); rerr == .None {
		res := clone_forward_slashes(rel, allocator)
		delete(rel, allocator)
		return res
	}
	return clone_forward_slashes(dir, allocator)
}

@(private="package")
same_text_ignoring_crlf :: proc(a, b: string) -> bool {
	ia, ib := 0, 0
	for {
		for ia < len(a) && a[ia] == '\r' && ia + 1 < len(a) && a[ia + 1] == '\n' {
			ia += 1
		}
		for ib < len(b) && b[ib] == '\r' && ib + 1 < len(b) && b[ib + 1] == '\n' {
			ib += 1
		}
		if ia >= len(a) || ib >= len(b) {
			return ia >= len(a) && ib >= len(b)
		}
		if a[ia] != b[ib] {
			return false
		}
		ia += 1
		ib += 1
	}
}

@(private="file")
process_shader_dir :: proc(
	shader_dir: string,
	pkg_override: string,
	out_override: string,
	oregl_override: string,
	check_only: bool,
	allocator: runtime.Allocator,
) -> bool {
	norm_dir := normalize_rel_dir(shader_dir, allocator)
	defer delete(norm_dir, allocator)

	mod, err_msg, ok := load_shader_module(norm_dir, pkg_override, out_override, oregl_override, allocator)
	if !ok {
		fmt.eprintfln("shdc error (%s): %s", norm_dir, err_msg)
		delete(err_msg, allocator)
		return false
	}
	defer shader_module_destroy(&mod, allocator)

	generated := generate_odin_code(&mod, allocator)
	defer delete(generated, allocator)

	existing_matches := false
	if cur, rerr := os.read_entire_file_from_path(mod.out_path, allocator); rerr == nil {
		existing_matches = same_text_ignoring_crlf(string(cur), generated)
		delete(cur, allocator)
	}

	if check_only {
		if !existing_matches {
			fmt.eprintfln("shdc check failed: %s is out of date (re-run oregl_shdc)", mod.out_path)
			return false
		}
		fmt.printfln("shdc check ok: %s (%d shaders, %d structs/UBOs, %d programs)",
			mod.out_path, len(mod.includes) + len(mod.verts) + len(mod.frags), len(mod.layouts), len(mod.programs))
		return true
	}

	if existing_matches {
		fmt.printfln("shdc up-to-date: %s (%d shaders, %d structs/UBOs, %d programs)",
			mod.out_path, len(mod.includes) + len(mod.verts) + len(mod.frags), len(mod.layouts), len(mod.programs))
		return true
	}

	if werr := os.write_entire_file_from_string(mod.out_path, generated); werr != nil {
		fmt.eprintfln("shdc error: failed to write %s: %v", mod.out_path, werr)
		return false
	}
	fmt.printfln("shdc generated: %s (%d shaders, %d structs/UBOs, %d programs)",
		mod.out_path, len(mod.includes) + len(mod.verts) + len(mod.frags), len(mod.layouts), len(mod.programs))
	return true
}

@(private="file")
print_usage :: proc() {
	fmt.println("usage: oregl_shdc [-all | -root <dir> | -dir <shaders_dir>] [-out <file.odin>] [-pkg <pkg>] [-oregl <import>] [-check] [-help]")
	fmt.println("")
	fmt.println("options:")
	fmt.println("  -all            Scan for */shaders/shaders.json (examples/ if present, else '.')")
	fmt.println("  -root <dir>     Root directory to scan recursively for shaders/shaders.json")
	fmt.println("  -dir <dir>      Process a specific shader directory (repeatable)")
	fmt.println("  -out <file>     Override output Odin file path")
	fmt.println("  -pkg <name>     Override generated Odin package name")
	fmt.println("  -oregl <import> Override oregl import path (e.g. shared:oregl/oregl)")
	fmt.println("  -check          Verify generated files are up to date without writing")
	fmt.println("  -help, -h       Print this help message and exit")
}

main :: proc() {
	alloc := context.allocator
	args := os.args[1:]

	dirs := make([dynamic]string, alloc)
	defer {
		for d in dirs {
			delete(d, alloc)
		}
		delete(dirs)
	}

	root_dir := ""
	pkg_override := ""
	out_override := ""
	oregl_override := ""
	scan_all := false
	check_only := false

	i := 0
	for i < len(args) {
		a := args[i]
		if a == "-help" || a == "--help" || a == "-h" {
			print_usage()
			return
		} else if a == "-all" || a == "--all" {
			scan_all = true
			i += 1
		} else if a == "-check" || a == "--check" {
			check_only = true
			i += 1
		} else if (a == "-root" || a == "--root") && i + 1 < len(args) {
			root_dir = args[i + 1]
			i += 2
		} else if (a == "-dir" || a == "--dir") && i + 1 < len(args) {
			append(&dirs, strings.clone(args[i + 1], alloc))
			i += 2
		} else if (a == "-out" || a == "--out") && i + 1 < len(args) {
			out_override = args[i + 1]
			i += 2
		} else if (a == "-pkg" || a == "--pkg") && i + 1 < len(args) {
			pkg_override = args[i + 1]
			i += 2
		} else if (a == "-oregl" || a == "--oregl") && i + 1 < len(args) {
			oregl_override = args[i + 1]
			i += 2
		} else {
			fmt.eprintfln("unknown or incomplete argument: %s", a)
			print_usage()
			os.exit(1)
		}
	}

	if scan_all || len(dirs) == 0 {
		if len(root_dir) > 0 {
			discover_shader_dirs_rec(root_dir, &dirs, alloc)
		} else if os.exists("examples") {
			discover_shader_dirs_rec("examples", &dirs, alloc)
		} else {
			discover_shader_dirs_rec(".", &dirs, alloc)
		}
	}

	if len(dirs) == 0 {
		fmt.println("shdc: no shader directories found")
		return
	}

	all_ok := true
	for d in dirs {
		if !process_shader_dir(d, pkg_override, out_override, oregl_override, check_only, alloc) {
			all_ok = false
		}
	}
	if !all_ok {
		os.exit(1)
	}
}
