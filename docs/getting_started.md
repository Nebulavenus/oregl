# Getting Started with `oregl`

This tutorial walks through structuring a cross-platform `oregl` app that compiles unchanged for **WebGL2 (`js_wasm32`)** and **Desktop OpenGL 3.3 Core (SDL3)**, from context creation to indexed meshes, textures, UBOs, and context-loss recovery.

---

## 1. Integrating `oregl` into Your Project

`oregl` is **versionless** and targets **latest Odin**. It has zero windowing-library dependency — on `!js` it only imports `vendor:OpenGL`, and on `js_wasm32` it only imports `vendor:wasm/WebGL`.

Choose whichever layout fits your project:

- **Odin `shared:` collection (simplest):**
  ```bash
  git clone https://github.com/Nebulavenus/oregl.git "$(odin root)/shared/oregl"
  ```
  ```odin
  import oregl "shared:oregl/oregl"
  ```
- **Custom `-collection` flag:**
  ```bash
  odin build my_app -collection:oregl=path/to/oregl
  ```
  ```odin
  import oregl "oregl:oregl"
  ```
- **Git submodule / vendoring:**
  ```bash
  git submodule add https://github.com/Nebulavenus/oregl.git vendor/oregl
  ```
  ```odin
  import oregl "vendor/oregl/oregl"
  ```

For a runnable copy-paste starter, see [`examples/minimal`](../examples/minimal) (`app.odin`), [`examples/minimal_native`](../examples/minimal_native), and [`examples/minimal_wasm`](../examples/minimal_wasm).

### Recommended App Layout

Keep all rendering logic in a target-agnostic package, with thin platform entrypoints:

```
my_app/
├── app/                # Platform-agnostic rendering using `oregl`
│   └── app.odin
├── native/             # #+build !js — SDL3 / GLFW window + OpenGL 3.3 Core loader
│   └── main.odin
└── wasm/               # #+build js  — WebGL2 canvas init + exported frame_step()
    ├── main.odin
    └── index.html
```

---

## 2. Bootstrapping Each Target

`Init_Options.backend` defaults to `.Auto` — it resolves automatically to `.WebGL2` on `js_wasm32` and `.OpenGL` on desktop targets.

### Desktop Native (`vendor:sdl3` + `vendor:OpenGL`)

`oregl` does not own your window or event loop. Create an OpenGL 3.3 Core context, load GL function pointers via `gl.load_up_to`, then call `oregl.init`:

```odin
#+build !js
package main

import "core:fmt"
import "core:mem"
import gl "vendor:OpenGL"
import sdl "vendor:sdl3"
import "../oregl"
import "../app"

main :: proc() {
    track: mem.Tracking_Allocator
    mem.tracking_allocator_init(&track, context.allocator)
    defer mem.tracking_allocator_destroy(&track)
    context.allocator = mem.tracking_allocator(&track)

    if !sdl.Init({.VIDEO}) { return }
    defer sdl.Quit()

    sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3)
    sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 3)
    sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, i32(sdl.GLProfileFlag.CORE))
    sdl.GL_SetAttribute(.DOUBLEBUFFER, 1)
    sdl.GL_SetAttribute(.DEPTH_SIZE, 24)

    win := sdl.CreateWindow("oregl app", 960, 640, {.OPENGL, .RESIZABLE})
    if win == nil { return }
    defer sdl.DestroyWindow(win)

    gl_ctx := sdl.GL_CreateContext(win)
    if gl_ctx == nil { return }
    defer sdl.GL_DestroyContext(gl_ctx)

    sdl.GL_SetSwapInterval(1)
    gl.load_up_to(3, 3, sdl.gl_set_proc_address)

    w, h: i32
    sdl.GetWindowSizeInPixels(win, &w, &h)

    ctx, ok := oregl.init(oregl.Init_Options{
        width   = w,
        height  = h,
        profile = true,
    })
    if !ok { return }
    defer oregl.destroy(ctx)

    state, aok := app.init(ctx)
    if !aok {
        fmt.eprintln("app.init failed:", ctx.last_error)
        return
    }
    defer app.destroy(&state)

    running := true
    last_ticks := sdl.GetTicksNS()
    for running {
        ev: sdl.Event
        for sdl.PollEvent(&ev) {
            #partial switch ev.type {
            case .QUIT:
                running = false
            case .WINDOW_PIXEL_SIZE_CHANGED:
                sdl.GetWindowSizeInPixels(win, &w, &h)
                oregl.resize(ctx, w, h)
                app.resize(&state, w, h)
            }
        }
        now := sdl.GetTicksNS()
        dt := f64(now - last_ticks) / 1e9
        last_ticks = now

        app.frame(&state, dt)
        sdl.GL_SwapWindow(win)
    }
}
```

### Alternative Desktop Native Loader (`vendor:glfw` + `vendor:OpenGL`)

Because `oregl` only expects a current OpenGL 3.3 Core context loaded with `vendor:OpenGL`, GLFW (or any other window library) works identically:

```odin
import gl "vendor:OpenGL"
import "vendor:glfw"
import oregl "shared:oregl/oregl"

glfw.WindowHint(glfw.CONTEXT_VERSION_MAJOR, 3)
glfw.WindowHint(glfw.CONTEXT_VERSION_MINOR, 3)
glfw.WindowHint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)
win := glfw.CreateWindow(960, 640, "oregl app", nil, nil)
glfw.MakeContextCurrent(win)
gl.load_up_to(3, 3, glfw.gl_set_proc_address)
w, h := glfw.GetFramebufferSize(win)
ctx, ok := oregl.init(oregl.Init_Options{width = w, height = h})
```

### WebAssembly (`js_wasm32` + WebGL2)

On WebGL2, pass the HTML `<canvas id="...">` to `oregl.init` and export a `frame_step` function driven by `requestAnimationFrame`:

```odin
#+build js
package main

import "base:runtime"
import "core:fmt"
import "../oregl"
import "../app"

g_ctx: ^oregl.Context
g_app: app.State
g_ready: bool

main :: proc() {
    ctx, ok := oregl.init(oregl.Init_Options{
        canvas_id = "oregl-canvas",
        antialias = true,
        depth     = true,
        alpha     = false,
        profile   = true,
    })
    if !ok {
        fmt.eprintln("oregl WebGL2 init failed")
        return
    }
    g_ctx = ctx

    state, aok := app.init(ctx)
    if !aok {
        fmt.eprintln("app.init failed:", ctx.last_error)
        return
    }
    g_app = state
    g_ready = true
}

@(export)
frame_step :: proc "contextless" (dt: f64) -> bool {
    context = runtime.default_context()
    if !g_ready { return false }
    app.frame(&g_app, dt)
    return true
}

@(export)
on_resize :: proc "contextless" (w, h: i32) {
    context = runtime.default_context()
    if !g_ready { return }
    oregl.resize(g_ctx, w, h)
    app.resize(&g_app, w, h)
}

@(export)
on_context_lost :: proc "contextless" () {
    context = runtime.default_context()
    if g_ctx != nil { oregl.notify_context_lost(g_ctx) }
}

@(export)
on_context_restored :: proc "contextless" () {
    context = runtime.default_context()
    if g_ctx != nil { oregl.notify_context_restored(g_ctx) }
}
```

### Minimal Standalone `index.html`

> **Important (`odin.js` double-`rAF` trap)**: `odin.runWasm(...)` automatically starts its own `requestAnimationFrame` loop whenever your WASM module exports `step` (and calls `exports._end()`, tearing down Odin's runtime, when `step` is absent). Combining `odin.runWasm` + `@(export) step` with a manual JS `requestAnimationFrame` loop runs your game loop **twice per vsync** (2× speed and half FPS). When driving `requestAnimationFrame` manually (as below and in [`examples/wasm/index.html`](../examples/wasm/index.html)), export a non-`step` symbol such as `frame_step` and instantiate via `odin.setupDefaultImports` + `ex._start()`:

```html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>oregl WebGL2 App</title>
  <style>html,body,canvas{margin:0;width:100vw;height:100vh;display:block;overflow:hidden;}</style>
</head>
<body>
  <canvas id="oregl-canvas"></canvas>
  <script src="odin.js"></script>
  <script>
    (async () => {
      const canvas = document.getElementById("oregl-canvas");
      const syncSize = () => {
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        const w = Math.max(1, Math.floor(window.innerWidth * dpr));
        const h = Math.max(1, Math.floor(window.innerHeight * dpr));
        if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; return true; }
        return false;
      };
      syncSize();
      const mem = new odin.WasmMemoryInterface();
      mem.setIntSize(4);
      const imports = odin.setupDefaultImports(mem, null, mem.memory);
      const resp = await fetch("app.wasm", { cache: "no-store" });
      const wasm = await WebAssembly.instantiate(await resp.arrayBuffer(), imports);
      const ex = wasm.instance.exports;
      mem.setExports(ex);
      if (ex.memory) mem.setMemory(ex.memory);
      if (ex._start) ex._start();
      canvas.addEventListener("webglcontextlost", (e) => { e.preventDefault(); ex.on_context_lost?.(); });
      canvas.addEventListener("webglcontextrestored", () => ex.on_context_restored?.());
      let last = null;
      document.addEventListener("visibilitychange", () => { if (document.hidden) last = null; });
      const loop = (now) => {
        const dt = (last !== null && now >= last) ? Math.min(0.1, (now - last) * 0.001) : 0;
        last = now;
        if (syncSize()) ex.on_resize?.(canvas.width, canvas.height);
        ex.frame_step?.(dt);
        requestAnimationFrame(loop);
      };
      requestAnimationFrame(loop);
    })();
  </script>
</body>
</html>
```

### Building & Running (CLI Commands)

```bash
# 1. Desktop Native (Windows / Linux / macOS)
odin build native -out:build/app.exe -debug      # Debug build (Validation_Mode.Default -> .Assert + Desktop KHR_debug)
odin build native -out:build/app.exe -o:speed    # Optimized release build (Validation_Mode.Default -> .Strict)

# On Windows, copy SDL3.dll next to the executable (from `$(odin root)/vendor/sdl3/SDL3.dll`).
# Tip: In this repository, run `.\build.ps1 run-wasm -Demo showcase` to explore an 11-scene interactive showcase of every oregl feature.

# 2. WebAssembly (WebGL2)
odin build wasm -target:js_wasm32 -out:build/web/app.wasm -o:speed

# Stage index.html and odin.js into build/web/:
# - Copy `$(odin root)/core/sys/wasm/js/odin.js` directly (latest Odin includes WebGL2 PBO/sync/query support).

# 3. Serve over HTTP (browsers block WebAssembly streaming over file://).
#    In this repo, use `.\build.ps1 serve -Demo minimal` (or `pwsh ./build.ps1 serve -Demo minimal`
#    on Linux/macOS), which sends `Cache-Control: no-store` so switching demos never serves stale HTML.
#    For your own server, ensure `.wasm` maps to `application/wasm` and disable caching during dev.
# Then open http://localhost:8080
```

---

## 3. Tutorial 1: Attribute-Less Fullscreen Shader

For post-processing or procedural backgrounds, you do not need any vertex buffer or VAO. `oregl` automatically binds an internal empty VAO on Desktop OpenGL Core so `gl_VertexID` draws work identically on both targets:

```odin
VERT_FULLSCREEN :: `#version 300 es
precision highp float;
out vec2 v_uv;
void main() {
    vec2 p = vec2((gl_VertexID & 1) * 2, (gl_VertexID >> 1) * 2);
    v_uv = p;
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
`

FRAG_GRADIENT :: `#version 300 es
precision highp float;
in vec2 v_uv;
out vec4 out_color;
uniform float u_time;
void main() {
    vec3 col = 0.5 + 0.5 * cos(u_time + v_uv.xyx + vec3(0.0, 2.0, 4.0));
    out_color = vec4(col, 1.0);
}
`

cmd, ok := oregl.command_create(ctx, oregl.Command_Desc{
    vert  = VERT_FULLSCREEN,
    frag  = FRAG_GRADIENT,
    count = 3,
    state = oregl.State_Overrides{
        depth = oregl.depth_state(enable = false, mask = false),
        cull  = oregl.cull_state(enable = false),
    },
})

// Each frame:
_ = oregl.draw_u(ctx, cmd, {name = "u_time", value = f32(ctx.time)})
```

---

## 4. Tutorial 2: Indexed Mesh + VAO + Uniforms

Bundle static vertex buffers and an `Elements_Handle` index buffer into a hardware `VAO_Handle`:

```odin
Vertex :: struct {
    pos: [3]f32,
    uv:  [2]f32,
}

vbo, _ := oregl.buffer_create_slice(ctx, vertices[:], .Array, .Static_Draw, persistent = true)
ebo, _ := oregl.elements_create_u16(ctx, indices[:], .Triangles, .Static_Draw, persistent = true)

attrs := [2]oregl.Attribute_Desc{
    {location = 0, buffer = vbo, size = 3, type = .F32, stride = size_of(Vertex), offset = offset_of(Vertex, pos)},
    {location = 1, buffer = vbo, size = 2, type = .F32, stride = size_of(Vertex), offset = offset_of(Vertex, uv)},
}

vao, _ := oregl.vao_create(ctx, oregl.VAO_Desc{
    attributes = attrs[:],
    elements   = ebo,
})

mesh_cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert = MESH_VERT,
    frag = MESH_FRAG,
    vao  = vao,
    state = oregl.State_Overrides{
        depth = oregl.depth_state(enable = true, mask = true, func = .Less),
        cull  = oregl.cull_state(enable = true, face = .Back),
    },
})
```

Notes:
- When `elements` is bound in the `VAO_Desc`, `count` and `primitive` are inherited automatically from `ebo` unless overridden in `Command_Desc` or `Draw_Args`.
- `Attribute_Desc` accepts either `location` (for `layout(location = N)`) or `name` (resolved against the command's shader program). Set `integer = true` for `ivec*`/`uvec*` attributes (`glVertexAttribIPointer`), or `constant = [4]f32{...}` for constant vertex attributes.

---

## 5. Tutorial 3: Textures, Samplers & UBOs

### Textures & Hardware Samplers

Bind textures directly as `Uniform_Binding` values. `oregl` manages an LRU texture-unit cache automatically and pins units for the duration of each draw call:

```odin
tex, _ := oregl.texture_create(ctx, oregl.Texture_Desc{
    width      = 256,
    height     = 256,
    format     = .RGBA8,
    min_filter = .Linear_Mipmap_Linear,
    mag_filter = .Linear,
    wrap_s     = .Repeat,
    wrap_t     = .Repeat,
    mipmap     = true,
    flip_y     = true,
    persistent = true,
    data       = rgba_pixels,
})

// Optional reusable hardware sampler object overriding the texture's filter/wrap state:
nearest_sampler, _ := oregl.sampler_create(ctx, oregl.Sampler_Desc{
    min_filter = .Nearest,
    mag_filter = .Nearest,
    wrap_s     = .Clamp_To_Edge,
    wrap_t     = .Clamp_To_Edge,
})

u := [2]oregl.Uniform_Binding{
    {name = "u_albedo", value = tex},
    {name = "u_lookup", value = tex, sampler = nearest_sampler},
}
```

### Loading PNG / JPG Assets Portably (`#load` + `vendor:stb/image`)

Because `oregl` takes raw `[]byte` (not DOM `<img>` tags), embedding or loading encoded bytes with `vendor:stb/image` works identically on Desktop and WebGL2:

```odin
import stbi "vendor:stb/image"

PNG_BYTES :: #load("assets/stone.png")

load_texture_png :: proc(ctx: ^oregl.Context, png_data: []byte) -> (oregl.Texture_Handle, bool) {
    w, h, ch: i32
    pixels := stbi.load_from_memory(raw_data(png_data), i32(len(png_data)), &w, &h, &ch, 4)
    if pixels == nil { return {}, false }
    defer stbi.image_free(pixels)

    rgba := ([^]u8)(pixels)[:int(w) * int(h) * 4]
    return oregl.texture_create(ctx, oregl.Texture_Desc{
        width      = w,
        height     = h,
        format     = .SRGB8_Alpha8,
        min_filter = .Linear_Mipmap_Linear,
        mag_filter = .Linear,
        wrap_s     = .Repeat,
        wrap_t     = .Repeat,
        mipmap     = true,
        flip_y     = true,
        persistent = true,
        data       = rgba,
    })
}
```

> **Don't double-flip**: Either set `Texture_Desc.flip_y = true` **or** call `stbi.set_flip_vertically_on_load(1)`, not both.

### Uniform Buffer Objects (`std140`)

Share per-frame camera or lighting data across many commands with zero redundant uniform uploads:

```odin
Camera_UBO :: struct {
    view_proj: matrix[4, 4]f32,
    cam_pos:   [4]f32,
}

cam_ubo, _ := oregl.buffer_create(ctx, oregl.Buffer_Desc{
    target = .Uniform,
    usage  = .Dynamic_Draw,
    size   = size_of(Camera_UBO),
})

// Attach statically on Command_Desc or dynamically on Draw_Args:
ubos := [1]oregl.UBO_Binding{
    {block_name = "CameraBlock", buffer = cam_ubo},
}

// Update once per frame:
_ = oregl.buffer_subdata(ctx, cam_ubo, slice.bytes_from_ptr(&cam_data, size_of(Camera_UBO)))
```

In GLSL:

```glsl
layout(std140) uniform CameraBlock {
    mat4 u_view_proj;
    vec4 u_cam_pos;
};
```

For per-draw or per-pass dynamic UBOs, pair a `.Uniform` `Transient_Buffer` with `oregl.transient_alloc_ubo` (automatically aligned to `ctx.limits.uniform_buffer_offset_alignment`):

```odin
ubo_ring, _ := oregl.transient_buffer_create(ctx, 16 * 1024, .Uniform)
defer oregl.transient_destroy(ctx, &ubo_ring)

oregl.transient_reset(ctx, &ubo_ring)
mat_ubo, _ := oregl.transient_alloc_ubo(ctx, &ubo_ring, "MaterialBlock", &mat_data)
```

---

## 6. Writing Portable GLSL Shaders

Write shaders in canonical **GLSL ES 3.00** (`#version 300 es`):
- On **WebGL2**, `oregl` passes `#version 300 es` through and injects default `precision highp` declarations when missing.
- On **Desktop OpenGL 3.3 Core**, `oregl/shader.odin` automatically rewrites `#version 300 es` to `#version 330 core` and strips `precision ...;` statements.
- Programs with identical source, `#define`s, transform feedback varyings, and attribute locations are **deduplicated and ref-counted** automatically.

### Virtual `#include` Modules & Live Shader Hot-Reload

Share common UBO layouts, noise functions, or tonemapping snippets across shaders without duplicating GLSL:

```odin
_ = oregl.shader_register_include(ctx, "camera_ubo.glsl", `
layout(std140) uniform CameraBlock {
    mat4 u_view_proj;
    vec4 u_cam_pos;
};
`)
// Inside any vertex/fragment/TF shader:  #include "camera_ubo.glsl"
```

Includes are expanded recursively (cycle-safe, block-comment-aware, up to depth 16) **before** ES 3.00 → GL 330 adaptation and program deduplication. Unregister with `shader_unregister_include` or `shader_clear_includes`.

To iterate live during development without recreating commands, use atomic hot-reload (on compile/link failure, the previous program and VAO bindings remain intact):

```odin
if !oregl.command_reload_shader(ctx, mesh_cmd, frag = updated_frag_src) {
    fmt.eprintln("Reload failed (kept old shader):", ctx.last_error)
}

// Or update a shared #include and reload every command referencing #include:
_ = oregl.shader_register_include(ctx, "camera_ubo.glsl", updated_camera_glsl)
reloaded, failed := oregl.shader_reload_all_using_includes(ctx)

// Transform Feedback simulations also support atomic reload:
_ = oregl.tf_ping_pong_reload_shader(ctx, &tf, updated_tf_vert)
```

### Validation Defaults (`Init_Options.validation`)

By default (`Validation_Mode.Default`), `oregl` validates resource lifetimes, uniform/UBO types, FBO feedback loops, and state invariants in **all** builds:
- In `-debug` builds (`ODIN_DEBUG`), `.Default` resolves to `.Assert` (logs to stderr, enables Desktop `KHR_debug` output, and asserts on misuse).
- In release builds, `.Default` resolves to `.Strict` (logs/invokes `Debug_Callback` and fails safely by returning `false`).
- Pass `Init_Options{validation = .Off}` (or call `oregl.set_validation_mode`) only if you need to disable runtime validation explicitly.

### Conditional `#define` Variants

Generate specialized shader permutations without string concatenation:

```odin
defs := [2]oregl.Shader_Define{
    {name = "USE_NORMAL_MAP", value = "1"},
    {name = "MAX_LIGHTS",     value = "16"},
}
cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{
    vert    = PBR_VERT,
    frag    = PBR_FRAG,
    defines = defs[:],
    vao     = mesh_vao,
})
```

---

## 7. Context Loss & Resource Ownership

- **Cleanup**: Every `*_create` has a matching `*_destroy`. Calling `oregl.destroy(ctx)` also safely releases any remaining resources in reverse dependency order with zero leaks under `mem.Tracking_Allocator`.
- **WebGL2 Context Loss**:
  1. Pass `persistent = true` when creating static `Buffer`, `Elements`, or `Texture` resources so `oregl` keeps an opt-in CPU shadow copy.
  2. Call `oregl.notify_context_lost(ctx)` on `webglcontextlost` and `oregl.notify_context_restored(ctx)` on `webglcontextrestored`.
  3. Register a callback via `oregl.set_context_callbacks(ctx, on_lost, on_restored, user_data)` to re-clear or re-seed dynamic render targets (such as FBO history buffers or procedural GPU textures) after `oregl` automatically restores all programs, buffers, textures, VAOs, framebuffers, samplers, commands, and queries.

---

## Next Steps

- [Commands, State & Scopes](commands_and_state.md) — Learn precedence rules, `State_Overrides`, nested scopes, `draw_batch`, instancing, MRT framebuffers, profiling, and Mock testing.
- [Troubleshooting FAQ](troubleshooting.md) — "Why is my screen black?" checklist, `std140` rules, and `ODIN_DEBUG` diagnostics.
- [GPGPU Compute Tutorial](gpgpu_tutorial.md) — Build GPU simulations, reductions, transform feedback pipelines, and async PBO readbacks.
- [API Reference](api_reference.md) & [API Snippets](snippets.md) — Complete procedure/struct reference and copy-pasteable examples.
