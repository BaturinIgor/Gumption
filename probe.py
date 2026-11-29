import json,create_purchases as cp
asc=cp.Client(); APP="6838479482"
for s in asc.get_all("/v1/reviewSubmissions",{"filter[app]":APP,"filter[platform]":"IOS"})[0]:
    r=asc.request("GET",f"/v1/reviewSubmissions/{s['id']}/items"); d=r.json().get("data",[])
    print("SUB",s["attributes"]["state"],len(d))
    for i in d: print("  item",i["attributes"],{k:v.get("data") for k,v in i.get("relationships",{}).items() if v.get("data")},list(i.get("relationships",{})))
r=asc.request("GET",f"/v1/reviewSubmissions?filter[app]={APP}&include=nope"); print("includes:",cp.describe(r)[:500])
r=asc.request("GET",f"/v1/reviewSubmissions/{s['id']}/items?include=nope"); print("item includes:",cp.describe(r)[:900])
g=asc.get_all(f"/v1/apps/{APP}/subscriptionGroups")[0][0]; sub=asc.get_all(f"/v1/subscriptionGroups/{g['id']}/subscriptions")[0][0]; iap=asc.get_all(f"/v1/apps/{APP}/inAppPurchasesV2")[0][0]
print("sub rel",list(sub.get("relationships",{}))); print("iap rel",list(iap.get("relationships",{})))
for p in(f"/v1/subscriptions/{sub['id']}/versions",f"/v2/inAppPurchases/{iap['id']}/versions",f"/v1/subscriptionGroups/{g['id']}/versions"):
    r=asc.request("GET",p); print(p.split('/')[2],r.status_code,[(x["type"],x["id"],x["attributes"]) for x in r.json().get("data",[])] if r.status_code==200 else cp.describe(r)[:160])
