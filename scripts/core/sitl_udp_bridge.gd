class_name SitlUdpBridge
extends Node
## Optional non-blocking UDP/JSON bridge for ArduPilot / PX4 SITL co-simulation.
## Publishes rigid-body kinematics and listens for external 4-motor normalized thrust commands [0..1].

@export var enabled: bool = false
@export var remote_host: String = "127.0.0.1"
@export var remote_port: int = 9002
@export var listen_port: int = 9003

var _tx_peer: PacketPeerUDP = PacketPeerUDP.new()
var _rx_peer: PacketPeerUDP = PacketPeerUDP.new()
var _rx_bound: bool = false
var _last_rx_time_ms: int = 0
var last_motor_commands: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var packets_sent: int = 0
var packets_received: int = 0


func set_bridge_enabled(state: bool) -> void:
	enabled = state
	if enabled:
		_open_sockets()
	else:
		_close_sockets()


func _open_sockets() -> void:
	_close_sockets()
	var err: Error = _rx_peer.bind(listen_port, "127.0.0.1")
	_rx_bound = (err == OK)
	_tx_peer.set_dest_address(remote_host, remote_port)


func _close_sockets() -> void:
	if _rx_bound:
		_rx_peer.close()
		_rx_bound = false
	_tx_peer.close()


func is_external_fc_active() -> bool:
	if not enabled or not _rx_bound:
		return false
	return (Time.get_ticks_msec() - _last_rx_time_ms) < 500


func step_bridge(
	sim_time_s: float,
	position: Vector3,
	linear_velocity: Vector3,
	angular_velocity: Vector3,
	rotation_euler: Vector3,
	tof_m: float
) -> void:
	if not enabled:
		return

	var payload: Dictionary = {
		"timestamp": sim_time_s,
		"imu": {
			"gyro": [angular_velocity.x, angular_velocity.y, angular_velocity.z],
			"rpy": [rotation_euler.x, rotation_euler.y, rotation_euler.z],
		},
		"position": [position.x, position.y, position.z],
		"velocity": [linear_velocity.x, linear_velocity.y, linear_velocity.z],
		"rangefinder_m": tof_m,
	}
	var raw: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	_tx_peer.put_packet(raw)
	packets_sent += 1

	if _rx_bound:
		while _rx_peer.get_available_packet_count() > 0:
			var pkt: PackedByteArray = _rx_peer.get_packet()
			var parsed: Variant = JSON.parse_string(pkt.get_string_from_utf8())
			if parsed is Dictionary and parsed.has("motors"):
				var motors: Variant = parsed["motors"]
				if motors is Array and motors.size() >= 4:
					for i in range(4):
						last_motor_commands[i] = clampf(float(motors[i]), 0.0, 1.0)
					_last_rx_time_ms = Time.get_ticks_msec()
					packets_received += 1


func _exit_tree() -> void:
	_close_sockets()
