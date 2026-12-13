class_name ErrorText
extends RefCounted
## The one place that turns server error codes and connection trouble into the plain sentences players read. The
## server's own `message` is for logs only.

const FALLBACK := "Something went wrong. Please try again."
const SERVER_UNREACHABLE := "The server can't be reached. Check the address and try again."
const CONNECTION_LOST := "Lost the connection to the server."
const SIGN_IN_EXPIRED := "The sign-in has expired. Sign in again."
const UPGRADE_LOST := "The guest session is gone, so there is nothing to save. Play as a guest again first."
const SIGNED_OUT := "Signed out."
const GUESTS_DISABLED := "This server takes signed-in players only."

static var _sentences := {
	SiErrorCodeInvalidMessage: "Something went wrong on our side. Please try again.",
	SiErrorCodeMessageTooLarge: "That was too much to send at once.",
	SiErrorCodeRateLimited: "That was a bit fast. Wait a moment and try again.",
	SiErrorCodeTakenOver: "You signed in from another window, so this one was closed.",
	SiErrorCodeInvalidToken: "Your sign-in is no longer valid. Sign in again.",
	SiErrorCodeAccountsDisabled: "This server does not take accounts.",
	SiErrorCodeGuestsDisabled: GUESTS_DISABLED,
	SiErrorCodeAccountAlreadyLinked: "That account already belongs to another player.",
	SiErrorCodeInvalidName: "Names need 1 to %d visible characters." % SiLimits.MAX_USER_NAME_CHARS,
	SiErrorCodeInvalidLobbyName: "Table names need 1 to %d visible characters." % SiLimits.MAX_LOBBY_NAME_CHARS,
	SiErrorCodeInvalidSeatCount: "This server does not host tables of that size. Choose fewer seats.",
	SiErrorCodeScenariosDisabled: "This server has not opened the scenario maps yet. Choose the Classic map.",
	SiErrorCodeTideModeDisabled: "This server has not opened Tide and Watchfires yet. Choose the classic mode.",
	SiErrorCodeInvalidPointsToWin: "That number of points is not allowed.",
	SiErrorCodeInvalidTurnSeconds: "That turn time is not allowed.",
	SiErrorCodeLobbyNotFound: "That table is gone.",
	SiErrorCodeLobbyFull: "That table is full.",
	SiErrorCodeGameAlreadyStarted: "That game has already started.",
	SiErrorCodeWrongPassword: "That password is not right.",
	SiErrorCodeAlreadyInLobby: "You are already at a table.",
	SiErrorCodeNotInLobby: "You are not at a table.",
	SiErrorCodeNotOwner: "Only the host can do that.",
	SiErrorCodeSeatsNotFilled: "Every seat needs a player before the game can start.",
	SiErrorCodeNoGame: "There is no game running at this table.",
	SiErrorCodeLimitReached: "The server is full for now. Try again later.",
	SiErrorCodeInternal: "Something went wrong on our side. Please try again.",
	SiErrorCodeGame: "That move is not allowed.",
}


static func sentence(code: SiErrorCode) -> String:
	if code == null:
		return FALLBACK
	return _sentences.get(code.get_script(), FALLBACK)


## Joining a lobby failed for a reason that belongs to that lobby's row, not to the whole app.
static func is_join_problem(code: SiErrorCode) -> bool:
	return code is SiErrorCodeWrongPassword or code is SiErrorCodeLobbyFull or code is SiErrorCodeLobbyNotFound \
		or code is SiErrorCodeGameAlreadyStarted or code is SiErrorCodeAlreadyInLobby


## Creating a lobby failed because of a choice in the form, which the form says itself.
static func is_create_problem(code: SiErrorCode) -> bool:
	return code is SiErrorCodeInvalidSeatCount or code is SiErrorCodeInvalidLobbyName \
		or code is SiErrorCodeInvalidPointsToWin or code is SiErrorCodeInvalidTurnSeconds or code is SiErrorCodeScenariosDisabled \
		or code is SiErrorCodeTideModeDisabled
