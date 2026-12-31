# CalZoom

Adds **Zoom Meeting** to the suggestions in Apple Calendar. In an event’s Location, type `zoom` and choose it. A new Zoom meeting is added to the event as its video call. Addresses are still suggested, and an event can have both.

Each link is a new meeting with no Zoom invitees. Deleting the event does not delete the Zoom meeting.

## Set up

Needs macOS 26 or later.

1. Move `CalZoom.app` to Applications and open it. To build it yourself, run `./install.sh`, which needs Apple’s Command Line Tools.
2. Click **Sign In**. If your school or company uses its own sign-in, choose **SSO** and enter its Zoom address. For a saved password, click the field and choose Edit → AutoFill → Passwords….

Google blocks its sign-in page inside other apps, so a Zoom account that uses Google needs a Zoom password or SSO.

## Manage

Open CalZoom to see the account, sign out, open your Zoom meetings or settings, and check for updates. It has no Dock or menu bar icon while its window is closed. Calendar opens it when needed.

- **Signing in again:** CalZoom renews its Zoom session by itself. If Zoom wants a password or two-step login, the sign-in window opens when you choose Zoom Meeting. Calendar waits 20 seconds, then shows a message. Click **Try Again** after signing in.
- **Updates:** [Sparkle](https://sparkle-project.org) checks daily, and CalZoom installs the update while its window is closed.
- **Removing:** sign out, which deletes the saved session. Then quit CalZoom and move it to the Trash.

## Release

Change `VERSION`, commit, and run `./release.sh`. It signs the update with the Sparkle key in your Mac’s keychain, and installed copies accept only updates signed with that key. To keep a copy of the key, run `vendor/sparkle-*/bin/generate_keys -x <file>` and store the file somewhere private.

## Code

- `Extension/Provider.swift` is Apple’s video call extension for Calendar. It runs in a sandbox and asks the app for a link.
- `Sources/Server.swift` answers it. Links pass between them, never cookies. Other programs you run could also ask it for a meeting.
- `Sources/Zoom.swift` sends the same requests as Zoom’s scheduling page. They are not a published Zoom API, so a Zoom update could break them.
- `Sources/SignIn.swift` holds the sign-in window and the saved session. `Sources/Setup.swift` is the app’s window. `Sources/Updater.swift` decides when Sparkle installs a release. `build.sh` downloads Sparkle.
- `tests/run.sh` runs the offline tests.
