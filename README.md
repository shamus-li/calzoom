# CalZoom

Adds **Zoom Meeting** to the suggestions in Apple Calendar. In an event’s Location, type `zoom` and choose it. A new Cornell Zoom meeting is added to the event as its video call. Addresses are still suggested, and an event can have both.

Each link is a new meeting with no Zoom invitees. Deleting the event does not delete the Zoom meeting.

## Set up

1. Run `./install.sh`. It needs Apple’s Command Line Tools.
2. Click **Sign In** and use your Cornell account. For a saved password, click the field and choose Edit → AutoFill → Passwords….

CalZoom has no Dock or menu bar icon. Calendar opens it when needed.

## Maintain

- **Signing in:** CalZoom renews its Zoom session by itself. If Cornell wants a password or two-step login, the sign-in window opens when you choose Zoom Meeting. Calendar waits 20 seconds, then shows a message. Click **Try Again** after signing in.
- **Updating:** run `./install.sh` again.

## Remove

1. Quit CalZoom in Activity Monitor and move it from Applications to the Trash.
2. In Keychain Access, delete the item named `CalZoom`.
3. Delete the `local.calzoom` items in `~/Library/Caches`, `WebKit`, `HTTPStorages` and `Preferences`.

## Code

- `Extension/Provider.swift` is Apple’s video call extension for Calendar. It runs in a sandbox and asks the app for a link.
- `Sources/Server.swift` answers it. Links pass between them, never cookies. Other programs you run could also ask it for a meeting.
- `Sources/Zoom.swift` sends the same requests as Zoom’s scheduling page. They are not a published Zoom API, so a Zoom update could break them.
- `Sources/SignIn.swift` holds the sign-in window and the saved session. `Sources/Setup.swift` is the setup window.
- `tests/run.sh` runs the offline tests.
