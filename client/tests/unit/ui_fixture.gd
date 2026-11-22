class_name UIFixture
extends RefCounted
## Sample views for the UI tests (see UISampleData) and tree helpers to inspect built controls.


static func history(months: int) -> Array:
	return UISampleData.history(months)


static func company() -> Dictionary:
	return UISampleData.company()


static func state() -> Dictionary:
	return UISampleData.state()


static func state_without_company() -> Dictionary:
	return UISampleData.state_without_company()


# ------------------------------------------------------------------ tree helpers
static func find_buttons(node: Node, text: String) -> Array[Button]:
	var out: Array[Button] = []
	_collect(node, text, out)
	return out


static func _collect(node: Node, text: String, out: Array[Button]) -> void:
	if node is Button and (node as Button).text == text:
		out.append(node as Button)
	for child: Node in node.get_children():
		_collect(child, text, out)


static func all_text(node: Node) -> String:
	var parts: PackedStringArray = PackedStringArray()
	_texts(node, parts)
	return "\n".join(parts)


static func _texts(node: Node, parts: PackedStringArray) -> void:
	if node is Label:
		parts.append((node as Label).text)
	elif node is Button:
		parts.append((node as Button).text)
	for child: Node in node.get_children():
		_texts(child, parts)


static func find_spins(node: Node) -> Array[SpinBox]:
	var out: Array[SpinBox] = []
	_spins(node, out)
	return out


static func _spins(node: Node, out: Array[SpinBox]) -> void:
	if node is SpinBox:
		out.append(node as SpinBox)
	for child: Node in node.get_children():
		_spins(child, out)
