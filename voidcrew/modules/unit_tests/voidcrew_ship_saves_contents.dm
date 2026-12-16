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
	var/list/turfs = checkpoint_test_floor_turfs(source, 4)
	TEST_ASSERT(length(turfs) >= 4, "The source hull does not have four free floor tiles")

	var/mob/living/basic/pet/dog/corgi/corgi = new(turfs[1])
	TEST_ASSERT_NOTNULL(corgi, "Could not create the test animal")
	corgi.name = "Checkpoint Corgi"

	var/mob/living/carbon/human/consistent/corpse = allocate(/mob/living/carbon/human/consistent, turfs[2])
	TEST_ASSERT_NOTNULL(corpse, "Could not create the test body")
	corpse.name = "Checkpoint Corpse"
	corpse.real_name = "Checkpoint Corpse"
	corpse.stat = DEAD

	var/mob/living/basic/cow/dead_cow = new(turfs[3])
	TEST_ASSERT_NOTNULL(dead_cow, "Could not create the test cow")
	dead_cow.name = "Checkpoint Cow"
	dead_cow.death()
	var/dead_cow_icon = dead_cow.icon_state

	var/mob/living/carbon/human/species/monkey/dead_monkey = new(turfs[4])
	TEST_ASSERT_NOTNULL(dead_monkey, "Could not create the test monkey")
	dead_monkey.name = "Checkpoint Monkey"
	dead_monkey.real_name = "Checkpoint Monkey"
	dead_monkey.death()

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "checkpoint_test"), "Capture failed")
	TEST_ASSERT(length(snapshot.mobs) >= 4, "The mobs were not captured")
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

	var/mob/living/restored_corpse = checkpoint_test_find_named(copy, /mob/living/carbon/human, "Checkpoint Corpse")
	TEST_ASSERT_NOTNULL(restored_corpse, "The dead body was not restored")
	TEST_ASSERT_EQUAL(restored_corpse.stat, DEAD, "The restored body is not dead")

	var/mob/living/basic/cow/restored_cow = checkpoint_test_find_named(copy, /mob/living/basic/cow, "Checkpoint Cow")
	TEST_ASSERT_NOTNULL(restored_cow, "The dead cow was not restored")
	TEST_ASSERT_EQUAL(restored_cow.stat, DEAD, "The restored cow is alive")
	TEST_ASSERT_EQUAL(restored_cow.icon_state, dead_cow_icon, "The restored cow has its living sprite")

	var/mob/living/carbon/human/species/monkey/restored_monkey = checkpoint_test_find_named(copy, /mob/living/carbon/human/species/monkey, "Checkpoint Monkey")
	TEST_ASSERT_NOTNULL(restored_monkey, "The dead monkey was not restored as a monkey")
	TEST_ASSERT_EQUAL(restored_monkey.stat, DEAD, "The restored monkey is alive")
	TEST_ASSERT_EQUAL(restored_monkey.dna?.species?.type, /datum/species/monkey, "The restored monkey changed species")

// Round-trip test for the holders the older contents test never touched: a locker's
// contents, a pot on a stove with a tray and food, a planted hydroponics tray, an item
// loaded in the destructive analyzer, a griddle, a deep fryer, a chem grenade and a suit
// storage unit, plus the grinder beaker and microwave from before.

/datum/unit_test/voidcrew_ship_saves_holders/Run()
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, 11)
	TEST_ASSERT(length(turfs) >= 11, "The source hull does not have eleven free floor tiles")
	var/turf/locker_tile = turfs[1]
	var/turf/oven_tile = turfs[2]
	var/turf/tray_tile = turfs[3]
	var/turf/analyzer_tile = turfs[4]
	var/turf/grinder_tile = turfs[5]
	var/turf/microwave_tile = turfs[6]
	var/turf/griddle_tile = turfs[7]
	var/turf/fryer_tile = turfs[8]
	var/turf/grenade_tile = turfs[9]
	var/turf/suit_unit_tile = turfs[10]
	var/turf/revolver_tile = turfs[11]

	var/obj/structure/closet/secure_closet/miner/locker = new(locker_tile)
	TEST_ASSERT_NOTNULL(locker, "Could not create the test locker")
	locker.name = "checkpoint test locker"
	new /obj/item/wrench(locker)
	new /obj/item/screwdriver(locker)
	locker.opened = TRUE

	var/obj/machinery/oven/range/oven = new(oven_tile)
	TEST_ASSERT_NOTNULL(oven, "Could not create the test range")
	oven.name = "checkpoint test range"
	var/datum/component/stove/stove = oven.GetComponent(/datum/component/stove)
	TEST_ASSERT_NOTNULL(stove, "The test range has no stove component")
	var/obj/item/reagent_containers/cup/soup_pot/pot = stove.container
	if(!pot)
		pot = new(oven_tile)
		pot.forceMove(oven)
		stove.add_container(pot)
	TEST_ASSERT_NOTNULL(pot, "The test range did not end up with a pot")
	new /obj/item/kitchen/rollingpin(pot)
	var/obj/item/knife/kitchen/pot_ingredient = new(pot)
	LAZYADD(pot.added_ingredients, pot_ingredient)
	var/obj/item/plate/oven_tray/oven_tray = new(oven)
	new /obj/item/food/breadslice/checkpoint_test(oven_tray)
	oven.add_tray_to_oven(oven_tray)

	var/obj/machinery/hydroponics/constructable/tray = new(tray_tile)
	TEST_ASSERT_NOTNULL(tray, "Could not create the test hydroponics tray")
	var/obj/item/seeds/plum/seed = new(tray)
	tray.set_seed(seed)

	var/obj/machinery/rnd/destructive_analyzer/analyzer = new(analyzer_tile)
	TEST_ASSERT_NOTNULL(analyzer, "Could not create the test analyzer")
	analyzer.name = "checkpoint test analyzer"
	var/obj/item/screwdriver/loaded = new(analyzer)
	analyzer.loaded_item = loaded

	var/obj/machinery/reagentgrinder/grinder = new(grinder_tile)
	grinder.name = "checkpoint test grinder"
	if(!grinder.beaker)
		grinder.beaker = new /obj/item/reagent_containers/cup/beaker/large(grinder)
	grinder.beaker.reagents.add_reagent(/datum/reagent/medicine/c2/synthflesh, 10)
	var/obj/machinery/microwave/microwave = new(microwave_tile)
	microwave.name = "checkpoint test microwave"
	new /obj/item/food/breadslice/checkpoint_test(microwave)

	var/obj/machinery/griddle/griddle = new(griddle_tile)
	griddle.name = "checkpoint test griddle"
	var/obj/item/food/breadslice/checkpoint_test/griddle_food = new(griddle)
	griddle.AddToGrill(griddle_food)

	var/obj/machinery/deepfryer/fryer = new(fryer_tile)
	fryer.name = "checkpoint test fryer"
	var/obj/item/food/breadslice/checkpoint_test/frying_food = new(fryer)
	fryer.frying = frying_food

	var/obj/item/grenade/chem_grenade/grenade = new(grenade_tile)
	grenade.name = "checkpoint test grenade"
	var/obj/item/reagent_containers/cup/beaker/large/grenade_beaker = new(grenade)
	grenade.beakers += grenade_beaker

	var/obj/machinery/suit_storage_unit/standard_unit/suit_unit = new(suit_unit_tile)
	suit_unit.name = "checkpoint test suit unit"
	QDEL_NULL(suit_unit.suit)

	// A loaded revolver: its firing pin, cylinder and chambered round are all held in
	// variables and built-in contents, not ordinary cargo.
	var/obj/item/gun/ballistic/revolver/mateba/revolver = new(revolver_tile)
	revolver.name = "checkpoint test revolver"

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "checkpoint_test"), "Capture failed")
	var/saved_text = GLOB.ship_saves.encode(snapshot)
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(saved_text)
	TEST_ASSERT_NOTNULL(decoded, "The holders save did not decode")
	// Deep fryer Destroy deletes its sound loop before the frying item, whose Exited handler
	// then stops the deleted loop; detach the item so the source cleanup does not runtime.
	fryer.frying = null
	qdel(snapshot)
	qdel(source)

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/copy = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved hull")
	sleep(2.5 SECONDS)

	var/obj/structure/closet/secure_closet/miner/restored_locker = checkpoint_test_find_named(copy, /obj/structure/closet/secure_closet/miner, "checkpoint test locker")
	TEST_ASSERT_NOTNULL(restored_locker, "The locker was not restored")
	TEST_ASSERT(!restored_locker.opened, "The locker came back opened")
	TEST_ASSERT_NOTNULL(locate(/obj/item/wrench) in restored_locker, "The wrench was lost from the locker")
	TEST_ASSERT_NOTNULL(locate(/obj/item/screwdriver) in restored_locker, "The screwdriver was lost from the locker")

	var/obj/machinery/oven/range/restored_oven = checkpoint_test_find_named(copy, /obj/machinery/oven/range, "checkpoint test range")
	TEST_ASSERT_NOTNULL(restored_oven, "The range was not restored")
	var/datum/component/stove/restored_stove = restored_oven.GetComponent(/datum/component/stove)
	TEST_ASSERT_NOTNULL(restored_stove, "The restored range has no stove component")
	TEST_ASSERT_NOTNULL(restored_stove.container, "The range came back without its pot on the stove")
	TEST_ASSERT(istype(restored_stove.container, /obj/item/reagent_containers/cup/soup_pot), "The stove holds something other than the pot")
	TEST_ASSERT_NOTNULL(locate(/obj/item/kitchen/rollingpin) in restored_stove.container, "The rolling pin was lost from the pot")
	var/obj/item/reagent_containers/cup/soup_pot/restored_pot = restored_stove.container
	TEST_ASSERT(islist(restored_pot.added_ingredients), "The pot's ingredient list came back as a single object")
	TEST_ASSERT_EQUAL(length(restored_pot.added_ingredients), 1, "The pot lost its added ingredient")
	TEST_ASSERT_NOTNULL(locate(/obj/item/knife/kitchen) in restored_pot, "The added ingredient is not inside the pot")
	TEST_ASSERT_NOTNULL(restored_oven.used_tray, "The oven came back without its tray")
	TEST_ASSERT(restored_oven.used_tray in restored_oven.vis_contents, "The oven's tray was not added back to the oven visuals")
	TEST_ASSERT_NOTNULL(locate(/obj/item/food/breadslice/checkpoint_test) in restored_oven.used_tray, "The bread was lost from the oven tray")

	var/obj/machinery/hydroponics/constructable/restored_tray
	for(var/turf/tray_search as anything in copy.shuttle.return_turfs())
		for(var/atom/thing as anything in tray_search)
			if(!istype(thing, /obj/machinery/hydroponics/constructable))
				continue
			var/obj/machinery/hydroponics/constructable/candidate = thing
			if(candidate.myseed)
				restored_tray = candidate
				break
		if(restored_tray)
			break
	TEST_ASSERT_NOTNULL(restored_tray, "The hydroponics tray lost its planted seed")
	TEST_ASSERT(istype(restored_tray.myseed, /obj/item/seeds/plum), "The tray holds something other than the seed")

	var/obj/machinery/rnd/destructive_analyzer/restored_analyzer = checkpoint_test_find_named(copy, /obj/machinery/rnd/destructive_analyzer, "checkpoint test analyzer")
	TEST_ASSERT_NOTNULL(restored_analyzer, "The analyzer was not restored")
	TEST_ASSERT_NOTNULL(restored_analyzer.loaded_item, "The analyzer lost its loaded item")
	TEST_ASSERT(istype(restored_analyzer.loaded_item, /obj/item/screwdriver), "The analyzer holds something other than the screwdriver")

	var/obj/machinery/reagentgrinder/restored_grinder = checkpoint_test_find_named(copy, /obj/machinery/reagentgrinder, "checkpoint test grinder")
	TEST_ASSERT_NOTNULL(restored_grinder, "The grinder was not restored")
	TEST_ASSERT_NOTNULL(restored_grinder.beaker, "The grinder lost its beaker")
	TEST_ASSERT_EQUAL(restored_grinder.beaker.reagents.get_reagent_amount(/datum/reagent/medicine/c2/synthflesh), 10, "The grinder's beaker lost its synthflesh")

	var/obj/machinery/microwave/restored_microwave = checkpoint_test_find_named(copy, /obj/machinery/microwave, "checkpoint test microwave")
	TEST_ASSERT_NOTNULL(restored_microwave, "The microwave was not restored")
	TEST_ASSERT_NOTNULL(locate(/obj/item/food/breadslice/checkpoint_test) in restored_microwave, "The bread was lost from the microwave")

	var/obj/machinery/griddle/restored_griddle = checkpoint_test_find_named(copy, /obj/machinery/griddle, "checkpoint test griddle")
	TEST_ASSERT_NOTNULL(restored_griddle, "The griddle was not restored")
	TEST_ASSERT_EQUAL(length(restored_griddle.griddled_objects), 1, "The griddle lost its item")
	TEST_ASSERT(restored_griddle.griddled_objects[1] in restored_griddle.vis_contents, "The griddle item was not added back to the visuals")

	var/obj/machinery/deepfryer/restored_fryer = checkpoint_test_find_named(copy, /obj/machinery/deepfryer, "checkpoint test fryer")
	TEST_ASSERT_NOTNULL(restored_fryer, "The fryer was not restored")
	TEST_ASSERT_NOTNULL(restored_fryer.frying, "The fryer lost its frying item")
	TEST_ASSERT(istype(restored_fryer.frying, /obj/item/food/breadslice/checkpoint_test), "The fryer holds something other than the test food")

	var/obj/item/grenade/chem_grenade/restored_grenade
	for(var/turf/grenade_search as anything in copy.shuttle.return_turfs())
		for(var/atom/thing as anything in grenade_search)
			if(!istype(thing, /obj/item/grenade/chem_grenade))
				continue
			var/obj/item/grenade/chem_grenade/candidate = thing
			if(length(candidate.beakers))
				restored_grenade = candidate
				break
		if(restored_grenade)
			break
	TEST_ASSERT_NOTNULL(restored_grenade, "The chem grenade lost its beaker list")
	TEST_ASSERT_EQUAL(length(restored_grenade.beakers), 1, "The chem grenade lost its beaker")
	TEST_ASSERT(istype(restored_grenade.beakers[1], /obj/item/reagent_containers/cup/beaker/large), "The chem grenade's list holds something else than the beaker")

	var/obj/machinery/suit_storage_unit/restored_suit_unit = checkpoint_test_find_named(copy, /obj/machinery/suit_storage_unit, "checkpoint test suit unit")
	TEST_ASSERT_NOTNULL(restored_suit_unit, "The suit storage unit was not restored")
	TEST_ASSERT_NULL(restored_suit_unit.suit, "The emptied suit unit came back with a suit")
	TEST_ASSERT_NOTNULL(restored_suit_unit.helmet, "The suit storage unit lost its helmet")
	TEST_ASSERT_NOTNULL(restored_suit_unit.mask, "The suit storage unit lost its mask")

	var/obj/item/gun/ballistic/revolver/mateba/restored_revolver = checkpoint_test_find_named(copy, /obj/item/gun/ballistic/revolver/mateba, "checkpoint test revolver")
	TEST_ASSERT_NOTNULL(restored_revolver, "The revolver was not restored")
	TEST_ASSERT_NOTNULL(restored_revolver.pin, "The revolver lost its firing pin")
	TEST_ASSERT(restored_revolver.pin.loc == restored_revolver, "The revolver's firing pin is not inside the gun")
	TEST_ASSERT_NOTNULL(restored_revolver.magazine, "The revolver lost its cylinder")
	TEST_ASSERT(restored_revolver.magazine.loc == restored_revolver, "The revolver's cylinder is not inside the gun")

// A server with an installed disk but no researched nodes must still save its research
// balance, and the restored ship must still be able to find and use that server's web.
/datum/unit_test/voidcrew_ship_saves_research/Run()
	var/obj/structure/overmap/ship/source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/turfs = checkpoint_test_floor_turfs(source, 1)
	TEST_ASSERT(length(turfs) >= 1, "The source hull does not have a free floor tile")

	var/obj/machinery/rnd/server/ship/server = new(turfs[1])
	TEST_ASSERT_NOTNULL(server, "Could not create the test R&D server")
	server.name = "checkpoint test server"
	var/obj/item/computer_disk/ship_disk/disk = new(server)
	server.adopt_source_disk(disk)
	var/datum/techweb/web = server.stored_research
	TEST_ASSERT_NOTNULL(web, "The test server has no techweb")
	web.add_point_list(list(TECHWEB_POINT_TYPE_GENERIC = 137.5))
	TEST_ASSERT_EQUAL(web.research_points[TECHWEB_POINT_TYPE_GENERIC], 137.5, "The test server did not bank its points")

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "checkpoint_test"), "Capture failed")
	TEST_ASSERT(islist(snapshot.research), "The R&D server was not captured")
	TEST_ASSERT_EQUAL(length(snapshot.research["nodes"]), 0, "The test server unexpectedly had researched nodes")
	TEST_ASSERT_EQUAL(snapshot.research["points"][TECHWEB_POINT_TYPE_GENERIC], 137.5, "Research points were not captured")
	var/saved_text = GLOB.ship_saves.encode(snapshot)
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(saved_text)
	TEST_ASSERT_NOTNULL(decoded, "The research save did not decode")
	TEST_ASSERT_EQUAL(decoded.research?["points"]?[TECHWEB_POINT_TYPE_GENERIC], 137.5, "Research points were lost in the payload")
	qdel(snapshot)
	qdel(source)

	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	var/obj/structure/overmap/ship/copy = SSshuttle.create_ship(template)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved hull")
	sleep(2.5 SECONDS)

	var/datum/techweb/restored_web = copy.find_research_web()
	TEST_ASSERT_NOTNULL(restored_web, "The restored ship cannot find its R&D web")
	TEST_ASSERT_EQUAL(restored_web.research_points[TECHWEB_POINT_TYPE_GENERIC], 137.5, "Research points were lost")
	var/obj/machinery/rnd/server/ship/restored_server = checkpoint_test_find(copy, /obj/machinery/rnd/server/ship)
	TEST_ASSERT_NOTNULL(restored_server, "The R&D server did not come back")
	TEST_ASSERT(restored_server.stored_research == restored_web, "The R&D server is not serving its restored web")
	TEST_ASSERT_NOTNULL(restored_server.source_code_hdd, "The R&D server came back without its disk")
	TEST_ASSERT_EQUAL(restored_server.source_code_hdd.loc, restored_server, "The R&D disk is not inside the server")
	qdel(copy)
