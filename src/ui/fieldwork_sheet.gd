extends VBoxContainer
## A paper view over the headless rules. All edits, including pencil marks, go through move().
signal changed

const UI = preload("operations_theme.gd")
const Cipher = preload("res://src/fieldwork/cipher.gd")
const Ledger = preload("res://src/fieldwork/ledger.gd")
const Queens = preload("res://src/fieldwork/queens.gd")
const Press = preload("res://src/fieldwork/press_word.gd")
const TITLES := {"cipher": "Signals / Intercept", "ladder": "Contact / Approach notes",
	"ledger": "Accounts / Counterfoils", "queens": "Appointments / District sheet", "word": "Chronicle / Missing word"}
var sheet: Dictionary
var pencil := false
var feedback := ""

static func benefit_text(spec: Dictionary) -> String:
	if spec.has("cash"):
		return "File a balanced ledger for an extra $%d at settlement." % int(spec.cash)
	if spec.has("chance"):
		return "Complete the sheet for +%d percentage points to the attempt, up to its usual ceiling." % roundi(spec.chance * 100)
	if spec.has("risk_factor"):
		return "Complete the sheet to reduce discovery risk by %d%% for the rest of this stage." % roundi((1.0-spec.risk_factor)*100)
	return "Restore the missing word to read the source's note."

func show_sheet(value: Dictionary) -> void:
	sheet = value
	draw_sheet()

func submit(input: Variant) -> void:
	feedback = Fieldwork.move(sheet, input)
	draw_sheet()
	changed.emit()

func draw_sheet() -> void:
	UI.clear(self)
	var paper := UI.panel(self, 8, 16)
	UI.wrap(paper, benefit_text(sheet.spec), 15, UI.ACCENT)
	paper.add_child(HSeparator.new())
	if sheet.status != "open":
		UI.label(paper, "FILED" if sheet.status == "solved" else "EDITION CLOSED", 22, UI.INK, true)
		if sheet.game == "word":
			UI.wrap(paper, sheet.lead if sheet.status == "solved" else "The missing word was %s." % sheet.answer)
		return
	match sheet.game:
		"cipher": _cipher(paper)
		"ledger": _ledger(paper)
		"queens": _queens(paper)
		"word", "ladder": _words(paper)
	if not feedback.is_empty():
		UI.wrap(paper, feedback, 14, UI.DANGER)

func _cipher(paper: Control) -> void:
	UI.wrap(paper, "Turn the alphabet strip until the intercept reads as plain English.")
	UI.label(paper, sheet.ciphertext, 18, UI.INK, true)
	var counts := {}
	for ch in sheet.ciphertext:
		if ch != " ":
			counts[ch] = int(counts.get(ch, 0)) + 1
	var letters := counts.keys()
	letters.sort_custom(func(a, b): return counts[a] > counts[b])
	var tally := PackedStringArray()
	for ch in letters.slice(0, 3):
		tally.append("%s × %d" % [ch, counts[ch]])
	UI.wrap(paper, "Most frequent   " + "     ".join(tally))
	var dial := UI.row(paper)
	UI.button(dial, "−", submit.bind(posmod(sheet.dial-1, 26)))
	UI.label(dial, "SHIFT %02d" % sheet.dial, 16)
	UI.button(dial, "+", submit.bind(posmod(sheet.dial+1, 26)))
	UI.wrap(paper, Cipher.shift(sheet.ciphertext, -int(sheet.dial)), 19, UI.INK)
	UI.button(paper, "File translation", submit.bind("file"))

func _ledger(paper: Control) -> void:
	UI.wrap(paper, "Select counterfoils worth exactly $%d." % sheet.target)
	var slips := UI.row(paper, 5)
	for i in sheet.slips.size():
		UI.button(slips, "%s$%d" % ["✓ " if i in sheet.selected else "", sheet.slips[i]], submit.bind(i), i in sheet.selected)
	UI.label(paper, "Selected   $%d" % Ledger.total(sheet), 18)
	UI.button(paper, "Balance ledger", submit.bind("file"))

func _queens(paper: Control) -> void:
	UI.wrap(paper, "One stamp per row, column and lettered district. Stamps cannot touch, even diagonally.")
	UI.button(paper, "Tool: Pencil  /  switch to stamp" if pencil else "Tool: Stamp  /  switch to pencil", func():
		pencil = not pencil
		draw_sheet())
	var grid := GridContainer.new()
	grid.columns = sheet.board.size()
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 0)
	paper.add_child(grid)
	for i in grid.columns ** 2:
		var region: String = sheet.board[i / grid.columns][i % grid.columns]
		var mark := "●" if i in sheet.selected else ("×" if i in sheet.crosses else "·")
		var cell := UI.button(grid, region + " " + mark, submit.bind(-i-1 if pencil else i), i in sheet.selected)
		var tones := ["#ede5d0", "#ddd4ba", "#f7eedc", "#e4dac9", "#f0dfba"]
		var border := UI.box(Color(tones[(region.unicode_at(0)-65) % tones.size()]), UI.INK, 6)
		var x: int = i % grid.columns
		var y: int = i / grid.columns
		border.border_width_left = 2 if x == 0 or sheet.board[y][x-1] != region else 0
		border.border_width_top = 2 if y == 0 or sheet.board[y-1][x] != region else 0
		border.border_width_right = int(x == grid.columns-1) * 2
		border.border_width_bottom = int(y == grid.columns-1) * 2
		cell.custom_minimum_size = Vector2(58, 39)
		cell.add_theme_stylebox_override("normal", border)
		if i in sheet.selected:
			for other: int in sheet.selected:
				if other != i and Queens.conflict(sheet.board, i, other):
					cell.text += "!"
					break
	UI.button(paper, "File appointments", submit.bind("file"))

func _words(paper: Control) -> void:
	var length := 5
	if sheet.game == "ladder":
		length = sheet.target.length()
		UI.wrap(paper, "Change one letter per word to reach %s." % sheet.target)
		UI.wrap(paper, " → ".join(sheet.path), 19, UI.INK)
		if sheet.path.size() > 1:
			UI.button(paper, "Strike last word", submit.bind("<"))
	else:
		UI.wrap(paper, sheet.prompt, 18, UI.INK)
		UI.wrap(paper, "Boxed = correct place     Underlined = elsewhere     Dot = absent")
		for word: String in sheet.guesses:
			var marks := Press.marks(word, sheet.answer)
			var tiles := PackedStringArray()
			for i in word.length():
				tiles.append({"exact": "[%s]", "present": "_%s_", "absent": "·%s·"}[marks[i]] % word[i])
			UI.label(paper, "  ".join(tiles), 18)
		UI.label(paper, "Guess %d of 4" % (sheet.guesses.size()+1), 14)
	var row := UI.row(paper)
	var field := LineEdit.new()
	field.placeholder_text = "%d letters" % length
	field.max_length = length
	field.custom_minimum_size.x = 170
	row.add_child(field)
	field.text_submitted.connect(submit)
	UI.button(row, "Enter word", func(): submit(field.text))
	field.grab_focus.call_deferred()
