class_name FeedbackReporter
extends RefCounted
## Collects a compact runtime diagnostic snapshot and opens a pre-filled GitHub Issue URL
## (while also saving a local `user://feedback_report.json` copy for offline testers).

const ISSUES_NEW_URL: String = "https://github.com/kyleranous/blindspot/issues/new"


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
			var start_i: int = maxi(0, logs.size() - 8)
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


static func open_github_feedback(drone: QuadcopterController, env_name: String) -> String:
	var snap: Dictionary = build_snapshot(drone, env_name)

	## Save full offline diagnostic copy in user://feedback_report.json
	var out_path: String = "user://feedback_report.json"
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(snap, "  "))
		f.close()

	var log_lines: String = "\n".join(PackedStringArray(snap["recent_audit_log"]))
	if log_lines.is_empty():
		log_lines = "(none)"

	var body: String = (
		"### Describe the Bug or Feedback\n"
		+ "<!-- Tell us what happened, what you expected, or what you'd like to see -->\n\n\n"
		+ "### Steps to Reproduce (if a bug)\n"
		+ "1. \n2. \n\n"
		+ "### Auto-Captured Blindspot Diagnostics\n"
		+ "- **Version:** `v%s`\n" % str(snap["version"])
		+ "- **OS / GPU:** `%s` · `%s`\n" % [str(snap["os"]), str(snap["gpu"])]
		+ "- **Environment:** `%s`\n" % str(snap["environment"])
		+ "- **Airframe:** `%s` (`%.0fg`, `T/W %.2f`)\n" % [str(snap["airframe"]), float(snap["mass_g"]), float(snap["tw_ratio"])]
		+ "- **Active SLAM:** `%s` | **Modules:** `%s`\n" % [str(snap["active_slam"]), ", ".join(PackedStringArray(snap["modules"]))]
		+ "- **Perf:** `%d FPS` · `%d draw calls`\n\n" % [int(snap["fps"]), int(snap["draw_calls"])]
		+ "```text\n%s\n```\n" % log_lines
	)

	var title: String = "[v%s] " % AppVersion.CURRENT
	var url: String = "%s?title=%s&body=%s" % [
		ISSUES_NEW_URL,
		title.uri_encode(),
		body.uri_encode(),
	]
	OS.shell_open(url)
	return ProjectSettings.globalize_path(out_path)
