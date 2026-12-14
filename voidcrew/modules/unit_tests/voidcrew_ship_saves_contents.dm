// Integration test for the ship autosave contents: loose items, reagents, storage
// contents and machine contents must survive capture -> encode -> decode -> load.
// The decal half is here too: painted floor markings are elements on the turf, not
// objects in its contents.

/obj/item/reagent_containers/cup/beaker/checkpoint_test/loose
	name = "loose checkpoint beaker"

/obj/item/reagent_containers/cup/beaker/checkpoint_test/inner
	name = "stored checkpoint beaker"

/obj/item/wrench/checkpoint_test/loose
	name = "loose checkpoint wrench"

/obj/item/wrench/checkpoint_test/inner
	name = "stored checkpoint wrench"

/obj/structure/closet/crate/checkpoint_test
	name = "checkpoint test crate"

/obj/machinery/microwave/checkpoint_test
	name = "checkpoint test microwave"

/obj/machinery/reagentgrinder/checkpoint_test
	name = "checkpoint test grinder"

/obj/item/food/breadslice/checkpoint_test
	name = "checkpoint test bread"

/datum/unit_test/voidcrew_ship_saves_contents

/datum/unit_test/voidcrew_ship_saves_contents/Run()
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")

	var/list/turfs = checkpoint_test_floor_turfs(source, 5)
	TEST_ASSERT(length(turfs) >= 5, "The source hull does not have five free floor tiles")
	var/turf/decal_tile = turfs[1]
	var/turf/loose_tile = turfs[2]
	var/turf/crate_tile = turfs[3]
	var/turf/machine_tile = turfs[4]
	var/turf/grinder_tile = turfs[5]

	// A loose reagent container and a loose item, on the floor.
	var/obj/item/reagent_containers/cup/beaker/checkpoint_test/loose/loose_beaker = new(loose_tile)
	loose_beaker.reagents.add_reagent(/datum/reagent/water, 25)
	new /obj/item/wrench/checkpoint_test/loose(loose_tile)

	// A container with an item and a reagent container inside it.
	var/obj/structure/closet/crate/checkpoint_test/crate = new(crate_tile)
	var/obj/item/reagent_containers/cup/beaker/checkpoint_test/inner/stored_beaker = new()
	stored_beaker.reagents.add_reagent(/datum/reagent/medicine/c2/synthflesh, 15)
	TEST_ASSERT(crate.insert(stored_beaker), "Could not put the beaker into the crate")
	var/obj/item/wrench/checkpoint_test/inner/stored_wrench = new()
	TEST_ASSERT(crate.insert(stored_wrench), "Could not put the wrench into the crate")

	// A machine with an item inside, and a machine with its own reagent container.
	var/obj/machinery/microwave/checkpoint_test/microwave = new(machine_tile)
	TEST_ASSERT_NOTNULL(microwave, "Could not create the test microwave")
	TEST_ASSERT_EQUAL(get_turf(microwave), machine_tile, "The test microwave is not on its tile")
	TEST_ASSERT_NOTNULL(microwave.checkpoint_type(), "The test microwave has no checkpoint type")
	TEST_ASSERT(outpost_checkpoint_saves(microwave), "The test microwave was rejected by the capture filter")
	new /obj/item/food/breadslice/checkpoint_test(microwave)
	TEST_ASSERT_NOTNULL(locate(/obj/item/food/breadslice/checkpoint_test) in microwave, "The bread is not inside the microwave")
	var/obj/machinery/reagentgrinder/checkpoint_test/grinder = new(grinder_tile)
	// Direct construction is not a map load, so the grinder does not stock its own beaker.
	if(!grinder.beaker)
		grinder.beaker = new /obj/item/reagent_containers/cup/beaker/large(grinder)
	TEST_ASSERT_NOTNULL(grinder.beaker, "The test grinder did not create its beaker")
	grinder.beaker.reagents.add_reagent(/datum/reagent/medicine/c2/synthflesh, 10)

	// Painted floor marking, applied the same way the decal painter applies one.
	decal_tile.AddElement(/datum/element/decal, \
		_icon = 'icons/turf/decals.dmi', \
		_icon_state = "warning_line", \
		_dir = SOUTH, \
		_alpha = 200, \
		_color = "#123456", \
		_cleanable = FALSE, \
		_description = "checkpoint test decal")
	// Graffiti, an actual object on the floor.
	new /obj/effect/decal/cleanable/crayon(loose_tile, "#654321", "rune1", "checkpoint graffiti", 45)

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	snapshot.log_skipped_items = TRUE
	var/capture_error = snapshot.capture_hull(source, "checkpoint_test")
	TEST_ASSERT_NULL(capture_error, "Capture failed: [capture_error]")
	TEST_ASSERT(length(snapshot.container_contents) > 0, "Nothing inside containers was captured")
	var/microwave_nodes = 0
	for(var/list/node as anything in snapshot.container_contents)
		if(node["type"] == "[microwave.checkpoint_type()]")
			microwave_nodes++
	TEST_ASSERT(microwave_nodes > 0, "The microwave's contents were not captured ([length(snapshot.container_contents)] nodes, type [microwave.checkpoint_type()])")

	var/list/captured_decals = snapshot.decals.Copy()
	var/list/element_decal
	var/list/crayon_decal
	for(var/list/decal_entry as anything in captured_decals)
		if(decal_entry["kind"] == "element" && decal_entry["color"] == "#123456")
			element_decal = decal_entry
		if(decal_entry["kind"] == "crayon" && decal_entry["name"] == "checkpoint graffiti")
			crayon_decal = decal_entry
	TEST_ASSERT_NOTNULL(element_decal, "The painted floor marking was not captured")
	TEST_ASSERT_NOTNULL(crayon_decal, "The graffiti was not captured")

	var/saved_text = GLOB.ship_saves.encode(snapshot)
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(saved_text)
	TEST_ASSERT_NOTNULL(decoded, "The contents save did not decode")

	qdel(snapshot)
	qdel(source)

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/copy = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved hull")
	// The contents go back on a two second timer, after the hull has settled.
	sleep(2.5 SECONDS)

	var/obj/item/reagent_containers/cup/beaker/checkpoint_test/loose/restored_beaker = checkpoint_test_find(copy, /obj/item/reagent_containers/cup/beaker/checkpoint_test/loose)
	TEST_ASSERT_NOTNULL(restored_beaker, "The loose beaker was not restored")
	TEST_ASSERT_EQUAL(restored_beaker.reagents.get_reagent_amount(/datum/reagent/water), 25, "The loose beaker lost its water")

	var/obj/item/wrench/checkpoint_test/loose/restored_wrench = checkpoint_test_find(copy, /obj/item/wrench/checkpoint_test/loose)
	TEST_ASSERT_NOTNULL(restored_wrench, "The loose wrench was not restored")

	var/obj/structure/closet/crate/checkpoint_test/restored_crate = checkpoint_test_find(copy, /obj/structure/closet/crate/checkpoint_test)
	TEST_ASSERT_NOTNULL(restored_crate, "The crate was not restored")
	var/obj/item/reagent_containers/cup/beaker/checkpoint_test/inner/restored_inner = locate(/obj/item/reagent_containers/cup/beaker/checkpoint_test/inner) in restored_crate
	TEST_ASSERT_NOTNULL(restored_inner, "The stored beaker was not put back into the crate")
	TEST_ASSERT_EQUAL(restored_inner.reagents.get_reagent_amount(/datum/reagent/medicine/c2/synthflesh), 15, "The stored beaker lost its synthflesh")
	var/obj/item/wrench/checkpoint_test/inner/restored_stored_wrench = locate(/obj/item/wrench/checkpoint_test/inner) in restored_crate
	TEST_ASSERT_NOTNULL(restored_stored_wrench, "The stored wrench was not put back into the crate")

	var/list/microwave_names = checkpoint_test_names(copy, /obj/machinery/microwave)
	var/obj/machinery/microwave/restored_microwave = checkpoint_test_find_named(copy, /obj/machinery/microwave, "checkpoint test microwave")
	TEST_ASSERT_NOTNULL(restored_microwave, "The microwave was not restored; in ship: [microwave_names.Join(", ")]")
	TEST_ASSERT(length(restored_microwave.component_parts) > 0, "The microwave lost its board and parts")
	var/obj/item/food/breadslice/checkpoint_test/restored_bread = locate(/obj/item/food/breadslice/checkpoint_test) in restored_microwave
	TEST_ASSERT_NOTNULL(restored_bread, "The bread was not put back into the microwave")

	var/list/grinder_names = checkpoint_test_names(copy, /obj/machinery/reagentgrinder)
	var/obj/machinery/reagentgrinder/restored_grinder = checkpoint_test_find_named(copy, /obj/machinery/reagentgrinder, "checkpoint test grinder")
	TEST_ASSERT_NOTNULL(restored_grinder, "The grinder was not restored; found: [grinder_names.Join(", ")]")
	TEST_ASSERT_NOTNULL(restored_grinder.beaker, "The grinder lost its beaker")
	TEST_ASSERT_EQUAL(restored_grinder.beaker.reagents.get_reagent_amount(/datum/reagent/medicine/c2/synthflesh), 10, "The grinder's beaker lost its synthflesh")

	TEST_ASSERT(checkpoint_test_has_decal(copy, element_decal["icon_state"], element_decal["color"], element_decal["alpha"]), "The painted floor marking was not restored")

	var/obj/effect/decal/cleanable/crayon/restored_graffiti = checkpoint_test_find(copy, /obj/effect/decal/cleanable/crayon)
	TEST_ASSERT_NOTNULL(restored_graffiti, "The graffiti was not restored")
	TEST_ASSERT_EQUAL(restored_graffiti.name, "checkpoint graffiti", "The graffiti lost its name")

/// Floor turfs inside a ship's own areas, up to count of them.
/proc/checkpoint_test_floor_turfs(obj/structure/overmap/ship/ship, count)
	var/list/floors = list()
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		if(!istype(tile, /turf/open/floor))
			continue
		if(!(get_area(tile) in ship.shuttle.shuttle_areas))
			continue
		// A dense fixture already on the tile would make the loader drop ours into nullspace.
		var/blocked = FALSE
		for(var/atom/movable/occupant as anything in tile)
			if(occupant.density)
				blocked = TRUE
				break
		if(blocked)
			continue
		floors += tile
		if(length(floors) >= count)
			break
	return floors

/// The first atom of this type in the ship, looking one level into containers.
/proc/checkpoint_test_find(obj/structure/overmap/ship/ship, typepath)
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		for(var/atom/thing as anything in tile)
			if(istype(thing, typepath))
				return thing
			for(var/atom/nested as anything in thing)
				if(istype(nested, typepath))
					return nested
	return null

/// The first atom of this type with this name in the ship, looking one level into containers.
/proc/checkpoint_test_find_named(obj/structure/overmap/ship/ship, typepath, wanted_name)
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		for(var/atom/thing as anything in tile)
			if(istype(thing, typepath) && thing.name == wanted_name)
				return thing
			for(var/atom/nested as anything in thing)
				if(istype(nested, typepath) && nested.name == wanted_name)
					return nested
	return null

/// Names and types of every atom of a type in the ship, for failed-lookup messages.
/proc/checkpoint_test_names(obj/structure/overmap/ship/ship, typepath)
	var/list/names = list()
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		for(var/atom/thing as anything in tile)
			if(istype(thing, typepath))
				names += "[thing.name] ([thing.type])"
			for(var/atom/nested as anything in thing)
				if(istype(nested, typepath))
					names += "[nested.name] ([nested.type])"
	return names

/// Whether the ship has an element decal with this state, colour and alpha.
/proc/checkpoint_test_has_decal(obj/structure/overmap/ship/ship, icon_state, color, alpha)
	for(var/turf/tile as anything in ship.shuttle.return_turfs())
		var/list/found = list()
		SEND_SIGNAL(tile, COMSIG_ATOM_GET_DECALS, found)
		for(var/datum/element/decal/decal as anything in found)
			if(!decal.pic)
				continue
			if(decal.pic.icon_state == icon_state && decal.pic.color == color && decal.pic.alpha == alpha)
				return TRUE
	return FALSE
// Round-trip test for mobs kept by the autosave: a living animal and a dead human body.
// Player-controlled living humans go through the player capture instead, and silicons are
// deliberately excluded.

/datum/unit_test/voidcrew_ship_saves_mobs

/datum/unit_test/voidcrew_ship_saves_mobs/Run()
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, 2)
	TEST_ASSERT(length(turfs) >= 2, "The source hull does not have two free floor tiles")

	var/mob/living/basic/pet/dog/corgi/corgi = new(turfs[1])
	TEST_ASSERT_NOTNULL(corgi, "Could not create the test animal")
	corgi.name = "Checkpoint Corgi"

	var/mob/living/carbon/human/consistent/corpse = allocate(/mob/living/carbon/human/consistent, turfs[2])
	TEST_ASSERT_NOTNULL(corpse, "Could not create the test body")
	corpse.name = "Checkpoint Corpse"
	corpse.real_name = "Checkpoint Corpse"
	corpse.stat = DEAD

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "checkpoint_test"), "Capture failed")
	TEST_ASSERT(length(snapshot.mobs) >= 2, "The mobs were not captured")
	var/saved_text = GLOB.ship_saves.encode(snapshot)
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(saved_text)
	TEST_ASSERT_NOTNULL(decoded, "The mob save did not decode")
	TEST_ASSERT_EQUAL(length(decoded.mobs), length(snapshot.mobs), "A mob was lost in the payload")

	qdel(snapshot)
	qdel(source)

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/copy = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved hull")
	sleep(2.5 SECONDS)

	var/mob/living/restored_corgi = checkpoint_test_find(copy, /mob/living/basic/pet/dog/corgi)
	TEST_ASSERT_NOTNULL(restored_corgi, "The animal was not restored")
	TEST_ASSERT_EQUAL(restored_corgi.name, "Checkpoint Corgi", "The animal lost its name")

	var/mob/living/restored_corpse = checkpoint_test_find(copy, /mob/living/carbon/human)
	TEST_ASSERT_NOTNULL(restored_corpse, "The dead body was not restored")
	TEST_ASSERT_EQUAL(restored_corpse.stat, DEAD, "The restored body is not dead")
