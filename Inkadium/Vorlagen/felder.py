# Bricht ab, wenn beim Speichern Felder verloren gingen (App neuer als dieses Werkzeug).
import json,sys
def keys(o,acc):
    if isinstance(o,dict):
        for k,v in o.items():
            if len(k)<30: acc.add(k)
            keys(v,acc)
    elif isinstance(o,list):
        for v in o: keys(v,acc)
    return acc
a,b=(keys(json.load(open(p+'/Bibliothek.json')),set()) for p in sys.argv[1:3])
if a-b: sys.exit('Felder gingen verloren: %s' % (a-b))
