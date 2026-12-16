/**
 * Inference for the alt-player policy.
 *
 * Two small experts are trained offline (tools/alt_player/train_duel.py) and
 * their weights are loaded from policy.json. The event selects the survive or
 * kill expert for its objective. The runtime only performs inference. If no
 * file is present the controller falls back to a small hand-written heuristic,
 * so the event still works while a model is being trained.
 */

GLOBAL_DATUM_INIT(alt_player_policy, /datum/alt_player_policy, new)

/datum/alt_player_policy
	var/loaded = FALSE
	var/input_size = 4
	/// goal string -> {"layers": list of layer matrices}
	var/list/models = list()

/datum/alt_player_policy/proc/load_policy()
	if(loaded)
		return
	loaded = TRUE
	var/path = "voidcrew/modules/alt_player/policy.json"
	if(!fexists(path))
		return
	var/list/data = json_decode(file2text(path))
	if(!islist(data) || !islist(data["models"]))
		return
	input_size = text2num("[data["input_size"]]") || 4
	models = data["models"]

/// Returns 1 for attack and 2 for flee.
/datum/alt_player_policy/proc/choose_action(list/input)
	load_policy()
	var/goal = "survive"
	if(islist(input) && length(input) >= 4 && input[4] >= 0.5)
		goal = "kill"
	var/list/model = models[goal]
	var/list/network = list()
	if(islist(model))
		network = model["layers"]
	if(!length(network) || !islist(input) || length(input) < input_size)
		return fallback_action(input)
	var/list/current = input
	for(var/layer_index in 1 to length(network))
		var/list/layer = network[layer_index]
		var/list/weights = layer["weights"]
		var/list/bias = layer["bias"]
		if(!islist(weights) || !islist(bias))
			return fallback_action(input)
		var/list/next = list()
		for(var/row_index in 1 to length(weights))
			var/list/row = weights[row_index]
			var/sum = bias[row_index]
			for(var/column in 1 to min(length(row), length(current)))
				sum += row[column] * current[column]
			if(layer_index < length(network) && sum < 0)
				sum = 0
			next += sum
		current = next
	var/best = 1
	for(var/action_index in 2 to length(current))
		if(current[action_index] > current[best])
			best = action_index
	return best

/// A safe fallback when no trained weights are available.
/datum/alt_player_policy/proc/fallback_action(list/input)
	var/list/values = islist(input) ? input : list()
	var/goal_kill = length(values) >= 4 ? values[4] : 1
	if(goal_kill < 0.5)
		return 2
	return 1
