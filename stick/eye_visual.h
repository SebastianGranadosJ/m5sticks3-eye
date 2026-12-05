// Eye: a stylized eye that fills the screen while the stick is locked.
//  - Looks toward where you tilt the stick (relative to the pose it had when
//    you locked it), and glances in the direction you turn it.
//  - Blinks by itself, and on every tap.
//  - The pupil follows the music: it opens with the sound level and kicks on
//    every beat. A shake makes it go wide-eyed for a moment.
//  - Possessed: while KEY1 is held, the whole eyeball rolls upward, turn after
//    turn (the pupil goes over the top and comes back from the bottom). On
//    release it finishes the turn and looks ahead again.
//  - A KEY1 click makes a tear of blood well up on the lower lid and run down.
#pragma once
#include "visuals/visual.h"

class EyeVisual : public LockVisual {
 public:
  const char* name() const override { return "eye"; }
  void begin(const VisualContext& ctx) override;
  void draw(M5Canvas& canvas, const VisualContext& ctx) override;

 private:
  static constexpr int FIBERS = 48;   // radial streaks in the iris
  static constexpr int VEINS = 4;
  static constexpr int VEIN_PTS = 4;
  static constexpr int BACK_VEINS = 9;   // veins on the back of the eyeball (seen while rolling)
  static constexpr int BACK_PTS = 5;

  float lookX_ = 0, lookY_ = 0;       // smoothed gaze, -1..1
  float saccX_ = 0, saccY_ = 0;       // small random glances
  uint32_t nextSaccMs_ = 0;
  uint32_t blinkStartMs_ = 0;
  uint32_t nextBlinkMs_ = 0;
  bool blinking_ = false;
  float pupil_ = 0.36f;               // pupil radius / iris radius
  float beatKick_ = 0;
  float surprise_ = 0;
  float roll_ = 0;                    // possessed roll, in turns (0..1)
  float rollSpeed_ = 0;               // turns per second right now
  uint32_t tearStartMs_ = 0;          // when the blood tear started (0 = none)

  // Fixed per-start randomness, so the iris does not flicker
  float fiberAng_[FIBERS];
  float fiberLen_[FIBERS];
  int8_t veinX_[VEINS][VEIN_PTS];
  int8_t veinY_[VEINS][VEIN_PTS];
  int8_t backX_[BACK_VEINS][BACK_PTS];
  int8_t backY_[BACK_VEINS][BACK_PTS];

  float blinkAmount(uint32_t now);
  void scheduleBlink(uint32_t now);
  void updateRoll(bool held, float dt);
  void drawTear(M5Canvas& c, float cx, float cy, float down, uint32_t now);
};
