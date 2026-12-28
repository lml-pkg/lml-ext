# lml-ext/mesh

Loop subdivision, smooth normals, longest-edge refinement and image displacement.

Portable LLVM IR adapted from pbrt-ports ([Apache-2.0](../LICENSES/Apache-2.0.txt)). By default positions and normals use packed xyz floats (stride 12), UVs use packed uv floats (stride 8). Indices are zero-based i32. `ni` counts indices, not triangles.

### [Indexed triangles](loop.ll)

- `void lml_mesh_loop_subdivide(verts,i32 nv,indices,i32 ni,i32 levels,out_verts,out_nv,out_indices,out_ni)` borrows a manifold triangle mesh and returns separate arrays via four required output pointers. Each level splits a triangle into four, reusing edge vertices. Projection to the limit surface applies even at level zero. Negative levels, incomplete triangles, out-of-range indices, size limits (2^27 vertices, 2^28 indices) or allocation failure return null arrays and zero counts.
- `ptr lml_mesh_smooth_normals_alloc(verts,i32 nv,indices,i32 ni)` computes area-weighted normals, skipping incomplete/out-of-range triangles and falling back to +Z for a zero normal. Null on invalid vertices or allocation failure. Release each returned array with `lml_free`.

The `_f64` variant accepts and returns packed xyz doubles (stride 24).
Both variants form edges and accumulate area-weighted normals in FP64;
only the final unit vectors are rounded to the requested storage format.
FP64 input can require additional exponent tracking per vertex, so large
and small disconnected faces do not share a global scale. Temporary
storage, not including the returned buffer, is 24 bytes per vertex for
FP32 and 4 bytes per vertex for FP64. Allocation failure returns null.

### [Mutable triangle/quad meshes](displace.ll)

Pass a valid, exclusively owned `LmlPlyTriQuadMesh` as returned by [ply](../docs/ABI.md). Both functions modify its buffers in place, may reallocate them and return i32 1 on success, 0 on failure. On failure discard the partial result. Always release with `lml_ply_triquad_free`.

- `lml_mesh_refine_triquad_inplace(mesh,float edge_length)` triangulates, generates missing normals and splits the longest edge until all edges are strictly shorter than the threshold. Child triangles inherit the face ID; shared midpoints interpolate normals and optional UVs. The refiner compares squared lengths and computes midpoints in FP64, then checks that the rounded FP32 midpoint shortens both halves before adding a vertex. Subdivision stops at depth 32, a non-shortening midpoint or a nonfinite edge. Nonpositive or nonfinite thresholds disable splitting.
- `lml_mesh_displace_triquad_from_image_inplace(mesh,img,float scale,float uv_scale,float edge_length)` requires UVs and borrows a valid `LmlImage`. After refinement, move each vertex along its normal by `scale` times the mean of the bilinearly filtered channels at `(u*uv_scale,1-v*uv_scale)` with repeat wrapping. UV products are reduced before narrowing. Channel sums and vertex updates use FP64 intermediates. The routine recomputes smooth normals and uses the synchronous [imgproc](../imgproc/README.md) parallel hook if installed; otherwise runs sequentially.
