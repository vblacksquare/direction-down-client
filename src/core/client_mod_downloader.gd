class_name ClientModDownloader
extends ModDownloader
## The game's installer of mods by owner/repo, asking the way the rest of the client does (Http): only where it may.


func _request(url: String, file: String) -> Dictionary:
	return await Worker.run(get_tree(), func() -> Dictionary:
		var http := Http.new()
		var out: FileAccess = null
		var options := {}
		if file != "":
			out = FileAccess.open(file, FileAccess.WRITE)
			if out == null:
				return {"body": PackedByteArray(), "error": error_string(FileAccess.get_open_error())}
			options["sink"] = func(data: PackedByteArray) -> bool: return out.store_buffer(data)
		var answer := http.fetch(url, options)
		http.close()
		if out:
			out.close()
		var error := ""
		if answer.error == "http" or (answer.error == "" and int(answer.status) != 200):
			error = "HTTP %d" % int(answer.status)
		elif answer.error != "":
			error = str(answer.error)
		return {"body": answer.body, "error": error})
