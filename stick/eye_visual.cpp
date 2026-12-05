#include "eye_visual.h"

#include <math.h>

// ---- Look ----
static constexpr float TILT_FULL = 0.45f;   // radians of tilt (~26°) for a full sideways look
static constexpr float TURN_FULL = 220.0f;  // °/s of turning for a full glance
static constexpr float LOOK_SMOOTH_S = 0.07f;

// ---- Shape (pixels, for the 240 x 135 screen) ----
static constexpr float EYE_HALF_W = 106;    // half width of the eye opening
static constexpr float EYE_UP = 50;         // opening above the center line
static constexpr float EYE_DOWN = 40;       // opening below the center line
static constexpr float IRIS_R = 35;
static constexpr float IRIS_TRAVEL_X = 46;  // how far the iris moves sideways
static constexpr float IRIS_TRAVEL_Y = 18;

// ---- Possessed roll (KEY1 held) ----
static constexpr float ROLL_SPEED = 0.8f;   // turns per second
static constexpr float ROLL_SPIN_UP = 5.0f; // how fast it reaches full speed (1/s)
static constexpr float BALL_R = 62;         // eyeball radius: the iris hides behind the lids past ~45°

// ---- Blood tear (KEY1 click) ----
static constexpr float TEAR_DX = -30;        // where it wells up, from the center (pixels)
static constexpr float TEAR_R = 4.5f;        // drop radius
static constexpr float TEAR_SWELL_S = 0.55f; // seconds it grows on the lid before it runs
static constexpr float TEAR_LIFE_S = 8.5f;   // the trail fades out by then

// ---- Blink (ms) ----
static constexpr uint32_t BLINK_CLOSE_MS = 70, BLINK_HOLD_MS = 30, BLINK_OPEN_MS = 110;

static float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
static float lerpf(float a, float b, float t) { return a + (b - a) * t; }
static float rand01() { return (esp_random() & 0xFFFF) / 65535.0f; }
static uint16_t rgb(uint8_t r, uint8_t g, uint8_t b) { return M5.Display.color565(r, g, b); }

void EyeVisual::scheduleBlink(uint32_t now) {
  nextBlinkMs_ = now + 2500 + uint32_t(rand01() * 3500);
}

// While held, keep rolling turn after turn; once released, finish the current
// turn and stop looking ahead.
void EyeVisual::updateRoll(bool held, float dt) {
  if (!held && roll_ <= 0) return;
  rollSpeed_ += (ROLL_SPEED - rollSpeed_) * clampf(dt * ROLL_SPIN_UP, 0, 1);
  roll_ += rollSpeed_ * dt;
  if (held) {
    roll_ -= floorf(roll_);
  } else if (roll_ >= 1) {
    roll_ = 0;
    rollSpeed_ = 0;
  }
}

static float smooth01(float e0, float e1, float x) {
  float t = clampf((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
}

// a + (b - a) * t for RGB565 colors given as 8-bit components
static uint16_t mixRgb(uint8_t r0, uint8_t g0, uint8_t b0, uint8_t r1, uint8_t g1, uint8_t b1, float t) {
  return rgb(uint8_t(lerpf(r0, r1, t)), uint8_t(lerpf(g0, g1, t)), uint8_t(lerpf(b0, b1, t)));
}

// A drop swells on the lower lid, then runs down the skin (speeding up) and
// leaves a trail that slowly fades into the skin.
void EyeVisual::drawTear(M5Canvas& c, float cx, float cy, float down, uint32_t now) {
  if (!tearStartMs_) return;
  const float age = (now - tearStartMs_) / 1000.0f;
  if (age > TEAR_LIFE_S) {
    tearStartMs_ = 0;
    return;
  }
  const float dx = TEAR_DX / EYE_HALF_W;
  const float lidY = cy + down * powf(1.0f - dx * dx, 0.72f) + 1;
  const float r = TEAR_R * smooth01(0, TEAR_SWELL_S, age);
  const float run = age > TEAR_SWELL_S ? age - TEAR_SWELL_S : 0;
  const float dropY = lidY + r * 1.1f + 9.0f * powf(run, 1.5f);
  const float fade = 1.0f - smooth01(4.0f, TEAR_LIFE_S, age);   // 1 = fresh .. 0 = gone
  auto pathX = [&](float y) {                                    // wanders a little as it runs
    float below = y - lidY;
    return cx + TEAR_DX + 1.5f * sinf(below * 0.18f) * clampf(below / 8.0f, 0, 1);
  };

  // skin (38, 13, 17) -> blood, by how fresh it is
  const uint16_t trail = mixRgb(38, 13, 17, 150, 4, 12, fade);
  const uint16_t trailLit = mixRgb(38, 13, 17, 200, 14, 20, fade);
  const int yEnd = int(dropY < c.height() ? dropY : c.height());
  for (int y = int(lidY); y < yEnd; y++) {
    int x = int(pathX(y));
    c.fillRect(x - 1, y, 3, 1, trail);
    c.drawPixel(x, y, trailLit);
  }
  if (r < 0.5f || dropY - r > c.height()) return;
  const int dx0 = int(pathX(dropY)), dy0 = int(dropY);
  c.fillTriangle(dx0, dy0 - int(r * 2.2f), dx0 - int(r * 0.85f), dy0, dx0 + int(r * 0.85f), dy0,
                 mixRgb(38, 13, 17, 120, 0, 10, fade));
  c.fillCircle(dx0, dy0, int(r + 0.5f), mixRgb(38, 13, 17, 120, 0, 10, fade));
  c.fillCircle(dx0, dy0, int(r * 0.65f + 0.5f), mixRgb(38, 13, 17, 215, 22, 28, fade));
  c.drawPixel(dx0 - int(r * 0.4f), dy0 - int(r * 0.35f), mixRgb(38, 13, 17, 255, 210, 210, fade));
}

void EyeVisual::begin(const VisualContext& ctx) {
  lookX_ = lookY_ = saccX_ = saccY_ = 0;
  beatKick_ = surprise_ = 0;
  roll_ = rollSpeed_ = 0;
  tearStartMs_ = 0;
  pupil_ = 0.36f;
  nextSaccMs_ = ctx.nowMs + 1000;
  blinking_ = true;                 // open with a blink, like waking up
  blinkStartMs_ = ctx.nowMs;
  scheduleBlink(ctx.nowMs);

  for (int i = 0; i < FIBERS; i++) {
    fiberAng_[i] = (i + (rand01() - 0.5f) * 0.6f) * 2.0f * PI / FIBERS;
    fiberLen_[i] = rand01();
  }
  // Veins start near the corners and wander toward the iris
  for (int v = 0; v < VEINS; v++) {
    float side = (v % 2) ? 1.0f : -1.0f;
    float x = side * (96 - rand01() * 8), y = (rand01() - 0.5f) * 36;
    for (int p = 0; p < VEIN_PTS; p++) {
      veinX_[v][p] = int8_t(clampf(x, -127, 127));
      veinY_[v][p] = int8_t(clampf(y, -127, 127));
      x -= side * (5 + rand01() * 6);
      y += (rand01() - 0.5f) * 10;
    }
  }
  // The back of the eyeball: veins branching out from around the optic nerve
  for (int v = 0; v < BACK_VEINS; v++) {
    float a = (v + rand01() * 0.7f) * 2.0f * PI / BACK_VEINS;
    float x = cosf(a) * 6, y = sinf(a) * 4;
    for (int p = 0; p < BACK_PTS; p++) {
      backX_[v][p] = int8_t(clampf(x, -127, 127));
      backY_[v][p] = int8_t(clampf(y, -127, 127));
      a += (rand01() - 0.5f) * 0.9f;
      x += cosf(a) * (12 + rand01() * 10);
      y += sinf(a) * (8 + rand01() * 7);
    }
  }
}

float EyeVisual::blinkAmount(uint32_t now) {
  if (!blinking_) return 0;
  uint32_t e = now - blinkStartMs_;
  if (e < BLINK_CLOSE_MS) return e / float(BLINK_CLOSE_MS);
  e -= BLINK_CLOSE_MS;
  if (e < BLINK_HOLD_MS) return 1;
  e -= BLINK_HOLD_MS;
  if (e < BLINK_OPEN_MS) return 1.0f - e / float(BLINK_OPEN_MS);
  blinking_ = false;
  return 0;
}

void EyeVisual::draw(M5Canvas& c, const VisualContext& ctx) {
  const int W = ctx.width, H = ctx.height;
  const float cx = W * 0.5f, cy = H * 0.5f + 2;
  const uint32_t now = ctx.nowMs;
  const float dt = ctx.dt;

  // ---------------- animation state ----------------
  if (now >= nextSaccMs_) {                     // tiny random glances keep it alive
    saccX_ = (rand01() - 0.5f) * 0.36f;
    saccY_ = (rand01() - 0.5f) * 0.24f;
    nextSaccMs_ = now + 700 + uint32_t(rand01() * 2600);
  }
  // The stick is held upright (tip up), so the screen's long axis is vertical
  // in the world while the eye is drawn landscape. Map by the tip, like the TD
  // demo: tip down (= screen's right side down, +tiltX) looks down; tilting
  // the stick to its sides looks sideways.
  float ty = ctx.tiltX / TILT_FULL + clampf(ctx.turnX / TURN_FULL, -0.6f, 0.6f) + saccY_;
  float tx = -ctx.tiltY / TILT_FULL + clampf(-ctx.turnY / TURN_FULL, -0.6f, 0.6f) + saccX_;
  float k = 1.0f - expf(-dt / LOOK_SMOOTH_S);
  lookX_ += (clampf(tx, -1, 1) - lookX_) * k;
  lookY_ += (clampf(ty, -1, 1) - lookY_) * k;

  if (!blinking_ && (ctx.tap || now >= nextBlinkMs_)) {
    blinking_ = true;
    blinkStartMs_ = now;
    scheduleBlink(now);
  }
  float blink = blinkAmount(now);

  if (ctx.clickA) tearStartMs_ = now | 1;       // KEY1 click: a tear of blood
#ifdef EYE_TEAR_TEST
  if (!tearStartMs_) tearStartMs_ = now | 1;    // test build: tear after tear
#endif

  if (ctx.shake) surprise_ = 1;
  surprise_ = clampf(surprise_ - dt / 1.2f, 0, 1);
  if (ctx.beat) beatKick_ = 1;
  beatKick_ = clampf(beatKick_ - dt / 0.18f, 0, 1);
  float pupilTarget = 0.34f + 0.26f * clampf(ctx.a.level * 1.4f, 0, 1) - 0.12f * surprise_;
  pupil_ += (pupilTarget - pupil_) * (1.0f - expf(-dt / 0.12f));
  float pupilR = IRIS_R * clampf(pupil_ + 0.10f * beatKick_, 0.18f, 0.72f);

  // Possessed roll: the eyeball turns around its horizontal axis. The front
  // (iris) sits at angle rollA, the back at rollA + 180°; each is seen only
  // while it faces the viewer, squashed by cos() as it turns away.
#ifdef EYE_ROLL_TEST
  updateRoll(true, dt);   // test build: roll as if KEY1 were held
#else
  updateRoll(ctx.s.btn[0].holding, dt);
#endif
  const float rollA = roll_ * 2.0f * PI;
  const float rollC = cosf(rollA), rollS = sinf(rollA);

  // ---------------- colors ----------------
  const uint16_t SCLERA = rgb(238, 231, 223), SCLERA_MID = rgb(222, 212, 204), SCLERA_DARK = rgb(196, 182, 176);
  const uint16_t SCLERA_EDGE = rgb(214, 170, 166);
  const uint16_t VEIN = rgb(205, 110, 112);
  const uint16_t IRIS_DEEP = rgb(6, 42, 70), IRIS_TEAL = rgb(16, 140, 150), IRIS_GOLD = rgb(240, 140, 30);
  const uint16_t FIB_LIGHT = rgb(90, 220, 215), FIB_DARK = rgb(6, 70, 88), FIB_WARM = rgb(255, 190, 80);
  const uint16_t LIMBUS = rgb(4, 20, 34), COLLAR = rgb(255, 205, 100);
  const uint16_t SKIN = rgb(38, 13, 17), CREASE = rgb(24, 7, 10), LASH = rgb(6, 2, 3);
  const uint16_t LID_SHADOW1 = rgb(80, 58, 58), LID_SHADOW2 = rgb(160, 136, 130);

  // ---------------- eyeball ----------------
  // Round shading: darker toward the edges so the eyeball reads as a sphere
  c.fillScreen(SCLERA_DARK);
  c.fillEllipse(int(cx + lookX_ * 8), int(cy), 104, 58, SCLERA_MID);
  c.fillEllipse(int(cx + lookX_ * 10 - 6), int(cy - 6), 84, 46, SCLERA);
  c.fillEllipse(int(cx - EYE_HALF_W + 4), int(cy), 20, 30, SCLERA_EDGE);   // pinker corners
  c.fillEllipse(int(cx + EYE_HALF_W - 4), int(cy), 20, 30, SCLERA_EDGE);

  int vx = int(lookX_ * 10), vy = int(lookY_ * 4);   // veins ride along with the eyeball
  for (int v = 0; v < VEINS; v++)
    for (int p = 0; p + 1 < VEIN_PTS; p++)
      c.drawLine(int(cx) + veinX_[v][p] + vx, int(cy) + veinY_[v][p] + vy,
                 int(cx) + veinX_[v][p + 1] + vx, int(cy) + veinY_[v][p + 1] + vy, VEIN);

  // ---------------- back of the eyeball (only while rolling) ----------------
  if (rollC < 0) {
    const float back = -rollC;                        // 0 = edge-on .. 1 = facing us
    const float bx = cx + lookX_ * IRIS_TRAVEL_X * 0.5f, by = cy + BALL_R * rollS;
    c.fillEllipse(int(bx), int(by), int(70 * back) + 1, int(44 * back) + 1, rgb(226, 186, 180));
    c.fillEllipse(int(bx), int(by), int(34 * back) + 1, int(22 * back) + 1, rgb(214, 150, 146));
    const uint16_t BACK_VEIN = rgb(170, 20, 28), BACK_VEIN_DARK = rgb(120, 8, 16);
    for (int v = 0; v < BACK_VEINS; v++)
      for (int p = 0; p + 1 < BACK_PTS; p++) {
        int x0 = int(bx + backX_[v][p]), y0 = int(by + backY_[v][p] * back);
        int x1 = int(bx + backX_[v][p + 1]), y1 = int(by + backY_[v][p + 1] * back);
        uint16_t col = p < 2 ? BACK_VEIN_DARK : BACK_VEIN;
        c.drawLine(x0, y0, x1, y1, col);
        if (p < 2) c.drawLine(x0, y0 + 1, x1, y1 + 1, col);   // thicker near the root
      }
  }

  // ---------------- iris ----------------
  if (rollC > 0.02f) {                                // the front faces us
    float ix = cx + lookX_ * IRIS_TRAVEL_X, iy = cy + lookY_ * IRIS_TRAVEL_Y - BALL_R * rollS;
    float sx = 1.0f - 0.22f * fabsf(lookX_), sy = (1.0f - 0.18f * fabsf(lookY_)) * rollC;   // foreshortening
    auto ell = [&](float r, uint16_t col) {
      c.fillEllipse(int(ix), int(iy), int(r * sx + 0.5f), int(r * sy + 0.5f), col);
    };
    ell(IRIS_R, IRIS_DEEP);
    ell(IRIS_R * 0.88f, IRIS_TEAL);
    ell(pupilR + 9, IRIS_GOLD);
    for (int i = 0; i < FIBERS; i++) {
      float a = fiberAng_[i], ca = cosf(a), sa = sinf(a);
      float r0 = pupilR + 1, r1 = IRIS_R * (0.72f + 0.24f * fiberLen_[i]);
      uint16_t col = (i % 3 == 0) ? FIB_DARK : FIB_LIGHT;
      c.drawLine(int(ix + ca * r0 * sx), int(iy + sa * r0 * sy),
                 int(ix + ca * r1 * sx), int(iy + sa * r1 * sy), col);
      if (i % 2 == 0) {                               // warm streaks near the pupil
        float r2 = pupilR + 6 + 4 * fiberLen_[i];
        c.drawLine(int(ix + ca * r0 * sx), int(iy + sa * r0 * sy),
                   int(ix + ca * r2 * sx), int(iy + sa * r2 * sy), FIB_WARM);
      }
    }
    c.drawEllipse(int(ix), int(iy), int((pupilR + 7) * sx), int((pupilR + 7) * sy), COLLAR);
    c.drawEllipse(int(ix), int(iy), int(IRIS_R * sx), int(IRIS_R * sy), LIMBUS);
    c.drawEllipse(int(ix), int(iy), int((IRIS_R - 1) * sx), int((IRIS_R - 1) * sy), LIMBUS);

    // ---------------- pupil and highlights ----------------
    ell(pupilR, TFT_BLACK);
    if (rollC > 0.5f) {
      c.fillCircle(int(ix - IRIS_R * 0.38f), int(iy - IRIS_R * 0.42f * sy), 5, TFT_WHITE);
      c.fillCircle(int(ix + IRIS_R * 0.30f), int(iy + IRIS_R * 0.34f * sy), 2, rgb(220, 235, 240));
    }
  }

  // ---------------- eyelids (cover everything outside the opening) ----------------
  float up = EYE_UP * (1.0f + 0.25f * surprise_) * (1.0f - 0.15f * clampf(lookY_, 0, 1)) + 4 * clampf(-lookY_, 0, 1);
  float down = EYE_DOWN * (1.0f + 0.15f * surprise_);
  for (int x = 0; x < W; x++) {
    float dx = (x - cx) / EYE_HALF_W;
    float f = fabsf(dx) < 1.0f ? powf(1.0f - dx * dx, 0.72f) : 0.0f;
    float closedY = cy + 0.15f * down * f;
    int yu = int(lerpf(cy - up * f, closedY, blink));
    int yl = int(lerpf(cy + down * f, closedY, blink * 0.3f));
    if (yl < yu) yl = yu;

    if (yu > 0) c.fillRect(x, 0, 1, yu, SKIN);
    if (yl < H) c.fillRect(x, yl, 1, H - yl, SKIN);
    if (f <= 0.02f) continue;

    if (yl - yu > 6) {                               // soft shadow under the lids
      c.drawPixel(x, yu, LID_SHADOW1);
      c.drawPixel(x, yu + 1, LID_SHADOW1);
      c.drawPixel(x, yu + 2, LID_SHADOW2);
      c.drawPixel(x, yl - 1, LID_SHADOW2);
    }
    c.fillRect(x, yu - 3, 1, 3, LASH);               // upper lash line
    c.drawPixel(x, yl, LASH);                        // lower lash line
    int creaseY = yu - 7 - int(8 * f);
    if (creaseY > 0) c.drawPixel(x, creaseY, CREASE);
  }

  // ---------------- blood tear (on the skin, over the lower lid) ----------------
  drawTear(c, cx, cy, down, now);
}

// Make this the lock visual (see bridge/firmware/src/visuals/README.md).
REGISTER_LOCK_VISUAL(EyeVisual);
