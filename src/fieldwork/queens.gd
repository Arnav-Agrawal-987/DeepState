extends RefCounted

static func begin(rng: RandomNumberGenerator, catalog: Dictionary, _tip: String) -> Dictionary:
	return {"board": catalog.districts[rng.randi_range(0, catalog.districts.size()-1)], "selected": [], "crosses": []}

static func conflict(board: Array, a: int, b: int) -> bool:
	var size := board.size()
	var first := Vector2i(a % size, a / size)
	var other := Vector2i(b % size, b / size)
	return first.x == other.x or first.y == other.y or board[first.y][first.x] == board[other.y][other.x] or (first-other).length_squared() <= 2

static func move(sheet: Dictionary, input: Variant) -> String:
	if input is String and input == "file":
		if sheet.selected.size() != sheet.board.size():
			return "Each district needs one stamp."
		for a: int in sheet.selected:
			for b: int in sheet.selected:
				if a < b and conflict(sheet.board, a, b):
					return "Two appointments conflict."
		sheet.status = "solved"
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
