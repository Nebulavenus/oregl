#+build js
package oregl

Shader_Watcher :: struct {
	ctx:             ^Context,
	poll_interval_s: f64,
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

shader_watcher_poll :: proc(w: ^Shader_Watcher, dt: f64) -> (reloaded: int, failed: int) {
	return 0, 0
}
