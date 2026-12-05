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
//   uTear   tear of blood (script_tear, KEY1 click): x = seconds since it
//           started (-1 = none), y = how far the drop has run below the lid,
//           z = drop radius, w = drop speed (screen units)
//   uTearSeed  random per tear, so each one takes its own path
//   uTearStretch  the drop's shape: 0 round, > 0 long and thin, < 0 squashed
//   uTearFluid  1 = draw the blood simulated by glsl_blood (input 0: r = thickness,
//               g = dryness) instead of the drop drawn from uTear (Fluid tear par)

uniform vec2 uLook;
uniform float uBlink;
uniform float uPupil;
uniform float uTime;
uniform float uRoll;
uniform vec4 uTear;
uniform float uTearSeed;
uniform float uTearStretch;
uniform float uTearFluid;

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
// The drop itself is simulated in script_tear; this draws it. The blood is a
// height field (how thick it is at each point) lit like the eye. Blood is
// dense and dark: even a thin film hides the skin, thin edges glow deep red
// where light gets in, and the surface is matte: it only catches a faint
// red glint from the same key light. It turns brown-black as it dries.
const float TEAR_X = -0.17;   // where the tear wells up on the lower lid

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

// Blood thickness at uv (screen units). lid = (lookUp, blink).
float tearHeight(vec2 uv, vec2 lid)
{
	float age = uTear.x;
	if (age < 0.0) return 0.0;
	float head = uTear.y, r = uTear.z, speed = uTear.w, seed = uTearSeed;
	float fade = 1.0 - smoothstep(5.5, 9.0, age);   // gone by TEAR_LIFE in script_tear
	float lidY = lowerLidY(TEAR_X, lid.x, lid.y);
	float lowerHere = lowerLidY(uv.x, lid.x, lid.y);
	float onSkin = smoothstep(-0.002, 0.003, lowerHere - uv.y);   // below the lower lid

	// pool along the lid margin, spreading from where the tear wells up
	float spread = 0.04 + 0.07 * smoothstep(0.0, 2.0, age);
	// (squares written out: pow() of a negative number is undefined in GLSL)
	float py = (uv.y - lowerHere + 0.001) / 0.0042, pxx = (uv.x - TEAR_X) / spread;
	float pool = exp(-py * py) * exp(-pxx * pxx)
			   * 0.006 * smoothstep(0.0, 0.5, age);

	// trail: a thin film from the lid down to the drop, wider near the source
	float s = lidY - uv.y;
	float trail = 0.0;
	if (s > 0.0 && s < head)
	{
		float w = 0.42 * mix(0.030, max(r, 0.008), s / max(head, 1e-3))
				* (0.75 + 0.5 * noise(vec2(s * 35.0, seed + 7.0)))
				* (0.9 + 0.2 * noise(vec2(s * 60.0, seed + 3.0)));     // ragged edges
		float dx = abs(uv.x - tearPathX(s, seed)) / w;
		// a flat film, a little thicker at its edges (where blood collects as it
		// dries), not a rounded tube
		float film = pow(max(1.0 - dx * dx, 0.0), 0.35);
		float rim = smoothstep(0.55, 0.9, dx) * (1.0 - smoothstep(0.9, 1.0, dx));
		trail = (0.7 * film + 0.35 * rim) * w * 0.3;
	}
	trail *= onSkin;

	// the drop: a dome whose shape keeps changing as it runs. uTearStretch (a
	// spring in script_tear) makes it long and thin when it lurches, round or
	// squashed and wide when it sticks, and it wobbles in between. It leans
	// along its path and its outline shifts as it catches on the skin.
	float sq = clamp(uTearStretch, -0.35, 1.0);
	float st = 1.0 + sq;
	float slope = (tearPathX(head + 0.01, seed) - tearPathX(max(head - 0.01, 0.0), seed))
				/ (head + 0.01 - max(head - 0.01, 0.0));
	vec2 c = vec2(tearPathX(head, seed), lidY - head - r * (0.55 + 0.35 * st));
	vec2 q = (uv - c) / max(r, 1e-4);
	q.x += slope * q.y;                                       // lean along the path
	vec2 dir = normalize(q + 1e-5);
	float edge = 1.0 + (0.05 + 0.08 * min(abs(sq), 1.0))
					 * (noise(dir * 1.7 + vec2(seed, head * 45.0)) * 2.0 - 1.0);
	q.x *= sqrt(st);                                          // thinner as it stretches
	q.y /= st * (q.y > 0.0 ? 1.35 + 1.4 * max(sq, 0.0) : 0.85);   // tail grows on top
	float d2 = dot(q, q) / (edge * edge);
	float drop = sqrt(max(1.0 - d2, 0.0)) * r * 0.85 * (1.0 - 0.2 * sq);
	drop *= smoothstep(-0.004, 0.002, lowerHere - uv.y);

	// smooth union of drop and trail, only where both are there (without that
	// check two zeros also "blend" and a film of blood covers the whole image)
	float k = 0.002;
	float hmax = max(drop, trail);
	float blend = max(k - abs(drop - trail), 0.0) / k;
	blend *= smoothstep(0.0, 0.0004, min(drop, trail));
	return (max(hmax + blend * blend * k * 0.25, pool)) * fade;
}

// Simulated blood (glsl_blood) at uv: r = thickness, g = dryness.
vec2 fluidBlood(vec2 uv)
{
	vec2 res = uTDOutputInfo.res.zw;
	return texture(sTD2DInputs[0], uv * (res.y / res) + 0.5).rg;
}

// Blood thickness at uv, from the simulation or from the drawn drop.
float bloodHeight(vec2 uv, vec2 lid)
{
	return uTearFluid > 0.5 ? fluidBlood(uv).r : tearHeight(uv, lid);
}

vec3 bloodTear(vec3 col, vec2 uv, vec2 lid, float px)
{
	bool fluid = uTearFluid > 0.5;
	if (!fluid && uTear.x < 0.0) return col;
	// the simulation is coarser than the image: take slopes over one of its cells
	float e = fluid ? 1.0 / uTD2DInfos[0].res.w : px;
	float h0 = bloodHeight(uv, lid);
	float hx = bloodHeight(uv + vec2(e, 0.0), lid);
	float hy = bloodHeight(uv + vec2(0.0, e), lid);
	// soft shadow on the skin, down and right of the blood (the key light is up left)
	float hs = bloodHeight(uv + vec2(-0.004, 0.004), lid);
	col *= 1.0 - 0.35 * smoothstep(0.0, 0.004, hs) * (1.0 - smoothstep(0.0, 0.0006, h0));
	if (max(h0, max(hx, hy)) <= 0.0) return col;

	// blood is thick and dark: a thin film already hides the skin, and its
	// surface is not perfectly smooth, so the highlight is small and broken up
	// (a smooth, bright, glowing surface is what made it look like plastic)
	float thick = h0 / 0.008;
	float dry = fluid ? smoothstep(0.2, 0.9, fluidBlood(uv).g) : smoothstep(1.5, 6.0, uTear.x);
	float gloss = 1.0 - 0.8 * dry;
	vec2 micro = vec2(noise(uv * 90.0 + uTearSeed), noise(uv * 90.0 + uTearSeed + 17.0)) - 0.5;
	vec3 n = normalize(vec3(-(hx - h0) / e + micro.x * 0.2, -(hy - h0) / e + micro.y * 0.2, 1.0));

	// the skin seen through the blood: only a little deep red passes
	vec3 blood = vec3(0.13, 0.004, 0.006);
	vec3 c = col * exp(-thick * vec3(3.0, 30.0, 26.0)) * 0.6
		   + blood * (1.0 - exp(-thick * 5.0));
	// where it is thin, light gets in and comes back out deep red
	c += vec3(0.20, 0.008, 0.01) * thick * exp(-thick * 1.3) * 0.7;
	c = mix(c, c * vec3(0.5, 0.35, 0.3) + vec3(0.012, 0.004, 0.002), dry);   // drying: brown-black

	// same key light as the eyeball, soft on the matte body of the blood
	vec3 L = normalize(vec3(-0.45, 0.55, 0.75));
	float ndl = dot(n, L);
	c *= 0.75 + 0.35 * ndl;
	// its volume shows as shading, not shine: darker where the surface curves
	// away at the edges, a touch lighter on top facing the light
	float curve = clamp(length(n.xy) * 1.6, 0.0, 1.0);
	c *= mix(1.0, 0.45, curve * curve) * (1.0 + 0.25 * max(ndl - 0.6, 0.0));
	// no white highlight (that is what made it look like plastic): the room is
	// dark, so the wet surface only catches a faint, tiny glint, tinted red by
	// the blood itself
	vec3 refl = reflect(vec3(0.0, 0.0, -1.0), n);
	float spec = pow(max(dot(refl, L), 0.0), 200.0) * 0.22;
	c += vec3(0.55, 0.28, 0.26) * spec * gloss * smoothstep(0.3, 0.9, thick);

	float cover = smoothstep(0.0, 0.0006, h0);                // soft, anti-aliased edge
	return mix(col, c, cover);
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
