"""
Eye demo - "possessed" roll.

While KEY1 is held (input 0: btn/a/hold), the whole eyeball keeps rolling
upward: the pupil goes up, over the top, round the back and comes back from
the bottom. On release it finishes the current turn and stops looking ahead.

Output: one channel, 'roll', in turns (0..1). The shader turns it into an
angle (uRoll on glsl_eye). Input 1 (null_time) only makes this cook every
frame. Speed: the Rollspeed parameter on the Eye page (turns per second).
"""

import time

SPIN_UP = 5.0   # how fast it reaches full speed (1/s); higher = snappier start


def onCook(scriptOp):
	scriptOp.clear()

	held = False
	src = scriptOp.inputs[0] if scriptOp.inputs else None
	if src is not None and src.numChans:
		held = src[0].eval() > 0.5

	# Real time step. Stored times are saved with the .toe and time.monotonic()
	# starts over when TouchDesigner restarts, so ignore odd steps.
	now = time.monotonic()
	dt = now - scriptOp.fetch('last', now)
	dt = min(max(dt, 0.0), 0.1)   # a long gap counts as one short step
	scriptOp.store('last', now)

	roll = scriptOp.fetch('roll', 0.0)
	speed = scriptOp.fetch('speed', 0.0)
	rate = max(0.05, parent.EyeDemo.par.Rollspeed.eval())

	if held or roll > 0.0:
		speed += (rate - speed) * min(1.0, dt * SPIN_UP)
		roll += speed * dt
		if held:
			roll %= 1.0              # keep spinning, turn after turn
		elif roll >= 1.0:
			roll, speed = 0.0, 0.0   # released: the turn is done, look ahead again

	scriptOp.store('roll', roll)
	scriptOp.store('speed', speed)

	scriptOp.numSamples = 1
	scriptOp.appendChan('roll')[0] = roll
	return
