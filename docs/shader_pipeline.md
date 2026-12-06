# Shader Pipeline: Authoring, Validation, LSP & Live Hot-Reload

`oregl` provides a desktop-first, zero-overhead shader authoring workflow that works identically for single-binary **WebGL2 (`js_wasm32`)** and **Desktop OpenGL 3.3 Core** builds:

1. **Author shaders as real `.vert`, `.frag`, and `.glsl` files** for full editor syntax highlighting, LSP completion/navigation, and inline diagnostics.
2. **Validate early at build time** (`.\build.ps1 shaders` / `.\build.ps1 check`) using Vulkan SDK's **`glslangValidator`** across WebGL2 ES 3.00, Desktop GL 3.30 Core, `#include` resolution, and vertex+fragment stage linking.
3. **Embed at compile time with Odin `#load`** so WASM and release builds ship with zero runtime file I/O.
4. **Live hot-reload on file save** on desktop via `oregl.Shader_Watcher` (compiles to a zero-cost no-op stub on `js_wasm32`).

---

## 1. File Conventions & Editor-Compatible `#include`

Organize shaders under a `shaders/` directory next to your Odin package (for example, [`examples/gothic_rt/shaders/`](../examples/gothic_rt/shaders) or [`examples/demo_shared/shaders/`](../examples/demo_shared/shaders)):

- `*.vert` — Vertex shaders (`#version 300 es`).
- `*.frag` — Fragment shaders (`#version 300 es`).
- `*.glsl` — Reusable `#include` snippet modules (UBOs, material evaluation, noise, tonemapping).
- `shaders.json` — Optional stage-linking manifest validated by `.\build.ps1 shaders`.

### Writing Portable `#include` Directives

In any `.vert` or `.frag` file that uses `#include`, declare `#extension GL_GOOGLE_include_directive : enable` right after `#version 300 es`:

```glsl
#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "gothic_materials.glsl"
#include "pcg3d.glsl"
```

- **Editors & `glslangValidator`** resolve `#include` natively (go-to-definition, hover, autocomplete, diagnostics).
- **`oregl/shader.odin`** expands registered `#include` modules via `shader_register_include`, **automatically strips `#extension GL_GOOGLE_include_directive ...`** on both WebGL2 and Desktop GL 3.3 Core, and adapts `#version 300 es` → `#version 330 core` on Desktop GL.

---

## 2. Build-Time Validation (`glslangValidator`)

### Why `glslangValidator` Instead of `glslc`?
Both tools ship with the Vulkan SDK (`%VULKAN_SDK%\Bin\`). `glslc --target-env=opengl` always compiles to SPIR-V, which rejects WebGL2 `#version 300 es` shaders (requiring `#version 310 es`+, explicit `layout(binding=...)` on every UBO/sampler, and `layout(location=...)` on every input/output/uniform). **`glslangValidator`** natively validates WebGL2 `#version 300 es`, Desktop `#version 330 core`, `#include` via `-I`, and vertex+fragment stage linking via `-l` without SPIR-V restrictions.

### Running Validation

```powershell
# Validate all shaders (ES 3.00, GL 330 core adaptation, #include, and stage linking)
.\build.ps1 shaders

# Full project check (runs shader validation + all 14 native & js_wasm32 Odin targets)
.\build.ps1 check

# Fail hard if glslangValidator is missing on a CI machine:
.\build.ps1 shaders -Strict
```

### Stage Link Manifest (`shaders.json`)

Place an optional `shaders.json` inside any `shaders/` folder to validate multi-stage link pairs (catching mismatched `out`/`in` varying names, types, `flat` qualifiers, or UBO definitions at build time):

```json
{
  "links": [
    { "name": "gbuffer_inst", "vert": "gbuffer_inst.vert", "frag": "gbuffer.frag" },
    { "name": "sim", "vert": "@fullscreen", "frag": "sim.frag" }
  ]
}
```

- `"vert": "@fullscreen"` links a `Compute_Pass` fragment shader against `oregl.GPGPU_FULLSCREEN_VERT` (`out vec2 v_uv`).
- Optional `"defines": ["USE_SKINNING=1"]` passes `-D` defines to `glslangValidator`.
- Any matching `<name>.vert` + `<name>.frag` pair not listed in `shaders.json` is auto-linked automatically.

---

## 3. Dual `#load` + Live `Shader_Watcher` Hot-Reload

Embed shaders at compile time with `#load` and attach `oregl.Shader_Watcher` so editing and saving any `.vert`, `.frag`, or `.glsl` file on desktop reloads the running GPU program automatically (while compiling to a zero-overhead no-op on `js_wasm32`):

```odin
MAT_INC   :: #load("shaders/gothic_materials.glsl", string)
MESH_VERT :: #load("shaders/gbuffer_inst.vert", string)
MESH_FRAG :: #load("shaders/gbuffer.frag", string)

// Init:
oregl.shader_register_include(ctx, "gothic_materials.glsl", MAT_INC)
cmd, _ := oregl.command_create(ctx, oregl.Command_Desc{vert = MESH_VERT, frag = MESH_FRAG, vao = mesh_vao})

watcher := oregl.shader_watcher_init(ctx, poll_interval_s = 0.25)
oregl.shader_watcher_set_base_dir(&watcher, "examples/gothic_rt/shaders")
oregl.shader_watcher_watch_include(&watcher, "gothic_materials.glsl", "gothic_materials.glsl")
oregl.shader_watcher_watch_command(&watcher, cmd, "gbuffer_inst.vert", "gbuffer.frag")
// Also available: shader_watcher_watch_compute_pass(&watcher, pass, path), shader_watcher_watch_scatter_pass(&watcher, sp, vert_path, frag_path), and shader_watcher_watch_tf(&watcher, &tf, path)

// Each frame:
reloaded, failed := oregl.shader_watcher_poll(&watcher, f64(dt))

// Cleanup:
oregl.shader_watcher_destroy(&watcher)
```

- When a watched `.glsl` include changes on disk, `shader_watcher_poll` re-registers it and automatically calls `shader_reload_all_using_includes` plus `tf_ping_pong_reload_shader` on any watched `TF_Ping_Pong` referencing `#include`.
- If a saved edit contains a GLSL syntax/link error, reload fails **atomically** (keeping the previous working shader active on screen) and reports the driver log via `ctx.last_error` / `Debug_Callback`.
- If a standalone release binary runs outside the source tree where disk paths don't exist, `Shader_Watcher` stays silently idle with zero errors.

---

## 4. Editor Highlighting, LSP & Diagnostics Setup

### Installing `glsl_analyzer` (Optional Full GLSL LSP)
`glslangValidator` (from the Vulkan SDK) provides exact Khronos syntax/type/link checking; [`glsl_analyzer`](https://github.com/nolanderc/glsl_analyzer) adds fast LSP autocomplete, hover docs, signature help, and `#include` go-to-definition across all editors below.

- **Windows (GitHub Releases)**: Download `x86_64-windows.zip` from `https://github.com/nolanderc/glsl_analyzer/releases` and place `glsl_analyzer.exe` on `PATH` (or install via Scoop/Nix/building with Zig).

### VS Code / Cursor (Preconfigured in `.vscode/`)
This repository ships [`.vscode/extensions.json`](../.vscode/extensions.json) and [`.vscode/settings.json`](../.vscode/settings.json):
- **Extensions**: `nolanderc.glsl-analyzer` (LSP), `dtoplak.vscode-glsllint` (`glslangValidator` live squiggles), `slevesque.shader` (syntax highlighting).
- `glsllint.glslangValidatorArgs` includes `-l` and `-I` include directories so `glslangValidator` resolves `#include` directives inline.

### Neovim (`nvim-lspconfig` + `nvim-treesitter`)
Add to your Neovim Lua config (`init.lua`):

```lua
-- Tree-sitter highlighting: :TSInstall glsl
vim.filetype.add({
  extension = { vert = "glsl", frag = "glsl", glsl = "glsl" },
})

-- LSP via nvim-lspconfig (Neovim 0.11+ vim.lsp.enable or lspconfig.glsl_analyzer.setup)
if vim.lsp.enable then
  vim.lsp.enable("glsl_analyzer")
else
  require("lspconfig").glsl_analyzer.setup({})
end
```

### Zed (Preconfigured in `.zed/settings.json`)
[`.zed/settings.json`](../.zed/settings.json) maps `vert`, `frag`, and `glsl` to GLSL with `glsl_analyzer`. Install the **GLSL** extension from Zed's extension gallery for tree-sitter highlighting.

### Helix (Preconfigured in `.helix/languages.toml`)
[`.helix/languages.toml`](../.helix/languages.toml) wires `glsl_analyzer` to `["glsl", "vert", "frag"]`. Run `hx --grammar fetch && hx --grammar build` if the GLSL tree-sitter grammar is not yet compiled.
