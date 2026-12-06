#+build !js
package oregl

import "core:os"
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
	ctx:             ^Context,
	poll_interval_s: f64,
	accum_s:         f64,
	base_dir:        string,
	includes:        [dynamic]Shader_Watch_Include,
	commands:        [dynamic]Shader_Watch_Command,
	tfs:             [dynamic]Shader_Watch_TF,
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

shader_watcher_watch_command :: proc(
	w: ^Shader_Watcher,
	cmd: Command_Handle,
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
		cmd = cmd,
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

shader_watcher_watch_compute_pass :: proc(w: ^Shader_Watcher, pass: Compute_Pass, frag_path: string) -> bool {
	return shader_watcher_watch_command(w, pass.cmd, "", frag_path)
}

shader_watcher_watch_scatter_pass :: proc(
	w: ^Shader_Watcher,
	pass: Scatter_Pass,
	vert_path: string,
	frag_path: string = "",
) -> bool {
	return shader_watcher_watch_command(w, pass.cmd, vert_path, frag_path)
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
		} else {
			failed += 1
		}
		delete(data, alloc)
	}

	if includes_changed {
		r_inc, f_inc := shader_reload_all_using_includes(ctx)
		reloaded += r_inc
		failed += f_inc
		for &wt in w.tfs {
			if wt.tf == nil || !wt.tf.has_program {
				continue
			}
			if !strings.contains(wt.tf.vert_src, "#include") {
				continue
			}
			if tf_ping_pong_reload_shader(ctx, wt.tf) {
				reloaded += 1
			} else {
				failed += 1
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
		if command_reload_shader(ctx, wc.cmd, v_str, f_str) {
			reloaded += 1
		} else {
			failed += 1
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
		} else {
			failed += 1
		}
		delete(d, alloc)
	}

	return reloaded, failed
}
