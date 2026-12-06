#+build !js
package oregl

import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

Shader_Watch_Include :: struct {
	name:     string,
	path:     string,
	mtime:    time.Time,
	has_stat: bool,
}

Shader_Watch_Command :: struct {
	cmd:        Command_Handle,
	kind:       Shader_Reload_Kind,
	vert_path:  string,
	frag_path:  string,
	vert_mtime: time.Time,
	frag_mtime: time.Time,
	has_vert:   bool,
	has_frag:   bool,
}

Shader_Watch_TF :: struct {
	tf:         ^TF_Ping_Pong,
	vert_path:  string,
	vert_mtime: time.Time,
	has_vert:   bool,
}

Shader_Watcher :: struct {
	ctx:                 ^Context,
	poll_interval_s:     f64,
	accum_s:             f64,
	base_dir:            string,
	on_reload:           Shader_Reload_Callback,
	on_reload_user_data: rawptr,
	includes:            [dynamic]Shader_Watch_Include,
	commands:            [dynamic]Shader_Watch_Command,
	tfs:                 [dynamic]Shader_Watch_TF,
}

shader_watcher_init :: proc(ctx: ^Context, poll_interval_s: f64 = 0.25) -> Shader_Watcher {
	if ctx == nil {
		return {}
	}
	interval := poll_interval_s > 0 ? poll_interval_s : 0.25
	return Shader_Watcher{
		ctx             = ctx,
		poll_interval_s = interval,
		includes        = make([dynamic]Shader_Watch_Include, ctx.allocator),
		commands        = make([dynamic]Shader_Watch_Command, ctx.allocator),
		tfs             = make([dynamic]Shader_Watch_TF, ctx.allocator),
	}
}

shader_watcher_destroy :: proc(w: ^Shader_Watcher) {
	if w == nil || w.ctx == nil {
		return
	}
	alloc := w.ctx.allocator
	for inc in w.includes {
		if len(inc.name) > 0 {
			delete(inc.name, alloc)
		}
		if len(inc.path) > 0 {
			delete(inc.path, alloc)
		}
	}
	delete(w.includes)

	for wc in w.commands {
		if len(wc.vert_path) > 0 {
			delete(wc.vert_path, alloc)
		}
		if len(wc.frag_path) > 0 {
			delete(wc.frag_path, alloc)
		}
	}
	delete(w.commands)

	for wt in w.tfs {
		if len(wt.vert_path) > 0 {
			delete(wt.vert_path, alloc)
		}
	}
	delete(w.tfs)

	if len(w.base_dir) > 0 {
		delete(w.base_dir, alloc)
	}

	w^ = {}
}

shader_watcher_set_base_dir :: proc(w: ^Shader_Watcher, base_dir: string) {
	if w == nil || w.ctx == nil {
		return
	}
	if len(w.base_dir) > 0 {
		delete(w.base_dir, w.ctx.allocator)
		w.base_dir = ""
	}
	if len(base_dir) > 0 {
		w.base_dir = strings.clone(base_dir, w.ctx.allocator)
	}
}

shader_watcher_set_callback :: proc(w: ^Shader_Watcher, cb: Shader_Reload_Callback, user_data: rawptr = nil) {
	if w == nil {
		return
	}
	w.on_reload = cb
	w.on_reload_user_data = user_data
}

@(private="file")
shader_watcher_emit :: proc(w: ^Shader_Watcher, ev: Shader_Reload_Event) {
	if w != nil && w.on_reload != nil {
		w.on_reload(ev, w.on_reload_user_data)
	}
}

@(private="file")
shader_watcher_command_meta :: proc(w: ^Shader_Watcher, cmd: Command_Handle) -> (kind: Shader_Reload_Kind, path: string, label: string) {
	kind = .Command
	if w != nil && w.ctx != nil {
		if res, ok := pool_get(&w.ctx.commands, Handle(cmd)); ok {
			label = res.label
		}
		for wc in w.commands {
			if wc.cmd == cmd {
				kind = wc.kind
				path = len(wc.frag_path) > 0 ? wc.frag_path : wc.vert_path
				break
			}
		}
	}
	return kind, path, label
}

@(private="file")
shader_watcher_resolve_path :: proc(w: ^Shader_Watcher, path: string) -> string {
	alloc := w.ctx.allocator
	if len(w.base_dir) == 0 || len(path) == 0 {
		return strings.clone(path, alloc)
	}
	if path[0] == '/' || path[0] == '\\' || (len(path) >= 2 && path[1] == ':') {
		return strings.clone(path, alloc)
	}
	base := strings.trim_right(w.base_dir, "/\\")
	rel := strings.trim_left(path, "/\\")
	if len(base) == 0 {
		return strings.clone(rel, alloc)
	}
	return strings.concatenate({base, "/", rel}, alloc)
}

shader_watcher_watch_include :: proc(w: ^Shader_Watcher, name, path: string) -> bool {
	if w == nil || w.ctx == nil || len(name) == 0 || len(path) == 0 {
		return false
	}
	full_path := shader_watcher_resolve_path(w, path)
	mt, err := os.modification_time_by_path(full_path)
	append(&w.includes, Shader_Watch_Include{
		name     = strings.clone(name, w.ctx.allocator),
		path     = full_path,
		mtime    = mt,
		has_stat = err == nil,
	})
	return true
}

@(private="file")
shader_watcher_watch_command_kind :: proc(
	w: ^Shader_Watcher,
	cmd: Command_Handle,
	kind: Shader_Reload_Kind,
	vert_path: string = "",
	frag_path: string = "",
) -> bool {
	if w == nil || w.ctx == nil || !command_is_valid(w.ctx, cmd) {
		return false
	}
	if len(vert_path) == 0 && len(frag_path) == 0 {
		return false
	}
	entry := Shader_Watch_Command{
		cmd  = cmd,
		kind = kind,
	}
	if len(vert_path) > 0 {
		entry.vert_path = shader_watcher_resolve_path(w, vert_path)
		mt, err := os.modification_time_by_path(entry.vert_path)
		entry.vert_mtime = mt
		entry.has_vert = err == nil
	}
	if len(frag_path) > 0 {
		entry.frag_path = shader_watcher_resolve_path(w, frag_path)
		mt, err := os.modification_time_by_path(entry.frag_path)
		entry.frag_mtime = mt
		entry.has_frag = err == nil
	}
	append(&w.commands, entry)
	return true
}

shader_watcher_watch_command :: proc(
	w: ^Shader_Watcher,
	cmd: Command_Handle,
	vert_path: string = "",
	frag_path: string = "",
) -> bool {
	return shader_watcher_watch_command_kind(w, cmd, .Command, vert_path, frag_path)
}

shader_watcher_watch_compute_pass :: proc(w: ^Shader_Watcher, pass: Compute_Pass, frag_path: string) -> bool {
	return shader_watcher_watch_command_kind(w, pass.cmd, .Compute_Pass, "", frag_path)
}

shader_watcher_watch_scatter_pass :: proc(
	w: ^Shader_Watcher,
	pass: Scatter_Pass,
	vert_path: string,
	frag_path: string = "",
) -> bool {
	return shader_watcher_watch_command_kind(w, pass.cmd, .Scatter_Pass, vert_path, frag_path)
}

shader_watcher_watch_tf :: proc(w: ^Shader_Watcher, tf: ^TF_Ping_Pong, vert_path: string) -> bool {
	if w == nil || w.ctx == nil || tf == nil || !tf.has_program || len(vert_path) == 0 {
		return false
	}
	full_path := shader_watcher_resolve_path(w, vert_path)
	mt, err := os.modification_time_by_path(full_path)
	append(&w.tfs, Shader_Watch_TF{
		tf         = tf,
		vert_path  = full_path,
		vert_mtime = mt,
		has_vert   = err == nil,
	})
	return true
}

shader_watcher_watch_batch :: proc(w: ^Shader_Watcher, entries: []Shader_Watch_Entry) -> int {
	if w == nil || w.ctx == nil {
		return 0
	}
	watched := 0
	for e in entries {
		ok := false
		if len(e.include_name) > 0 {
			inc_path := len(e.path) > 0 ? e.path : (len(e.frag_path) > 0 ? e.frag_path : e.vert_path)
			ok = shader_watcher_watch_include(w, e.include_name, inc_path)
		} else if e.tf != nil {
			tf_path := len(e.vert_path) > 0 ? e.vert_path : e.path
			ok = shader_watcher_watch_tf(w, e.tf, tf_path)
		} else if e.compute_pass.cmd.id != 0 {
			cp_path := len(e.frag_path) > 0 ? e.frag_path : e.path
			ok = shader_watcher_watch_compute_pass(w, e.compute_pass, cp_path)
		} else if e.scatter_pass.cmd.id != 0 {
			ok = shader_watcher_watch_scatter_pass(w, e.scatter_pass, e.vert_path, e.frag_path)
		} else if e.command.id != 0 {
			ok = shader_watcher_watch_command(w, e.command, e.vert_path, e.frag_path)
		}
		if ok {
			watched += 1
		}
	}
	return watched
}

shader_watcher_watch_includes_dir :: proc(
	w: ^Shader_Watcher,
	dir: string = "",
	ext: string = ".glsl",
	register_now: bool = false,
) -> int {
	if w == nil || w.ctx == nil {
		return 0
	}
	alloc := w.ctx.allocator
	target_dir: string
	if len(dir) == 0 {
		if len(w.base_dir) == 0 {
			return 0
		}
		target_dir = strings.clone(w.base_dir, alloc)
	} else {
		target_dir = shader_watcher_resolve_path(w, dir)
	}
	defer delete(target_dir, alloc)

	infos, err := os.read_all_directory_by_path(target_dir, alloc)
	if err != nil {
		return 0
	}
	defer os.file_info_slice_delete(infos, alloc)

	slice.sort_by(infos, proc(a, b: os.File_Info) -> bool {
		return a.name < b.name
	})

	watched := 0
	for fi in infos {
		if fi.type != .Regular {
			continue
		}
		if len(ext) > 0 && !strings.has_suffix(fi.name, ext) {
			continue
		}
		if register_now {
			data, rerr := os.read_entire_file_from_path(fi.fullpath, alloc)
			if rerr == nil {
				_ = shader_register_include(w.ctx, fi.name, string(data))
				delete(data, alloc)
			}
		}
		if shader_watcher_watch_include(w, fi.name, fi.fullpath) {
			watched += 1
		}
	}
	return watched
}

shader_watcher_poll :: proc(w: ^Shader_Watcher, dt: f64) -> (reloaded: int, failed: int) {
	if w == nil || w.ctx == nil || w.ctx.context_lost {
		return 0, 0
	}
	if dt > 0 {
		w.accum_s += dt
	}
	if w.accum_s < w.poll_interval_s {
		return 0, 0
	}
	w.accum_s = 0

	ctx := w.ctx
	alloc := ctx.allocator
	includes_changed := false

	for &inc in w.includes {
		mt, err := os.modification_time_by_path(inc.path)
		if err != nil {
			continue
		}
		if !inc.has_stat {
			inc.mtime = mt
			inc.has_stat = true
			continue
		}
		if mt == inc.mtime {
			continue
		}
		data, rerr := os.read_entire_file_from_path(inc.path, alloc)
		if rerr != nil {
			continue
		}
		if len(data) == 0 {
			delete(data, alloc)
			continue
		}
		inc.mtime = mt
		if shader_register_include(ctx, inc.name, string(data)) {
			includes_changed = true
			shader_watcher_emit(w, Shader_Reload_Event{
				kind = .Include,
				name = inc.name,
				path = inc.path,
				ok   = true,
			})
		} else {
			failed += 1
			shader_watcher_emit(w, Shader_Reload_Event{
				kind  = .Include,
				name  = inc.name,
				path  = inc.path,
				ok    = false,
				error = ctx.last_error,
			})
		}
		delete(data, alloc)
	}

	if includes_changed {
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
			ev_kind, ev_path, ev_label := shader_watcher_command_meta(w, h)
			if command_reload_shader(ctx, h) {
				reloaded += 1
				shader_watcher_emit(w, Shader_Reload_Event{
					kind  = ev_kind,
					path  = ev_path,
					label = ev_label,
					ok    = true,
				})
			} else {
				failed += 1
				shader_watcher_emit(w, Shader_Reload_Event{
					kind  = ev_kind,
					path  = ev_path,
					label = ev_label,
					ok    = false,
					error = ctx.last_error,
				})
			}
		}
		for &wt in w.tfs {
			if wt.tf == nil || !wt.tf.has_program {
				continue
			}
			if !strings.contains(wt.tf.vert_src, "#include") {
				continue
			}
			if tf_ping_pong_reload_shader(ctx, wt.tf) {
				reloaded += 1
				shader_watcher_emit(w, Shader_Reload_Event{
					kind  = .Transform_Feedback,
					path  = wt.vert_path,
					label = wt.tf.label,
					ok    = true,
				})
			} else {
				failed += 1
				shader_watcher_emit(w, Shader_Reload_Event{
					kind  = .Transform_Feedback,
					path  = wt.vert_path,
					label = wt.tf.label,
					ok    = false,
					error = ctx.last_error,
				})
			}
		}
	}

	for &wc in w.commands {
		if !command_is_valid(ctx, wc.cmd) {
			continue
		}
		vert_changed := false
		frag_changed := false
		new_vert_mt := wc.vert_mtime
		new_frag_mt := wc.frag_mtime

		if len(wc.vert_path) > 0 {
			mt, err := os.modification_time_by_path(wc.vert_path)
			if err == nil {
				if !wc.has_vert {
					wc.vert_mtime = mt
					wc.has_vert = true
				} else if mt != wc.vert_mtime {
					vert_changed = true
					new_vert_mt = mt
				}
			}
		}
		if len(wc.frag_path) > 0 {
			mt, err := os.modification_time_by_path(wc.frag_path)
			if err == nil {
				if !wc.has_frag {
					wc.frag_mtime = mt
					wc.has_frag = true
				} else if mt != wc.frag_mtime {
					frag_changed = true
					new_frag_mt = mt
				}
			}
		}

		if !vert_changed && !frag_changed {
			continue
		}

		v_bytes: []byte
		f_bytes: []byte
		read_ok := true
		if vert_changed {
			d, rerr := os.read_entire_file_from_path(wc.vert_path, alloc)
			if rerr != nil || len(d) == 0 {
				if rerr == nil {
					delete(d, alloc)
				}
				read_ok = false
			} else {
				v_bytes = d
			}
		}
		if read_ok && frag_changed {
			d, rerr := os.read_entire_file_from_path(wc.frag_path, alloc)
			if rerr != nil || len(d) == 0 {
				if rerr == nil {
					delete(d, alloc)
				}
				read_ok = false
			} else {
				f_bytes = d
			}
		}
		if !read_ok {
			if len(v_bytes) > 0 {
				delete(v_bytes, alloc)
			}
			if len(f_bytes) > 0 {
				delete(f_bytes, alloc)
			}
			continue
		}

		if vert_changed {
			wc.vert_mtime = new_vert_mt
		}
		if frag_changed {
			wc.frag_mtime = new_frag_mt
		}

		v_str := vert_changed ? string(v_bytes) : ""
		f_str := frag_changed ? string(f_bytes) : ""
		ev_path := frag_changed ? wc.frag_path : wc.vert_path
		ev_label := ""
		if res, ok := pool_get(&ctx.commands, Handle(wc.cmd)); ok {
			ev_label = res.label
		}
		if command_reload_shader(ctx, wc.cmd, v_str, f_str) {
			reloaded += 1
			shader_watcher_emit(w, Shader_Reload_Event{
				kind  = wc.kind,
				path  = ev_path,
				label = ev_label,
				ok    = true,
			})
		} else {
			failed += 1
			shader_watcher_emit(w, Shader_Reload_Event{
				kind  = wc.kind,
				path  = ev_path,
				label = ev_label,
				ok    = false,
				error = ctx.last_error,
			})
		}
		if len(v_bytes) > 0 {
			delete(v_bytes, alloc)
		}
		if len(f_bytes) > 0 {
			delete(f_bytes, alloc)
		}
	}

	for &wt in w.tfs {
		if wt.tf == nil || !wt.tf.has_program || len(wt.vert_path) == 0 {
			continue
		}
		mt, err := os.modification_time_by_path(wt.vert_path)
		if err != nil {
			continue
		}
		if !wt.has_vert {
			wt.vert_mtime = mt
			wt.has_vert = true
			continue
		}
		if mt == wt.vert_mtime {
			continue
		}
		d, rerr := os.read_entire_file_from_path(wt.vert_path, alloc)
		if rerr != nil {
			continue
		}
		if len(d) == 0 {
			delete(d, alloc)
			continue
		}
		wt.vert_mtime = mt
		if tf_ping_pong_reload_shader(ctx, wt.tf, string(d)) {
			reloaded += 1
			shader_watcher_emit(w, Shader_Reload_Event{
				kind  = .Transform_Feedback,
				path  = wt.vert_path,
				label = wt.tf.label,
				ok    = true,
			})
		} else {
			failed += 1
			shader_watcher_emit(w, Shader_Reload_Event{
				kind  = .Transform_Feedback,
				path  = wt.vert_path,
				label = wt.tf.label,
				ok    = false,
				error = ctx.last_error,
			})
		}
		delete(d, alloc)
	}

	return reloaded, failed
}
