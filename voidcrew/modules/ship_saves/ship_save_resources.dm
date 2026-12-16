/**
 * Material storage inside a machine or item.
 *
 * Machines keep their material stock in a /datum/component/material_container rather than
 * in contents: ore silos, ore redemption machines, lathes, recyclers and even a few items.
 * The tile tree cannot see that datum, so each holder records the component's material list
 * beside its items and reagents. A machine wired to an ore silo on the same hull records the
 * link instead; the silo itself carries the active stock.
 */

/// Material state for a holder: either its local material container or its hull silo link.
/// Null when the holder neither has a local material container nor is linked to a silo on
/// the ship. An empty local list is still returned: it means "this container was empty",
/// which must clear any stock a loaded map or a fresh machine would otherwise put in it.
/proc/checkpoint_capture_material_resources(atom/holder)
	var/datum/component/remote_materials/remote = holder.GetComponent(/datum/component/remote_materials)
	if(remote?.silo)
		var/turf/holder_turf = get_turf(holder)
		var/turf/silo_turf = get_turf(remote.silo)
		if(holder_turf && silo_turf && holder_turf.z == silo_turf.z && istype(silo_turf.loc, /area/shuttle))
			return list("silo" = list(
				"dx" = silo_turf.x - holder_turf.x,
				"dy" = silo_turf.y - holder_turf.y,
			))
		// A link to an outpost silo is not part of the hull and must not be copied.
		return null
	var/datum/component/material_container/container = holder.GetComponent(/datum/component/material_container)
	if(!container)
		return null
	var/list/materials = list()
	for(var/datum/material/material_ref as anything in container.materials)
		var/amount = container.materials[material_ref]
		if(!isnum(amount) || amount <= 0)
			continue
		materials += list(list("material" = "[material_ref.id]", "amount" = amount))
	return list("materials" = materials)

/// Puts a captured material list back into a holder, or restores its link to the saved hull
/// silo. If the holder was using a local material container and the rebuilt remote_materials
/// component picked a silo instead, switch it back to local storage before restoring amounts.
/proc/checkpoint_restore_material_resources(atom/holder, list/resources)
	if(!islist(resources))
		return
	var/list/silo_data = resources["silo"]
	if(islist(silo_data))
		var/turf/holder_turf = get_turf(holder)
		var/datum/component/remote_materials/remote = holder.GetComponent(/datum/component/remote_materials)
		if(!holder_turf || !remote || !isnum(silo_data["dx"]) || !isnum(silo_data["dy"]))
			return
		var/turf/silo_turf = locate(holder_turf.x + silo_data["dx"], holder_turf.y + silo_data["dy"], holder_turf.z)
		if(!silo_turf || !istype(silo_turf.loc, /area/shuttle))
			return
		var/obj/machinery/ore_silo/silo = locate(/obj/machinery/ore_silo) in silo_turf
		if(!silo)
			return
		if(remote.silo != silo)
			if(remote.silo)
				remote.disconnect()
			if(!remote.silo)
				silo.connect_receptacle(remote, holder)
		return
	var/list/materials = resources["materials"]
	if(!islist(materials))
		return
	var/datum/component/material_container/container = holder.GetComponent(/datum/component/material_container)
	if(!container)
		var/datum/component/remote_materials/remote = holder.GetComponent(/datum/component/remote_materials)
		if(!remote)
			return
		if(remote.silo)
			remote.disconnect()
		if(!remote.mat_container && remote.allow_standalone)
			remote._MakeLocal()
		container = holder.GetComponent(/datum/component/material_container)
		if(!container)
			return
	container.materials.Cut()
	for(var/list/entry as anything in materials)
		if(!islist(entry))
			continue
		var/material_id = entry["material"]
		var/amount = entry["amount"]
		if(!istext(material_id) || !isnum(amount) || amount <= 0)
			continue
		// Non-bespoke materials key the list by their type path, bespoke ones by a text id.
		var/material_path = text2path(material_id)
		var/datum/material/material_datum
		if(ispath(material_path, /datum/material))
			material_datum = GET_MATERIAL_REF(material_path)
		else
			material_datum = GET_MATERIAL_REF(material_id)
		if(!material_datum)
			continue
		container.materials[material_datum] = amount
