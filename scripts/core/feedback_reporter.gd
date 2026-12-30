class_name FeedbackReporter
extends RefCounted
## Collects a compact runtime diagnostic snapshot, saves local offline backups,
## formats Markdown summaries, and resolves the Cloudflare Worker submission endpoint
## (no GitHub account required for alpha testers).

## Set this to your deployed Cloudflare Worker URL (e.g. "https://blindspot-feedback.<you>.workers.dev/submit")
## before exporting a public release. Can also be overridden locally via env var `BLINDSPOT_FEEDBACK_URL`
## or `user://feedback_endpoint.txt`.
const ENDPOINT_URL: String = ""
const CLIENT_HEADER_VALUE: String = "blindspot-alpha-v1"
const ISSUES_LIST_URL: String = "https://github.com/kyleranous/blindspot/issues"


static func resolve_endpoint_url() -> String:
	var env_url: String = OS.get_environment("BLINDSPOT_FEEDBACK_URL").strip_edges()
	if not env_url.is_empty():
		return env_url
	if FileAccess.file_exists("user://feedback_endpoint.txt"):
		var f: FileAccess = FileAccess.open("user://feedback_endpoint.txt", FileAccess.READ)
		if f != null:
			var file_url: String = f.get_as_text().strip_edges()
			f.close()
			if not file_url.is_empty():
				return file_url
	return ENDPOINT_URL.strip_edges()


static func has_configured_endpoint() -> bool:
	var url: String = resolve_endpoint_url()
	return url.begins_with("https://") or url.begins_with("http://")


static func build_snapshot(drone: QuadcopterController, env_name: String) -> Dictionary:
	var mod_ids: Array[String] = []
	var airframe_name: String = "Unknown"
	var mass_g: float = 0.0
	var tw: float = 0.0
	var active_slam: String = "NONE"
	var recent_log: Array[String] = []

	if drone != null:
		if drone.airframe != null:
			airframe_name = drone.airframe.display_name
		var cur: Dictionary = drone.last_trade_study.get("current", {})
		mass_g = float(cur.get("total_mass_g", 0.0))
		tw = float(cur.get("tw_ratio", 0.0))
		for m in drone.get_active_modules():
			mod_ids.append(m.id)
		if drone.sensor_bus != null:
			active_slam = drone.sensor_bus.active_slam_label
		if drone.navigator != null:
			var logs: Array[Dictionary] = drone.navigator.audit_log
			var start_i: int = maxi(0, logs.size() - 10)
			for i in range(start_i, logs.size()):
				var e: Dictionary = logs[i]
				recent_log.append("%s %s: %s" % [str(e.get("time", "")), str(e.get("event", "")), str(e.get("reason", ""))])

	return {
		"version": AppVersion.CURRENT,
		"os": OS.get_name(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"environment": env_name,
		"airframe": airframe_name,
		"mass_g": snappedf(mass_g, 1.0),
		"tw_ratio": snappedf(tw, 0.01),
		"active_slam": active_slam,
		"modules": mod_ids,
		"fps": int(Performance.get_monitor(Performance.TIME_FPS)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"recent_audit_log": recent_log,
	}


static func format_diagnostics_summary(snap: Dictionary) -> String:
	return "v%s · %s · %s · %s (%s) · %d FPS / %d draws" % [
		str(snap.get("version", AppVersion.CURRENT)),
		str(snap.get("os", "?")),
		str(snap.get("environment", "?")),
		str(snap.get("airframe", "?")),
		str(snap.get("active_slam", "NONE")),
		int(snap.get("fps", 0)),
		int(snap.get("draw_calls", 0)),
	]


static func format_markdown_report(payload: Dictionary) -> String:
	var category: String = str(payload.get("category", "bug")).to_upper()
	var title: String = str(payload.get("title", "")).strip_edges()
	var desc: String = str(payload.get("description", "")).strip_edges()
	var steps: String = str(payload.get("steps", "")).strip_edges()
	var reporter: String = str(payload.get("reporter", "")).strip_edges()
	var include_diag: bool = bool(payload.get("include_diagnostics", true))
	var snap: Dictionary = payload.get("diagnostics", {})

	var lines: PackedStringArray = PackedStringArray()
	lines.append("## [v%s] %s (%s)" % [str(snap.get("version", AppVersion.CURRENT)), title, category])
	lines.append("**Reporter:** %s" % (reporter if not reporter.is_empty() else "Anonymous Alpha Tester"))
	lines.append("")
	lines.append(desc if not desc.is_empty() else "(No description)")
	if not steps.is_empty():
		lines.append("")
		lines.append("### Steps to Reproduce")
		lines.append(steps)
	if include_diag and not snap.is_empty():
		lines.append("")
		lines.append("### Auto-Captured Diagnostics")
		lines.append("- **Version:** `v%s`" % str(snap.get("version", AppVersion.CURRENT)))
		lines.append("- **OS / GPU:** `%s` · `%s`" % [str(snap.get("os", "")), str(snap.get("gpu", ""))])
		lines.append("- **Environment:** `%s`" % str(snap.get("environment", "")))
		lines.append("- **Airframe:** `%s` (`%.0fg`, `T/W %.2f`)" % [str(snap.get("airframe", "")), float(snap.get("mass_g", 0.0)), float(snap.get("tw_ratio", 0.0))])
		lines.append("- **Active SLAM:** `%s` | **Modules:** `%s`" % [str(snap.get("active_slam", "")), ", ".join(PackedStringArray(snap.get("modules", [])))])
		lines.append("- **Perf:** `%d FPS` · `%d draw calls`" % [int(snap.get("fps", 0)), int(snap.get("draw_calls", 0))])
		var logs: Array = snap.get("recent_audit_log", [])
		if not logs.is_empty():
			lines.append("")
			lines.append("```text")
			for l in logs:
				lines.append(str(l))
			lines.append("```")
	return "\n".join(lines)


static func save_local_report(payload: Dictionary) -> String:
	var out_latest: String = "user://feedback_report.json"
	var serialized: String = JSON.stringify(payload, "  ")
	var f_latest: FileAccess = FileAccess.open(out_latest, FileAccess.WRITE)
	if f_latest != null:
		f_latest.store_string(serialized)
		f_latest.close()

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://feedback_queue"))
	var stamp: int = int(Time.get_unix_time_from_system())
	var q_path: String = "user://feedback_queue/report_%d.json" % stamp
	var f_q: FileAccess = FileAccess.open(q_path, FileAccess.WRITE)
	if f_q != null:
		f_q.store_string(serialized)
		f_q.close()

	return ProjectSettings.globalize_path(q_path)
