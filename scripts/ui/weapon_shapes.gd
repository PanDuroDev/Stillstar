class_name WeaponShapes
## Side views of the weapons for the interface: the whole outline, the light plates, and the
## glowing parts, as polygons one unit long with the muzzle or the tip to the right. They
## were traced once from the weapon models; docs/interface.md tells how to add one.

## How long each weapon is beside the longest, so that they can be told apart at a glance.
const SIZES: Dictionary[StringName, float] = {&"sword": 0.78, &"greatsword": 1.0, &"pistol": 0.5, &"rifle": 0.92}
## Stands for a weapon that has not been traced yet.
static var UNKNOWN: Dictionary = {
	"solid": [PackedVector2Array([
		Vector2(-0.5, -0.05), Vector2(-0.12, -0.08), Vector2(0.5, -0.05), Vector2(0.5, 0.02), Vector2(0.06, 0.05),
		Vector2(-0.06, 0.05), Vector2(-0.12, 0.14), Vector2(-0.2, 0.14), Vector2(-0.18, 0.05), Vector2(-0.5, 0.1),
	])],
	"light": [PackedVector2Array([Vector2(-0.14, -0.05), Vector2(0.46, -0.03), Vector2(0.46, 0.0), Vector2(-0.14, 0.02)])],
	"glow": [],
}
static var _heights: Dictionary[StringName, float] = {}
static var _rims: Dictionary[String, Array] = {}
static var SHAPES: Dictionary[StringName, Dictionary] = {
	&"sword": {
		"solid": [
			PackedVector2Array([Vector2(-0.501, -0.01), Vector2(-0.501, 0), Vector2(-0.498, 0.006),
				Vector2(-0.47, 0.018), Vector2(-0.448, 0.017), Vector2(-0.432, 0.01), Vector2(-0.332, 0.01),
				Vector2(-0.324, 0.017), Vector2(-0.323, 0.038), Vector2(-0.32, 0.045), Vector2(-0.314, 0.052),
				Vector2(-0.306, 0.056), Vector2(-0.209, 0.056), Vector2(-0.202, 0.053), Vector2(-0.194, 0.045),
				Vector2(-0.191, 0.037), Vector2(-0.182, 0.031), Vector2(-0.021, 0.033), Vector2(0.001, 0.025),
				Vector2(0.125, 0.025), Vector2(0.147, 0.033), Vector2(0.323, 0.033), Vector2(0.343, 0.019),
				Vector2(0.487, 0.02), Vector2(0.493, 0.016), Vector2(0.492, 0.01), Vector2(0.452, -0.039),
				Vector2(0.443, -0.043), Vector2(-0.148, -0.043), Vector2(-0.173, -0.056), Vector2(-0.302, -0.056),
				Vector2(-0.31, -0.053), Vector2(-0.32, -0.043), Vector2(-0.324, -0.026), Vector2(-0.332, -0.02),
				Vector2(-0.432, -0.02), Vector2(-0.449, -0.027), Vector2(-0.466, -0.027), Vector2(-0.479, -0.025),
				Vector2(-0.498, -0.015)]),
		],
		"light": [
			PackedVector2Array([Vector2(-0.482, -0.017), Vector2(-0.482, 0.011), Vector2(-0.478, 0.015),
				Vector2(-0.47, 0.018), Vector2(-0.448, 0.017), Vector2(-0.426, 0.009), Vector2(-0.333, 0.01),
				Vector2(-0.324, 0.017), Vector2(-0.321, 0.044), Vector2(-0.314, 0.052), Vector2(-0.305, 0.056),
				Vector2(-0.21, 0.056), Vector2(-0.202, 0.053), Vector2(-0.194, 0.045), Vector2(-0.191, 0.037),
				Vector2(-0.182, 0.031), Vector2(-0.021, 0.033), Vector2(0.001, 0.025), Vector2(0.122, 0.025),
				Vector2(0.129, 0.02), Vector2(0.132, 0.011), Vector2(0.141, 0.005), Vector2(0.148, 0.005),
				Vector2(0.157, 0.011), Vector2(0.158, 0.029), Vector2(0.165, 0.033), Vector2(0.322, 0.033),
				Vector2(0.331, 0.03), Vector2(0.343, 0.019), Vector2(0.484, 0.02), Vector2(0.492, 0.015),
				Vector2(0.489, 0.006), Vector2(0.452, -0.039), Vector2(0.442, -0.043), Vector2(-0.148, -0.043),
				Vector2(-0.173, -0.056), Vector2(-0.302, -0.056), Vector2(-0.311, -0.052), Vector2(-0.32, -0.043),
				Vector2(-0.325, -0.025), Vector2(-0.336, -0.018), Vector2(-0.426, -0.018), Vector2(-0.446, -0.026),
				Vector2(-0.466, -0.027), Vector2(-0.478, -0.024)]),
		],
		"glow": [
			PackedVector2Array([Vector2(0.158, 0.025), Vector2(0.175, 0.028), Vector2(0.292, 0.028),
				Vector2(0.298, 0.023), Vector2(0.294, 0.019), Vector2(0.163, 0.018), Vector2(0.158, 0.021)]),
			PackedVector2Array([Vector2(-0.303, 0.047), Vector2(-0.3, 0.05), Vector2(-0.231, 0.051),
				Vector2(-0.223, 0.047), Vector2(-0.219, 0.036), Vector2(-0.222, 0.033), Vector2(-0.292, 0.032),
				Vector2(-0.299, 0.036)]),
		],
	},
	&"greatsword": {
		"solid": [
			PackedVector2Array([Vector2(-0.501, 0.005), Vector2(-0.501, 0.013), Vector2(-0.498, 0.019),
				Vector2(-0.475, 0.028), Vector2(-0.46, 0.027), Vector2(-0.445, 0.019), Vector2(-0.286, 0.019),
				Vector2(-0.276, 0.026), Vector2(-0.273, 0.051), Vector2(-0.255, 0.059), Vector2(-0.141, 0.059),
				Vector2(-0.121, 0.049), Vector2(-0.104, 0.06), Vector2(-0.002, 0.06), Vector2(0.018, 0.048),
				Vector2(0.104, 0.048), Vector2(0.128, 0.038), Vector2(0.278, 0.038), Vector2(0.302, 0.046),
				Vector2(0.409, 0.046), Vector2(0.422, 0.042), Vector2(0.478, 0.044), Vector2(0.488, 0.04),
				Vector2(0.494, 0.033), Vector2(0.494, 0.03), Vector2(0.488, 0.024), Vector2(0.371, -0.045),
				Vector2(0.36, -0.05), Vector2(0.09, -0.05), Vector2(0.071, -0.042), Vector2(-0.045, -0.042),
				Vector2(-0.054, -0.046), Vector2(-0.064, -0.057), Vector2(-0.072, -0.06), Vector2(-0.144, -0.06),
				Vector2(-0.15, -0.058), Vector2(-0.161, -0.046), Vector2(-0.168, -0.044), Vector2(-0.257, -0.042),
				Vector2(-0.272, -0.026), Vector2(-0.277, -0.006), Vector2(-0.286, -0), Vector2(-0.442, -0),
				Vector2(-0.458, -0.009), Vector2(-0.474, -0.01), Vector2(-0.498, -0)]),
		],
		"light": [
			PackedVector2Array([Vector2(-0.501, 0.005), Vector2(-0.5, 0.015), Vector2(-0.496, 0.02),
				Vector2(-0.475, 0.028), Vector2(-0.46, 0.027), Vector2(-0.442, 0.017), Vector2(-0.287, 0.017),
				Vector2(-0.281, 0.02), Vector2(-0.276, 0.026), Vector2(-0.273, 0.05), Vector2(-0.267, 0.055),
				Vector2(-0.255, 0.059), Vector2(-0.138, 0.058), Vector2(-0.122, 0.047), Vector2(-0.123, 0.028),
				Vector2(-0.119, 0.02), Vector2(-0.114, 0.015), Vector2(-0.105, 0.011), Vector2(-0.05, 0.011),
				Vector2(-0.035, 0.016), Vector2(-0.015, 0.011), Vector2(0.032, 0.011), Vector2(0.044, 0.015),
				Vector2(0.054, 0.015), Vector2(0.067, 0.011), Vector2(0.112, 0.011), Vector2(0.126, 0.019),
				Vector2(0.129, 0.034), Vector2(0.137, 0.038), Vector2(0.278, 0.038), Vector2(0.302, 0.046),
				Vector2(0.409, 0.046), Vector2(0.422, 0.042), Vector2(0.478, 0.044), Vector2(0.487, 0.04),
				Vector2(0.492, 0.035), Vector2(0.492, 0.027), Vector2(0.371, -0.045), Vector2(0.36, -0.05),
				Vector2(0.09, -0.05), Vector2(0.071, -0.042), Vector2(-0.045, -0.042), Vector2(-0.072, -0.06),
				Vector2(-0.143, -0.06), Vector2(-0.15, -0.058), Vector2(-0.161, -0.046), Vector2(-0.168, -0.044),
				Vector2(-0.254, -0.043), Vector2(-0.26, -0.04), Vector2(-0.272, -0.025), Vector2(-0.277, -0.006),
				Vector2(-0.287, 0), Vector2(-0.441, 0), Vector2(-0.458, -0.009), Vector2(-0.473, -0.01),
				Vector2(-0.482, -0.008), Vector2(-0.498, -0)]),
			PackedVector2Array([Vector2(0.01, 0.045), Vector2(0.002, 0.04), Vector2(-0.096, 0.04),
				Vector2(-0.11, 0.046), Vector2(-0.113, 0.05), Vector2(-0.113, 0.055), Vector2(-0.104, 0.06),
				Vector2(-0.002, 0.06), Vector2(0.007, 0.055)]),
		],
		"glow": [
			PackedVector2Array([Vector2(-0.112, 0.007), Vector2(-0.105, 0.013), Vector2(-0.057, 0.013),
				Vector2(-0.032, 0.01), Vector2(-0.022, 0.012), Vector2(0.049, 0.01), Vector2(0.132, 0.011),
				Vector2(0.141, 0.017), Vector2(0.146, 0.031), Vector2(0.152, 0.035), Vector2(0.261, 0.035),
				Vector2(0.268, 0.03), Vector2(0.278, 0.015), Vector2(0.286, 0.011), Vector2(0.37, 0.011),
				Vector2(0.374, 0.009), Vector2(0.374, 0.005), Vector2(0.37, 0.002), Vector2(-0.108, 0.002)]),
		],
	},
	&"pistol": {
		"solid": [
			PackedVector2Array([Vector2(-0.292, -0.371), Vector2(-0.343, -0.369), Vector2(-0.349, -0.361),
				Vector2(-0.368, -0.298), Vector2(-0.374, -0.289), Vector2(-0.381, -0.287), Vector2(-0.406, -0.287),
				Vector2(-0.418, -0.282), Vector2(-0.497, -0.232), Vector2(-0.501, -0.225), Vector2(-0.499, -0.113),
				Vector2(-0.492, -0.11), Vector2(-0.462, -0.11), Vector2(-0.454, -0.107), Vector2(-0.449, -0.099),
				Vector2(-0.435, -0.057), Vector2(-0.43, -0.048), Vector2(-0.424, -0.046), Vector2(-0.382, -0.046),
				Vector2(-0.378, -0.044), Vector2(-0.372, -0.035), Vector2(-0.395, 0.092), Vector2(-0.428, 0.218),
				Vector2(-0.462, 0.328), Vector2(-0.46, 0.338), Vector2(-0.448, 0.34), Vector2(-0.442, 0.345),
				Vector2(-0.44, 0.362), Vector2(-0.436, 0.368), Vector2(-0.43, 0.371), Vector2(-0.292, 0.371),
				Vector2(-0.292, -0.29), Vector2(-0.318, -0.29), Vector2(-0.328, -0.298), Vector2(-0.328, -0.308),
				Vector2(-0.318, -0.337), Vector2(-0.311, -0.342), Vector2(-0.292, -0.343)]),
			PackedVector2Array([Vector2(-0.204, -0.371), Vector2(-0.292, -0.371), Vector2(-0.292, -0.343),
				Vector2(-0.268, -0.343), Vector2(-0.263, -0.342), Vector2(-0.258, -0.335), Vector2(-0.265, -0.321),
				Vector2(-0.265, -0.312), Vector2(-0.259, -0.301), Vector2(-0.26, -0.296), Vector2(-0.269, -0.29),
				Vector2(-0.292, -0.29), Vector2(-0.292, 0.371), Vector2(-0.271, 0.371), Vector2(-0.266, 0.369),
				Vector2(-0.26, 0.362), Vector2(-0.259, 0.351), Vector2(-0.262, 0.332), Vector2(-0.259, 0.276),
				Vector2(-0.238, 0.203), Vector2(-0.23, 0.139), Vector2(-0.204, 0.054), Vector2(-0.204, -0.29),
				Vector2(-0.23, -0.29), Vector2(-0.239, -0.296), Vector2(-0.24, -0.301), Vector2(-0.234, -0.312),
				Vector2(-0.234, -0.321), Vector2(-0.241, -0.332), Vector2(-0.24, -0.338), Vector2(-0.234, -0.342),
				Vector2(-0.204, -0.343)]),
			PackedVector2Array([Vector2(-0.204, -0.371), Vector2(-0.204, -0.343), Vector2(-0.19, -0.343),
				Vector2(-0.182, -0.34), Vector2(-0.159, -0.302), Vector2(-0.16, -0.296), Vector2(-0.166, -0.291),
				Vector2(-0.204, -0.29), Vector2(-0.204, 0.052), Vector2(-0.195, 0.048), Vector2(-0.18, 0.058),
				Vector2(-0.119, 0.062), Vector2(-0.119, 0.045), Vector2(-0.16, 0.042), Vector2(-0.169, 0.037),
				Vector2(-0.172, -0.036), Vector2(-0.167, -0.044), Vector2(-0.144, -0.044), Vector2(-0.138, -0.035),
				Vector2(-0.141, -0.02), Vector2(-0.138, 0.001), Vector2(-0.131, 0.014), Vector2(-0.126, 0.019),
				Vector2(-0.119, 0.02), Vector2(-0.119, -0.304), Vector2(-0.16, -0.368), Vector2(-0.166, -0.371)]),
			PackedVector2Array([Vector2(-0.119, -0.302), Vector2(-0.119, -0.023), Vector2(-0.111, -0.041),
				Vector2(-0.102, -0.046), Vector2(-0.064, -0.046), Vector2(-0.059, -0.044), Vector2(-0.053, -0.036),
				Vector2(-0.058, 0.005), Vector2(-0.066, 0.026), Vector2(-0.073, 0.033), Vector2(-0.086, 0.039),
				Vector2(-0.119, 0.045), Vector2(-0.119, 0.062), Vector2(-0.104, 0.062), Vector2(-0.077, 0.055),
				Vector2(-0.062, 0.049), Vector2(-0.052, 0.04), Vector2(-0.044, 0.022), Vector2(-0.031, -0.034),
				Vector2(-0.028, -0.041), Vector2(-0.022, -0.045), Vector2(0.182, -0.046), Vector2(0.182, -0.106),
				Vector2(0.004, -0.106), Vector2(-0.001, -0.108), Vector2(-0.006, -0.114), Vector2(0.001, -0.125),
				Vector2(0.02, -0.136), Vector2(0.06, -0.136), Vector2(0.079, -0.124), Vector2(0.092, -0.125),
				Vector2(0.108, -0.136), Vector2(0.122, -0.135), Vector2(0.138, -0.124), Vector2(0.151, -0.125),
				Vector2(0.167, -0.136), Vector2(0.182, -0.134), Vector2(0.182, -0.282), Vector2(0.011, -0.282),
				Vector2(-0.002, -0.287), Vector2(-0.102, -0.287), Vector2(-0.108, -0.289)]),
			PackedVector2Array([Vector2(0.352, -0.282), Vector2(0.352, -0.213), Vector2(0.366, -0.215),
				Vector2(0.372, -0.207), Vector2(0.372, -0.197), Vector2(0.367, -0.188), Vector2(0.352, -0.187),
				Vector2(0.352, -0.136), Vector2(0.362, -0.134), Vector2(0.368, -0.126), Vector2(0.366, -0.112),
				Vector2(0.36, -0.107), Vector2(0.352, -0.106), Vector2(0.352, -0.024), Vector2(0.364, -0.012),
				Vector2(0.369, -0.011), Vector2(0.478, -0.012), Vector2(0.483, -0.02), Vector2(0.489, -0.111),
				Vector2(0.501, -0.127), Vector2(0.501, -0.197), Vector2(0.496, -0.21), Vector2(0.499, -0.288),
				Vector2(0.492, -0.293), Vector2(0.387, -0.293), Vector2(0.379, -0.289), Vector2(0.376, -0.279),
				Vector2(0.371, -0.275)]),
			PackedVector2Array([Vector2(0.182, -0.282), Vector2(0.182, -0.133), Vector2(0.191, -0.126),
				Vector2(0.206, -0.124), Vector2(0.222, -0.135), Vector2(0.235, -0.136), Vector2(0.251, -0.125),
				Vector2(0.264, -0.124), Vector2(0.28, -0.135), Vector2(0.293, -0.136), Vector2(0.309, -0.125),
				Vector2(0.322, -0.124), Vector2(0.338, -0.135), Vector2(0.352, -0.136), Vector2(0.352, -0.187),
				Vector2(0.337, -0.188), Vector2(0.329, -0.2), Vector2(0.329, -0.205), Vector2(0.334, -0.211),
				Vector2(0.352, -0.212), Vector2(0.352, -0.282)]),
			PackedVector2Array([Vector2(0.182, -0.106), Vector2(0.182, -0.046), Vector2(0.194, -0.044),
				Vector2(0.23, -0.025), Vector2(0.352, -0.025), Vector2(0.352, -0.106)]),
		],
		"light": [
			PackedVector2Array([Vector2(-0.338, -0.371), Vector2(-0.343, -0.369), Vector2(-0.349, -0.361),
				Vector2(-0.368, -0.298), Vector2(-0.374, -0.289), Vector2(-0.381, -0.287), Vector2(-0.409, -0.286),
				Vector2(-0.499, -0.229), Vector2(-0.501, -0.118), Vector2(-0.497, -0.112), Vector2(-0.492, -0.11),
				Vector2(-0.457, -0.108), Vector2(-0.451, -0.102), Vector2(-0.446, -0.089), Vector2(-0.44, -0.084),
				Vector2(-0.433, -0.085), Vector2(-0.427, -0.092), Vector2(-0.417, -0.097), Vector2(-0.341, -0.096),
				Vector2(-0.332, -0.087), Vector2(-0.333, -0.076), Vector2(-0.342, -0.059), Vector2(-0.339, -0.051),
				Vector2(-0.292, -0.049), Vector2(-0.292, -0.287), Vector2(-0.319, -0.288), Vector2(-0.328, -0.296),
				Vector2(-0.328, -0.308), Vector2(-0.318, -0.337), Vector2(-0.311, -0.342), Vector2(-0.292, -0.343),
				Vector2(-0.292, -0.371)]),
			PackedVector2Array([Vector2(-0.292, -0.371), Vector2(-0.292, -0.343), Vector2(-0.268, -0.343),
				Vector2(-0.263, -0.342), Vector2(-0.258, -0.335), Vector2(-0.265, -0.321), Vector2(-0.265, -0.312),
				Vector2(-0.259, -0.301), Vector2(-0.26, -0.296), Vector2(-0.27, -0.288), Vector2(-0.292, -0.287),
				Vector2(-0.292, -0.049), Vector2(-0.214, -0.049), Vector2(-0.204, -0.046), Vector2(-0.204, -0.287),
				Vector2(-0.229, -0.288), Vector2(-0.239, -0.296), Vector2(-0.24, -0.301), Vector2(-0.234, -0.312),
				Vector2(-0.234, -0.321), Vector2(-0.241, -0.332), Vector2(-0.24, -0.338), Vector2(-0.234, -0.342),
				Vector2(-0.204, -0.343), Vector2(-0.204, -0.371)]),
			PackedVector2Array([Vector2(-0.204, -0.371), Vector2(-0.204, -0.343), Vector2(-0.19, -0.343),
				Vector2(-0.182, -0.34), Vector2(-0.159, -0.302), Vector2(-0.161, -0.294), Vector2(-0.169, -0.288),
				Vector2(-0.204, -0.287), Vector2(-0.204, -0.045), Vector2(-0.195, -0.036), Vector2(-0.19, -0.036),
				Vector2(-0.172, -0.046), Vector2(0.058, -0.047), Vector2(0.062, -0.049), Vector2(0.062, -0.055),
				Vector2(0.056, -0.065), Vector2(0.056, -0.073), Vector2(0.064, -0.09), Vector2(0.072, -0.096),
				Vector2(0.098, -0.098), Vector2(0.101, -0.1), Vector2(0.102, -0.106), Vector2(-0.001, -0.108),
				Vector2(-0.006, -0.114), Vector2(-0.004, -0.12), Vector2(0.01, -0.132), Vector2(0.02, -0.136),
				Vector2(0.06, -0.136), Vector2(0.079, -0.124), Vector2(0.092, -0.125), Vector2(0.108, -0.136),
				Vector2(0.122, -0.135), Vector2(0.138, -0.124), Vector2(0.151, -0.125), Vector2(0.167, -0.136),
				Vector2(0.18, -0.135), Vector2(0.196, -0.124), Vector2(0.209, -0.125), Vector2(0.225, -0.136),
				Vector2(0.238, -0.135), Vector2(0.254, -0.124), Vector2(0.268, -0.125), Vector2(0.283, -0.136),
				Vector2(0.297, -0.135), Vector2(0.312, -0.124), Vector2(0.326, -0.125), Vector2(0.338, -0.135),
				Vector2(0.357, -0.136), Vector2(0.362, -0.134), Vector2(0.368, -0.126), Vector2(0.368, -0.116),
				Vector2(0.361, -0.105), Vector2(0.361, -0.101), Vector2(0.371, -0.095), Vector2(0.378, -0.096),
				Vector2(0.382, -0.099), Vector2(0.385, -0.12), Vector2(0.391, -0.127), Vector2(0.398, -0.129),
				Vector2(0.432, -0.129), Vector2(0.432, -0.152), Vector2(0.398, -0.153), Vector2(0.389, -0.16),
				Vector2(0.388, -0.165), Vector2(0.391, -0.205), Vector2(0.396, -0.21), Vector2(0.403, -0.212),
				Vector2(0.432, -0.212), Vector2(0.432, -0.235), Vector2(0.407, -0.235), Vector2(0.399, -0.238),
				Vector2(0.394, -0.242), Vector2(0.394, -0.269), Vector2(0.403, -0.278), Vector2(0.432, -0.278),
				Vector2(0.432, -0.293), Vector2(0.384, -0.292), Vector2(0.371, -0.275), Vector2(0.366, -0.275),
				Vector2(0.352, -0.282), Vector2(0.011, -0.282), Vector2(-0.002, -0.287), Vector2(-0.102, -0.287),
				Vector2(-0.113, -0.294), Vector2(-0.16, -0.368), Vector2(-0.167, -0.371)]),
			PackedVector2Array([Vector2(0.432, -0.293), Vector2(0.432, -0.278), Vector2(0.472, -0.278),
				Vector2(0.48, -0.271), Vector2(0.482, -0.266), Vector2(0.48, -0.244), Vector2(0.474, -0.238),
				Vector2(0.467, -0.235), Vector2(0.432, -0.235), Vector2(0.432, -0.212), Vector2(0.467, -0.212),
				Vector2(0.476, -0.206), Vector2(0.478, -0.201), Vector2(0.476, -0.168), Vector2(0.473, -0.16),
				Vector2(0.468, -0.155), Vector2(0.461, -0.152), Vector2(0.432, -0.152), Vector2(0.432, -0.129),
				Vector2(0.462, -0.128), Vector2(0.471, -0.122), Vector2(0.472, -0.115), Vector2(0.468, -0.077),
				Vector2(0.46, -0.07), Vector2(0.432, -0.069), Vector2(0.432, -0.011), Vector2(0.473, -0.011),
				Vector2(0.478, -0.012), Vector2(0.483, -0.021), Vector2(0.489, -0.111), Vector2(0.501, -0.128),
				Vector2(0.501, -0.197), Vector2(0.496, -0.21), Vector2(0.5, -0.285), Vector2(0.496, -0.292),
				Vector2(0.491, -0.293)]),
			PackedVector2Array([Vector2(0.353, -0.03), Vector2(0.354, -0.024), Vector2(0.362, -0.015),
				Vector2(0.369, -0.011), Vector2(0.432, -0.011), Vector2(0.432, -0.069), Vector2(0.382, -0.068),
				Vector2(0.378, -0.062), Vector2(0.376, -0.042), Vector2(0.371, -0.038), Vector2(0.358, -0.034)]),
			PackedVector2Array([Vector2(-0.462, 0.328), Vector2(-0.459, 0.338), Vector2(-0.448, 0.34),
				Vector2(-0.442, 0.345), Vector2(-0.439, 0.364), Vector2(-0.429, 0.371), Vector2(-0.272, 0.371),
				Vector2(-0.265, 0.368), Vector2(-0.259, 0.359), Vector2(-0.262, 0.34), Vector2(-0.262, 0.327),
				Vector2(-0.267, 0.319), Vector2(-0.274, 0.32), Vector2(-0.288, 0.328), Vector2(-0.429, 0.328),
				Vector2(-0.437, 0.325), Vector2(-0.447, 0.312), Vector2(-0.453, 0.311), Vector2(-0.458, 0.314)]),
		],
		"glow": [
			PackedVector2Array([Vector2(-0.143, -0.232), Vector2(-0.138, -0.228), Vector2(-0.038, -0.228),
				Vector2(-0.03, -0.233), Vector2(-0.027, -0.241), Vector2(-0.032, -0.246), Vector2(-0.133, -0.246),
				Vector2(-0.14, -0.242)]),
			PackedVector2Array([Vector2(0.392, -0.217), Vector2(0.398, -0.212), Vector2(0.462, -0.212),
				Vector2(0.467, -0.216), Vector2(0.471, -0.231), Vector2(0.466, -0.235), Vector2(0.403, -0.235),
				Vector2(0.396, -0.229)]),
			PackedVector2Array([Vector2(0.026, -0.142), Vector2(0.026, -0.138), Vector2(0.03, -0.136),
				Vector2(0.068, -0.136), Vector2(0.082, -0.142), Vector2(0.09, -0.141), Vector2(0.1, -0.136),
				Vector2(0.127, -0.136), Vector2(0.14, -0.142), Vector2(0.148, -0.141), Vector2(0.158, -0.136),
				Vector2(0.185, -0.136), Vector2(0.198, -0.142), Vector2(0.207, -0.141), Vector2(0.217, -0.136),
				Vector2(0.243, -0.136), Vector2(0.257, -0.142), Vector2(0.265, -0.141), Vector2(0.275, -0.136),
				Vector2(0.302, -0.136), Vector2(0.312, -0.141), Vector2(0.32, -0.142), Vector2(0.333, -0.136),
				Vector2(0.378, -0.137), Vector2(0.392, -0.129), Vector2(0.477, -0.131), Vector2(0.488, -0.122),
				Vector2(0.497, -0.121), Vector2(0.501, -0.127), Vector2(0.501, -0.162), Vector2(0.499, -0.165),
				Vector2(0.493, -0.166), Vector2(0.485, -0.156), Vector2(0.478, -0.152), Vector2(0.402, -0.152),
				Vector2(0.386, -0.149), Vector2(0.374, -0.158), Vector2(0.372, -0.164), Vector2(0.372, -0.183),
				Vector2(0.367, -0.187), Vector2(0.333, -0.187), Vector2(0.32, -0.181), Vector2(0.312, -0.182),
				Vector2(0.302, -0.187), Vector2(0.275, -0.187), Vector2(0.262, -0.181), Vector2(0.253, -0.182),
				Vector2(0.243, -0.187), Vector2(0.217, -0.187), Vector2(0.203, -0.181), Vector2(0.195, -0.182),
				Vector2(0.185, -0.187), Vector2(0.158, -0.187), Vector2(0.145, -0.181), Vector2(0.137, -0.182),
				Vector2(0.127, -0.187), Vector2(0.1, -0.187), Vector2(0.09, -0.182), Vector2(0.082, -0.181),
				Vector2(0.064, -0.187), Vector2(0.058, -0.183), Vector2(0.057, -0.171), Vector2(0.053, -0.165)]),
			PackedVector2Array([Vector2(0.392, -0.05), Vector2(0.398, -0.046), Vector2(0.46, -0.046),
				Vector2(0.468, -0.052), Vector2(0.471, -0.065), Vector2(0.466, -0.069), Vector2(0.403, -0.069),
				Vector2(0.396, -0.063)]),
			PackedVector2Array([Vector2(-0.25, 0.062), Vector2(-0.261, 0.062), Vector2(-0.353, 0.079),
				Vector2(-0.362, 0.084), Vector2(-0.363, 0.09), Vector2(-0.356, 0.099), Vector2(-0.353, 0.109),
				Vector2(-0.358, 0.118), Vector2(-0.371, 0.126), Vector2(-0.373, 0.13), Vector2(-0.372, 0.135),
				Vector2(-0.364, 0.146), Vector2(-0.363, 0.152), Vector2(-0.368, 0.162), Vector2(-0.382, 0.173),
				Vector2(-0.382, 0.179), Vector2(-0.373, 0.19), Vector2(-0.372, 0.197), Vector2(-0.377, 0.206),
				Vector2(-0.391, 0.214), Vector2(-0.392, 0.218), Vector2(-0.392, 0.223), Vector2(-0.383, 0.234),
				Vector2(-0.382, 0.241), Vector2(-0.387, 0.25), Vector2(-0.401, 0.259), Vector2(-0.4, 0.265),
				Vector2(-0.392, 0.266), Vector2(-0.287, 0.244), Vector2(-0.285, 0.237), Vector2(-0.292, 0.228),
				Vector2(-0.295, 0.218), Vector2(-0.291, 0.208), Vector2(-0.278, 0.201), Vector2(-0.276, 0.197),
				Vector2(-0.277, 0.192), Vector2(-0.285, 0.181), Vector2(-0.286, 0.174), Vector2(-0.282, 0.165),
				Vector2(-0.268, 0.157), Vector2(-0.266, 0.153), Vector2(-0.267, 0.148), Vector2(-0.275, 0.137),
				Vector2(-0.276, 0.13), Vector2(-0.272, 0.121), Vector2(-0.257, 0.11), Vector2(-0.257, 0.105),
				Vector2(-0.264, 0.096), Vector2(-0.267, 0.086), Vector2(-0.262, 0.077), Vector2(-0.248, 0.068)]),
			PackedVector2Array([Vector2(-0.441, 0.35), Vector2(-0.438, 0.366), Vector2(-0.43, 0.371),
				Vector2(-0.271, 0.371), Vector2(-0.266, 0.369), Vector2(-0.259, 0.359), Vector2(-0.261, 0.347),
				Vector2(-0.27, 0.341), Vector2(-0.431, 0.341), Vector2(-0.438, 0.344)]),
		],
	},
	&"rifle": {
		"solid": [
			PackedVector2Array([Vector2(-0.13, -0.142), Vector2(-0.178, -0.142), Vector2(-0.196, -0.134),
				Vector2(-0.222, -0.133), Vector2(-0.228, -0.129), Vector2(-0.261, -0.082), Vector2(-0.292, -0.078),
				Vector2(-0.318, -0.06), Vector2(-0.328, -0.057), Vector2(-0.37, -0.058), Vector2(-0.37, -0.04),
				Vector2(-0.329, -0.041), Vector2(-0.322, -0.034), Vector2(-0.318, -0.024), Vector2(-0.318, -0.017),
				Vector2(-0.323, -0.011), Vector2(-0.369, 0.005), Vector2(-0.37, 0.022), Vector2(-0.302, 0),
				Vector2(-0.239, 0), Vector2(-0.229, 0.002), Vector2(-0.224, 0.008), Vector2(-0.224, 0.018),
				Vector2(-0.251, 0.117), Vector2(-0.243, 0.122), Vector2(-0.195, 0.121), Vector2(-0.191, 0.114),
				Vector2(-0.189, 0.1), Vector2(-0.173, 0.044), Vector2(-0.165, 0.038), Vector2(-0.137, 0.038),
				Vector2(-0.13, 0.035), Vector2(-0.13, -0.085), Vector2(-0.205, -0.085), Vector2(-0.214, -0.091),
				Vector2(-0.215, -0.097), Vector2(-0.207, -0.111), Vector2(-0.198, -0.118), Vector2(-0.13, -0.118)]),
			PackedVector2Array([Vector2(-0.13, -0.142), Vector2(-0.13, -0.118), Vector2(-0.063, -0.118),
				Vector2(-0.054, -0.111), Vector2(-0.044, -0.097), Vector2(-0.045, -0.091), Vector2(-0.054, -0.085),
				Vector2(-0.13, -0.085), Vector2(-0.13, 0.034), Vector2(-0.115, 0.021), Vector2(-0.111, 0.021),
				Vector2(-0.105, 0.026), Vector2(-0.087, 0.124), Vector2(-0.089, 0.138), Vector2(-0.082, 0.142),
				Vector2(-0.032, 0.142), Vector2(-0.024, 0.137), Vector2(-0.045, 0.021), Vector2(-0.045, 0.012),
				Vector2(-0.038, 0.005), Vector2(-0.007, 0.004), Vector2(0.007, 0), Vector2(0.399, 0),
				Vector2(0.412, 0.004), Vector2(0.458, 0.004), Vector2(0.465, 0), Vector2(0.468, -0.012),
				Vector2(0.472, -0.018), Vector2(0.492, -0.022), Vector2(0.501, -0.038), Vector2(0.501, -0.048),
				Vector2(0.495, -0.062), Vector2(0.491, -0.065), Vector2(0.478, -0.068), Vector2(0.472, -0.073),
				Vector2(0.47, -0.088), Vector2(0.463, -0.091), Vector2(0.139, -0.089), Vector2(0.117, -0.08),
				Vector2(0.006, -0.08), Vector2(-0.001, -0.082), Vector2(-0.046, -0.132), Vector2(-0.067, -0.135),
				Vector2(-0.081, -0.142)]),
			PackedVector2Array([Vector2(-0.38, -0.078), Vector2(-0.476, -0.078), Vector2(-0.483, -0.075),
				Vector2(-0.499, -0.061), Vector2(-0.501, 0.052), Vector2(-0.496, 0.059), Vector2(-0.48, 0.063),
				Vector2(-0.436, 0.066), Vector2(-0.421, 0.054), Vector2(-0.415, 0.04), Vector2(-0.41, 0.036),
				Vector2(-0.37, 0.022), Vector2(-0.37, 0.006), Vector2(-0.407, 0.018), Vector2(-0.412, 0.017),
				Vector2(-0.418, 0.008), Vector2(-0.418, -0.011), Vector2(-0.415, -0.017), Vector2(-0.37, -0.039),
				Vector2(-0.37, -0.059), Vector2(-0.374, -0.064), Vector2(-0.377, -0.075)]),
		],
		"light": [
			PackedVector2Array([Vector2(-0.13, -0.142), Vector2(-0.178, -0.142), Vector2(-0.196, -0.134),
				Vector2(-0.222, -0.133), Vector2(-0.228, -0.129), Vector2(-0.261, -0.082), Vector2(-0.292, -0.078),
				Vector2(-0.318, -0.06), Vector2(-0.328, -0.057), Vector2(-0.37, -0.058), Vector2(-0.37, -0.04),
				Vector2(-0.329, -0.041), Vector2(-0.322, -0.034), Vector2(-0.318, -0.024), Vector2(-0.318, -0.017),
				Vector2(-0.323, -0.011), Vector2(-0.369, 0.005), Vector2(-0.37, 0.022), Vector2(-0.302, 0),
				Vector2(-0.239, 0), Vector2(-0.231, 0.002), Vector2(-0.224, 0.007), Vector2(-0.216, 0.007),
				Vector2(-0.204, 0.002), Vector2(-0.186, 0.002), Vector2(-0.172, 0.008), Vector2(-0.165, 0.008),
				Vector2(-0.151, 0.002), Vector2(-0.13, 0.002), Vector2(-0.13, -0.085), Vector2(-0.205, -0.085),
				Vector2(-0.215, -0.092), Vector2(-0.212, -0.103), Vector2(-0.198, -0.118), Vector2(-0.13, -0.118)]),
			PackedVector2Array([Vector2(-0.13, -0.142), Vector2(-0.13, -0.118), Vector2(-0.063, -0.118),
				Vector2(-0.054, -0.111), Vector2(-0.044, -0.097), Vector2(-0.045, -0.091), Vector2(-0.054, -0.085),
				Vector2(-0.13, -0.085), Vector2(-0.13, 0.002), Vector2(-0.114, 0.004), Vector2(-0.108, 0.012),
				Vector2(-0.088, 0.118), Vector2(-0.088, 0.138), Vector2(-0.081, 0.142), Vector2(-0.033, 0.142),
				Vector2(-0.026, 0.138), Vector2(-0.025, 0.128), Vector2(-0.045, 0.012), Vector2(-0.035, 0.004),
				Vector2(-0.008, 0.002), Vector2(-0.005, -0.001), Vector2(-0.005, -0.018), Vector2(0.003, -0.024),
				Vector2(0.031, -0.024), Vector2(0.054, -0.034), Vector2(0.067, -0.034), Vector2(0.082, -0.03),
				Vector2(0.093, -0.03), Vector2(0.108, -0.034), Vector2(0.138, -0.03), Vector2(0.155, -0.034),
				Vector2(0.17, -0.03), Vector2(0.195, -0.029), Vector2(0.201, -0.022), Vector2(0.203, -0.004),
				Vector2(0.211, 0), Vector2(0.399, 0), Vector2(0.412, 0.004), Vector2(0.457, 0.004), Vector2(0.465, -0.001),
				Vector2(0.468, -0.012), Vector2(0.472, -0.018), Vector2(0.493, -0.022), Vector2(0.501, -0.038),
				Vector2(0.501, -0.048), Vector2(0.495, -0.062), Vector2(0.478, -0.068), Vector2(0.472, -0.073),
				Vector2(0.47, -0.087), Vector2(0.462, -0.091), Vector2(0.139, -0.089), Vector2(0.117, -0.08),
				Vector2(0.006, -0.08), Vector2(-0.001, -0.082), Vector2(-0.038, -0.126), Vector2(-0.048, -0.133),
				Vector2(-0.067, -0.135), Vector2(-0.081, -0.142)]),
			PackedVector2Array([Vector2(-0.381, -0.078), Vector2(-0.475, -0.078), Vector2(-0.484, -0.074),
				Vector2(-0.494, -0.062), Vector2(-0.487, 0.032), Vector2(-0.488, 0.058), Vector2(-0.478, 0.063),
				Vector2(-0.437, 0.066), Vector2(-0.421, 0.054), Vector2(-0.415, 0.04), Vector2(-0.41, 0.036),
				Vector2(-0.37, 0.022), Vector2(-0.37, 0.006), Vector2(-0.407, 0.018), Vector2(-0.412, 0.017),
				Vector2(-0.418, 0.008), Vector2(-0.418, -0.011), Vector2(-0.415, -0.017), Vector2(-0.37, -0.039),
				Vector2(-0.37, -0.059), Vector2(-0.374, -0.064), Vector2(-0.377, -0.074)]),
			PackedVector2Array([Vector2(-0.177, 0.038), Vector2(-0.187, 0.037), Vector2(-0.204, 0.041),
				Vector2(-0.225, 0.038), Vector2(-0.229, 0.042), Vector2(-0.251, 0.112), Vector2(-0.248, 0.121),
				Vector2(-0.222, 0.122), Vector2(-0.218, 0.116), Vector2(-0.217, 0.102), Vector2(-0.212, 0.098),
				Vector2(-0.192, 0.098), Vector2(-0.188, 0.094), Vector2(-0.174, 0.047)]),
		],
		"glow": [
			PackedVector2Array([Vector2(0.459, -0.015), Vector2(0.457, -0.028), Vector2(0.459, -0.04),
				Vector2(0.458, -0.065), Vector2(0.452, -0.069), Vector2(0.427, -0.068), Vector2(0.416, -0.056),
				Vector2(0.401, -0.05), Vector2(0.387, -0.052), Vector2(0.364, -0.052), Vector2(0.357, -0.05),
				Vector2(0.342, -0.052), Vector2(0.32, -0.052), Vector2(0.312, -0.05), Vector2(0.298, -0.052),
				Vector2(0.276, -0.052), Vector2(0.268, -0.05), Vector2(0.254, -0.052), Vector2(0.232, -0.052),
				Vector2(0.224, -0.05), Vector2(0.209, -0.052), Vector2(0.187, -0.052), Vector2(0.179, -0.05),
				Vector2(0.165, -0.052), Vector2(0.142, -0.052), Vector2(0.135, -0.05), Vector2(0.121, -0.052),
				Vector2(0.098, -0.052), Vector2(0.091, -0.05), Vector2(0.068, -0.052), Vector2(0.063, -0.05),
				Vector2(0.058, -0.042), Vector2(0.058, -0.037), Vector2(0.062, -0.034), Vector2(0.084, -0.037),
				Vector2(0.098, -0.034), Vector2(0.121, -0.034), Vector2(0.128, -0.037), Vector2(0.142, -0.034),
				Vector2(0.165, -0.034), Vector2(0.172, -0.037), Vector2(0.187, -0.034), Vector2(0.209, -0.034),
				Vector2(0.217, -0.037), Vector2(0.232, -0.034), Vector2(0.254, -0.034), Vector2(0.262, -0.037),
				Vector2(0.276, -0.034), Vector2(0.298, -0.034), Vector2(0.306, -0.037), Vector2(0.32, -0.034),
				Vector2(0.342, -0.034), Vector2(0.35, -0.037), Vector2(0.387, -0.034), Vector2(0.401, -0.037),
				Vector2(0.418, -0.028), Vector2(0.426, -0.011), Vector2(0.452, -0.01)]),
			PackedVector2Array([Vector2(-0.465, -0.065), Vector2(-0.471, -0.059), Vector2(-0.471, 0.043),
				Vector2(-0.468, 0.048), Vector2(-0.458, 0.049), Vector2(-0.452, 0.043), Vector2(-0.452, -0.059),
				Vector2(-0.455, -0.064)]),
			PackedVector2Array([Vector2(-0.086, 0.016), Vector2(-0.089, 0.019), Vector2(-0.073, 0.118),
				Vector2(-0.078, 0.127), Vector2(-0.087, 0.132), Vector2(-0.089, 0.138), Vector2(-0.082, 0.142),
				Vector2(-0.028, 0.142), Vector2(-0.024, 0.137), Vector2(-0.027, 0.133), Vector2(-0.047, 0.131),
				Vector2(-0.057, 0.12), Vector2(-0.074, 0.022), Vector2(-0.078, 0.016)]),
			PackedVector2Array([Vector2(-0.188, 0.04), Vector2(-0.198, 0.039), Vector2(-0.22, 0.045),
				Vector2(-0.232, 0.088), Vector2(-0.23, 0.098), Vector2(-0.22, 0.098), Vector2(-0.198, 0.092),
				Vector2(-0.187, 0.05)]),
		],
	},
}


static func shape_of(id: StringName) -> Dictionary:
	return SHAPES.get(id, UNKNOWN)


## Its length as a share of the longest weapon.
static func size_of(id: StringName) -> float:
	return SIZES.get(id, 1.0)


## The length at which a weapon fits into a height; a pistol is short but tall.
static func length_within(id: StringName, longest: float, highest: float) -> float:
	if id not in _heights:
		var reach := 0.0
		for points: PackedVector2Array in shape_of(id)["solid"]:
			for point in points:
				reach = maxf(reach, absf(point.y) * 2.0)
		_heights[id] = reach
	return minf(longest, highest / _heights[id])


## The outline grown by a width, with round corners; growing it is slow, so it is kept.
static func _rim_of(id: StringName, width: float) -> Array:
	var key := "%s %.4f" % [id, width]
	if key not in _rims:
		var grown: Array[PackedVector2Array] = []
		# The geometry works in whole steps that are too coarse for a shape one unit long.
		for points: PackedVector2Array in shape_of(id)["solid"]:
			var large := Transform2D(0.0, Vector2.ONE * 1000.0, 0.0, Vector2.ZERO) * points
			for piece in Geometry2D.offset_polygon(large, width * 1000.0, Geometry2D.JOIN_ROUND):
				if Geometry2D.is_polygon_clockwise(piece) == Geometry2D.is_polygon_clockwise(large):
					grown.append(Transform2D(0.0, Vector2.ONE * 0.001, 0.0, Vector2.ZERO) * piece)
		_rims[key] = grown
	return _rims[key]


## A rim in ink, if any, keeps the outline readable over the world.
static func draw(
	canvas: CanvasItem, id: StringName, middle: Vector2, length: float, color: Color,
	glow: Color, rim: float = 0.0
) -> void:
	var shape := shape_of(id)
	canvas.draw_set_transform(middle, 0.0, Vector2.ONE * length)
	if rim > 0.0:
		for points: PackedVector2Array in _rim_of(id, rim / length):
			canvas.draw_colored_polygon(points, Color(UiStyle.INK, color.a))
	# Dark plates stay darker than the light ones, so the weapon keeps its own drawing.
	var layers := {"solid": color.lerp(UiStyle.INK, 0.52), "light": color, "glow": glow}
	for layer: String in layers:
		var tone: Color = layers[layer]
		tone.a = color.a
		for points: PackedVector2Array in shape[layer]:
			canvas.draw_colored_polygon(points, tone)
	canvas.draw_set_transform(Vector2.ZERO)
