# lml-ext/ptex

Ptex v1 quad/triangle textures, lazy tile decoding and UV filters.

The [reader](ptex.ll) is pure LLVM IR adapted from pbrt-ports ([Apache-2.0](../LICENSES/Apache-2.0.txt)). See [Ptex license](../LICENSES/Ptex.txt), Copyright 2014 Disney Enterprises, Inc., for the format reference. No Ptex runtime is linked.

- `i32 lml_ptex_open(path,handle)` and `i32 lml_ptex_open_mem(buf,i64 len,handle)` accept a fresh 112-byte, 8-aligned handle. The path is a UTF-8 C string. Memory input is copied. Success is 1, failure 0. Release with `lml_ptex_free(handle)` before reuse, after all readers finish.
- Query `lml_ptex_num_faces`, `num_channels` (1–64), `mesh_type` (0 triangle, 1 quad), `data_type` (0 u8, 1 u16, 2 binary16, 3 float), `face_resolution(handle,face,out_u,out_v)` and `face_is_constant(handle,face)`. Face and channel indices are zero-based i32. Integers are normalized to [0,1].
- `lml_ptex_get_face_constant(handle,face,first,count,out)` reads the face average. `get_pixel` adds i32 u,v before first. `eval_point` and `eval_bilinear` take normalized float u,v instead. `eval_filtered` also takes four float derivatives du1,dv1,du2,dv2 after u,v. Supply an independent `float[count]` with 1–64 channels. Check the i32 status before using the output. `eval_rgb` and `eval_scalar` omit first,count,out and return `{float,float,float}` or `float` directly.
- Quad bilinear taps traverse adjacency and handle clamp, black and periodic borders. Triangle samples use the subtriangle point lookup. Filtering uses level zero and a 4×4 box for wider footprints, with face averages for full-face footprints. Face edits and constant, zipped, difference-zipped and tiled data are supported.
- A handle may be sampled concurrently. The first reader decompresses a face, publishing its data or an error atomically. Other readers retry; `lml_ptex_set_global_yield_hook(ptr)` optionally installs a process-wide `void () nounwind` wait callback (null resets it). Keep the function live until all readers finish; do not re-enter the reader from it.
