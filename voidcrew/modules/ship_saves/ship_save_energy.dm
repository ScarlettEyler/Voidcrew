/**
 * Stored energy for the ship autosave.
 *
 * Most machine state is already covered by the plain-variable sweep, which keeps a
 * SMES's cached charge and a supermatter's internal_energy. What that sweep cannot see are
 * the physical power_store items: APC cells, SMES cells, machine part cells and loose
 * batteries. Their charge is captured here, including a fully empty cell, because a fresh
 * power_store initializes full and would otherwise come back charged.
 */

/// Save charge as text: large cell charges must not be rounded to the six significant
/// digits a plain JSON number carries.
/proc/checkpoint_power_store_charge_text(value)
	return isnum(value) ? num2text(value, 16) : null

/proc/checkpoint_power_store_charge_value(value)
	if(isnum(value))
		return value
	if(istext(value))
		return text2num(value)
	return null

/// Power-store objects held by a machine through component_parts or a direct cell var,
/// plus the charge of a power_store object itself.
/datum/ship_checkpoint/proc/capture_atom_energy(atom/holder)
	if(!preserve_fixtures || QDELETED(holder))
		return null
	var/list/data = list()
	if(istype(holder, /obj/item/stock_parts/power_store))
		var/obj/item/stock_parts/power_store/store = holder
		data["charge"] = checkpoint_power_store_charge_text(store.charge)
	var/list/cells = list()
	if(ismachinery(holder))
		var/obj/machinery/machine = holder
		if(islist(machine.component_parts))
			for(var/index in 1 to length(machine.component_parts))
				var/part = machine.component_parts[index]
				if(!istype(part, /obj/item/stock_parts/power_store))
					continue
				var/obj/item/stock_parts/power_store/store_part = part
				cells += list(list(
					"where" = "component_parts",
					"index" = index,
					"type" = "[store_part.type]",
					"charge" = checkpoint_power_store_charge_text(store_part.charge),
				))
	// Both the var list and a by-name lookup are expensive per atom, and most atoms hold no
	// cell at all, so the names are checked against the cached per-type set first.
	var/list/holder_var_names = checkpoint_var_names(holder)
	var/list/cell_vars = list()
	for(var/var_name in list("cell", "battery", "internal_cell", "power_cell"))
		if(holder_var_names[var_name])
			cell_vars += var_name
	if(length(cell_vars))
		var/list/holder_vars = holder.vars
		for(var/var_name in cell_vars)
			var/direct = holder_vars[var_name]
			if(!istype(direct, /obj/item/stock_parts/power_store))
				continue
			var/obj/item/stock_parts/power_store/store_direct = direct
			cells += list(list(
				"where" = var_name,
				"type" = "[store_direct.type]",
				"charge" = checkpoint_power_store_charge_text(store_direct.charge),
			))
	if(length(cells))
		data["cells"] = cells
	return length(data) ? data : null

/// A power_store type from a record, or null for a missing/removed type.
/proc/checkpoint_power_store_type(text)
	var/type_path = text2path("[text]")
	return ispath(type_path, /obj/item/stock_parts/power_store) ? type_path : null

/// Puts stored charge back. A missing direct cell is created; an existing cell of the
/// wrong type is replaced only when the saved type is a valid power_store.
/proc/restore_atom_energy(atom/holder, list/data)
	if(QDELETED(holder) || !islist(data))
		return
	if(istype(holder, /obj/item/stock_parts/power_store) && !isnull(data["charge"]))
		var/obj/item/stock_parts/power_store/store = holder
		var/charge = checkpoint_power_store_charge_value(data["charge"])
		if(isnum(charge))
			store.charge = charge
	var/list/cells = data["cells"]
	if(islist(cells))
		for(var/list/entry as anything in cells)
			if(!islist(entry))
				continue
			var/index = entry["index"]
			var/where = entry["where"]
			var/charge = checkpoint_power_store_charge_value(entry["charge"])
			var/saved_type = checkpoint_power_store_type(entry["type"])
			if(!isnum(charge))
				continue
			if(where == "component_parts")
				if(!ismachinery(holder))
					continue
				var/obj/machinery/machine = holder
				if(!isnum(index) || !islist(machine.component_parts))
					continue
				if(index < 1 || index > length(machine.component_parts))
					continue
				var/part = machine.component_parts[index]
				if(!istype(part, /obj/item/stock_parts/power_store))
					continue
				var/obj/item/stock_parts/power_store/store = part
				if(saved_type && store.type != saved_type)
					continue
				store.charge = charge
				continue
			if(!istext(where) || !(where in checkpoint_var_names(holder)))
				continue
			var/existing = holder.vars[where]
			var/obj/item/stock_parts/power_store/store_existing
			if(istype(existing, /obj/item/stock_parts/power_store))
				store_existing = existing
			if(saved_type && (!store_existing || store_existing.type != saved_type))
				if(store_existing)
					qdel(store_existing)
				existing = new saved_type(holder)
				holder.vars[where] = existing
				if(istype(existing, /obj/item/stock_parts/power_store))
					store_existing = existing
			if(store_existing)
				store_existing.charge = charge
