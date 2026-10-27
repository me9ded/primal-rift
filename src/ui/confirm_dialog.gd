extends "res://src/ui/screen.gd"
## Yes/No confirmation. Emits `answered(yes)` then closes.

signal answered(yes: bool)

var message := ""
var yes_text := "Yes"
var no_text := "Cancel"


func _init(p_title: String = "CONFIRM", p_message: String = "", p_yes: String = "Yes", p_no: String = "Cancel") -> void:
	title = p_title
	message = p_message
	yes_text = p_yes
	no_text = p_no
	panel_size = Vector2(560, 0)
	closable = false


func _build(b: VBoxContainer) -> void:
	b.add_child(UI.wrap(UI.label(message, 18)))
	var row := UI.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_END
	b.add_child(row)
	var no := UI.button(no_text, func(): _answer(false), 150)
	var yes := UI.primary(UI.button(yes_text, func(): _answer(true), 150))
	row.add_child(no)
	row.add_child(yes)
	no.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_answer(false)


func _answer(yes: bool) -> void:
	answered.emit(yes)
	closed.emit()
	queue_free()
