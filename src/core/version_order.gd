class_name VersionOrder
## Which of two versions is newer. Numbers as the mods compare them (ModRequirements.compare); of two with the same
## numbers, the one without a suffix is the newer ("1.2.0" after "1.2.0-test3"), and suffixes compare by their own
## numbers ("test10" after "test9").


static func compare(a: String, b: String) -> int:
	var order := ModRequirements.compare(a, b)
	if order != 0:
		return order
	var x := _suffix(a)
	var y := _suffix(b)
	if x == y:
		return 0
	if x == "" or y == "":
		return 1 if x == "" else -1
	return x.naturalnocasecmp_to(y)


static func newer(a: String, b: String) -> bool:
	return compare(a, b) > 0


static func _suffix(version: String) -> String:
	var at := version.find("-")
	return "" if at < 0 else version.substr(at + 1)
