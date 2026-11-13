extends GutTest
## The game's requests must match the server's schemas. The game writes two
## example requests to game/tests/fixtures/; this test checks the game still
## produces them exactly, and a Deno test (server/supabase/functions/tests/
## contract_test.ts) checks the server accepts them.
##
## After an intended change, rewrite the fixtures with:
##   LMS_UPDATE_FIXTURES=1 godot --headless --path game -s addons/gut/gut_cmdln.gd

const DIR := "res://tests/fixtures/"


## A small, fixed sect after one busy day.
func _fixture_sect() -> Dictionary:
	var sect := NewGame.create(4242)
	BuildingRules.upgrade(sect, "spirit_field")
	var plan := DayPlan.defaults(sect)
	plan.add_mission("hunt_monster", [sect.disciples[0].id, sect.disciples[1].id] as Array[String])
	plan.tasks[sect.disciples[2].id] = "work"
	var report := DayResolver.resolve(sect, plan)
	Relationships.change(sect, sect.disciples[0].id, sect.disciples[2].id, 2)
	return {"sect": sect, "report": report}


func _check(file: String, value: Dictionary) -> void:
	var path := DIR + file
	if OS.get_environment("LMS_UPDATE_FIXTURES") == "1":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
		var out := FileAccess.open(path, FileAccess.WRITE)
		out.store_string(JSON.stringify(value, "  ") + "\n")
		out.close()
		pass_test("wrote %s" % path)
		return
	assert_true(FileAccess.file_exists(path), "%s exists" % path)
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	# Compare as JSON text so number types (int vs float) don't matter.
	assert_eq(JSON.stringify(saved, "", true), JSON.stringify(JSON.parse_string(JSON.stringify(value)), "", true), file)


func test_the_disciple_card_fixture_is_what_the_game_sends() -> void:
	var sect: Sect = _fixture_sect()["sect"]
	_check("disciple_card.json", DiscipleCard.build(sect.disciples[0], "vi"))


func test_the_evening_request_fixture_is_what_the_game_sends() -> void:
	var fixture := _fixture_sect()
	_check("evening_request.json", EveningRules.request(fixture["sect"], fixture["report"], "vi"))


func test_the_chat_request_fixture_is_what_the_game_sends() -> void:
	var sect: Sect = _fixture_sect()["sect"]
	var recent := [{"from": "player", "text": "Con có ăn viên đan không?"}, {"from": "character", "text": "Dạ không!"}]
	_check("chat_request.json", ChatRules.request(sect.disciples[2], recent, "Thật không?", "vi"))


func test_the_elder_request_fixture_is_what_the_game_sends() -> void:
	var sect: Sect = _fixture_sect()["sect"]
	sect.candidate = {"disciple": DiscipleGenerator.generate(sect).to_dict(), "until": sect.day + 2}
	_check("elder_request.json", ChatRules.request(null, [], "What should I build next?", "en", sect))


func test_the_event_catalog_fixture_has_the_games_ids() -> void:
	_check("event_catalog.json", EventCatalog.ids())


func test_the_event_request_fixture_is_what_the_game_sends() -> void:
	var sect: Sect = _fixture_sect()["sect"]
	var a := sect.disciples[2]
	a.add_effect("green_hair", 5)
	a.technique = 1
	sect.event = EventRules._start(sect, "frog_duel", "main_gate", [a.id, sect.disciples[0].id] as Array[String])
	_check("event_request.json", EventRules.request(sect, "vi"))


## A sect deep into its first year (M6), with every kind of world fact in
## one day's report.
func _world_sect() -> Dictionary:
	var sect := NewGame.create(4242)
	for i in 3:
		sect.disciples.append(DiscipleGenerator.generate(sect))
	sect.resources = {"stones": 300, "food": 80, "herbs": 60, "reputation": 40}
	sect.day = Balance.SEASON_DAYS * 3
	var d := sect.disciples
	d[2].realm = "golden_core"
	d[2].loyalty = 80
	d[3].realm = "foundation_building"
	Tournament.night(sect)
	Tournament.enter(sect, [d[0].id])
	sect.war = {"rival": "iron_frog", "declared_day": sect.day - 3, "battle_day": sect.day, "resolved": false, "defenders": [], "won": false}
	Wars.defend(sect, [d[1].id])
	Rivals.gift(sect, "perfect_hair", "stones")
	Rivals.trade(sect, "moonlit_tea")
	Generations.promote(sect, d[2].id)
	sect.travel_request = {"disciple": d[3].id, "place": "noodle_town", "days": 20, "day": sect.day}
	Generations.let_go(sect)
	var report := DayResolver.resolve(sect, DayPlan.defaults(sect))
	return {"sect": sect, "report": report}


func test_the_world_evening_fixture_is_what_the_game_sends() -> void:
	var world := _world_sect()
	var request := EveningRules.request(world["sect"], world["report"], "en")
	var types: Array = request["facts"].map(func(f: Dictionary) -> String: return f["type"])
	for type in ["tournament", "war_result", "gift", "trade", "promoted", "travel_left"]:
		assert_true(type in types, type)
	_check("world_evening_request.json", request)


func test_the_letter_request_fixture_is_what_the_game_sends() -> void:
	var sect: Sect = _world_sect()["sect"]
	var traveller := Generations.travellers(sect)[0]
	sect.letter = {"day": sect.day, "disciple": traveller.id, "place": "noodle_town", "days_away": 7, "gift": {"food": 6}, "item": "none", "words": ""}
	_check("letter_request.json", Generations.letter_request(sect, "vi"))


func test_the_world_catalog_fixture_has_the_games_ids() -> void:
	_check("world_catalog.json", {
		"rivals": RivalCatalog.ids(),
		"seasons": Balance.SEASONS,
		"travel_places": TravelCatalog.PLACES,
	})
