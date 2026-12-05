"""
Eye demo - blood tear.

Every KEY1 click (input 0: btn/a/click, a counter that goes up by one per
click) starts a new tear of blood: a drop swells on the lower lid, then runs
down the skin leaving a trail that slowly fades.

Output: one channel, 'tear' = seconds since the last click, or -1 when no
tear is running. The shader draws the drop from that age (uTear on
glsl_eye). Input 1 (null_time) only makes this cook every frame.
"""

import time

TEAR_LIFE = 9.0   # seconds until the tear is gone (the shader fades it before)


def onCook(scriptOp):
	scriptOp.clear()

	count = None
	src = scriptOp.inputs[0] if scriptOp.inputs else None
	if src is not None and src.numChans:
		count = int(src[0].eval())

	now = time.monotonic()
	last_count = scriptOp.fetch('count', None)
	if count is not None and last_count is not None and count != last_count:
		scriptOp.store('start', now)          # a new click: a new tear
	if count is not None:
		scriptOp.store('count', count)

	# Stored times are saved with the .toe and time.monotonic() starts over
	# when TouchDesigner restarts, so a start time in the future means no tear.
	start = scriptOp.fetch('start', None)
	age = -1.0
	if start is not None and 0.0 <= now - start < TEAR_LIFE:
		age = now - start

	scriptOp.numSamples = 1
	scriptOp.appendChan('tear')[0] = age
	return
