class_name FeedbackModal
extends CanvasLayer
## In-app Blindspot Feedback & Bug Report dialog (no GitHub account required).
## Submits structured JSON reports to the Cloudflare Worker relay which automatically
## creates a labeled GitHub Issue on `kyleranous/blindspot`, with automatic offline backup.

signal submitted(issue_number: int, issue_url: String)
signal closed

@onready var _close_btn: Button = %CloseBtn
@onready var _category_select: OptionButton = %CategorySelect
@onready var _reporter_edit: LineEdit = %ReporterEdit
@onready var _title_edit: LineEdit = %TitleEdit
@onready var _desc_edit: TextEdit = %DescriptionEdit
@onready var _steps_edit: TextEdit = %StepsEdit
@onready var _diag_check: CheckBox = %DiagCheck
@onready var _diag_preview_lbl: Label = %DiagPreviewLbl
@onready var _status_lbl: Label = %StatusLbl
@onready var _view_issue_btn: Button = %ViewIssueBtn
@onready var _copy_btn: Button = %CopyBtn
@onready var _cancel_btn: Button = %CancelBtn
@onready var _submit_btn: Button = %SubmitBtn
@onready var _http: HTTPRequest = %SubmitHttp

var _snapshot: Dictionary = {}
var _is_submitting: bool = false
var _last_issue_url: String = ""

const CATEGORY_KEYS: PackedStringArray = ["bug", "feature", "general"]


func _ready() -> void:
	_category_select.clear()
	_category_select.add_item("Bug Report", 0)
	_category_select.add_item("Feature Request", 1)
	_category_select.add_item("General Feedback", 2)

	_close_btn.pressed.connect(close_modal)
	_cancel_btn.pressed.connect(close_modal)
	_copy_btn.pressed.connect(_on_copy_pressed)
	_submit_btn.pressed.connect(_on_submit_pressed)
	_view_issue_btn.pressed.connect(_on_view_issue_pressed)
	_diag_check.toggled.connect(func(on: bool) -> void:
		_diag_preview_lbl.visible = on
	)
	_http.request_completed.connect(_on_http_completed)


func open_modal(drone: QuadcopterController, env_name: String) -> void:
	_snapshot = FeedbackReporter.build_snapshot(drone, env_name)
	_diag_preview_lbl.text = FeedbackReporter.format_diagnostics_summary(_snapshot)
	_diag_preview_lbl.visible = _diag_check.button_pressed
	_last_issue_url = ""
	_view_issue_btn.visible = false
	_set_status("", Color(0.70, 0.80, 0.90))
	_is_submitting = false
	_submit_btn.disabled = false
	_submit_btn.text = "Submit Feedback" if FeedbackReporter.has_configured_endpoint() else "Save & Copy Report"
	visible = true
	_title_edit.grab_focus()


func close_modal() -> void:
	if _is_submitting:
		_http.cancel_request()
		_is_submitting = false
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func _build_payload() -> Dictionary:
	var cat_idx: int = clampi(_category_select.selected, 0, CATEGORY_KEYS.size() - 1)
	return {
		"category": CATEGORY_KEYS[cat_idx],
		"title": _title_edit.text.strip_edges(),
		"description": _desc_edit.text.strip_edges(),
		"steps": _steps_edit.text.strip_edges(),
		"reporter": _reporter_edit.text.strip_edges(),
		"include_diagnostics": _diag_check.button_pressed,
		"version": AppVersion.CURRENT,
		"diagnostics": _snapshot if _diag_check.button_pressed else {},
	}


func _on_copy_pressed() -> void:
	var payload: Dictionary = _build_payload()
	var md: String = FeedbackReporter.format_markdown_report(payload)
	DisplayServer.clipboard_set(md)
	var saved_path: String = FeedbackReporter.save_local_report(payload)
	_set_status("Copied Markdown summary & saved backup -> %s" % saved_path, Color(0.45, 0.88, 0.65))


func _on_submit_pressed() -> void:
	if _is_submitting:
		return

	var payload: Dictionary = _build_payload()
	if str(payload["title"]).length() < 3:
		_set_status("Please enter a short summary (at least 3 characters).", Color(0.98, 0.56, 0.44))
		_title_edit.grab_focus()
		return
	if str(payload["description"]).length() < 5:
		_set_status("Please enter a brief description before submitting.", Color(0.98, 0.56, 0.44))
		_desc_edit.grab_focus()
		return

	## Always archive locally first so tester feedback is never lost offline
	var saved_path: String = FeedbackReporter.save_local_report(payload)
	var endpoint: String = FeedbackReporter.resolve_endpoint_url()

	if endpoint.is_empty():
		var md: String = FeedbackReporter.format_markdown_report(payload)
		DisplayServer.clipboard_set(md)
		_set_status(
			"Saved locally (%s) & copied to clipboard. Deploy tools/feedback_worker to enable 1-click GitHub Issue upload." % saved_path.get_file(),
			Color(0.95, 0.80, 0.36)
		)
		return

	_is_submitting = true
	_submit_btn.disabled = true
	_submit_btn.text = "Sending..."
	_view_issue_btn.visible = false
	_set_status("Sending report to Blindspot tracker...", Color(0.45, 0.84, 0.98))

	var headers: PackedStringArray = PackedStringArray([
		"Content-Type: application/json",
		"User-Agent: Blindspot-Simulator/%s" % AppVersion.CURRENT,
		"X-Blindspot-Client: %s" % FeedbackReporter.CLIENT_HEADER_VALUE,
	])
	var err: Error = _http.request(endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		_is_submitting = false
		_submit_btn.disabled = false
		_submit_btn.text = "Submit Feedback"
		_set_status("Could not start request (err %d). Local backup saved -> %s" % [err, saved_path.get_file()], Color(0.98, 0.56, 0.44))


func _on_http_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_is_submitting = false
	_submit_btn.disabled = false
	_submit_btn.text = "Submit Feedback"

	if result != HTTPRequest.RESULT_SUCCESS:
		_set_status("Offline or relay unreachable (saved locally in feedback_queue; you can also Copy Summary).", Color(0.95, 0.80, 0.36))
		return

	var text: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if response_code >= 200 and response_code < 300 and parsed is Dictionary and bool(parsed.get("ok", false)):
		var issue_num: int = int(parsed.get("issue_number", 0))
		var issue_url: String = str(parsed.get("issue_url", ""))
		_last_issue_url = issue_url
		_view_issue_btn.visible = not issue_url.is_empty()
		_title_edit.text = ""
		_desc_edit.text = ""
		_steps_edit.text = ""
		_set_status("Submitted! Tracked automatically as GitHub Issue #%d — thank you!" % issue_num, Color(0.36, 0.94, 0.58))
		submitted.emit(issue_num, issue_url)
		return

	var err_msg: String = "Server returned HTTP %d" % response_code
	if parsed is Dictionary and parsed.has("error"):
		err_msg = str(parsed["error"])
	_set_status("Submission failed: %s (local backup saved)." % err_msg, Color(0.98, 0.56, 0.44))


func _on_view_issue_pressed() -> void:
	if not _last_issue_url.is_empty():
		OS.shell_open(_last_issue_url)


func _set_status(msg: String, col: Color) -> void:
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override("font_color", col)
