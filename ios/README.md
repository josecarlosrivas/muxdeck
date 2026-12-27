# muxdeck for iOS

A small native shell for muxdeck cloud, for iPhone (folding ones included) and
iPad. It signs in, lists the machines claimed on the account, and opens a
machine's deck in a web view. The deck itself is served by each machine, so
deck changes arrive without an app update.

- **Sign in** runs in the system browser sheet against `cloud.muxdeck.app/?app=1`,
  where the account's passkeys already work. The page hands back a device token
  through `muxdeck://signin#token=...`; the app keeps it in the Keychain.
- **Machines** come from `GET /api/daemons`, using a session minted from the
  device token on each refresh.
- **Connect** sets the relay's client cookie for `<name>.muxdeck.app` in the web
  view's cookie store and loads the relay address top-level, so the page and
  its sockets are first-party.
- **Layout**: narrow screens show the machine list and the deck in turn; wide
  screens (700 pt and up) dock the list beside the deck. The deck keeps its
  place in the view tree across both, so folding or unfolding does not reload
  the terminal. One floating button goes back to the list (narrow) or shows and
  hides it (wide); it can be dragged out of the way.
- **Sign out** revokes the device token on the server and clears the web view's
  data. Account management, deletion included, is the account page.

## Build

On a Mac with Xcode and XcodeGen:

    cd ios && xcodegen                    # writes Muxdeck.xcodeproj and Muxdeck/Info.plist
    ./shoot.sh <simulator udid> <tag>     # build, run, screenshot each screen on example data
    ./device.sh <device udid>             # signed development build onto a paired device
    ./testflight.sh                       # release archive, uploaded to TestFlight

`-example true` as a launch argument runs on example data with no account;
`-screen deck` opens the first machine. In debug builds `-deck <url>` points
that machine at any deck, e.g. a daemon on the Mac itself
(`DECK_URL=http://127.0.0.1:8300 ./shoot.sh ...`).

Signing: with `ASC_KEY_ID` and `ASC_ISSUER_ID` set in `~/.muxdeck-ios.env` and
the key at `~/.appstoreconnect/private_keys/AuthKey_<key id>.p8`, the scripts
sign with an App Store Connect API key. `testflight.sh` also needs an app
record for the bundle id; it signs with the local Apple Distribution
certificate and a profile that `asc_profile.py` creates through the API. The
build number is the upload time.

Notes:
- A folding iPhone simulator has two displays; `shoot.sh` captures both. It
  starts folded, so the inside capture is black unless it is unfolded by hand.
  An iPad simulator shows the wide arrangement.
- `device.sh` and `testflight.sh` must run inside the logged-in desktop
  session; signing needs the login keychain.
