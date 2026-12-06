extends RefCounted
## Scores responses from an institution's observations and its own capacity.
class_name InstitutionPolicy

const FEATURES := ["base", "confidence", "pressure", "time_remaining", "cost_fraction"]

static func choose(observation: Dictionary, responses: Dictionary) -> String:
	var best := ""
	var best_score := 0.0
	for id: String in responses:
		var response: Dictionary = responses[id]
		var signal_data: Dictionary = observation.signals.get(response.signal, {})
		if signal_data.is_empty() or signal_data.age < response.get("after_days", 0):
			continue
		if response.cost > observation.budget:
			continue
		var values := {
			"base": 1.0,
			"confidence": signal_data.confidence,
			"pressure": observation.pressure,
			"time_remaining": observation.time_remaining,
			"cost_fraction": response.cost / observation.budget if observation.budget > 0.0 else 0.0,
		}
		var score := 0.0
		for feature: String in response.get("weights", {}):
			score += values[feature] * response.weights[feature]
		if score > best_score:
			best = id
			best_score = score
	return best
