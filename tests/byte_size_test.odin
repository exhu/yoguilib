package tests

import "core:testing"

import yg "../yoguilib"

@(test)
test_format_byte_size :: proc(t: ^testing.T) {
	cases := []struct {
		bytes: u64,
		text:  string,
	} {
		{0, "0 B"},
		{1023, "1023 B"},
		{1024, "1 KiB"},
		{3082, "3 KiB"},
		{1536, "1.5 KiB"},
		{10200, "10 KiB"},
		{1048575, "1 MiB"},
		{1288490189, "1.2 GiB"},
		{1 << 40, "1 TiB"},
		{max(u64), "16 EiB"},
	}
	for c in cases {
		testing.expect_value(t, yg.format_byte_size(c.bytes), c.text)
	}
}
