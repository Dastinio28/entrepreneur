class_name InteractionSystem
extends Node
## Keeps track of every Interactable in the world and decides which one has focus for the
## player's current position. Main asks it to `try_activate()` when E is pressed.

signal focus_changed(target: Interactable)

var interactables: Array[Interactable] = []
var focus: Interactable
var enabled: bool = true


func register(target: Interactable) -> void:
	interactables.append(target)


## Recomputes the focused interactable for the player's floor position.
func update(player_pos: Vector3) -> void:
	var next: Interactable = Interactable.pick(player_pos, interactables) if enabled else null
	if next == focus:
		return
	if focus != null:
		focus.focused = false
	focus = next
	if focus != null:
		focus.focused = true
	focus_changed.emit(focus)


## Activates the focused interactable; returns false when nothing is in reach.
func try_activate() -> bool:
	if focus == null or not enabled:
		return false
	focus.activate()
	return true


func clear_focus() -> void:
	if focus != null:
		focus.focused = false
		focus = null
		focus_changed.emit(null)
