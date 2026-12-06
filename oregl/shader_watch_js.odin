#+build js
package oregl

Shader_Watcher :: struct {
	ctx:                 ^Context,
	poll_interval_s:     f64,
	on_reload:           Shader_Reload_Callback,
	on_reload_user_data: rawptr,
}

shader_watcher_init :: proc(ctx: ^Context, poll_interval_s: f64 = 0.25) -> Shader_Watcher {
	return Shader_Watcher{
		ctx             = ctx,
		poll_interval_s = poll_interval_s > 0 ? poll_interval_s : 0.25,
	}
}

shader_watcher_destroy :: proc(w: ^Shader_Watcher) {
	if w != nil {
		w^ = {}
	}
}

shader_watcher_set_base_dir :: proc(w: ^Shader_Watcher, base_dir: string) {
}

shader_watcher_set_callback :: proc(w: ^Shader_Watcher, cb: Shader_Reload_Callback, user_data: rawptr = nil) {
	if w != nil {
		w.on_reload = cb
		w.on_reload_user_data = user_data
	}
}

shader_watcher_watch_include :: proc(w: ^Shader_Watcher, name, path: string) -> bool {
	return w != nil && w.ctx != nil && len(name) > 0 && len(path) > 0
}

shader_watcher_watch_command :: proc(
	w: ^Shader_Watcher,
	cmd: Command_Handle,
	vert_path: string = "",
	frag_path: string = "",
) -> bool {
	return w != nil && w.ctx != nil && command_is_valid(w.ctx, cmd) && (len(vert_path) > 0 || len(frag_path) > 0)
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
	return w != nil && w.ctx != nil && tf != nil && tf.has_program && len(vert_path) > 0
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
	return 0
}

shader_watcher_poll :: proc(w: ^Shader_Watcher, dt: f64) -> (reloaded: int, failed: int) {
	return 0, 0
}
