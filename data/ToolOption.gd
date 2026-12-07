class_name ToolOption
extends Resource
## One option a tool exposes. ToolOptionsBar renders these generically, so adding a
## tool is zero UI work. Contract: skills/01-architecture-contracts.md §6.

enum Kind { TOGGLE, SLIDER, SELECT, STEPPER, BUTTON }

@export var id: StringName
@export var label: String
@export var kind: Kind = Kind.TOGGLE
@export var value: Variant = null
@export var min_value: float = 0.0
@export var max_value: float = 1.0
@export var step: float = 0.1
@export var options: PackedStringArray
@export var unit: String = ""
@export var live_preview: bool = true
