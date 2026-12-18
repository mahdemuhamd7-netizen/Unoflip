class_name Protocol
extends RefCounted
## Wire protocol shared by the client (NetClient) and the dedicated server.
## Text WebSocket frames carrying JSON objects: {"t": <type>, ...fields}.
## Clients only ever send *intents*; the server owns all game state.

const VERSION := 1
const DEFAULT_PORT := 8910
const MAX_MESSAGE_BYTES := 4096
const MAX_NAME_LENGTH := 20
const MAX_ROOM_NAME_LENGTH := 24
const ROOM_CODE_LENGTH := 6
const ROOM_CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" # no 0/O/1/I
const AVATAR_COUNT := 12

# --- client -> server ---------------------------------------------------
const HELLO := "hello"               # {v, key?, token?, name, avatar}
const CREATE_ROOM := "create_room"   # {name, max_players, public}
const JOIN_ROOM := "join_room"       # {code}
const LEAVE_ROOM := "leave_room"     # {}
const LIST_ROOMS := "list_rooms"     # {}
const QUICK_MATCH := "quick_match"   # {}
const CANCEL_QUICK := "cancel_quick" # {}
const KICK := "kick"                 # {key} (also removes a bot)
const ADD_BOT := "add_bot"           # {level} host only, before the match
const START_GAME := "start_game"     # {}
const ACTION := "action"             # {action: GameAction without "player"}
const CHAT := "chat"                 # {kind: "quick"|"emoji", id}
const MUTE := "mute"                 # {key, muted}
const PING := "ping"                 # {}

# --- server -> client ---------------------------------------------------
const WELCOME := "welcome"           # {key, token, room?}
const ERROR := "error"               # {code, req?}
const ROOM_STATE := "room_state"     # {room}
const ROOM_LIST := "room_list"       # {rooms}
const LEFT_ROOM := "left_room"       # {reason: "left"|"kicked"|"closed"}
const QUEUE_STATE := "queue_state"   # {searching}
const MATCH_UPDATE := "match_update" # {seq, events, view, full}
const ACTION_REJECTED := "action_rejected" # {error}
const CHAT_MSG := "chat_msg"         # {from, kind, id}
const PLAYER_STATUS := "player_status" # {key, connected, bot}
const PONG := "pong"                 # {}

# --- error codes (also translation keys) ---------------------------------
const ERR_BAD_MESSAGE := "NET_ERR_BAD_MESSAGE"
const ERR_VERSION := "NET_ERR_VERSION"
const ERR_NOT_AUTHENTICATED := "NET_ERR_NOT_AUTHENTICATED"
const ERR_RATE_LIMIT := "NET_ERR_RATE_LIMIT"
const ERR_ROOM_NOT_FOUND := "NET_ERR_ROOM_NOT_FOUND"
const ERR_ROOM_FULL := "NET_ERR_ROOM_FULL"
const ERR_ROOM_STARTED := "NET_ERR_ROOM_STARTED"
const ERR_ALREADY_IN_ROOM := "NET_ERR_ALREADY_IN_ROOM"
const ERR_NOT_IN_ROOM := "NET_ERR_NOT_IN_ROOM"
const ERR_NOT_HOST := "NET_ERR_NOT_HOST"
const ERR_NOT_ENOUGH_PLAYERS := "NET_ERR_NOT_ENOUGH_PLAYERS"
const ERR_NO_MATCH := "NET_ERR_NO_MATCH"
const ERR_BAD_CHAT := "NET_ERR_BAD_CHAT"
const ERR_REPLACED := "NET_ERR_REPLACED" # same account connected elsewhere

## Predefined chat: only ids travel on the wire, so no free text and no abuse.
const QUICK_CHAT: Array[String] = [
	"CHAT_HELLO", "CHAT_GOOD_LUCK", "CHAT_NICE", "CHAT_HURRY",
	"CHAT_OOPS", "CHAT_THANKS", "CHAT_WELL_PLAYED", "CHAT_REMATCH",
	"CHAT_HAHA", "CHAT_WAIT", "CHAT_WATCH_OUT", "CHAT_LUCKY",
]
## Text fallbacks; the game shows its own colour pictures
## (assets/ui/emoji/e<N>.png) for these ids.
const EMOJIS: Array[String] = ["😀", "😂", "😎", "😮", "😡", "😭", "😜", "😍", "👍", "🔥", "🎉", "❤"]


static func encode(msg: Dictionary) -> String:
	return JSON.stringify(msg)


## Returns {} for anything that is not a JSON object with a string "t".
## `max_len` guards the server against oversized client messages; server ->
## client updates can be larger (big hands), so clients pass 0 (no limit).
static func decode(text: String, max_len: int = 0) -> Dictionary:
	if max_len > 0 and text.length() > max_len:
		return {}
	var json := JSON.new() # parse() does not log errors for garbage input
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = json.data
	if typeof(d.get("t")) != TYPE_STRING:
		return {}
	return d


static func clean_name(raw: Variant, max_len: int) -> String:
	var s := str(raw).strip_escapes()
	# Remove invisible direction overrides / zero-width characters that can
	# disguise a name (e.g. make it look like another player's).
	for cp in [0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
			0x2066, 0x2067, 0x2068, 0x2069, 0xFEFF]:
		s = s.replace(String.chr(cp), "")
	s = s.strip_edges()
	if s.length() > max_len:
		s = s.substr(0, max_len)
	return s


static func valid_chat(kind: String, id: int) -> bool:
	if kind == "quick":
		return id >= 0 and id < QUICK_CHAT.size()
	if kind == "emoji":
		return id >= 0 and id < EMOJIS.size()
	if kind == "throw": # id = emoji * THROW_SEATS + target seat
		return id >= 0 and id < EMOJIS.size() * THROW_SEATS
	return false


const THROW_SEATS := 8
