shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;
// Grass, ferns, and shrubs: the lean variant of foliage.gdshaderinc.
#define LOW_GROWTH
#include "foliage.gdshaderinc"
