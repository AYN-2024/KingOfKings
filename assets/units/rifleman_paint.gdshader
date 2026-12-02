shader_type spatial;
// Rifleman paint, per pixel, from the rest-pose position the rig script stores in the UVs:
// UV = (x, y), UV2 = (z, normal z). glTF space: Y up, height 1, front +Z.
// After the owner's design sheet: blue helmet with a white chevron, yellow goggles, beard,
// blue armour plates over a dark uniform, khaki belt, dark boots and gloves.
uniform int team = 0; // 0 player blue, 1 enemy red, 2 nobody grey
uniform float roughness_v = 0.8;

const vec3 BLUE = vec3(0.24, 0.44, 0.84);
const vec3 RED = vec3(0.84, 0.24, 0.22);
const vec3 GREY = vec3(0.55, 0.56, 0.58);
const vec3 UNIFORM_C = vec3(0.22, 0.22, 0.23);
const vec3 KHAKI = vec3(0.74, 0.64, 0.42);
const vec3 SKIN = vec3(0.91, 0.72, 0.56);
const vec3 BEARD = vec3(0.42, 0.28, 0.18);
const vec3 BOOTS = vec3(0.17, 0.13, 0.10);
const vec3 GOGGLES = vec3(0.98, 0.78, 0.22);
const vec3 WHITE = vec3(0.96, 0.96, 0.94);
const vec3 GLOVE = vec3(0.30, 0.26, 0.22);

vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }

void fragment() {
	float x = UV.x; float y = UV.y; float z = UV2.x; float nz = UV2.y;
	float ax = abs(x);
	vec3 team_c = team == 0 ? BLUE : (team == 1 ? RED : GREY);
	vec3 c = UNIFORM_C;
	if (y < 0.105) {
		c = BOOTS;
	} else if (y < 0.405) {
		c = UNIFORM_C;
	} else if (y < 0.475 && ax < 0.30) {
		c = KHAKI; // belt
	} else if (y < 0.70) {
		// armour plates front and back, dark at the sides; shoulder pads
		bool plate = ax < 0.165 && abs(z) > 0.035;
		bool shoulder = ax > 0.19 && y > 0.565;
		c = (plate || shoulder) ? team_c : UNIFORM_C;
		// two khaki chest pouches
		if (y > 0.49 && y < 0.56 && z > 0.07 && ax > 0.03 && ax < 0.13) { c = KHAKI; }
	}
	// arms below the shoulder pads, gloved hands
	if (ax > 0.215 && y > 0.14 && y < 0.565) { c = UNIFORM_C; }
	if (ax > 0.31 && y > 0.14 && y < 0.36) { c = GLOVE; }
	if (y >= 0.70) {
		c = team_c; // helmet
		bool front = z > 0.03 && nz > 0.2 && ax < 0.135;
		if (front && y < 0.865) {
			c = y < 0.775 ? BEARD : SKIN;
			if (y > 0.80) { c = GOGGLES; }
		}
		if (ax > 0.13 && y > 0.74 && y < 0.88) { c = UNIFORM_C; } // ear muffs
		// white chevron above the goggles: a V pointing down
		float v = y - (0.885 + ax * 0.55);
		if (z > 0.04 && nz > 0.15 && ax < 0.075 && v > -0.014 && v < 0.014) { c = WHITE; }
	}
	ALBEDO = lin(c);
	ROUGHNESS = roughness_v;
}
