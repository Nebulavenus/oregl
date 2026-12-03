I would like to build a wasm game in Odin, but I would use webgl2, and for that I would like to simplify as much as possible and follow the idea behind - regl ---

regl simplifies WebGL1 programming by removing as much shared state as it can get away with. To do this, it replaces the WebGL API with two fundamental abstractions, resources and commands:
- A resource is a handle to a GPU resident object, like a texture, FBO or buffer.
- A command is a complete representation of the WebGL state required to perform some draw call.

Because of WebGL2 new features, we may adjust API of regl as needed, and be idiomatic for Odin.

What can you say and how to do it in Odin. We need to do IDIOMATIC port to Odin of this library, please git clone https://github.com/regl-project/regl it to keep as reference while porting. We target wasm and then (later) windows too with SDL3, but trying to make regl crossplatformy. We need to have (with help of regl) gpgpu too (they will act as compute shaders emulation like).