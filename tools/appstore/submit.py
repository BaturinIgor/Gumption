"""Send 1.0.0 to App Review with its purchases: only the given build, and only if the version, the
subscription group, both subscriptions and the lifetime purchase are all in the same submission.
Usage: submit.py <build number>"""
import json
import sys

import create_purchases as cp
from create_purchases import describe, ref

APP, BUILD = "6838479482", sys.argv[1]
asc = cp.Client()


def all_(path, **kw):
    return asc.get_all(path, kw or None)[0]


version = next(v for v in all_(f"/v1/apps/{APP}/appStoreVersions", **{"filter[platform]": "IOS"})
               if v["attributes"]["versionString"] == "1.0.0")
print("version", version["attributes"].get("appVersionState"), version["attributes"].get("releaseType"))
build = next((b for b in all_("/v1/builds", **{"filter[app]": APP, "filter[version]": BUILD})
              if b["attributes"]["processingState"] == "VALID"), None)
if not build:
    sys.exit(f"build {BUILD} is not ready")
r = asc.request("PATCH", f"/v1/appStoreVersions/{version['id']}/relationships/build", data=json.dumps({"data": ref("builds", build["id"])}))
if r.status_code != 204:
    sys.exit("attach build: " + describe(r))
group = all_(f"/v1/apps/{APP}/subscriptionGroups")[0]
wanted = [("appStoreVersion", "appStoreVersions", version["id"], "version 1.0.0")]


def latest(path):
    return max(all_(path), key=lambda v: v["attributes"]["version"])["id"]


wanted.append(("subscriptionGroupVersion", "subscriptionGroupVersions", latest(f"/v1/subscriptionGroups/{group['id']}/versions"), "group"))
for s in all_(f"/v1/subscriptionGroups/{group['id']}/subscriptions"):
    wanted.append(("subscriptionVersion", "subscriptionVersions", latest(f"/v1/subscriptions/{s['id']}/versions"), s["attributes"]["productId"]))
for i in all_(f"/v1/apps/{APP}/inAppPurchasesV2"):
    wanted.append(("inAppPurchaseVersion", "inAppPurchaseVersions", latest(f"/v2/inAppPurchases/{i['id']}/versions"), i["attributes"]["productId"]))
assert len(wanted) == 5, wanted

draft = all_("/v1/reviewSubmissions", **{"filter[app]": APP, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})
sub = draft[0] if draft else asc.create("reviewSubmissions", {"platform": "IOS"}, {"app": ref("apps", APP)}, "submission")
ok = not all_(f"/v1/reviewSubmissions/{sub['id']}/items")
for rel, kind, ident, name in wanted if ok else []:
    r = asc.request("POST", "/v1/reviewSubmissionItems", data=json.dumps({"data": {"type": "reviewSubmissionItems", "relationships": {
        "reviewSubmission": {"data": ref("reviewSubmissions", sub["id"])}, rel: {"data": ref(kind, ident)}}}}))
    print("add", name, r.status_code, "" if r.status_code == 201 else describe(r)[:400])
    ok = ok and r.status_code == 201
items = all_(f"/v1/reviewSubmissions/{sub['id']}/items")
if not ok or len(items) != 5:
    for i in items:
        print("draft item removed", asc.request("DELETE", f"/v1/reviewSubmissionItems/{i['id']}").status_code)
    sys.exit("STOP not submitted")
r = asc.request("PATCH", f"/v1/reviewSubmissions/{sub['id']}", data=json.dumps({"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}}))
print("SUBMIT", r.status_code, r.json()["data"]["attributes"].get("state") if r.status_code == 200 else describe(r))
v = asc.request("GET", f"/v1/appStoreVersions/{version['id']}").json()["data"]["attributes"]
b = asc.request("GET", f"/v1/appStoreVersions/{version['id']}/build").json()["data"]["attributes"]
print("NOW version", v.get("appVersionState"), v.get("releaseType"), "build", b["version"], "min iOS", b.get("minOsVersion"), "items", len(all_(f"/v1/reviewSubmissions/{sub['id']}/items")))
for x in all_(f"/v1/subscriptionGroups/{group['id']}/subscriptions") + all_(f"/v1/apps/{APP}/inAppPurchasesV2"):
    print("NOW", x["attributes"]["productId"], x["attributes"]["state"])
sys.exit(0 if r.status_code == 200 else 1)
