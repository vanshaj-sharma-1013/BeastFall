extends RefCounted
## Test apps on a phone find the server on a PC in the same Wi-Fi by calling out to everybody there
## (server/src/finder.js answers). Release apps never do this: they use the address in
## data/online_rules.json.

const PORT := 8079
const QUESTION := "beastfall?"


## Returns an address like "http://192.168.1.5:8080", or "" when nobody answers.
static func find(tree: SceneTree) -> String:
	var udp := PacketPeerUDP.new()
	udp.set_broadcast_enabled(true)
	if udp.bind(0) != OK:
		return ""
	var places := ["255.255.255.255"]
	for address: String in IP.get_local_addresses():
		var parts := address.split(".")
		if parts.size() == 4 and parts[0] in ["10", "172", "192"]:
			places.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]]) # Some phones only let this one through.
	for attempt in 6:
		for place: String in places:
			udp.set_dest_address(place, PORT)
			udp.put_packet(QUESTION.to_utf8_buffer())
		await tree.create_timer(0.25).timeout
		while udp.get_available_packet_count() > 0:
			var answer := udp.get_packet().get_string_from_utf8()
			if answer.begins_with("beastfall "):
				return "http://%s:%d" % [udp.get_packet_ip(), answer.get_slice(" ", 1).to_int()]
	return ""
