package yoguilib

// Small helpers for the observer lists.

@(private)
append_unique :: proc(list: ^[dynamic]$T, value: T) {
	for v in list {
		if v == value {
			return
		}
	}
	append(list, value)
}

// Removes the first `value`, keeping the order.
@(private)
remove_value :: proc(list: ^[dynamic]$T, value: T) -> bool {
	for v, i in list {
		if v == value {
			ordered_remove(list, i)
			return true
		}
	}
	return false
}
