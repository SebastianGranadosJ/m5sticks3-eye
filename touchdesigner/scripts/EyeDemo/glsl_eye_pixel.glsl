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
//   uTear   seconds since a tear of blood started, or -1 for none
//           (script_tear, KEY1 click)

uniform vec2 uLook;
uniform float uBlink;
uniform float uPupil;
uniform float uTime;
uniform float uRoll;
uniform float uTear;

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
const float TEAR_X = -0.17;   // where the tear wells up on the lower lid

// Lower lid height at x: same shape as the eye opening in main().
float lowerLidY(float x, float lookUp, float blink)
{
	const float W = 0.60;
	float f = pow(max(1.0 - (x / W) * (x / W), 0.0), 0.72);
	return mix(-(0.21 - 0.02 * lookUp) * f, -0.06 * f, blink * 0.25);
}

// The path of the tear: it wanders a little sideways as it runs down.
float tearX(float y, float lidY)
{
	float below = lidY - y;
	return TEAR_X + 0.008 * sin(below * 28.0) * smoothstep(0.0, 0.05, below);
}

// Draws the tear over the finished image: a drop swells on the lower lid,
// then runs down the skin (speeding up) and leaves a trail that fades.
vec3 bloodTear(vec3 col, vec2 uv, float age, float lidY, float px)
{
	if (age < 0.0) return col;
	const float SWELL = 0.55;                                 // seconds it grows before it runs
	float r = 0.027 * smoothstep(0.0, SWELL, age);
	float run = max(age - SWELL, 0.0);
	float dropY = lidY - r * 1.1 - 0.06 * pow(run, 1.5);
	vec2 c = vec2(tearX(dropY, lidY), dropY);
	float fade = 1.0 - smoothstep(4.0, 8.5, age);

	vec3 blood = vec3(0.50, 0.01, 0.03);

	// trail: from the lid down to the drop, thinner as it goes
	float onTrail = step(dropY, uv.y) * step(uv.y, lidY + 0.004);
	float w = mix(0.0055, 0.0095, clamp((uv.y - dropY) / max(lidY - dropY, 1e-3), 0.0, 1.0));
	float trail = smoothstep(w + px, w - px, abs(uv.x - tearX(uv.y, lidY))) * onTrail;
	col = mix(col, blood * mix(0.8, 1.15, smoothstep(0.0, w, abs(uv.x - tearX(uv.y, lidY)) * -1.0 + w)), trail * 0.92 * fade);

	// drop: round at the bottom, pulled up into a point
	vec2 p = uv - c;
	vec2 q = vec2(p.x, p.y > 0.0 ? p.y * 0.55 : p.y);
	float d = length(q) - r;
	float drop = smoothstep(px, -px, d);
	vec3 dropCol = mix(vec3(0.85, 0.06, 0.07), blood * 0.7, smoothstep(-r, 0.0, d));   // lit center, dark rim
	col = mix(col, dropCol, drop * fade);
	// wet highlight
	float hl = smoothstep(r * 0.3, r * 0.1, length(p - vec2(-0.35, 0.3) * r));
	col += vec3(0.9, 0.75, 0.75) * hl * drop * fade;
	return col;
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
	col = bloodTear(col, uv, uTear, lowerLidY(TEAR_X, lookUp, blink), px);

	// ---- vignette and grain ----
	float vig = smoothstep(1.15, 0.25, length(uv * vec2(0.85, 1.25)));
	col *= vig;
	col += (hash(vUV.st * res + fract(uTime) * 100.0) - 0.5) * 0.03;

	fragColor = TDOutputSwizzle(vec4(max(col, 0.0), 1.0));
}
