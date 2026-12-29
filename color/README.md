# lml-ext/color

Linear RGB, CIE XYZ and Bradford white balance.

`%struct.LmlColorSpace` is a 104-byte, 4-aligned value: four `{ float, float }` xy pairs (red, green, blue, white), then two row-major 3×3 float matrices (XYZ from RGB, RGB from XYZ). No heap or global initialization. Use non-null, correctly sized buffers unless noted.

- `lml_color_chromaticities(i32 id)` borrows eight read-only floats for 1=sRGB, 2=Display P3 (D65), 3=Rec.2020, 4=ACES2065-1 (AP0/D60), or null. `lml_color_identify(ptr xy)` returns the first matching ID within component-wise 0.001 relative tolerance (absolute at zero), or 0.
- `i32 lml_color_init(ptr xy, ptr out)` builds a space with unit white luminance, returning 0 for null, degenerate or singular inputs. Negative primary y is valid for AP0. `lml_color_matrices(R,G,B,W,toXYZ,fromXYZ)` accepts four XYZ triples, including a measured white; use output matrices only on success (1).
- `lml_color_xy_to_xyz(x,y)` assumes Y=1, returning zero for y=0. `lml_color_rgb_to_xyz(space,v)` and `lml_color_xyz_to_rgb(space,v)` use `{float,float,float}` values, no transfer curve or gamut clipping. `lml_color_rgb_conversion_matrix(src,dst,out)` composes the linear matrices without adaptation. `lml_color_white_balance_matrix(sx,sy,tx,ty,out)` computes the Bradford XYZ adaptation between valid whites (nonzero y and source cone responses).

A white point on the line through two primaries gives the third primary
zero weight and makes the RGB transform singular. Initialization checks
the original xy coordinates before dividing by y. The measured XYZ
builders check for a zero weight in the supplied basis, using a more
precise determinant when cancellation makes the weight ambiguous. Small
nonzero weights and negative weights are allowed if inversion succeeds.
