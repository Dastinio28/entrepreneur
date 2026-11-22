class_name RemoteAvatar
extends Node3D
## Another founder in the street (human or AI), drawn from `presence_update`: an animated
## character (variant picked from the participant id, stable on every PC), a name plate with the
## company and the relation tier colour, and a bubble for emotes. Motion is interpolated
## (AvatarInterpolator); far avatars stop animating and hide (cheap with many founders).

const PLATE_HEIGHT: float = 1.95
const BUBBLE_HEIGHT: float = 2.3
const BUBBLE_SECONDS: float = 3.0
const HIDE_DISTANCE: float = 90.0
const PLATE_DISTANCE: float = 30.0

var participant_id: String = ""
var display_name: String = ""
var company: String = ""
var kind: String = "human"
var anim: String = "idle"
var tier: String = "neutral"
var rig: CharacterRig
var interpolator: AvatarInterpolator = AvatarInterpolator.new()
var _plate: Label3D
var _bubble: Label3D
var _bubble_left: float = 0.0


func _init(id: String = "") -> void:
	participant_id = id
	name = "Avatar_%s" % id.validate_node_name()


func _ready() -> void:
	rig = CharacterRig.new(variant_for(participant_id))
	add_child(rig)
	_plate = _label(PLATE_HEIGHT, 30)
	add_child(_plate)
	_bubble = _label(BUBBLE_HEIGHT, 30)
	_bubble.modulate = Color("#FFE8A3")
	_bubble.visible = false
	add_child(_bubble)
	_refresh_plate()


## The character model for a participant: a stable pick from the shipped variants.
static func variant_for(id: String) -> String:
	var keys: Array = CharacterRig.VARIANTS.keys()
	keys.sort()
	return str(keys[absi(id.hash()) % keys.size()])


## Name plate text: "Ava Stone" then "Northwind Labs · Friend" (AI founders say so).
static func plate_text(name_text: String, company_name: String, tier_name: String, is_ai: bool) -> String:
	var second: PackedStringArray = PackedStringArray()
	if company_name != "":
		second.append(company_name)
	if tier_name != "" and tier_name != "neutral":
		second.append(RelationTiers.label(tier_name))
	if is_ai:
		second.append("AI")
	return name_text if second.is_empty() else "%s\n%s" % [name_text, " · ".join(second)]


## Applies one parsed presence entry received at local time `now_ms`.
func apply_presence(entry: Dictionary, now_ms: int) -> void:
	display_name = str(entry.get("name", display_name))
	company = str(entry.get("company", company))
	kind = str(entry.get("kind", kind))
	anim = str(entry.get("anim", "idle"))
	var pos: Vector3 = Vector3(float(entry.get("x", 0.0)), 0.05, float(entry.get("z", 0.0)))
	if not interpolator.has_samples():
		position = pos # appear where the founder is, not at the origin for a frame
	interpolator.push(now_ms, pos, float(entry.get("yaw", 0.0)))
	_refresh_plate()


func set_tier(value: String) -> void:
	if value == tier:
		return
	tier = value
	_refresh_plate()


func show_emote(emote_id: String) -> void:
	if _bubble == null:
		return
	_bubble.text = "%s %s" % [display_name, PresenceProtocol.EMOTE_TEXT.get(emote_id, emote_id)]
	_bubble.visible = true
	_bubble_left = BUBBLE_SECONDS
	if rig != null:
		rig.play_emote(emote_id)


## Moves the avatar along the interpolated path; `camera_pos` decides detail and visibility.
func step(now_ms: int, delta: float, camera_pos: Vector3) -> void:
	if not interpolator.has_samples():
		return
	var s: Dictionary = interpolator.sample(now_ms)
	position = s["pos"]
	var distance: float = camera_pos.distance_to(position)
	visible = distance <= HIDE_DISTANCE
	if not visible:
		return
	if rig != null:
		rig.rotation.y = deg_to_rad(float(s["yaw"]))
		if anim == "sit":
			if not rig.is_sitting():
				rig.sit()
		else:
			if rig.is_sitting() or rig.is_lying():
				rig.stand()
			rig.set_speed(interpolator.speed() if anim != "idle" else 0.0)
	_plate.visible = distance <= PLATE_DISTANCE
	if _bubble_left > 0.0:
		_bubble_left -= delta
		_bubble.visible = _bubble_left > 0.0


func plate() -> Label3D:
	return _plate


func _refresh_plate() -> void:
	if _plate == null:
		return
	_plate.text = plate_text(display_name, company, tier, kind == "ai")
	_plate.modulate = RelationTiers.color(tier)


func _label(height: float, font_size: int) -> Label3D:
	var l: Label3D = Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = height
	l.font_size = font_size
	l.pixel_size = 0.003
	l.outline_size = 10
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	l.outline_modulate = Color(0.05, 0.06, 0.08, 0.9)
	l.no_depth_test = false
	l.fixed_size = false
	l.double_sided = true
	return l
