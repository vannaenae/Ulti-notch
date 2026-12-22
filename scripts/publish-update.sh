#!/bin/bash
# Signs the zip with the update key and points installed apps at it.
set -euo pipefail
ZIP="$1"
tool="$(find build/SourcePackages/artifacts -path '*bin/sign_update' -not -path '*old_dsa*' | head -1)"
signature="$("$tool" --ed-key-file - "$ZIP" <<< "$SPARKLE_PRIVATE_KEY")" # sparkle:edSignature="…" length="…"
url="https://github.com/$GITHUB_REPOSITORY/releases/download/$VERSION/$ZIP"
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Ulti Notch</title>
    <item>
      <title>${VERSION#v}</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$GITHUB_RUN_NUMBER</sparkle:version>
      <sparkle:shortVersionString>${VERSION#v}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.6</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$GITHUB_REPOSITORY/releases</sparkle:fullReleaseNotesLink>
      <enclosure url="$url" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
xmllint --noout appcast.xml
gh release view updates >/dev/null 2>&1 || gh release create updates --prerelease --title "Update feed" --notes "Read by the app to find new versions. Download the app from the newest release instead."
gh release upload updates appcast.xml --clobber
