class_name Http
extends RefCounted
## HTTP GET over one kept connection, blocking: run it in a thread (InstallJob, Worker). Unlike HTTPRequest it asks
## for parts of a file (Range), so a download goes on from where it broke off, and it hands the body over as it comes.
##
## `error` of an answer: "" or "offline" (no way to the host), "interrupted" (the answer broke off), "cancelled",
## "http" (the status says so), "write" (the sink would not take the data), "refused" (an address it does not go to).

const MAX_REDIRECTS := 6
const HEADERS: PackedStringArray = ["User-Agent: DirectionDownClient", "Accept: */*"]
const CHUNK := 1 << 18
## Where it goes, over https only. Downloads of GitHub redirect to its own *.githubusercontent.com.
const HOSTS := ["github.com", "api.github.com"]
const HOSTS_UNDER := ".githubusercontent.com"

## Seconds without a single byte after which an answer counts as broken off.
var timeout := 20.0
## Returns true to give up.
var cancelled := Callable()

var _client: HTTPClient
var _origin := ""
## Address -> where it redirected to, so that the parts of one file do not ask GitHub each time.
var _moved: Dictionary = {}


## options: "from"/"to" (a part of the file, `to` not included, -1 to the end), "headers", "sink"
## (func(bytes) -> bool; without it the body is in the answer), "expect" (the status must be 200, or 206 for a part).
## Returns {"status", "headers" (names in lower case), "body", "error", "received"}.
func fetch(url: String, options: Dictionary = {}) -> Dictionary:
	var at: String = _moved.get(url, url)
	var answer := _follow(at, options)
	# A signed address runs out: ask where the file is once more.
	if at != url and answer.error == "http" and int(answer.status) in [401, 403, 404, 410]:
		_moved.erase(url)
		answer = _follow(url, options)
	if answer.error == "" and str(answer.get("final", url)) != url:
		_moved[url] = answer.final
	return answer


func close() -> void:
	if _client:
		_client.close()
	_client = null
	_origin = ""


func _follow(url: String, options: Dictionary) -> Dictionary:
	for i in MAX_REDIRECTS:
		# Each step: a redirect too may not lead elsewhere.
		if not allowed(url):
			return _fail("refused", 0)
		var answer := _once(url, options)
		if int(answer.status) in [301, 302, 303, 307, 308]:
			var to := str(answer.headers.get("location", ""))
			if to == "":
				break
			if not to.begins_with("http"):
				var parts := split(url)
				to = parts.origin + (to if to.begins_with("/") else "/" + to)
			url = to
			continue
		answer.final = url
		return answer
	return _fail("http", 0)


## Whether the client asks `url` at all: https of GitHub, or the address it was pointed at itself (github.json or
## the command line: a mirror, a test). What a list or a manifest names never widens this.
static func allowed(url: String) -> bool:
	var parts := split(url)
	if parts.is_empty():
		return false
	for own: String in [ClientConfig.web, ClientConfig.api, ClientConfig.mods_api]:
		if own != "" and split(own).get("origin") == parts.origin:
			return true
	var host: String = parts.host.to_lower()
	if not parts.tls or parts.port != 443 or RegEx.create_from_string("^[a-z0-9.-]+$").search(host) == null:
		return false
	return host in HOSTS or host.ends_with(HOSTS_UNDER)


## {"origin": "https://host:port", "tls", "host", "port", "path"}, {} for no web address.
static func split(url: String) -> Dictionary:
	var scheme := url.get_slice("://", 0).to_lower()
	if scheme not in ["http", "https"] or "://" not in url:
		return {}
	var rest := url.substr(scheme.length() + 3)
	var slash := rest.find("/")
	var host := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var port := 443 if scheme == "https" else 80
	if ":" in host:
		port = int(host.get_slice(":", 1))
		host = host.get_slice(":", 0)
	return {"origin": "%s://%s:%d" % [scheme, host, port], "tls": scheme == "https", "host": host, "port": port,
		"path": path}


func _once(url: String, options: Dictionary) -> Dictionary:
	var parts := split(url)
	if parts.is_empty():
		return _fail("offline", 0)
	var headers := HEADERS.duplicate()
	headers.append_array(options.get("headers", []))
	var from := int(options.get("from", 0))
	var to := int(options.get("to", -1))
	if from > 0 or to >= 0:
		headers.append("Range: bytes=%d-%s" % [from, "" if to < 0 else str(to - 1)])
	# The kept connection may have been closed by the other side meanwhile: then once more over a new one.
	for attempt in 2:
		var kept: bool = _origin == parts.origin and _client != null \
			and _client.get_status() == HTTPClient.STATUS_CONNECTED
		if not kept:
			var error := _connect(parts)
			if error != "":
				return _fail(error, 0)
		if _client.request(HTTPClient.METHOD_GET, parts.path, headers) != OK:
			close()
			continue
		var status := _wait([HTTPClient.STATUS_REQUESTING])
		if status == "cancelled":
			close()
			return _fail(status, 0)
		if status == "" and _client.has_response():
			return _answer(options)
		close()
		if not kept:
			return _fail("interrupted", 0)
	return _fail("interrupted", 0)


func _answer(options: Dictionary) -> Dictionary:
	var code := _client.get_response_code()
	var headers: Dictionary = {}
	var raw := _client.get_response_headers_as_dictionary()
	for name: String in raw:
		headers[name.to_lower()] = str(raw[name])
	var length := _client.get_response_body_length()
	var sink: Callable = options.get("sink", Callable())
	var good := code == 200 or code == 206
	# A server that ignores Range sends the whole file: what was not asked for is let go by.
	var skip := int(options.get("from", 0)) if code == 200 else 0
	var left := -1
	if code == 200 and int(options.get("to", -1)) >= 0:
		left = int(options.to) - int(options.get("from", 0))
	var body := PackedByteArray()
	var received := 0
	var quiet := Time.get_ticks_msec()
	while _client.get_status() == HTTPClient.STATUS_BODY:
		if cancelled.is_valid() and cancelled.call():
			close()
			return _fail("cancelled", code)
		_client.poll()
		var chunk := _client.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() - quiet > int(timeout * 1000.0):
				break
			OS.delay_msec(4)
			continue
		quiet = Time.get_ticks_msec()
		received += chunk.size()
		if skip > 0:
			var drop := mini(skip, chunk.size())
			skip -= drop
			chunk = chunk.slice(drop)
		if left >= 0:
			chunk = chunk.slice(0, left)
			left -= chunk.size()
		if chunk.is_empty():
			continue
		if not sink.is_valid() or not good:
			body.append_array(chunk)
		elif not sink.call(chunk):
			close()
			return _fail("write", code)
	var complete := received >= length if length >= 0 else _client.get_status() != HTTPClient.STATUS_CONNECTION_ERROR
	if _client.get_status() != HTTPClient.STATUS_CONNECTED:
		close()
	var error := ""
	if not complete:
		error = "interrupted"
	elif code >= 400:
		error = "http"
	return {"status": code, "headers": headers, "body": body, "error": error, "received": received}


func _connect(parts: Dictionary) -> String:
	close()
	_client = HTTPClient.new()
	_client.read_chunk_size = CHUNK
	var proxy := OS.get_environment("HTTPS_PROXY" if parts.tls else "HTTP_PROXY")
	if proxy != "" and parts.host not in ["127.0.0.1", "localhost"]:
		var at := split(proxy)
		if not at.is_empty():
			if parts.tls:
				_client.set_https_proxy(at.host, at.port)
			else:
				_client.set_http_proxy(at.host, at.port)
	if _client.connect_to_host(parts.host, parts.port, TLSOptions.client() if parts.tls else null) != OK:
		return "offline"
	var waited := _wait([HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING])
	if waited != "":
		return waited if waited == "cancelled" else "offline"
	if _client.get_status() != HTTPClient.STATUS_CONNECTED:
		return "offline"
	_origin = parts.origin
	return ""


## Polls while the connection is in one of `states`. "" once it left them, "cancelled" or "offline" (too long).
func _wait(states: Array) -> String:
	var since := Time.get_ticks_msec()
	while _client.get_status() in states:
		if cancelled.is_valid() and cancelled.call():
			return "cancelled"
		if Time.get_ticks_msec() - since > int(timeout * 1000.0):
			return "offline"
		_client.poll()
		OS.delay_msec(3)
	return ""


static func _fail(error: String, status: int) -> Dictionary:
	return {"status": status, "headers": {}, "body": PackedByteArray(), "error": error, "received": 0}
