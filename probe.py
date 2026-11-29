import json,create_purchases as cp
from create_purchases import ref,describe
asc=cp.Client(); APP="6838479482"
subs,_=asc.get_all("/v1/reviewSubmissions",{"filter[app]":APP,"filter[platform]":"IOS"})
for s in subs:
    it,_=asc.get_all(f"/v1/reviewSubmissions/{s['id']}/items"); print("submission",s["attributes"].get("state"),"items",[(i["attributes"].get("state"),sorted(k for k,v in i.get("relationships",{}).items())) for i in it])
g,_=asc.get_all(f"/v1/apps/{APP}/subscriptionGroups"); ss,_=asc.get_all(f"/v1/subscriptionGroups/{g[0]['id']}/subscriptions"); ii,_=asc.get_all(f"/v1/apps/{APP}/inAppPurchasesV2")
for kind,rel,typ,xs in(("subscriptionSubmissions","subscription","subscriptions",ss),("inAppPurchaseSubmissions","inAppPurchaseV2","inAppPurchases",ii)):
    for x in xs:
        r=asc.request("POST",f"/v1/{kind}",data=json.dumps({"data":{"type":kind,"relationships":{rel:{"data":ref(typ,x["id"])}}}})); print("attach",x["attributes"]["productId"],r.status_code,"" if r.status_code==201 else describe(r)[:200])
