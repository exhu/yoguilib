package main

import "core:os"
import "core:testing"

@(test)
test_options_parse :: proc(t: ^testing.T) {
	video, _ := page_find("video")
	none, err := options_parse({})
	testing.expect_value(t, err, Options_Error{})
	testing.expect_value(t, none, Options{page = video})

	dialogs, _ := page_find("filedialog")
	all, all_err := options_parse(
		{
			"--screenshot",
			"a.png",
			"--page",
			"filedialog",
			"--quit-after",
			"30",
		},
	)
	testing.expect_value(t, all_err, Options_Error{})
	testing.expect_value(t, all, Options{dialogs, "a.png", 30})

	rejected :: proc(t: ^testing.T, args: []string, want: Options_Error) {
		_, err := options_parse(args)
		testing.expect_value(t, err, want)
	}
	rejected(t, {"--page", "nope"}, {"unknown page:", "nope"})
	rejected(t, {"--help"}, {"unknown option:", "--help"})
	rejected(t, {"--page"}, {"missing value of", "--page"})
	rejected(t, {"--screenshot", ""}, {"missing value of", "--screenshot"})
	rejected(t, {"--quit-after", "x"}, {"invalid value of", "--quit-after"})
}

@(test)
test_file_written :: proc(t: ^testing.T) {
	dir, dir_err := os.make_directory_temp(
		"",
		"guidemo_shot_*",
		context.temp_allocator,
	)
	if !testing.expect(t, dir_err == nil) {
		return
	}
	defer os.remove_all(dir)
	path, _ := os.join_path({dir, "shot.png"}, context.temp_allocator)

	before, existed := file_time(path)
	testing.expect(t, !existed)
	testing.expect(t, !file_written(path, before, existed))
	testing.expect(t, os.write_entire_file(path, "x") == nil)
	testing.expect(t, file_written(path, before, existed))
	now, there := file_time(path)
	testing.expect(t, there && !file_written(path, now, there))
}
