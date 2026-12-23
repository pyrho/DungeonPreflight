#!/usr/bin/env python3
"""Build Data.lua for Dungeon Preflight from ForeverDB dungeon pages.

Input: the innerText of each foreverdb.net/dungeon/<areaid>-<slug> page, saved as
<areaid>.txt in the folder given on the command line, plus map_links.json (the
"Show on map" anchors captured from those pages, used to map a zone name to its
Forever uiMapID).

Usage: python3 tools/build_data.py <pages-dir> > Data.lua
"""
import json, re, sys, os

DIR = sys.argv[1] if len(sys.argv) > 1 else "."
# Every dungeon the index lists, taken from all_dungeons.json ("/dungeon/<area>-<slug>").
# The key is the slug without its area id; Core.lua holds the short aliases (/dp bfd).


def manifest():
    path = os.path.join(DIR, "all_dungeons.json")
    out = {}
    if os.path.exists(path):
        for href in json.load(open(path)):
            slug = href.split("/")[-1]
            area = slug.split("-")[0]
            out[area] = "-".join(slug.split("-")[1:])
    return out


def zone_map():
    z2i = {}
    p = os.path.join(DIR, "map_links.json")
    if not os.path.exists(p):
        return z2i
    links = json.load(open(p))
    for _slug, pairs in links.items():
        for text, href in pairs:
            m = re.search(r"/maps/(\d+)", href or "")
            if not m:
                continue
            mid = int(m.group(1))
            t = (text or "").strip()
            m2 = re.match(r"^(?:Entrance:\s*)?(.*?),\s*([A-Z][A-Za-z' ]*?)"
                          r"(?:,\s*at [A-Z][A-Za-z' ]*?)?\s*\((-?\d+\.?\d*),\s*(-?\d+\.?\d*)\)", t)
            if m2:
                z2i.setdefault(m2.group(2).strip(), mid)
                continue
            m3 = re.match(r"^(?:Entrance:\s*)([A-Z][A-Za-z' ]*?)\s*\((-?\d+\.?\d*),\s*(-?\d+\.?\d*)\)", t)
            if m3:
                z2i.setdefault(m3.group(1).strip(), mid)
    return z2i


Z2I = zone_map()

# ---------------------------------------------------------------- QuestieDB join
QDB = {}
_qpath = os.path.join(DIR, "qdb.json")
if os.path.exists(_qpath):
    QDB = json.load(open(_qpath))
QQUESTS = QDB.get("quests", {})


def qdb_by_name():
    out = {}
    for qid, row in QQUESTS.items():
        out.setdefault(row["n"], []).append((int(qid), row))
    return out


QBYNAME = qdb_by_name()
AREA2MAP = {}


def near(a, b, tol=0.8):
    return a is not None and b is not None and abs(a - b) <= tol


def best_qid(name, lvl=None, x=None, y=None):
    """QuestieDB id for a foreverdb quest record: by name, then level, then giver coords."""
    cands = QBYNAME.get(name)
    if not cands:
        return None
    if len(cands) == 1:
        return cands[0][0]

    def score(item):
        _qid, row = item
        s = 0
        if lvl and row.get("l") and abs(row["l"] - lvl) <= 1:
            s += 2
        if near(x, row.get("x"), 1.0) and near(y, row.get("y"), 1.0):
            s += 4
        return s

    return sorted(cands, key=score, reverse=True)[0][0]


def pre_record(name):
    """A pickup record for a chain pre-quest, taken from QuestieDB."""
    for qid, row in (QBYNAME.get(name) or []):
        if row.get("x") is None or row.get("z") is None:
            continue
        uimap = AREA2MAP.get(int(row["z"]))
        if not uimap:
            continue
        pre = [p for p in (row.get("pre") or []) if p and p != name]
        return {"n": name, "l": row.get("l") or 0, "s": "B", "r": row.get("r") or 0,
                "c": None, "i": qid,
                "t": {"map": uimap, "x": row["x"], "y": row["y"], "npc": row.get("gn")},
                "h": "same", "p": pre[0] if pre else None, "chain": True}
    return None


def q(s):
    return '"%s"' % s.replace("\\", "\\\\").replace('"', '\\"')


def stop(v):
    if not isinstance(v, dict) or v.get("inside") or "map" not in v:
        return "nil"
    out = "{z=%d,x=%.1f,y=%.1f" % (v["map"], v["x"], v["y"])
    if v.get("npc"):
        out += ",n=%s" % q(v["npc"])
    return out + "}"


def parse_quests(text):
    i = text.find("Where to pick up each quest")
    body = text[i:] if i > 0 else ""
    for stopmark in ["\nComments", "\nCommon questions", "\nSources\n"]:
        j = body.find(stopmark)
        if j > 0:
            body = body[:j]
    blocks = re.split(r"\n(?=\S[^\n]*\nLEVEL \d+\n)", body)
    quests = []
    for b in blocks:
        m = re.match(r"^(\S[^\n]*)\nLEVEL (\d+)\n(.*)$", b, re.S)
        if not m:
            continue
        name, lvl, rest = m.group(1).strip(), int(m.group(2)), m.group(3)
        head = "\n".join(rest.split("\n")[:6]).upper()
        side = "B"
        if "ALLIANCE" in head and "HORDE" not in head:
            side = "A"
        elif "HORDE" in head and "ALLIANCE" not in head:
            side = "H"
        giver = handin = None
        g = re.search(r"Get it from:\s*(.+)", rest)
        if g:
            gl = g.group(1).strip()
            if not gl.startswith("unknown"):
                mc = re.match(r"^([^,]+?),\s*(.+?)(?:,\s*at [^()]+?)?\s*\((\d+\.?\d*),\s*(\d+\.?\d*)\)", gl)
                if mc:
                    giver = {"npc": mc.group(1).strip(), "zone": mc.group(2).strip(),
                             "x": float(mc.group(3)), "y": float(mc.group(4))}
                else:
                    giver = {"npc": re.split(r"[,.]", gl)[0].strip(), "inside": True}
        h = re.search(r"Hand it in to:\s*(.+)", rest)
        hl = h.group(1).strip() if h else ""
        if hl.startswith("the same NPC"):
            handin = "same"
        elif hl:
            mc = re.match(r"^([^,]+?),\s*(.+?)(?:,\s*at [^()]+?)?\s*\((\d+\.?\d*),\s*(\d+\.?\d*)\)", hl)
            if mc:
                handin = {"npc": mc.group(1).strip(), "zone": mc.group(2).strip(),
                          "x": float(mc.group(3)), "y": float(mc.group(4))}
        if not handin and "Hand it in to the same NPC" in rest:
            handin = "same"
        for v in (giver, handin):
            if isinstance(v, dict) and v.get("zone") in Z2I:
                v["map"] = Z2I[v["zone"]]
        req = re.search(r"Requires level (\d+)", rest)
        cls = re.search(r"·\s*([A-Z][a-z]+) only", rest)
        pre = re.search(r"first:\s*([^\n·]+)", rest)
        quests.append({"n": name, "l": lvl, "s": side, "r": int(req.group(1)) if req else 0,
                       "c": cls.group(1) if cls else None,
                       "p": pre.group(1).strip() if pre else None,
                       "t": giver, "h": handin or "same"})
    return quests


def main():
    # pass 1: read every dungeon page
    dungeons = []
    for area, key in manifest().items():
        path = os.path.join(DIR, area + ".txt")
        if not os.path.exists(path):
            continue
        text = open(path).read()
        m = re.search(r"Dungeons & raids\n([^\n]+)\n", text)
        name = m.group(1).strip() if m else key
        lv = re.search(r"LEVELS\n(\d+)[–-](\d+)", text)
        lvl = (int(lv.group(1)), int(lv.group(2))) if lv else (0, 0)
        ent = re.search(r"Entrance:\s*([A-Z][A-Za-z' ]*?)\s*\((\d+\.?\d*),\s*(\d+\.?\d*)\)", text)
        es = "nil"
        if ent and Z2I.get(ent.group(1).strip()):
            es = "{z=%d,x=%.1f,y=%.1f}" % (Z2I[ent.group(1).strip()],
                                           float(ent.group(2)), float(ent.group(3)))
        seen, recs = set(), []
        for r in parse_quests(text):
            k = (r["n"], r["s"], (r["t"] or {}).get("npc") if isinstance(r["t"], dict) else None)
            if k in seen:
                continue
            seen.add(k)
            recs.append(r)
        dungeons.append({"key": key, "name": name, "lvl": lvl, "ent": es, "recs": recs})

    # pass 2: QuestieDB ids and the Classic-area -> Forever-uiMap join
    for d in dungeons:
        for r in d["recs"]:
            t = r["t"] if isinstance(r["t"], dict) else None
            qid = best_qid(r["n"], r["l"], (t or {}).get("x"), (t or {}).get("y"))
            r["i"] = qid
            row = QQUESTS.get(str(qid)) if qid else None
            if row and isinstance(t, dict) and t.get("map") and row.get("z"):
                AREA2MAP.setdefault(int(row["z"]), t["map"])

    # pass 3: chain pre-quests as real pickups (one level, when their giver is outside)
    for d in dungeons:
        have = {r["n"] for r in d["recs"]}
        extra = []
        for r in list(d["recs"]):
            if not r.get("p") or r["p"] in have:
                continue
            pre = pre_record(r["p"])
            if pre:
                extra.append(pre)
                have.add(pre["n"])
        d["recs"] += extra

    # emit
    lines = []
    for d in sorted(dungeons, key=lambda x: x["lvl"][0]):
        body = []
        for r in d["recs"]:
            h = r["h"]
            hs = '"same"' if h == "same" else ('"inside"' if isinstance(h, dict) and h.get("inside") else stop(h))
            body.append('      {n=%s,l=%d,s="%s",r=%d,c=%s,i=%s,t=%s,h=%s,p=%s%s},' % (
                q(r["n"]), r["l"], r["s"], r["r"], q(r["c"]) if r.get("c") else "nil",
                r.get("i") or "nil", stop(r["t"]), hs,
                q(r["p"]) if r.get("p") else "nil",
                ",chain=true" if r.get("chain") else ""))
        lines.append('    { key="%s", n=%s, lvl={%d,%d}, ent=%s, q={' % (
            d["key"], q(d["name"]), d["lvl"][0], d["lvl"][1], d["ent"]))
        lines += body
        lines.append("    }},")
    print("local _, ns = ...\n")
    print("-- Dungeon Preflight data, generated by tools/build_data.py from foreverdb.net dungeon pages")
    print("-- (client-extracted Forever data) joined with QuestieDB's Forever quest/NPC tables for")
    print("-- quest ids and chain pre-quest givers. Fields: n=quest name, l=lvl, s=side (A/H/B),")
    print("-- r=required level, c=class-only, i=quest id, p=prerequisite quest name,")
    print("-- t=take stop {z=uiMapID,x,y,n=npc}, h=hand-in: \"same\" | \"inside\" | {z,x,y,n},")
    print("-- chain=true marks a pre-quest added from the chain.\n")
    print("ns.PLAN_DATA = {")
    print("\n".join(lines))
    print("}")

    if os.environ.get("QR_DEBUG"):
        import sys as _sys
        print("QQUESTS %d AREAS %s" % (len(QQUESTS), json.dumps(AREA2MAP)), file=_sys.stderr)
        print("CHAIN " + json.dumps([r["n"] for d2 in dungeons for r in d2["recs"] if r.get("chain")]), file=_sys.stderr)


if __name__ == "__main__":
    main()
