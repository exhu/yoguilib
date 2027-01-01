package render

// Embedded assets of the rendering pipeline. Everything here is a constant:
// what a program does not use does not get into its binary.

// Default UI font data (TTF), used when no font is given explicitly.
DEFAULT_FONT :: #load("../assets/fonts/GoogleSansCode-Regular.ttf")

@(private = "file")
GLSL_VERSION :: "#version 300 es\n"

// Common start of every vertex shader: `#version` (must come first) and the
// shared `logicToClip` helper. Vertex shader files omit `#version`.
VERT_PRELUDE ::
	GLSL_VERSION + #load("../assets/shaders/common/logic_to_clip.glsl", string)

// Common start of the fragment shaders using `sdRoundBox`; their files omit
// `#version` and the precision.
ROUND_BOX_FRAG_PRELUDE ::
	GLSL_VERSION +
	"precision highp float;\n" +
	#load("../assets/shaders/common/round_box.glsl", string)

COLOR_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/color.vert.glsl", string)
COLOR_FRAG_SOURCE :: #load("../assets/shaders/color.frag.glsl", string)

TEXTURE_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/texture.vert.glsl", string)
TEXTURE_FRAG_SOURCE :: #load("../assets/shaders/texture.frag.glsl", string)

// Video plane sampling and YUV to RGB; pairs with the texture vertex shader.
YUV_FRAG_SOURCE :: #load("../assets/shaders/yuv.frag.glsl", string)

TEXT_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/text.vert.glsl", string)
TEXT_FRAG_SOURCE :: #load("../assets/shaders/text.frag.glsl", string)

ROUND_RECT_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/roundrect.vert.glsl", string)
ROUND_RECT_FRAG_SOURCE ::
	ROUND_BOX_FRAG_PRELUDE +
	#load("../assets/shaders/roundrect.frag.glsl", string)

// Relief look; pairs with the round rect vertex shader.
RELIEF_FRAG_SOURCE ::
	ROUND_BOX_FRAG_PRELUDE +
	#load("../assets/shaders/relief.frag.glsl", string)

PAINT_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/paint.vert.glsl", string)
PAINT_FRAG_SOURCE :: #load("../assets/shaders/paint.frag.glsl", string)

BLUR_FRAG_SOURCE :: #load("../assets/shaders/blur.frag.glsl", string)

PATTERN_FRAG_SOURCE :: #load("../assets/shaders/pattern.frag.glsl", string)

// Vertex shader of the alpha-masked gradient/pattern program variants.
PAINT_MASK_VERT_SOURCE ::
	VERT_PRELUDE + #load("../assets/shaders/paint_mask.vert.glsl", string)

// The alpha-mask variants of the paint and pattern fragment shaders:
// `#define MASK 1` goes right after the `#version` line of the file.
@(private = "file")
MASK_PRELUDE :: GLSL_VERSION + "#define MASK 1\n"

#assert(PAINT_FRAG_SOURCE[:len(GLSL_VERSION)] == GLSL_VERSION)
#assert(PATTERN_FRAG_SOURCE[:len(GLSL_VERSION)] == GLSL_VERSION)

PAINT_MASK_FRAG_SOURCE :: MASK_PRELUDE + PAINT_FRAG_SOURCE[len(GLSL_VERSION):]
PATTERN_MASK_FRAG_SOURCE ::
	MASK_PRELUDE + PATTERN_FRAG_SOURCE[len(GLSL_VERSION):]
