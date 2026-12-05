"""
Eye demo - tear of blood.

Every KEY1 click (input 0: btn/a/click, a counter that goes up by one per
click) starts a new tear. This script runs a small simulation of the drop
and the shader draws it (uTear / uTearSeed on glsl_eye):

1. Pooling: blood gathers along the lower lid and a bead swells on it.
2. Running: the bead breaks off and runs down the skin. Its weight pulls it
   down; the skin holds it back ("pinning"), more in some spots than others,
   so it runs in fits and starts: it slows, sticks, lurches on. It leaves
   blood behind as it goes, so it shrinks, and the pool keeps feeding it for
   a moment. When it gets too small to beat the skin's grip, it stops.
3. Drying: the trail darkens, loses its shine and fades away.

Output channels (all in screen units: 1 = the image height):
  age    seconds since the click, -1 when no tear is running
  head   how far the drop has run below the lid
  radius the drop's radius right now
  speed  how fast it is running (stretches the drop)
  seed   random per tear, so every tear takes a different path
  stretch how long and thin the drop is (0 = round, < 0 = squashed). It
         follows the speed through a soft spring, so the drop sags as the
         bead swells, stretches when it lurches and wobbles when it sticks.
Input 1 (null_time) only makes this cook every frame.
"""

import math
import random
import time

TEAR_LIFE = 16.0    # seconds until the tear is completely gone
POOL_TIME = 0.8     # seconds the bead swells on the lid before it breaks off
BEAD_R = 0.030      # bead radius when it breaks off
FEED = 0.012        # radius the pool keeps adding per second, right after it breaks off
FEED_DECAY = 1.1    # seconds for that feed to dry up
LOSS = 0.075        # radius left behind in the trail per unit run
PULL = 11.0         # speed per unit of radius above the skin's grip
INERTIA = 7.0       # how fast the speed follows the pull (1/s)
SAG = 0.45          # stretch of the bead hanging on the lid, just before it breaks off
STRETCH = 4.0       # stretch per unit of speed
SPRING = 150.0      # stiffness of the drop's shape (how fast it wobbles)
DAMP = 6.0          # how fast the wobble dies out

# Simulation state. Kept in the module, not in the operator's storage:
# storing a changing dict on the operator itself every cook makes it depend on
# itself (a cook dependency loop) and stalls it.
_state = {'last': None, 'count': None, 'tear': None}


def _grip(s, seed):
	"""How hard the skin holds the drop at distance s below the lid: a smooth
	bumpy function, different for every tear."""
	g = 0.0
	for k, (f, a) in enumerate(((23.0, 0.55), (51.0, 0.30), (97.0, 0.15))):
		g += a * math.sin(s * f + seed * (k + 1) * 2.399)
	return 0.021 + 0.009 * g            # 0.012 .. 0.030


def onCook(scriptOp):
	scriptOp.clear()

	count = None
	src = scriptOp.inputs[0] if scriptOp.inputs else None
	if src is not None and src.numChans:
		count = int(src[0].eval())

	# Real time step.
	now = time.monotonic()
	last = _state['last']
	dt = now - last if last is not None else 0.0
	dt = min(max(dt, 0.0), 0.1)   # a long gap (nothing drew it) counts as one short step
	_state['last'] = now

	st = _state['tear']
	if count is not None and _state['count'] is not None and count != _state['count']:
		st = {'age': 0.0, 'head': 0.0, 'r': 0.0, 'v': 0.0, 'seed': random.uniform(0.0, 100.0),
			  'sq': 0.0, 'sqv': 0.0}
	if count is not None:
		_state['count'] = count

	if st is not None:
		st['age'] += dt
		age = st['age']
		if age >= TEAR_LIFE:
			st = None
		elif age < POOL_TIME:
			x = age / POOL_TIME
			st['r'] = BEAD_R * x * x * (3 - 2 * x)          # the bead swells
			shape = SAG * x * x                              # and sags under its weight
		else:
			run = age - POOL_TIME
			st['r'] += FEED * math.exp(-run / FEED_DECAY) * dt
			target = PULL * max(0.0, st['r'] - _grip(st['head'], st['seed']))
			st['v'] += (target - st['v']) * min(1.0, dt * INERTIA)
			step = st['v'] * dt
			st['head'] += step
			st['r'] = max(0.0, st['r'] - LOSS * step)       # blood left in the trail
			shape = min(st['v'] * STRETCH, 0.9)
		if st is not None:
			# the shape follows through a spring: it overshoots and wobbles
			# (small sub-steps keep the spring stable with uneven frame times)
			n = max(1, int(math.ceil(dt / 0.005)))
			h = dt / n
			for _ in range(n):
				st['sqv'] += (SPRING * (shape - st['sq']) - DAMP * st['sqv']) * h
				st['sq'] += st['sqv'] * h
	_state['tear'] = st

	scriptOp.numSamples = 1
	vals = {'age': -1.0, 'head': 0.0, 'radius': 0.0, 'speed': 0.0, 'seed': 0.0, 'stretch': 0.0}
	if st is not None:
		vals = {'age': st['age'], 'head': st['head'], 'radius': st['r'],
				'speed': st['v'], 'seed': st['seed'], 'stretch': st['sq']}
	for name, value in vals.items():
		scriptOp.appendChan(name)[0] = value
	return
