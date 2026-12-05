"""
Eye demo - tear of blood.

Every KEY1 click (input 0: btn/a/click, a counter that goes up by one per
click) starts a new tear, but only once the previous one is completely gone
(ONE_AT_A_TIME): clicks while a tear is still showing are ignored. With
ONE_AT_A_TIME = False up to MAX_TEARS run at once and pile up: a new one
follows close to the path of the one before it and runs more easily over its
wet trail. This script runs a
small simulation of each drop and the shader draws them (uTear0..3 and
uTearSeeds on glsl_eye):

1. Pooling: blood gathers along the lower lid and a bead swells on it.
2. Running: the bead breaks off and runs down the skin. Its weight pulls it
   down; the skin holds it back ("pinning"), more in some spots than others,
   so it runs in fits and starts: it slows, sticks, lurches on. It leaves
   blood behind as it goes, so it shrinks, and the pool keeps feeding it for
   a moment, until it runs off the bottom of the image.
3. Drying: the trail darkens, loses its shine and fades away.

Output channels, one set per slot i = 0..MAX_TEARS-1 (age0, head0, ...;
all in screen units: 1 = the image height):
  age    seconds since the click, -1 when the slot is free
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

TEAR_LIFE = 9.0     # seconds until the tear is completely gone
POOL_TIME = 0.8     # seconds the bead swells on the lid before it breaks off
BEAD_R = 0.030      # bead radius when it breaks off
FEED = 0.012        # radius the pool keeps adding per second, right after it breaks off
FEED_DECAY = 1.1    # seconds for that feed to dry up
LOSS = 0.045        # radius left behind in the trail per unit run
PULL = 11.0         # speed per unit of radius above the skin's grip
INERTIA = 7.0       # how fast the speed follows the pull (1/s)
SAG = 0.45          # stretch of the bead hanging on the lid, just before it breaks off
STRETCH = 4.0       # stretch per unit of speed
SPRING = 150.0      # stiffness of the drop's shape (how fast it wobbles)
DAMP = 6.0          # how fast the wobble dies out
ONE_AT_A_TIME = True   # ignore clicks until the previous tear is gone
MAX_TEARS = 4       # tears running at once (when not ONE_AT_A_TIME); a click beyond that replaces the oldest
WET_GRIP = 0.65     # grip over another tear's wet trail, vs dry skin
FOLLOW = 0.37       # how far a new tear's path is from the one before (0 = same path)

# Simulation state. Kept in the module, not in the operator's storage:
# storing a changing dict on the operator itself every cook makes it depend on
# itself (a cook dependency loop) and stalls it.
_state = {'last': None, 'count': None, 'tears': []}


def _grip(s, seed):
	"""How hard the skin holds the drop at distance s below the lid: a smooth
	bumpy function, different for every tear."""
	g = 0.0
	for k, (f, a) in enumerate(((23.0, 0.55), (51.0, 0.30), (97.0, 0.15))):
		g += a * math.sin(s * f + seed * (k + 1) * 2.399)
	return 0.019 + 0.008 * g            # 0.011 .. 0.027


def _new_tear(tears):
	"""A new tear. If another one is running, follow close to its path."""
	seed = random.uniform(0.0, 100.0)
	if tears:
		seed = tears[-1]['seed'] + random.choice((-1.0, 1.0)) * FOLLOW
	return {'age': 0.0, 'head': 0.0, 'r': 0.0, 'v': 0.0, 'seed': seed, 'sq': 0.0, 'sqv': 0.0}


def _step(st, tears, dt):
	"""Advance one tear by dt. Returns False once it is gone."""
	st['age'] += dt
	age = st['age']
	if age >= TEAR_LIFE:
		return False
	if age < POOL_TIME:
		x = age / POOL_TIME
		st['r'] = BEAD_R * x * x * (3 - 2 * x)          # the bead swells
		shape = SAG * x * x                              # and sags under its weight
	else:
		run = age - POOL_TIME
		st['r'] += FEED * math.exp(-run / FEED_DECAY) * dt
		grip = _grip(st['head'], st['seed'])
		# an older tear's trail is still wet ahead: it holds the drop less
		if any(o is not st and o['age'] > st['age'] and o['head'] > st['head'] for o in tears):
			grip *= WET_GRIP
		target = PULL * max(0.0, st['r'] - grip)
		st['v'] += (target - st['v']) * min(1.0, dt * INERTIA)
		step = st['v'] * dt
		st['head'] += step
		st['r'] = max(0.0, st['r'] - LOSS * step)       # blood left in the trail
		shape = min(st['v'] * STRETCH, 0.9)
	# the shape follows through a spring: it overshoots and wobbles
	# (small sub-steps keep the spring stable with uneven frame times)
	n = max(1, int(math.ceil(dt / 0.005)))
	h = dt / n
	for _ in range(n):
		st['sqv'] += (SPRING * (shape - st['sq']) - DAMP * st['sqv']) * h
		st['sq'] += st['sqv'] * h
	return True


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

	tears = _state['tears']          # oldest first
	if count is not None and _state['count'] is not None and count != _state['count']:
		if not (ONE_AT_A_TIME and tears):        # one at a time: wait until it is gone
			if len(tears) >= MAX_TEARS:
				tears.pop(0)
			tears.append(_new_tear(tears))
	if count is not None:
		_state['count'] = count

	tears[:] = [st for st in tears if _step(st, tears, dt)]

	scriptOp.numSamples = 1
	for i in range(MAX_TEARS):
		st = tears[i] if i < len(tears) else None
		vals = {'age': -1.0, 'head': 0.0, 'radius': 0.0, 'speed': 0.0, 'seed': 0.0, 'stretch': 0.0}
		if st is not None:
			vals = {'age': st['age'], 'head': st['head'], 'radius': st['r'],
					'speed': st['v'], 'seed': st['seed'], 'stretch': st['sq']}
		for name, value in vals.items():
			scriptOp.appendChan(name + str(i))[0] = value
	return
