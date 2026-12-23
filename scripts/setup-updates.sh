#!/bin/bash
# Run once on your Mac to turn on automatic updates. No Apple Developer account needed.
# Makes the update key in your Keychain, copies it, and opens the GitHub page to paste it into.
set -euo pipefail
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
curl -fsSL https://github.com/sparkle-project/Sparkle/releases/download/2.8.1/Sparkle-2.8.1.tar.xz | tar -xJ -C "$work"
echo "If your Mac asks about the Keychain, choose Allow."
"$work/bin/generate_keys" >/dev/null   # makes one, or finds the one already in your Keychain
"$work/bin/generate_keys" -x "$work/key" >/dev/null
# Marked as a password, so clipboard histories leave it out.
osascript -l JavaScript - "$work/key" >/dev/null <<'JS'
function run(argv) {
  ObjC.import("AppKit")
  const key = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null)
  const board = $.NSPasteboard.generalPasteboard
  board.clearContents
  board.setStringForType(key, "public.utf8-plain-text")
  board.setStringForType("", "org.nspasteboard.ConcealedType")
}
JS
open "https://github.com/vannaenae/Ulti-notch/settings/secrets/actions/new"
cat <<'TEXT'

The key is copied. On the GitHub page that just opened:
  Name:    SPARKLE_PRIVATE_KEY
  Secret:  press Command-V
  Then click "Add secret".

Never share the key: whoever has it can send updates to everyone's Mac.
It also stays in your Keychain as "Private key for signing Sparkle updates".
Keep this Mac backed up: without the key, installed copies can't be updated.
TEXT
