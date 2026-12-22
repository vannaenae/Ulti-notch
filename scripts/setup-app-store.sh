#!/bin/bash
# Run once on your Mac. Stores what GitHub needs to upload Ulti Notch to App Store Connect.
# Everything goes straight from this Mac into GitHub's encrypted secrets.
set -euo pipefail
REPO="vannaenae/Ulti-notch"
command -v gh >/dev/null || { echo "Install the GitHub tool first:  brew install gh"; exit 1; }
gh auth status >/dev/null 2>&1 || gh auth login

echo "An App Store Connect key"
echo "  Open https://appstoreconnect.apple.com/access/integrations/api"
echo "  Team Keys → +. Name it 'GitHub', access Admin (Apple only signs for Admin keys)."
echo "  Download it. Apple lets you download it once."
read -rp "  Drag the .p8 file here and press Return: " p8
p8="${p8%"${p8##*[![:space:]]}"}"; p8="${p8//\\ / }"
[ -f "$p8" ] && grep -q "BEGIN PRIVATE KEY" "$p8" || { echo "That isn't an App Store Connect key file."; exit 1; }
read -rp "  Key ID (beside the key's name): " key_id
read -rp "  Issuer ID (above the list of keys): " issuer
read -rp "  Team ID (10 characters, at https://developer.apple.com/account): " team
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "A Team ID has 10 letters and digits."; exit 1; }
xcrun notarytool history --key "$p8" --key-id "$key_id" --issuer "$issuer" >/dev/null ||
  { echo "Apple didn't accept that key."; exit 1; }

base64 -i "$p8" | gh secret set APP_STORE_KEY_P8 -R "$REPO"
printf %s "$key_id" | gh secret set APP_STORE_KEY_ID -R "$REPO"
printf %s "$issuer" | gh secret set APP_STORE_ISSUER_ID -R "$REPO"
printf %s "$team" | gh secret set APPLE_TEAM_ID -R "$REPO"
echo "Done. Upload from GitHub → Actions → App Store → Run workflow."
