class_name Rule
extends RefCounted
## Canonical identity of AXIOM's four rules.
##
## The enum lives here rather than on RuleManager because an autoload is a
## *value*, not a type: `RuleManager.RuleType` cannot be used in a type
## annotation, which would force every prop, enemy and artifact to type its rule
## hooks as bare `int`. Anything that needs to *name* a rule depends on this;
## only things that need the live registry depend on RuleManager.
##
## No rule behaviour lives here, and none is implemented yet.

enum Type {
	GRAVITY,  ## Re-aims or rescales gravity for bodies in range.
	TIME,     ## Rescales simulation speed for bodies in range.
	FIRE,     ## Ignites, melts, propagates.
	FREEZE,   ## Solidifies, halts, makes surfaces slick.
}


static func name_of(type: Type) -> String:
	return Type.keys()[type]


static func all() -> Array:
	return Type.values()
