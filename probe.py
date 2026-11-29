import json,time,sys,create_purchases as cp
asc=cp.Client(); APP="6838479482"
def show():
    v=asc.get_all(f"/v1/apps/{APP}/appStoreVersions",{"filter[platform]":"IOS"})[0]
    s=asc.get_all("/v1/reviewSubmissions",{"filter[app]":APP,"filter[platform]":"IOS"})[0]
    print("version",[(x["attributes"]["versionString"],x["attributes"].get("appVersionState"),x["attributes"].get("releaseType")) for x in v],"submissions",[x["attributes"]["state"] for x in s]); return v,s
v,s=show()
t=[x for x in s if x["attributes"]["state"] in("WAITING_FOR_REVIEW","IN_REVIEW")]
if len(v)!=1 or v[0]["attributes"].get("appVersionState") not in("WAITING_FOR_REVIEW","IN_REVIEW") or len(t)!=1: print("STOP unexpected state, nothing cancelled"); sys.exit(1)
r=asc.request("PATCH",f"/v1/reviewSubmissions/{t[0]['id']}",data=json.dumps({"data":{"type":"reviewSubmissions","id":t[0]["id"],"attributes":{"canceled":True}}})); print("cancel",r.status_code,"" if r.ok else cp.describe(r))
for _ in range(20):
    time.sleep(10); v,s=show()
    if v[0]["attributes"].get("appVersionState") not in("WAITING_FOR_REVIEW","IN_REVIEW"): break
g=asc.get_all(f"/v1/apps/{APP}/subscriptionGroups")[0]
for x in asc.get_all(f"/v1/subscriptionGroups/{g[0]['id']}/subscriptions")[0]+asc.get_all(f"/v1/apps/{APP}/inAppPurchasesV2")[0]: print("purchase",x["attributes"]["productId"],x["attributes"]["state"])
