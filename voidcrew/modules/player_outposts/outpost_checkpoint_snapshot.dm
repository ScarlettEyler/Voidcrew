/// A registry snapshot deliberately serializes a small set of construction data.
/// It never calls admin-export hooks (silos emit stock) or turf get_save_vars (air).

/// Ship wiring, plumbing and doors: rebuilt in the Systems stage, before other machinery.
GLOBAL_LIST_INIT(outpost_checkpoint_infrastructure, typecacheof(list(
	/obj/machinery/door,
	/obj/machinery/atmospherics,
	/obj/machinery/disposal,
	/obj/machinery/power/apc,
	/obj/machinery/power/terminal,
	/obj/machinery/airalarm,
	/obj/machinery/firealarm,
	/obj/machinery/light,
	/obj/machinery/button,
	/obj/machinery/camera,
	/obj/machinery/power/shuttle_engine,
	/obj/machinery/light_switch,
	// A meter lands with its pipe, or it cannot find one and drops itself as an item.
	/obj/machinery/meter,
)))

/**
 * Everything built into a hull is saved except these: movable gas stock, and things that make
 * creatures or resources. Whatever a saved object holds is scrubbed on load (see clear_stock()),
 * so new fixtures need no entry here unless they invent supplies some other way.
 */
GLOBAL_LIST_INIT(outpost_checkpoint_excluded, typecacheof(list(
	/obj/machinery/portable_atmospherics,
	/obj/machinery/computer/ship_checkpoint,
	// Internal vending stock is not scrubbed by clear_stock().
	/obj/machinery/vending/security/marine/solgov,
	// Made by its turret.
	/obj/machinery/porta_turret_cover,
	// Never rebuilt: user decision, 2026-09-24.
	/obj/machinery/syndicatebomb,
	/obj/machinery/power/supermatter_crystal,
	/obj/structure/disposalholder,
	/obj/structure/spawner,
	/obj/structure/alien,
	/obj/structure/spider,
	/obj/structure/blob,
	/obj/structure/flora,
	/obj/structure/geyser,
	/obj/structure/ore_vent,
	/obj/structure/holosign,
	/obj/structure/trap,
	// Made of the spear and head it holds; clear_stock() takes those and it falls apart.
	/obj/structure/headpike,
	// Trader outpost fixture: a saved one would deal shop mechs onto a hull.
	/obj/structure/rig_bay_stand,
	// Outpost property that works a ship bay's side rooms, never a ship's fitting.
	/obj/structure/outpost_yard_droid,
)))

/**
 * Hull terrain a capture cannot rebuild. Any other turf is saved as it is, so ship features
 * such as pools, hot springs and dirt planters need no entry anywhere.
 * - Mineable rock and asteroid ground hand out ore or sand on every rebuild.
 * - Planetary atmosphere regenerates air forever wherever it is placed.
 * - Lava, chasms and open space are hazards or multi-level holes, not hull.
 */
GLOBAL_LIST_INIT(outpost_checkpoint_refused_terrain, typecacheof(list(
	/turf/closed/mineral,
	/turf/open/misc/asteroid,
	/turf/open/lava,
	/turf/open/chasm,
	/turf/open/openspace,
)))

/proc/checkpoint_refuses_terrain(turf/tile)
	if(is_type_in_typecache(tile, GLOB.outpost_checkpoint_refused_terrain))
		return TRUE
	if(isopenturf(tile))
		var/turf/open/open_tile = tile
		return open_tile.planetary_atmos
	return FALSE

/// Whether a capture keeps this object. Machinery also needs a type to rebuild as.
/proc/outpost_checkpoint_saves(obj/object)
	if(object.flags_1 & HOLOGRAM_1 || is_type_in_typecache(object, GLOB.outpost_checkpoint_excluded))
		return FALSE
	if(ismachinery(object))
		var/obj/machinery/machine = object
		return !!machine.checkpoint_type()
	return isstructure(object)

/**
 * A captured hull: its map text and rooms. Machines come back at default tier unless they are on the
 * price table (ship_save_progress.dm), and it only ever comes apart into iron (ship_save_capture.dm).
 */
/datum/ship_checkpoint
	/// The player outpost or trader outpost a construction job builds this at.
	var/obj/structure/overmap/outpost
	var/datum/weakref/source_ship
	/// Live round identity and entitlements; only the round registry owns record lifetime.
	var/datum/weakref/crew_record_ref
	var/captain_ckey
	var/ship_name
	var/saved_at
	var/tgm
	var/width
	var/height
	var/port_x
	var/port_y
	var/list/rooms = list()
	var/error
	/// The hull's class, shown wherever it is listed.
	var/class_name
	/// The crew roster as template job definitions. Null leaves the commissioned default.
	var/list/jobs
	/// machine_key() -> one list of stock part paths per priced machine standing there.
	var/list/machine_parts
	/// One R&D server's research, from ship_save_read_research(). Null with none aboard.
	var/list/research
	/// What capture_progress() saw, to tell whether it changed while the captain decided.
	var/progress_print
	/// Credits this save holds for the ship it loads as.
	var/carried_funds = 0
	/// Items standing INSIDE closets and crates, which the tile grid cannot express:
	/// list(list("x" = local_x, "y" = local_y, "items" = list(list("type" = text, "vars" = list())))).
	var/list/container_contents = list()
	/// Autosave capture: keep fixture stock state as it was, instead of letting a loaded
	/// closet or vendor restock itself on first open.
	var/preserve_fixtures = FALSE
	/// Autosave capture: log items that were skipped, so a missing object can be traced.
	var/log_skipped_items = FALSE
	/// Painted floor markings and graffiti kept for an autosave: one entry per decal, with
	/// "kind" "element" (a turf decal element) or "crayon" (a graffiti object).
	var/list/decals = list()
	/// Crew bodies kept for an autosave, one entry per player. See ship_save_players.dm.
	var/list/players = list()
	/// Non-silicon living mobs and dead bodies on the hull. See ship_save_mobs.dm.
	var/list/mobs = list()
	/// Bank account records owned by the ship and its saved crew/cards. See ship_save_accounts.dm.
	var/list/accounts = list()
	/// Air in the hull's open tiles, keyed by local coordinates. See ship_save_atmosphere.dm.
	var/list/turf_gas = list()
	/// Gas held by top-level atmos components, tanks, portable gas stock and the supermatter.
	var/list/gas_atoms = list()
	/// Shared pipeline gas, identified by a representative pipe or component.
	var/list/gas_networks = list()
	/// Prefix for the account keys generated while this snapshot is captured.
	var/account_key_prefix
	/// The source ship's account during capture, so card references identify it as the ship account.
	var/datum/bank_account/ship_account_ref

/datum/ship_checkpoint/Destroy()
	outpost = null
	source_ship = null
	crew_record_ref = null
	tgm = null
	rooms = null
	jobs = null
	machine_parts = null
	research = null
	players = null
	mobs = null
	accounts = null
	turf_gas = null
	gas_atoms = null
	gas_networks = null
	ship_account_ref = null
	return ..()

/// Ports are handled separately and cannot carry NPC types.
/datum/ship_checkpoint/proc/includes_object(obj/object)
	// Loose items are part of the hull as much as its walls: a restored ship that lost
	// everything lying on its floor is not the ship the crew left. Blood and spills are still
	// left out: they were restored onto the wrong tiles and floated in space in an early
	// attempt, so only painted markings and graffiti are kept (see capture_turf_decals()).
	if(istype(object, /obj/item))
		if(object.flags_1 & HOLOGRAM_1)
			return FALSE
		if(is_type_in_typecache(object, GLOB.outpost_checkpoint_excluded))
			return FALSE
		return TRUE
	// A running-round autosave is a continuation, not a paid hull: keep the portable gas
	// stock and the supermatter that the paid-checkpoint filter deliberately leaves out.
	if(preserve_fixtures && (istype(object, /obj/machinery/portable_atmospherics) || istype(object, /obj/machinery/power/supermatter_crystal)))
		return TRUE
	return ship_save_keeps_object(object)

/// Preserve placement and construction settings; inventories are never serialized.
/datum/ship_checkpoint/proc/atom_text(atom/object)
	var/list/properties = list()
	var/list/keys = list("dir", "color", "pixel_x", "pixel_y", "name")
	var/saved_type = object.type
	// Read the variable list once: every object.vars[...] access rebuilds it in BYOND, and a
	// hull capture touches hundreds of atoms with dozens of vars each.
	var/list/atom_vars = object.vars
	if(ismachinery(object))
		var/obj/machinery/machine = object
		saved_type = checkpoint_saved_machine_type(machine)
		if(istype(machine, /obj/machinery/power/smes))
			keys += list("input_level", "output_level")
		if(istype(machine, /obj/machinery/power))
			keys += "cable_layer"
	if(istype(object, /obj/structure/closet))
		// Closets keep their own type, so they look the same. Emergency closets are the exception:
		// they can delete or replace themselves as they initialize.
		if(istype(object, /obj/structure/closet/emcloset))
			saved_type = /obj/structure/closet/ship_emergency
		if(istype(object, /obj/structure/closet/crate))
			keys += list("lid_icon", "lid_icon_state")
		keys += list("icon", "icon_door", "base_icon_state", "enable_door_overlay", "has_opened_overlay", "has_closed_overlay", "wall_mounted", "horizontal", "locked", "req_one_access")
		// Closet stock is generated lazily on first opening. Only a stocked fixture's ever is.`r`n`t`t// An autosave keeps what the crew left, so even stocked fixtures load already emptied.
		if(preserve_fixtures || !GLOB.ship_save_stocked_fixtures[saved_type])
			properties += "contents_initialized = 1"
		if(istype(object, /obj/structure/closet/crate/secure/loot))
			// A saved freight shell never receives a fresh code-lock payout.
			properties += "spawned_loot = 1"
	if(istype(object, /obj/machinery/light))
		// Lights otherwise materialize a charged mock battery after map loading.
		properties += "start_with_cell = 0"
	if(!object.smoothing_flags)
		keys += "icon_state"
	if(isobj(object))
		keys += list("anchored", "req_access", "id_tag")
	if(istype(object, /obj/machinery/atmospherics))
		keys += list("piping_layer", "pipe_color")
	// Which side each port faces: a flipped filter or mixer, and the ports opened on a tank.
	if(istype(object, /obj/machinery/atmospherics/components/trinary))
		keys += "flipped"
	if(istype(object, /obj/machinery/atmospherics/components/tank))
		keys += "open_ports"
	if(istype(object, /obj/machinery/duct))
		keys += list("duct_layer", "duct_color", "connects")
	// Universal state sweep: every plain variable (number, text, type) that differs from the
	// type's own default is recorded. This is what makes a microwave keep "broken/open", a
	// dispenser keep its counters and a door keep its bolts, without a per-type whitelist.
	var/list/var_names = checkpoint_var_names(object)
	if(ismachinery(object) || isstructure(object))
		var/list/known_keys = list()
		for(var/existing_key in keys)
			known_keys[existing_key] = TRUE
		for(var/state_var in var_names)
			if(known_keys[state_var] || (state_var in GLOB.checkpoint_state_skip_vars))
				continue
			// A closet that was left open must not come back open: the loader would open it
			// again before the contents go back, and the next open/close would dump them.
			if(istype(object, /obj/structure/closet) && (state_var == "opened" || state_var == "density"))
				continue
			var/state_value = atom_vars[state_var]
			if(!isnum(state_value) && !istext(state_value) && !ispath(state_value))
				continue
			if(state_value == initial(atom_vars[state_var]))
				continue
			keys += state_var
	// Loose items carry their state, not just their type: a stack of 30 sheets is not a stack
	// of one, a half-empty battery must stay half-empty and an ID keeps its job.
	if(istype(object, /obj/item/stack))
		var/obj/item/stack/saved_stack = object
		keys += "amount"
		if(saved_stack.material_type)
			keys += "material_type"
	if(istype(object, /obj/item/stock_parts/power_store/cell))
		keys += "charge"
	if(istype(object, /obj/item/card/id))
		keys += list("assignment", "registered_name")
	saved_type = strip_salvage(object, saved_type, keys, properties)
	for(var/key in keys)
		var/value = atom_vars[key]
		// A rebuilt machine carries keys the plain type does not set (color, req_access,
		// id_tag). Writing null into the map text makes the reader choke on the entry, so
		// leave unset values out and let the rebuilt type's own defaults stand.
		if(isnull(value))
			continue
		// Always encode direction: an oriented source must survive a round trip.
		if(saved_type == object.type && key != "dir" && value == initial(atom_vars[key]))
			continue
		if(istext(value))
			value = ship_save_plain_text(replacetext(value, "\\", ""))
		var/encoded = tgm_encode(value)
		if(encoded)
			properties += "[key] = [encoded]"
	return "[saved_type]{\n\t[properties.Join(";\n\t")]\n\t}"

/// A captain saves their own ship.
/datum/ship_checkpoint/proc/capture(obj/structure/overmap/ship/ship, mob/living/captain)
	if(QDELETED(ship?.shuttle) || !ship.is_ship_captain(captain) || !captain.ckey)
		return "Only the ship's captain can save it."
	return capture_hull(ship, captain.ckey)

/// Capture only this port's owned tiles, including its docking tile and hull holes. The
/// caller decides who may save the ship and who owns the snapshot.
/datum/ship_checkpoint/proc/capture_hull(obj/structure/overmap/ship/ship, owner_ckey)
	var/obj/docking_port/mobile/voidcrew/port = ship?.shuttle
	if(QDELETED(port) || !owner_ckey)
		return "The source hull is no longer available."
	if(port.z_levels_above || port.z_levels_below)
		return "Only single-level ships can be saved."
	var/list/bounds = port.return_coords()
	var/min_x = min(bounds[1], bounds[3])
	var/min_y = min(bounds[2], bounds[4])
	width = abs(bounds[3] - bounds[1]) + 1
	height = abs(bounds[4] - bounds[2]) + 1
	if(max(width, height) > RESERVE_DOCK_MAX_SIZE_LONG || min(width, height) > RESERVE_DOCK_MAX_SIZE_SHORT)
		return "This hull is too large for a ship bay."
	port_x = port.x - min_x + 1
	port_y = port.y - min_y + 1
	if(preserve_fixtures)
		ship_account_ref = ship.ship_account
		capture_checkpoint_account(ship.ship_account, TRUE)
	var/list/owned_areas = hull_owned_areas(port)
	var/list/area_ids = list()
	var/list/headers = list()
	var/list/header_keys = list()
	var/list/columns = list()
	var/list/seen_pipelines = list()
	var/ports_found = 0
	for(var/local_x in 1 to width)
		var/list/column = list()
		for(var/local_y in height to 1 step -1)
			CHECK_TICK
			var/turf/tile = locate(min_x + local_x - 1, min_y + local_y - 1, port.z)
			var/area/room = get_area(tile)
			var/list/atoms = list()
			if(!(room in owned_areas))
				atoms = list("/turf/template_noop", "/area/template_noop")
				if(log_skipped_items)
					for(var/obj/outside as anything in tile)
						if(isitem(outside))
							log_game("SHIP AUTOSAVE SKIP: [outside.type] at ([local_x],[local_y]) is outside the hull's areas.")
			else
				if(checkpoint_refuses_terrain(tile))
					return "Replace the hull's [tile.name] terrain with constructed flooring before saving."
				var/room_id = area_ids[room]
				if(!room_id)
					rooms += list(list("name" = room.name, "type" = room.type, "tiles" = list()))
					room_id = length(rooms)
					area_ids[room] = room_id
				var/list/room_data = rooms[room_id]
				var/list/room_tiles = room_data["tiles"]
				room_tiles += list(list(local_x, local_y))
				for(var/obj/object in tile)
					if(istype(object, /obj/docking_port/mobile))
						if(object != port)
							return "Another mobile docking port overlaps this hull."
						ports_found++
						// Rebuild a player port, never an NPC/event-specific port subtype.
						atoms += "/obj/docking_port/mobile/voidcrew{\n\tdir = [port.dir];\n\tarea_type = [port.area_type];\n\tpreferred_direction = [port.preferred_direction];\n\tport_direction = [port.port_direction]\n\t}"
					else if(!includes_object(object))
						if(log_skipped_items && isitem(object))
							log_game("SHIP AUTOSAVE SKIP: [object.type] at ([local_x],[local_y]) was rejected by the object filter.")
					else if(includes_object(object))
						atoms += atom_text(object)
						// Anything holding items or reagents (crates, grinders, pots) keeps them.
						capture_contents_tree(object, local_x, local_y)
						capture_top_level_gas(object, local_x, local_y, seen_pipelines)
				atoms += atom_text(tile)
				atoms += "[room.type]"
				if(preserve_fixtures)
					capture_turf_gas(tile, local_x, local_y)
				if(log_skipped_items || preserve_fixtures)
					capture_turf_decals(tile, local_x, local_y)
			var/header = "(\n[atoms.Join(",\n")])\n"
			var/map_key = header_keys[header]
			if(!map_key)
				map_key = calculate_tgm_header_index(length(headers) + 1, 3)
				header_keys[header] = map_key
				headers += "\"[map_key]\" = [header]"
			column += map_key
		columns += "\n([local_x],1,1) = {\"\n[column.Join("\n")]\n\"}"
	if(ports_found != 1)
		return "The ship's mobile docking port is outside its hull."
	if(QDELETED(ship) || QDELETED(port))
		return "The source hull is no longer available."
	tgm = "//[DMM2TGM_MESSAGE]\n[headers.Join()][columns.Join()]"
	if(length(tgm) > OUTPOST_CHECKPOINT_MAX_TEXT)
		return "The hull design is too large to save."
	var/datum/parsed_map/validated = new(tgm)
	var/valid = validated.bounds?[MAP_MAXX] == width && validated.bounds?[MAP_MAXY] == height
	qdel(validated)
	if(!valid)
		return "The hull design could not be read back. No payment was taken."
	source_ship = WEAKREF(ship)
	var/datum/voidcrew_crew_record/crew = ship.get_crew_record()
	crew_record_ref = crew ? WEAKREF(crew) : null
	captain_ckey = owner_ckey
	ship_name = ship.name
	class_name = ship.source_template?.short_name
	jobs = ship.job_definitions?.Copy()
	capture_progress(port)
	capture_players(ship, owner_ckey)
	capture_hull_mobs(ship)
	ship_account_ref = null
	saved_at = world.time
	return null

/// The commissioned template supplies ship ownership without a disk-backed map.
/datum/map_template/shuttle/voidcrew/commissioned/checkpoint
	name = "Recovered Hull"
	abstract = /datum/map_template/shuttle/voidcrew/commissioned/checkpoint
	var/datum/ship_checkpoint/blueprint

/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/New(datum/ship_checkpoint/snapshot)
	..()
	blueprint = snapshot
	if(!snapshot)
		return
	name = snapshot.ship_name
	shuttle_id = "registry_[REF(snapshot)]"
	cached_map = new /datum/parsed_map(snapshot.tgm)
	width = snapshot.width
	height = snapshot.height
	port_x_offset = snapshot.port_x
	port_y_offset = snapshot.port_y
	if(length(snapshot.jobs))
		job_slots = snapshot.jobs
	if(snapshot.class_name)
		short_name = snapshot.class_name

/// Restore distinct player-built rooms before machines initialize their APC links.
/// A plain TGM load otherwise merges rooms sharing one /area type.
/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/initTemplateBounds(list/bounds)
	mark_phase("read")
	var/list/replaced_areas = list()
	for(var/list/room_data as anything in blueprint.rooms)
		var/area/room_type = room_data["type"]
		var/area/room = new room_type
		room.setup(room_data["name"])
		room.requires_power = TRUE
		for(var/list/coords as anything in room_data["tiles"])
			var/turf/tile = locate(bounds[MAP_MINX] + coords[1] - 1, bounds[MAP_MINY] + coords[2] - 1, bounds[MAP_MINZ])
			replaced_areas |= get_area(tile)
			tile.change_area(get_area(tile), room)
	for(var/area/old_room as anything in replaced_areas)
		if(!old_room.has_contained_turfs())
			qdel(old_room)
	if(spread_load)
		return init_bounds_spread(bounds)
	mark_phase("rooms")
	. = ..()
	mark_phase("init_bounds")
/// The type a holder is actually rebuilt as. A machine with a circuit board comes back as
/// the board's plain product, and a stocked emergency closet as the empty ship model, so the
/// contents tree has to look for that type, not the source subtype.
/datum/ship_checkpoint/proc/holder_saved_type(atom/holder)
	if(ismachinery(holder))
		var/obj/machinery/machine = holder
		return checkpoint_saved_machine_type(machine)
	if(istype(holder, /obj/structure/closet/emcloset))
		return /obj/structure/closet/ship_emergency
	return holder.type

/// Items and reagents held INSIDE something ? a crate, a grinder, a pot ? which the tile grid
/// cannot express. Stored as a tree per holder and put back after the map has loaded.
/datum/ship_checkpoint/proc/capture_contents_tree(atom/holder, local_x, local_y)
	var/list/node = contents_node(holder, FALSE)
	if(!node)
		return
	var/holder_type = holder_saved_type(holder)
	if(!holder_type)
		return
	node["x"] = local_x
	node["y"] = local_y
	node["type"] = "[holder_type]"
	node["vars"] = holder_state_vars(holder)
	node["authoritative"] = TRUE
	container_contents += list(node)

/// One holder and everything inside it, recursively. Null when nothing worth storing is held.
/// Variables through which machines hold an item without it being one of their contents:
/// the grinder's beaker, the fryer's basket, the griddle's tray, the analyzer's load.
GLOBAL_LIST_INIT(checkpoint_holder_vars, list("beaker", "frying", "griddled_objects", "loaded_item", "pan", "used_tray", "oven_tray", "container"))

/// Variables the universal state sweep must never write: geometry, references and display
/// plumbing that the map loader owns. Everything else that is a plain value is fair game.
GLOBAL_LIST_INIT(checkpoint_state_skip_vars, list(
	"loc", "x", "y", "z", "type", "parent_type", "contents", "vars", "tag",
	"overlays", "underlays", "vis_contents", "vis_locs", "screen_loc", "screen_x", "screen_y",
	"transform", "filters", "particles", "image", "verbs", "cursor", "client", "ckey", "key",
	"mind", "orbiters", "spawned_in", "data", "atom_storage",
	// Signal and component bookkeeping: these lists hold handlers, not cargo.
	"_datum_components", "_listen_lookup", "_signal_procs", "_status_traits",
	// Bookkeeping the map loader owns. Saving INITIALIZED_1 back into a map header makes
	// the reader treat the atom as already set up, and it never reaches its turf.
	"flags", "flags_1", "datum_flags",
))

/// Holder variables that are lists and may still be null (lazy lists) on a freshly
/// initialised holder. A reference stored in one of these must be restored as a list even
/// when the map-loaded holder has not built the list yet.
GLOBAL_LIST_INIT(checkpoint_holder_list_vars, list(
	"added_ingredients", "beakers", "component_parts", "griddled_objects", "modules", "stored_ammo",
))

/// The variable names an atom type actually has, as an assoc set, built once per type.
/// vars[name] on a name the type lacks is a runtime error, and rescanning the whole list
/// for every atom is what made a capture cost a minute of CPU.
/proc/checkpoint_var_names(atom/object)
	var/static/list/cache = list()
	var/type_key = object.type
	var/list/names = cache[type_key]
	if(!names)
		names = list()
		for(var/name in object.vars)
			names[name] = TRUE
		cache[type_key] = names
	return names

/// Adds the name of a holder variable/list that points at an already captured child.
/datum/ship_checkpoint/proc/remember_holder_ref(list/child, name, is_list_ref = FALSE)
	var/ref_key = is_list_ref ? "list_slots" : "slots"
	var/list/refs = child[ref_key]
	if(!islist(refs))
		refs = list()
		child[ref_key] = refs
	if(!(name in refs))
		refs += name

/datum/ship_checkpoint/proc/contents_node(atom/holder, include_gas = TRUE)
	var/list/children = list()
	var/list/child_by_object = list()
	for(var/atom/movable/thing as anything in holder.contents)
		if(!isobj(thing) || (thing.flags_1 & HOLOGRAM_1))
			continue
		// An object held by something else is recorded even when it holds nothing itself:
		// an empty pot, a tool with its contents taken out, a drained beaker.
		var/list/child = contents_node(thing)
		if(!child)
			child = list("reagents" = null, "items" = list())
		child["type"] = "[thing.type]"
		child["vars"] = holder_state_vars(thing)
		child["slot"] = "contents"
		child["authoritative"] = TRUE
		children += list(child)
		child_by_object[thing] = child
	// Anything an object keeps in a variable while the object itself sits inside it: the
	// grinder's beaker, the fryer's frying item, the griddle's griddled_objects, the oven's
	// used_tray, the analyzer's load, the hydroponics tray's seed, a gun's cell, a chem
	// grenade's beakers, a machine's component_parts. Every such reference is remembered on
	// the child (a child can be referenced by more than one variable), so restore can put
	// the item back and re-link every variable that pointed at it.
	if(isobj(holder))
		var/list/holder_vars = holder.vars
		var/list/holder_var_names = checkpoint_var_names(holder)
		for(var/slot in holder_var_names)
			if(slot in GLOB.checkpoint_state_skip_vars)
				continue
			var/value = holder_vars[slot]
			if(isobj(value))
				var/obj/held_object = value
				// Only what this holder actually holds: an item it merely references elsewhere
				// is not inside it and must not be duplicated into the save.
				if(held_object.loc != holder || (held_object.flags_1 & HOLOGRAM_1))
					continue
				var/list/known = child_by_object[held_object]
				if(known)
					remember_holder_ref(known, slot, FALSE)
					continue
				var/list/child = contents_node(held_object)
				if(!child)
					child = list()
				child["type"] = "[held_object.type]"
				child["vars"] = holder_state_vars(held_object)
				child["slot"] = "contents"
				child["authoritative"] = TRUE
				remember_holder_ref(child, slot, FALSE)
				children += list(child)
				child_by_object[held_object] = child
			else if(islist(value))
				var/list/held_list = value
				if(!length(held_list))
					continue
				for(var/entry_value in held_list.Copy())
					if(!isobj(entry_value))
						continue
					var/obj/entry = entry_value
					if(entry.loc != holder || (entry.flags_1 & HOLOGRAM_1))
						continue
					var/list/known = child_by_object[entry]
					if(known)
						remember_holder_ref(known, slot, TRUE)
						continue
					var/list/child = contents_node(entry)
					if(!child)
						child = list()
					child["type"] = "[entry.type]"
					child["vars"] = holder_state_vars(entry)
					child["slot"] = "contents"
					child["authoritative"] = TRUE
					remember_holder_ref(child, slot, TRUE)
					children += list(child)
					child_by_object[entry] = child
		// A stove component draws its container itself; the pot in contents also has to be
		// handed back to the component or the stove keeps drawing nothing.
		var/datum/component/stove/stove = holder.GetComponent(/datum/component/stove)
		if(stove?.container)
			var/list/pot_child = child_by_object[stove.container]
			if(pot_child)
				pot_child["stove"] = TRUE
	var/list/held_reagents = capture_reagents(holder)
	var/list/held_resources = preserve_fixtures ? checkpoint_capture_material_resources(holder) : null
	var/list/held_energy = preserve_fixtures ? capture_atom_energy(holder) : null
	// Top-level objects get their gas through gas_atoms, restored while SSair is paused.
	// Items nested in a container or a player are restored with the contents tree.
	var/list/held_gas = preserve_fixtures && include_gas ? capture_atom_gas(holder) : null
	var/card_account_key
	if(istype(holder, /obj/item/card/id))
		var/obj/item/card/id/card = holder
		card_account_key = capture_checkpoint_card_account(card)
	if(!length(children) && !length(held_reagents) && isnull(held_resources) && isnull(card_account_key) && isnull(held_energy) && isnull(held_gas))
		return null
	var/list/node = list(
		"reagents" = held_reagents,
		"items" = children,
	)
	if(!isnull(held_resources))
		node["resources"] = held_resources
	if(!isnull(held_energy))
		node["energy"] = held_energy
	if(!isnull(held_gas))
		node["gas"] = held_gas
	if(card_account_key)
		node["account"] = card_account_key
	return node

/// What a stored holder looks like: facing, offsets, and the state its type carries. Works for
/// machinery as well as items, so a grinder and a beaker go through the same path.
/datum/ship_checkpoint/proc/holder_state_vars(atom/movable/holder)
	var/list/values = list()
	values["dir"] = holder.dir
	if(holder.pixel_x)
		values["pixel_x"] = holder.pixel_x
	if(holder.pixel_y)
		values["pixel_y"] = holder.pixel_y
	if(istype(holder, /obj/item/stack))
		var/obj/item/stack/stack = holder
		values["amount"] = stack.amount
		if(stack.material_type)
			values["material_type"] = "[stack.material_type]"
	if(istype(holder, /obj/item/stock_parts/power_store))
		var/obj/item/stock_parts/power_store/store = holder
		values["charge"] = store.charge
	if(istype(holder, /obj/item/card/id))
		var/obj/item/card/id/card = holder
		values["assignment"] = card.assignment
		values["registered_name"] = card.registered_name
	return values

/// The contents of a reagent datum, or null: list(list("type" = text, "volume" = number)).
/datum/ship_checkpoint/proc/capture_reagents(atom/holder)
	var/datum/reagents/buffer = holder.reagents
	if(!istype(buffer) || !length(buffer.reagent_list))
		return null
	var/list/out = list()
	for(var/datum/reagent/reagent as anything in buffer.reagent_list)
		if(!reagent || !reagent.volume)
			continue
		out += list(list("type" = "[reagent.type]", "volume" = reagent.volume))
	return length(out) ? out : null

/// Finds the object a stored node belongs to: the first atom of that type standing on the tile.
/datum/ship_checkpoint/proc/find_contents_holder(turf/tile, type_text)
	var/holder_type = text2path(type_text)
	if(!ispath(holder_type))
		return null
	for(var/atom/thing as anything in tile)
		if(istype(thing, holder_type))
			return thing
	return null

/// Puts the stored contents back, once the loaded map's turfs and machines exist.
/// Puts the stored contents back, using the loaded port's own bounds. Called from
/// finish_loaded_copy(), which runs right after the map has been loaded.
/datum/ship_checkpoint/proc/restore_container_contents_for(obj/docking_port/mobile/voidcrew/port)
	if(!port)
		return
	if(!islist(container_contents))
		container_contents = list()
	var/list/coords = port.return_coords()
	if(!islist(coords) || length(coords) < 4)
		log_game("SHIP RESTORE: no usable bounds, [length(container_contents)] node(s) skipped.")
		return
	var/min_x = min(coords[1], coords[3])
	var/min_y = min(coords[2], coords[4])
	// Anything the hull stocked itself on load (a quartermaster's card, a full belt, a stocked
	// box) and that the save does not mention must not survive: the save is authoritative, so
	// a container with no saved node was empty when captured. The sweep runs before the saved
	// contents go in, and never touches anything a mob is wearing or holding.
	var/swept = 0
	for(var/turf/scan as anything in port.return_turfs())
		if(!(get_area(scan) in port.shuttle_areas))
			continue
		for(var/atom/movable/thing as anything in scan.get_all_contents())
			if(QDELETED(thing) || !holder_is_clearable(thing))
				continue
			var/atom/ancestor = thing.loc
			var/inside_mob = FALSE
			while(ancestor && !isturf(ancestor))
				if(ismob(ancestor))
					inside_mob = TRUE
					break
				ancestor = ancestor.loc
			if(inside_mob)
				continue
			clear_holder_contents(thing)
			swept++
	var/placed = 0
	var/missing = 0
	var/restored_items = 0
	for(var/list/node as anything in container_contents)
		var/turf/tile = locate(min_x + node["x"] - 1, min_y + node["y"] - 1, port.z)
		if(!tile)
			missing++
			continue
		var/atom/holder = find_contents_holder(tile, node["type"])
		if(!holder)
			missing++
			continue
		placed++
		restored_items += restore_node_into(holder, node)
	var/repainted = 0
	for(var/list/decal as anything in decals)
		var/turf/painted_turf = locate(min_x + decal["x"] - 1, min_y + decal["y"] - 1, port.z)
		if(!painted_turf)
			continue
		switch(decal["kind"])
			if("element")
				if(restore_element_decal(painted_turf, decal))
					repainted++
			if("crayon")
				if(restore_crayon_decal(painted_turf, decal))
					repainted++
	var/mobs_restored = restore_hull_mobs(port, min_x, min_y)
	log_game("SHIP RESTORE: [length(container_contents)] node(s): holders found [placed], missing [missing], items put back [restored_items], containers swept [swept], decals repainted [repainted]/[length(decals)], mobs restored [mobs_restored]/[length(mobs)].")

/// The deferred restore finished (or failed); let a waiting autosave launch spawn the player.
/datum/ship_checkpoint/proc/finish_deferred_restore(obj/docking_port/mobile/voidcrew/port)
	restore_container_contents_for(port)
	if(!QDELETED(port))
		port.contents_restore_pending = FALSE

/// Records the floor markings painted on this turf and any graffiti standing on it.
/// Floor markings are elements on the turf, not objects in its contents, so the ordinary
/// object sweep never sees them. Only the decal painter's set is kept: blood and spills are
/// deliberately left out until they can be placed back reliably.
/datum/ship_checkpoint/proc/capture_turf_decals(turf/tile, local_x, local_y)
	var/list/applied = list()
	SEND_SIGNAL(tile, COMSIG_ATOM_GET_DECALS, applied)
	for(var/datum/element/decal/decal as anything in applied)
		if(QDELETED(decal) || !decal.pic)
			continue
		if("[decal.pic.icon]" != "icons/turf/decals.dmi")
			continue
		var/list/entry = list(
			"x" = local_x,
			"y" = local_y,
			"kind" = "element",
			"icon_state" = "[decal.base_icon_state]",
			"dir" = decal.pic.dir,
			"alpha" = decal.pic.alpha,
			"plane" = decal.pic.plane,
			"layer" = decal.pic.layer,
		)
		if(decal.pic.color)
			entry["color"] = "[decal.pic.color]"
		if(decal.description)
			entry["desc"] = "[decal.description]"
		decals += list(entry)
	for(var/atom/thing as anything in tile)
		if(!istype(thing, /obj/effect/decal/cleanable/crayon))
			continue
		var/obj/effect/decal/cleanable/crayon/graffiti = thing
		if(QDELETED(graffiti))
			continue
		var/list/entry = list(
			"x" = local_x,
			"y" = local_y,
			"kind" = "crayon",
			"type" = "[graffiti.type]",
			"icon_state" = "[graffiti.icon_state]",
			"dir" = graffiti.dir,
			"pixel_x" = graffiti.pixel_x,
			"pixel_y" = graffiti.pixel_y,
			"paint_colour" = "[graffiti.paint_colour]",
			"rotation" = graffiti.rotation,
			"name" = "[graffiti.name]",
		)
		if(graffiti.color)
			entry["color"] = "[graffiti.color]"
		if(graffiti.desc)
			entry["desc"] = "[graffiti.desc]"
		decals += list(entry)

/// Puts one painted floor marking back. A mapping decal already on the tile is not doubled:
/// the map loader restores mapped markings, and only crew-applied ones are missing.
/datum/ship_checkpoint/proc/restore_element_decal(turf/tile, list/decal)
	var/icon_state = decal["icon_state"]
	if(!istext(icon_state) || !length(icon_state))
		return FALSE
	var/list/existing = list()
	SEND_SIGNAL(tile, COMSIG_ATOM_GET_DECALS, existing)
	for(var/datum/element/decal/present as anything in existing)
		if(!present.pic || ("[present.pic.icon]" != "icons/turf/decals.dmi"))
			continue
		if(present.base_icon_state != icon_state || present.pic.dir != decal["dir"] || present.pic.alpha != decal["alpha"])
			continue
		if("[present.pic.color]" == "[decal["color"]]")
			return FALSE
	tile.AddElement(/datum/element/decal, \
		_icon = 'icons/turf/decals.dmi', \
		_icon_state = icon_state, \
		_dir = decal["dir"], \
		_plane = decal["plane"], \
		_layer = decal["layer"], \
		_alpha = decal["alpha"], \
		_color = decal["color"], \
		_cleanable = FALSE, \
		_description = decal["desc"])
	return TRUE

/// Puts one piece of graffiti back. The crayon decal is an object, so its own type is
/// instantiated and the appearance it was saved with is reapplied.
/datum/ship_checkpoint/proc/restore_crayon_decal(turf/tile, list/decal)
	var/decal_type = text2path("[decal["type"]]")
	if(!ispath(decal_type, /obj/effect/decal/cleanable/crayon))
		return FALSE
	var/obj/effect/decal/cleanable/crayon/fresh = new decal_type(tile)
	if(istext(decal["icon_state"]))
		fresh.icon_state = decal["icon_state"]
	if(isnum(decal["dir"]))
		fresh.dir = decal["dir"]
	if(isnum(decal["pixel_x"]))
		fresh.pixel_x = decal["pixel_x"]
	if(isnum(decal["pixel_y"]))
		fresh.pixel_y = decal["pixel_y"]
	if(istext(decal["name"]))
		fresh.name = decal["name"]
	if(istext(decal["desc"]))
		fresh.desc = decal["desc"]
	if(istext(decal["paint_colour"]))
		fresh.paint_colour = decal["paint_colour"]
	if(isnum(decal["rotation"]))
		fresh.rotation = decal["rotation"]
	if(istext(decal["color"]))
		fresh.color = decal["color"]
	fresh.update_appearance(UPDATE_ICON_STATE|UPDATE_OVERLAYS)
	return TRUE

/// Puts one stored node back into its holder and recurses. Returns how many items it placed.
/// Empties a holder before its saved contents go back in. The save is authoritative: whatever
/// the map or a stock routine generated inside it (donuts, medals, machine parts) is either in
/// the save or was taken out by the crew, so leaving it yields duplicates.
/datum/ship_checkpoint/proc/clear_holder_contents(atom/holder)
	// The stove draws its own pot; drop it through the component so nothing dangles.
	var/datum/component/stove/stove = holder.GetComponent(/datum/component/stove)
	if(stove?.container)
		stove.remove_container()
		QDEL_NULL(stove.container)
	var/list/removed = list()
	for(var/atom/movable/old as anything in holder.contents)
		if(ismob(old))
			continue
		// A machine's own board, stock parts and radio are its structure, not cargo. Deleting
		// them leaves the machine dark and, for some types, tears the machine itself down.
		if(ismachinery(holder) && isitem(old) && checkpoint_is_machine_fitting(old))
			continue
		removed += old
	for(var/atom/movable/old as anything in removed)
		qdel(old)
	// Slot lists the save owns are emptied too.
	for(var/slot in GLOB.checkpoint_holder_vars)
		if(!(slot in holder.vars))
			continue
		var/value = holder.vars[slot]
		if(istype(value, /obj/item))
			qdel(value)
			holder.vars[slot] = null
		else if(islist(value))
			var/list/as_list = value
			as_list.Cut()
	// Every other variable that pointed at something just removed must not keep a deleted
	// reference; restore re-links variables from each child's remembered slots.
	if(length(removed))
		var/list/holder_vars = holder.vars
		for(var/name in checkpoint_var_names(holder))
			if(name in GLOB.checkpoint_state_skip_vars || (name in GLOB.checkpoint_holder_vars))
				continue
			var/value = holder_vars[name]
			if(isobj(value))
				if(value in removed)
					holder_vars[name] = null
			else if(islist(value))
				var/list/as_list = value
				for(var/entry in as_list.Copy())
					if(isobj(entry) && (entry in removed))
						as_list -= entry
	// Older saves stored a closet that was left open as opened = 1; load it closed so the
	// contents restored afterwards do not spill when someone toggles it.
	if(istype(holder, /obj/structure/closet))
		var/obj/structure/closet/closet = holder
		if(closet.opened)
			closet.opened = FALSE
			closet.set_density(TRUE)
			closet.update_appearance()

/// Only cargo containers may be wiped before their saved contents go back. A general machine
/// holds structural parts (SMES cells, terminals, chassis) that the tree does not describe, and
/// clearing those deletes the ship out from under itself.
/datum/ship_checkpoint/proc/holder_is_clearable(atom/holder)
	if(istype(holder, /obj/structure/closet))
		return TRUE
	if(istype(holder, /obj/item/storage))
		return TRUE
	if(istype(holder, /obj/machinery/oven))
		return TRUE
	if(istype(holder, /obj/machinery/microwave))
		return TRUE
	// Creates suits, helmets, masks and MOD suits in Initialize; a saved unit that was
	// emptied must not get a fresh loadout for free.
	if(istype(holder, /obj/machinery/suit_storage_unit))
		return TRUE
	// A MOD control unit gets its atom_storage from the storage module it is wearing. Clearing
	// it would delete the installed modules and core, which the save tree can only put back as
	// unlinked items; keep the unit's own loadout and relink against it instead.
	if(istype(holder, /obj/item/mod/control))
		return FALSE
	return !!holder.atom_storage

/// Older saves carry the contents tree but not the variable/list names that pointed at
/// those contents. Reconnect the well-known holder variables from what is inside, so an
/// already-saved hull also comes back with its pot, seed, loaded analyzer item and firing pin.
/proc/restore_missing_holder_links(atom/holder)
	if(istype(holder, /obj/machinery/oven))
		var/obj/machinery/oven/oven = holder
		if(!oven.used_tray)
			for(var/atom/movable/oven_thing as anything in holder.contents)
				if(!istype(oven_thing, /obj/item/plate/oven_tray))
					continue
				var/obj/item/plate/oven_tray/oven_tray = oven_thing
				oven.add_tray_to_oven(oven_tray)
				break
		var/datum/component/stove/stove = holder.GetComponent(/datum/component/stove)
		if(stove && !stove.container)
			for(var/atom/movable/pot_thing as anything in holder.contents)
				if(!istype(pot_thing, /obj/item/reagent_containers))
					continue
				var/obj/item/pot_item = pot_thing
				stove.add_container(pot_item)
				break
	if(istype(holder, /obj/machinery/griddle))
		var/obj/machinery/griddle/griddle = holder
		for(var/atom/movable/griddle_thing as anything in holder.contents)
			if(!isitem(griddle_thing))
				continue
			var/obj/item/griddle_item = griddle_thing
			if(checkpoint_is_machine_fitting(griddle_item))
				continue
			if(!(griddle_item in griddle.griddled_objects))
				griddle.AddToGrill(griddle_item)
	if(istype(holder, /obj/machinery/deepfryer))
		var/obj/machinery/deepfryer/fryer = holder
		if(!fryer.frying)
			for(var/atom/movable/fryer_thing as anything in holder.contents)
				if(!isitem(fryer_thing))
					continue
				var/obj/item/fryer_item = fryer_thing
				if(checkpoint_is_machine_fitting(fryer_item))
					continue
				fryer.frying = fryer_item
				break
	if(istype(holder, /obj/machinery/hydroponics))
		var/obj/machinery/hydroponics/tray = holder
		if(!tray.myseed)
			for(var/atom/movable/seed_thing as anything in holder.contents)
				if(!istype(seed_thing, /obj/item/seeds))
					continue
				var/obj/item/seeds/seed = seed_thing
				tray.myseed = seed
				tray.update_appearance()
				break
	if(istype(holder, /obj/machinery/rnd/destructive_analyzer))
		var/obj/machinery/rnd/destructive_analyzer/analyzer = holder
		if(!analyzer.loaded_item)
			for(var/atom/movable/analyzer_thing as anything in holder.contents)
				if(!isitem(analyzer_thing))
					continue
				var/obj/item/analyzer_item = analyzer_thing
				if(checkpoint_is_machine_fitting(analyzer_item))
					continue
				analyzer.loaded_item = analyzer_item
				break
	if(istype(holder, /obj/item/grenade/chem_grenade))
		var/obj/item/grenade/chem_grenade/grenade = holder
		if(!length(grenade.beakers))
			for(var/atom/movable/grenade_thing as anything in holder.contents)
				if(!istype(grenade_thing, /obj/item/reagent_containers))
					continue
				var/obj/item/beaker_item = grenade_thing
				grenade.beakers += beaker_item
	if(istype(holder, /obj/item/gun))
		var/obj/item/gun/gun = holder
		var/obj/item/firing_pin/pin = gun.pin
		if(!istype(pin) || QDELETED(pin))
			pin = locate(/obj/item/firing_pin) in holder.contents
			if(pin)
				pin.gun_insert(new_gun = gun)
		else if(pin.gun != gun)
			pin.gun = gun
		if(istype(gun, /obj/item/gun/energy))
			var/obj/item/gun/energy/energy_gun = gun
			if(!istype(energy_gun.cell) || QDELETED(energy_gun.cell))
				var/obj/item/stock_parts/power_store/cell = locate(/obj/item/stock_parts/power_store) in holder.contents
				if(cell)
					energy_gun.cell = cell
		if(istype(gun, /obj/item/gun/ballistic))
			var/obj/item/gun/ballistic/ballistic_gun = gun
			var/obj/item/ammo_box/magazine/magazine = ballistic_gun.magazine
			if(!istype(magazine) || QDELETED(magazine))
				magazine = locate(/obj/item/ammo_box/magazine) in holder.contents
				if(magazine)
					ballistic_gun.magazine = magazine
	if(istype(holder, /obj/machinery/suit_storage_unit))
		var/obj/machinery/suit_storage_unit/unit = holder
		for(var/atom/movable/suit_thing as anything in holder.contents)
			if(!isitem(suit_thing))
				continue
			var/obj/item/suit_item = suit_thing
			if(checkpoint_is_machine_fitting(suit_item))
				continue
			if(istype(suit_item, /obj/item/clothing/suit/space) && !unit.suit)
				var/obj/item/clothing/suit/space/suit = suit_item
				unit.suit = suit
			else if(istype(suit_item, /obj/item/clothing/head/helmet/space) && !unit.helmet)
				var/obj/item/clothing/head/helmet/space/helmet = suit_item
				unit.helmet = helmet
			else if(istype(suit_item, /obj/item/clothing/mask) && !unit.mask)
				var/obj/item/clothing/mask/mask = suit_item
				unit.mask = mask
			else if(istype(suit_item, /obj/item/mod/control) && !unit.mod)
				var/obj/item/mod/control/mod_item = suit_item
				unit.mod = mod_item
			else if(!unit.storage)
				var/obj/item/storage_item = suit_item
				unit.storage = storage_item
	if(istype(holder, /obj/item/mod/control))
		var/obj/item/mod/control/mod = holder
		for(var/atom/movable/module_thing as anything in holder.contents)
			if(!isitem(module_thing))
				continue
			var/obj/item/module_item = module_thing
			if(istype(module_item, /obj/item/mod/module))
				var/obj/item/mod/module/module = module_item
				if(!module.mod)
					module.mod = mod
				if(!(module in mod.modules))
					mod.modules += module
			else if(istype(module_item, /obj/item/mod/core))
				var/obj/item/mod/core/core = module_item
				if(!mod.core)
					mod.core = core

/datum/ship_checkpoint/proc/restore_node_into(atom/holder, list/node)
	var/static/restore_log_lines = 0
	var/restored = 0
	var/obj/machinery/oven/oven_holder = istype(holder, /obj/machinery/oven) ? holder : null
	var/obj/machinery/griddle/griddle_holder = istype(holder, /obj/machinery/griddle) ? holder : null
	checkpoint_restore_card_account(holder, node)
	if(islist(node["gas"]))
		restore_atom_gas(holder, node["gas"])
	if(islist(node["energy"]))
		restore_atom_energy(holder, node["energy"])
	if(node["authoritative"] && holder_is_clearable(holder))
		clear_holder_contents(holder)
	var/list/reagent_data = node["reagents"]
	if(islist(reagent_data) && holder.reagents)
		holder.reagents.clear_reagents()
		for(var/list/entry as anything in reagent_data)
			var/reagent_type = text2path("[entry["type"]]")
			var/volume = entry["volume"]
			if(ispath(reagent_type, /datum/reagent) && isnum(volume) && volume > 0)
				holder.reagents.add_reagent(reagent_type, volume)
	if(islist(node["resources"]))
		checkpoint_restore_material_resources(holder, node["resources"])
	var/list/children = node["items"]
	if(!islist(children))
		return restored
	for(var/list/child as anything in children)
		var/child_text = child["type"]
		var/child_type = istext(child_text) ? text2path(child_text) : null
		if(!ispath(child_type, /obj/item))
			continue
		restored++
		// Machines spawn an empty container of their own on load (the range makes a pot, the
		// grinder makes a beaker). Reuse that one instead of stacking a second, or the crew
		// sees the fresh empty copy and thinks nothing was restored.
		var/obj/item/item
		// The stove keeps its pot in the component and draws that one, not contents[1].
		var/datum/component/stove/stove = holder.GetComponent(/datum/component/stove)
		if(stove?.container && stove.container.type == child_type && !length(stove.container.contents) && !(stove.container.reagents && length(stove.container.reagents.reagent_list)))
			item = stove.container
		if(!item)
			for(var/obj/existing as anything in holder.contents)
				if(existing.type != child_type)
					continue
				// A map-initialised item can already own built-in contents (a gun's magazine
				// or chambered round, a MOD's modules and core, a module's device) and be
				// linked by Initialize(); reuse it rather than making an unlinked copy.
				if(length(existing.contents) && !isitem(holder))
					continue
				if(existing.reagents && length(existing.reagents.reagent_list))
					continue
				item = existing
				break
		if(!item)
			item = new child_type(holder)
		var/list/values = child["vars"]
		if(islist(values))
			for(var/key in values)
				if(!(key in item.vars))
					continue
				var/value = values[key]
				if(key == "material_type" && istext(value))
					value = text2path(value)
				item.vars[key] = value
		// Back into the same place it was held: through the atom's own storage when it has one
		// (pots, boxes, trays), or its own contents. The variables and lists that pointed at the
		// item are re-linked afterwards, whatever the item is.
		var/list/refs = list()
		var/list/list_refs = list()
		if(islist(child["slots"]))
			refs = child["slots"].Copy()
		if(islist(child["list_slots"]))
			list_refs = child["list_slots"].Copy()
		// Lists that were not marked by a newer save are still known by name.
		for(var/ref_name in refs.Copy())
			if(istext(ref_name) && (ref_name in GLOB.checkpoint_holder_list_vars))
				refs -= ref_name
				if(!(ref_name in list_refs))
					list_refs += ref_name
		var/slot = child["slot"]
		if(istext(slot) && slot != "contents" && !(slot in refs) && !(slot in list_refs))
			refs += slot
		var/placed = FALSE
		var/datum/storage/holder_storage = holder.atom_storage
		// A MOD's atom_storage belongs to its storage module and holds wearer cargo, not
		// the modules and core that are installed in the control unit itself.
		if(holder_storage && !istype(holder, /obj/item/mod/control))
			placed = holder_storage.attempt_insert(item, null, TRUE)
		if(!placed || ismachinery(holder))
			if(restore_log_lines < 120)
				restore_log_lines++
				log_game("SHIP RESTORE PLACE: [item.type] -> [holder.type] slot=[slot] storage=[holder_storage ? (placed ? "ok" : "refused") : "none"].")
		if(!placed)
			item.forceMove(holder)
		for(var/ref in refs)
			if(!istext(ref) || (ref in GLOB.checkpoint_state_skip_vars) || !(ref in holder.vars))
				continue
			if(oven_holder && ref == "used_tray")
				oven_holder.add_tray_to_oven(item)
				continue
			if(griddle_holder && ref == "griddled_objects")
				griddle_holder.AddToGrill(item)
				continue
			var/current = holder.vars[ref]
			if(islist(current))
				if(!(item in current))
					current += item
			else
				holder.vars[ref] = item
		for(var/ref in list_refs)
			if(!istext(ref) || (ref in GLOB.checkpoint_state_skip_vars) || !(ref in holder.vars))
				continue
			if(griddle_holder && ref == "griddled_objects")
				griddle_holder.AddToGrill(item)
				continue
			var/list/current_list = holder.vars[ref]
			if(!islist(current_list))
				current_list = list()
				holder.vars[ref] = current_list
			if(!(item in current_list))
				current_list += item
		if(child["stove"] && stove && !stove.container)
			stove.add_container(item)
		restored += restore_node_into(item, child)
	restore_missing_holder_links(holder)
	return restored


