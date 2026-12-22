#!/bin/bash
# make-appcast.sh <zip> <download url>: signs the zip with the update key and writes appcast.xml.
# Needs SPARKLE_PRIVATE_KEY, VERSION (v1.2.3) and BUILD, which must grow with every release.
set -euo pipefail
tool="$(find build/SourcePackages/artifacts -path '*bin/sign_update' -not -path '*old_dsa*' | head -1)"
signature="$("$tool" --ed-key-file - "$1" <<< "$SPARKLE_PRIVATE_KEY")" # sparkle:edSignature="…" length="…"
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Ulti Notch</title>
    <item>
      <title>${VERSION#v}</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>${VERSION#v}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.6</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/vannaenae/Ulti-notch/releases</sparkle:fullReleaseNotesLink>
      <enclosure url="$2" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
xmllint --noout appcast.xml
