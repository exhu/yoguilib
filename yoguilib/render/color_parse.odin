package render

import "core:strconv"
import "core:strings"

@(private = "file")
SPACES :: " \t\n\r\f"

// Decodes a CSS/hex color string: "transparent", `#RGB`, `#RGBA`,
// `#RRGGBB`, `#RRGGBBAA`, `rgb(...)` or `rgba(...)`.
color_parse :: proc(s: string) -> (color: Color, ok: bool) {
	t := strings.trim(s, SPACES)
	if len(t) == 0 {
		return
	}
	if strings.equal_fold(t, "transparent") {
		return {}, true
	}
	if t[0] == '#' {
		return color_parse_hex(t[1:])
	}
	if t[len(t) - 1] != ')' {
		return
	}
	for prefix in ([2]string{"rgb(", "rgba("}) {
		if len(t) > len(prefix) &&
		   strings.equal_fold(t[:len(prefix)], prefix) {
			return color_parse_rgb(t[len(prefix):len(t) - 1])
		}
	}
	return
}

// `color_parse` of a string which must be valid (a literal).
color_from_string :: proc(s: string) -> Color {
	color, ok := color_parse(s)
	assert(ok, "invalid color string")
	return color
}

@(private = "file")
color_parse_hex :: proc(hex: string) -> (color: Color, ok: bool) {
	n := len(hex)
	if n != 3 && n != 4 && n != 6 && n != 8 {
		return
	}
	d: [8]f32
	for i in 0 ..< n {
		switch c := hex[i]; c {
		case '0' ..= '9':
			d[i] = f32(c - '0')
		case 'a' ..= 'f':
			d[i] = f32(c - 'a' + 10)
		case 'A' ..= 'F':
			d[i] = f32(c - 'A' + 10)
		case:
			return
		}
	}
	color.a = 1
	if n <= 4 {
		for i in 0 ..< n {
			color[i] = d[i] / 15
		}
	} else {
		for i in 0 ..< n / 2 {
			color[i] = (d[i * 2] * 16 + d[i * 2 + 1]) / 255
		}
	}
	return color, true
}

@(private = "file")
Color_Token :: struct {
	value:   f64,
	percent: bool,
}

// A decimal number with optional fraction, exponent and `%`. Stricter than
// `strconv`, which also takes "inf", "1." or "0x1".
@(private = "file")
color_parse_token :: proc(s: string) -> (token: Color_Token, ok: bool) {
	digits :: proc(s: string, i: ^int) -> bool {
		start := i^
		for i^ < len(s) && s[i^] >= '0' && s[i^] <= '9' {
			i^ += 1
		}
		return i^ > start
	}
	sign :: proc(s: string, i: ^int) {
		if i^ < len(s) && (s[i^] == '+' || s[i^] == '-') {
			i^ += 1
		}
	}

	n := s
	if len(n) > 0 && n[len(n) - 1] == '%' {
		token.percent = true
		n = n[:len(n) - 1]
	}
	i := 0
	sign(n, &i)
	has_int := digits(n, &i)
	has_fraction := false
	if i < len(n) && n[i] == '.' {
		i += 1
		has_fraction = digits(n, &i)
		if !has_fraction {
			return
		}
	}
	if !has_int && !has_fraction {
		return
	}
	if i < len(n) && (n[i] == 'e' || n[i] == 'E') {
		i += 1
		sign(n, &i)
		if !digits(n, &i) {
			return
		}
	}
	if i != len(n) {
		return
	}
	// `ok` is false for a value out of range
	token.value = strconv.parse_f64(n) or_return
	if token.value > max(f64) || token.value < -max(f64) {
		return
	}
	return token, true
}

// A channel in [0, 1]; `full` is the number standing for 1.
@(private = "file")
color_channel :: proc(token: Color_Token, full: f64) -> f32 {
	top := 100 if token.percent else full
	return f32(clamp(token.value, 0, top)) / f32(top)
}

// The inside of `rgb(...)`: comma separated, or space separated with an
// optional `/ alpha`.
@(private = "file")
color_parse_rgb :: proc(inner: string) -> (color: Color, ok: bool) {
	tokens: [4]Color_Token
	count := 0
	rest := strings.trim(inner, SPACES)
	if strings.index_byte(rest, ',') >= 0 {
		for part in strings.split_by_byte_iterator(&rest, ',') {
			if count == 4 {
				return
			}
			trimmed := strings.trim(part, SPACES)
			tokens[count] = color_parse_token(trimmed) or_return
			count += 1
		}
		// the iterator skips the empty part after a trailing comma
		if strings.has_suffix(strings.trim(inner, SPACES), ",") {
			return
		}
		if count < 3 ||
		   tokens[0].percent != tokens[1].percent ||
		   tokens[1].percent != tokens[2].percent {
			return
		}
	} else {
		alpha := ""
		slash := strings.index_byte(rest, '/')
		if slash >= 0 {
			alpha = strings.trim(rest[slash + 1:], SPACES)
			rest = rest[:slash]
		}
		for {
			rest = strings.trim_left(rest, SPACES)
			if len(rest) == 0 {
				break
			}
			end := strings.index_any(rest, SPACES)
			if end < 0 {
				end = len(rest)
			}
			if count == 3 {
				return
			}
			tokens[count] = color_parse_token(rest[:end]) or_return
			count += 1
			rest = rest[end:]
		}
		if count != 3 {
			return
		}
		if slash >= 0 {
			tokens[3] = color_parse_token(alpha) or_return
			count = 4
		}
	}
	for i in 0 ..< 3 {
		color[i] = color_channel(tokens[i], 255)
	}
	color.a = color_channel(tokens[3], 1) if count == 4 else 1
	return color, true
}
