class_name ChatRules
extends RefCounted
## What a chat reply may change. The server already checks every reply; these
## rules decide again, because code decides results: Mood moves at most
## Balance.CHAT_MOOD_STEP per reply and CHAT_MOOD_PER_DAY in total per day,
## and a wished-for action is only a hint for the plan.

const MAX_RECENT := 6
const MAX_MESSAGE_CHARS := 280


## The request body for the gateway. [param recent] is [{from, text}] with
## from "player" or "character", oldest first.
## With [param sect], an Elder chat also carries the sect as it stands, so
## his tips fit it.
static func request(d: Disciple, recent: Array, message: String, locale: String, sect: Sect = null) -> Dictionary:
	var text := message.strip_edges().left(MAX_MESSAGE_CHARS)
	var body := {
		"kind": "chat" if d else "elder",
		"locale": reply_locale(text, locale),
		"recent": recent.slice(-MAX_RECENT),
		"message": text,
	}
	if d:
		# Names stay as the game shows them, whatever language the reply is in.
		body["disciple"] = DiscipleCard.build(d, locale)
	elif sect:
		body["sect"] = elder_brief(sect)
	return body


## The language to answer in: the game's, unless the player wrote with
## Vietnamese letters in an English game. (Vietnamese typed without accents
## looks like English, so it never switches the other way.)
static func reply_locale(message: String, locale: String) -> String:
	if locale == "vi":
		return locale
	var marks := 0
	for c in message.to_lower():
		if c in VIETNAMESE_LETTERS:
			marks += 1
	return "vi" if marks >= 2 else locale


## Letters only Vietnamese uses among the game's two languages.
const VIETNAMESE_LETTERS := "ăâđêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ"


## The sect today, for the Elder: resources, buildings and what they cost,
## a hopeful's price, the trades on offer and who is ready or away.
static func elder_brief(sect: Sect) -> Dictionary:
	var buildings := {}
	var costs := {}
	for building in Balance.BUILDINGS:
		var level := sect.level(building)
		buildings[building] = level
		costs[building] = maxi(0, BuildingRules.upgrade_cost(building, level + 1)) if level < Balance.MAX_LEVEL else 0
	var trades: Array[Dictionary] = []
	for rival in RivalCatalog.ids():
		if Rivals.can_trade(sect, rival)["ok"]:
			var deal := Rivals.offer(sect, rival)
			trades.append({"rival": rival, "give": deal["give"].duplicate(), "get": deal["get"].duplicate()})
	var brief := {
		"day": sect.day,
		"rank": sect.rank(),
		"resources": sect.resources.duplicate(),
		"buildings": buildings,
		"costs": costs,
		"hopeful_cost": 0,
		"hopeful_until": 0,
		"trades": trades,
		"ready": sect.disciples.filter(func(x: Disciple) -> bool: return CultivationRules.can_break_through(x)).size(),
		"away": sect.disciples.filter(func(x: Disciple) -> bool: return sect.mission_of(x.id) != null).size(),
	}
	if not sect.candidate.is_empty():
		brief["hopeful_cost"] = Recruiting.cost(sect)
		brief["hopeful_until"] = int(sect.candidate["until"])
	return brief


## Applies a chat reply ({mood_change, wants_action, safety}) to a disciple,
## plus the once-a-day talk bonus. Returns {"bonus", "mood"}: the Mood each
## part actually added.
static func apply(sect: Sect, d: Disciple, reply: Dictionary) -> Dictionary:
	var bonus := FreeTime.talk(d)
	var change := 0
	if text_of(reply.get("safety"), "ok") == "ok":
		var raw: Variant = reply.get("mood_change")
		var step := clampi(int(raw) if raw is int or raw is float else 0, -Balance.CHAT_MOOD_STEP, Balance.CHAT_MOOD_STEP)
		var room_up := Balance.CHAT_MOOD_PER_DAY - d.chat_mood_today
		var room_down := -Balance.CHAT_MOOD_PER_DAY - d.chat_mood_today
		change = clampi(step, room_down, room_up)
		var before := d.mood
		d.mood += change
		d.clamp_values()
		change = d.mood - before
		d.chat_mood_today += change
		var wants := text_of(reply.get("wants_action"))
		if Balance.ACTION_TASK.has(wants):
			d.wants = wants
			d.wants_day = sect.day
	return {"bonus": bonus, "mood": change}


## The plan task a disciple's chat wish points to, or "" when there is none
## (wishes last for the day after they were made).
static func wished_task(sect: Sect, d: Disciple) -> String:
	if d.wants == "" or d.wants_day < sect.day - 1:
		return ""
	return String(Balance.ACTION_TASK.get(d.wants, ""))


## A reply value as text: JSON null (or anything that isn't text) becomes the default.
static func text_of(value: Variant, default: String = "") -> String:
	return value if value is String else default
