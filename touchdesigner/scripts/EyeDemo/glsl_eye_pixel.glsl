// Eye demo: a ray-traced 3D eyeball that looks where the stick points.
//
// The eyeball is a sphere (radius 1) seen from a camera on +Z. It rotates as
// a whole, so the iris and pupil slide across it like a real eye. Everything
// (iris fibers, veins, eyelids, skin) is procedural: no textures needed.
//
// Uniforms (set on the GLSL TOP's Vectors page):
//   uLook   x = left/right, y = up/down, each -1..1 (already smoothed)
//   uBlink  0 = open .. 1 = closed
//   uPupil  0 = normal .. 1 = fully dilated (driven by the mic)
//   uTime   seconds, for subtle living motion and grain
//   uRoll   "possessed" roll, in turns (0..1): the eyeball turns upward around
//           its horizontal axis, so the pupil goes over the top, round the
//           back and comes back from the bottom (script_roll, KEY1 held)
//   uTear0..uTear3  tears of blood (script_tear, KEY1 click), up to 4 at once
//           so they pile up: x = seconds since it started (-1 = none), y = how
//           far the drop has run below the lid, z = drop radius, w = the
//           drop's shape (0 round, > 0 long and thin, < 0 squashed); screen units
//   uTearSeeds  random per tear (one per component): each one's path

uniform vec2 uLook;
uniform float uBlink;
uniform float uPupil;
uniform float uTime;
uniform float uRoll;
uniform vec4 uTear0;
uniform vec4 uTear1;
uniform vec4 uTear2;
uniform vec4 uTear3;
uniform vec4 uTearSeeds;

out vec4 fragColor;

const float PI = 3.14159265;

// ---------------------------------------------------------------- noise
// Stable hash (Dave Hoskins' hash12): no blocky artifacts at the back of the
// eyeball, which only shows while the eye rolls.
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

float fbm(vec2 p)
{
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + 17.1; a *= 0.5; }
	return v;
}

// Iris texture in polar coordinates, seamless around the circle: the angle
// becomes a point on a circle of circumference ~k noise cells, so values vary
// fast around the iris (radial fibers) and slowly outward.
// s = angle 0..1, r = radius (0 = center, 1 = iris edge).
float irisNoise(float s, float r, float k)
{
	float a = s * 2.0 * PI;
	return fbm(vec2(cos(a), sin(a)) * (k / (2.0 * PI)) + vec2(r * 3.0, -r * 1.7));
}

// ---------------------------------------------------------------- eyeball
vec3 shadeEye(vec3 n, vec3 rd, out float isIris)
{
	// Eye frame: fwd = where the eye looks.
	float yawA = uLook.x * 0.42;
	float pitchA = uLook.y * 0.30;
	vec3 fwd = normalize(vec3(sin(yawA) * cos(pitchA), sin(pitchA), cos(yawA) * cos(pitchA)));
	vec3 right = normalize(cross(vec3(0, 1, 0), fwd));
	vec3 up = cross(fwd, right);
	// possessed roll: turn the whole eye frame upward around its right axis
	float rollA = uRoll * 2.0 * PI;
	vec3 rolledFwd = fwd * cos(rollA) + up * sin(rollA);
	up = up * cos(rollA) - fwd * sin(rollA);
	fwd = rolledFwd;
	vec3 l = vec3(dot(n, right), dot(n, up), dot(n, fwd));   // normal in eye space

	float theta = acos(clamp(l.z, -1.0, 1.0));               // angle from the eye's axis
	float ang = atan(l.y, l.x);
	float s = (ang + PI) / (2.0 * PI);

	const float IRIS_A = 0.34;                               // iris radius, in radians
	float r = theta / IRIS_A;

	// --- sclera: off-white, pinker toward the back, with veins ---
	vec3 sclera = vec3(0.94, 0.91, 0.87);
	sclera = mix(sclera, vec3(0.86, 0.58, 0.54), smoothstep(0.8, 1.7, theta) * 0.55);
	vec2 vp = l.xy * 3.2 + l.z * 1.7;
	float veins = 1.0 - abs(fbm(vp * 1.6) * 2.0 - 1.0);
	veins = pow(veins, 14.0) * smoothstep(0.75, 1.5, theta);
	float fine = pow(1.0 - abs(fbm(vp * 4.0 + 3.1) * 2.0 - 1.0), 22.0) * smoothstep(0.65, 1.4, theta);
	sclera = mix(sclera, vec3(0.62, 0.04, 0.05), clamp(veins * 0.85 + fine * 0.5, 0.0, 1.0));

	// --- iris ---
	float hippus = 0.015 * sin(uTime * 1.7) + 0.01 * sin(uTime * 3.1);
	float pupilR = mix(0.30, 0.62, clamp(uPupil, 0.0, 1.0)) + hippus;
	float fib = irisNoise(s, r, 70.0);
	float fib2 = irisNoise(s, r * 0.5, 23.0);
	vec3 gold = vec3(1.0, 0.52, 0.10);
	vec3 teal = vec3(0.02, 0.62, 0.66);
	vec3 deep = vec3(0.01, 0.16, 0.30);
	float t = smoothstep(pupilR + 0.04, 0.72, r + (fib2 - 0.5) * 0.35);
	vec3 iris = mix(gold, teal, t);
	iris = mix(iris, deep, smoothstep(0.7, 1.0, r));
	iris *= 0.35 + 1.3 * fib;                                 // radial fibers
	float crypts = smoothstep(0.62, 0.72, irisNoise(s, r * 1.4, 18.0));
	iris *= 1.0 - crypts * 0.5 * smoothstep(pupilR, 0.9, r);
	// collarette: bright wavy ring around the pupil
	float collR = pupilR + 0.16 + (fib2 - 0.5) * 0.08;
	iris += vec3(1.0, 0.7, 0.3) * smoothstep(0.035, 0.0, abs(r - collR)) * 0.22 * (0.5 + fib);
	// glow from the inner iris, gives it a lit-from-within look
	iris += gold * 0.35 * smoothstep(pupilR + 0.25, pupilR, r);
	// dark limbal ring at the edge
	iris *= mix(1.0, 0.15, smoothstep(0.82, 1.0, r));

	// --- pupil ---
	float edgeN = (irisNoise(s, 0.2, 40.0) - 0.5) * 0.03;
	float pupil = smoothstep(pupilR + 0.015 + edgeN, pupilR - 0.015 + edgeN, r);
	iris = mix(iris, vec3(0.005, 0.004, 0.006), pupil);

	float irisMask = smoothstep(1.03, 0.97, r);
	isIris = irisMask;
	vec3 col = mix(sclera, iris, irisMask);

	// --- lighting ---
	vec3 L = normalize(vec3(-0.45, 0.55, 0.75));
	float diff = max(dot(n, L), 0.0);
	float shade = 0.32 + 0.78 * diff;
	col *= mix(shade, 1.0, irisMask * 0.35);                  // the iris glows a bit, so less shading

	// wet cornea: sharp key highlight, soft window highlight, cool fresnel
	vec3 refl = reflect(rd, n);
	float spec = pow(max(dot(refl, L), 0.0), 220.0) * 2.2;
	spec += pow(max(dot(refl, normalize(vec3(0.6, 0.3, 0.75))), 0.0), 40.0) * 0.18;
	float fres = pow(1.0 - max(dot(-rd, n), 0.0), 3.0);
	col += vec3(spec);
	col += vec3(0.25, 0.4, 0.55) * fres * 0.35;
	return col;
}

// ---------------------------------------------------------------- skin
vec3 skin(vec2 uv)
{
	float pores = fbm(uv * 38.0) * 0.6 + fbm(uv * 9.0) * 0.4;
	vec3 base = mix(vec3(0.07, 0.035, 0.045), vec3(0.18, 0.08, 0.09), pores);
	// red rim light from the right, like the eye sits in a dark room
	base += vec3(0.35, 0.05, 0.04) * smoothstep(0.3, 1.0, uv.x) * 0.5;
	return base;
}

// ---------------------------------------------------------------- blood tear
// The drop itself is simulated in script_tear; this draws it in 3D with
// raymarched signed distance fields (SDF). The skin is the plane z = 0 (z
// points at the camera) and the blood is a set of shapes sitting on it,
// blended with smooth unions so they flow into each other like liquid:
//   - a pool along the lower lid margin,
//   - the trail: a flat tube half sunk into the skin, along the drop's path,
//   - the drop: a dome, with a tail that tapers up into the trail. While it
//     swells on the lid it hangs from the pool by a neck that thins as it
//     breaks off.
// Each pixel sends a ray down to the blood. Where it hits, the ray bends
// into the blood (refraction) and the blood's color comes from how far the
// light travels through it before it reaches the skin (Beer-Lambert): thin
// edges let deep red through, the thick drop is nearly black. The skin is
// seen through it, a little distorted. Blood also casts a soft shadow from
// the eye's key light and darkens the skin where it touches it.
const float TEAR_X = -0.17;   // where the tear wells up on the lower lid
const vec3 KEY_L = vec3(-0.45, 0.55, 0.75);   // the eye's key light (normalized below)
const float DROP_SIZE = 0.68;   // drawn drop size vs the simulated one (smaller = more discreet)
const float TRAIL_SIZE = 0.80;  // trail width

// Lower lid height at x: same shape as the eye opening in main().
float lowerLidY(float x, float lookUp, float blink)
{
	const float W = 0.60;
	float f = pow(max(1.0 - (x / W) * (x / W), 0.0), 0.72);
	return mix(-(0.21 - 0.02 * lookUp) * f, -0.06 * f, blink * 0.25);
}

// Where the running drop is at distance s below the lid: it wanders sideways.
float tearPathX(float s, float seed)
{
	return TEAR_X + 0.011 * (noise(vec2(s * 7.0, seed)) * 2.0 - 1.0)
				  + 0.004 * sin(s * 23.0 + seed);
}

float smin(float a, float b, float k)
{
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

// Inigo Quilez's ellipsoid distance (a good bound, not exact).
float sdEllipsoid(vec3 p, vec3 r)
{
	float k0 = length(p / r);
	float k1 = length(p / (r * r));
	return k0 * (k0 - 1.0) / k1;
}

// A cone with round ends: radius r1 at a, r2 at b.
float sdRoundCone(vec3 p, vec3 a, vec3 b, float r1, float r2)
{
	vec3 ba = b - a;
	float l2 = dot(ba, ba);
	float rr = r1 - r2;
	float a2 = l2 - rr * rr;
	float il2 = 1.0 / l2;
	vec3 pa = p - a;
	float y = dot(pa, ba);
	float z = y - l2;
	vec3 xv = pa * l2 - ba * y;
	float x2 = dot(xv, xv);
	float y2 = y * y * l2;
	float z2 = z * z * l2;
	float k = sign(rr) * rr * rr * x2;
	if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
	if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
	return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}

// Tear state for this frame, shared by every SDF evaluation.
struct Tear { float age, head, r, sq, seed, lidY, fade, poolR, spread; vec2 lid; vec3 c; float slope; };
const int MAX_TEARS = 4;
Tear gTs[MAX_TEARS];   // every running tear
Tear gT;               // the one being evaluated
int gCount;            // how many are running

void fillTear(inout Tear T, vec4 u, float seed, vec2 lid)
{
	T.age = u.x; T.head = u.y; T.r = max(u.z * DROP_SIZE, 1e-4); T.seed = seed;
	T.sq = clamp(u.w, -0.35, 1.0);
	T.lid = lid;
	T.lidY = lowerLidY(TEAR_X, lid.x, lid.y);
	T.fade = 1.0 - smoothstep(5.5, 9.0, T.age);
	T.poolR = 0.0055 * smoothstep(0.0, 0.5, T.age);
	T.spread = 0.035 + 0.06 * smoothstep(0.0, 2.0, T.age);
	float st = 1.0 + T.sq;
	float h = T.head;
	T.slope = (tearPathX(h + 0.01, T.seed) - tearPathX(max(h - 0.01, 0.0), T.seed))
			/ (h + 0.01 - max(h - 0.01, 0.0));
	// the dome's center sits a little under the skin, so it shows as a cap
	T.c = vec3(tearPathX(h, T.seed), T.lidY - h - T.r * (0.45 + 0.3 * st), -T.r * 0.25);
}

// Collects the running tears. Returns false if there are none.
bool setupTears(vec2 lid)
{
	vec4 u[MAX_TEARS] = vec4[](uTear0, uTear1, uTear2, uTear3);
	gCount = 0;
	for (int i = 0; i < MAX_TEARS; i++)
		if (u[i].x >= 0.0) { fillTear(gTs[gCount], u[i], uTearSeeds[i], lid); gCount++; }
	if (gCount > 0) gT = gTs[0];
	return gCount > 0;
}

// Trail width at distance s below the lid: wider near the source, ragged.
float trailW(float s)
{
	return TRAIL_SIZE * mix(0.026, max(gT.r, 0.010), clamp(s / max(gT.head, 1e-3), 0.0, 1.0))
		 * (0.75 + 0.5 * noise(vec2(s * 35.0, gT.seed + 7.0)))
		 * (0.9 + 0.2 * noise(vec2(s * 60.0, gT.seed + 3.0)));
}

// Distance from p to the blood of the tear in gT (screen units).
float tearOne(vec3 p)
{
	float r = gT.r, st = 1.0 + gT.sq;

	// pool along the lid margin: a tube that follows the lid, thickest where
	// the tear wells up
	float lidHere = lowerLidY(p.x, gT.lid.x, gT.lid.y);
	float gx = (p.x - TEAR_X) / gT.spread;
	float pr = gT.poolR * exp(-gx * gx) + 1e-5;
	float pool = length(vec2(p.y - (lidHere - 0.0025), p.z + pr * 0.45)) - pr;

	// trail: a tube sunk into the skin so only a flat film shows
	float s = gT.lidY - p.y;
	float sc = clamp(s, 0.0, gT.head);
	float w = trailW(sc);
	float trail = length(vec3(p.x - tearPathX(sc, gT.seed), (s - sc) * 1.2, p.z + w * 0.8)) - w;
	trail *= 0.8;   // the path wanders: stay a safe bound

	// the drop: an ellipsoid dome, thinner and longer as it stretches
	vec3 q = p - gT.c;
	q.x += gT.slope * q.y;                                    // lean along the path
	vec2 dir = normalize(q.xy + 1e-5);
	float edge = 1.0 + (0.04 + 0.06 * min(abs(gT.sq), 1.0))
					 * (noise(dir * 1.7 + vec2(gT.seed, gT.head * 45.0)) * 2.0 - 1.0);
	vec3 er = vec3(r / sqrt(st), r * st * (q.y < 0.0 ? 0.9 : 1.05), r * 0.95) * edge;
	float drop = sdEllipsoid(q, er);
	// its tail tapers up into the trail (or, on the lid, into the pool: the neck)
	float tl = r * (0.9 + 1.4 * max(gT.sq, 0.0));
	vec3 tb = gT.c + vec3(-gT.slope * tl, tl, gT.r * 0.1);
	float tail = sdRoundCone(p, gT.c + vec3(0.0, 0.0, 0.0), tb, r * 0.55 / sqrt(st), max(trailW(gT.head) * 0.7, 0.002));

	float d = smin(drop, tail, r * 0.5);
	d = smin(d, trail, 0.006);
	d = smin(d, pool, 0.006);
	return d;
}

// Distance to all the blood: every running tear, flowing into each other.
float tearSDF(vec3 p)
{
	float d = 1e3;
	for (int i = 0; i < gCount; i++) { gT = gTs[i]; d = smin(d, tearOne(p), 0.004); }
	return d;
}

// Age of the tear whose blood is at p (for how dry it looks there).
float tearAgeAt(vec3 p)
{
	float best = 1e3, age = 0.0;
	for (int i = 0; i < gCount; i++)
	{
		gT = gTs[i];
		float d = tearOne(p);
		if (d < best) { best = d; age = gTs[i].age; }
	}
	return age;
}

vec3 tearNormal(vec3 p)
{
	const vec2 k = vec2(1.0, -1.0) * 0.0005;
	return normalize(k.xyy * tearSDF(p + k.xyy) + k.yyx * tearSDF(p + k.yyx)
				   + k.yxy * tearSDF(p + k.yxy) + k.xxx * tearSDF(p + k.xxx));
}

// Soft shadow from the key light on a point of the skin (1 = lit).
float tearShadow(vec3 p)
{
	vec3 L = normalize(KEY_L);
	float res = 1.0, t = 0.002;
	for (int i = 0; i < 24; i++)
	{
		float h = tearSDF(p + L * t);
		res = min(res, 10.0 * h / t);
		t += clamp(h, 0.002, 0.01);
		if (res < 0.0 || t > 0.08) break;
	}
	return clamp(res, 0.0, 1.0);
}

vec3 bloodTear(vec3 col, vec2 uv, vec2 lid, float px)
{
	if (!setupTears(lid)) return col;
	// only work near the tear
	if (abs(uv.x - TEAR_X) > 0.12 || uv.y > gT.lidY + 0.03) return col;

	float lidHere = lowerLidY(uv.x, lid.x, lid.y);
	float onSkin = smoothstep(-0.002, 0.003, lidHere - uv.y);   // blood never covers the eye

	// shadow and contact darkening on the skin around the blood
	float dSkin = tearSDF(vec3(uv, 0.0003));
	float sh = tearShadow(vec3(uv, 0.0004));
	float contact = smoothstep(0.0, 0.006, dSkin);
	vec3 skinCol = col * mix(0.55, 1.0, sh) * mix(0.75, 1.0, contact);
	float fadeMax = 0.0;                                      // the shadow goes with the blood
	for (int i = 0; i < gCount; i++) fadeMax = max(fadeMax, gTs[i].fade);
	col = mix(col, skinCol, onSkin * fadeMax);

	// ray straight down from above the blood
	vec3 ro = vec3(uv, 0.05), rd = vec3(0.0, 0.0, -1.0);
	float t = 0.0;
	bool hit = false;
	for (int i = 0; i < 64; i++)
	{
		vec3 p = ro + rd * t;
		if (p.z < 0.0) break;                                 // reached the skin: no blood here
		float d = tearSDF(p);
		if (d < 0.00015) { hit = true; break; }
		t += d;
	}
	if (!hit) return col;

	vec3 p = ro + rd * t;
	vec3 n = tearNormal(p);
	float ageHere = tearAgeAt(p);
	float dry = smoothstep(1.5, 6.0, ageHere);
	// fading out: dry blood flakes away in patches, thin edges first, instead
	// of the whole trail vanishing at once (same timing: gone by TEAR_LIFE)
	float fadeHere = clamp((9.0 - ageHere) / 3.5, 0.0, 1.0);  // 1 until 5.5 s, 0 at 9 s
	float flake = noise(p.xy * 70.0 + 3.1) * 0.65 + noise(p.xy * 190.0 + 8.7) * 0.35;
	flake = clamp((flake - 0.25) / 0.5, 0.0, 1.0);
	float thin = 1.0 - smoothstep(0.0, 0.004, p.z);
	float order = clamp(0.7 * flake + 0.3 * thin, 0.0, 1.0);    // 1 = goes first
	float when = mix(0.04, 0.9, order);                        // fade level where this spot goes
	float alpha = smoothstep(when - 0.07, when + 0.07, fadeHere);

	// the light goes in (bending) and travels through the blood to the skin
	vec3 rr = refract(rd, n, 1.0 / 1.36);
	float path = p.z / max(-rr.z, 0.2);                       // distance through the blood
	vec2 skinUV = p.xy + rr.xy * path;                        // the skin seen through it, distorted
	vec3 under = skin(skinUV) * mix(0.55, 1.0, tearShadow(vec3(skinUV, 0.0004)));
	// it comes back up to the eye the same way: about twice the path
	vec3 sigma = vec3(90.0, 1400.0, 1200.0);
	vec3 trans = exp(-sigma * path * 2.0);
	vec3 blood = vec3(0.15, 0.004, 0.006);                   // light scattered back by the blood itself
	vec3 c = under * trans * 0.8 + blood * (1.0 - exp(-path * 400.0));
	c = mix(c, c * vec3(0.5, 0.35, 0.3) + vec3(0.01, 0.003, 0.002), dry);   // drying: brown-black

	// surface: soft key light on the body, a faint red glint, a dim reflection
	vec3 L = normalize(KEY_L);
	float ndl = dot(n, L);
	c *= 0.8 + 0.3 * ndl;
	vec3 refl = reflect(rd, n);
	float spec = pow(max(dot(refl, L), 0.0), 120.0) * 0.25 * (1.0 - 0.8 * dry);
	float fres = 0.04 + 0.96 * pow(1.0 - max(dot(-rd, n), 0.0), 5.0);
	// the dark room seen in the wet surface: a soft, dim glow toward the light,
	// wide (no sharp white spot), so the drop reads as round without shine
	float env = smoothstep(-0.1, 1.0, dot(refl, L));
	c += vec3(0.55, 0.28, 0.26) * spec
	   + vec3(0.30, 0.16, 0.15) * env * env * (0.08 + 0.5 * fres) * (1.0 - 0.7 * dry);

	// soft edge where the film meets the skin
	float cover = smoothstep(0.0, px * 1.5, -dSkin) * onSkin;
	cover = max(cover, onSkin * step(0.0004, p.z));
	return mix(col, c, cover * alpha);
}

void main()
{
	vec2 res = uTDOutputInfo.res.zw;
	vec2 uv = (vUV.st * res - 0.5 * res) / res.y;             // y in -0.5..0.5, x scaled
	float px = 1.5 / res.y;                                   // one pixel, for anti-aliasing

	// ---- eyelid opening (almond shape), in screen space ----
	const float W = 0.60;
	float f = pow(max(1.0 - (uv.x / W) * (uv.x / W), 0.0), 0.72);
	float lookUp = clamp(uLook.y, -1.0, 1.0);
	float upperOpen = (0.30 + 0.05 * lookUp + 0.015) * f;
	float lowerOpen = -(0.21 - 0.02 * lookUp) * f;
	float closedY = -0.06 * f;
	float blink = clamp(uBlink, 0.0, 1.0);
	float upper = mix(upperOpen, closedY, blink);
	float lower = mix(lowerOpen, closedY, blink * 0.25);
	float dUp = upper - uv.y;                                 // > 0 below the upper lid
	float dLo = uv.y - lower;                                 // > 0 above the lower lid
	float inside = smoothstep(-px, px, dUp) * smoothstep(-px, px, dLo);

	// ---- eyeball ----
	vec3 ro = vec3(0.0, 0.0, 3.2);
	vec3 rd = normalize(vec3(uv, -1.95));   // eyeball a bit wider than the opening
	float b = dot(ro, rd);
	float h = b * b - (dot(ro, ro) - 1.0);
	vec3 eye = vec3(0.30, 0.06, 0.07);                        // pink tissue behind the eyeball
	if (h > 0.0)
	{
		float tHit = -b - sqrt(h);
		vec3 n = normalize(ro + tHit * rd);
		float isIris;
		eye = shadeEye(n, rd, isIris);
	}
	// contact shadow where the lids touch the eye
	float ao = smoothstep(0.0, 0.07, min(dUp, dLo));
	float aoTop = smoothstep(0.0, 0.12, dUp);
	eye *= mix(0.25, 1.0, ao) * mix(0.6, 1.0, aoTop);

	// ---- lids and skin ----
	vec3 sk = skin(uv);
	// lid bulge: a little lighter just outside the opening
	float lidUp = smoothstep(0.0, 0.05, -dUp) * smoothstep(0.16, 0.03, -dUp);
	float lidLo = smoothstep(0.0, 0.04, -dLo) * smoothstep(0.10, 0.02, -dLo);
	float lidMask = smoothstep(W + 0.04, W - 0.10, abs(uv.x));
	sk += vec3(0.10, 0.05, 0.05) * (lidUp + lidLo * 0.6) * lidMask;
	// crease above the upper lid
	float crease = smoothstep(0.012, 0.0, abs(-dUp - 0.10 * f - 0.03));
	sk *= 1.0 - crease * 0.45 * f;
	// lash lines
	float lashUp = smoothstep(0.016, 0.004, abs(dUp + 0.006)) * smoothstep(W + 0.02, W - 0.12, abs(uv.x));
	float lashLo = smoothstep(0.007, 0.002, abs(dLo + 0.003)) * smoothstep(W, W - 0.15, abs(uv.x));
	sk = mix(sk, vec3(0.015, 0.01, 0.012), max(lashUp, lashLo * 0.7));

	vec3 col = mix(sk, eye, inside);
	col = bloodTear(col, uv, vec2(lookUp, blink), px);

	// ---- vignette and grain ----
	float vig = smoothstep(1.15, 0.25, length(uv * vec2(0.85, 1.25)));
	col *= vig;
	col += (hash(vUV.st * res + fract(uTime) * 100.0) - 0.5) * 0.03;

	fragColor = TDOutputSwizzle(vec4(max(col, 0.0), 1.0));
}
