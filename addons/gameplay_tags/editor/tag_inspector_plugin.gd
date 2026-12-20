@tool
## Custom [EditorInspectorPlugin] that binds hierarchical tag pickers in the Inspector.
##
## Replaces the default editor for:[br]
## - [member GameplayTagContainer.initial_tags] (multi-select).[br]
## - Any [StringName] property named [code]gameplay_tag[/code] or hinted with
##   [code]"GameplayTag"[/code] (single select).[br]
## - Any [code]Array[StringName][/code] property named [code]gameplay_tags[/code] or hinted with
## [code]"GameplayTag"[/code], including [member GameplayTagQuery.tags] (multi-select).[br][br]
## Hint with [code]@export_custom(PROPERTY_HINT_NONE, "GameplayTag")[/code].
extends EditorInspectorPlugin

## Internal preload of the picker [EditorProperty] implementation.
const TagEditorProperty := preload("res://addons/gameplay_tags/editor/tag_editor_property.gd")
## Property hint string that opts a StringName or Array[StringName] into the tag picker.
const GAMEPLAY_TAG_HINT := "GameplayTag"


func _can_handle(object: Object) -> bool:
	return object != null


func _parse_property(
		object: Object,
		type: Variant.Type,
		name: String,
		_hint_type: PropertyHint,
		hint_string: String,
		_usage_flags: int,
		_wide: bool
) -> bool:
	if object is GameplayTagContainer and name == "initial_tags":
		add_property_editor(name, TagEditorProperty.new(false))
		return true

	if type == TYPE_STRING_NAME and (hint_string == GAMEPLAY_TAG_HINT or name == "gameplay_tag"):
		add_property_editor(name, TagEditorProperty.new(true))
		return true

	if type == TYPE_ARRAY and (hint_string == GAMEPLAY_TAG_HINT or name == "gameplay_tags"):
		add_property_editor(name, TagEditorProperty.new(false))
		return true

	return false
