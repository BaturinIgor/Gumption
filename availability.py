import json,create_purchases as cp
asc=cp.Client(); app="6838479482"
def have():
    r=asc.request("GET",f"/v1/apps/{app}/appAvailabilityV2")
    if r.status_code!=200: print("availability now:",r.status_code); return None
    d,_=asc.get_all(f"/v2/appAvailabilities/{r.json()['data']['id']}/territoryAvailabilities",{"include":"territory"})
    return {t["relationships"]["territory"]["data"]["id"]:t for t in d if t.get("relationships",{}).get("territory",{}).get("data")}
h=have()
if h:
    cn=h.get("CHN")
    if cn and cn["attributes"]["available"]:
        r=asc.request("PATCH",f"/v1/territoryAvailabilities/{cn['id']}",data=json.dumps({"data":{"type":"territoryAvailabilities","id":cn["id"],"attributes":{"available":False}}})); print("patch",r.status_code,"" if r.ok else cp.describe(r))
else:
    ts,_=asc.get_all("/v1/territories"); ids=[t["id"] for t in ts]
    body={"data":{"type":"appAvailabilities","attributes":{"availableInNewTerritories":True},"relationships":{"app":{"data":cp.ref("apps",app)},"territoryAvailabilities":{"data":[{"type":"territoryAvailabilities","id":"${%s}"%t} for t in ids]}}},
     "included":[{"type":"territoryAvailabilities","id":"${%s}"%t,"attributes":{"available":t!="CHN"},"relationships":{"territory":{"data":cp.ref("territories",t)}}} for t in ids]}
    r=asc.request("POST","/v2/appAvailabilities",data=json.dumps(body)); print("create",r.status_code,"" if r.ok else cp.describe(r))
h=have() or {}
print("RESULT available:",sum(t["attributes"]["available"] for t in h.values()),"of",len(h),"China:",h["CHN"]["attributes"]["available"] if "CHN" in h else "?")
