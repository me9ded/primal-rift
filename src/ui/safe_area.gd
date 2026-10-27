extends RefCounted
## Screen insets for the notch / Dynamic Island and the home indicator, in
## canvas units (the 1280x720-based UI space), so UI pinned to the screen
## edges stays clear of them. Zero on desktop. For previewing a phone layout
## on a desktop, pass `-- --safe-area=left,top,right,bottom` (canvas units),
## or set `override` from a test.

static var override: Array = []
static var _args_read := false


## Returns {left, top, right, bottom}.
static func insets(vp: Viewport) -> Dictionary:
	var zero := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if not _args_read:
		_args_read = true
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--safe-area="):
				var parts := a.trim_prefix("--safe-area=").split(",")
				if parts.size() == 4:
					override = [float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3])]
	if override.size() == 4:
		return {"left": float(override[0]), "top": float(override[1]), "right": float(override[2]), "bottom": float(override[3])}
	if not OS.has_feature("mobile") or vp == null:
		return zero
	var win := DisplayServer.window_get_size()
	var visible := vp.get_visible_rect().size
	if win.x <= 0 or win.y <= 0 or visible.y <= 0.0:
		return zero
	var safe := DisplayServer.get_display_safe_area()
	var k := float(win.y) / visible.y  # pixels per canvas unit
	return {
		"left": maxf(0.0, safe.position.x) / k,
		"top": maxf(0.0, safe.position.y) / k,
		"right": maxf(0.0, win.x - safe.end.x) / k,
		"bottom": maxf(0.0, win.y - safe.end.y) / k,
	}


## Makes `c` fill the screen minus the insets, and keeps it that way when the
## window changes size (rotation, split view).
static func fit(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var apply := func():
		if not c.is_inside_tree():
			return
		var i := insets(c.get_viewport())
		c.offset_left = i.left
		c.offset_top = i.top
		c.offset_right = -i.right
		c.offset_bottom = -i.bottom
	c.tree_entered.connect(func():
		apply.call()
		if not c.get_viewport().size_changed.is_connected(apply):
			c.get_viewport().size_changed.connect(apply))
	c.tree_exiting.connect(func():
		if c.get_viewport().size_changed.is_connected(apply):
			c.get_viewport().size_changed.disconnect(apply))
	if c.is_inside_tree():
		apply.call()
		c.get_viewport().size_changed.connect(apply)
