extends RefCounted
## Damped spring (brief 2.1): the visual value chases `target`, overshoots a
## little and settles. Works for float (rotation) and Vector2 (position, scale).
##
##   const Spring = preload("res://scripts/ui/spring.gd")   # or Effects.Spring
##   var s := Spring.new(card.position)       # stiffness 300, damping 22
##   s.target = Vector2(400, 300)
##   func _process(dt): s.step(dt); card.position = s.value
##
## Semi-implicit Euler, per axis:
##   force = (target - value) * stiffness - velocity * damping
##   velocity += force * dt;  value += velocity * dt
## 300 / 22 is slightly underdamped (zeta ~0.64, ~7 % overshoot): that is the look.
## step() splits large dt into <= 1/60 s substeps so the feel does not depend on
## the frame rate. For many objects use Effects.spring_follow() instead.

const MAX_SUBSTEP := 1.0 / 60.0
const SETTLE_EPS := 0.05

var value: Variant
var velocity: Variant
var target: Variant
var stiffness := 300.0
var damping := 22.0


func _init(initial: Variant = 0.0, k := 300.0, d := 22.0) -> void:
	value = initial
	target = initial
	velocity = initial - initial  # zero of the same type
	stiffness = k
	damping = d


func step(dt: float) -> Variant:
	if dt <= 0.0:
		return value
	var n := ceili(dt / MAX_SUBSTEP)
	var h := dt / float(n)
	for i in n:
		var force: Variant = (target - value) * stiffness - velocity * damping
		velocity += force * h
		value += velocity * h
	return value


## True when the value is on target and (almost) not moving.
func settled(eps := SETTLE_EPS) -> bool:
	return _mag(target - value) < eps and _mag(velocity) < eps * 10.0


## Jump to `v` with no velocity.
func snap(v: Variant) -> void:
	value = v
	target = v
	velocity = v - v


## Kick the spring (e.g. a hit): adds to the velocity.
func impulse(v: Variant) -> void:
	velocity += v


static func _mag(v: Variant) -> float:
	if v is Vector2:
		return (v as Vector2).length()
	if v is Vector3:
		return (v as Vector3).length()
	return absf(float(v))
