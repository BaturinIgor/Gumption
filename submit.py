"""Send 1.0.0 to App Review: only the given build, only when every purchase is ready.
Release stays manual after approval. Usage: submit.py <build number>"""
import json
import sys
import time

import create_purchases as cp
from create_purchases import describe, problems, ref

APP, BUILD = "6838479482", sys.argv[1]
asc = cp.Client()


def stop(why):
    print("STOP", why)
    sys.exit(1)


def state_of():
    g, _ = asc.get_all(f"/v1/apps/{APP}/subscriptionGroups")
    subs, _ = asc.get_all(f"/v1/subscriptionGroups/{g[0]['id']}/subscriptions")
    iaps, _ = asc.get_all(f"/v1/apps/{APP}/inAppPurchasesV2")
    return subs, iaps


build = None
for _ in range(90):
    builds, _x = asc.get_all("/v1/builds", {"filter[app]": APP, "filter[version]": BUILD})
    build = next((b for b in builds if b["attributes"]["processingState"] == "VALID"), None)
    if build:
        break
    time.sleep(20)
if not build:
    stop(f"build {BUILD} is not processed")
print("build", BUILD, "ready")

for _ in range(40):
    subs, iaps = state_of()
    states = {x["attributes"]["productId"]: x["attributes"]["state"] for x in subs + iaps}
    if all(s in ("READY_TO_SUBMIT", "DEVELOPER_ACTION_NEEDED") for s in states.values()):
        break
    time.sleep(15)
print("purchases", states)
for x in iaps:
    if x["attributes"]["state"] == "MISSING_METADATA":
        i = x["id"]
        print("  attributes", {k: v for k, v in x["attributes"].items() if k != "reviewNote"})
        for what, path in (("localizations", f"/v2/inAppPurchases/{i}/inAppPurchaseLocalizations"), ("price", f"/v2/inAppPurchases/{i}/iapPriceSchedule"),
                           ("availability", f"/v2/inAppPurchases/{i}/inAppPurchaseAvailability"), ("shot", f"/v2/inAppPurchases/{i}/appStoreReviewScreenshot")):
            r = asc.request("GET", path)
            d = r.json().get("data") if r.status_code == 200 else None
            print("  ", what, r.status_code, len(d) if isinstance(d, list) else (d or {}).get("attributes") and {k: v for k, v in d["attributes"].items() if k in ("assetDeliveryState", "fileName", "availableInNewTerritories")})
if len(states) != 3 or not all(s in ("READY_TO_SUBMIT", "DEVELOPER_ACTION_NEEDED") for s in states.values()):
    stop("a purchase is not ready")

versions, _ = asc.get_all(f"/v1/apps/{APP}/appStoreVersions", {"filter[platform]": "IOS"})
version = next(v for v in versions if v["attributes"]["versionString"] == "1.0.0")
print("version", version["attributes"].get("appVersionState"), version["attributes"].get("releaseType"))
r = asc.request("PATCH", f"/v1/appStoreVersions/{version['id']}/relationships/build", data=json.dumps({"data": ref("builds", build["id"])}))
if r.status_code != 204:
    stop("attach build: " + describe(r))
open_ones, _ = asc.get_all("/v1/reviewSubmissions", {"filter[app]": APP, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})
sub = open_ones[0] if open_ones else asc.create("reviewSubmissions", {"platform": "IOS"}, {"app": ref("apps", APP)}, "review submission")
if not sub:
    stop("no submission")
items, _ = asc.get_all(f"/v1/reviewSubmissions/{sub['id']}/items")
if not items:
    asc.create("reviewSubmissionItems", {}, {"reviewSubmission": ref("reviewSubmissions", sub["id"]),
                                              "appStoreVersion": ref("appStoreVersions", version["id"])}, "add version")
if problems:
    stop("version not accepted: " + " | ".join(problems))
for s in subs:
    if s["attributes"]["state"] in ("READY_TO_SUBMIT", "DEVELOPER_ACTION_NEEDED"):
        asc.create("subscriptionSubmissions", {}, {"subscription": ref("subscriptions", s["id"])}, s["attributes"]["productId"])
for i in iaps:
    if i["attributes"]["state"] in ("READY_TO_SUBMIT", "DEVELOPER_ACTION_NEEDED"):
        asc.create("inAppPurchaseSubmissions", {}, {"inAppPurchaseV2": ref("inAppPurchases", i["id"])}, i["attributes"]["productId"])
if problems:
    # Leave no half-made draft behind: the version page can't be edited while it sits in one.
    for item in asc.get_all(f"/v1/reviewSubmissions/{sub['id']}/items")[0]:
        print("draft item removed", asc.request("DELETE", f"/v1/reviewSubmissionItems/{item['id']}").status_code)
    print("version", asc.request("GET", f"/v1/appStoreVersions/{version['id']}").json()["data"]["attributes"].get("appVersionState"))
    stop("purchases not attached: " + " | ".join(problems))
r = asc.request("PATCH", f"/v1/reviewSubmissions/{sub['id']}", data=json.dumps({"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}}))
print("SUBMIT", r.status_code, r.json()["data"]["attributes"].get("state") if r.status_code == 200 else describe(r))
sys.exit(0 if r.status_code == 200 else 1)
