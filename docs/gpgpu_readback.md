# GPGPU Readbacks in `oregl` (`glReadPixels`, PBOs & Transform Feedback)

`oregl` supports two GPGPU compute models — **Buffer-based (Transform Feedback)** and **Texture-based (`Ping_Pong`, `Ping_Pong_3D`, `Reduction_Pyramid`, `Scatter_Pass`, `Prefix_Scan`)** — and provides transparent, cross-platform GPU→CPU readbacks across Desktop OpenGL 3.3 Core and WebGL2 (`js_wasm32`).

---

## 1. Two GPGPU Readback Paths

| GPGPU Path | Underlying GL Mechanism | `oregl` API | Format Restrictions |
|---|---|---|---|
| **Transform Feedback** (`TF_Ping_Pong`) | Vertex outputs written directly to `GL_TRANSFORM_FEEDBACK_BUFFER`; read via `glGetBufferSubData` | `tf_ping_pong_readback`, `tf_ping_pong_readback_at`, `buffer_read` | None — arbitrary vertex structs/strides, interleaved or SOA (`Separate`). Does **not** use `glReadPixels`. |
| **Texture Compute — Sync** (`Ping_Pong`, `Ping_Pong_3D`, `Reduction_Pyramid`, `Scatter_Pass`, `Prefix_Scan`) | Fragment outputs written to FBO textures; read via `glReadPixels` | `read_pixels`, `ping_pong_readback`, `ping_pong_3d_readback_layer`, `reduction_run` | Uncompressed color formats supported transparently on Desktop GL & WebGL2 (automatic 4-channel repacking on WebGL2; `.R11F_G11F_B10F` and compressed formats are rejected on WebGL2). |
| **Texture Compute — Async PBO** (`Async_Readback`) | `glReadPixels` into a 2-slot `PIXEL_PACK_BUFFER` ring + `FenceSync` polling + `glGetBufferSubData` | `async_readback_create`, `async_readback_begin` (incl. `x, y` sub-region offsets & `reduction_run_gpu` / `reduction_result_fbo`), `async_readback_is_ready`, `async_readback_poll`, `async_readback_read` | Same format support as `read_pixels` with automatic 4-channel PBO sizing & repacking on WebGL2, zero per-frame allocations, and automatic lost-fence recovery across context loss. |

---

## 2. Why WebGL2 Restricts `glReadPixels`

Desktop OpenGL 3.3 Core allows `glReadPixels` to read and convert arbitrary channel counts (`GL_RED`, `GL_RG`, `GL_RGB`, `GL_HALF_FLOAT`) directly.

By contrast, the **WebGL2 / OpenGL ES 3.0 specification** only guarantees four 4-channel `(format, type)` pairs for `glReadPixels` (whether reading to CPU or into a `PIXEL_PACK_BUFFER`):

| Attachment Class | Guaranteed WebGL2 `glReadPixels` Pair |
|---|---|
| Normalized 8-bit (`.R8`, `.RG8`, `.RGB8`, `.RGBA8`, `.SRGB8_Alpha8`) | `(GL_RGBA, GL_UNSIGNED_BYTE)` |
| Floating-point (`.R16F`, `.RG16F`, `.RGBA16F`, `.R32F`, `.RG32F`, `.RGBA32F`) | `(GL_RGBA, GL_FLOAT)` *(requires `EXT_color_buffer_float`, or `EXT_color_buffer_half_float` for `.RGBA16F`)* |
| Signed integer (`.R32I`, `.RG32I`, `.RGBA32I`) | `(GL_RGBA_INTEGER, GL_INT)` |
| Unsigned integer (`.R32UI`, `.RG32UI`, `.RGBA32UI`, `.RGBA8UI`, `.RGBA16UI`) | `(GL_RGBA_INTEGER, GL_UNSIGNED_INT)` |

Passing `(GL_RED, GL_FLOAT)` (e.g., for `.R32F`) or `(GL_RGBA, GL_HALF_FLOAT)` (for `.RGBA16F`) directly to `gl.readPixels` on WebGL2 raises `GL_INVALID_OPERATION`.

---

## 3. How `oregl` Solves This Transparently

Both `oregl.read_pixels` (`oregl/oregl.odin`) and `oregl.Async_Readback` (`oregl/gpgpu.odin`) share one canonical transfer resolver (`resolve_readback_transfer` + `repack_readback_pixels`):

1. **Desktop OpenGL 3.3 Core** (`!ctx.limits.is_webgl2`):
   - Direct zero-copy transfer using the exact format/type (`needs_repack = false`).
2. **WebGL2 — Native 4-channel formats** (`.RGBA8`, `.SRGB8_Alpha8`, `.RGBA32F`, `.RGBA32I`, `.RGBA32UI`):
   - Direct zero-copy transfer (`needs_repack = false`, zero scratch buffer allocated).
3. **WebGL2 — 1/2/3-channel, compact-integer & half-float formats** (`.R8`, `.RG8`, `.RGB8`, `.R16F`, `.RG16F`, `.RGBA16F`, `.R32F`, `.RG32F`, `.R32I`, `.RG32I`, `.R32UI`, `.RG32UI`, `.RGBA8UI`, `.RGBA16UI`):
   - `resolve_readback_transfer` upgrades the GL transfer to the guaranteed 4-channel WebGL2 pair (`.R11F_G11F_B10F` is explicitly rejected on WebGL2).
   - For `read_pixels`: reads into a temporary 4-channel buffer and repacks into the caller's exact destination layout (including IEEE-754 `f32 -> f16` packing for `HALF_FLOAT`).
   - For `Async_Readback`: sizes the 2 PBO slots and a single persistent `scratch` buffer at `async_readback_create` for the 4-channel transfer, issues `glReadPixels` into the PBO with the guaranteed WebGL2 pair, and unpacks into the caller's `dst` slice in `async_readback_poll` / `async_readback_read` with **zero per-frame heap allocations**.

---

## 4. Non-Blocking Async Readback Pattern (WebGL2 & Desktop GL)

Because WebGL2 browsers set `MAX_CLIENT_WAIT_TIMEOUT_WEBGL = 0` and defer `FenceSync` signaling until the next `requestAnimationFrame` turn, the portable zero-stall pattern is:

```odin
if oregl.async_readback_poll(ctx, &readback, dst_bytes) {
    // Process result from 1-2 frames ago without stalling the GPU
}
// Optional x, y sub-region offsets allow 1x1 readbacks (e.g., Prefix_Scan total at (W-1, H-1)):
_ = oregl.async_readback_begin(ctx, &readback, compute_fbo, attachment = 0, x = 0, y = 0)
```

- **Context-Loss Safety**: When WebGL2 loses and restores the context (`notify_context_lost` / `notify_context_restored`), `Async_Readback` automatically discards aborted in-flight fences on the next `begin`/`is_ready`/`poll`/`read` call so the 2-slot ring resumes cleanly without deadlocking.
- **Tip for peak WebGL2 bandwidth:** If you control the compute texture format, prefer `.RGBA32F` / `.RGBA8` / `.RGBA32I` / `.RGBA32UI` (packing up to 4 scalar fields per texel) to take the zero-repack fast path and maximize GPU memory throughput. Use `.R32F` / `.RG32F` / `.RGBA16F` freely whenever convenient — `oregl` handles WebGL2 repacking automatically.
- **Live Examples**: See [`examples/showcase/scene_gpgpu.odin`](../examples/showcase/scene_gpgpu.odin) Scene 5 (`reduction_run_gpu` + `Async_Readback`) and Scene 9 (`Prefix_Scan` `1×1` bottom-right `Async_Readback`).
