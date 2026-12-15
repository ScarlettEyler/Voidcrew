/**
 * Gas state for the ship autosave.
 *
 * A hull's map text describes the tiles and machines, but not the gas mixture inside a
 * room, a pipe network or a tank. The autosave keeps those mixtures separately and puts
 * them back in the same tick the hull finishes loading, while SSair is still paused.
 * Item gas (tanks inside a crate or on a player) rides with the normal contents tree, so
 * it is restored when that item exists.
 */

/// Atoms whose gas mixture vars should travel with the hull.
GLOBAL_LIST_INIT(checkpoint_gas_holder_types, typecacheof(list(
	/obj/machinery/atmospherics/components,
	/obj/machinery/atmospherics/pipe,
	/obj/machinery/portable_atmospherics,
	/obj/machinery/power/supermatter_crystal,
	/obj/machinery/disposal,
	/obj/structure/transit_tube_pod,
	/obj/structure/closet,
	/obj/structure/bodycontainer,
	/obj/item/tank,
	/obj/item/latexballoon,
)))

/// Gas mixture vars these atoms own. A var is only read when the atom has it.
GLOBAL_LIST_INIT(checkpoint_gas_var_names, list(
	"airs",
	"air_contents",
	"absorbed_gasmix",
	"air_temporary",
	"internal_air",
))

/// The machine type a save rebuilds as. Portable gas stock and the supermatter are
/// excluded from paid checkpoints, but an autosave is a running round's hull and keeps
/// them; their old exclusions stay in place for every capture that is not an autosave.
/datum/ship_checkpoint/proc/checkpoint_saved_machine_type(obj/machinery/machine)
	if(preserve_fixtures && (istype(machine, /obj/machinery/portable_atmospherics) || istype(machine, /obj/machinery/power/supermatter_crystal)))
		return machine.type
	return machine.checkpoint_type()

/// A gas mixture as JSON-safe data: temperature, volume and only the gases with moles.
/// An empty mixture still produces a record, because restoring it must clear whatever
/// the map loaded with.
/proc/checkpoint_gas_mixture_record(datum/gas_mixture/mix)
	if(!mix)
		return null
	var/list/gases = list()
	for(var/gas_type in mix.gases)
		var/list/gas_data = mix.gases[gas_type]
		if(!islist(gas_data))
			continue
		var/moles = gas_data[MOLES]
		if(!isnum(moles) || moles <= 0)
			continue
		gases += list(list("type" = "[gas_type]", "moles" = moles))
	return list(
		"temperature" = mix.temperature,
		"volume" = mix.volume,
		"gases" = gases,
	)

/// Replaces a target mixture's contents in place. The target object is shared with the
/// tile, pipeline or tank, so it must be emptied, not replaced.
/proc/checkpoint_restore_gas_mixture(datum/gas_mixture/mix, list/record)
	if(!mix || !islist(record))
		return
	mix.gases.Cut()
	if(islist(mix.reaction_results))
		mix.reaction_results.Cut()
	var/temperature = record["temperature"]
	if(isnum(temperature))
		mix.temperature = temperature
		mix.temperature_archived = temperature
	var/volume = record["volume"]
	if(isnum(volume) && volume > 0)
		mix.volume = volume
	var/list/entries = record["gases"]
	if(islist(entries))
		for(var/list/entry as anything in entries)
			if(!islist(entry))
				continue
			var/gas_type = text2path("[entry["type"]]")
			var/moles = entry["moles"]
			if(!ispath(gas_type, /datum/gas) || !isnum(moles) || moles <= 0)
				continue
			if(!GLOB.meta_gas_info[gas_type])
				continue
			mix.assert_gas(gas_type)
			mix.gases[gas_type][MOLES] = moles
			mix.gases[gas_type][ARCHIVE] = moles

/// The gas owned by one atom: component port mixtures, tank contents, a supermatter's
/// absorbed mixture, and the small extra supermatter state that is not a plain variable.
/datum/ship_checkpoint/proc/capture_atom_gas(atom/holder)
	if(!preserve_fixtures || QDELETED(holder) || !is_type_in_typecache(holder, GLOB.checkpoint_gas_holder_types))
		return null
	var/list/atom_var_names = checkpoint_var_names(holder)
	var/list/gas_vars = list()
	for(var/gas_var in GLOB.checkpoint_gas_var_names)
		if(atom_var_names[gas_var])
			gas_vars += gas_var
	var/list/out = list()
	var/list/atom_vars = length(gas_vars) ? holder.vars : null
	for(var/gas_var in gas_vars)
		var/value = atom_vars[gas_var]
		if(istype(value, /datum/gas_mixture))
			var/list/record = checkpoint_gas_mixture_record(value)
			if(record)
				out[gas_var] = record
		else if(islist(value))
			var/list/mixes = list()
			var/all_mixtures = TRUE
			for(var/entry in value)
				if(isnull(entry))
					mixes += list(null)
					continue
				if(!istype(entry, /datum/gas_mixture))
					all_mixtures = FALSE
					break
				mixes += list(checkpoint_gas_mixture_record(entry))
			if(all_mixtures && length(mixes))
				out[gas_var] = mixes
	if(istype(holder, /obj/machinery/power/supermatter_crystal))
		var/obj/machinery/power/supermatter_crystal/crystal = holder
		var/list/crystal_state = list()
		if(crystal.delamination_strategy)
			crystal_state["strategy"] = "[crystal.delamination_strategy.type]"
		crystal_state["priority"] = crystal.delam_priority
		// These two are important and can be large; the plain map property keeps only
		// six significant digits, so store them at full precision as text.
		crystal_state["internal_energy"] = num2text(crystal.internal_energy, 16)
		crystal_state["damage"] = num2text(crystal.damage, 16)
		if(length(crystal.zap_energy_accumulation))
			crystal_state["zap_energy_accumulation"] = crystal.zap_energy_accumulation.Copy()
		crystal_state["final_countdown"] = crystal.final_countdown
		out["_supermatter"] = crystal_state
	return length(out) ? out : null

/// Puts an atom's gas back. Used for top-level hull atoms in finish_loaded_copy() and
/// for items inside the deferred contents tree and player gear.
/proc/restore_atom_gas(atom/holder, list/gas)
	if(QDELETED(holder) || !islist(gas))
		return
	var/list/atom_vars = holder.vars
	if(islist(gas["airs"]) && istype(holder, /obj/machinery/atmospherics/components))
		var/obj/machinery/atmospherics/components/component = holder
		var/list/saved_airs = gas["airs"]
		if(islist(component.airs))
			for(var/index in 1 to min(length(component.airs), length(saved_airs)))
				var/list/record = saved_airs[index]
				if(!islist(record))
					continue
				var/datum/gas_mixture/mixture = component.airs[index]
				if(!istype(mixture))
					mixture = new /datum/gas_mixture(200)
					component.airs[index] = mixture
				checkpoint_restore_gas_mixture(mixture, record)
	var/list/restore_var_names = checkpoint_var_names(holder)
	for(var/gas_var in list("air_contents", "absorbed_gasmix", "air_temporary", "internal_air"))
		if(!restore_var_names[gas_var])
			continue
		var/list/record = gas[gas_var]
		if(!islist(record))
			continue
		var/datum/gas_mixture/mixture = atom_vars[gas_var]
		if(!istype(mixture))
			mixture = new /datum/gas_mixture()
			atom_vars[gas_var] = mixture
		checkpoint_restore_gas_mixture(mixture, record)
	if(istype(holder, /obj/machinery/power/supermatter_crystal))
		var/obj/machinery/power/supermatter_crystal/crystal = holder
		var/list/crystal_state = gas["_supermatter"]
		if(islist(crystal_state))
			if(istext(crystal_state["internal_energy"]))
				var/internal_energy = text2num(crystal_state["internal_energy"])
				if(isnum(internal_energy))
					crystal.internal_energy = internal_energy
			if(istext(crystal_state["damage"]))
				var/damage = text2num(crystal_state["damage"])
				if(isnum(damage))
					crystal.damage = damage
			var/strategy = text2path("[crystal_state["strategy"]]")
			if(ispath(strategy, /datum/sm_delam) && GLOB.sm_delam_list[strategy])
				var/priority = isnum(crystal_state["priority"]) ? crystal_state["priority"] : SM_DELAM_PRIO_NONE
				crystal.set_delam(priority, strategy)
			if(islist(crystal_state["zap_energy_accumulation"]))
				crystal.zap_energy_accumulation = crystal_state["zap_energy_accumulation"].Copy()
		// A countdown is an async loop, so a restart cannot resume it. Let the next
		// process tick start it again from the restored damage rather than leave it stuck.
		if(crystal.final_countdown)
			crystal.final_countdown = FALSE

/// Room air. Every open owned tile is recorded, including a vacuum, so the map's own
/// default mixture cannot fill a room that was airless when the ship was saved.
/datum/ship_checkpoint/proc/capture_turf_gas(turf/tile, local_x, local_y)
	if(!preserve_fixtures || !isopenturf(tile))
		return
	var/turf/open/open_tile = tile
	if(!open_tile.air)
		return
	turf_gas += list(list(
		"x" = local_x,
		"y" = local_y,
		"gas" = checkpoint_gas_mixture_record(open_tile.air),
	))

/// Gas on an atom that is standing directly on a hull tile. Nested items use their
/// contents node instead.
/datum/ship_checkpoint/proc/capture_top_level_gas(atom/object, local_x, local_y, list/seen_pipelines)
	if(!preserve_fixtures)
		return
	var/list/gas = capture_atom_gas(object)
	if(length(gas))
		gas_atoms += list(list(
			"x" = local_x,
			"y" = local_y,
			"type" = "[holder_saved_type(object)]",
			"gas" = gas,
		))
	if(istype(object, /obj/machinery/atmospherics))
		capture_atmos_network(object, local_x, local_y, seen_pipelines)

/// A connected shared pipeline holds its gas once, identified by the first pipe or
/// component that was reached. Components' own port mixtures are captured above.
/datum/ship_checkpoint/proc/capture_atmos_network(obj/machinery/atmospherics/atom, local_x, local_y, list/seen_pipelines)
	if(istype(atom, /obj/machinery/atmospherics/pipe))
		var/obj/machinery/atmospherics/pipe/pipe = atom
		if(pipe.parent)
			capture_pipeline_gas(pipe.parent, atom, local_x, local_y, 0, seen_pipelines)
		else if(pipe.air_temporary)
			gas_networks += list(list(
				"x" = local_x,
				"y" = local_y,
				"type" = "[holder_saved_type(atom)]",
				"port" = 0,
				"temporary" = TRUE,
				"gas" = checkpoint_gas_mixture_record(pipe.air_temporary),
			))
	else if(istype(atom, /obj/machinery/atmospherics/components))
		var/obj/machinery/atmospherics/components/component = atom
		if(islist(component.parents))
			for(var/index in 1 to length(component.parents))
				capture_pipeline_gas(component.parents[index], atom, local_x, local_y, index, seen_pipelines)

/datum/ship_checkpoint/proc/capture_pipeline_gas(datum/pipeline/pipeline, obj/machinery/atmospherics/holder, local_x, local_y, port, list/seen_pipelines)
	if(!pipeline || seen_pipelines[pipeline])
		return
	seen_pipelines[pipeline] = TRUE
	gas_networks += list(list(
		"x" = local_x,
		"y" = local_y,
		"type" = "[holder_saved_type(holder)]",
		"port" = port,
		"gas" = checkpoint_gas_mixture_record(pipeline.air),
	))

/// Puts gas into the pipeline behind a restored pipe or component.
/datum/ship_checkpoint/proc/restore_pipeline_gas(atom/holder, list/record)
	if(!islist(record))
		return
	if(record["temporary"] && istype(holder, /obj/machinery/atmospherics/pipe))
		var/obj/machinery/atmospherics/pipe/pipe = holder
		if(!istype(pipe.air_temporary))
			pipe.air_temporary = new /datum/gas_mixture()
		checkpoint_restore_gas_mixture(pipe.air_temporary, record["gas"])
		return
	var/datum/pipeline/pipeline
	var/port = record["port"]
	if(isnum(port) && port > 0 && istype(holder, /obj/machinery/atmospherics/components))
		var/obj/machinery/atmospherics/components/component = holder
		if(port <= length(component.parents))
			pipeline = component.parents[port]
	else if(istype(holder, /obj/machinery/atmospherics/pipe))
		var/obj/machinery/atmospherics/pipe/pipe = holder
		pipeline = pipe.parent
	if(!pipeline)
		return
	if(!pipeline.air)
		pipeline.air = new /datum/gas_mixture()
	checkpoint_restore_gas_mixture(pipeline.air, record["gas"])

/// Restores air in rooms, components, tanks and pipelines. Called while SSair is paused,
/// immediately after the map has finished loading and before any machine processes.
/datum/ship_checkpoint/proc/restore_gas_environment(obj/docking_port/mobile/voidcrew/port)
	if(QDELETED(port))
		return
	if(!islist(turf_gas))
		turf_gas = list()
	if(!islist(gas_atoms))
		gas_atoms = list()
	if(!islist(gas_networks))
		gas_networks = list()
	if(!length(turf_gas) && !length(gas_atoms) && !length(gas_networks))
		return
	var/list/coords = port.return_coords()
	if(!islist(coords) || length(coords) < 4)
		log_game("SHIP RESTORE: no usable bounds, [length(turf_gas)] air tile(s) and [length(gas_atoms)] gas holder(s) skipped.")
		return
	var/min_x = min(coords[1], coords[3])
	var/min_y = min(coords[2], coords[4])
	for(var/list/record as anything in gas_atoms)
		if(!islist(record))
			continue
		var/turf/tile = locate(min_x + record["x"] - 1, min_y + record["y"] - 1, port.z)
		if(!tile)
			continue
		var/atom/holder = find_contents_holder(tile, record["type"])
		if(holder)
			restore_atom_gas(holder, record["gas"])
	for(var/list/record as anything in gas_networks)
		if(!islist(record))
			continue
		var/turf/tile = locate(min_x + record["x"] - 1, min_y + record["y"] - 1, port.z)
		if(!tile)
			continue
		var/atom/holder = find_contents_holder(tile, record["type"])
		if(holder)
			restore_pipeline_gas(holder, record)
	var/restored_turfs = 0
	for(var/list/record as anything in turf_gas)
		if(!islist(record))
			continue
		var/turf/tile = locate(min_x + record["x"] - 1, min_y + record["y"] - 1, port.z)
		if(!isopenturf(tile))
			continue
		var/turf/open/open_tile = tile
		if(!open_tile.air)
			continue
		checkpoint_restore_gas_mixture(open_tile.air, record["gas"])
		open_tile.air_update_turf(FALSE, FALSE)
		restored_turfs++
	log_game("SHIP RESTORE: [restored_turfs] air tile(s), [length(gas_atoms)] atom(s), [length(gas_networks)] pipeline(s) restored.")
