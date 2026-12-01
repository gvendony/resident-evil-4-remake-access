# Converts aimap_export JSON (navmesh triangle group) into the compact files
# the mod reads: data/nav/<MapName>.json with parallel arrays x, y, z and the
# neighbour lists n (0-based triangle indices; links into other groups dropped).
import json, glob, os, sys
src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), 'out')
dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), '..', '..', 'data', 'nav')
os.makedirs(dst, exist_ok=True)
for f in sorted(glob.glob(os.path.join(src, '*.ainvm.*.json'))):
    d = json.load(open(f))
    tri = next((g for g in d['groups'] if g['type'] == 'ContentGroupTriangle'), {'nodes': []})['nodes']
    if not tri: continue
    # Map boundary nodes follow the triangles in the index space (index N + k):
    # they connect separate parts of the mesh (stairs or a ladder to another
    # floor, a drop). Kept as extra nodes; "c" marks them.
    bnd = next((g for g in d['groups'] if g['type'] == 'ContentGroupMapBoundary'), {'nodes': []})['nodes']
    nodes = tri + bnd
    N = len(nodes)
    out = {'name': d['name'], 'source': d['path'], 'triangles': len(tri),
           'x': [round(t['x'], 2) for t in nodes], 'y': [round(t['y'], 2) for t in nodes],
           'z': [round(t['z'], 2) for t in nodes],
           'n': [[l for l in t['links'] if l < N] for t in nodes],
           'c': list(range(len(tri), N)),
           # bounding box of the triangles, to pick the map quickly
           'box': [min(t['x'] for t in tri) - 5, min(t['z'] for t in tri) - 5,
                   max(t['x'] for t in tri) + 5, max(t['z'] for t in tri) + 5]}
    json.dump(out, open(os.path.join(dst, d['name'] + '.json'), 'w'), separators=(',', ':'))
    print(d['name'], N)
