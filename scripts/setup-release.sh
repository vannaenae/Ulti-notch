#!/bin/bash
# Run once on your Mac. Stores what GitHub needs to sign, notarise and update Ulti Notch.
# Everything goes straight from this Mac into GitHub's encrypted secrets.
set -euo pipefail
REPO="vannaenae/Ulti-notch"
command -v gh >/dev/null || { echo "Install the GitHub tool first:  brew install gh"; exit 1; }
gh auth status >/dev/null 2>&1 || gh auth login

echo "1/3  Your Developer ID certificate"
echo "     In Keychain Access → My Certificates, right-click 'Developer ID Application: …',"
echo "     choose Export, save it as a .p12 file and give it a password."
echo "     None there? Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application."
read -rp "     Drag the .p12 file here and press Return: " p12
p12="$(eval echo "$p12")"
read -rsp "     Its password: " p12pass; echo
openssl pkcs12 -in "$p12" -passin "pass:$p12pass" -nokeys -legacy 2>/dev/null | grep -q "Developer ID Application" ||
  openssl pkcs12 -in "$p12" -passin "pass:$p12pass" -nokeys 2>/dev/null | grep -q "Developer ID Application" ||
  { echo "That file or password didn't open, or it isn't a Developer ID Application certificate."; exit 1; }
base64 -i "$p12" | gh secret set DEVELOPER_ID_P12 -R "$REPO"
printf %s "$p12pass" | gh secret set DEVELOPER_ID_P12_PASSWORD -R "$REPO"

echo "2/3  Your Apple account, for notarisation"
echo "     Make an app-specific password at https://account.apple.com → Sign-In and Security."
read -rp "     Apple ID email: " apple_id
read -rp "     Team ID (10 characters, at https://developer.apple.com/account): " team
read -rsp "     App-specific password: " app_password; echo
xcrun notarytool history --apple-id "$apple_id" --team-id "$team" --password "$app_password" >/dev/null ||
  { echo "Apple didn't accept those details."; exit 1; }
printf %s "$apple_id" | gh secret set APPLE_ID -R "$REPO"
printf %s "$team" | gh secret set APPLE_TEAM_ID -R "$REPO"
printf %s "$app_password" | gh secret set APPLE_APP_PASSWORD -R "$REPO"

echo "3/3  The update key"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
curl -fsSL https://github.com/sparkle-project/Sparkle/releases/download/2.8.1/Sparkle-2.8.1.tar.xz | tar -xJ -C "$work"
"$work/bin/generate_keys" >/dev/null   # makes one, or finds the one already in your Keychain
"$work/bin/generate_keys" -x "$work/key"
gh secret set SPARKLE_PRIVATE_KEY -R "$REPO" < "$work/key"
gh variable set SPARKLE_PUBLIC_KEY -R "$REPO" --body "$("$work/bin/generate_keys" -p)"

echo "Done. The update key also stays in your Keychain as 'Private key for signing Sparkle updates'."
echo "Keep that Mac backed up: without the key, installed copies can't be updated."
