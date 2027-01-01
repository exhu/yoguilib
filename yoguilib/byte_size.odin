package yoguilib

import "core:math"
import "core:strconv"
import "core:strings"

// A byte count in IEC units, e.g. "17 B", "3 KiB" or "1.2 GiB".
format_byte_size :: proc(
	bytes: u64,
	allocator := context.temp_allocator,
	loc := #caller_location,
) -> string {
	// half to even, as `printf` rounds
	round :: proc(x: f64) -> u64 {
		whole := math.floor(x)
		n := u64(whole)
		if x - whole > 0.5 || (x - whole == 0.5 && n % 2 == 1) {
			n += 1
		}
		return n
	}
	units := [?]string{"B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB"}
	value := f64(bytes)
	unit := 0
	// not 1024: "1023.7 KiB" would be rounded to "1024 KiB"
	for value >= 1023.5 && unit + 1 < len(units) {
		value /= 1024
		unit += 1
	}
	whole, tenth: u64
	if value < 9.95 {
		tenths := round(value * 10)
		whole, tenth = tenths / 10, tenths % 10
	} else {
		whole = round(value)
	}
	b := strings.builder_make(0, 16, allocator, loc)
	buf: [24]u8
	strings.write_string(&b, strconv.write_uint(buf[:], whole, 10))
	if tenth != 0 {
		strings.write_byte(&b, '.')
		strings.write_byte(&b, '0' + u8(tenth))
	}
	strings.write_byte(&b, ' ')
	strings.write_string(&b, units[unit])
	return strings.to_string(b)
}
