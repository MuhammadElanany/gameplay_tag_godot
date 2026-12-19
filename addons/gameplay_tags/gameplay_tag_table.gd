@tool
## A reusable tag source resource: maps tag names to documentation comments.
##
## Add its path ([code]res://...[/code]) to [b]Project Settings > Gameplay Tags > Config >
## Tag Sources[/b] to include its tags in the registry, code generator and Inspector picker.
## The dictionary keys are tag paths and the values are comments shown in generated [code]##[/code]
## documentation. Project comments override source comments for the same tag.
##
## [codeblock]
## var table := GameplayTagTable.new()
## table.tags = {
##     "State.Debuff.Burning": "Damage over time applied by fire abilities.",
##     "State.Debuff.Frozen": "Cannot move for the duration.",
## }
## ResourceSaver.save(table, "res://gameplay_tags/buffs.tres")
## [/codeblock]
class_name GameplayTagTable
extends Resource

## Tag path (String) to documentation comment (String).
@export var tags: Dictionary = {}
