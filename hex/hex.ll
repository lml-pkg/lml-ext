; Odd-row hex geometry and cost fields.

%struct.LmlIVec2 = type { i32, i32 }
%struct.LmlIVec3 = type { i32, i32, i32 }
%struct.LmlHexField = type { i32, i32, i32, i32, ptr, ptr, ptr, ptr, i32, i32 }
%struct.LmlHexBucket = type { ptr, i32, i32 }
%HexCube = type { i64, i64, i64 }

declare ptr @lml_alloc(i64) nounwind
declare ptr @lml_realloc(ptr, i64) nounwind
declare void @lml_free(ptr) nounwind
declare ptr @memset(ptr, i32, i64) nounwind
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg)
declare i32 @llvm.smin.i32(i32, i32) nounwind memory(none)
declare i64 @llvm.abs.i64(i64, i1 immarg) nounwind memory(none)
declare i64 @llvm.umax.i64(i64, i64) nounwind memory(none)
declare i64 @llvm.umin.i64(i64, i64) nounwind memory(none)

@g_hex_ax_dx = private unnamed_addr constant [6 x i32] [ i32 1, i32 0, i32 -1, i32 -1, i32 0, i32 1 ], align 4
@g_hex_ax_dy = private unnamed_addr constant [6 x i32] [ i32 0, i32 1, i32 1, i32 0, i32 -1, i32 -1 ], align 4

define internal i64 @hex_cell_hash(i32 %x, i32 %y) nounwind memory(none) {
entry:
  %xu = zext i32 %x to i64
  %yu = zext i32 %y to i64
  %ys = shl i64 %yu, 32
  %z0 = or i64 %xu, %ys
  %z1 = mul i64 %z0, -7046029254386353131 ; 0x9E3779B97F4A7C15
  %s1 = lshr i64 %z1, 30
  %z2 = xor i64 %z1, %s1
  %z3 = mul i64 %z2, -4658895280553007687 ; 0xBF58476D1CE4E5B9
  %s2 = lshr i64 %z3, 27
  %z4 = xor i64 %z3, %s2
  %z5 = mul i64 %z4, -7723592293110705685 ; 0x94D049BB133111EB
  %s3 = lshr i64 %z5, 31
  %out = xor i64 %z5, %s3
  ret i64 %out
}

; API: Compute a nonnegative remainder for a positive divisor.
define dso_local i32 @lml_hex_rem_euclid(i32 %a, i32 %b) nounwind memory(none) {
entry:
  %bad = icmp sle i32 %b, 0
  br i1 %bad, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %r = srem i32 %a, %b
  %neg = icmp slt i32 %r, 0
  %rp = add i32 %r, %b
  %out = select i1 %neg, i32 %rp, i32 %r
  ret i32 %out
}

; API: Divide with rounding toward negative infinity for positive divisors.
define dso_local i32 @lml_hex_floor_div(i32 %a, i32 %b) nounwind memory(none) {
entry:
  %bad = icmp sle i32 %b, 0
  br i1 %bad, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  ; Correct the truncating quotient, without subtracting from INT_MIN.
  %trunc = sdiv i32 %a, %b
  %r = srem i32 %a, %b
  %neg = icmp slt i32 %r, 0
  %adjust = sext i1 %neg to i32
  %q = add i32 %trunc, %adjust
  ret i32 %q
}

; API: Convert an odd-row offset cell to axial coordinates.
define dso_local %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy) nounwind memory(none) {
entry:
  %f = ashr i32 %cy, 1
  %q = sub i32 %cx, %f
  %s0 = insertvalue %struct.LmlIVec2 poison, i32 %q, 0
  %s1 = insertvalue %struct.LmlIVec2 %s0, i32 %cy, 1
  ret %struct.LmlIVec2 %s1
}

; API: Convert axial coordinates to an odd-row offset cell.
define dso_local %struct.LmlIVec2 @lml_hex_from_axial(i32 %q, i32 %r) nounwind memory(none) {
entry:
  %f = ashr i32 %r, 1
  %cx = add i32 %q, %f
  %s0 = insertvalue %struct.LmlIVec2 poison, i32 %cx, 0
  %s1 = insertvalue %struct.LmlIVec2 %s0, i32 %r, 1
  ret %struct.LmlIVec2 %s1
}

; Even an individual cube coordinate can exceed i32. Keep the entire
; displacement wide for distance, orientation and interpolation.
define internal %HexCube @hex_cube(i32 %cx, i32 %cy) nounwind memory(none) {
entry:
  %col = sext i32 %cx to i64
  %z = sext i32 %cy to i64
  %half = ashr i64 %z, 1
  %x = sub i64 %col, %half
  %neg = sub i64 0, %x
  %y = sub i64 %neg, %z
  %a = insertvalue %HexCube poison, i64 %x, 0
  %b = insertvalue %HexCube %a, i64 %y, 1
  %c = insertvalue %HexCube %b, i64 %z, 2
  ret %HexCube %c
}

define internal %HexCube @hex_delta(i32 %ax, i32 %ay, i32 %bx, i32 %by) nounwind memory(none) {
entry:
  %a = call %HexCube @hex_cube(i32 %ax, i32 %ay)
  %b = call %HexCube @hex_cube(i32 %bx, i32 %by)
  %x0 = extractvalue %HexCube %a, 0
  %z0 = extractvalue %HexCube %a, 2
  %x1 = extractvalue %HexCube %b, 0
  %z1 = extractvalue %HexCube %b, 2
  %x = sub i64 %x1, %x0
  %z = sub i64 %z1, %z0
  %neg = sub i64 0, %x
  %y = sub i64 %neg, %z
  %d0 = insertvalue %HexCube poison, i64 %x, 0
  %d1 = insertvalue %HexCube %d0, i64 %y, 1
  %d2 = insertvalue %HexCube %d1, i64 %z, 2
  ret %HexCube %d2
}

; API: Convert an odd-row offset cell to a cube triple summing to zero.
define dso_local %struct.LmlIVec3 @lml_hex_to_cube(i32 %cx, i32 %cy) nounwind memory(none) {
entry:
  %wide = call %HexCube @hex_cube(i32 %cx, i32 %cy)
  %x64 = extractvalue %HexCube %wide, 0
  %y64 = extractvalue %HexCube %wide, 1
  %q = trunc i64 %x64 to i32
  %y = trunc i64 %y64 to i32
  %c0 = insertvalue %struct.LmlIVec3 poison, i32 %q, 0
  %c1 = insertvalue %struct.LmlIVec3 %c0, i32 %y, 1
  %c2 = insertvalue %struct.LmlIVec3 %c1, i32 %cy, 2
  ret %struct.LmlIVec3 %c2
}

; API: Convert a cube triple summing to zero to an odd-row offset cell.
define dso_local %struct.LmlIVec2 @lml_hex_from_cube(i32 %x, i32 %y, i32 %z) nounwind memory(none) {
entry:
  %res = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %x, i32 %z)
  ret %struct.LmlIVec2 %res
}

; Reduce after adding or subtracting the two signed inputs in i64.
define internal i32 @hex_wrap(i64 %n) nounwind memory(none) {
entry:
  %r = srem i64 %n, 6
  %small = trunc i64 %r to i32
  %neg = icmp slt i32 %small, 0
  %plus = add i32 %small, 6
  %out = select i1 %neg, i32 %plus, i32 %small
  ret i32 %out
}

; API: Rotate a direction by signed clockwise sixth-turns, wrapping into 0 through 5.
define dso_local i32 @lml_hex_rotate(i32 %dir, i32 %steps) nounwind memory(none) {
entry:
  %a = sext i32 %dir to i64
  %b = sext i32 %steps to i64
  %s = add i64 %a, %b
  %r = call i32 @hex_wrap(i64 %s)
  ret i32 %r
}

; API: Return the direction three sixth-turns from the input.
define dso_local i32 @lml_hex_opposite(i32 %dir) nounwind memory(none) {
entry:
  %r = call i32 @lml_hex_rotate(i32 %dir, i32 3)
  ret i32 %r
}

; API: Return the smaller unsigned turn count between two directions.
define dso_local i32 @lml_hex_turn_steps(i32 %from_dir, i32 %to_dir) nounwind memory(none) {
entry:
  %a = sext i32 %from_dir to i64
  %b = sext i32 %to_dir to i64
  %diff = sub i64 %b, %a
  %d = call i32 @hex_wrap(i64 %diff)
  %inv = sub i32 6, %d
  %lt = icmp slt i32 %d, %inv
  %res = select i1 %lt, i32 %d, i32 %inv
  ret i32 %res
}

; API: Move the given number of steps from an offset cell in a direction numbered clockwise from east.
define dso_local %struct.LmlIVec2 @lml_hex_neighbor(i32 %cx, i32 %cy, i32 %dir, i32 %steps) nounwind memory(read) {
entry:
  %idx = call i32 @lml_hex_rem_euclid(i32 %dir, i32 6)
  %idx64 = zext i32 %idx to i64
  %pdx = getelementptr [6 x i32], ptr @g_hex_ax_dx, i64 0, i64 %idx64
  %pdy = getelementptr [6 x i32], ptr @g_hex_ax_dy, i64 0, i64 %idx64
  %dx = load i32, ptr %pdx, align 4
  %dy = load i32, ptr %pdy, align 4
  %a = call %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy)
  %aq = extractvalue %struct.LmlIVec2 %a, 0
  %ar = extractvalue %struct.LmlIVec2 %a, 1
  %sx = mul i32 %dx, %steps
  %sy = mul i32 %dy, %steps
  %nq = add i32 %aq, %sx
  %nr = add i32 %ar, %sy
  %out = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %nq, i32 %nr)
  ret %struct.LmlIVec2 %out
}

; API: Write six offset cell pairs, starting at east and proceeding clockwise.
define dso_local void @lml_hex_neighbors(i32 %cx, i32 %cy, ptr captures(none) %out6) nounwind {
entry:
  %a = call %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy)
  %aq = extractvalue %struct.LmlIVec2 %a, 0
  %ar = extractvalue %struct.LmlIVec2 %a, 1
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %ni, %loop ]
  %pdx = getelementptr [6 x i32], ptr @g_hex_ax_dx, i64 0, i64 %i
  %pdy = getelementptr [6 x i32], ptr @g_hex_ax_dy, i64 0, i64 %i
  %dx = load i32, ptr %pdx, align 4
  %dy = load i32, ptr %pdy, align 4
  %nq = add i32 %aq, %dx
  %nr = add i32 %ar, %dy
  %nb = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %nq, i32 %nr)
  %dst = getelementptr %struct.LmlIVec2, ptr %out6, i64 %i
  store %struct.LmlIVec2 %nb, ptr %dst, align 4
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, 6
  br i1 %more, label %loop, label %done
done:
  ret void
}

; Cube deltas sum to zero, so the largest absolute component is the
; distance. This avoids forming twice the distance in the result type.
define internal i64 @hex_length(%HexCube %d) nounwind memory(none) {
entry:
  %x = extractvalue %HexCube %d, 0
  %y = extractvalue %HexCube %d, 1
  %z = extractvalue %HexCube %d, 2
  %ax = call i64 @llvm.abs.i64(i64 %x, i1 false)
  %ay = call i64 @llvm.abs.i64(i64 %y, i1 false)
  %az = call i64 @llvm.abs.i64(i64 %z, i1 false)
  %xy = call i64 @llvm.umax.i64(i64 %ax, i64 %ay)
  %len = call i64 @llvm.umax.i64(i64 %xy, i64 %az)
  ret i64 %len
}

; API: Return the minimum number of steps on an unobstructed hex grid, capped at INT_MAX.
define dso_local i32 @lml_hex_distance(i32 %ax, i32 %ay, i32 %bx, i32 %by) nounwind memory(none) {
entry:
  %d = call %HexCube @hex_delta(i32 %ax, i32 %ay, i32 %bx, i32 %by)
  %len = call i64 @hex_length(%HexCube %d)
  %capped = call i64 @llvm.umin.i64(i64 %len, i64 2147483647)
  %out = trunc i64 %capped to i32
  ret i32 %out
}

; API: Return 1 if the two cells share an edge, otherwise 0.
define dso_local i32 @lml_hex_is_adjacent(i32 %ax, i32 %ay, i32 %bx, i32 %by) nounwind memory(none) {
entry:
  %d = call i32 @lml_hex_distance(i32 %ax, i32 %ay, i32 %bx, i32 %by)
  %ok = icmp eq i32 %d, 1
  %res = zext i1 %ok to i32
  ret i32 %res
}

; The axial direction tables already give cube components x and z.
; With y = -x-z the dot product is (dx-dy)*x + (dz-dy)*z.
define internal i64 @hex_dot(%HexCube %delta, i64 %dir) nounwind memory(read) {
entry:
  %x = extractvalue %HexCube %delta, 0
  %y = extractvalue %HexCube %delta, 1
  %z = extractvalue %HexCube %delta, 2
  %a = sub i64 %x, %y
  %b = sub i64 %z, %y
  %px = getelementptr [6 x i32], ptr @g_hex_ax_dx, i64 0, i64 %dir
  %pz = getelementptr [6 x i32], ptr @g_hex_ax_dy, i64 0, i64 %dir
  %cx = load i32, ptr %px, align 4
  %cz = load i32, ptr %pz, align 4
  %ux = sext i32 %cx to i64
  %uz = sext i32 %cz to i64
  %ax = mul i64 %a, %ux
  %bz = mul i64 %b, %uz
  %dot = add i64 %ax, %bz
  ret i64 %dot
}

; API: Choose a direction from the origin toward a distinct target cell.
define dso_local i32 @lml_hex_direction(i32 %fx, i32 %fy, i32 %tx, i32 %ty) nounwind memory(read) {
entry:
  %ex = icmp eq i32 %fx, %tx
  %ey = icmp eq i32 %fy, %ty
  %same = and i1 %ex, %ey
  br i1 %same, label %ret_none, label %calc
ret_none:
  ret i32 -1
calc:
  %delta = call %HexCube @hex_delta(i32 %fx, i32 %fy, i32 %tx, i32 %ty)
  br label %loop
loop:
  %i = phi i64 [ 0, %calc ], [ %ni, %next ]
  %best = phi i32 [ -1, %calc ], [ %best_n, %next ]
  %best_dot = phi i64 [ -9223372036854775808, %calc ], [ %best_dot_n, %next ]
  %dot = call i64 @hex_dot(%HexCube %delta, i64 %i)
  %gt = icmp sgt i64 %dot, %best_dot
  %eq = icmp eq i64 %dot, %best_dot
  %i32v = trunc i64 %i to i32
  %b0 = icmp eq i32 %best, 0
  %i5 = icmp eq i32 %i32v, 5
  %skip_tie = and i1 %b0, %i5
  %ok_tie = xor i1 %skip_tie, true
  %take_eq = and i1 %eq, %ok_tie
  %take = or i1 %gt, %take_eq
  %best_n = select i1 %take, i32 %i32v, i32 %best
  %best_dot_n = select i1 %take, i64 %dot, i64 %best_dot
  br label %next
next:
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, 6
  br i1 %more, label %loop, label %done
done:
  ret i32 %best_n
}

define internal i64 @hex_facing_dot(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty) nounwind memory(read) {
entry:
  %delta = call %HexCube @hex_delta(i32 %fx, i32 %fy, i32 %tx, i32 %ty)
  %idx = call i32 @lml_hex_rem_euclid(i32 %facing, i32 6)
  %dir = zext i32 %idx to i64
  %dot = call i64 @hex_dot(%HexCube %delta, i64 %dir)
  ret i64 %dot
}

; API: Test whether a target is in the forward half-plane for the given facing.
define dso_local i32 @lml_hex_is_front(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty) nounwind memory(read) {
entry:
  %ex = icmp eq i32 %fx, %tx
  %ey = icmp eq i32 %fy, %ty
  %same = and i1 %ex, %ey
  br i1 %same, label %no, label %chk
no:
  ret i32 0
chk:
  %d = call i64 @hex_facing_dot(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty)
  %ok = icmp sge i64 %d, 0
  %res = zext i1 %ok to i32
  ret i32 %res
}

; API: Test whether a target is in the rear half-plane for the given facing.
define dso_local i32 @lml_hex_is_back(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty) nounwind memory(read) {
entry:
  %ex = icmp eq i32 %fx, %tx
  %ey = icmp eq i32 %fy, %ty
  %same = and i1 %ex, %ey
  br i1 %same, label %no, label %chk
no:
  ret i32 0
chk:
  %d = call i64 @hex_facing_dot(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty)
  %ok = icmp slt i64 %d, 0
  %res = zext i1 %ok to i32
  ret i32 %res
}

; API: Write the three forward directions to an array of three i32 values.
define dso_local void @lml_hex_front_dirs(i32 %facing, ptr captures(none) %out3) nounwind memory(argmem: write) {
entry:
  %d0 = call i32 @lml_hex_rotate(i32 %facing, i32 -1)
  %d1 = call i32 @lml_hex_rem_euclid(i32 %facing, i32 6)
  %d2 = call i32 @lml_hex_rotate(i32 %facing, i32 1)
  %p0 = getelementptr i32, ptr %out3, i64 0
  %p1 = getelementptr i32, ptr %out3, i64 1
  %p2 = getelementptr i32, ptr %out3, i64 2
  store i32 %d0, ptr %p0, align 4
  store i32 %d1, ptr %p1, align 4
  store i32 %d2, ptr %p2, align 4
  ret void
}

; API: Write the three rear directions to an array of three i32 values.
define dso_local void @lml_hex_back_dirs(i32 %facing, ptr captures(none) %out3) nounwind memory(argmem: write) {
entry:
  %d0 = call i32 @lml_hex_rotate(i32 %facing, i32 2)
  %d1 = call i32 @lml_hex_rotate(i32 %facing, i32 3)
  %d2 = call i32 @lml_hex_rotate(i32 %facing, i32 4)
  %p0 = getelementptr i32, ptr %out3, i64 0
  %p1 = getelementptr i32, ptr %out3, i64 1
  %p2 = getelementptr i32, ptr %out3, i64 2
  store i32 %d0, ptr %p0, align 4
  store i32 %d1, ptr %p1, align 4
  store i32 %d2, ptr %p2, align 4
  ret void
}

; One exact step of floor((i * delta + bias) / n). A cube component
; changes by at most n over the whole line, so a single carry suffices.
define internal { i64, i64 } @hex_advance(i64 %coord, i64 %error, i64 %delta, i64 %n) nounwind memory(none) alwaysinline {
entry:
  %sum = add nsw i64 %error, %delta
  %inc = icmp sge i64 %sum, %n
  %dec = icmp slt i64 %sum, 0
  %positive = zext i1 %inc to i64
  %negative = sext i1 %dec to i64
  %step = or i64 %positive, %negative
  %next = add nsw i64 %coord, %step
  %carry = mul nsw i64 %step, %n
  %remainder = sub nsw i64 %sum, %carry
  %p = insertvalue { i64, i64 } poison, i64 %next, 0
  %result = insertvalue { i64, i64 } %p, i64 %remainder, 1
  ret { i64, i64 } %result
}

; The count and prefix queries use the same bound for every shape.
define internal i32 @hex_output_len(i32 %total, ptr captures(address_is_null) %out, i32 %cap) nounwind memory(none) {
entry:
  %missing = icmp eq ptr %out, null
  %bound = call i32 @llvm.smin.i32(i32 %cap, i32 %total)
  %len = select i1 %missing, i32 0, i32 %bound
  ret i32 %len
}

; API: Trace both endpoints with side controlling tie breaks. Write up to out_cap pairs and return the full count, or 0 without writing if it exceeds INT_MAX.
define dso_local i32 @lml_hex_line(i32 %ax, i32 %ay, i32 %bx, i32 %by, i32 %side, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: write) {
entry:
  %delta = call %HexCube @hex_delta(i32 %ax, i32 %ay, i32 %bx, i32 %by)
  %n = call i64 @hex_length(%HexCube %delta)
  %too_long = icmp uge i64 %n, 2147483647
  br i1 %too_long, label %invalid, label %count
invalid:
  ret i32 0
count:
  %n32 = trunc i64 %n to i32
  %total = add nuw nsw i32 %n32, 1
  %len = call i32 @hex_output_len(i32 %total, ptr %out_buf, i32 %out_cap)
  %any = icmp sgt i32 %len, 0
  br i1 %any, label %write0, label %done
write0:
  %p0_y = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 0, i32 1
  store i32 %ax, ptr %out_buf, align 4
  store i32 %ay, ptr %p0_y, align 4
  %more_cells = icmp sgt i32 %len, 1
  br i1 %more_cells, label %prep, label %done
prep:
  %ca = call %HexCube @hex_cube(i32 %ax, i32 %ay)
  %ay0 = extractvalue %HexCube %ca, 1
  %az0 = extractvalue %HexCube %ca, 2
  %dy = extractvalue %HexCube %delta, 1
  %dz = extractvalue %HexCube %delta, 2
  ; At every step at least one cube coordinate is integral. The other
  ; two sum to an integer. The original side convention prefers y, then
  ; x, then z on a tie (reversed for a negative side). Round y and z
  ; oppositely at exact halves and recover x from x + y + z = 0.
  %pos_side = icmp sge i32 %side, 0
  %prev = sub nuw nsw i64 %n, 1
  %up = lshr i64 %n, 1
  %down = lshr i64 %prev, 1
  %bias_y = select i1 %pos_side, i64 %up, i64 %down
  %bias_z = select i1 %pos_side, i64 %down, i64 %up
  br label %loop
loop:
  %i = phi i32 [ 1, %prep ], [ %ni, %loop ]
  %y = phi i64 [ %ay0, %prep ], [ %ny, %loop ]
  %z = phi i64 [ %az0, %prep ], [ %nz, %loop ]
  %ey = phi i64 [ %bias_y, %prep ], [ %ry, %loop ]
  %ez = phi i64 [ %bias_z, %prep ], [ %rz, %loop ]
  %yp = call { i64, i64 } @hex_advance(i64 %y, i64 %ey, i64 %dy, i64 %n)
  %zp = call { i64, i64 } @hex_advance(i64 %z, i64 %ez, i64 %dz, i64 %n)
  %ny = extractvalue { i64, i64 } %yp, 0
  %ry = extractvalue { i64, i64 } %yp, 1
  %nz = extractvalue { i64, i64 } %zp, 0
  %rz = extractvalue { i64, i64 } %zp, 1
  %neg_y = sub nsw i64 0, %ny
  %nx = sub nsw i64 %neg_y, %nz
  %half = ashr i64 %nz, 1
  %column = add nsw i64 %nx, %half
  %cx = trunc i64 %column to i32
  %cy = trunc i64 %nz to i32
  %pair = insertvalue %struct.LmlIVec2 poison, i32 %cx, 0
  %cell = insertvalue %struct.LmlIVec2 %pair, i32 %cy, 1
  %i64 = zext i32 %i to i64
  %slot = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 %i64
  store %struct.LmlIVec2 %cell, ptr %slot, align 4
  %ni = add nuw nsw i32 %i, 1
  %more = icmp slt i32 %ni, %len
  br i1 %more, label %loop, label %done
done:
  ret i32 %total
}

; API: Enumerate a disk including its center. Write up to out_cap pairs and return the full count, or 0 without writing if it exceeds INT_MAX.
define dso_local i32 @lml_hex_area(i32 %cx, i32 %cy, i32 %radius, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: write) {
entry:
  ; 26754 is the largest r for which 1 + 3*r*(r+1) fits i32.
  %invalid = icmp ugt i32 %radius, 26754
  br i1 %invalid, label %ret0, label %count
ret0:
  ret i32 0
count:
  %r1 = add i32 %radius, 1
  %pairs = mul i32 %radius, %r1
  %around = mul i32 %pairs, 3
  %total = add i32 %around, 1
  %len = call i32 @hex_output_len(i32 %total, ptr %out_buf, i32 %out_cap)
  %any = icmp sgt i32 %len, 0
  br i1 %any, label %init, label %done
init:
  %c = call %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy)
  %cq = extractvalue %struct.LmlIVec2 %c, 0
  %cr = extractvalue %struct.LmlIVec2 %c, 1
  %neg_r = sub i32 0, %radius
  br label %outer
outer:
  %dr = phi i32 [ %neg_r, %init ], [ %ndr, %outer_end ]
  %cnt = phi i32 [ 0, %init ], [ %nicnt, %outer_end ]
  %t1 = sub i32 %neg_r, %dr
  %gt_min = icmp sgt i32 %neg_r, %t1
  %q_min = select i1 %gt_min, i32 %neg_r, i32 %t1
  %t2 = sub i32 %radius, %dr
  %lt_max = icmp slt i32 %radius, %t2
  %q_max = select i1 %lt_max, i32 %radius, i32 %t2
  br label %inner
inner:
  %dq = phi i32 [ %q_min, %outer ], [ %ndq, %inner_next ]
  %icnt = phi i32 [ %cnt, %outer ], [ %nicnt, %inner_next ]
  %nq = add i32 %cq, %dq
  %nr = add i32 %cr, %dr
  %cell = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %nq, i32 %nr)
  %idx64 = zext i32 %icnt to i64
  %slot = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 %idx64
  store %struct.LmlIVec2 %cell, ptr %slot, align 4
  %nicnt = add nuw nsw i32 %icnt, 1
  %filled = icmp eq i32 %nicnt, %len
  br i1 %filled, label %done, label %inner_next
inner_next:
  %ndq = add i32 %dq, 1
  %imore = icmp sle i32 %ndq, %q_max
  br i1 %imore, label %inner, label %outer_end
outer_end:
  %ndr = add i32 %dr, 1
  br label %outer
done:
  ret i32 %total
}

; API: Enumerate the perimeter at radius. Write up to out_cap pairs and return the full count, or 0 without writing if it exceeds INT_MAX.
define dso_local i32 @lml_hex_ring(i32 %cx, i32 %cy, i32 %radius, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: readwrite) {
entry:
  %neg = icmp slt i32 %radius, 0
  br i1 %neg, label %ret0, label %chk_zero
chk_zero:
  %is0 = icmp eq i32 %radius, 0
  br i1 %is0, label %single, label %check
single:
  %one = call i32 @hex_output_len(i32 1, ptr %out_buf, i32 %out_cap)
  %write = icmp sgt i32 %one, 0
  br i1 %write, label %ws, label %rs
ws:
  %py = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 0, i32 1
  store i32 %cx, ptr %out_buf, align 4
  store i32 %cy, ptr %py, align 4
  br label %rs
rs:
  ret i32 1
check:
  ; INT_MAX / 6
  %too_many = icmp sgt i32 %radius, 357913941
  br i1 %too_many, label %ret0, label %count
ret0:
  ret i32 0
count:
  %total = mul i32 %radius, 6
  %len = call i32 @hex_output_len(i32 %total, ptr %out_buf, i32 %out_cap)
  %any = icmp sgt i32 %len, 0
  br i1 %any, label %multi, label %done
multi:
  %c = call %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy)
  %cq = extractvalue %struct.LmlIVec2 %c, 0
  %cr = extractvalue %struct.LmlIVec2 %c, 1
  ; DIR_NW = 4 -> axial (0, -1)
  %sr = sub i32 %cr, %radius
  br label %dloop
dloop:
  %d = phi i64 [ 0, %multi ], [ %nd, %dnext ]
  %aq = phi i32 [ %cq, %multi ], [ %naq, %dnext ]
  %ar = phi i32 [ %sr, %multi ], [ %nar, %dnext ]
  %cnt = phi i32 [ 0, %multi ], [ %nscnt, %dnext ]
  %pdx = getelementptr [6 x i32], ptr @g_hex_ax_dx, i64 0, i64 %d
  %pdy = getelementptr [6 x i32], ptr @g_hex_ax_dy, i64 0, i64 %d
  %dx = load i32, ptr %pdx, align 4
  %dy = load i32, ptr %pdy, align 4
  br label %sloop
sloop:
  %s = phi i32 [ 0, %dloop ], [ %ns, %snext ]
  %saq = phi i32 [ %aq, %dloop ], [ %naq, %snext ]
  %sar = phi i32 [ %ar, %dloop ], [ %nar, %snext ]
  %scnt = phi i32 [ %cnt, %dloop ], [ %nscnt, %snext ]
  %cell = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %saq, i32 %sar)
  %idx64 = zext i32 %scnt to i64
  %slot = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 %idx64
  store %struct.LmlIVec2 %cell, ptr %slot, align 4
  %nscnt = add nuw nsw i32 %scnt, 1
  %filled = icmp eq i32 %nscnt, %len
  br i1 %filled, label %done, label %snext
snext:
  %naq = add i32 %saq, %dx
  %nar = add i32 %sar, %dy
  %ns = add i32 %s, 1
  %smore = icmp slt i32 %ns, %radius
  br i1 %smore, label %sloop, label %dnext
dnext:
  %nd = add i64 %d, 1
  br label %dloop
done:
  ret i32 %total
}

define internal i32 @hex_field_find(ptr captures(none) %f, i32 %cx, i32 %cy) nounwind memory(read) {
entry:
  %p_ht = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 7
  %p_mask = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 9
  %p_ord = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 4
  %ht = load ptr, ptr %p_ht, align 8
  %mask = load i32, ptr %p_mask, align 4
  %ord = load ptr, ptr %p_ord, align 8
  %is_null = icmp eq ptr %ht, null
  br i1 %is_null, label %miss, label %start
start:
  %h64 = call i64 @hex_cell_hash(i32 %cx, i32 %cy)
  %h32 = trunc i64 %h64 to i32
  %s0 = and i32 %h32, %mask
  br label %probe
probe:
  %s = phi i32 [ %s0, %start ], [ %ns, %cont ]
  %s64 = zext i32 %s to i64
  %sp = getelementptr i32, ptr %ht, i64 %s64
  %idx = load i32, ptr %sp, align 4
  %empty = icmp slt i32 %idx, 0
  br i1 %empty, label %miss, label %cmp
cmp:
  %idx64 = zext i32 %idx to i64
  %cp = getelementptr %struct.LmlIVec2, ptr %ord, i64 %idx64
  %px = getelementptr %struct.LmlIVec2, ptr %cp, i64 0, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %cp, i64 0, i32 1
  %ex = load i32, ptr %px, align 4
  %ey = load i32, ptr %py, align 4
  %mx = icmp eq i32 %ex, %cx
  %my = icmp eq i32 %ey, %cy
  %match = and i1 %mx, %my
  br i1 %match, label %hit, label %cont
hit:
  ret i32 %idx
cont:
  %sp1 = add i32 %s, 1
  %ns = and i32 %sp1, %mask
  br label %probe
miss:
  ret i32 -1
}

define internal void @hex_field_rehash(ptr captures(none) %f, i32 %new_cap) nounwind {
entry:
  %p_len = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 2
  %p_ord = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 4
  %p_ht = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 7
  %p_hcap = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 8
  %p_mask = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 9
  %nc64 = zext i32 %new_cap to i64
  %bytes = mul i64 %nc64, 4
  %nht = call ptr @lml_alloc(i64 %bytes)
  %ok = icmp ne ptr %nht, null
  br i1 %ok, label %init_ht, label %done
init_ht:
  %m = call ptr @memset(ptr %nht, i32 255, i64 %bytes)
  %nmask = sub i32 %new_cap, 1
  %old_ht = load ptr, ptr %p_ht, align 8
  %len = load i32, ptr %p_len, align 4
  %ord = load ptr, ptr %p_ord, align 8
  %has_len = icmp sgt i32 %len, 0
  br i1 %has_len, label %ins_loop, label %finish
ins_loop:
  %i = phi i32 [ 0, %init_ht ], [ %ni, %ins_next ]
  %i64 = zext i32 %i to i64
  %cp = getelementptr %struct.LmlIVec2, ptr %ord, i64 %i64
  %px = getelementptr %struct.LmlIVec2, ptr %cp, i64 0, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %cp, i64 0, i32 1
  %cx = load i32, ptr %px, align 4
  %cy = load i32, ptr %py, align 4
  %h64 = call i64 @hex_cell_hash(i32 %cx, i32 %cy)
  %h32 = trunc i64 %h64 to i32
  %s0 = and i32 %h32, %nmask
  br label %probe
probe:
  %s = phi i32 [ %s0, %ins_loop ], [ %ns, %pcont ]
  %s64 = zext i32 %s to i64
  %sp = getelementptr i32, ptr %nht, i64 %s64
  %cur = load i32, ptr %sp, align 4
  %empty = icmp slt i32 %cur, 0
  br i1 %empty, label %put, label %pcont
put:
  store i32 %i, ptr %sp, align 4
  br label %ins_next
pcont:
  %sp1 = add i32 %s, 1
  %ns = and i32 %sp1, %nmask
  br label %probe
ins_next:
  %ni = add i32 %i, 1
  %more = icmp slt i32 %ni, %len
  br i1 %more, label %ins_loop, label %finish
finish:
  call void @lml_free(ptr %old_ht)
  store ptr %nht, ptr %p_ht, align 8
  store i32 %new_cap, ptr %p_hcap, align 4
  store i32 %nmask, ptr %p_mask, align 4
  br label %done
done:
  ret void
}

define internal i32 @hex_field_upsert(ptr captures(none) %f, i32 %cx, i32 %cy, i32 %cost, i32 %prev_x, i32 %prev_y) nounwind {
entry:
  %existing = call i32 @hex_field_find(ptr %f, i32 %cx, i32 %cy)
  %found = icmp sge i32 %existing, 0
  br i1 %found, label %update, label %insert
update:
  %p_cost_u = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 5
  %p_prev_u = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 6
  %cost_u = load ptr, ptr %p_cost_u, align 8
  %prev_u = load ptr, ptr %p_prev_u, align 8
  %e64 = zext i32 %existing to i64
  %cu_p = getelementptr i32, ptr %cost_u, i64 %e64
  store i32 %cost, ptr %cu_p, align 4
  %pu_x = getelementptr %struct.LmlIVec2, ptr %prev_u, i64 %e64, i32 0
  %pu_y = getelementptr %struct.LmlIVec2, ptr %prev_u, i64 %e64, i32 1
  store i32 %prev_x, ptr %pu_x, align 4
  store i32 %prev_y, ptr %pu_y, align 4
  ret i32 %existing
insert:
  %p_len = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 2
  %p_cap = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 3
  %p_ord = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 4
  %p_cost = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 5
  %p_prev = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 6
  %p_ht = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 7
  %p_hcap = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 8
  %p_mask = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 9
  %len = load i32, ptr %p_len, align 4
  %cap = load i32, ptr %p_cap, align 4
  %need_grow = icmp sge i32 %len, %cap
  br i1 %need_grow, label %grow, label %check_ht
grow:
  %zcap = icmp eq i32 %cap, 0
  %c2 = shl i32 %cap, 1
  %ncap = select i1 %zcap, i32 64, i32 %c2
  %nc64 = zext i32 %ncap to i64
  %b8 = mul i64 %nc64, 8
  %b4 = mul i64 %nc64, 4
  %o_ord = load ptr, ptr %p_ord, align 8
  %o_cost = load ptr, ptr %p_cost, align 8
  %o_prev = load ptr, ptr %p_prev, align 8
  ; Publish successful reallocations immediately: a later failure must not leave dangling pointers.
  %n_ord = call ptr @lml_realloc(ptr %o_ord, i64 %b8)
  %ok_ord = icmp ne ptr %n_ord, null
  br i1 %ok_ord, label %save_ord, label %fail
save_ord:
  store ptr %n_ord, ptr %p_ord, align 8
  %n_cost = call ptr @lml_realloc(ptr %o_cost, i64 %b4)
  %ok_cost = icmp ne ptr %n_cost, null
  br i1 %ok_cost, label %save_cost, label %fail
save_cost:
  store ptr %n_cost, ptr %p_cost, align 8
  %n_prev = call ptr @lml_realloc(ptr %o_prev, i64 %b8)
  %ok_prev = icmp ne ptr %n_prev, null
  br i1 %ok_prev, label %save_prev, label %fail
save_prev:
  store ptr %n_prev, ptr %p_prev, align 8
  store i32 %ncap, ptr %p_cap, align 4
  br label %check_ht
check_ht:
  %hcap = load i32, ptr %p_hcap, align 4
  %len2 = shl i32 %len, 1
  %need_rh = icmp sge i32 %len2, %hcap
  br i1 %need_rh, label %rehash, label %store_item
rehash:
  %zh = icmp eq i32 %hcap, 0
  %h2 = shl i32 %hcap, 1
  %nhcap = select i1 %zh, i32 128, i32 %h2
  call void @hex_field_rehash(ptr %f, i32 %nhcap)
  %grown = load i32, ptr %p_hcap, align 4
  %ready = icmp eq i32 %grown, %nhcap
  br i1 %ready, label %store_item, label %fail
store_item:
  %ord = load ptr, ptr %p_ord, align 8
  %costs = load ptr, ptr %p_cost, align 8
  %prevs = load ptr, ptr %p_prev, align 8
  %ht = load ptr, ptr %p_ht, align 8
  %mask = load i32, ptr %p_mask, align 4
  %idx64 = zext i32 %len to i64
  %ox = getelementptr %struct.LmlIVec2, ptr %ord, i64 %idx64, i32 0
  %oy = getelementptr %struct.LmlIVec2, ptr %ord, i64 %idx64, i32 1
  store i32 %cx, ptr %ox, align 4
  store i32 %cy, ptr %oy, align 4
  %cp = getelementptr i32, ptr %costs, i64 %idx64
  store i32 %cost, ptr %cp, align 4
  %px = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %idx64, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %idx64, i32 1
  store i32 %prev_x, ptr %px, align 4
  store i32 %prev_y, ptr %py, align 4
  %h64 = call i64 @hex_cell_hash(i32 %cx, i32 %cy)
  %h32 = trunc i64 %h64 to i32
  %s0 = and i32 %h32, %mask
  br label %probe
probe:
  %s = phi i32 [ %s0, %store_item ], [ %ns, %pcont ]
  %s64 = zext i32 %s to i64
  %sp = getelementptr i32, ptr %ht, i64 %s64
  %cur = load i32, ptr %sp, align 4
  %empty = icmp slt i32 %cur, 0
  br i1 %empty, label %put, label %pcont
put:
  store i32 %len, ptr %sp, align 4
  %nlen = add i32 %len, 1
  store i32 %nlen, ptr %p_len, align 4
  ret i32 %len
pcont:
  %sp1 = add i32 %s, 1
  %ns = and i32 %sp1, %mask
  br label %probe
fail:
  ret i32 -1
}

define internal i32 @hex_bucket_push(ptr captures(none) %bp_arr, ptr captures(none) %bp_cnt, ptr captures(none) %bp_cap, i32 %bucket_idx, i32 %cx, i32 %cy) nounwind {
entry:
  ; Bound Dial buckets to <= 1M entries (16 MiB outer array) to prevent OOM DoS.
  %oob = icmp ugt i32 %bucket_idx, 1048576
  br i1 %oob, label %fail, label %chk_outer
chk_outer:
  %cnt = load i32, ptr %bp_cnt, align 4
  %cap = load i32, ptr %bp_cap, align 4
  %need_outer = icmp sge i32 %bucket_idx, %cap
  br i1 %need_outer, label %grow_outer, label %ensure_cnt
grow_outer:
  %old_arr = load ptr, ptr %bp_arr, align 8
  %b1 = add i32 %bucket_idx, 1
  %c2 = shl i32 %cap, 1
  %z = icmp eq i32 %cap, 0
  %c_base0 = select i1 %z, i32 16, i32 %c2
  %c_hi = icmp ugt i32 %c_base0, 1048577
  %c_base = select i1 %c_hi, i32 1048577, i32 %c_base0
  %lt = icmp slt i32 %c_base, %b1
  %ncap = select i1 %lt, i32 %b1, i32 %c_base
  %nc64 = zext i32 %ncap to i64
  %nbytes = mul i64 %nc64, 16 ; sizeof(lmlHexBucket) = 16
  %narr = call ptr @lml_realloc(ptr %old_arr, i64 %nbytes)
  %ok = icmp ne ptr %narr, null
  br i1 %ok, label %zero_new, label %fail
zero_new:
  %old_off64 = zext i32 %cap to i64
  %old_ptr = getelementptr %struct.LmlHexBucket, ptr %narr, i64 %old_off64
  %diff_i = sub i32 %ncap, %cap
  %diff64 = zext i32 %diff_i to i64
  %zbytes = mul i64 %diff64, 16
  %mz = call ptr @memset(ptr %old_ptr, i32 0, i64 %zbytes)
  store ptr %narr, ptr %bp_arr, align 8
  store i32 %ncap, ptr %bp_cap, align 4
  br label %ensure_cnt
ensure_cnt:
  %b1b = add i32 %bucket_idx, 1
  %gt = icmp sgt i32 %b1b, %cnt
  br i1 %gt, label %upd_cnt, label %push_inner
upd_cnt:
  store i32 %b1b, ptr %bp_cnt, align 4
  br label %push_inner
push_inner:
  %arr = load ptr, ptr %bp_arr, align 8
  %bi64 = zext i32 %bucket_idx to i64
  %bptr = getelementptr %struct.LmlHexBucket, ptr %arr, i64 %bi64
  %ip_items = getelementptr %struct.LmlHexBucket, ptr %bptr, i64 0, i32 0
  %ip_len = getelementptr %struct.LmlHexBucket, ptr %bptr, i64 0, i32 1
  %ip_cap = getelementptr %struct.LmlHexBucket, ptr %bptr, i64 0, i32 2
  %ilen = load i32, ptr %ip_len, align 4
  %icap = load i32, ptr %ip_cap, align 4
  %igrow = icmp sge i32 %ilen, %icap
  br i1 %igrow, label %grow_in, label %store_in
grow_in:
  %icap_ov = icmp sge i32 %icap, 134217728
  br i1 %icap_ov, label %fail, label %grow_in_ok
grow_in_ok:
  %oitems = load ptr, ptr %ip_items, align 8
  %iz = icmp eq i32 %icap, 0
  %ic2 = shl i32 %icap, 1
  %nicap = select i1 %iz, i32 16, i32 %ic2
  %nic64 = zext i32 %nicap to i64
  %ibytes = mul i64 %nic64, 8
  %nitems = call ptr @lml_realloc(ptr %oitems, i64 %ibytes)
  %iok = icmp ne ptr %nitems, null
  br i1 %iok, label %save_in, label %fail
save_in:
  store ptr %nitems, ptr %ip_items, align 8
  store i32 %nicap, ptr %ip_cap, align 4
  br label %store_in
store_in:
  %items = load ptr, ptr %ip_items, align 8
  %ii64 = zext i32 %ilen to i64
  %px = getelementptr %struct.LmlIVec2, ptr %items, i64 %ii64, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %items, i64 %ii64, i32 1
  store i32 %cx, ptr %px, align 4
  store i32 %cy, ptr %py, align 4
  %nilen = add i32 %ilen, 1
  store i32 %nilen, ptr %ip_len, align 4
  ret i32 1
fail:
  ret i32 0
}

; API: Initialize a fresh empty field at the specified origin, without allocating nodes.
define dso_local void @lml_hex_field_init(ptr captures(none) %f, i32 %sx, i32 %sy) nounwind memory(argmem: write) {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %f, i8 0, i64 56, i1 false)
  %p0 = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 0
  %p1 = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 1
  store i32 %sx, ptr %p0, align 4
  store i32 %sy, ptr %p1, align 4
  ret void
}

; API: Release storage owned by an initialized movement field.
define dso_local void @lml_hex_field_free(ptr captures(none) %f) nounwind {
entry:
  %p_ord = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 4
  %p_cost = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 5
  %p_prev = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 6
  %p_ht = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 7
  %ord = load ptr, ptr %p_ord, align 8
  %cost = load ptr, ptr %p_cost, align 8
  %prev = load ptr, ptr %p_prev, align 8
  %ht = load ptr, ptr %p_ht, align 8
  call void @lml_free(ptr %ord)
  call void @lml_free(ptr %cost)
  call void @lml_free(ptr %prev)
  call void @lml_free(ptr %ht)
  call void @llvm.memset.p0.i64(ptr align 8 %f, i8 0, i64 56, i1 false)
  ret void
}

; API: Return 1 if an offset cell has a record in the field, otherwise zero.
define dso_local i32 @lml_hex_field_has(ptr captures(none) %f, i32 %cx, i32 %cy) nounwind memory(read) {
entry:
  %idx = call i32 @hex_field_find(ptr %f, i32 %cx, i32 %cy)
  %ok = icmp sge i32 %idx, 0
  %res = zext i1 %ok to i32
  ret i32 %res
}

; API: Retrieve the accumulated cost of a reachable cell, or -1 if absent.
define dso_local i32 @lml_hex_field_cost_to(ptr captures(none) %f, i32 %cx, i32 %cy) nounwind memory(read) {
entry:
  %idx = call i32 @hex_field_find(ptr %f, i32 %cx, i32 %cy)
  %ok = icmp sge i32 %idx, 0
  br i1 %ok, label %hit, label %miss
hit:
  %p_cost = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 5
  %costs = load ptr, ptr %p_cost, align 8
  %i64 = zext i32 %idx to i64
  %cp = getelementptr i32, ptr %costs, i64 %i64
  %v = load i32, ptr %cp, align 4
  ret i32 %v
miss:
  ret i32 -1
}

; API: Recover a route excluding the source. Use a buffer of out_cap cell pairs. Return zero if absent or at the source.
define dso_local i32 @lml_hex_field_path_to(ptr captures(none) %f, i32 %gx, i32 %gy, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind {
entry:
  %idx0 = call i32 @hex_field_find(ptr %f, i32 %gx, i32 %gy)
  %miss = icmp slt i32 %idx0, 0
  br i1 %miss, label %ret0, label %walk_prep
ret0:
  ret i32 0
walk_prep:
  %p_sx = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 0
  %p_sy = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 1
  %p_prev = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 6
  %stx = load i32, ptr %p_sx, align 4
  %sty = load i32, ptr %p_sy, align 4
  %prevs = load ptr, ptr %p_prev, align 8
  br label %count_loop
count_loop:
  %ax = phi i32 [ %gx, %walk_prep ], [ %nx, %count_adv ]
  %ay = phi i32 [ %gy, %walk_prep ], [ %ny, %count_adv ]
  %cnt = phi i32 [ 0, %walk_prep ], [ %ncnt, %count_adv ]
  %ex = icmp eq i32 %ax, %stx
  %ey = icmp eq i32 %ay, %sty
  %at_start = and i1 %ex, %ey
  br i1 %at_start, label %fill_check, label %count_step
count_step:
  %idx = call i32 @hex_field_find(ptr %f, i32 %ax, i32 %ay)
  %bad = icmp slt i32 %idx, 0
  br i1 %bad, label %ret0, label %count_adv
count_adv:
  %i64 = zext i32 %idx to i64
  %px = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %i64, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %i64, i32 1
  %nx = load i32, ptr %px, align 4
  %ny = load i32, ptr %py, align 4
  %ncnt = add i32 %cnt, 1
  %guard = icmp sgt i32 %ncnt, 16384
  br i1 %guard, label %ret0, label %count_loop
fill_check:
  %has_out = icmp ne ptr %out_buf, null
  %pos_cap = icmp sgt i32 %out_cap, 0
  %pos_cnt = icmp sgt i32 %cnt, 0
  %d1 = and i1 %has_out, %pos_cap
  %do_fill = and i1 %d1, %pos_cnt
  br i1 %do_fill, label %fill_loop, label %done
fill_loop:
  %fx = phi i32 [ %gx, %fill_check ], [ %fnx, %fill_next ]
  %fy = phi i32 [ %gy, %fill_check ], [ %fny, %fill_next ]
  %pos = phi i32 [ %cnt, %fill_check ], [ %npos, %fill_next ]
  %npos = sub i32 %pos, 1
  %in_cap = icmp slt i32 %npos, %out_cap
  br i1 %in_cap, label %fill_store, label %fill_adv
fill_store:
  %pi64 = zext i32 %npos to i64
  %ox = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 %pi64, i32 0
  %oy = getelementptr %struct.LmlIVec2, ptr %out_buf, i64 %pi64, i32 1
  store i32 %fx, ptr %ox, align 4
  store i32 %fy, ptr %oy, align 4
  br label %fill_adv
fill_adv:
  %zero_pos = icmp eq i32 %npos, 0
  br i1 %zero_pos, label %done, label %fill_next
fill_next:
  %fidx = call i32 @hex_field_find(ptr %f, i32 %fx, i32 %fy)
  %fi64 = zext i32 %fidx to i64
  %fpx = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %fi64, i32 0
  %fpy = getelementptr %struct.LmlIVec2, ptr %prevs, i64 %fi64, i32 1
  %fnx = load i32, ptr %fpx, align 4
  %fny = load i32, ptr %fpy, align 4
  br label %fill_loop
done:
  ret i32 %cnt
}

; API: Build a fresh weighted field up to a budget or goal. The step cost callback takes four coordinates and ctx. Negative cost blocks an edge. Free the resulting field.
define dso_local void @lml_hex_flood(i32 %sx, i32 %sy, i32 %budget, ptr %step_cost_fn, ptr %ctx, i32 %gx, i32 %gy, ptr captures(none) %out_field) nounwind {
entry:
  %b_arr = alloca ptr, align 8
  %b_cnt = alloca i32, align 4
  %b_cap = alloca i32, align 4
  store ptr null, ptr %b_arr, align 8
  store i32 0, ptr %b_cnt, align 4
  store i32 0, ptr %b_cap, align 4
  call void @lml_hex_field_init(ptr %out_field, i32 %sx, i32 %sy)
  %u0 = call i32 @hex_field_upsert(ptr %out_field, i32 %sx, i32 %sy, i32 0, i32 -9999, i32 -9999)
  %u0_ok = icmp sge i32 %u0, 0
  br i1 %u0_ok, label %push0, label %fail_oom
push0:
  %bp0 = call i32 @hex_bucket_push(ptr %b_arr, ptr %b_cnt, ptr %b_cap, i32 0, i32 %sx, i32 %sy)
  %bp0_ok = icmp ne i32 %bp0, 0
  br i1 %bp0_ok, label %outer, label %fail_oom
outer:
  %c = phi i32 [ 0, %push0 ], [ %nc, %outer_next ]
  %visited = phi i32 [ 0, %push0 ], [ %vis_end, %outer_next ]
  %bcnt_now = load i32, ptr %b_cnt, align 4
  %cmore = icmp slt i32 %c, %bcnt_now
  br i1 %cmore, label %inner_init, label %cleanup
inner_init:
  br label %inner
inner:
  %bi = phi i32 [ 0, %inner_init ], [ %nbi, %inner_next ]
  %vis = phi i32 [ %visited, %inner_init ], [ %vis_n, %inner_next ]
  %barr = load ptr, ptr %b_arr, align 8
  %c64 = zext i32 %c to i64
  %bptr = getelementptr %struct.LmlHexBucket, ptr %barr, i64 %c64
  %p_items = getelementptr %struct.LmlHexBucket, ptr %bptr, i64 0, i32 0
  %p_ilen = getelementptr %struct.LmlHexBucket, ptr %bptr, i64 0, i32 1
  %ilen = load i32, ptr %p_ilen, align 4
  %imore = icmp slt i32 %bi, %ilen
  br i1 %imore, label %pop, label %outer_next
pop:
  %items = load ptr, ptr %p_items, align 8
  %bi64 = zext i32 %bi to i64
  %axp = getelementptr %struct.LmlIVec2, ptr %items, i64 %bi64, i32 0
  %ayp = getelementptr %struct.LmlIVec2, ptr %items, i64 %bi64, i32 1
  %atx = load i32, ptr %axp, align 4
  %aty = load i32, ptr %ayp, align 4
  %cur_cost = call i32 @lml_hex_field_cost_to(ptr %out_field, i32 %atx, i32 %aty)
  %stale = icmp ne i32 %cur_cost, %c
  br i1 %stale, label %skip_stale, label %chk_goal
skip_stale:
  br label %inner_next
chk_goal:
  %gx_eq = icmp eq i32 %atx, %gx
  %gy_eq = icmp eq i32 %aty, %gy
  %at_goal = and i1 %gx_eq, %gy_eq
  br i1 %at_goal, label %cleanup, label %chk_lim
chk_lim:
  %vis1 = add i32 %vis, 1
  %over = icmp sgt i32 %vis1, 16384
  br i1 %over, label %cleanup, label %expand_init
expand_init:
  %a = call %struct.LmlIVec2 @lml_hex_to_axial(i32 %atx, i32 %aty)
  %aq = extractvalue %struct.LmlIVec2 %a, 0
  %ar = extractvalue %struct.LmlIVec2 %a, 1
  br label %dir_loop
dir_loop:
  %d = phi i64 [ 0, %expand_init ], [ %nd, %dir_next ]
  %pdx = getelementptr [6 x i32], ptr @g_hex_ax_dx, i64 0, i64 %d
  %pdy = getelementptr [6 x i32], ptr @g_hex_ax_dy, i64 0, i64 %d
  %dx = load i32, ptr %pdx, align 4
  %dy = load i32, ptr %pdy, align 4
  %nq = add i32 %aq, %dx
  %nr = add i32 %ar, %dy
  %to_v = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %nq, i32 %nr)
  %tox = extractvalue %struct.LmlIVec2 %to_v, 0
  %toy = extractvalue %struct.LmlIVec2 %to_v, 1
  %step = call i32 %step_cost_fn(i32 %atx, i32 %aty, i32 %tox, i32 %toy, ptr %ctx)
  %blocked = icmp slt i32 %step, 0
  br i1 %blocked, label %dir_next, label %chk_budget
chk_budget:
  %total = add i32 %c, %step
  %has_b = icmp sge i32 %budget, 0
  %over_b = icmp sgt i32 %total, %budget
  %outside = and i1 %has_b, %over_b
  ; The bucket index and its successor must both fit signed i32.
  %overflow = icmp uge i32 %total, 2147483647
  %drop = or i1 %outside, %overflow
  br i1 %drop, label %dir_next, label %chk_better
chk_better:
  %old_idx = call i32 @hex_field_find(ptr %out_field, i32 %tox, i32 %toy)
  %has_old = icmp sge i32 %old_idx, 0
  br i1 %has_old, label %cmp_old, label %relax
cmp_old:
  %old_c = call i32 @lml_hex_field_cost_to(ptr %out_field, i32 %tox, i32 %toy)
  %worse = icmp sle i32 %old_c, %total
  br i1 %worse, label %dir_next, label %relax
relax:
  %ui = call i32 @hex_field_upsert(ptr %out_field, i32 %tox, i32 %toy, i32 %total, i32 %atx, i32 %aty)
  %ui_ok = icmp sge i32 %ui, 0
  br i1 %ui_ok, label %relax_push, label %fail_oom
relax_push:
  %bpi = call i32 @hex_bucket_push(ptr %b_arr, ptr %b_cnt, ptr %b_cap, i32 %total, i32 %tox, i32 %toy)
  %bpi_ok = icmp ne i32 %bpi, 0
  br i1 %bpi_ok, label %dir_next, label %fail_oom
dir_next:
  %nd = add i64 %d, 1
  %dmore = icmp ult i64 %nd, 6
  br i1 %dmore, label %dir_loop, label %inner_next
inner_next:
  %vis_n = phi i32 [ %vis, %skip_stale ], [ %vis1, %dir_next ]
  %nbi = add i32 %bi, 1
  br label %inner
outer_next:
  %vis_end = phi i32 [ %vis, %inner ]
  %nc = add i32 %c, 1
  br label %outer
fail_oom:
  call void @lml_hex_field_free(ptr %out_field)
  call void @lml_hex_field_init(ptr %out_field, i32 %sx, i32 %sy)
  br label %cleanup
cleanup:
  %fcnt = load i32, ptr %b_cnt, align 4
  %farr = load ptr, ptr %b_arr, align 8
  %has_farr = icmp ne ptr %farr, null
  %has_fcnt = icmp sgt i32 %fcnt, 0
  %do_free_b = and i1 %has_farr, %has_fcnt
  br i1 %do_free_b, label %free_loop, label %free_outer
free_loop:
  %fi = phi i32 [ 0, %cleanup ], [ %nfi, %free_loop ]
  %fi64 = zext i32 %fi to i64
  %fbp = getelementptr %struct.LmlHexBucket, ptr %farr, i64 %fi64, i32 0
  %fitems = load ptr, ptr %fbp, align 8
  call void @lml_free(ptr %fitems)
  %nfi = add i32 %fi, 1
  %fmore = icmp slt i32 %nfi, %fcnt
  br i1 %fmore, label %free_loop, label %free_outer
free_outer:
  call void @lml_free(ptr %farr)
  ret void
}

; API: Sum step costs along path_len cell pairs from the specified origin. Negative cost indicates a blocked edge.
define dso_local i32 @lml_hex_path_cost(i32 %fx, i32 %fy, ptr captures(none) %path, i32 %path_len, ptr %step_cost_fn, ptr %ctx) nounwind {
entry:
  %empty = icmp sle i32 %path_len, 0
  br i1 %empty, label %ret0, label %loop
ret0:
  ret i32 0
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %next ]
  %ax = phi i32 [ %fx, %entry ], [ %tx, %next ]
  %ay = phi i32 [ %fy, %entry ], [ %ty, %next ]
  %total = phi i32 [ 0, %entry ], [ %ntotal, %next ]
  %i64 = zext i32 %i to i64
  %px = getelementptr %struct.LmlIVec2, ptr %path, i64 %i64, i32 0
  %py = getelementptr %struct.LmlIVec2, ptr %path, i64 %i64, i32 1
  %tx = load i32, ptr %px, align 4
  %ty = load i32, ptr %py, align 4
  %d = call i32 @lml_hex_distance(i32 %ax, i32 %ay, i32 %tx, i32 %ty)
  %adj = icmp eq i32 %d, 1
  br i1 %adj, label %cost, label %fail
cost:
  %st = call i32 %step_cost_fn(i32 %ax, i32 %ay, i32 %tx, i32 %ty, ptr %ctx)
  %remaining = sub i32 2147483647, %total
  %ok = icmp ule i32 %st, %remaining
  br i1 %ok, label %next, label %fail
next:
  %ntotal = add i32 %total, %st
  %ni = add i32 %i, 1
  %more = icmp slt i32 %ni, %path_len
  br i1 %more, label %loop, label %done
done:
  ret i32 %ntotal
fail:
  ret i32 -1
}

; API: Project a valid field to cols*rows i32 costs (-1 for absent cells) and parallel x/y arrays in visit order. Supply separate arrays with room for all cells. Return count or -1 for invalid dimensions.
define dso_local i32 @lml_hex_field_to_grid(ptr %f, i32 %cols, i32 %rows, ptr %costs, ptr %ox, ptr %oy) nounwind {
entry:
  %c = zext i32 %cols to i64
  %r = zext i32 %rows to i64
  %t64 = mul i64 %c, %r
  %size = icmp ule i64 %t64, 2147483647
  %valid = icmp ne i64 %t64, 0
  %ok = and i1 %size, %valid
  br i1 %ok, label %init, label %fail
fail:
  ret i32 -1
init:
  %tb = mul i64 %t64, 4
  %mz = call ptr @memset(ptr %costs, i32 255, i64 %tb)
  %flp = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 2
  %fop = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 4
  %fcp = getelementptr %struct.LmlHexField, ptr %f, i64 0, i32 5
  %fl = load i32, ptr %flp, align 4
  %fo = load ptr, ptr %fop, align 8
  %fc = load ptr, ptr %fcp, align 8
  br label %loop
loop:
  %i = phi i32 [ 0, %init ], [ %ni, %next ]
  %cnt = phi i32 [ 0, %init ], [ %ncnt, %next ]
  %lt = icmp slt i32 %i, %fl
  br i1 %lt, label %body, label %done
body:
  %i64 = zext i32 %i to i64
  %xp = getelementptr %struct.LmlIVec2, ptr %fo, i64 %i64, i32 0
  %yp = getelementptr %struct.LmlIVec2, ptr %fo, i64 %i64, i32 1
  %cp = getelementptr i32, ptr %fc, i64 %i64
  %cx = load i32, ptr %xp, align 4
  %cy = load i32, ptr %yp, align 4
  %cv = load i32, ptr %cp, align 4
  %x0 = icmp sge i32 %cx, 0
  %y0 = icmp sge i32 %cy, 0
  %x1 = icmp slt i32 %cx, %cols
  %y1 = icmp slt i32 %cy, %rows
  %a0 = and i1 %x0, %y0
  %a1 = and i1 %x1, %y1
  %in = and i1 %a0, %a1
  br i1 %in, label %put, label %skip
put:
  %ry = mul i32 %cy, %cols
  %gi = add i32 %ry, %cx
  %gi64 = zext i32 %gi to i64
  %gc = getelementptr i32, ptr %costs, i64 %gi64
  store i32 %cv, ptr %gc, align 4
  %c64 = zext i32 %cnt to i64
  %oxp = getelementptr i32, ptr %ox, i64 %c64
  %oyp = getelementptr i32, ptr %oy, i64 %c64
  store i32 %cx, ptr %oxp, align 4
  store i32 %cy, ptr %oyp, align 4
  %cnt1 = add i32 %cnt, 1
  br label %next
skip:
  br label %next
next:
  %ncnt = phi i32 [ %cnt1, %put ], [ %cnt, %skip ]
  %ni = add i32 %i, 1
  br label %loop
done:
  ret i32 %cnt
}
