# Chooses build 3, fills in the review notes and turns sign-in off. Never submits. The log is public: prints states and whether fields are filled, no personal details.
import base64, json, os, time, urllib.error, urllib.request, jwt
now = int(time.time())
token = jwt.encode({"iss": os.environ["ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                   base64.b64decode(os.environ["KEY_P8"]).decode(), algorithm="ES256", headers={"kid": os.environ["KEY_ID"]})
def get(path):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, headers={"Authorization": "Bearer " + token})
    try: return json.load(urllib.request.urlopen(req, timeout=30))
    except urllib.error.HTTPError as e: print("  ", e.code, path.split("?")[0], [x.get("code") for x in json.load(e).get("errors", [])]); return {"data": None}
def data(path): return get(path)["data"] or []
def filled(a, keys): return {k: bool(a.get(k)) if not isinstance(a.get(k), bool) else a[k] for k in keys}
A = "6850917750"; app = data(f"/v1/apps/{A}"); a = app["attributes"]
def patch(path, body):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, json.dumps({"data": body}).encode(),
        {"Authorization": "Bearer " + token, "Content-Type": "application/json"}, method="PATCH")
    try: print("CHANGED", path.split("/")[2], urllib.request.urlopen(req, timeout=30).status)
    except urllib.error.HTTPError as e: print("REFUSED", path.split("/")[2], e.code, [(x.get("code"), x.get("detail")) for x in json.load(e).get("errors", [])])
[v] = [v for v in data(f"/v1/apps/{A}/appStoreVersions") if v["attributes"]["platform"] == "MAC_OS" and v["attributes"]["versionString"] == "1.0.0"]
assert a["bundleId"] == "com.soulspce.UltiNotch" and v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"
[b3] = [b for b in data(f"/v1/builds?filter[app]={A}&limit=20") if b["attributes"]["version"] == "3"]
patch(f"/v1/appStoreVersions/{v['id']}/relationships/build", {"type": "builds", "id": b3["id"]})
r = data(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
if r: patch(f"/v1/appStoreReviewDetails/{r['id']}", {"type": "appStoreReviewDetails", "id": r["id"], "attributes": {"notes": open("scripts/tmp/notes.txt").read(), "demoAccountRequired": False}})
else: print("REFUSED no review details yet")
for l in data(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations"):
    t = l["attributes"]; print("TEXT description as agreed:", (t["description"] or "").strip() == open("scripts/tmp/description.txt").read().strip(), "| keywords:", t["keywords"], "|", t["supportUrl"], "|", t["marketingUrl"])
    for s in data(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets"):
        print("SHOTS", [x["attributes"]["fileName"] for x in data(f"/v1/appScreenshotSets/{s['id']}/appScreenshots")])
print("APP", a["bundleId"], "content rights:", a.get("contentRightsDeclaration"))
for b in data(f"/v1/builds?filter[app]={A}&sort=-uploadedDate&limit=5"):
    d = data(f"/v1/builds/{b['id']}/buildBetaDetail")
    print("BUILD", b["attributes"]["version"], b["attributes"]["processingState"], "encryption:", b["attributes"]["usesNonExemptEncryption"],
          "TestFlight:", d and d["attributes"]["internalBuildState"])
for g in data(f"/v1/apps/{A}/betaGroups"):
    print("GROUP internal:", g["attributes"]["isInternalGroup"], "all builds:", g["attributes"].get("hasAccessToAllBuilds"), "testers:", len(data(f"/v1/betaGroups/{g['id']}/betaTesters")))
for i in data(f"/v1/apps/{A}/appInfos"):
    print("INFO", i["attributes"].get("state") or i["attributes"].get("appStoreState"), "age rating:", i["attributes"].get("appStoreAgeRating"))
    c = data(f"/v1/appInfos/{i['id']}/primaryCategory"); print("  category:", c and c["id"])
    r = data(f"/v1/appInfos/{i['id']}/ageRatingDeclaration"); print("  age questions unanswered:", r and [k for k, v in r["attributes"].items() if v is None])
    for l in data(f"/v1/appInfos/{i['id']}/appInfoLocalizations"):
        print("  ", l["attributes"]["locale"], l["attributes"]["name"], filled(l["attributes"], ["subtitle", "privacyPolicyUrl"]))
for v in data(f"/v1/apps/{A}/appStoreVersions"):
    t = v["attributes"]; b = data(f"/v1/appStoreVersions/{v['id']}/build")
    print("VERSION", t["platform"], t["versionString"], t.get("appVersionState") or t["appStoreState"], "release:", t["releaseType"], "copyright:", bool(t["copyright"]), "build:", b and b["attributes"]["version"])
    for l in data(f"/v1/appStoreVersions/{v['id']}/appStoreVersionLocalizations"):
        print("  ", l["attributes"]["locale"], filled(l["attributes"], ["description", "keywords", "supportUrl", "marketingUrl"]))
        for s in data(f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets"):
            print("    screenshots", s["attributes"]["screenshotDisplayType"], [x["attributes"]["assetDeliveryState"]["state"] for x in data(f"/v1/appScreenshotSets/{s['id']}/appScreenshots")])
    d = data(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
    print("  review contact:", d and filled(d["attributes"], ["contactFirstName", "contactLastName", "contactPhone", "contactEmail", "notes", "demoAccountRequired"]))
p = data(f"/v1/apps/{A}/appPriceSchedule"); print("PRICE set:", bool(p) and len(data(f"/v1/appPriceSchedules/{A}/manualPrices")))
print("AVAILABILITY set:", bool(data(f"/v1/apps/{A}/appAvailabilityV2")))
print("SUBMISSIONS", [s["attributes"]["state"] for s in data(f"/v1/reviewSubmissions?filter[app]={A}&filter[platform]=MAC_OS")])
