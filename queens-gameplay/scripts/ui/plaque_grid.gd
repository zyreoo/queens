extends Container
## The plaques of a big table on the result screen: equal cells in 2 to 4
## columns, the last row centred. choose() picks the columns and the card size.

const GAP := 14.0
const PAD := 8.0          # room inside a ScrollContainer for the winner's shadow
const MAX_CELL := 600.0

var columns := 4
var cell := Vector2(430, 190)


## The largest cards with which `n` plaques fit in `area`; when even the smallest
## do not, as many columns as fit and `fits` = false (the caller scrolls).
## chrome: height of a plaque without its cards. Returns {columns, cell, card, fits}.
static func choose(n: int, area: Vector2, chrome: float, min_cell: float, min_card: float, max_card: float) -> Dictionary:
	var best := {}
	var best_empty := 0
	for cols: int in [4, 3, 2]:
		var w := floorf(minf(MAX_CELL, (area.x - 2.0 * PAD - GAP * (cols - 1)) / cols))
		if w < min_cell and cols > 2:
			continue
		var rows := ceili(float(n) / cols)
		var room := (area.y - 2.0 * PAD - GAP * (rows - 1)) / rows - chrome
		# 12 cards, a quarter of each showing, next to a match total.
		var wide := (w - 86.0) / 3.75 * 1.5
		var card := minf(max_card, floorf(minf(room, wide) / 6.0) * 6.0)   # 2:3 cards with whole pixels
		var fits := card >= min_card
		card = maxf(card, min_card)
		var empty := rows * cols - n
		if best.is_empty() or card > best["card"].y or (fits and card == best["card"].y and (not best["fits"] or empty < best_empty)):
			best = {"columns": cols, "cell": Vector2(w, card + chrome), "card": Vector2(card * 2.0 / 3.0, card), "fits": fits}
			best_empty = empty
	return best


func arrange(new_columns: int, new_cell: Vector2) -> void:
	if columns == new_columns and cell == new_cell:
		return
	columns = new_columns
	cell = new_cell
	update_minimum_size()
	queue_sort()


## Where plaque `i` rests, in this control.
func slot(i: int) -> Rect2:
	var n := get_child_count()
	var row := i / columns
	var in_row := mini(columns, n - row * columns)
	var width := in_row * cell.x + (in_row - 1) * GAP
	return Rect2(Vector2(roundf((size.x - width) / 2.0) + (i % columns) * (cell.x + GAP), PAD + row * (cell.y + GAP)), cell)


func _get_minimum_size() -> Vector2:
	var rows := ceili(float(get_child_count()) / columns)
	return Vector2(columns * cell.x + (columns - 1) * GAP, rows * cell.y + (rows - 1) * GAP) + Vector2.ONE * 2.0 * PAD


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		for i in get_child_count():
			fit_child_in_rect(get_child(i) as Control, slot(i))
