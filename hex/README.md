# lml-ext/hex

Offset pairs `(column,row)` use odd rows shifted right. Directions 0 to 5 are east, southeast, southwest, west, northwest, northeast. Pass signed i32 coordinates and modest radii for which intermediate values and counts fit i32. Use `LmlIVec2` pairs for lines, disks, rings and paths. Query the full length first if the output capacity is unknown.

`lml_hex_flood` creates a fresh `LmlHexField`. Free it with `lml_hex_field_free` before reuse. The synchronous cost callback is `i32(i32 fromX, i32 fromY, i32 toX, i32 toY, ptr ctx)`; block edges with a negative result. Use small integer costs: storage scales with the largest accumulated cost. A negative budget disables the budget cutoff. Reaching the goal or exceeding 16,384 visits stops expansion. Results can be partial on allocation failure. Paths exclude the origin; cost -1 signals an unavailable cell or invalid route. See [API](../docs/api/hex.md).

`lml_hex_field_to_grid` projects the field onto a positive, zero-origin grid with at most INT_MAX cells. Allocate three independent i32 arrays of cols × rows. Costs are row-major (-1 for missing cells); the first count entries of x and y give in-bounds visit order. Invalid dimensions return -1 without writing.
