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

# State kept in the module, not in the operator's storage: storing values on
# the operator itself every cook makes it depend on itself (a cook dependency
# loop warning).
_state = {'last': None, 'roll': 0.0, 'speed': 0.0}


def onCook(scriptOp):
	scriptOp.clear()

	held = False
	src = scriptOp.inputs[0] if scriptOp.inputs else None
	if src is not None and src.numChans:
		held = src[0].eval() > 0.5

	# Real time step.
	now = time.monotonic()
	last = _state['last']
	dt = now - last if last is not None else 0.0
	dt = min(max(dt, 0.0), 0.1)   # a long gap counts as one short step
	_state['last'] = now

	roll = _state['roll']
	speed = _state['speed']
	rate = max(0.05, parent.EyeDemo.par.Rollspeed.eval())

	if held or roll > 0.0:
		speed += (rate - speed) * min(1.0, dt * SPIN_UP)
		roll += speed * dt
		if held:
			roll %= 1.0              # keep spinning, turn after turn
		elif roll >= 1.0:
			roll, speed = 0.0, 0.0   # released: the turn is done, look ahead again

	_state['roll'] = roll
	_state['speed'] = speed

	scriptOp.numSamples = 1
	scriptOp.appendChan('roll')[0] = roll
	return
