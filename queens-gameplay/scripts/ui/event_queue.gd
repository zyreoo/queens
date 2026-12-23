extends RefCounted
## Sequenced effects (brief 3 / 8): "animate -> pop -> sound -> wait -> next".
## Get one from Effects.queue(); Effects keeps it alive and ticks it every frame
## until it is empty, so `Effects.queue().add(...)` without keeping a reference
## is fine.
##
##   var q := Effects.queue()
##   for i in items.size():
##       q.add(0.2, func(): Effects.juice_up(items[i]); Effects.play_chain("score_tick", i))
##   q.add_wait(0.4)
##   q.then(show_total)
##   q.finished.connect(on_done)
##   ...
##   q.skip_all()   # player clicked "skip": runs the rest instantly, in order
##
## add(delay, fn): wait `delay` seconds, then call fn. Delays are divided by
## Effects.speed (game speed 1x / 2x / 4x), read live every frame. Callables
## whose object was freed are skipped. Calls run in order; several zero-delay
## calls run in the same frame. A callable may add more events to the queue.
## `finished` is emitted each time the queue runs empty.

signal finished

var _items: Array = []  # [delay_seconds: float, callable or null, object id of the callable]
var _elapsed := 0.0
var _running := false
## Set by Effects: re-registers the queue for ticking when it wakes up.
var _on_wake := Callable()


func add(delay_seconds: float, fn: Callable) -> RefCounted:
	_items.append([maxf(0.0, delay_seconds), fn, fn.get_object_id()])
	_wake()
	return self


func add_wait(seconds: float) -> RefCounted:
	_items.append([maxf(0.0, seconds), null, 0])
	_wake()
	return self


## Run `fn` right after the previous event (no extra delay).
func then(fn: Callable) -> RefCounted:
	return add(0.0, fn)


func is_empty() -> bool:
	return _items.is_empty()


func size() -> int:
	return _items.size()


## Runs every remaining callable immediately, in order, then emits finished.
func skip_all() -> void:
	var guard := 0
	while not _items.is_empty() and guard < 10000:
		guard += 1
		var it: Array = _items.pop_front()
		_call(it[1], it[2])
	_elapsed = 0.0
	_finish()


## Drop every pending event without running it (no finished signal).
func clear() -> void:
	_items.clear()
	_elapsed = 0.0
	_running = false


## Called by Effects every frame with delta already scaled by game speed.
## Returns false once the queue is idle (Effects then drops its reference).
func tick(scaled_delta: float) -> bool:
	if not _running:
		return false
	_elapsed += scaled_delta
	var guard := 0
	while not _items.is_empty() and guard < 1000:
		guard += 1
		var it: Array = _items[0]
		if _elapsed < float(it[0]):
			return true
		_elapsed -= float(it[0])
		_items.pop_front()
		_call(it[1], it[2])
	if _items.is_empty():
		_elapsed = 0.0
		_finish()
		return _running
	return true


func _wake() -> void:
	if _running:
		return
	_running = true
	if _on_wake.is_valid():
		_on_wake.call(self)


func _finish() -> void:
	_running = false
	finished.emit()  # a handler may add() again, which wakes the queue


## The id was read when the event was added. A lambda keeps a bare pointer to its
## screen, so asking the lambda after the screen was freed may find another
## object at the same address.
func _call(fn: Variant, object_id: int) -> void:
	if fn is Callable and is_instance_id_valid(object_id) and (fn as Callable).is_valid():
		(fn as Callable).call()
