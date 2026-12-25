extends RefCounted
## Where the plaques of more than 3 opponents go. Pure functions: numbers in,
## places out, no nodes (tests/seats_test.gd checks them for every count and size).
## With 1 to 3 opponents the table uses the holders of game_screen.tscn instead.
##
## Both return one entry per opponent, in turn order starting on my left:
##   {side: "left"|"top"|"right", position: Vector2, size: Vector2, scale: float, shape: Shape}
## `size` is the size before scaling: the plaque covers size * scale on the table.

enum Shape {
	FULL,  ## the plaque of a small table: name and chips on one line, the cards below
	SLIM,  ## name, chips and cards on a line each
	TILE,  ## name and chips, no cards: the count says how many (phones)
}

const FULL_SIZE := Vector2(340, 196)
const SLIM_MIN_W := 220.0
const GAP := 12.0
const EDGE := 24.0
const TOP := 16.0
## The side panel and my plaque / the buttons at their largest, measured from the
## top left corner and from the bottom edge.
const PANEL_END := Vector2(328, 236)
const BOTTOM_ROW := 130.0
const STATUS_HALF_W := 560.0

const PHONE_GAP := 8.0
const PHONE_ROW_GAP := 6.0
const PHONE_SLIM_MIN_W := 164.0


## Desktop and tablet. Around the table: the left column from bottom to top, a row
## along the top from left to right, the right column from top to bottom. Of all ways
## to share the plaques out it takes the one with the largest scale (at most 1).
## `status_top`: where the status line starts. `top`, `bottom`: kept free at these
## edges, for the safe area and the corner buttons of a tablet.
static func around(n: int, table: Vector2, status_top: float, top := 0.0, bottom := 0.0) -> Array:
	var row_y := TOP + top
	var row := Rect2(PANEL_END.x + GAP, row_y, table.x - EDGE - PANEL_END.x - GAP, status_top - 8.0 - row_y)
	var column_end := table.y - bottom - BOTTOM_ROW - GAP
	var column_top := PANEL_END.y + top + GAP
	# On a narrow table the status line reaches over the columns.
	if table.x / 2.0 - STATUS_HALF_W < EDGE + FULL_SIZE.x:
		column_top = maxf(column_top, status_top + 52.0)

	var best := {"scale": 0.0}
	for side in range(0, n / 2 + 1):
		var along := n - 2 * side
		var s := 1.0
		if along > 0:
			s = minf(s, (row.size.x - GAP * (along - 1)) / (along * SLIM_MIN_W))
			s = minf(s, row.size.y / FULL_SIZE.y)
		if side > 0:
			var gaps := GAP * (side - 1)
			s = minf(s, (column_end - column_top - gaps) / (side * FULL_SIZE.y))
			if along > 0:  # the right column starts below the row
				s = minf(s, (column_end - row_y - GAP - gaps) / ((side + 1) * FULL_SIZE.y))
		var uneven := absi(along - side)
		if s > best.scale + 0.001 or (absf(s - best.scale) <= 0.001 and uneven < best.uneven):
			best = {"scale": s, "side": side, "along": along, "uneven": uneven}

	var scale: float = best.scale
	var side: int = best.side
	var along: int = best.along
	var h := FULL_SIZE.y * scale
	if along > 0:
		column_top = maxf(column_top, row_y + h + GAP)
	var column_h := h * side + GAP * (side - 1)
	# Level with the centre cards while there is room, as on a small table.
	var y0 := clampf(table.y / 2.0 - 60.0 - column_h / 2.0, column_top, maxf(column_top, column_end - column_h))
	var out: Array = []
	for i in side:
		out.append(_seat("left", Vector2(EDGE, y0 + (side - 1 - i) * (h + GAP)), FULL_SIZE, scale))
	# The row is centred on the table while the plaques stay wide enough, and
	# takes the whole width between the side panel and the edge when they do not.
	var gaps := GAP * (along - 1)
	var centred := 2.0 * (table.x / 2.0 - row.position.x)
	var wide := minf(FULL_SIZE.x * scale, (centred - gaps) / maxf(along, 1.0))
	var x0 := table.x / 2.0 - (wide * along + gaps) / 2.0
	if wide < SLIM_MIN_W * scale:
		wide = minf(FULL_SIZE.x * scale, (row.size.x - gaps) / maxf(along, 1.0))
		x0 = row.end.x - (wide * along + gaps)
	for i in along:
		out.append(_seat("top", Vector2(x0 + i * (wide + GAP), row_y), Vector2(wide / scale, FULL_SIZE.y), scale))
	for i in side:
		out.append(_seat("right", Vector2(table.x - EDGE - FULL_SIZE.x * scale, y0 + i * (h + GAP)), FULL_SIZE, scale))
	return out


## Phones: one row of slim plaques along the top while the cards can be told apart,
## else two rows of tiles. Never scaled: the text is already as small as it may be, and
## every tile stays as large as a finger (`target`, 44 pt).
## `area`: the free part of the top edge; its height is phone_height().
static func phone(n: int, area: Rect2, target: float) -> Array:
	var rows := 1 if (area.size.x - PHONE_GAP * (n - 1)) / n >= PHONE_SLIM_MIN_W else 2
	var per_row := ceili(n / float(rows))
	var w := (area.size.x - PHONE_GAP * (per_row - 1)) / per_row
	var out: Array = []
	for i in n:
		var at := area.position + Vector2((i % per_row) * (w + PHONE_GAP), (i / per_row) * (target + PHONE_ROW_GAP))
		var size := Vector2(minf(w, FULL_SIZE.x), phone_height(target) if rows == 1 else target)
		out.append({"side": "top", "position": at, "size": size, "scale": 1.0,
			"shape": Shape.SLIM if rows == 1 else Shape.TILE})
	return out


static func phone_height(target: float) -> float:
	return 2.0 * target + PHONE_ROW_GAP


static func _seat(side: String, at: Vector2, size: Vector2, scale: float) -> Dictionary:
	return {"side": side, "position": at, "size": size, "scale": scale,
		"shape": Shape.FULL if size.x > FULL_SIZE.x - 1.0 else Shape.SLIM}
