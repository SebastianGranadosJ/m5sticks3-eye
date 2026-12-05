// Eye demo: blood flow simulation for the tear of blood ("fluid" mode).
//
// Instead of drawing a drop with a formula, the blood is simulated on a grid:
// every texel is a cell of skin. Each frame this shader reads the previous
// frame (input 0, through feedback_blood) and writes the next one:
//   r = how much blood is on the cell (its thickness, in screen units)
//   g = how dry that blood is (0 = fresh .. 1 = dry)
//
// The rules, per frame:
// - Source: for a moment after a KEY1 click the eye bleeds into a spot on the
//   lower lid margin. The margin holds a lot of blood, so it pools there and
//   a bead swells until it is too heavy to hold.
// - Running: blood thicker than the skin can hold ("grip", different in every
//   spot) slides one cell down, now and then to the side, so a drop runs,
//   leaves a film behind, stalls where the skin holds it and lurches on. It
//   keeps going off the bottom of the image if it has enough blood left.
// - Leveling: thick blood spreads a little sideways, which gives it width.
// - Drying: blood gets drier over time and, once dry, fades away.
//
// Nothing is created or destroyed except at the source, at the image edges and
// by drying, so the drop really runs out of blood as it leaves its trail.

uniform vec4 uTear;      // x = seconds since the click (-1 = no tear), from script_tear
uniform float uTearSeed; // random per tear
uniform vec2 uLid;       // x = lookUp, y = blink: where the lower lid is

out vec4 fragColor;

const float TEAR_X = -0.17;      // where the eye bleeds (same as glsl_eye)
const float GRIP = 0.0011;       // thickness the skin holds before blood slides
const float LID_HOLD = 6.0;      // how much more the lid margin holds (the bead)
const float RATE = 0.9;          // share of the excess that slides each frame
const float SPREAD = 0.12;       // sideways leveling of the excess
const float DRIFT = 0.30;        // how much a drop wanders sideways
const float SOURCE = 0.0034;     // thickness added per frame in the middle of the source
const float SOURCE_TIME = 1.3;   // seconds the eye keeps bleeding
const float DRY_TIME = 4.5;      // seconds until blood is dry
const float FADE = 0.03;         // share of dry blood that vanishes per frame
const float FRONT = 4.0;         // how much harder it is to run onto dry skin
const float WET = 0.0003;        // thinner than this counts as dry skin
const float DT = 1.0 / 60.0;     // one frame

ivec2 gRes;

float hash(vec2 p)
{
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p)
{
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x),
			   mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

// Lower lid height at x: same shape as the eye opening in glsl_eye.
float lowerLidY(float x)
{
	const float W = 0.60;
	float f = pow(max(1.0 - (x / W) * (x / W), 0.0), 0.72);
	return mix(-(0.21 - 0.02 * uLid.x) * f, -0.06 * f, uLid.y * 0.25);
}

// Cell -> screen units (same space as glsl_eye: y in -0.5..0.5).
vec2 cellUV(ivec2 c)
{
	vec2 res = vec2(gRes);
	return ((vec2(c) + 0.5) - 0.5 * res) / res.y;
}

bool inside(ivec2 c) { return all(greaterThanEqual(c, ivec2(0))) && all(lessThan(c, gRes)); }

vec4 cell(ivec2 c) { return inside(c) ? texelFetch(sTD2DInputs[0], c, 0) : vec4(0.0); }

// How far below the lower lid a cell is (< 0 = on the eye, no blood there).
float belowLid(ivec2 c) { vec2 p = cellUV(c); return lowerLidY(p.x) - p.y; }

// How much blood the skin holds at this cell before it slides.
float grip(ivec2 c)
{
	vec2 p = cellUV(c);
	float g = GRIP * (0.5 + 1.0 * noise(p * 55.0 + uTearSeed * 1.37));
	return g * (1.0 + LID_HOLD * (1.0 - smoothstep(0.003, 0.012, belowLid(c))));
}

// Which way c's outflow goes: straight down, or down and one cell to the side.
// It all goes one way (splitting it would smear the drop sideways); the way
// changes slowly down the skin, so the drop wanders as a whole.
int flowSide(ivec2 c)
{
	vec2 p = cellUV(c);
	float b = noise(p * vec2(7.0, 22.0) + vec2(uTearSeed, uTearSeed * 0.7)) * 2.0 - 1.0;
	return abs(b) > 1.0 - DRIFT ? (b > 0.0 ? 1 : -1) : 0;
}

// Blood that leaves cell c this frame. Wetting dry skin costs more than
// running over the wet trail, so the front holds back, blood piles up behind
// it into a drop, and then the drop breaks through.
float outflow(ivec2 c, vec4 s)
{
	ivec2 t = c + ivec2(flowSide(c), -1);
	float g = grip(c) * (cell(t).r < WET ? FRONT : 1.0);
	return max(s.r - g, 0.0) * RATE;
}

void main()
{
	gRes = ivec2(uTD2DInfos[0].res.zw);
	ivec2 c = ivec2(gl_FragCoord.xy);
	vec4 s = cell(c);
	float h = s.r, dry = s.g;

	if (belowLid(c) < 0.0) { fragColor = vec4(0.0); return; }   // on the eye: no blood

	// what stays: everything that does not slide down
	float stay = h - outflow(c, s);
	float mass = stay;
	float dryMass = stay * min(dry + DT / DRY_TIME, 1.0);

	// what slides in from the three cells above (texel y grows upward)
	for (int dx = -1; dx <= 1; dx++)
	{
		ivec2 a = c + ivec2(-dx, 1);
		if (!inside(a)) continue;
		vec4 sa = cell(a);
		if (flowSide(a) != dx) continue;
		float m = outflow(a, sa);
		mass += m;
		dryMass += m * sa.g;
	}

	// leveling: thick blood evens out with its left and right neighbors
	float ex = max(h - grip(c), 0.0);
	for (int dx = -1; dx <= 1; dx += 2)
	{
		ivec2 n = c + ivec2(dx, 0);
		if (!inside(n) || belowLid(n) < 0.0) continue;
		vec4 sn = cell(n);
		float flux = SPREAD * 0.5 * (max(sn.r - grip(n), 0.0) - ex);
		mass += flux;
		dryMass += flux * (flux > 0.0 ? sn.g : dry);
	}

	// the source: a spot on the lid margin bleeds for a moment
	float age = uTear.x;
	if (age >= 0.0 && age < SOURCE_TIME)
	{
		vec2 p = cellUV(c);
		float dxs = (p.x - TEAR_X) / 0.007;
		float band = 1.0 - smoothstep(0.0, 0.007, belowLid(c));
		float ramp = smoothstep(0.0, 0.3, age) * (1.0 - smoothstep(SOURCE_TIME - 0.3, SOURCE_TIME, age));
		mass += SOURCE * ramp * band * exp(-dxs * dxs);
	}

	mass = max(mass, 0.0);
	float d = mass > 1e-7 ? clamp(dryMass / mass, 0.0, 1.0) : 0.0;
	mass *= 1.0 - FADE * smoothstep(0.75, 1.0, d);   // dry blood flakes away
	if (mass < 1e-5) { mass = 0.0; d = 0.0; }
	fragColor = vec4(mass, d, 0.0, 1.0);
}
