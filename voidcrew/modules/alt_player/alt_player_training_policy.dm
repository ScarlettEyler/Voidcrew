/**
 * Spatial policy for the alt-player training and live duels.
 *
 * Two independent role models are kept: "kill" and "survive". An arena episode
 * assigns opposite roles to the two combatants, so one episode trains both
 * models. The live event uses the same models for its hologram.
 *
 * Observation layout (36 values):
 *   1 self health fraction
 *   2 target health fraction
 *   3 distance / 8
 *   4 target dx / 8
 *   5 target dy / 8
 *   6 line of sight
 *   7 goal is kill
 *   8 self has gun
 *   9 self gun can shoot
 *  10 target has gun
 *  11 target adjacent
 *  12..36 5x5 walkability grid (x -2..2, y -2..2, 1 walkable, 0 blocked)
 *
 * Actions: 1..8 movement directions N, NE, E, SE, S, SW, W, NW; 9 attack; 10 wait.
 */

#define ALT_PLAYER_SPATIAL_INPUT_SIZE 36
#define ALT_PLAYER_SPATIAL_OUTPUT_SIZE 10
#define ALT_PLAYER_SPATIAL_POLICY_PATH "voidcrew/modules/alt_player/training_policy.json"
#define ALT_PLAYER_EULER 2.718281828459045
#define ALT_PLAYER_SPATIAL_HIDDEN_ONE 32
#define ALT_PLAYER_SPATIAL_HIDDEN_TWO 32
/// Before a role model has this many episodes it follows the built-in
/// approach/attack teacher and learns from it by imitation.
#define ALT_PLAYER_TEACHER_EPISODES 20

GLOBAL_DATUM_INIT(alt_player_spatial_policy, /datum/alt_player_spatial_policy, new)

/datum/alt_player_spatial_policy
	var/loaded = FALSE
	var/input_size = ALT_PLAYER_SPATIAL_INPUT_SIZE
	var/output_size = ALT_PLAYER_SPATIAL_OUTPUT_SIZE
	/// role ("kill" / "survive") -> list("layers" = list, "episodes" = number)
	var/list/models = list()
	var/training_episodes = 0
	var/save_enabled = TRUE

/datum/alt_player_spatial_policy/proc/role_name(role)
	return role == ALT_PLAYER_GOAL_SURVIVE ? ALT_PLAYER_GOAL_SURVIVE : ALT_PLAYER_GOAL_KILL

/datum/alt_player_spatial_policy/proc/load_policy()
	if(loaded)
		return
	loaded = TRUE
	var/list/data = null
	if(fexists(ALT_PLAYER_SPATIAL_POLICY_PATH))
		data = json_decode(file2text(ALT_PLAYER_SPATIAL_POLICY_PATH))
	if(islist(data))
		input_size = text2num("[data["input_size"]]") || ALT_PLAYER_SPATIAL_INPUT_SIZE
		output_size = text2num("[data["output_size"]]") || ALT_PLAYER_SPATIAL_OUTPUT_SIZE
		var/list/loaded_models = data["models"]
		if(islist(loaded_models))
			for(var/role in list(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE))
				var/list/model = loaded_models[role]
				if(!islist(model) || !islist(model["layers"]))
					continue
				models[role] = list(
					"layers" = model["layers"],
					"episodes" = text2num("[model["episodes"]]") || 0,
				)
		else if(islist(data["layers"]))
			// Older single-network files: give each role its own copy.
			var/old_episodes = 0
			var/list/training = data["training"]
			if(islist(training))
				old_episodes = text2num("[training["episodes"]]") || 0
			models[ALT_PLAYER_GOAL_KILL] = list(
				"layers" = json_decode(json_encode(data["layers"])),
				"episodes" = old_episodes,
			)
			models[ALT_PLAYER_GOAL_SURVIVE] = list(
				"layers" = json_decode(json_encode(data["layers"])),
				"episodes" = 0,
			)
		if(islist(data["training"]))
			training_episodes = text2num("[data["training"]["episodes"]]") || 0
	for(var/role in list(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE))
		var/list/model = models[role]
		if(islist(model) && islist(model["layers"]) && length(model["layers"]))
			continue
		models[role] = new_random_model()

/datum/alt_player_spatial_policy/proc/new_random_model()
	var/list/layers = list(
		random_layer(input_size, ALT_PLAYER_SPATIAL_HIDDEN_ONE, 0.35),
		random_layer(ALT_PLAYER_SPATIAL_HIDDEN_ONE, ALT_PLAYER_SPATIAL_HIDDEN_TWO, 0.35),
		random_layer(ALT_PLAYER_SPATIAL_HIDDEN_TWO, output_size, 0.05),
	)
	return list("layers" = layers, "episodes" = 0)

/datum/alt_player_spatial_policy/proc/random_layer(fan_in, fan_out, scale)
	var/list/weights = list()
	for(var/row_index in 1 to fan_out)
		var/list/row = list()
		for(var/column in 1 to fan_in)
			row += (rand(-1000, 1000) / 1000) * scale
		weights += list(row)
	var/list/bias = list()
	for(var/index in 1 to fan_out)
		bias += 0
	return list("weights" = weights, "bias" = bias)

/datum/alt_player_spatial_policy/proc/get_model(role)
	load_policy()
	role = role_name(role)
	var/list/model = models[role]
	if(!islist(model) || !islist(model["layers"]) || !length(model["layers"]))
		model = new_random_model()
		models[role] = model
	return model

/datum/alt_player_spatial_policy/proc/get_layers(role)
	var/list/model = get_model(role)
	return model["layers"]

/// True while a role should use the built-in teacher instead of sampled policy.
/datum/alt_player_spatial_policy/proc/uses_teacher(role)
	var/list/model = get_model(role)
	return (text2num("[model["episodes"]]") || 0) < ALT_PLAYER_TEACHER_EPISODES

/datum/alt_player_spatial_policy/proc/reset_models()
	load_policy()
	for(var/role in list(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE))
		models[role] = new_random_model()
	training_episodes = 0
	save_policy()

/// Returns [logits, penultimate_hidden_activation].
/datum/alt_player_spatial_policy/proc/forward_with_hidden(role, list/input)
	var/list/layers = get_layers(role)
	if(!length(layers))
		return null
	var/list/current = input
	var/list/hidden = input
	var/layer_count = length(layers)
	for(var/layer_index in 1 to layer_count)
		var/list/layer = layers[layer_index]
		var/list/weights = layer["weights"]
		var/list/bias = layer["bias"]
		if(!islist(weights) || !islist(bias))
			return null
		var/list/next = list()
		for(var/row_index in 1 to length(weights))
			var/list/row = weights[row_index]
			var/sum = bias[row_index]
			for(var/column in 1 to min(length(row), length(current)))
				sum += row[column] * current[column]
			if(layer_index < layer_count && sum < 0)
				sum = 0
			next += sum
		current = next
		if(layer_index == layer_count - 1)
			hidden = next
	return list(current, hidden)

/// Full forward pass for supervised/backprop updates. activations[1] is the
/// input, activations[layer+1] is that layer's activation, and
/// pre_activations[layer] is its pre-ReLU sum.
/datum/alt_player_spatial_policy/proc/forward_layers(role, list/input)
	var/list/layers = get_layers(role)
	if(!length(layers) || !islist(input))
		return null
	var/list/activations = list(input)
	var/list/pre_activations = list()
	var/list/current = input
	var/layer_count = length(layers)
	for(var/layer_index in 1 to layer_count)
		var/list/layer = layers[layer_index]
		var/list/weights = layer["weights"]
		var/list/bias = layer["bias"]
		if(!islist(weights) || !islist(bias))
			return null
		var/list/next = list()
		var/list/pre = list()
		for(var/row_index in 1 to length(weights))
			var/list/row = weights[row_index]
			var/sum = bias[row_index]
			for(var/column in 1 to min(length(row), length(current)))
				sum += row[column] * current[column]
			pre += sum
			if(layer_index < layer_count && sum < 0)
				sum = 0
			next += sum
		pre_activations += list(pre)
		current = next
		activations += list(next)
	return list(
		"logits" = current,
		"activations" = activations,
		"pre_activations" = pre_activations,
		"layers" = layers,
	)

/datum/alt_player_spatial_policy/proc/softmax(list/logits)
	var/max_logit = logits[1]
	for(var/index in 2 to length(logits))
		if(logits[index] > max_logit)
			max_logit = logits[index]
	var/total = 0
	var/list/probabilities = list()
	for(var/index in 1 to length(logits))
		var/value = ALT_PLAYER_EULER ** (logits[index] - max_logit)
		probabilities += value
		total += value
	if(total <= 0)
		return list()
	for(var/index in 1 to length(probabilities))
		probabilities[index] /= total
	return probabilities

/// Samples an action (1..output_size) for exploration, or uses the fallback if
/// no model is loaded yet.
/datum/alt_player_spatial_policy/proc/sample_action(role, list/input)
	load_policy()
	if(!islist(input) || length(input) != input_size)
		return fallback_action(input)
	var/list/result = forward_with_hidden(role, input)
	if(!islist(result) || !islist(result[1]))
		return fallback_action(input)
	var/list/probabilities = softmax(result[1])
	if(!length(probabilities))
		return fallback_action(input)
	var/roll = (rand(1, 1000000) / 1000000) * 1
	var/cumulative = 0
	for(var/index in 1 to length(probabilities))
		cumulative += probabilities[index]
		if(roll <= cumulative)
			return index
	return length(probabilities)

/// Direct greedy inference for observation/debug/playback.
/datum/alt_player_spatial_policy/proc/choose_greedy_action(role, list/input)
	load_policy()
	if(!islist(input) || length(input) != input_size)
		return fallback_action(input)
	var/list/result = forward_with_hidden(role, input)
	if(!islist(result) || !islist(result[1]))
		return fallback_action(input)
	var/list/logits = result[1]
	var/best = 1
	for(var/index in 2 to length(logits))
		if(logits[index] > logits[best])
			best = index
	return best

/**
 * REINFORCE update of one role's output layer from one real episode.
 * history entries are [observation, action]; returns are per-decision returns.
 */
/datum/alt_player_spatial_policy/proc/update_from_episode(role, list/history, list/returns, learning_rate = 0.003)
	role = role_name(role)
	var/list/model = get_model(role)
	var/list/layers = model["layers"]
	if(!length(layers) || !length(history) || length(history) != length(returns))
		return FALSE
	var/list/last_layer = layers[length(layers)]
	var/list/weights = last_layer["weights"]
	var/list/bias = last_layer["bias"]
	if(!islist(weights) || !islist(bias))
		return FALSE
	var/steps_used = 0
	for(var/step_index in 1 to length(history))
		var/list/step_history = history[step_index]
		if(!islist(step_history))
			continue
		var/list/observation = step_history[1]
		var/action = step_history[2]
		var/return_value = returns[step_index]
		if(!islist(observation) || !isnum(action) || !isnum(return_value))
			continue
		action = clamp(round(action), 1, output_size)
		var/list/result = forward_with_hidden(role, observation)
		if(!islist(result) || !islist(result[1]) || !islist(result[2]))
			continue
		var/list/probabilities = softmax(result[1])
		var/list/hidden = result[2]
		if(!length(probabilities))
			continue
		// Large returns make a single episode dominate; the update is still
		// policy-gradient, just bounded enough to keep the small network stable.
		return_value = clamp(return_value, -4, 4)
		for(var/output_index in 1 to output_size)
			var/list/row = weights[output_index]
			var/gradient = ((output_index == action ? 1 : 0) - probabilities[output_index]) * return_value
			for(var/hidden_index in 1 to min(length(row), length(hidden)))
				row[hidden_index] += learning_rate * gradient * hidden[hidden_index]
			bias[output_index] += learning_rate * gradient
		steps_used += 1
	if(!steps_used)
		return FALSE
	model["episodes"] = (text2num("[model["episodes"]]") || 0) + 1
	training_episodes++
	save_policy()
	return TRUE

/**
 * Supervised/behavior-cloning update from labelled observation/action pairs.
 * Used for the built-in teacher warm-up and for human demonstrations.
 */
/datum/alt_player_spatial_policy/proc/update_from_demonstration(role, list/history, learning_rate = 0.01, epochs = 2)
	role = role_name(role)
	var/list/model = get_model(role)
	var/list/layers = model["layers"]
	if(!length(layers) || !length(history))
		return FALSE
	var/steps_used = 0
	var/layer_count = length(layers)
	for(var/epoch in 1 to epochs)
		for(var/step_index in 1 to length(history))
			var/list/step_history = history[step_index]
			if(!islist(step_history))
				continue
			var/list/observation = step_history[1]
			var/action = step_history[2]
			if(!islist(observation) || !isnum(action))
				continue
			action = clamp(round(action), 1, output_size)
			var/list/cache = forward_layers(role, observation)
			if(!islist(cache) || !islist(cache["logits"]))
				continue
			var/list/probabilities = softmax(cache["logits"])
			if(!length(probabilities))
				continue
			var/list/deltas = list()
			for(var/delta_index in 1 to layer_count)
				deltas += null
			var/list/output_delta = list()
			for(var/output_index in 1 to output_size)
				output_delta += (output_index == action ? 1 : 0) - probabilities[output_index]
			deltas[layer_count] = output_delta
			// Compute hidden deltas before mutating any weights.
			var/layer_index = layer_count - 1
			while(layer_index >= 1)
				var/list/next_layer = layers[layer_index + 1]
				var/list/next_weights = next_layer["weights"]
				var/list/next_delta = deltas[layer_index + 1]
				var/list/pre = cache["pre_activations"][layer_index]
				var/list/current_delta = list()
				for(var/neuron_index in 1 to length(pre))
					var/total = 0
					for(var/next_index in 1 to length(next_weights))
						var/list/row = next_weights[next_index]
						if(neuron_index <= length(row))
							total += next_delta[next_index] * row[neuron_index]
					if(pre[neuron_index] <= 0)
						total = 0
					current_delta += clamp(total, -4, 4)
				deltas[layer_index] = current_delta
				layer_index--
			for(var/update_index in 1 to layer_count)
				var/list/layer = layers[update_index]
				var/list/weights = layer["weights"]
				var/list/bias = layer["bias"]
				var/list/inputs = cache["activations"][update_index]
				var/list/delta = deltas[update_index]
				for(var/output_index in 1 to length(weights))
					var/list/row = weights[output_index]
					var/update = clamp(delta[output_index], -1, 1)
					for(var/input_index in 1 to min(length(row), length(inputs)))
						row[input_index] += learning_rate * update * inputs[input_index]
					bias[output_index] += learning_rate * update
			steps_used++
	if(!steps_used)
		return FALSE
	model["episodes"] = (text2num("[model["episodes"]]") || 0) + 1
	training_episodes++
	save_policy()
	return TRUE

/datum/alt_player_spatial_policy/proc/save_policy()
	if(!save_enabled)
		return
	var/list/saved_models = list()
	for(var/role in list(ALT_PLAYER_GOAL_KILL, ALT_PLAYER_GOAL_SURVIVE))
		var/list/model = get_model(role)
		saved_models[role] = list(
			"layers" = model["layers"],
			"episodes" = text2num("[model["episodes"]]") || 0,
		)
	var/list/payload = list(
		"version" = 2,
		"input_size" = input_size,
		"output_size" = output_size,
		"models" = saved_models,
		"training" = list("episodes" = training_episodes),
	)
	var/encoded = json_encode(payload)
	fdel(ALT_PLAYER_SPATIAL_POLICY_PATH)
	var/output_file = file(ALT_PLAYER_SPATIAL_POLICY_PATH)
	output_file << encoded

/// Safe fallback when no model exists: approach the target and attack when able.
/datum/alt_player_spatial_policy/proc/fallback_action(list/input)
	var/list/values = islist(input) ? input : list()
	if(length(values) < ALT_PLAYER_SPATIAL_INPUT_SIZE)
		return 10
	var/target_dx = values[4]
	var/target_dy = values[5]
	var/can_shoot = values[9] > 0.5
	var/adjacent = values[11] > 0.5
	if(can_shoot || adjacent)
		return 9
	if(abs(target_dx) > 0.05 || abs(target_dy) > 0.05)
		return direction_action(target_dx, target_dy)
	return 10

/datum/alt_player_spatial_policy/proc/direction_action(dx, dy)
	if(abs(dy) > abs(dx) * 2)
		return dy > 0 ? 1 : 5
	if(abs(dx) > abs(dy) * 2)
		return dx > 0 ? 3 : 7
	if(dx > 0 && dy > 0)
		return 2
	if(dx > 0 && dy < 0)
		return 4
	if(dx < 0 && dy > 0)
		return 8
	if(dx < 0 && dy < 0)
		return 6
	return 10
