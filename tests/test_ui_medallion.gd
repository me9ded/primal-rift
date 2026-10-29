extends "res://tests/test_case.gd"
## Round portrait medallions must not draw a shadow over the portrait.
## StyleBoxFlat fills its shadow under the whole shape even when the centre
## is transparent, so a shadowed ring on top veiled every portrait in dark
## blue. The shadow belongs to a disc drawn before the portrait.

const UI = preload("res://src/ui/ui_kit.gd")


func test_nothing_drawn_over_the_portrait_casts_a_shadow() -> void:
	var m: Control = UI.medallion("emberfang", 120)
	var nodes: Array = m.find_children("*", "Control", true, false)
	var portrait := -1
	for i in nodes.size():
		if nodes[i] is TextureRect:
			portrait = i
	assert_true(portrait >= 0, "medallion shows a portrait")
	var shadows_before := 0
	for i in nodes.size():
		var sb = (nodes[i] as Control).get_theme_stylebox("panel") if nodes[i] is Panel else null
		if sb is StyleBoxFlat and (sb as StyleBoxFlat).shadow_size > 0:
			assert_true(i < portrait, "a shadow is drawn under the portrait, not over it")
			shadows_before += 1
	assert_eq(shadows_before, 1, "the medallion keeps its drop shadow")
	m.free()
