extends RefCounted
## Quits a smoke test cleanly: stops the game's audio and gives the mixer a
## moment to release the stopped playbacks first. Quitting with sounds still
## playing makes Godot report leaked AudioStreamPlayback instances and audio
## resources still in use at exit, which buries any real leak.


static func quit(tree: SceneTree, code: int) -> void:
	var audio := tree.root.get_node_or_null("Audio")
	if audio:
		audio.stop_all()
	await tree.create_timer(0.1, true, false, true).timeout
	tree.quit(code)
