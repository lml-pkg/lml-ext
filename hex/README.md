# lml-ext/hex

Offset pairs `(column,row)` use odd rows shifted right. Directions 0 to 5 are east, southeast, southwest, west, northwest, northeast. Direction arithmetic wraps modulo six. Distance and facing accept all signed i32 coordinates. Distances above `INT_MAX` return `INT_MAX`. For conversions and movement, choose inputs whose output coordinates fit i32.

Use `LmlIVec2` pairs for lines, disks, rings and paths. Pass a null buffer or zero capacity to query the length. Lines include both endpoints. A disk of nonnegative radius r contains 1 + 3r(r + 1) cells. A ring contains 6r cells for positive r and just the center otherwise. Line, disk and ring queries return the full count and compute only the requested prefix. If the count exceeds `INT_MAX`, they return 0 and leave the buffer unchanged. The largest supported disk and ring radii are 26,754 and 357,913,941 respectively.

`lml_hex_flood` creates a fresh `LmlHexField`. Free it with `lml_hex_field_free` before reuse. The synchronous cost callback is `i32(i32 fromX, i32 fromY, i32 toX, i32 toY, ptr ctx)`; block edges with a negative result. Use small integer costs: storage scales with the largest accumulated cost. A negative budget disables the budget cutoff. Reaching the goal or exceeding 16,384 visits stops expansion. Results can be partial on allocation failure. Paths exclude the origin; cost -1 signals an unavailable cell or invalid route. See [API](../docs/api/hex.md).

`lml_hex_field_to_grid` projects the field onto a positive, zero-origin grid with at most INT_MAX cells. Allocate three independent i32 arrays of cols × rows. Costs are row-major (-1 for missing cells); the first count entries of x and y give in-bounds visit order. Invalid dimensions return -1 without writing.
