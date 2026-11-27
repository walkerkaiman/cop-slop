# Verify OSM coverage for Tampa play-zone bbox (design decision 3).
# bbox: ~6km N-S x ~10km E-W: Westshore + downtown + Ybor + I-4 corridor east.
import json, urllib.request, urllib.parse

BBOX = (27.915, -82.535, 27.970, -82.425)  # S,W,N,E
s,w,n,e = BBOX
q = f"""
[out:json][timeout:120];
area(3600030821)->.t;  # placeholder not used; bbox below
(
  way["highway"](s,w,n,e);
  way["building"](s,w,n,e);
  node["highway"](s,w,n,e);
);
out count;
"""
data = urllib.parse.urlencode({'data': q}).encode()
req = urllib.request.Request('https://overpass-api.de/api/interpreter', data=data)
r = json.load(urllib.request.urlopen(req, timeout=180))
print(json.dumps(r.get('count', r), indent=2))
