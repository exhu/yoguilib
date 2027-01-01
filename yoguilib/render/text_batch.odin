// Glyph quads of consecutive text draws with the same texture and stencil
// clip state, submitted as one indexed draw.
package render

import "base:runtime"
import gl "vendor:OpenGL"

// 16-bit indices allow up to 16383.
MAX_TEXT_QUADS :: 2048

Text_Vertex :: struct {
	x, y:  f32,
	u, v:  f32,
	color: [4]u8,
}

Text_Batch :: struct {
	program:        u32,
	vao, vbo, ebo:  u32,
	// Allocated VBO size in bytes.
	capacity:       int,
	resolution_loc: i32,
	resolution:     Vec2_Cache,
	// `MAX_TEXT_QUADS` of four vertices, allocated on first use.
	vertices:       []Text_Vertex,
	// Queued quads; the state below is that of the queued ones.
	quads:          int,
	texture:        u32,
	stencil_clip:   bool,
	// Batches and quads submitted since creation.
	flushes:        int,
	flushed_quads:  int,
	allocator:      runtime.Allocator,
}

// Returns false if the program cannot be built.
text_batch_init :: proc(
	b: ^Text_Batch,
	programs: ^Program_Tracker,
	allocator := context.allocator,
) -> bool {
	b.allocator = allocator
	b.program = program_build(TEXT_VERT_SOURCE, TEXT_FRAG_SOURCE)
	if b.program == 0 {
		return false
	}
	b.resolution_loc = gl.GetUniformLocation(b.program, "uResolution")
	program_tracker_use(programs, b.program)
	gl.Uniform1i(gl.GetUniformLocation(b.program, "uTexture"), 0)

	gl.GenVertexArrays(1, &b.vao)
	gl.BindVertexArray(b.vao)
	gl.GenBuffers(1, &b.vbo)
	gl.BindBuffer(gl.ARRAY_BUFFER, b.vbo)
	stride := i32(size_of(Text_Vertex))
	gl.EnableVertexAttribArray(0)
	gl.VertexAttribPointer(0, 2, gl.FLOAT, false, stride, 0)
	gl.EnableVertexAttribArray(1)
	gl.VertexAttribPointer(
		1,
		2,
		gl.FLOAT,
		false,
		stride,
		offset_of(Text_Vertex, u),
	)
	gl.EnableVertexAttribArray(2)
	gl.VertexAttribPointer(
		2,
		4,
		gl.UNSIGNED_BYTE,
		true,
		stride,
		offset_of(Text_Vertex, color),
	)

	// two triangles per quad; the binding is part of the vertex array
	indices := make([]u16, MAX_TEXT_QUADS * 6, context.temp_allocator)
	corners := [6]u16{0, 1, 2, 2, 1, 3}
	for &index, i in indices {
		index = u16(i / 6 * 4) + corners[i % 6]
	}
	gl.GenBuffers(1, &b.ebo)
	gl.BindBuffer(gl.ELEMENT_ARRAY_BUFFER, b.ebo)
	gl.BufferData(
		gl.ELEMENT_ARRAY_BUFFER,
		len(indices) * size_of(u16),
		raw_data(indices),
		gl.STATIC_DRAW,
	)
	gl.BindVertexArray(0)
	gl.BindBuffer(gl.ARRAY_BUFFER, 0)
	return true
}

// Safe on a zeroed batch. Queued quads are dropped.
text_batch_destroy :: proc(b: ^Text_Batch) {
	gl.DeleteBuffers(1, &b.vbo)
	gl.DeleteBuffers(1, &b.ebo)
	gl.DeleteVertexArrays(1, &b.vao)
	gl.DeleteProgram(b.program)
	delete(b.vertices, b.allocator)
	b^ = {}
}

// True when `count` quads of this state cannot join the queued ones.
text_batch_needs_flush :: proc(
	b: ^Text_Batch,
	texture: u32,
	stencil_clip: bool,
	count := 1,
) -> bool {
	return(
		b.quads > 0 &&
		(b.texture != texture ||
				b.stencil_clip != stencil_clip ||
				b.quads + count > MAX_TEXT_QUADS) \
	)
}

// Queues one quad (top left, top right, bottom left, bottom right). Flush
// first if `text_batch_needs_flush`.
text_batch_push :: proc(
	b: ^Text_Batch,
	texture: u32,
	stencil_clip: bool,
	quad: [4]Text_Vertex,
) {
	assert(texture != 0)
	assert(!text_batch_needs_flush(b, texture, stencil_clip))
	if b.vertices == nil {
		b.vertices = make([]Text_Vertex, MAX_TEXT_QUADS * 4, b.allocator)
	}
	quad := quad
	copy(b.vertices[b.quads * 4:], quad[:])
	b.texture = texture
	b.stencil_clip = stencil_clip
	b.quads += 1
}

// Draws the queued quads; `logic_size` is that of the viewport.
text_batch_flush :: proc(
	b: ^Text_Batch,
	programs: ^Program_Tracker,
	logic_size: Point,
) {
	if b.quads == 0 {
		return
	}
	quads := b.quads
	b.quads = 0

	blend_straight()
	program_tracker_use(programs, b.program)
	vec2_cache_upload(
		&b.resolution,
		b.resolution_loc,
		logic_size,
		program_tracker_epoch(programs),
	)
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, b.texture)
	gl.BindVertexArray(b.vao)
	gl.BindBuffer(gl.ARRAY_BUFFER, b.vbo)
	buffer_upload_dynamic(
		&b.capacity,
		raw_data(b.vertices),
		quads * 4 * size_of(Text_Vertex),
	)
	if b.stencil_clip {
		stencil_begin_clip_test()
	}
	gl.DrawElements(gl.TRIANGLES, i32(quads * 6), gl.UNSIGNED_SHORT, nil)
	if b.stencil_clip {
		stencil_end()
	}
	gl.BindTexture(gl.TEXTURE_2D, 0)
	telemetry_text_draw(quads)
	b.flushes += 1
	b.flushed_quads += quads
}
