/**
 * Spatial policy for the real-BYOND training arena.
 *
 * Unlike the small 4-feature/2-action policy used by the real event, this
 * network sees a local walkability grid plus combat/equipment features and
 * chooses actual movement steps, attack and wait. Its hidden layers are the
 * fixed features learned/prepared offline; the real-BYOND training loop updates
 * the output layer from live arena episodes (REINFORCE).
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

GLOBAL_DATUM_INIT(alt_player_spatial_policy, /datum/alt_player_spatial_policy, new)

/datum/alt_player_spatial_policy
	var/loaded = FALSE
	var/input_size = ALT_PLAYER_SPATIAL_INPUT_SIZE
	var/output_size = ALT_PLAYER_SPATIAL_OUTPUT_SIZE
	var/list/layers = list()
	var/training_episodes = 0
	var/save_enabled = TRUE

/datum/alt_player_spatial_policy/proc/load_policy()
	if(loaded)
		return
	loaded = TRUE
	if(!fexists(ALT_PLAYER_SPATIAL_POLICY_PATH))
		return
	var/list/data = json_decode(file2text(ALT_PLAYER_SPATIAL_POLICY_PATH))
	if(!islist(data) || !islist(data["layers"]))
		return
	input_size = text2num("[data["input_size"]]") || ALT_PLAYER_SPATIAL_INPUT_SIZE
	output_size = text2num("[data["output_size"]]") || ALT_PLAYER_SPATIAL_OUTPUT_SIZE
	layers = data["layers"]

/// Returns [logits, penultimate_hidden_activation].
/datum/alt_player_spatial_policy/proc/forward_with_hidden(list/input)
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
/datum/alt_player_spatial_policy/proc/sample_action(list/input)
	load_policy()
	if(!length(layers) || !islist(input) || length(input) != input_size)
		return fallback_action(input)
	var/list/result = forward_with_hidden(input)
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
/datum/alt_player_spatial_policy/proc/choose_greedy_action(list/input)
	load_policy()
	if(!length(layers) || !islist(input) || length(input) != input_size)
		return fallback_action(input)
	var/list/result = forward_with_hidden(input)
	if(!islist(result) || !islist(result[1]))
		return fallback_action(input)
	var/list/logits = result[1]
	var/best = 1
	for(var/index in 2 to length(logits))
		if(logits[index] > logits[best])
			best = index
	return best

/**
 * REINFORCE update of the output layer from one real episode.
 * history entries are [observation, action]; returns are per-decision returns.
 */
/datum/alt_player_spatial_policy/proc/update_from_episode(list/history, list/returns, learning_rate = 0.003)
	if(!length(layers) || !length(history) || length(history) != length(returns))
		return
	var/list/last_layer = layers[length(layers)]
	var/list/weights = last_layer["weights"]
	var/list/bias = last_layer["bias"]
	if(!islist(weights) || !islist(bias))
		return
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
		var/list/result = forward_with_hidden(observation)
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
	training_episodes += 1
	if(steps_used)
		save_policy()

/datum/alt_player_spatial_policy/proc/save_policy()
	if(!save_enabled)
		return
	var/list/payload = list(
		"version" = 1,
		"input_size" = input_size,
		"output_size" = output_size,
		"layers" = layers,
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
