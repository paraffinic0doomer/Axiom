class_name RuleSelector
extends Node
## Lets Major X choose which rule he is carrying.
##
## For most of the game he carries all of them at once and never has to think
## about it: the fields are worn, they act on whatever comes near, and nothing
## asks him to pick. The Custodian is what changes that. Its containment field
## throttles AXIOM down to one rule at a time, and from that moment the question
## "which one" is the whole fight.
##
##     1 2 3 4   carry that rule
##     Q         use it on what is highlighted
##
## The keys work from the moment the player holds two rules, so the switch is
## familiar long before it is compulsory. Nothing here enforces exclusivity —
## that is [member RuleManager.exclusive_activation], which the Custodian turns
## on and turns back off when it dies.

signal selected(rule: Rule.Type)
## Emitted when a key names a rule the player has not found yet.
signal refused(rule: Rule.Type)

const KEYS: Array[StringName] = [&"rule_1", &"rule_2", &"rule_3", &"rule_4"]

var _player: Node = null


func _ready() -> void:
	_player = get_parent()


func _unhandled_input(event: InputEvent) -> void:
	for index in KEYS.size():
		if not event.is_action_pressed(KEYS[index]):
			continue
		_press(index as Rule.Type)
		get_viewport().set_input_as_handled()
		return


## One key does both jobs.
##
## Selecting with a number and then firing with Q meant moving a hand across the
## keyboard between deciding and doing, which is awkward at the speed this game
## asks for. Now the first press of a number *takes* that rule and the next press
## of the same number *uses* it, so a rule the player is already holding fires on
## the key they are already resting on. Q still works and is still the fastest
## option once a rule is in hand.
func _press(rule: Rule.Type) -> void:
	var already_carried := RuleManager.is_activated(rule)
	if not select(rule):
		return

	if already_carried:
		var targeting := _find_targeting()
		if targeting != null:
			targeting.use()


func _find_targeting() -> RuleTargeting:
	if _player == null:
		return null
	for child in _player.get_children():
		if child is RuleTargeting:
			return child
	return null


## Switches to [param rule]. Returns false if the player does not have it.
##
## Activating through RuleManager rather than touching the carried fields means
## exclusivity, the availability check and every listener all behave exactly as
## they do when a core is picked up — there is one way a rule turns on.
func select(rule: Rule.Type) -> bool:
	if not RuleManager.is_available(rule):
		refused.emit(rule)
		return false

	if RuleManager.is_activated(rule) and RuleManager.exclusive_activation:
		return true

	if not RuleManager.activate_rule(rule):
		return false

	DebugLog.debug("rules", "Carrying %s" % Rule.name_of(rule))
	selected.emit(rule)
	return true


## The rule the player would use right now: the activated one, or the first of
## several when they are carrying more than one.
func get_selected() -> int:
	var active := RuleManager.get_activated_rules()
	return active[0] if not active.is_empty() else -1


## Whether choosing is currently meaningful. Two rules or more, or a containment
## field forcing one at a time.
func is_choosing() -> bool:
	return RuleManager.exclusive_activation or RuleManager.get_acquired_rules().size() > 1
