extends VBoxContainer
## A paper view over the headless rules. All edits, including pencil marks, go through move().
signal changed

const UI = preload("operations_theme.gd")
const Cipher = preload("res://src/fieldwork/cipher.gd")
const Ladder = preload("res://src/fieldwork/ladder.gd")
const Ledger = preload("res://src/fieldwork/ledger.gd")
const Queens = preload("res://src/fieldwork/queens.gd")
const Press = preload("res://src/fieldwork/press_word.gd")
const TITLES := {"cipher": "Signals / Intercept", "ladder": "Contact / Approach notes",
	"ledger": "Accounts / Forged counterfoil", "queens": "Appointments / District sheet", "word": "Chronicle / Missing word",
	"approach": "Contact / Talking points", "envelope": "Contact / Sealed offer", "mole": "Security / Mole hunt"}
const METHOD_NAMES := {"money": "bought", "ideology": "believer", "coercion": "coerced", "ego": "flattered"}
var sheet: Dictionary
var pencil := false
var feedback := ""
var correction := ""

static func benefit_text(spec: Dictionary, game: String = "") -> String:
	match game:
		"cipher":
			if spec.has("risk_factor"):
				return "Read the intercept and this stage cannot be discovered; the named secret is confirmed when it clears. Three wrong filings raise the risk."
			return "Read the intercept to learn what the dig will find, and the dig succeeds. Three wrong filings put heat on the target."
		"approach":
			return "Pick three lines that play on what drives them. A strong pitch wins them outright; a bad one gets you shown the door."
		"envelope":
			return "Match their price and the bribe is certain. Too little insults them; anything over is wasted. The envelope is paid when the order resolves."
		"ledger":
			if spec.has("risk_factor"):
				return "Strike the forged slip and this stage cannot be discovered. Strike the wrong one and the stage is riskier."
			return "Strike the forged slip for an extra $%d at settlement. Strike the wrong one and exposure rises." % int(spec.get("cash", 0))
		"queens":
			return "Seat every appointment and this stage cannot be discovered. Three bad filings raise the risk."
		"mole":
			return "Name the leak: exposure falls a further %d and their heat cools. Accuse the wrong source and they resent it." % absi(int(spec.get("exposure", 0)))
	if spec.has("cash"):
		return "File a balanced ledger for an extra $%d at settlement." % int(spec.cash)
	if spec.has("chance"):
		return "Complete the sheet for +%d percentage points to the attempt, up to its usual ceiling." % roundi(spec.chance * 100)
	if spec.has("risk_factor"):
		return "Complete the sheet to reduce discovery risk by %d%% for the rest of this stage." % roundi((1.0-spec.risk_factor)*100)
	return "Restore the missing word to read the source's note."

func show_sheet(value: Dictionary) -> void:
	theme = UI.paper_theme()
	sheet = value
	if sheet.game == "ladder":
		Ladder.prepare(sheet)
	elif sheet.game == "cipher":
		Cipher.prepare(sheet)
	draw_sheet()

func submit(input: Variant) -> void:
	feedback = Fieldwork.move(sheet, input)
	correction = str(input) if sheet.game in ["ladder","word"] and not feedback.is_empty() else ""
	draw_sheet()
	changed.emit()

func draw_sheet() -> void:
	UI.clear(self)
	var paper := UI.panel(self, 8, 16)
	if sheet.game == "ladder":
		var bonus := roundi(float(sheet.spec.chance)*100)
		UI.wrap(paper, "Persuasion bonus   On par +%d pts   One over +%d   Two over +%d" % [bonus, roundi(bonus*2.0/3), roundi(bonus/3.0)], 15, UI.ACCENT)
	else:
		UI.wrap(paper, benefit_text(sheet.spec, sheet.game), 15, UI.ACCENT)
	paper.add_child(HSeparator.new())
	if sheet.has("lead") and sheet.game != "word":
		UI.wrap(paper, sheet.lead, 14, UI.MUTED)
	if sheet.status != "open":
		UI.label(paper, "FILED" if sheet.status == "solved" else "FILE CLOSED", 22, UI.INK, true)
		if sheet.game == "ladder":
			UI.wrap(paper, " → ".join(sheet.path))
			UI.wrap(paper, "Persuasion bonus earned: +%d percentage points." % roundi(Fieldwork.benefit({"sheet":sheet}, "chance")*100))
		if sheet.game == "cipher":
			UI.wrap(paper, "Verified transmission: " + str(sheet.answer) if sheet.status == "solved" else "Three unsuccessful filings. The operation proceeds at its original odds.")
		if sheet.game == "word":
			_word_evidence(paper)
			UI.wrap(paper, sheet.lead if sheet.status == "solved" else "The missing word was %s." % sheet.answer)
		_closed_detail(paper)
		var outcome := verdict_text(sheet)
		if not outcome.is_empty():
			UI.wrap(paper, outcome, 16, UI.DANGER if sheet.get("verdict") in ["refused", "botched"] else UI.ACCENT)
		return
	match sheet.game:
		"cipher": _cipher(paper)
		"ledger": _ledger(paper)
		"queens": _queens(paper)
		"word", "ladder": _words(paper)
		"approach": _approach(paper)
		"envelope": _envelope(paper)
		"mole": _mole(paper)
	if not feedback.is_empty():
		UI.wrap(paper, feedback, 14, UI.DANGER)

func _cipher(paper: Control) -> void:
	var legacy: bool = sheet.get("legacy", false)
	UI.wrap(paper, "Earlier dispatch. One Caesar alphabet was used. Transcribe the full message." if legacy else "The operator always opens FROM DESK. Odd and even words use separate Caesar shifts. The last two words are what you came for: a surname, then what the file holds.")
	UI.wrap(paper, sheet.ciphertext, 19, UI.INK)
	UI.label(paper, "A B C D E F G H I J K L M N O P Q R S T U V W X Y Z", 15)
	if not legacy:
		UI.wrap(paper, "Turn each alphabet strip until the words read as plain text.", 14, UI.MUTED)
		for channel in 2:
			var strip := UI.row(paper, 6)
			UI.label(strip, "%s words" % ("Odd" if channel == 0 else "Even"), 15).custom_minimum_size.x = 110
			UI.button(strip, "−", submit.bind(["wheel", channel, -1]))
			UI.label(strip, "shift %d" % int(sheet.wheel[channel]), 15).custom_minimum_size.x = 70
			UI.button(strip, "+", submit.bind(["wheel", channel, 1]))
		UI.wrap(paper, Cipher.preview(sheet), 19, UI.ACCENT)
	UI.wrap(paper, "Filings remaining: %d" % (3-sheet.attempts.size()))
	for guess: String in sheet.attempts:
		UI.wrap(paper, "Rejected   " + guess)
	var field := LineEdit.new()
	field.placeholder_text = "Full transmission" if legacy else "The last two words"
	paper.add_child(field)
	field.text_submitted.connect(submit)
	UI.button(paper, "File transcription", func(): submit(field.text))
	field.grab_focus.call_deferred()

func _ledger(paper: Control) -> void:
	if sheet.get("kind") != "forgery":
		UI.wrap(paper, "Select counterfoils worth exactly $%d." % sheet.target)
		var old := UI.row(paper, 5)
		for i in sheet.slips.size():
			UI.button(old, "%s$%d" % ["✓ " if i in sheet.selected else "", sheet.slips[i]], submit.bind(i), i in sheet.selected)
		UI.label(paper, "Selected   $%d" % Ledger.total(sheet), 18)
		UI.button(paper, "Balance ledger", submit.bind("file"))
		return
	UI.wrap(paper, "The ledger states $%d paid out, but the counterfoils add up to more. One was never paid, and whoever forged it dated it on a day the offices were shut. Offices close on Sundays: the 7th, 14th, 21st and 28th." % int(sheet.stated))
	for i in sheet.slips.size():
		var slip: Dictionary = sheet.slips[i]
		var text := "%s   %s    %s    $%d" % ["✗" if i in sheet.selected else "  ", ordinal(int(slip.day)), slip.payee, int(slip.amount)]
		UI.button(paper, text, submit.bind(i), i in sheet.selected)
	UI.label(paper, "Counterfoils total $%d   /   ledger states $%d" % [int(sheet.stated) + Ledger.overrun(sheet), int(sheet.stated)], 15)
	UI.button(paper, "Strike out and file (one filing)", submit.bind("file"))

func _approach(paper: Control) -> void:
	var motives: Dictionary = sheet.motives
	var notes := PackedStringArray()
	for motive: String in ["loyalty", "greed", "ideology", "fear", "ambition"]:
		notes.append("%s: %s" % [motive.capitalize(), Fieldwork.band(float(motives.get(motive, 0.0)))])
	UI.wrap(paper, "From the file on %s   /   %s" % [sheet.name, "   ".join(notes)], 15, UI.INK)
	UI.wrap(paper, "Choose three talking points. Each works on one motive; appeals to duty only remind the loyal whom they serve.")
	for i in sheet.cards.size():
		var chosen: bool = i in sheet.selected
		UI.button(paper, ("✓  " if chosen else "     ") + str(sheet.cards[i].text), submit.bind(i), chosen)
	UI.button(paper, "Take these into the meeting (%d of 3)" % sheet.selected.size(), submit.bind("file"))

func _envelope(paper: Control) -> void:
	UI.wrap(paper, "From the file on %s   /   Rank %d   /   Greed: %s   /   Loyalty: %s   /   %s" % [sheet.name, int(sheet.rank),
		sheet.greed, sheet.loyalty, "We hold a secret on them" if sheet.leverage else "No secret on them"], 15, UI.INK)
	UI.wrap(paper, "The going rate: rank 1 takes $60, rank 2 $100, rank 3 $140. Strong greed: $20 less. Little greed: $40 more. Strong loyalty: $40 more. Little loyalty: $20 less. A secret we hold on them: $20 less.")
	var row := UI.row(paper, 6)
	for i in sheet.offers.size():
		UI.button(row, "$%d" % int(sheet.offers[i]), submit.bind(i))
	UI.wrap(paper, "Sealing an envelope files the offer. It cannot be changed.", 13, UI.MUTED)

func _mole(paper: Control) -> void:
	UI.wrap(paper, "Counter-intelligence is talking about one of your sources. Every line below is true of that source.")
	for clue: String in sheet.clues:
		UI.wrap(paper, "•  " + clue, 16, UI.INK)
	paper.add_child(HSeparator.new())
	for i in sheet.suspects.size():
		var suspect: Dictionary = sheet.suspects[i]
		var chosen: bool = int(sheet.get("selected", -1)) == i
		UI.button(paper, "%s%s  /  %s, %s  /  rank %d  /  %s" % ["→ " if chosen else "", suspect.name, suspect.title, suspect.where,
			int(suspect.rank), METHOD_NAMES.get(suspect.method, suspect.method)], submit.bind(i), chosen)
	UI.button(paper, "Name the leak (one filing)", submit.bind("file"))

func _queens(paper: Control) -> void:
	UI.wrap(paper, "One stamp per row, column and lettered district. Stamps cannot touch, even diagonally. Filings left: %d." % (Queens.FILINGS - int(sheet.get("filings", 0))))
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
		cell.custom_minimum_size = Vector2(58, 39) if grid.columns <= 5 else Vector2(52, 36)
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
		UI.label(paper, "Par %d   /   %d of %d moves used" % [sheet.par, sheet.path.size()-1, sheet.par+2], 15)
	else:
		UI.wrap(paper, sheet.prompt, 18, UI.INK)
		_word_evidence(paper)
		UI.label(paper, "Guess %d of 4" % (sheet.guesses.size()+1), 14)
	var row := UI.row(paper)
	var field := LineEdit.new()
	field.placeholder_text = "%d letters" % length
	field.max_length = length
	field.text = correction
	field.caret_column = correction.length()
	field.add_theme_stylebox_override("normal", UI.box(Color("#fff7e3"), UI.EDGE, 7))
	field.add_theme_color_override("font_color", UI.INK)
	field.add_theme_color_override("font_placeholder_color", UI.MUTED)
	field.custom_minimum_size.x = 170
	row.add_child(field)
	field.text_submitted.connect(submit)
	UI.button(row, "Enter word", func(): submit(field.text))
	field.grab_focus.call_deferred()

	if sheet.game == "word":
		_typewriter(paper, field)

func _word_evidence(paper: Control) -> void:
	UI.wrap(paper, "Boxed = exact     Underlined = elsewhere     Dot = absent")
	for word: String in sheet.guesses:
		var result := Press.marks(word, sheet.answer)
		var tiles := PackedStringArray()
		for i in word.length():
			tiles.append(_keycap(word[i], result[i]))
		UI.label(paper, "  ".join(tiles), 18)
	if sheet.status != "open":
		_typewriter(paper, null)

func _keycap(ch: String, mark: String) -> String:
	return {"exact":"[%s]", "present":"_%s_", "absent":"·%s·"}.get(mark, "%s") % ch

func _typewriter(paper: Control, field: LineEdit) -> void:
	var evidence := Press.keyboard(sheet)
	var ink := {"exact":"#676441", "present":"#e4c379", "absent":"#c6c1b4", "":"#f5edd8"}
	for letters in ["QWERTYUIOP","ASDFGHJKL","ZXCVBNM"]:
		var keys := UI.row(paper, 3)
		keys.alignment = BoxContainer.ALIGNMENT_CENTER
		for letter in letters:
			var mark: String = evidence.get(letter, "")
			var key := UI.button(keys, _keycap(letter, mark), _type_letter.bind(field, letter))
			key.custom_minimum_size = Vector2(44,33)
			key.add_theme_font_size_override("font_size", 14)
			var cap := UI.box(Color(ink[mark]), UI.EDGE, 3)
			cap.set_corner_radius_all(7)
			for state in ["normal","disabled"]:
				key.add_theme_stylebox_override(state, cap)
			var color := Color.WHITE if mark == "exact" else UI.INK
			key.add_theme_color_override("font_color", color)
			key.add_theme_color_override("font_disabled_color", color)
			key.tooltip_text = letter + " / " + (mark if not mark.is_empty() else "untried")
			key.disabled = field == null
		if letters == "ZXCVBNM" and field != null:
			UI.button(keys, "Erase", func(): field.delete_char_at_caret(); field.grab_focus())

func _type_letter(field: LineEdit, letter: String) -> void:
	if field != null:
		field.insert_text_at_caret(letter)
		field.grab_focus()

## One line on what the finished sheet means for the operation.
static func verdict_text(value: Dictionary) -> String:
	var game: String = value.get("game", "")
	var staged: bool = value.get("spec", {}).has("stage")
	match str(value.get("verdict", "")):
		"certain":
			match game:
				"approach", "envelope": return "They will say yes when the order resolves."
				"cipher": return "This stage cannot be discovered." if staged else "The dig will find what the intercept named."
				"queens", "ledger": return "This stage cannot be discovered." if staged else "The books will yield the extra cash at settlement."
				"mole": return "The leak is plugged at settlement."
		"refused":
			return "Wrong pitch. They will turn the approach down." if game == "approach" else "Too little. They will be insulted and refuse."
		"botched":
			match game:
				"cipher": return "The tap ran blind. This stage is riskier." if staged else "The intercept went unread, and the target heard someone asking."
				"queens", "ledger": return "The paperwork drew attention." + (" This stage is riskier." if staged else "")
				"mole": return "Wrong source. They will resent being questioned."
	return ""

func _closed_detail(paper: Control) -> void:
	match sheet.game:
		"approach":
			var lines := PackedStringArray()
			for i: int in sheet.selected:
				lines.append("•  " + str(sheet.cards[i].text))
			UI.wrap(paper, "\n".join(lines))
			UI.wrap(paper, "Pull %.2f   (best on the table %.2f;  %.1f or more wins them outright, under %.1f loses them)" % [float(sheet.get("pull", 0)),
				float(sheet.get("best", 0)), float(sheet.spec.get("certain_at", 2.2)), float(sheet.spec.get("refuse_below", 1.0))])
		"envelope":
			UI.wrap(paper, "Envelope: $%d   /   their price: $%d" % [int(sheet.chosen), int(sheet.price)])
		"ledger":
			if sheet.get("kind") == "forgery":
				var forged: Dictionary = sheet.slips[int(sheet.forged)]
				UI.wrap(paper, "The forgery: %s, $%d, dated the %s." % [forged.payee, int(forged.amount), ordinal(int(forged.day))])
		"mole":
			for suspect: Dictionary in sheet.suspects:
				if suspect.id == sheet.answer:
					UI.wrap(paper, "The leak: %s, %s." % [suspect.name, suspect.title])

static func ordinal(day: int) -> String:
	var suffix := "th"
	if day % 100 < 11 or day % 100 > 13:
		suffix = {1: "st", 2: "nd", 3: "rd"}.get(day % 10, "th")
	return "%d%s" % [day, suffix]
