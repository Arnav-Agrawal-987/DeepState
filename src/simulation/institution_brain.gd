extends RefCounted
## The reasoning of one selfish institution.
##
## Every function here is static and pure. It receives the institution's LocalObservation (built by
## SimulationRun.local_observation) and the institution's own brain state, and returns beliefs,
## decisions or consent. Nothing here can reach the run, the player or another institution's brain:
## that is the locality guarantee, which tools/verify_locality.gd checks.
##
## How a brain thinks, each day:
## 1. Observe. Predict its own stress and budget from rules it knows and public facts. Whatever it
##    cannot explain is evidence of outside interference: unexplained strain (contact), unexplained
##    relief, or missing funds (drain). Evidence feeds a threat profile and an estimate of how
##    infiltrated it is, in influence points. It never sees who is interfering, or its true
##    infiltration: only evidence, and what its own audits find.
## 2. Plan. For every action it can afford, project its own utility a few days ahead using a small
##    model of itself. The model knows the direct effect of its own actions. A learning brain also
##    forecasts the interference it expects from its threat profile (it anticipates), and calibrates
##    the model from experience: how much its audits really find compared with what it expected,
##    and how often partners agree to support it. A static brain plans with the same model but no forecast and no calibration.
## 3. Correct. A learning brain adds a small learned correction per situation and action (a
##    contextual bandit on realised utility), which covers what the model leaves out.
##
## The brain maximises its own utility: stability, capacity, solvency and autonomy. It has no
## notion of "the player"; it resists interference only because interference costs it something.
##
## Person-level interference (bribes, persuasion, coercion, flattery of its own staff) leaves traces
## inside the institution. A learning brain builds a profile of the methods used on it and hardens its
## staff against each one (resistance). It adapts faster when it is under stress and when the network
## is publicly exposed: `speed` scales its memory, vigilance steps, calibration and resistance.
class_name InstitutionBrain

const ACTIONS := ["hold", "recover", "harden", "vigilance_up", "vigilance_down", "audit",
	"lock_treasury", "distance", "rely", "warn"]
const THREATS := ["contact", "relief", "drain"]
const CONTEXTS := ["calm", "contact", "relief", "drain"]
const BANDS := ["low", "high"]
## Actions deeply captured staff will not carry out against their handlers.
const COUNTER_ACTIONS := ["audit", "vigilance_up", "lock_treasury", "warn"]
const METHODS := ["money", "ideology", "coercion", "ego"]
const SPEED_MAX := 4.0

static func new_state(neighbors: Array, params: Dictionary) -> Dictionary:
	var trust := {}
	for id: String in neighbors:
		trust[id] = params.trust_default
	var budget: float = params.budget_max * 0.5
	return {
		"budget": budget, "expected_budget": budget, "vigilance": 0.0, "suspected": 0.0,
		"threat": {"contact": 0.0, "relief": 0.0, "drain": 0.0}, "trust": trust,
		"audit_calibration": 1.0, "consent_rate": {},
		"q": empty_values(), "tries": {}, "baseline": {}, "pending": [], "inbox": [], "lock_days": 0,
		"methods": _zero_methods(), "resist": _zero_methods(), "speed": 1.0,
	}

static func _zero_methods() -> Dictionary:
	var result := {}
	for method: String in METHODS:
		result[method] = 0.0
	return result

## How quickly the institution adapts today, from 1 (calm and unexposed) to SPEED_MAX. Exposure is
## public; pressure is the institution's own stress over strength. Static brains do not speed up.
static func adapt_speed(obs: Dictionary, params: Dictionary, learning: bool) -> float:
	if not learning:
		return 1.0
	return clampf(1.0 + params.speed_exposure * clampf(obs.get("exposure", 0.0), 0.0, 100.0) / 100.0
		+ params.speed_stress * clampf(obs.pressure, 0.0, 1.5), 1.0, SPEED_MAX)

## Today's vigilance step, larger when adapting fast. At most 0.5.
static func vigilance_step(brain: Dictionary, params: Dictionary) -> float:
	return minf(0.5, params.vigilance_step * (0.5 + 0.5 * brain.get("speed", 1.0)))

static func _calibration_rate(brain: Dictionary, params: Dictionary) -> float:
	return minf(0.9, params.calibration_rate * brain.get("speed", 1.0))

static func empty_values() -> Dictionary:
	var table := {}
	for threat: String in CONTEXTS:
		for band: String in BANDS:
			var row := {}
			for action: String in ACTIONS:
				row[action] = 0.0
			table[threat + "/" + band] = row
	return table

# --- 1. Observe ---------------------------------------------------------------------------------

## What the institution expects its stress to be today, from rules it knows and public facts.
static func predict_stress(obs: Dictionary) -> float:
	var rules: Dictionary = obs.rules
	var ceiling: float = obs.strength * rules.stress_ceiling_ratio
	var before := clampf(obs.previous_stress + obs.incident_stress, 0.0, ceiling)
	var flows := partner_flows(obs.incoming, obs)
	return clampf(before * rules.stress_retention + rules.stress_baseline - obs.capacity * rules.capacity_relief
		+ flows.spill - flows.support, 0.0, ceiling)

## Stress arriving from partners I depend on, and support they lend, per day.
static func partner_flows(links: Dictionary, obs: Dictionary) -> Dictionary:
	var rules: Dictionary = obs.rules
	var spill := 0.0
	var support := 0.0
	var imported := 0.0
	for id: String in links:
		var weight: float = links[id]
		var partner: Dictionary = obs.neighbors[id]
		spill += partner.stress * weight * rules.stress_spillover
		support += weight * partner.capacity / 100.0 * maxf(0.0, 1.0 - partner.pressure) * rules.support_rate
		imported += weight * minf(partner.pressure, 1.5)
	return {"spill": spill, "support": support, "imported": imported}

## Reads today's evidence and updates beliefs. Returns the evidence for traces.
static func observe(brain: Dictionary, obs: Dictionary, params: Dictionary, learning: bool = true) -> Dictionary:
	if not brain.has("methods"):
		brain.methods = _zero_methods()
		brain.resist = _zero_methods()
	brain.speed = adapt_speed(obs, params, learning)
	var stress_residual: float = obs.stress - predict_stress(obs) + obs.noise.stress
	var budget_residual: float = brain.budget - brain.expected_budget + obs.noise.budget
	var floor_value: float = params.evidence_floor
	# Traces on its own staff: odd payments, leaks, pressure, flattery. Each counts as contact.
	var traces: Dictionary = obs.get("traces", {})
	var trace_total := 0.0
	for method: String in METHODS:
		trace_total += maxf(0.0, traces.get(method, 0.0))
	var evidence := {
		"contact": maxf(0.0, stress_residual / params.contact_scale - floor_value) + params.trace_contact_weight * trace_total,
		"relief": maxf(0.0, -stress_residual / params.relief_scale - floor_value),
		"drain": maxf(0.0, -budget_residual / params.drain_amount - floor_value),
	}
	adapt_methods(brain, traces, params, learning)
	var memory: float = minf(0.9, params.threat_memory * brain.speed)
	for threat: String in THREATS:
		brain.threat[threat] = brain.threat[threat] * (1.0 - memory) + memory * minf(evidence[threat], 2.0)

	var alerts := 0.0
	for message: Dictionary in brain.inbox:
		var sender: String = message.from
		alerts += message.suspected * brain.trust.get(sender, params.trust_default)
		brain.trust[sender] = minf(1.0, brain.trust.get(sender, params.trust_default) + params.warn_trust)
	brain.inbox = []
	brain.suspected = clampf(brain.suspected * (1.0 - params.suspicion_decay)
		+ suspicion_gain(evidence.contact, evidence.relief, brain.vigilance, params)
		+ params.alert_gain * alerts, 0.0, 100.0)

	for id: String in obs.neighbors:
		var target: float = params.trust_default - 0.4 * maxf(0.0, obs.neighbors[id].pressure - 0.6)
		var current: float = brain.trust.get(id, params.trust_default)
		brain.trust[id] = current + params.trust_drift * (target - current)
	brain.vigilance = maxf(0.0, brain.vigilance - params.vigilance_decay)
	brain.lock_days = maxi(0, brain.lock_days - 1)
	brain.budget = minf(params.budget_max, brain.budget + obs.capacity * params.budget_regen)
	evidence["stress_residual"] = stress_residual
	evidence["budget_residual"] = budget_residual
	return evidence

## Updates the profile of methods used on the staff and, when learning, the staff's resistance to
## each. Resistance moves toward how heavily a method has been used, faster under stress or exposure.
static func adapt_methods(brain: Dictionary, traces: Dictionary, params: Dictionary, learning: bool) -> void:
	var memory: float = minf(0.9, params.method_memory * brain.speed)
	var rate: float = minf(0.9, params.resist_rate * brain.speed)
	for method: String in METHODS:
		var seen: float = clampf(traces.get(method, 0.0), 0.0, 2.0)
		brain.methods[method] = clampf(brain.methods[method] + memory * (seen - brain.methods[method]), 0.0, 2.0)
		if learning:
			var target: float = minf(brain.methods[method], params.resist_max)
			brain.resist[method] = clampf(brain.resist[method] + rate * (target - brain.resist[method]), 0.0, params.resist_max)

## Infiltration points the institution attributes to today's evidence. It knows roughly what an
## outside approach yields, and that vigilant staff turn most approaches away.
static func suspicion_gain(contact: float, relief: float, vigilance: float, params: Dictionary) -> float:
	return (params.contact_gain * contact + params.relief_gain * relief) * (1.0 - params.vigilance_block * vigilance)

## Points an audit should uncover, by the institution's own reckoning.
static func expected_find(brain: Dictionary, suspected: float, vigilance: float, params: Dictionary, learning: bool) -> float:
	var calibration: float = brain.audit_calibration if learning else 1.0
	return suspected * params.audit_power * (0.3 + 0.7 * vigilance) * calibration

static func utility(brain: Dictionary, obs: Dictionary, params: Dictionary) -> float:
	return _utility(obs.stress, obs.strength, obs.capacity, brain.budget, brain.suspected,
		partner_flows(obs.incoming, obs).imported, params)

static func _utility(stress: float, strength: float, capacity: float, budget: float, suspected: float,
		imported: float, params: Dictionary) -> float:
	var weights: Dictionary = params.utility
	return -weights.stress * stress / strength + weights.capacity * capacity / 100.0 \
		+ weights.budget * budget / params.budget_max - weights.suspicion * suspected / 100.0 \
		- weights.imported * imported

static func context(brain: Dictionary, obs: Dictionary, params: Dictionary) -> String:
	var dominant := "calm"
	var strongest: float = params.threat_floor
	for threat: String in THREATS:
		if brain.threat[threat] > strongest:
			strongest = brain.threat[threat]
			dominant = threat
	return dominant + "/" + ("high" if obs.pressure > 0.55 else "low")

# --- 2. Plan ------------------------------------------------------------------------------------

## Projected value of each feasible action relative to holding, in reward units.
static func evaluate(brain: Dictionary, obs: Dictionary, params: Dictionary, learning: bool) -> Dictionary:
	var expected := {"contact": 0.0, "relief": 0.0, "drain": 0.0}
	if learning:
		expected = brain.threat
	var baseline := _project(brain, obs, params, "hold", "", expected, learning)
	var values := {}
	for action in feasible(brain, obs, params):
		values[action] = _project(brain, obs, params, action, partner_for(action, brain, obs), expected, learning) - baseline
	return values

## Simulates the institution's own state over the planning horizon after taking `action` today.
static func _project(brain: Dictionary, obs: Dictionary, params: Dictionary, action: String, partner: String,
		expected: Dictionary, learning: bool) -> float:
	var rules: Dictionary = obs.rules
	var stress: float = obs.stress
	var strength: float = obs.strength
	var capacity: float = obs.capacity
	var budget: float = brain.budget - params.costs[action]
	var suspected: float = brain.suspected
	var vigilance: float = brain.vigilance
	var lock: int = brain.lock_days
	var links: Dictionary = obs.incoming.duplicate()
	match action:
		"recover":
			stress = maxf(0.0, stress - params.recover_stress)
		"harden":
			strength = minf(150.0, strength + params.harden_strength)
		"vigilance_up":
			vigilance = minf(1.0, vigilance + vigilance_step(brain, params))
		"vigilance_down":
			vigilance = maxf(0.0, vigilance - vigilance_step(brain, params))
		"audit":
			suspected = maxf(0.0, suspected - expected_find(brain, suspected, vigilance, params, learning))
			stress += params.audit_stress
		"lock_treasury":
			lock = int(params.lock_days)
			capacity = maxf(0.0, capacity - params.lock_capacity)
		"distance":
			links[partner] = maxf(0.0, links[partner] - params.distance_step)
		"rely":
			var chance: float = brain.consent_rate.get(partner, 0.5) if learning else 0.5
			links[partner] = links.get(partner, 0.0) + params.rely_step * chance
	var flows := partner_flows(links, obs)
	var total := 0.0
	var discount := 1.0
	for day in int(params.horizon):
		discount *= params.discount
		var drain_factor: float = params.lock_yield if lock > 0 else 1.0
		stress = clampf(stress * rules.stress_retention + rules.stress_baseline - capacity * rules.capacity_relief
			+ flows.spill - flows.support + expected.contact * params.contact_scale
			- expected.relief * params.relief_scale, 0.0, strength * rules.stress_ceiling_ratio)
		var recovery: float = clampf(obs.base_capacity - capacity, -params.capacity_recovery, params.capacity_recovery)
		capacity = clampf(capacity + recovery - vigilance * params.vigilance_upkeep, 0.0, 100.0)
		budget = clampf(budget + capacity * params.budget_regen - expected.drain * params.drain_amount * drain_factor,
			0.0, params.budget_max)
		suspected = clampf(suspected * (1.0 - params.suspicion_decay) + suspicion_gain(expected.contact,
			expected.relief, vigilance, params), 0.0, 100.0)
		vigilance = maxf(0.0, vigilance - params.vigilance_decay)
		lock = maxi(0, lock - 1)
		total += discount * _utility(stress, strength, capacity, budget, suspected, flows.imported, params)
	return total * params.reward_scale

static func feasible(brain: Dictionary, obs: Dictionary, params: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for action: String in ACTIONS:
		if params.costs[action] > brain.budget:
			continue
		match action:
			"vigilance_up":
				if brain.vigilance >= 1.0:
					continue
			"vigilance_down":
				if brain.vigilance <= 0.0:
					continue
			"audit":
				# Some public calendar events (budget season) leave no staff free for an audit.
				if obs.get("no_audit", false):
					continue
			"lock_treasury":
				if brain.lock_days > 0:
					continue
			"distance":
				if distance_partner(brain, obs).is_empty():
					continue
			"rely":
				if rely_partner(brain, obs).is_empty():
					continue
			"warn":
				if obs.neighbors.is_empty():
					continue
		result.append(action)
	return result

## Picks today's action: softmax over planned value plus the learned correction.
## `roll` is a uniform draw in [0, 1).
static func decide(brain: Dictionary, obs: Dictionary, params: Dictionary, roll: float, learning: bool = true) -> Dictionary:
	var situation := context(brain, obs, params)
	var planned := evaluate(brain, obs, params, learning)
	var row: Dictionary = brain.q[situation]
	var tries: Dictionary = brain.tries.get(situation, {})
	var options: Array = planned.keys()
	var values := {}
	var best := -INF
	for action: String in options:
		values[action] = planned[action]
		if learning:
			values[action] += params.correction_weight * row[action] \
				+ params.exploration / sqrt(1.0 + tries.get(action, 0))
		best = maxf(best, values[action])
	var weights: Array[float] = []
	var total := 0.0
	for action: String in options:
		var weight := exp((values[action] - best) / maxf(params.temperature, 0.001))
		weights.append(weight)
		total += weight
	var pick := roll * total
	var chosen: String = options.back()
	for index in options.size():
		pick -= weights[index]
		if pick <= 0.0:
			chosen = options[index]
			break
	return {"action": chosen, "partner": partner_for(chosen, brain, obs), "context": situation,
		"utility": utility(brain, obs, params), "planned": planned.get(chosen, 0.0)}

static func partner_for(action: String, brain: Dictionary, obs: Dictionary) -> String:
	match action:
		"distance":
			return distance_partner(brain, obs)
		"rely":
			return rely_partner(brain, obs)
	return ""

## The partner whose strain I import most and trust least.
static func distance_partner(brain: Dictionary, obs: Dictionary) -> String:
	var selected := ""
	var worst := 0.0
	for id: String in obs.incoming:
		var harm: float = obs.incoming[id] * obs.neighbors[id].pressure * (1.5 - brain.trust.get(id, 0.5))
		if harm > worst:
			worst = harm
			selected = id
	return selected

## The calm, trusted partner I would like to lean on more.
static func rely_partner(brain: Dictionary, obs: Dictionary) -> String:
	var selected := ""
	var best := 0.0
	for id: String in obs.neighbors:
		if obs.incoming.get(id, 0.0) >= 1.0:
			continue
		var appeal: float = brain.trust.get(id, 0.5) * brain.consent_rate.get(id, 0.5) \
			* maxf(0.0, 1.0 - obs.neighbors[id].pressure)
		if appeal > best:
			best = appeal
			selected = id
	return selected

## Whether this institution agrees to support a requester, judged on its own observation.
static func consents(brain: Dictionary, obs: Dictionary, params: Dictionary, requester: String) -> bool:
	return brain.trust.get(requester, 0.0) >= params.consent_trust and obs.pressure < params.consent_pressure

# --- 3. Learn -----------------------------------------------------------------------------------

## Folds an audit's findings back into belief and, when learning, into the audit model.
## Whatever the auditors find was real infiltration, now removed. If they find less than expected,
## the institution concludes it was less infiltrated than it believed.
static func after_audit(brain: Dictionary, found: float, params: Dictionary, learning: bool) -> void:
	found = maxf(found, 0.0)
	var expected := expected_find(brain, brain.suspected, brain.vigilance, params, learning)
	var remaining := maxf(0.0, brain.suspected - maxf(found, expected))
	if found < expected:
		remaining *= found / maxf(expected, 0.01)
	brain.suspected = remaining
	if learning and expected > 0.5:
		var ratio: float = found / expected * brain.audit_calibration
		brain.audit_calibration = clampf(brain.audit_calibration
			+ _calibration_rate(brain, params) * (ratio - brain.audit_calibration), 0.2, 4.0)

static func after_request(brain: Dictionary, partner: String, accepted: bool, params: Dictionary, learning: bool) -> void:
	if learning:
		var rate: float = brain.consent_rate.get(partner, 0.5)
		brain.consent_rate[partner] = rate + _calibration_rate(brain, params) * ((1.0 if accepted else 0.0) - rate)

## Credits actions whose outcome window has closed: the learned correction tracks how much better
## an action did than the model expected.
static func learn(brain: Dictionary, obs: Dictionary, params: Dictionary, learning: bool) -> void:
	var now := utility(brain, obs, params)
	var remaining: Array = []
	for entry: Dictionary in brain.pending:
		if obs.day - entry.day < params.credit_days:
			remaining.append(entry)
			continue
		if not learning:
			continue
		var change: float = (now - entry.utility) * params.reward_scale
		var baseline: float = brain.baseline.get(entry.context, change)
		brain.baseline[entry.context] = baseline + 0.2 * (change - baseline)
		var surprise: float = (change - baseline) - entry.planned / maxf(params.horizon, 1.0)
		var row: Dictionary = brain.q[entry.context]
		row[entry.action] += params.learning_rate * (surprise - row[entry.action])
	brain.pending = remaining

static func remember(brain: Dictionary, decision: Dictionary, day: int) -> void:
	var tries: Dictionary = brain.tries.get(decision.context, {})
	tries[decision.action] = tries.get(decision.action, 0) + 1
	brain.tries[decision.context] = tries
	brain.pending.append({"day": day, "context": decision.context, "action": decision.action,
		"utility": decision.utility, "planned": decision.get("planned", 0.0)})
