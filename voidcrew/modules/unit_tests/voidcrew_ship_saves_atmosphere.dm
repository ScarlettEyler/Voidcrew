// Round-trip tests for gases, stored energy and the supermatter.
// These use the autosave capture path (preserve_fixtures), which is the running-round
// continuation path; paid checkpoints deliberately keep their old resource limits.

/// Fill a gas mixture with exactly these gases, temperature and volume.
/proc/checkpoint_test_fill_gas(datum/gas_mixture/mix, list/amounts, temperature, volume)
	mix.gases.Cut()
	mix.temperature = temperature
	mix.temperature_archived = temperature
	mix.volume = volume
	for(var/gas_type in amounts)
		var/moles = amounts[gas_type]
		if(!isnum(moles) || moles <= 0)
			continue
		mix.assert_gas(gas_type)
		mix.gases[gas_type][MOLES] = moles
		mix.gases[gas_type][ARCHIVE] = moles

/proc/checkpoint_test_gas_amount(datum/gas_mixture/mix, gas_type)
	var/list/entry = mix?.gases?[gas_type]
	return entry ? entry[MOLES] : 0

/// Whether the mixture has exactly the expected gases, temperature and volume.
/proc/checkpoint_test_gas_is(datum/gas_mixture/mix, list/amounts, temperature, volume)
	if(!mix)
		return FALSE
	if(abs(mix.temperature - temperature) > 0.05)
		return FALSE
	if(abs(mix.volume - volume) > 0.05)
		return FALSE
	var/expected_moles = 0
	for(var/gas_type in amounts)
		if(abs(checkpoint_test_gas_amount(mix, gas_type) - amounts[gas_type]) > 0.01)
			return FALSE
		expected_moles += amounts[gas_type]
	return abs(mix.total_moles() - expected_moles) < 0.01

/proc/checkpoint_test_load_decoded(datum/ship_checkpoint/decoded)
	var/datum/map_template/shuttle/voidcrew/commissioned/checkpoint/template = new(decoded)
	template.keep_loaded_items = TRUE
	return SSshuttle.create_ship(template)

/datum/unit_test/voidcrew_ship_saves_gases
	var/obj/structure/overmap/ship/source
	var/obj/structure/overmap/ship/copy
	var/old_air_can_fire = TRUE
	var/air_paused = FALSE

/datum/unit_test/voidcrew_ship_saves_gases/Destroy()
	if(air_paused)
		SSair.can_fire = old_air_can_fire
	if(!QDELETED(copy))
		qdel(copy)
	if(!QDELETED(source))
		qdel(source)
	return ..()

/datum/unit_test/voidcrew_ship_saves_gases/Run()
	source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	// Freeze air while we plant exact mixtures and capture; map loading also pauses
	// SSair while the gas is put back, so no tick can equalize the test values first.
	old_air_can_fire = SSair.can_fire
	SSair.can_fire = FALSE
	air_paused = TRUE
	var/list/turfs = checkpoint_test_floor_turfs(source, 5)
	TEST_ASSERT(length(turfs) >= 5, "The source hull does not have five free floor tiles")

	var/list/room_gas = list(
		/datum/gas/oxygen = 80,
		/datum/gas/nitrogen = 160,
		/datum/gas/carbon_dioxide = 12,
	)
	var/turf/open/room_tile = turfs[1]
	TEST_ASSERT_NOTNULL(room_tile?.air, "The room tile has no air")
	checkpoint_test_fill_gas(room_tile.air, room_gas, 333.15, 2500)
	var/list/source_coords = source.shuttle.return_coords()
	var/source_min_x = min(source_coords[1], source_coords[3])
	var/source_min_y = min(source_coords[2], source_coords[4])
	var/room_local_x = room_tile.x - source_min_x + 1
	var/room_local_y = room_tile.y - source_min_y + 1

	var/list/canister_gas = list(
		/datum/gas/oxygen = 45,
		/datum/gas/nitrogen = 90,
	)
	var/obj/machinery/portable_atmospherics/canister/oxygen/canister = allocate(/obj/machinery/portable_atmospherics/canister/oxygen, turfs[2])
	TEST_ASSERT_NOTNULL(canister, "Could not create the gas canister")
	canister.name = "checkpoint gas canister"
	checkpoint_test_fill_gas(canister.air_contents, canister_gas, 280.5, 1000)

	var/list/vent_gas = list(
		/datum/gas/oxygen = 17,
		/datum/gas/nitrogen = 34,
	)
	var/obj/machinery/atmospherics/components/unary/vent_pump/vent = allocate(/obj/machinery/atmospherics/components/unary/vent_pump, turfs[3])
	TEST_ASSERT_NOTNULL(vent, "Could not create the gas vent")
	vent.name = "checkpoint gas vent"
	vent.on = FALSE
	TEST_ASSERT(length(vent.airs) > 0 && vent.airs[1], "The gas vent has no port mixture")
	checkpoint_test_fill_gas(vent.airs[1], vent_gas, 295.5, 200)

	var/list/tank_gas = list(
		/datum/gas/oxygen = 21,
		/datum/gas/nitrogen = 79,
	)
	var/obj/item/tank/internals/oxygen/loose_tank = allocate(/obj/item/tank/internals/oxygen, turfs[4])
	TEST_ASSERT_NOTNULL(loose_tank, "Could not create the loose tank")
	loose_tank.name = "checkpoint loose gas tank"
	checkpoint_test_fill_gas(loose_tank.air_contents, tank_gas, 305.25, 500)

	var/list/nested_gas = list(
		/datum/gas/oxygen = 11,
		/datum/gas/nitrogen = 23,
	)
	var/obj/structure/closet/crate/gas_crate = allocate(/obj/structure/closet/crate, turfs[5])
	TEST_ASSERT_NOTNULL(gas_crate, "Could not create the gas crate")
	gas_crate.name = "checkpoint gas crate"
	gas_crate.sealed = TRUE
	gas_crate.internal_air = new /datum/gas_mixture(300)
	var/list/crate_gas = list(
		/datum/gas/oxygen = 7,
		/datum/gas/nitrogen = 14,
	)
	checkpoint_test_fill_gas(gas_crate.internal_air, crate_gas, 270.25, 300)
	var/obj/item/tank/internals/emergency_oxygen/nested_tank = allocate(/obj/item/tank/internals/emergency_oxygen, gas_crate)
	TEST_ASSERT_NOTNULL(nested_tank, "Could not create the nested tank")
	nested_tank.name = "checkpoint nested gas tank"
	checkpoint_test_fill_gas(nested_tank.air_contents, nested_gas, 310.75, 250)

	var/obj/machinery/atmospherics/pipe/pipeline_pipe
	for(var/turf/tile as anything in source.shuttle.return_turfs())
		if(!(get_area(tile) in source.shuttle.shuttle_areas))
			continue
		for(var/atom/thing as anything in tile)
			if(!istype(thing, /obj/machinery/atmospherics/pipe))
				continue
			var/obj/machinery/atmospherics/pipe/pipe = thing
			if(pipe.parent?.air)
				pipeline_pipe = pipe
				break
		if(pipeline_pipe)
			break
	TEST_ASSERT_NOTNULL(pipeline_pipe, "The source hull has no connected gas pipeline")
	var/list/pipeline_gas = list(
		/datum/gas/oxygen = 55,
		/datum/gas/nitrogen = 110,
		/datum/gas/plasma = 5,
	)
	checkpoint_test_fill_gas(pipeline_pipe.parent.air, pipeline_gas, 325.25, 1000)
	var/pipeline_local_x = pipeline_pipe.x - source_min_x + 1
	var/pipeline_local_y = pipeline_pipe.y - source_min_y + 1
	var/pipeline_type = "[pipeline_pipe.type]"

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "gas_test"), "Could not capture the gas hull")
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The gas save did not decode")
	TEST_ASSERT(length(decoded.turf_gas) > 0, "The room air was not captured")
	TEST_ASSERT(length(decoded.gas_atoms) > 0, "The gas holders were not captured")
	qdel(snapshot)
	qdel(source)

	copy = checkpoint_test_load_decoded(decoded)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved gas hull")
	var/list/copy_coords = copy.shuttle.return_coords()
	var/copy_min_x = min(copy_coords[1], copy_coords[3])
	var/copy_min_y = min(copy_coords[2], copy_coords[4])

	var/turf/open/copy_room_tile = locate(copy_min_x + room_local_x - 1, copy_min_y + room_local_y - 1, copy.shuttle.z)
	TEST_ASSERT(istype(copy_room_tile), "The restored room tile is missing")
	TEST_ASSERT(checkpoint_test_gas_is(copy_room_tile.air, room_gas, 333.15, 2500), "The room air did not survive the save")

	var/obj/machinery/portable_atmospherics/canister/oxygen/restored_canister = checkpoint_test_find_named(copy, /obj/machinery/portable_atmospherics/canister/oxygen, "checkpoint gas canister")
	TEST_ASSERT_NOTNULL(restored_canister, "The portable gas canister was not restored")
	TEST_ASSERT(checkpoint_test_gas_is(restored_canister.air_contents, canister_gas, 280.5, 1000), "The canister gas did not survive the save")

	var/obj/machinery/atmospherics/components/unary/vent_pump/restored_vent = checkpoint_test_find_named(copy, /obj/machinery/atmospherics/components/unary/vent_pump, "checkpoint gas vent")
	TEST_ASSERT_NOTNULL(restored_vent, "The gas vent was not restored")
	TEST_ASSERT(length(restored_vent.airs) > 0, "The restored gas vent lost its ports")
	TEST_ASSERT(checkpoint_test_gas_is(restored_vent.airs[1], vent_gas, 295.5, 200), "The vent port gas did not survive the save")

	var/obj/item/tank/internals/oxygen/restored_tank = checkpoint_test_find_named(copy, /obj/item/tank/internals/oxygen, "checkpoint loose gas tank")
	TEST_ASSERT_NOTNULL(restored_tank, "The loose gas tank was not restored")
	TEST_ASSERT(checkpoint_test_gas_is(restored_tank.air_contents, tank_gas, 305.25, 500), "The loose tank gas did not survive the save")

	var/turf/pipeline_tile = locate(copy_min_x + pipeline_local_x - 1, copy_min_y + pipeline_local_y - 1, copy.shuttle.z)
	TEST_ASSERT_NOTNULL(pipeline_tile, "The restored pipeline tile is missing")
	var/obj/machinery/atmospherics/pipe/restored_pipe
	for(var/obj/machinery/atmospherics/pipe/pipe in pipeline_tile)
		if("[pipe.type]" == pipeline_type && pipe.parent?.air)
			restored_pipe = pipe
			break
	TEST_ASSERT_NOTNULL(restored_pipe, "The connected gas pipeline was not rebuilt")
	TEST_ASSERT(checkpoint_test_gas_is(restored_pipe.parent.air, pipeline_gas, 325.25, 1000), "The pipeline gas did not survive the save")

	// Only nested item gas waits for the two-second contents timer. Nested items do not
	// carry custom names, so find the uniquely named crate and look inside it.
	sleep(2.5 SECONDS)
	var/obj/structure/closet/crate/restored_crate = checkpoint_test_find_named(copy, /obj/structure/closet/crate, "checkpoint gas crate")
	TEST_ASSERT_NOTNULL(restored_crate, "The gas crate was not restored")
	TEST_ASSERT(checkpoint_test_gas_is(restored_crate.internal_air, crate_gas, 270.25, 300), "The sealed crate's internal air did not survive the save")
	var/obj/item/tank/internals/emergency_oxygen/restored_nested = locate(/obj/item/tank/internals/emergency_oxygen) in restored_crate
	TEST_ASSERT_NOTNULL(restored_nested, "The nested gas tank was not restored")
	TEST_ASSERT(checkpoint_test_gas_is(restored_nested.air_contents, nested_gas, 310.75, 250), "The nested tank gas did not survive the save")

/datum/unit_test/voidcrew_ship_saves_energy
	var/obj/structure/overmap/ship/source
	var/obj/structure/overmap/ship/copy

/datum/unit_test/voidcrew_ship_saves_energy/Destroy()
	if(!QDELETED(copy))
		qdel(copy)
	if(!QDELETED(source))
		qdel(source)
	return ..()

/datum/unit_test/voidcrew_ship_saves_energy/Run()
	source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/list/battery_tiles = checkpoint_test_floor_turfs(source, 2)
	TEST_ASSERT(length(battery_tiles) >= 2, "The source hull has no free floor tiles")

	var/apc_count = 0
	var/smes_count = 0
	for(var/turf/tile as anything in source.shuttle.return_turfs())
		if(!(get_area(tile) in source.shuttle.shuttle_areas))
			continue
		for(var/atom/thing as anything in tile)
			if(istype(thing, /obj/machinery/power/apc))
				var/obj/machinery/power/apc/apc = thing
				apc_count++
				apc.operating = FALSE
				apc.chargemode = FALSE
				if(apc.cell)
					apc.cell.charge = 777
			else if(istype(thing, /obj/machinery/power/smes))
				var/obj/machinery/power/smes/smes = thing
				smes_count++
				smes.input_attempt = FALSE
				smes.output_attempt = FALSE
				for(var/part in smes.component_parts)
					if(istype(part, /obj/item/stock_parts/power_store))
						var/obj/item/stock_parts/power_store/store = part
						store.charge = 888
	TEST_ASSERT(apc_count > 0, "The Box hull has no APCs to test")
	TEST_ASSERT(smes_count > 0, "The Box hull has no SMES units to test")

	var/obj/item/stock_parts/power_store/battery/high/empty_battery = allocate(/obj/item/stock_parts/power_store/battery/high, battery_tiles[1])
	TEST_ASSERT_NOTNULL(empty_battery, "Could not create the test battery")
	empty_battery.name = "checkpoint empty battery"
	empty_battery.charge = 0
	var/obj/item/stock_parts/power_store/battery/bluespace/charged_battery = allocate(/obj/item/stock_parts/power_store/battery/bluespace, battery_tiles[2])
	TEST_ASSERT_NOTNULL(charged_battery, "Could not create the charged test battery")
	charged_battery.name = "checkpoint charged battery"
	charged_battery.charge = 123456.5

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "energy_test"), "Could not capture the energy hull")
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The energy save did not decode")
	qdel(snapshot)
	qdel(source)

	copy = checkpoint_test_load_decoded(decoded)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved energy hull")
	sleep(2.5 SECONDS)

	var/restored_apcs = 0
	var/restored_smes = 0
	for(var/turf/tile as anything in copy.shuttle.return_turfs())
		if(!(get_area(tile) in copy.shuttle.shuttle_areas))
			continue
		for(var/atom/thing as anything in tile)
			if(istype(thing, /obj/machinery/power/apc))
				var/obj/machinery/power/apc/apc = thing
				restored_apcs++
				TEST_ASSERT_NOTNULL(apc.cell, "A restored APC lost its cell")
				TEST_ASSERT_EQUAL(apc.cell.charge, 777, "An APC cell lost its stored charge")
			else if(istype(thing, /obj/machinery/power/smes))
				var/obj/machinery/power/smes/smes = thing
				restored_smes++
				for(var/part in smes.component_parts)
					if(istype(part, /obj/item/stock_parts/power_store))
						var/obj/item/stock_parts/power_store/store = part
						TEST_ASSERT_EQUAL(store.charge, 888, "A SMES cell lost its stored charge")
	TEST_ASSERT_EQUAL(restored_apcs, apc_count, "The restored hull has a different number of APCs")
	TEST_ASSERT_EQUAL(restored_smes, smes_count, "The restored hull has a different number of SMES units")

	var/obj/item/stock_parts/power_store/battery/high/restored_battery = checkpoint_test_find_named(copy, /obj/item/stock_parts/power_store/battery/high, "checkpoint empty battery")
	TEST_ASSERT_NOTNULL(restored_battery, "The empty battery was not restored")
	TEST_ASSERT_EQUAL(restored_battery.charge, 0, "A fully empty battery came back charged")
	var/obj/item/stock_parts/power_store/battery/bluespace/restored_charged = checkpoint_test_find_named(copy, /obj/item/stock_parts/power_store/battery/bluespace, "checkpoint charged battery")
	TEST_ASSERT_NOTNULL(restored_charged, "The charged battery was not restored")
	TEST_ASSERT(abs(restored_charged.charge - 123456.5) < 0.01, "A large battery charge lost precision")

/datum/unit_test/voidcrew_ship_saves_supermatter
	var/obj/structure/overmap/ship/source
	var/obj/structure/overmap/ship/copy

/datum/unit_test/voidcrew_ship_saves_supermatter/Destroy()
	if(!QDELETED(copy))
		qdel(copy)
	if(!QDELETED(source))
		qdel(source)
	return ..()

/datum/unit_test/voidcrew_ship_saves_supermatter/Run()
	source = SSshuttle.create_ship(/datum/map_template/shuttle/voidcrew/box)
	TEST_ASSERT_NOTNULL(source, "Could not create the source hull")
	var/turf/crystal_tile = checkpoint_test_floor_turfs(source, 1)[1]
	TEST_ASSERT_NOTNULL(crystal_tile, "The source hull has no free floor tile")

	var/obj/machinery/power/supermatter_crystal/shard/crystal = allocate(/obj/machinery/power/supermatter_crystal/shard, crystal_tile)
	TEST_ASSERT_NOTNULL(crystal, "Could not create the test supermatter")
	crystal.name = "checkpoint supermatter"
	crystal.disable_process = SM_PROCESS_DISABLED
	crystal.internal_energy = 123456.5
	crystal.damage = 23.75
	crystal.final_countdown = TRUE
	crystal.set_delam(SM_DELAM_PRIO_IN_GAME, /datum/sm_delam/tesla)
	crystal.zap_energy_accumulation[ZAP_ENERGY_ACCUMULATION_NORMAL] = 222.5
	crystal.zap_energy_accumulation[ZAP_ENERGY_ACCUMULATION_HIGH_ENERGY] = 333.25
	var/list/absorbed_gas = list(
		/datum/gas/oxygen = 31,
		/datum/gas/nitrogen = 62,
		/datum/gas/plasma = 4,
	)
	checkpoint_test_fill_gas(crystal.absorbed_gasmix, absorbed_gas, 398.15, 200)

	var/datum/ship_checkpoint/snapshot = new
	snapshot.preserve_fixtures = TRUE
	TEST_ASSERT_NULL(snapshot.capture_hull(source, "supermatter_test"), "Could not capture the supermatter hull")
	var/datum/ship_checkpoint/decoded = GLOB.ship_saves.decode(GLOB.ship_saves.encode(snapshot))
	TEST_ASSERT_NOTNULL(decoded, "The supermatter save did not decode")
	qdel(snapshot)
	qdel(source)

	copy = checkpoint_test_load_decoded(decoded)
	TEST_ASSERT_NOTNULL(copy, "Could not load the saved supermatter hull")
	var/obj/machinery/power/supermatter_crystal/shard/restored_crystal = checkpoint_test_find_named(copy, /obj/machinery/power/supermatter_crystal/shard, "checkpoint supermatter")
	TEST_ASSERT_NOTNULL(restored_crystal, "The supermatter was not restored with the hull")
	TEST_ASSERT_EQUAL(restored_crystal.disable_process, SM_PROCESS_DISABLED, "The supermatter lost its disabled processing state")
	TEST_ASSERT(abs(restored_crystal.internal_energy - 123456.5) < 0.01, "The supermatter lost its internal energy")
	TEST_ASSERT(abs(restored_crystal.damage - 23.75) < 0.01, "The supermatter lost its damage")
	TEST_ASSERT(!restored_crystal.final_countdown, "A saved supermatter came back stuck in a finished countdown")
	TEST_ASSERT(istype(restored_crystal.delamination_strategy, /datum/sm_delam/tesla), "The supermatter lost its delamination strategy")
	TEST_ASSERT_EQUAL(restored_crystal.zap_energy_accumulation[ZAP_ENERGY_ACCUMULATION_NORMAL], 222.5, "The supermatter lost its normal zap energy")
	TEST_ASSERT_EQUAL(restored_crystal.zap_energy_accumulation[ZAP_ENERGY_ACCUMULATION_HIGH_ENERGY], 333.25, "The supermatter lost its high-energy zap accumulation")
	TEST_ASSERT(checkpoint_test_gas_is(restored_crystal.absorbed_gasmix, absorbed_gas, 398.15, 200), "The supermatter's absorbed gas did not survive the save")
