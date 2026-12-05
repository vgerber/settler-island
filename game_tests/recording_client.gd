class_name SiRecordingClient
extends SiClient
## Records sent actions instead of writing to a socket.

var sent: Array[SiAction] = []
var messages: Array[SiClientMessage] = []


func send_act(action: SiAction) -> int:
	sent.append(action)
	return sent.size()


## Lobby messages never reach a socket either.
func send_message(message: SiClientMessage) -> int:
	messages.append(message)
	return messages.size()
