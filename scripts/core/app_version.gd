class_name AppVersion
extends RefCounted
## Single source of truth for Blindspot version & GitHub Releases update endpoint.

const CURRENT: String = "0.1.4a"
const GITHUB_OWNER: String = "kyleranous"
const GITHUB_REPO: String = "blindspot"
const RELEASES_API_URL: String = "https://api.github.com/repos/kyleranous/blindspot/releases?per_page=5"
const RELEASES_PAGE_URL: String = "https://github.com/kyleranous/blindspot/releases"


static func parse_version(tag: String) -> Dictionary:
	## Parses SemVer + prerelease suffix such as "v0.1.0a", "0.1.1a", "0.1.1", "0.2.0-rc1"
	var clean: String = tag.strip_edges().to_lower()
	if clean.begins_with("v"):
		clean = clean.substr(1)

	var major: int = 0
	var minor: int = 0
	var patch: int = 0
	var pre_rank: int = 100 ## Stable release outranks prereleases (a=10, b=20, rc=30)
	var pre_num: int = 0

	var parts: PackedStringArray = clean.split(".")
	if parts.size() >= 1:
		major = int(parts[0])
	if parts.size() >= 2:
		minor = int(parts[1])
	if parts.size() >= 3:
		var p_str: String = parts[2]
		var digits: String = ""
		var suffix: String = ""
		for i in range(p_str.length()):
			var ch: String = p_str.substr(i, 1)
			if suffix.is_empty() and ch >= "0" and ch <= "9":
				digits += ch
			else:
				suffix += ch
		patch = int(digits) if not digits.is_empty() else 0
		suffix = suffix.lstrip("-_")
		if not suffix.is_empty():
			if suffix.begins_with("rc"):
				pre_rank = 30
				pre_num = int(suffix.substr(2)) if suffix.length() > 2 else 0
			elif suffix.begins_with("b"):
				pre_rank = 20
				pre_num = int(suffix.substr(1)) if suffix.length() > 1 else 0
			elif suffix.begins_with("a"):
				pre_rank = 10
				pre_num = int(suffix.substr(1)) if suffix.length() > 1 else 0
			else:
				pre_rank = 5

	return {
		"major": major,
		"minor": minor,
		"patch": patch,
		"pre_rank": pre_rank,
		"pre_num": pre_num,
	}


static func is_newer(candidate_tag: String, current_tag: String = CURRENT) -> bool:
	var a: Dictionary = parse_version(candidate_tag)
	var b: Dictionary = parse_version(current_tag)
	for key in ["major", "minor", "patch", "pre_rank", "pre_num"]:
		var av: int = int(a[key])
		var bv: int = int(b[key])
		if av != bv:
			return av > bv
	return false
