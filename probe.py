import create_purchases as cp
asc=cp.Client(); APP="6838479482"
v,_=asc.get_all(f"/v1/apps/{APP}/appStoreVersions",{"filter[platform]":"IOS"})
for x in v:
    b=asc.request("GET",f"/v1/appStoreVersions/{x['id']}/build").json().get("data"); a=x["attributes"]
    print("version",a["versionString"],a.get("appVersionState"),a.get("releaseType"),"build",b and b["attributes"]["version"])
for s in asc.get_all("/v1/reviewSubmissions",{"filter[app]":APP,"filter[platform]":"IOS"})[0]:
    it,_=asc.get_all(f"/v1/reviewSubmissions/{s['id']}/items"); print("submission",s["attributes"].get("state"),s["attributes"].get("submittedDate"),"items",len(it),[i["attributes"].get("state") for i in it])
g,_=asc.get_all(f"/v1/apps/{APP}/subscriptionGroups")
for x in asc.get_all(f"/v1/subscriptionGroups/{g[0]['id']}/subscriptions")[0]+asc.get_all(f"/v1/apps/{APP}/inAppPurchasesV2")[0]: print("purchase",x["attributes"]["productId"],x["attributes"]["state"])
