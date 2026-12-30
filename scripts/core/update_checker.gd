class_name UpdateChecker
extends Node
## Non-blocking startup update checker querying GitHub Releases for Blindspot.
## Times out gracefully (4.0 s) so offline play never stalls or prints errors.

signal update_available(latest_tag: String, release_url: String, release_title: String)
signal check_completed(is_up_to_date: bool, latest_tag: String, status_text: String)

var _http: HTTPRequest
var _checking: bool = false


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.name = "UpdateHttpRequest"
	_http.timeout = 4.0
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)


func check_for_updates() -> void:
	if _checking or _http == null:
		return
	_checking = true
	var headers: PackedStringArray = PackedStringArray([
		"User-Agent: Blindspot-Simulator/%s" % AppVersion.CURRENT,
		"Accept: application/vnd.github+json",
	])
	var err: Error = _http.request(AppVersion.RELEASES_API_URL, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_checking = false
		check_completed.emit(true, AppVersion.CURRENT, "Offline")


func _on_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	_checking = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		check_completed.emit(true, AppVersion.CURRENT, "Offline")
		return

	var json_str: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(json_str)
	if not (parsed is Array) or (parsed as Array).is_empty():
		check_completed.emit(true, AppVersion.CURRENT, "Up to date")
		return

	var best_tag: String = ""
	var best_url: String = AppVersion.RELEASES_PAGE_URL
	var best_title: String = ""

	for item in (parsed as Array):
		if not (item is Dictionary):
			continue
		var rel: Dictionary = item
		if bool(rel.get("draft", false)):
			continue
		var tag: String = str(rel.get("tag_name", "")).strip_edges()
		if tag.is_empty():
			continue
		if best_tag.is_empty() or AppVersion.is_newer(tag, best_tag):
			best_tag = tag
			best_url = str(rel.get("html_url", AppVersion.RELEASES_PAGE_URL))
			best_title = str(rel.get("name", tag))

	if not best_tag.is_empty() and AppVersion.is_newer(best_tag, AppVersion.CURRENT):
		update_available.emit(best_tag, best_url, best_title)
		check_completed.emit(false, best_tag, "Update %s available" % best_tag)
	else:
		check_completed.emit(true, best_tag if not best_tag.is_empty() else AppVersion.CURRENT, "Up to date")
