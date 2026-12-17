# Stash

A small, fully local clipboard manager for macOS. Open source, no account, no network.

## Use

- Press **⌘⇧V** (or choose **Show History** from the menu bar icon) to open the history at the mouse.
- Type to search. **↑ ↓** to move. **↵** pastes into the app you were in.
- **⌥↵** pastes as plain text (drops fonts and colors).
- **⌘P** pins an item (pins stay at the top and are never trimmed). **⌘⌫** deletes it.

## Privacy

- Copies from password managers are skipped (they mark them with
  `org.nspasteboard.ConcealedType`, see nspasteboard.org).
- Copies made while 1Password, Bitwarden, Keychain Access or Passwords is in front are skipped.
  Change the list with:
  `defaults write local.stash ignoredApps -array com.1password.1password com.apple.Passwords`
- Text that looks like a key (API keys, tokens, JWTs, private keys, or any single long word
  that mixes upper case, lower case and digits) is hidden in the list (`sk-ant…a1b2 ••••`) and
  kept in memory only: it is never saved to disk and is gone when Stash quits. Paste still
  pastes the real value. Pin it to keep it on disk on purpose.
- Optional timer that deletes keys from memory after a number of seconds:
  `defaults write local.stash secretTTL -int 120` (0, the default, keeps them until quit).
- History lives in `~/Library/Application Support/Stash/` (`history.json` and `images/`).
  It keeps the last 200 unpinned items.

## Build

Needs macOS 14+ and Xcode or the Swift toolchain.

```sh
./build.sh          # makes Stash.app
open Stash.app
swift test          # runs the tests
```

On first start, macOS asks for the **Accessibility** permission. Stash needs it to send ⌘V
to the app in front. Without it, picking an item still copies it, and you press ⌘V yourself.

By default the app is signed ad hoc, so macOS forgets the permission after each rebuild.
To keep it, sign with your own identity (list them with `security find-identity -v -p codesigning`):
`SIGN_ID=<identity hash> ./build.sh`. Otherwise, remove Stash from System Settings >
Privacy & Security > Accessibility and add it again after each rebuild.

## Design notes

- Swift Package, AppKit + SwiftUI, no dependencies. `StashCore` holds the history logic and is
  tested. `Stash` is the app: pasteboard polling (0.5 s), Carbon global hotkey, a
  non-activating panel (so focus stays in your app), and ⌘V through `CGEvent`.
- Not done yet: paste stack (paste several items in order), text transforms, launch at login,
  iCloud sync, a settings window.

## Security

Found a way Stash leaks a secret? Please report it in private, see [SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE).
