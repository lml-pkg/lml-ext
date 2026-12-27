# lml-ext/bitmap

`LmlBitmap` borrows four pointers: a sorted glyph array, an i32 count, a fallback glyph and the bitmap bytes. Each 16-byte `LmlBakedGlyph` contains a Unicode scalar (i32), width and height (u8), signed x and y bearings (i8), pen advance (u8), three reserved bytes, and an i32 byte offset. Pack pixels continuously in row-major order, low bit first; start each glyph on a new byte. Supply validated, immutable tables; no fonts are bundled.

Draw onto a `LmlFrameBuffer`. For width and wrapping pass `@lml_bitmap_lookup` and the table as context, or provide a read-only `ptr(ptr context, i32 scalar)` callback returning a valid glyph. The line callback `void(ptr output, ptr line)` must copy the temporary NUL-terminated line before returning. Input is UTF-8; wrapping uses ASCII space as a word separator and splits long words at scalar boundaries. A glyph wider than the line gets a line of its own. The reported width saturates at 2,147,483,647 pixels. Wrapping still breaks a longer run at that limit.

`lml_bitmap_prefix` returns a UTF-8 byte boundary. `lml_bitmap_fit` also reserves room for up to two trailing periods and writes the count separately so the caller can normalize text before appending them. For `lml_bitmap_align`, pass the unscaled width and a positive scale; alignment 0/1/2 is left/center/right.
