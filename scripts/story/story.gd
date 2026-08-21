class_name Story
extends RefCounted
## Canonical identities for AXIOM: ECLIPSE-09 — chapters, crew, ship.
##
## The enums live here rather than on the StoryState autoload for the same
## reason [Rule] exists: an autoload is a *value*, not a type, so
## `StoryState.Chapter` cannot appear in a type annotation. Anything that needs
## to *name* a story concept depends on this; only things that need live
## progression depend on StoryState.
##
## This file is data, not narrative. It holds no log text, no dialogue and no
## cutscene ordering — those are content, authored later.

const TITLE := "AXIOM: ECLIPSE-09"
const SHIP_NAME := "ECLIPSE-09"

## Story beats, in order. Progression is forward-only, so the ordinal values are
## meaningful — do not reorder them without migrating saved state.
enum Chapter {
	AWAKENING,    ## Major X wakes alone in the damaged ship. No memory, no position fix.
	EXPLORATION,  ## Traversing ECLIPSE-09; the AXIOM rule cores are recovered here.
	CONTAINMENT,  ## The AXIOM core area. The technology is revealed as not human-made.
	CUSTODIAN,    ## The Custodian — autonomous, built to stop AXIOM tech escaping.
	REVEAL,       ## The exit, and a planet where empty space was expected.
}

enum Crew {
	KAEL,   ## Major Kael Voss, callsign Major X — the player.
	ELARA,  ## Dr. Elara Vey.
	RIVEN,  ## Riven Hale.
}

## All three begin unconscious after the phenomenon; Major X wakes first.
enum CrewStatus {
	UNCONSCIOUS,
	AWAKE,
}

## Roster exactly as briefed. Kael's duty role is deliberately blank — the brief
## gives his rank and callsign but not a role, and inventing one would put
## fiction in a data file.
const CREW_PROFILES := {
	Crew.KAEL: {
		"name": "Major Kael Voss",
		"callsign": "Major X",
		"role": "",
		"is_player": true,
	},
	Crew.ELARA: {
		"name": "Dr. Elara Vey",
		"callsign": "",
		"role": "Reality physics specialist",
		"is_player": false,
	},
	Crew.RIVEN: {
		"name": "Riven Hale",
		"callsign": "",
		"role": "Engineer / pilot",
		"is_player": false,
	},
}

const CHAPTER_NAMES := {
	Chapter.AWAKENING: "Awakening",
	Chapter.EXPLORATION: "Exploration",
	Chapter.CONTAINMENT: "Containment",
	Chapter.CUSTODIAN: "The Custodian",
	Chapter.REVEAL: "Reveal",
}


static func chapter_name(chapter: Chapter) -> String:
	return CHAPTER_NAMES.get(chapter, "?")


static func crew_name(member: Crew) -> String:
	return CREW_PROFILES.get(member, {}).get("name", "?")


static func crew_callsign(member: Crew) -> String:
	return CREW_PROFILES.get(member, {}).get("callsign", "")


static func crew_role(member: Crew) -> String:
	return CREW_PROFILES.get(member, {}).get("role", "")


## The crew member the player controls.
static func player_member() -> Crew:
	for member in CREW_PROFILES:
		if CREW_PROFILES[member].get("is_player", false):
			return member
	return Crew.KAEL


static func all_chapters() -> Array:
	return Chapter.values()


static func all_crew() -> Array:
	return Crew.values()
