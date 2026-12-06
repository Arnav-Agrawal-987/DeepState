extends RefCounted
## District sheet: one stamp per row, column and lettered district; stamps never touch.
## Boards are grown fresh for each sheet and kept only when they have exactly one solution.
## Three filings; a third wrong filing botches the appointment round.

const SIZE := 6
const FILINGS := 3

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String, _context: Dictionary = {}) -> Dictionary:
	var board := generate(rng, SIZE)
	if board.is_empty():
		board = catalog.districts[rng.randi_range(0, catalog.districts.size()-1)]
	return {"board": board, "selected": [], "crosses": [], "filings": 0}

## Grows one district around each stamp of a random valid layout until the board is unique.
static func generate(rng: RandomNumberGenerator, size: int) -> Array:
	for attempt in 600:
		var cols := _layout(rng, size)
		if cols.is_empty():
			continue
		var region := []
		region.resize(size * size)
		region.fill(-1)
		var cells := []
		for row in size:
			region[row * size + cols[row]] = row
			cells.append([row * size + cols[row]])
		var left := size * size - size
		while left > 0:
			var which := rng.randi_range(0, size - 1)
			var own: Array = cells[which]
			var from: int = own[rng.randi_range(0, own.size() - 1)]
			var options := []
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var x: int = from % size + step.x
				var y: int = from / size + step.y
				if x >= 0 and y >= 0 and x < size and y < size and region[y * size + x] == -1:
					options.append(y * size + x)
			if options.is_empty():
				continue
			var cell: int = options[rng.randi_range(0, options.size() - 1)]
			region[cell] = which
			own.append(cell)
			left -= 1
		var board := []
		for y in size:
			var line := ""
			for x in size:
				line += String.chr(65 + int(region[y * size + x]))
			board.append(line)
		if solutions(board, 2) == 1:
			return board
	return []

static func _layout(rng: RandomNumberGenerator, size: int) -> Array:
	for attempt in 200:
		var cols := range(size)
		for i in range(size - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var swap: int = cols[i]
			cols[i] = cols[j]
			cols[j] = swap
		var ok := true
		for row in size - 1:
			ok = ok and absi(int(cols[row]) - int(cols[row + 1])) > 1
		if ok:
			return cols
	return []

## Number of valid layouts, counted up to limit.
static func solutions(board: Array, limit: int = 2) -> int:
	return _count(board, 0, [], {}, limit)

static func _count(board: Array, row: int, cols: Array, used: Dictionary, limit: int) -> int:
	var size := board.size()
	if row == size:
		return 1
	var found := 0
	for col in size:
		var region: String = board[row][col]
		if col in cols or used.has(region) or (row > 0 and absi(int(cols[row - 1]) - col) <= 1):
			continue
		cols.append(col)
		used[region] = true
		found += _count(board, row + 1, cols, used, limit - found)
		cols.pop_back()
		used.erase(region)
		if found >= limit:
			break
	return found

static func conflict(board: Array, a: int, b: int) -> bool:
	var size := board.size()
	var first := Vector2i(a % size, a / size)
	var other := Vector2i(b % size, b / size)
	return first.x == other.x or first.y == other.y or board[first.y][first.x] == board[other.y][other.x] or (first-other).length_squared() <= 2

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is String and input == "file":
		if sheet.selected.size() != sheet.board.size():
			return "Each district needs one stamp."
		var clash := false
		for a: int in sheet.selected:
			for b: int in sheet.selected:
				clash = clash or (a < b and conflict(sheet.board, a, b))
		sheet.filings = int(sheet.get("filings", 0)) + 1
		if not clash:
			sheet.status = "solved"
			sheet.verdict = "certain"
			return ""
		if sheet.filings >= FILINGS:
			sheet.status = "closed"
			sheet.verdict = "botched"
			return ""
		return "Two appointments conflict. %d filing%s left." % [FILINGS - sheet.filings, "" if FILINGS - sheet.filings == 1 else "s"]
	elif input is int:
		# Negative indices are pencil marks, encoded as -(cell + 1).
		var cell: int = input if input >= 0 else -input - 1
		if cell >= sheet.board.size() ** 2:
			return "Outside the district sheet."
		var marks: Array = sheet.selected if input >= 0 else sheet.crosses
		if cell in marks:
			marks.erase(cell)
		else:
			sheet.selected.erase(cell)
			sheet.crosses.erase(cell)
			marks.append(cell)
	return ""
