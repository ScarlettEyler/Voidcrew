// Optional exhaustive sweep over every /obj/machinery subtype.
//
// Compile with -DSHIP_SAVE_ALL_MACHINES to include and run this test. It is
// deliberately off by default: it creates and deletes well over a thousand
// machines, many of which have nothing to do with ship saves.
//
// For each machine that owns a material_container, it fills the container,
// captures the resource state, empties it, restores the state and checks the
// amount came back. This is the completeness check for the hand-picked
// material-machine list in voidcrew_ship_saves_resources.dm.

#ifdef SHIP_SAVE_ALL_MACHINES

/datum/unit_test/voidcrew_ship_saves_all_machines

/datum/unit_test/voidcrew_ship_saves_all_machines/Run()
	var/turf/spawn_at = run_loc_floor_bottom_left
	var/list/cached_contents = spawn_at.contents.Copy()
	var/list/material_types = list()
	var/list/failures = list()
	var/checked = 0

	GLOB.running_create_and_destroy = TRUE
	for(var/machine_path in typesof(/obj/machinery) - uncreatables)
		checked++
		var/obj/machinery/machine = new machine_path(spawn_at)
		if(!QDELETED(machine))
			var/datum/component/material_container/container = machine.GetComponent(/datum/component/material_container)
			if(container)
				material_types += machine_path
				container.materials.Cut()
				var/datum/material/material = /datum/material/iron
				var/amount = 137
				container.insert_amount_mat(amount, material)
				if(container.get_material_amount(material) != amount)
					failures += "[machine_path] did not accept the test iron"
				else
					var/list/resources = checkpoint_capture_material_resources(machine)
					if(!islist(resources) || !islist(resources["materials"]) || !length(resources["materials"]))
						failures += "[machine_path] did not capture its material state"
					else
						container.materials.Cut()
						checkpoint_restore_material_resources(machine, resources)
						if(container.get_material_amount(material) != amount)
							failures += "[machine_path] did not restore its material state"
			qdel(machine, force = TRUE)
			machine = null
		for(var/atom/created as anything in spawn_at.contents - cached_contents)
			qdel(created, force = TRUE)
		CHECK_TICK
	GLOB.running_create_and_destroy = FALSE

	log_world("SHIP SAVE ALL MACHINES: checked [checked] type(s), [length(material_types)] with material storage.")
	for(var/failure in failures)
		TEST_FAIL(failure)
	TEST_ASSERT(length(material_types) >= 18, "The sweep found fewer material machines than expected")
	TEST_ASSERT(!length(failures), "Some material machines failed the resource round trip")

#endif
