import json, copy, hashlib
U = json.load(open('../Data/units.json'))['units']

PAL = {"USA":"nato","Russia":"ru_green","Germany":"de_flecktarn","UK":"uk_green","China":"cn_digital","Japan":"jp_green",
       "France":"fr_ce","Poland":"pl_green","Ukraine":"ua_digital","Israel":"il_sinai","Iran":"ir_desert","Belarus":"by_green","North Korea":"kp_olive"}
PAT = {"cn_digital":"digital","ua_digital":"digital","ru_green":"stripes","il_sinai":"plain","kp_olive":"plain","us_tan":"plain"}
AIRPAL = {"USA":"air_us","Russia":"air_ru_blue","Germany":"air_eu","UK":"air_eu","China":"air_cn","Japan":"air_us","France":"air_eu",
          "Poland":"air_us","Ukraine":"air_ua","Israel":"air_us","Iran":"air_desert","Belarus":"air_ru_grey","North Korea":"air_green"}
HELIPAL = {"USA":"heli_green","Russia":"heli_ru","Germany":"heli_green","UK":"heli_green","China":"heli_grey","Japan":"heli_green",
           "France":"heli_green","Poland":"heli_ru","Ukraine":"heli_ru","Israel":"heli_sand","Iran":"heli_sand","Belarus":"heli_ru","North Korea":"heli_green"}
NAVYPAL = {"USA":"navy_us","Russia":"navy_blue","Germany":"navy_light","UK":"navy_dark","China":"navy_light","Japan":"navy_us","France":"navy_light",
           "Poland":"navy_us","Ukraine":"navy_us","Israel":"navy_dark","Iran":"navy_us","Belarus":"navy_dark","North Korea":"navy_dark"}

def paint(n, pal=None, kind="ground"):
    nation = U[n]['nation']
    if pal is None:
        pal = {"ground":PAL,"air":AIRPAL,"heli":HELIPAL,"navy":NAVYPAL}[kind][nation]
    d = {"palette": pal}
    if pal in PAT: d["pattern"] = PAT[pal]
    d["seed"] = int(hashlib.md5(n.encode()).hexdigest()[:4], 16) % 97
    return d

# ---------------- ground templates ----------------
def mbt(L=0.52, W=0.25, H=0.085, wheels=7, turret="slab", tl=0.24, tw=0.2, th=0.065, tz=0.02, taper=0.12, gun=0.32, gr=0.012,
        evac=True, sleeve=True, era=False, skirt=True, wr=0.03, glacis=0.3, **kw):
    d = {"kind":"ground","gear":"tracks","L":L,"W":W,"H":H,"wheels":wheels,"wheel_r":wr,"skirt":skirt,"glacis":glacis,"era":era,
         "turret":{"type":turret,"l":tl,"w":tw,"h":th,"z":tz,"taper":taper,"rws":kw.pop("rws",False),"bustle":kw.pop("bustle",turret!="cast")},
         "gun":{"len":gun,"r":gr,"evac":evac,"sleeve":sleeve}}
    for k,v in kw.items():
        if k.startswith("t_"): d["turret"][k[2:]] = v
        elif k.startswith("g_"): d["gun"][k[2:]] = v
        else: d[k] = v
    return d

def ifv(L=0.48, W=0.24, H=0.11, wheels=6, tracked=True, axles=4, tl=0.13, tw=0.12, th=0.05, tz=-0.03, tx=0.0, gun=0.17, gr=0.007, atgm=False,
        turret="ifv", nose="wedge", **kw):
    d = {"kind":"ground","gear":"tracks" if tracked else "wheels","L":L,"W":W,"H":H,"glacis":0.25,"rear_door":True,"nose":nose,
         "turret":{"type":turret,"l":tl,"w":tw,"h":th,"z":tz,"x":tx,"taper":0.2,"atgm":atgm,"bustle":False,"cupola":False,"antennas":2},
         "gun":{"len":gun,"r":gr,"brake":False}}
    if tracked: d.update({"wheels":wheels,"wheel_r":0.028,"skirt":kw.pop("skirt",False)})
    else: d.update({"axles":axles,"wheel_r":0.038,"clear":0.05})
    for k,v in kw.items():
        if k.startswith("t_"): d["turret"][k[2:]] = v
        elif k.startswith("g_"): d["gun"][k[2:]] = v
        else: d[k] = v
    return d

def apc(L=0.48, W=0.23, H=0.11, axles=4, tracked=False, wheels=6, nose="boat", rws=True, **kw):
    d = {"kind":"ground","gear":"tracks" if tracked else "wheels","L":L,"W":W,"H":H,"nose":nose,"rear_door":True,"glacis":0.3,
         "turret":{"type":"rws" if rws else "none","z":0.0,"x":0.03}, "gun":{"len":0.07,"r":0.004,"y":0.016,"z":-0.02} if rws else {}}
    if tracked: d.update({"wheels":wheels,"wheel_r":0.028,"skirt":False})
    else: d.update({"axles":axles,"wheel_r":0.038,"clear":0.05})
    d.update(kw)
    return d

def spg(L=0.54, W=0.25, H=0.08, wheels=7, tl=0.26, tw=0.21, th=0.08, tz=0.08, gun=0.38, gr=0.012, elev=12, **kw):
    d = {"kind":"ground","gear":"tracks","L":L,"W":W,"H":H,"wheels":wheels,"wheel_r":0.028,"skirt":False,"glacis":0.25,"engine":"front",
         "turret":{"type":"spg","l":tl,"w":tw,"h":th,"z":tz,"taper":0.08,"bustle":False,"smoke":False},
         "gun":{"len":gun,"r":gr,"brake":True,"evac":True,"elev":elev}}
    for k,v in kw.items():
        if k.startswith("t_"): d["turret"][k[2:]] = v
        elif k.startswith("g_"): d["gun"][k[2:]] = v
        else: d[k] = v
    return d

def truck(L=0.56, W=0.22, H=0.05, axles=3, cab="cabover", cab_l=0.13, cab_h=0.1, bed="flat", wr=0.036, **kw):
    d = {"kind":"ground","gear":"truck","L":L,"W":W,"H":H,"axles":axles,"cab":cab,"cab_l":cab_l,"cab_h":cab_h,"bed":bed,"wheel_r":wr,
         "clear":0.045,"jacks":kw.pop("jacks",True),"panel_z":-L/2+cab_l/2,"panel_y":0.045+cab_h+0.002}
    d["axle_front"] = -L/2 + cab_l*0.55
    d["axle_back"] = L/2 - 0.06
    d.update(kw)
    return d

def launcher_on(d, style="box", rows=2, cols=2, tube_r=0.018, length=0.26, elev=30, z=0.06, y=0.06, pods=1, tz=None, ttype="pedestal", th=0.02, pod_gap=0.0):
    d["turret"] = {"type":ttype,"z":tz if tz is not None else z,"h":th,"cupola":False,"sight":False,"smoke":False,"bustle":False,"antennas":0}
    d["launcher"] = {"style":style,"rows":rows,"cols":cols,"tube_r":tube_r,"len":length,"elev":elev,"y":y,"z":0.0,"pods":pods,"pod_gap":pod_gap}
    d["gun"] = {}
    return d

L = {}
def put(n, d, kind="ground", pal=None):
    assert n in U, n
    d = copy.deepcopy(d)
    d.update({k:v for k,v in paint(n, pal, kind).items() if k not in d})
    L[n] = d

# ---- Main battle tanks ----
put("M1A2 Abrams", mbt(L=0.55, turret="slab", tl=0.27, tw=0.22, th=0.06, taper=0.08, t_chamfer=0.3, gun=0.3, t_rws=True), pal="us_tan")
put("M1A2 SEPv3", mbt(L=0.56, turret="slab", tl=0.28, tw=0.22, th=0.062, taper=0.08, t_chamfer=0.3, gun=0.31, t_rws=True, slat=False, t_antennas=3), pal="us_green")
put("Abrams SEPv3 PL", mbt(L=0.56, turret="slab", tl=0.28, tw=0.22, th=0.062, taper=0.08, t_chamfer=0.3, gun=0.31, t_rws=True))
put("M60A3 Patton", mbt(L=0.5, H=0.1, wheels=6, turret="cast", tl=0.24, tw=0.19, th=0.075, taper=0.25, gun=0.27, gr=0.011, skirt=False, t_cupola_x=0.03, sleeve=False))
put("T-80", mbt(L=0.5, W=0.24, H=0.075, wheels=6, turret="cast", tl=0.2, tw=0.19, th=0.055, taper=0.3, gun=0.3, era=True, skirt_h=0.03, glacis=0.35))
put("T-72B3M", mbt(L=0.48, W=0.24, H=0.075, wheels=6, wr=0.036, turret="cast", tl=0.2, tw=0.19, th=0.055, taper=0.32, gun=0.29, era=True, skirt=True, skirt_h=0.025))
put("T-72B3", mbt(L=0.48, W=0.24, H=0.075, wheels=6, wr=0.036, turret="cast", tl=0.2, tw=0.19, th=0.055, taper=0.32, gun=0.29, era=True, skirt_h=0.028, slat=True))
put("T-72BM", mbt(L=0.48, W=0.24, H=0.075, wheels=6, wr=0.036, turret="cast", tl=0.2, tw=0.19, th=0.056, taper=0.3, gun=0.29, era=True, skirt=False))
put("T-72AMT", mbt(L=0.48, W=0.24, H=0.075, wheels=6, wr=0.036, turret="cast", tl=0.2, tw=0.19, th=0.055, taper=0.3, gun=0.29, era=True, skirt_h=0.03, t_rws=True))
put("T-90M Proryv", mbt(L=0.5, W=0.25, H=0.078, wheels=6, wr=0.035, turret="wedge", tl=0.22, tw=0.2, th=0.06, taper=0.15, t_nose=0.15, gun=0.3, era=True, slat=True))
put("T-14 Armata", mbt(L=0.6, W=0.25, H=0.095, wheels=7, turret="slab", tl=0.26, tw=0.18, th=0.05, taper=0.25, t_chamfer=0.45, gun=0.33, t_cupola=False, t_rws=True, glacis=0.25, skirt_h=0.05))
put("Leopard 2A7", mbt(L=0.55, turret="wedge", tl=0.26, tw=0.21, th=0.065, taper=0.06, t_nose=0.25, gun=0.33, t_rws=True))
put("Leopard 2A8", mbt(L=0.56, turret="wedge", tl=0.27, tw=0.22, th=0.068, taper=0.06, t_nose=0.28, gun=0.34, t_rws=True, t_antennas=3))
put("Leopard 1A5", mbt(L=0.5, W=0.23, H=0.09, wheels=7, turret="slab", tl=0.24, tw=0.19, th=0.07, taper=0.2, t_chamfer=0.35, gun=0.3, gr=0.01, skirt_h=0.03))
put("Challenger 3", mbt(L=0.56, turret="slab", tl=0.26, tw=0.21, th=0.065, taper=0.1, t_chamfer=0.4, gun=0.32, t_rws=True, wheels=6))
put("Challenger 2", mbt(L=0.55, turret="slab", tl=0.26, tw=0.21, th=0.07, taper=0.12, t_chamfer=0.4, gun=0.3, wheels=6, g_brake=False), pal="uk_sand")
put("ZTZ-99A", mbt(L=0.55, turret="wedge", tl=0.24, tw=0.2, th=0.06, taper=0.12, t_nose=0.35, gun=0.32, era=True, wheels=6, wr=0.034))
put("Type 96B", mbt(L=0.5, W=0.24, wheels=6, wr=0.034, turret="wedge", tl=0.22, tw=0.19, th=0.058, taper=0.18, t_nose=0.22, gun=0.3, era=True), pal="cn_desert")
put("Type 15 Light Tank", mbt(L=0.46, W=0.22, H=0.1, wheels=6, turret="slab", tl=0.22, tw=0.18, th=0.06, taper=0.12, t_chamfer=0.35, gun=0.25, gr=0.009, slat=False, t_rws=True))
put("Type 10", mbt(L=0.5, turret="wedge", tl=0.25, tw=0.2, th=0.06, taper=0.1, t_nose=0.12, gun=0.3, wheels=5, wr=0.034))
put("Type 74", mbt(L=0.5, H=0.08, wheels=5, wr=0.036, turret="cast", tl=0.22, tw=0.19, th=0.06, taper=0.3, gun=0.28, gr=0.01, skirt=False))
put("Type 16 MCV", ifv(L=0.54, W=0.24, H=0.1, tracked=False, axles=4, turret="slab", tl=0.22, tw=0.18, th=0.06, tz=0.04, gun=0.28, gr=0.009, t_cupola=True, t_bustle=True, g_evac=True, nose="wedge"))
put("Leclerc XLR", mbt(L=0.53, turret="slab", tl=0.25, tw=0.2, th=0.065, taper=0.12, t_chamfer=0.5, gun=0.32, t_rws=True, wheels=6, slat=True))
put("AMX-30B2", mbt(L=0.5, H=0.09, wheels=5, wr=0.036, turret="cast", tl=0.24, tw=0.18, th=0.065, taper=0.28, gun=0.3, gr=0.01, skirt=False, sleeve=True, evac=False))
put("AMX-10 RC", ifv(L=0.48, W=0.24, H=0.1, tracked=False, axles=3, turret="slab", tl=0.2, tw=0.18, th=0.06, tz=0.02, gun=0.24, gr=0.009, t_bustle=True, g_brake=True, nose="wedge"))
put("K2PL", mbt(L=0.57, turret="wedge", tl=0.27, tw=0.21, th=0.065, taper=0.08, t_nose=0.2, gun=0.33, t_rws=True))
put("PT-91 Twardy", mbt(L=0.48, W=0.24, H=0.075, wheels=6, wr=0.036, turret="cast", tl=0.2, tw=0.19, th=0.056, taper=0.3, gun=0.29, era=True, skirt_h=0.035))
put("T-64BV", mbt(L=0.48, W=0.24, H=0.07, wheels=6, wr=0.026, turret="cast", tl=0.2, tw=0.19, th=0.055, taper=0.3, gun=0.29, era=True, skirt=False))
put("T-84 Oplot", mbt(L=0.5, W=0.25, H=0.075, wheels=6, wr=0.026, turret="slab", tl=0.24, tw=0.2, th=0.058, taper=0.15, t_chamfer=0.35, gun=0.3, era=True, t_bustle=True))
put("Merkava Mk4", mbt(L=0.58, W=0.25, H=0.1, wheels=6, turret="rear", tl=0.28, tw=0.2, th=0.055, tz=0.06, taper=0.12, gun=0.3, engine="front", glacis=0.42, t_rws=True))
put("Merkava Mk5 Barak", mbt(L=0.6, W=0.25, H=0.1, wheels=6, turret="rear", tl=0.3, tw=0.21, th=0.058, tz=0.06, taper=0.1, gun=0.31, engine="front", glacis=0.42, t_rws=True, t_antennas=3))
put("Magach 6", mbt(L=0.5, H=0.1, wheels=6, turret="cast", tl=0.24, tw=0.19, th=0.075, taper=0.25, gun=0.27, era=True, skirt=False, gr=0.011))
put("Karrar", mbt(L=0.5, W=0.25, H=0.078, wheels=6, wr=0.035, turret="wedge", tl=0.22, tw=0.2, th=0.06, taper=0.15, t_nose=0.18, gun=0.3, era=True))
put("Zulfiqar", mbt(L=0.5, W=0.24, H=0.08, wheels=6, turret="slab", tl=0.24, tw=0.2, th=0.06, taper=0.15, t_chamfer=0.35, gun=0.29, skirt=True, skirt_h=0.035))
put("Pokpung-ho", mbt(L=0.54, W=0.24, H=0.08, wheels=6, wr=0.03, turret="cast", tl=0.21, tw=0.19, th=0.06, taper=0.25, gun=0.3, era=True, skirt=False, t_rws=True))
put("Chonma-ho", mbt(L=0.48, W=0.23, H=0.075, wheels=5, wr=0.036, turret="cast", tl=0.2, tw=0.18, th=0.058, taper=0.35, gun=0.26, gr=0.01, skirt=False, evac=True, sleeve=False))
put("Chonma-20", mbt(L=0.56, W=0.25, H=0.085, wheels=7, turret="wedge", tl=0.25, tw=0.2, th=0.058, taper=0.12, t_nose=0.15, gun=0.32, t_rws=True, skirt_h=0.05))

# ---- IFVs ----
put("M2 Bradley", ifv(L=0.48, H=0.12, wheels=6, tl=0.14, tw=0.13, th=0.05, tz=-0.04, tx=0.01, atgm=True, t_atgm_x=-0.085, gun=0.16))
put("BMP-3", ifv(L=0.48, H=0.1, wheels=6, tl=0.14, tw=0.14, th=0.045, tz=-0.02, gun=0.17, g_twin=0.0, turret="cast", t_atgm=False, t_taper=0.35, t_cupola=False))
put("Puma IFV", ifv(L=0.54, W=0.26, H=0.11, wheels=6, tl=0.13, tw=0.12, th=0.04, tz=-0.03, turret="box", atgm=True, t_atgm_x=-0.075, gun=0.19, skirt=True))
put("Warrior IFV", ifv(L=0.48, H=0.11, wheels=6, tl=0.13, tw=0.13, th=0.05, tz=-0.03, turret="slab", gun=0.18, slat=True))
put("ZBD-04A", ifv(L=0.48, H=0.1, wheels=6, tl=0.14, tw=0.13, th=0.045, tz=-0.02, turret="cast", gun=0.17, t_taper=0.3))
put("Type 89 IFV", ifv(L=0.5, H=0.1, wheels=6, tl=0.15, tw=0.14, th=0.05, tz=-0.02, turret="slab", atgm=True, t_atgm_x=-0.085, gun=0.17))
put("VBCI", ifv(L=0.54, W=0.25, H=0.12, tracked=False, axles=4, tl=0.13, tw=0.12, th=0.045, tz=-0.05, gun=0.17, nose="boat"))
put("Borsuk IFV", ifv(L=0.52, H=0.11, wheels=6, tl=0.13, tw=0.12, th=0.04, tz=-0.03, turret="box", atgm=True, t_atgm_x=-0.07, gun=0.18, nose="boat"))
put("BMP-2", ifv(L=0.46, H=0.09, wheels=6, tl=0.14, tw=0.14, th=0.045, tz=-0.02, turret="cast", gun=0.17, g_r=0.006, t_taper=0.35, atgm=True, t_atgm_x=0.0, t_atgm=True))
put("Namer APC", ifv(L=0.58, W=0.25, H=0.12, wheels=6, turret="rws", tz=0.0, gun=0.07, g_r=0.004, g_y=0.016, g_z=-0.02, engine="front", skirt=True, skirt_h=0.05, glacis=0.4))
put("Boraq IFV", ifv(L=0.46, H=0.1, wheels=6, tl=0.14, tw=0.14, th=0.045, tz=-0.02, turret="cast", gun=0.16, t_taper=0.35))
put("BTR-82A", ifv(L=0.5, W=0.23, H=0.1, tracked=False, axles=4, tl=0.1, tw=0.1, th=0.04, tz=-0.08, turret="cast", gun=0.15, g_r=0.006, nose="boat", t_taper=0.4))
put("VTT-323", ifv(L=0.46, H=0.1, wheels=5, tl=0.1, tw=0.1, th=0.045, tz=-0.04, turret="cast", gun=0.12, g_twin=0.012, g_r=0.005, t_taper=0.35))

# ---- APCs ----
put("Stryker ICV", apc(L=0.52, axles=4, slat=True))
put("BTR-90", apc(L=0.54, axles=4, rws=False, turret={"type":"cast","l":0.11,"w":0.11,"h":0.04,"z":-0.07,"taper":0.4,"cupola":False,"bustle":False}, gun={"len":0.15,"r":0.006}))
put("Boxer APC", apc(L=0.56, W=0.25, H=0.13, axles=4, nose="wedge"))
put("Ajax", ifv(L=0.54, W=0.25, H=0.12, wheels=7, tl=0.16, tw=0.15, th=0.055, tz=-0.02, turret="slab", gun=0.2, skirt=True, t_cupola=True))
put("ZBL-08", apc(L=0.5, axles=4, rws=False, turret={"type":"box","l":0.12,"w":0.12,"h":0.04,"z":-0.02,"taper":0.25,"cupola":False,"bustle":False}, gun={"len":0.16,"r":0.006}))
put("Type 96 APC", apc(L=0.5, axles=4, H=0.12, nose="wedge"))
put("VAB", apc(L=0.44, axles=2, H=0.12, nose="wedge"))
put("Rosomak APC", apc(L=0.52, axles=4, rws=False, turret={"type":"box","l":0.13,"w":0.12,"h":0.04,"z":-0.02,"taper":0.2,"cupola":False,"bustle":False}, gun={"len":0.17,"r":0.006}))
put("BTR-4 Bucephalus", apc(L=0.5, axles=4, H=0.12, nose="wedge", rws=False, turret={"type":"box","l":0.1,"w":0.1,"h":0.035,"z":0.0,"taper":0.2,"cupola":False,"bustle":False,"atgm":True,"atgm_x":-0.06}, gun={"len":0.14,"r":0.005}))
put("Eitan AFV", apc(L=0.54, W=0.25, H=0.12, axles=4, nose="wedge", slat=False))
put("Rakhsh APC", apc(L=0.42, axles=2, H=0.1, nose="wedge"))
put("Cayman Armored Car", apc(L=0.4, axles=2, H=0.11, nose="boat"))
put("M-2010 APC", apc(L=0.48, tracked=True, wheels=6, H=0.1, nose="wedge", rws=False, turret={"type":"cast","l":0.1,"w":0.1,"h":0.04,"z":-0.06,"taper":0.4,"cupola":False,"bustle":False}, gun={"len":0.14,"r":0.006}))

# ---- Self-propelled guns ----
put("M109 Paladin", spg(L=0.52, gun=0.36, g_evac=True, tz=0.07))
put("2S19 Msta", spg(L=0.56, th=0.085, gun=0.42, tz=0.07, g_brake=True))
put("PzH 2000", spg(L=0.58, W=0.26, th=0.09, gun=0.46, tz=0.09, t_taper=0.05, skirt=True))
put("AS90", spg(L=0.54, th=0.085, gun=0.4, tz=0.07))
put("PLZ-05", spg(L=0.56, th=0.085, gun=0.42, tz=0.08))
put("Type 99 SPH", spg(L=0.56, th=0.09, gun=0.44, tz=0.08))
put("AHS Krab", spg(L=0.56, th=0.085, gun=0.43, tz=0.07))
put("M109 Doher", spg(L=0.52, gun=0.34, tz=0.07))
put("Raad-2", spg(L=0.52, gun=0.34, tz=0.07, t_taper=0.15))
put("Koksan M1989", spg(L=0.56, th=0.04, tl=0.2, gun=0.5, gr=0.013, tz=0.08, t_type="open", elev=20))
put("2S5 Giatsint", spg(L=0.54, th=0.04, tl=0.2, gun=0.42, tz=0.1, t_type="open", elev=15))
put("CAESAR", launcher_on(truck(L=0.58, axles=3, cab="bonnet", cab_l=0.15), "box", 1, 1, 0.01, 0.0, 0, 0.1) if False else None) if False else None
# CAESAR: truck with an open gun mount on the back.
d = truck(L=0.6, axles=3, cab="bonnet", cab_l=0.16)
d["turret"] = {"type":"open","z":0.14,"y":0.08,"l":0.14,"w":0.14,"h":0.04,"cupola":False,"sight":False,"smoke":False,"bustle":False,"antennas":0}
d["gun"] = {"len":0.42,"r":0.011,"brake":True,"elev":8,"y":0.03,"z":0.0}
put("CAESAR", d)
d = truck(L=0.66, axles=4, cab="cabover", cab_l=0.14, cab_h=0.1)
d["turret"] = {"type":"box","z":0.14,"y":0.08,"l":0.18,"w":0.16,"h":0.06,"taper":0.15,"cupola":False,"sight":True,"smoke":False,"bustle":False,"antennas":1}
d["gun"] = {"len":0.4,"r":0.011,"brake":True,"elev":10}
put("2S22 Bohdana", d)

# ---- Rocket artillery ----
put("M142 HIMARS", launcher_on(truck(L=0.54, axles=3, cab="cabover", cab_l=0.14, cab_h=0.11), "box", 2, 3, 0.017, 0.26, 25, 0.1, y=0.06), pal="us_tan")
put("BM-30 Smerch", launcher_on(truck(L=0.68, axles=4, cab="bonnet", cab_l=0.18), "tubes", 3, 4, 0.012, 0.36, 20, 0.12, y=0.05))
put("MARS II", launcher_on(dict(mbt(L=0.54, H=0.1, wheels=6, skirt=False, turret="none"), engine="front"), "box", 2, 3, 0.017, 0.3, 25, 0.08, y=0.05))
put("M270A2 MLRS", launcher_on(dict(mbt(L=0.54, H=0.1, wheels=6, skirt=False, turret="none"), engine="front"), "box", 2, 3, 0.017, 0.3, 30, 0.08, pods=2, y=0.05, pod_gap=0.01))
put("JGSDF MLRS", launcher_on(dict(mbt(L=0.54, H=0.1, wheels=6, skirt=False, turret="none"), engine="front"), "box", 2, 3, 0.017, 0.3, 20, 0.08, pods=2, y=0.05, pod_gap=0.01))
put("LRU", launcher_on(dict(mbt(L=0.54, H=0.1, wheels=6, skirt=False, turret="none"), engine="front"), "box", 2, 3, 0.017, 0.3, 35, 0.08, pods=2, y=0.05, pod_gap=0.01))
put("PHL-16", launcher_on(truck(L=0.68, axles=4, cab="cabover", cab_l=0.15), "box", 2, 4, 0.016, 0.3, 25, 0.12, pods=2, y=0.06, pod_gap=0.008))
put("K239 Chunmoo", launcher_on(truck(L=0.64, axles=4, cab="cabover", cab_l=0.15), "box", 2, 3, 0.016, 0.28, 20, 0.12, pods=2, y=0.06, pod_gap=0.008))
put("BM-21 Grad", launcher_on(truck(L=0.56, axles=3, cab="bonnet", cab_l=0.17), "tubes", 4, 10, 0.006, 0.24, 15, 0.1, y=0.05))
put("PULS", launcher_on(truck(L=0.62, axles=4, cab="cabover", cab_l=0.15), "box", 2, 3, 0.017, 0.28, 30, 0.12, pods=2, y=0.06, pod_gap=0.006))
put("Fajr-5", launcher_on(truck(L=0.62, axles=3, cab="bonnet", cab_l=0.17), "tubes", 2, 2, 0.02, 0.34, 25, 0.12, y=0.05))
put("KN-25 MLRS", launcher_on(truck(L=0.66, axles=4, cab="bonnet", cab_l=0.17), "tubes", 2, 3, 0.022, 0.36, 30, 0.12, y=0.06))
put("Polonez MLRS", launcher_on(truck(L=0.66, axles=4, cab="bonnet", cab_l=0.17), "box", 2, 4, 0.017, 0.32, 25, 0.12, y=0.06))
# Precision (HIMARS-class) launchers.
put("Homar-A", launcher_on(truck(L=0.58, axles=3, cab="cabover", cab_l=0.15, cab_h=0.115), "box", 2, 3, 0.018, 0.27, 28, 0.1, y=0.065))
put("HIMARS (ZSU)", launcher_on(truck(L=0.54, axles=3, cab="cabover", cab_l=0.14, cab_h=0.105, bed="armored"), "box", 2, 3, 0.017, 0.26, 32, 0.1, y=0.06))
put("Tornado-S", launcher_on(truck(L=0.70, axles=4, cab="bonnet", cab_l=0.19, cab_h=0.1), "tubes", 3, 4, 0.013, 0.38, 28, 0.13, y=0.055))
put("PCH-191", launcher_on(truck(L=0.70, axles=4, cab="cabover", cab_l=0.15, cab_h=0.11), "box", 2, 3, 0.014, 0.36, 22, 0.12, pods=2, y=0.065, pod_gap=0.008))

# ---- Air defense ----
d = truck(L=0.38, W=0.2, axles=2, cab="bonnet", cab_l=0.18, cab_h=0.08, jacks=False)
put("M1097 Avenger", launcher_on(d, "pods", 2, 2, 0.01, 0.12, 10, 0.08, y=0.05), pal="us_tan")
def spaa(n, L=0.52, tl=0.2, tw=0.2, th=0.08, gun=0.18, twin=0.11, radar="dish", wheels=6, atgm=False, tracked=True, axles=4, launcher=None, **kw):
    d = ifv(L=L, H=0.1, wheels=wheels, tracked=tracked, axles=axles, tl=tl, tw=tw, th=th, tz=0.02, turret="spaa", gun=gun, g_twin=twin, g_r=0.006, g_y=0.045, g_z=-0.02, g_elev=20)
    d["turret"]["radar"] = radar
    d["turret"]["radar_z"] = 0.06
    if launcher:
        d["launcher"] = launcher
    d.update(kw)
    put(n, d)
spaa("2K22 Tunguska", radar="dish", twin=0.13, launcher={"style":"tubes","rows":2,"cols":1,"tube_r":0.012,"len":0.12,"elev":20,"x":0.0,"y":0.04,"pods":2,"pod_gap":0.27})
spaa("Gepard", tl=0.2, tw=0.16, th=0.09, twin=0.11, gun=0.22, radar="dish", wheels=7, skirt=True)
spaa("PGZ-09", twin=0.1, gun=0.2, radar="dish")
spaa("Type 87 SPAAG", twin=0.1, gun=0.2, radar="dish", wheels=6)
spaa("M1992 SPAAG", L=0.44, tl=0.14, tw=0.14, th=0.05, twin=0.04, gun=0.14, radar="", wheels=5)
spaa("Stormer HVM", L=0.44, tl=0.12, tw=0.12, th=0.04, gun=0.0, twin=0.0, radar="", wheels=5,
     launcher={"style":"box","rows":2,"cols":2,"tube_r":0.012,"len":0.12,"elev":15,"y":0.05,"pods":2,"pod_gap":0.04})
spaa("Crotale NG", L=0.5, tracked=False, axles=3, tl=0.12, tw=0.12, th=0.05, gun=0.0, twin=0.0, radar="dish",
     launcher={"style":"box","rows":2,"cols":2,"tube_r":0.012,"len":0.16,"elev":20,"y":0.04,"pods":2,"pod_gap":0.08})
put("Poprad SHORAD", launcher_on(truck(L=0.42, W=0.2, axles=2, cab="bonnet", cab_l=0.18, cab_h=0.08, jacks=False), "pods", 2, 2, 0.01, 0.12, 15, 0.08, y=0.05))
spaa("Buk-M1", L=0.56, tl=0.16, tw=0.16, th=0.04, gun=0.0, twin=0.0, radar="panel", wheels=6,
     launcher={"style":"rails","rows":1,"cols":4,"tube_r":0.013,"len":0.26,"elev":25,"y":0.04})
spaa("Buk-MB3K", L=0.6, tracked=False, axles=4, tl=0.16, tw=0.16, th=0.04, gun=0.0, twin=0.0, radar="panel",
     launcher={"style":"rails","rows":1,"cols":4,"tube_r":0.013,"len":0.26,"elev":25,"y":0.04})
spaa("Tor-M2", L=0.52, tl=0.2, tw=0.2, th=0.11, gun=0.0, twin=0.0, radar="bar", wheels=6)
spaa("Pongae-5 SAM", L=0.6, tracked=False, axles=4, tl=0.14, tw=0.14, th=0.03, gun=0.0, twin=0.0, radar="panel",
     launcher={"style":"tubes","rows":1,"cols":3,"tube_r":0.02,"len":0.3,"elev":45,"y":0.05})
put("Iron Dome Battery", launcher_on(truck(L=0.6, axles=3, cab="cabover", cab_l=0.14), "box", 4, 5, 0.01, 0.22, 55, 0.1, y=0.07))
put("Bavar-373", launcher_on(truck(L=0.66, axles=4, cab="bonnet", cab_l=0.17), "tubes", 2, 2, 0.025, 0.36, 60, 0.12, y=0.07))
put("Herz-9 SHORAD", launcher_on(truck(L=0.46, axles=2, cab="cabover", cab_l=0.14), "box", 2, 2, 0.013, 0.16, 35, 0.08, y=0.06))
put("MIM-104 Patriot", launcher_on(truck(L=0.68, axles=3, cab="bonnet", cab_l=0.17), "box", 2, 2, 0.026, 0.34, 38, 0.12, y=0.07), pal="us_tan")
put("Wisla Patriot", launcher_on(truck(L=0.68, axles=4, cab="cabover", cab_l=0.15), "box", 2, 2, 0.026, 0.34, 38, 0.12, y=0.07))
put("S-400 Triumf", launcher_on(truck(L=0.74, axles=4, cab="bonnet", cab_l=0.18), "tubes", 2, 2, 0.026, 0.48, 50, 0.12, y=0.07))
put("S-300PS", launcher_on(truck(L=0.7, axles=4, cab="bonnet", cab_l=0.18), "tubes", 2, 2, 0.026, 0.44, 45, 0.12, y=0.07))
put("HQ-9", launcher_on(truck(L=0.72, axles=4, cab="cabover", cab_l=0.15), "tubes", 2, 2, 0.026, 0.46, 50, 0.12, y=0.07))
put("IRIS-T SLM", launcher_on(truck(L=0.62, axles=3, cab="cabover", cab_l=0.15), "box", 2, 4, 0.012, 0.24, 45, 0.12, y=0.07))
put("Sky Sabre", launcher_on(truck(L=0.62, axles=3, cab="cabover", cab_l=0.15), "tubes", 2, 4, 0.011, 0.26, 70, 0.12, y=0.07))
put("Type 03 Chu-SAM", launcher_on(truck(L=0.62, axles=3, cab="cabover", cab_l=0.15), "box", 2, 3, 0.016, 0.3, 45, 0.12, y=0.07))
put("SAMP/T Mamba", launcher_on(truck(L=0.66, axles=4, cab="cabover", cab_l=0.15), "tubes", 2, 4, 0.014, 0.32, 85, 0.12, y=0.07))
put("David's Sling", launcher_on(truck(L=0.62, axles=3, cab="cabover", cab_l=0.15), "box", 3, 4, 0.012, 0.28, 60, 0.12, y=0.07))

# ---- Infantry ----
SKIN = {"Israel":"b48a68","Iran":"a87e5c","China":"d0a882","Japan":"d6ad88","North Korea":"cfa580"}
for n,dd in U.items():
    if dd['icon'] != 'infantry': continue
    sf = dd.get('class') == 'special forces'
    head = "helmet"
    if sf and dd['nation'] in ("UK","France","Russia","Belarus"): head = "beret"
    if n in ("SAS Patrol",): head = "boonie"
    if n in ("Sayeret Matkal","IRGC Takavar"): head = "cap"
    d = {"kind":"inf","count":4 if not sf else 3,"headgear":head,"launcher":"manpads" if sf else "at",
         "skin":SKIN.get(dd['nation'],"c49a78"),"gear_color":"2e2e26" if sf else "3e3e30","kneel":True}
    pal = PAL[dd['nation']]
    if sf and dd['nation'] in ("USA","UK","Israel"): pal = "us_tan" if dd['nation'] != "UK" else "uk_sand"
    d["pattern_scale"] = 26.0
    put(n, d, pal=pal)

# ---- Helicopters ----
def heli(style="tandem", L=0.42, R=0.27, blades=4, bw=0.042, bh=0.055, **kw):
    d = {"kind":"heli","style":style,"L":L,"rotor_r":R,"blades":blades,"body_w":bw,"body_h":bh}
    d.update(kw); return d
put("AH-64 Apache", heli(blades=4, mast_radar=False))
put("AH-64E Guardian", heli(blades=4, mast_radar=True))
put("Apache AH1", heli(blades=4, mast_radar=True))
put("AH-64DJP", heli(blades=4, mast_radar=True))
put("AH-64 Saraf", heli(blades=4, mast_radar=True), pal="heli_sand")
put("Mi-28", heli(blades=5, L=0.46, R=0.3, bw=0.048, bh=0.06))
put("Ka-52 Alligator", heli(style="coax", blades=3, L=0.42, R=0.26, bw=0.05, bh=0.06, tail_rotor="none"))
put("Tiger UHT", heli(blades=4, L=0.38, R=0.25, bw=0.04, bh=0.05, mast_radar=True))
put("Tigre HAD", heli(blades=4, L=0.38, R=0.25, bw=0.04, bh=0.05, mast_radar=True))
put("Z-10", heli(blades=5, L=0.42, R=0.27, bw=0.04, bh=0.055))
put("Z-19", heli(blades=4, L=0.36, R=0.22, bw=0.036, bh=0.05, tail_rotor="fenestron"))
put("Mi-24W Hind", heli(style="hind", blades=5, L=0.5, R=0.3, bw=0.055, bh=0.065, stub_span=0.14))
put("Mi-24P", heli(style="hind", blades=5, L=0.5, R=0.3, bw=0.055, bh=0.065, stub_span=0.14))
put("Mi-35M", heli(style="hind", blades=5, L=0.5, R=0.3, bw=0.055, bh=0.065, stub_span=0.14))
put("Mi-24D Hind", heli(style="hind", blades=5, L=0.5, R=0.3, bw=0.055, bh=0.065, stub_span=0.14))
put("AH-1Z Viper", heli(blades=4, L=0.44, R=0.27, bw=0.034, bh=0.055))
put("AH-1J Cobra", heli(blades=2, L=0.42, R=0.27, bw=0.032, bh=0.05), pal="heli_sand")
put("AH-1S Cobra", heli(blades=2, L=0.42, R=0.26, bw=0.032, bh=0.05))
put("Wildcat AH1", heli(style="light", blades=4, L=0.4, R=0.25, bw=0.05, bh=0.055, stubs=True, stub_span=0.08, nose_sensor=True), pal="heli_grey")
put("SA342 Gazelle", heli(style="light", blades=3, L=0.34, R=0.21, bw=0.04, bh=0.045, tail_rotor="fenestron", stubs=True, stub_span=0.06))

# ---- Jets ----
def jet(wing="swept", L=0.5, span=0.36, engines=2, tails=2, cant=15, **kw):
    d = {"kind":"jet","wing":wing,"L":L,"span":span,"engines":engines,"tails":tails,"cant":cant}
    d.update(kw); return d
F16 = dict(wing="trap", L=0.46, span=0.3, engines=1, tails=1, intake="chin", chord=0.18, sweep=0.1, tip_chord=0.05, tip_missiles=True, lerx=True, stores=2)
put("F-16 Fighting Falcon", jet(**F16), "air")
put("F-16C Jastrzab", jet(**dict(F16, stores=3)), "air")
put("F-16AM", jet(**F16), "air", pal="air_ua")
put("F-16I Sufa", jet(**dict(F16, seats=2, stores=3)), "air", pal="air_desert")
put("FA-50PL", jet(**dict(F16, L=0.4, span=0.28, intake="side", tip_missiles=True)), "air")
put("F-2", jet(**dict(F16, L=0.48, span=0.34, chord=0.22)), "air", pal="air_ru_blue")
SU27 = dict(wing="swept", L=0.6, span=0.4, chord=0.22, sweep=0.14, tip_chord=0.05, intake="under", lerx=True, tip_missiles=True, nose=0.14, stores=3, cant=0)
put("Su-27", jet(**SU27), "air")
put("Su-35S", jet(**dict(SU27, L=0.62)), "air")
put("Su-30SM", jet(**dict(SU27, canards=True, seats=2)), "air")
put("J-16", jet(**dict(SU27, seats=2)), "air", pal="air_cn")
put("Su-34 Fullback", jet(**dict(SU27, L=0.66, canards=True, fuse_w=0.042, nose=0.16, seats=2)), "air")
put("MiG-29 Fulcrum", jet(**dict(SU27, L=0.5, span=0.34, cant=8)), "air")
put("MiG-29MU2", jet(**dict(SU27, L=0.5, span=0.34, cant=8)), "air")
put("MiG-29BM", jet(**dict(SU27, L=0.5, span=0.34, cant=8)), "air")
EAG = dict(wing="trap", L=0.6, span=0.4, chord=0.26, sweep=0.12, tip_chord=0.07, intake="side", cant=0, stores=3, fuse_w=0.036)
put("F-15E Strike Eagle", jet(**dict(EAG, seats=2), palette="air_us_dark"), "air")
put("F-15I Ra'am", jet(**dict(EAG, seats=2)), "air", pal="air_desert")
put("F-15J Eagle", jet(**EAG), "air")
TYPH = dict(wing="delta", L=0.52, span=0.34, chord=0.3, canards=True, engines=2, tails=1, intake="chin", stores=3)
put("Eurofighter Typhoon", jet(**TYPH), "air")
put("Typhoon FGR4", jet(**dict(TYPH, stores=4, tip_missiles=True)), "air", pal="air_us_dark")
put("Rafale F4", jet(**dict(TYPH, L=0.5, intake="side")), "air")
put("J-10C", jet(**dict(TYPH, engines=1, L=0.5, intake="chin")), "air")
put("Mirage 2000D", jet(**dict(TYPH, engines=1, canards=False, intake="side", seats=2, L=0.48)), "air")
STEALTH = dict(wing="trap", L=0.52, span=0.34, chord=0.26, sweep=0.1, tip_chord=0.06, intake="side", stealth=True, cant=25, stores=0)
put("F-22 Raptor", jet(**dict(STEALTH, L=0.6, span=0.4)), "air", pal="air_stealth")
for i, n in enumerate(["F-35A Lightning II","F-35A (Luftwaffe)","F-35A (JASDF)","F-35A Husarz","F-35I Adir"]):
    # Same jet in real life: small differences in loadout and tail markings.
    put(n, jet(**dict(STEALTH, engines=1, stores=[0, 2, 0, 2, 3][i], tip_missiles=i == 4, vtail_h=0.07 + 0.002 * i)), "air", pal=["air_stealth","air_stealth","air_us_dark","air_stealth","air_stealth"][i])
put("F-35B Lightning II", jet(**dict(STEALTH, engines=1, fuse_w=0.036)), "air", pal="air_stealth")
put("Su-57 Felon", jet(**dict(STEALTH, L=0.62, span=0.42, intake="under", lerx=True, cant=15)), "air", pal="air_stealth")
put("J-20 Mighty Dragon", jet(**dict(STEALTH, wing="delta", L=0.66, span=0.38, canards=True, cant=20)), "air", pal="air_stealth")
STR = dict(wing="straight", L=0.52, span=0.46, engines=2, tails=2, cant=0, chord=0.14, tip_chord=0.08, intake="pods", stores=4)
put("A-10 Thunderbolt II", jet(**STR), "air", pal="air_us_dark")
SU25 = dict(wing="trap", L=0.5, span=0.4, engines=2, tails=1, chord=0.16, sweep=0.04, tip_chord=0.07, intake="side", stores=4)
put("Su-25 Grach", jet(**SU25), "air", pal="air_desert")
put("Su-25SM", jet(**dict(SU25, stores=5)), "air", pal="air_ru_grey")
put("Su-25K", jet(**SU25), "air", pal="air_green")
put("Kowsar", jet(**dict(F16, wing="trap", tails=1, intake="side", engines=2, L=0.46, sweep=0.06)), "air", pal="air_desert")
put("Yak-130", jet(**dict(SU25, L=0.44, span=0.34, seats=2, stores=3)), "air", pal="air_ru_grey")
put("MiG-21bis", jet(**dict(wing="delta", L=0.48, span=0.26, engines=1, tails=1, intake="none", chord=0.2, stores=2, nose=0.14)), "air", pal="air_green")
put("F-4E Phantom II", jet(**dict(EAG, L=0.56, span=0.36, tails=1, seats=2, dihedral=8, htail_span=0.07, chord=0.22)), "air", pal="air_desert")
put("F-14A Tomcat", jet(**dict(EAG, L=0.62, span=0.5, sweep=0.18, chord=0.18, seats=2, cant=5)), "air", pal="air_desert")
put("Tornado IDS", jet(**dict(EAG, L=0.56, span=0.4, sweep=0.16, chord=0.16, tails=1, seats=2)), "air", pal="air_green")
put("Tornado GR4", jet(**dict(EAG, L=0.56, span=0.4, sweep=0.16, chord=0.16, tails=1, seats=2)), "air", pal="air_eu")

# ---- Bombers ----
put("B-52H Stratofortress", jet(wing="swept", L=0.72, span=0.8, chord=0.18, sweep=0.2, tip_chord=0.06, tails=1, engines=0, intake="none", bomber=True,
    engine_pods=8, twin_pods=True, fuse_w=0.045, fuse_h=0.045, vtail_h=0.12, stores=0, wing_y=0.03), "air", pal="air_us_dark")
put("B-1B Lancer", jet(wing="swept", L=0.76, span=0.64, chord=0.2, sweep=0.22, tip_chord=0.06, tails=1, engines=0, intake="none", bomber=True,
    engine_pods=4, fuse_w=0.05, fuse_h=0.04, vtail_h=0.1, stores=0), "air", pal="air_us_dark")
put("Tu-160 Blackjack", jet(wing="swept", L=0.8, span=0.66, chord=0.22, sweep=0.24, tip_chord=0.06, tails=1, engines=0, intake="none", bomber=True,
    engine_pods=4, fuse_w=0.05, fuse_h=0.04, vtail_h=0.11, stores=0), "air", pal="bomber_white")
put("Tu-22M3 Backfire", jet(wing="swept", L=0.74, span=0.58, chord=0.2, sweep=0.2, tip_chord=0.06, tails=1, engines=2, intake="side", bomber=True,
    fuse_w=0.05, fuse_h=0.045, vtail_h=0.11, stores=0), "air", pal="air_ru_grey")
put("H-6K", jet(wing="swept", L=0.68, span=0.7, chord=0.2, sweep=0.18, tip_chord=0.06, tails=1, engines=0, intake="none", bomber=True,
    engine_pods=2, twin_pods=True, fuse_w=0.045, fuse_h=0.045, vtail_h=0.1, stores=0), "air", pal="air_cn")
put("Il-28 Beagle", jet(wing="straight", L=0.6, span=0.62, chord=0.16, tip_chord=0.08, tails=1, engines=0, intake="none", bomber=True,
    engine_pods=2, fuse_w=0.04, fuse_h=0.04, vtail_h=0.09, stores=0), "air", pal="air_green")

# ---- Ships ----
def ship(L=0.62, beam=0.11, blocks=None, masts=None, guns=(-0.3,), vls=(-0.2,), funnels=(0.1,), canisters=(), ciws=(), aegis=False, helideck=True, radar="bar", **kw):
    d = {"kind":"ship","L":L,"beam":beam,"freeboard":0.05,"blocks":blocks or [[-0.05,0.25,0.7,0.06,0.12]],"masts":masts or [[-0.05,0.14,"lattice"]],
         "guns":list(guns),"vls":list(vls),"funnels":list(funnels),"canisters":list(canisters),"ciws":[list(c) for c in ciws],"aegis":aegis,
         "helideck":helideck,"radar":radar}
    d.update(kw); return d
put("Arleigh Burke", ship(L=0.66, blocks=[[-0.12,0.18,0.8,0.08,0.15],[0.12,0.16,0.7,0.05,0.1]], masts=[[-0.08,0.13,"pyramid"]], vls=(-0.24,0.28), funnels=(0.05,0.18),
    canisters=(0.2,), ciws=((0.0,-0.2,0.08),(0.0,0.24,0.06)), aegis=True, aegis_z=-0.12, radar=""), "navy")
put("Ticonderoga Cruiser", ship(L=0.72, beam=0.12, blocks=[[-0.1,0.2,0.75,0.09,0.1],[0.14,0.18,0.7,0.08,0.1]], masts=[[-0.05,0.15,"lattice"],[0.18,0.12,"lattice"]],
    guns=(-0.36,0.36), vls=(-0.26,0.28), funnels=(0.02,0.24), canisters=(0.32,), ciws=((0.3,-0.12,0.1),(-0.3,0.12,0.1)), aegis=True, aegis_z=-0.1), "navy")
put("Sovremenny", ship(L=0.68, blocks=[[-0.12,0.18,0.7,0.08,0.1],[0.12,0.12,0.6,0.05,0.1]], masts=[[-0.06,0.16,"pyramid"],[0.08,0.12,"lattice"]], guns=(-0.33,0.3),
    vls=(), funnels=(0.04,), canisters=(-0.2,), ciws=((0.3,0.0,0.08),(-0.3,0.0,0.08)), radar="dish"), "navy")
put("Kirov-class Cruiser", ship(L=0.82, beam=0.14, blocks=[[-0.08,0.22,0.7,0.1,0.1],[0.14,0.2,0.65,0.08,0.1]], masts=[[-0.06,0.18,"pyramid"],[0.12,0.15,"pyramid"]],
    guns=(0.38,), vls=(-0.28,-0.2), funnels=(0.04,), ciws=((0.3,-0.14,0.1),(-0.3,-0.14,0.1),(0.3,0.26,0.08),(-0.3,0.26,0.08)), radar="panel"), "navy")
put("F125 Frigate", ship(L=0.7, blocks=[[-0.14,0.2,0.8,0.1,0.06],[0.12,0.22,0.8,0.08,0.06]], masts=[[-0.12,0.12,"enclosed"],[0.12,0.1,"enclosed"]], vls=(), canisters=(0.0,), radar=""), "navy")
put("Type 45 Destroyer", ship(L=0.68, blocks=[[-0.1,0.24,0.8,0.09,0.12],[0.14,0.14,0.7,0.06,0.1]], masts=[[-0.08,0.16,"sampson"],[0.1,0.1,"lattice"]], vls=(-0.24,), canisters=(), radar=""), "navy")
put("Type 052D Destroyer", ship(L=0.66, blocks=[[-0.1,0.2,0.8,0.09,0.12],[0.14,0.16,0.7,0.06,0.1]], masts=[[-0.08,0.13,"enclosed"]], vls=(-0.24,0.26), aegis=True, aegis_z=-0.1, radar=""), "navy")
put("Type 055 Cruiser", ship(L=0.78, beam=0.13, blocks=[[-0.08,0.26,0.82,0.1,0.1],[0.16,0.16,0.7,0.06,0.1]], masts=[[-0.06,0.14,"enclosed"]], vls=(-0.26,0.28), aegis=True, aegis_z=-0.08, radar=""), "navy")
put("Kongo-class Destroyer", ship(L=0.7, blocks=[[-0.1,0.2,0.8,0.09,0.12],[0.12,0.16,0.7,0.06,0.1]], masts=[[-0.06,0.15,"lattice"]], vls=(-0.24,0.26), funnels=(0.04,0.16), aegis=True, aegis_z=-0.1), "navy")
put("Maya-class Destroyer", ship(L=0.74, blocks=[[-0.1,0.22,0.8,0.1,0.12],[0.12,0.16,0.7,0.06,0.1]], masts=[[-0.06,0.14,"pyramid"]], vls=(-0.24,0.28), funnels=(0.04,0.16), aegis=True, aegis_z=-0.1, radar=""), "navy")
put("Mogami-class Frigate", ship(L=0.6, blocks=[[-0.08,0.3,0.85,0.09,0.06]], masts=[[-0.1,0.12,"enclosed"]], vls=(0.22,), funnels=(), canisters=(0.12,), radar=""), "navy")
put("FREMM Aquitaine", ship(L=0.66, blocks=[[-0.1,0.22,0.8,0.09,0.08],[0.12,0.14,0.75,0.06,0.08]], masts=[[-0.1,0.16,"enclosed"]], vls=(-0.22,), canisters=(0.02,), radar="bar"), "navy")
put("Horizon-class Destroyer", ship(L=0.68, blocks=[[-0.1,0.22,0.8,0.09,0.1],[0.12,0.16,0.7,0.06,0.1]], masts=[[-0.1,0.15,"enclosed"],[0.1,0.12,"pyramid"]], vls=(-0.24,), canisters=(0.03,), radar="bar"), "navy")
put("Miecznik Frigate", ship(L=0.6, blocks=[[-0.08,0.24,0.8,0.08,0.1]], masts=[[-0.08,0.13,"enclosed"]], vls=(-0.22,), canisters=(0.12,)), "navy")
put("Type 23 Frigate", ship(L=0.6, blocks=[[-0.1,0.2,0.75,0.08,0.12],[0.12,0.12,0.65,0.05,0.1]], masts=[[-0.08,0.13,"lattice"]], vls=(-0.24,), canisters=(-0.16,)), "navy")
put("Type 26 Frigate", ship(L=0.68, beam=0.12, blocks=[[-0.08,0.24,0.85,0.09,0.06],[0.14,0.12,0.75,0.06,0.06]], masts=[[-0.08,0.14,"enclosed"]], vls=(-0.24,), radar="bar"), "navy")
put("Hetman Sahaidachny", ship(L=0.6, blocks=[[-0.06,0.24,0.7,0.07,0.12]], masts=[[-0.06,0.13,"lattice"]], vls=(), funnels=(0.12,), canisters=(-0.2,), radar="dish"), "navy")
put("Jamaran Frigate", ship(L=0.56, blocks=[[-0.06,0.22,0.7,0.07,0.12]], masts=[[-0.06,0.13,"lattice"]], vls=(), funnels=(0.1,), canisters=(0.2,), radar="dish"), "navy")
put("Najin-class Frigate", ship(L=0.6, blocks=[[-0.06,0.22,0.7,0.07,0.12]], masts=[[-0.06,0.14,"lattice"]], guns=(-0.3,0.3), vls=(), funnels=(0.1,), canisters=(0.22,), radar="dish"), "navy")
put("Sa'ar 6 Corvette", ship(L=0.52, beam=0.1, blocks=[[-0.06,0.26,0.8,0.08,0.06]], masts=[[-0.06,0.12,"enclosed"]], vls=(-0.22,), canisters=(0.12,), funnels=(), radar=""), "navy")
put("Project 1204 River Gunboat", ship(L=0.4, beam=0.09, blocks=[[0.0,0.2,0.7,0.05,0.12]], masts=[[0.0,0.08,"lattice"]], guns=(-0.3,0.3), vls=(), funnels=(), helideck=False, radar=""), "navy")
put("LCS Freedom", ship(L=0.6, beam=0.12, blocks=[[0.0,0.36,0.85,0.08,0.06]], masts=[[-0.06,0.12,"enclosed"]], vls=(), funnels=(), canisters=(-0.2,), radar="bar"), "navy")
put("Buyan-M Corvette", ship(L=0.48, beam=0.1, blocks=[[0.0,0.26,0.75,0.08,0.1]], masts=[[-0.02,0.12,"pyramid"]], vls=(0.16,), funnels=(), radar=""), "navy")
put("K130 Braunschweig", ship(L=0.52, beam=0.1, blocks=[[-0.04,0.26,0.75,0.08,0.08]], masts=[[-0.06,0.12,"enclosed"]], vls=(), canisters=(0.16,), radar="bar"), "navy")
put("Type 056A Corvette", ship(L=0.5, beam=0.1, blocks=[[-0.04,0.26,0.75,0.08,0.08]], masts=[[-0.06,0.12,"enclosed"]], vls=(), canisters=(0.08,), funnels=(0.14,), radar="bar"), "navy")
put("Gowind Corvette", ship(L=0.5, beam=0.1, blocks=[[-0.04,0.26,0.8,0.08,0.06]], masts=[[-0.06,0.14,"enclosed"]], vls=(-0.2,), canisters=(0.12,), funnels=(), radar=""), "navy")
put("ORP Kaszub", ship(L=0.48, beam=0.09, blocks=[[-0.04,0.24,0.7,0.07,0.12]], masts=[[-0.04,0.12,"lattice"]], vls=(), funnels=(0.12,), radar="dish"), "navy")
put("Gyurza-M Gunboat", ship(L=0.36, beam=0.09, blocks=[[0.0,0.26,0.75,0.05,0.12]], masts=[[0.02,0.07,"lattice"]], guns=(-0.3,), vls=(), funnels=(), helideck=False, radar=""), "navy")
put("Sa'ar 4.5 Missile Boat", ship(L=0.44, beam=0.08, blocks=[[-0.04,0.22,0.7,0.06,0.12]], masts=[[-0.04,0.12,"lattice"]], vls=(), funnels=(), canisters=(0.2,), helideck=False, radar="dish"), "navy")
put("Seraj Fast Attack Craft", ship(L=0.32, beam=0.08, blocks=[[0.0,0.2,0.65,0.04,0.2]], masts=[[0.0,0.06,"lattice"]], guns=(-0.3,), vls=(), funnels=(), helideck=False, radar="", gun_size=0.6), "navy")
put("Nampo-class Corvette", ship(L=0.46, beam=0.09, blocks=[[-0.04,0.24,0.7,0.06,0.12]], masts=[[-0.04,0.12,"lattice"]], vls=(), funnels=(0.12,), canisters=(0.18,), helideck=False, radar="dish"), "navy")

# Reconnaissance / scout vehicles: small, light 4x4s (Type 87 is a 6x6 with a turret).
put("M1127 Stryker RV", apc(L=0.5, axles=4, H=0.105, mast=True, slat=False, antennas=3))
put("BRDM-2", apc(L=0.4, axles=2, H=0.095, nose="boat", rws=False, glacis=0.4, turret={"type":"ifv","l":0.08,"w":0.08,"h":0.035,"z":-0.01,"x":0.0,"taper":0.3,"atgm":False,"bustle":False,"cupola":False,"antennas":1}, gun={"len":0.08,"r":0.005,"brake":False}))
put("Fennek", apc(L=0.38, W=0.2, axles=2, H=0.075, nose="wedge", glacis=0.45, mast=True))
put("Jackal", apc(L=0.4, W=0.21, axles=2, H=0.06, nose="wedge", glacis=0.5, rear_door=False, clear=0.065, wheel_r=0.042))
put("CSK-181 Mengshi", apc(L=0.4, W=0.21, axles=2, H=0.085, nose="flat", glacis=0.35, rear_door=False))
put("Type 87 RCV", ifv(L=0.48, W=0.22, H=0.1, tracked=False, axles=3, tl=0.12, tw=0.11, th=0.045, gun=0.16, gr=0.006, nose="boat", mast=True))
put("VBL", apc(L=0.34, W=0.19, axles=2, H=0.08, nose="wedge", glacis=0.42))
put("BRDM-2M-98", apc(L=0.41, axles=2, H=0.095, nose="boat", glacis=0.42, rws=True))
put("Kozak-2", apc(L=0.42, W=0.21, axles=2, H=0.1, nose="wedge", glacis=0.38))
put("Ze'ev Recon", apc(L=0.38, W=0.2, axles=2, H=0.055, nose="wedge", glacis=0.48, rear_door=False, clear=0.06, wheel_r=0.04))
put("Safir jeep", apc(L=0.32, W=0.17, axles=2, H=0.05, nose="wedge", glacis=0.5, rear_door=False, clear=0.055, wheel_r=0.034, stowage=False))
put("KPA BRDM-2", apc(L=0.4, axles=2, H=0.097, nose="boat", rws=False, glacis=0.38, turret={"type":"ifv","l":0.085,"w":0.08,"h":0.038,"z":-0.01,"x":0.0,"taper":0.25,"atgm":False,"bustle":False,"cupola":False,"antennas":1}, gun={"len":0.09,"r":0.005,"brake":False}))

# ---- Supply trucks ----
for n, kw in [
    ("M977 HEMTT", dict(L=0.62, axles=4, cab="cabover", cab_l=0.15, cab_h=0.11, bed="tanker")),
    ("KamAZ-5350 Supply", dict(L=0.58, axles=3, cab="cabover", cab_l=0.14, cab_h=0.11, bed="cargo", H=0.07)),
    ("Rheinmetall HX Supply", dict(L=0.6, axles=3, cab="cabover", cab_l=0.15, cab_h=0.115, bed="cargo", H=0.08)),
    ("MAN SV Supply", dict(L=0.58, axles=3, cab="cabover", cab_l=0.15, cab_h=0.11, bed="tanker")),
    ("Shaanxi SX2190 Supply", dict(L=0.58, axles=3, cab="cabover", cab_l=0.14, cab_h=0.1, bed="cargo", H=0.075)),
    ("Type 73 Heavy Truck", dict(L=0.56, axles=3, cab="cabover", cab_l=0.13, cab_h=0.1, bed="cargo", H=0.07)),
    ("TRM 10000 Supply", dict(L=0.56, axles=3, cab="bonnet", cab_l=0.17, cab_h=0.1, bed="cargo", H=0.07)),
    ("Jelcz 662 Supply", dict(L=0.6, axles=3, cab="cabover", cab_l=0.15, cab_h=0.11, bed="tanker")),
    ("KrAZ-6322 Supply", dict(L=0.6, axles=3, cab="bonnet", cab_l=0.18, cab_h=0.1, bed="tanker")),
    ("Actros Supply Truck", dict(L=0.58, axles=3, cab="cabover", cab_l=0.15, cab_h=0.115, bed="cargo", H=0.075)),
    ("Zafar Supply Truck", dict(L=0.54, axles=2, cab="bonnet", cab_l=0.17, cab_h=0.1, bed="cargo", H=0.07)),
    ("MAZ-6317 Supply", dict(L=0.6, axles=3, cab="bonnet", cab_l=0.18, cab_h=0.105, bed="tanker")),
    ("Sungri-58 Supply", dict(L=0.5, axles=2, cab="bonnet", cab_l=0.16, cab_h=0.09, bed="cargo", H=0.06)),
]:
    put(n, truck(jacks=False, **kw))

# ---- Air-to-air refueling tankers ----
TANKER = dict(wing="swept", L=0.72, span=0.74, chord=0.17, sweep=0.16, tip_chord=0.06, tails=1, engines=0, intake="pods", bomber=True,
              engine_pods=2, fuse_w=0.05, fuse_h=0.05, vtail_h=0.11, stores=0)
put("KC-46 Pegasus", jet(**TANKER), "air", pal="air_us")
put("KC-46A (JASDF)", jet(**dict(TANKER, L=0.71)), "air", pal="air_us")
put("Voyager KC2", jet(**dict(TANKER, L=0.76, span=0.78)), "air", pal="air_eu")
put("A330 Phenix", jet(**dict(TANKER, L=0.76, span=0.78, fuse_w=0.052)), "air", pal="air_eu")
put("KC-707 Re'em", jet(**dict(TANKER, L=0.7, engine_pods=4, sweep=0.18)), "air", pal="air_desert")
put("Boeing 707 Tanker (IRIAF)", jet(**dict(TANKER, L=0.7, engine_pods=4, sweep=0.18, fuse_h=0.048)), "air", pal="air_desert")
PROP = dict(wing="straight", L=0.64, span=0.74, chord=0.15, tip_chord=0.08, tails=1, engines=0, intake="pods", bomber=True, props=True,
            engine_pods=0, fuse_w=0.055, fuse_h=0.058, vtail_h=0.12, stores=0)
put("KC-130J Hercules", jet(**PROP), "air", pal="air_us_dark")
put("A400M Atlas", jet(**dict(PROP, L=0.68, span=0.78, sweep=0.04)), "air", pal="air_eu")
put("Il-78M Midas", jet(**dict(TANKER, L=0.74, engine_pods=4, wing="swept", sweep=0.15, fuse_w=0.058, fuse_h=0.058)), "air", pal="air_ru_grey")
put("YY-20A", jet(**dict(TANKER, L=0.74, engine_pods=4, sweep=0.15, fuse_w=0.058, fuse_h=0.06)), "air", pal="air_cn")

# ---- Transport and scout helicopters ----
put("UH-60M Black Hawk", heli(style="utility", blades=4, L=0.46, R=0.27, bw=0.05, bh=0.055))
put("UH-60JA", heli(style="utility", blades=4, L=0.46, R=0.27, bw=0.05, bh=0.056, stubs=False))
put("UH-60 Yanshuf", heli(style="utility", blades=4, L=0.46, R=0.27, bw=0.05, bh=0.055), pal="heli_sand")
put("NH90 TTH", heli(style="utility", blades=4, L=0.46, R=0.26, bw=0.055, bh=0.06))
put("NH90 Caiman", heli(style="utility", blades=4, L=0.46, R=0.26, bw=0.055, bh=0.061, tail_rotor="std"))
put("Merlin HC4", heli(style="utility", blades=5, L=0.52, R=0.29, bw=0.055, bh=0.062), pal="heli_grey")
put("Z-20", heli(style="utility", blades=5, L=0.46, R=0.27, bw=0.05, bh=0.056))
put("Mi-8AMTSh Terminator", heli(style="utility", blades=5, L=0.54, R=0.3, bw=0.058, bh=0.064, stubs=True, stub_span=0.1))
put("Mi-8MSB-V", heli(style="utility", blades=5, L=0.54, R=0.3, bw=0.058, bh=0.063, stubs=True, stub_span=0.1))
put("Mi-8MTV-5", heli(style="utility", blades=5, L=0.54, R=0.3, bw=0.057, bh=0.064, stubs=True, stub_span=0.09))
put("KPA Mi-8T", heli(style="utility", blades=5, L=0.53, R=0.3, bw=0.056, bh=0.062, stubs=True, stub_span=0.08))
put("W-3 Sokol", heli(style="utility", blades=4, L=0.44, R=0.26, bw=0.048, bh=0.055, stubs=True, stub_span=0.08))
put("Bell 214 Isfahan", heli(style="utility", blades=2, L=0.46, R=0.28, bw=0.046, bh=0.054), pal="heli_sand")
put("Mi-26 Halo", heli(style="utility", blades=8, L=0.64, R=0.36, bw=0.068, bh=0.075))
put("CH-53G", heli(style="utility", blades=6, L=0.6, R=0.33, bw=0.062, bh=0.07))
put("CH-53 Yasur", heli(style="utility", blades=6, L=0.6, R=0.33, bw=0.062, bh=0.068), pal="heli_sand")
put("Z-8G", heli(style="utility", blades=6, L=0.58, R=0.32, bw=0.06, bh=0.068))
put("CH-47F Chinook", heli(style="chinook", blades=3, L=0.6, R=0.27, bw=0.055, bh=0.065, tail_rotor="none"))
put("Chinook HC6", heli(style="chinook", blades=3, L=0.6, R=0.27, bw=0.055, bh=0.066, tail_rotor="none"))
put("CH-47JA", heli(style="chinook", blades=3, L=0.62, R=0.27, bw=0.056, bh=0.066, tail_rotor="none"))
put("OH-58D Kiowa Warrior", heli(style="light", blades=4, L=0.34, R=0.22, bw=0.038, bh=0.045, stubs=True, stub_span=0.06, mast_radar=True))
put("Ka-226 Recon", heli(style="coax", blades=3, L=0.32, R=0.2, bw=0.042, bh=0.05, tail_rotor="none", stubs=False, nose_sensor=False))
put("H145M LUH", heli(style="light", blades=4, L=0.38, R=0.23, bw=0.044, bh=0.05, stubs=True, stub_span=0.07, tail_rotor="fenestron"))
put("Gazelle AH1", heli(style="light", blades=3, L=0.33, R=0.21, bw=0.04, bh=0.045, tail_rotor="fenestron", stubs=False))
put("Z-11WB", heli(style="light", blades=3, L=0.34, R=0.21, bw=0.04, bh=0.046, stubs=True, stub_span=0.06))
put("OH-1 Ninja", heli(style="tandem", blades=4, L=0.36, R=0.22, bw=0.032, bh=0.045, tail_rotor="fenestron", stubs=True, stub_span=0.06))
put("AS555 Fennec", heli(style="light", blades=3, L=0.36, R=0.21, bw=0.042, bh=0.047, stubs=True, stub_span=0.06))
put("SW-4 Puszczyk", heli(style="light", blades=3, L=0.32, R=0.2, bw=0.038, bh=0.044, stubs=True, stub_span=0.05))
put("Mi-2MSB", heli(style="light", blades=3, L=0.36, R=0.22, bw=0.044, bh=0.05, stubs=True, stub_span=0.07))
put("Bell 206 Saifan", heli(style="light", blades=2, L=0.34, R=0.21, bw=0.038, bh=0.045, stubs=True, stub_span=0.05), pal="heli_sand")
put("Shahed 285", heli(style="light", blades=2, L=0.33, R=0.2, bw=0.036, bh=0.044, stubs=True, stub_span=0.05), pal="heli_sand")
put("KPA MD 500", heli(style="light", blades=5, L=0.3, R=0.19, bw=0.04, bh=0.044, stubs=True, stub_span=0.05))

# ---- Navy expansion (tools/naval_units.py) ----
# Older and newer surface ships.
put("Spruance-class Destroyer", ship(L=0.7, blocks=[[-0.12,0.2,0.8,0.09,0.06],[0.14,0.2,0.75,0.08,0.06]], masts=[[-0.1,0.15,"lattice"],[0.1,0.13,"lattice"]], guns=(-0.32,0.33), vls=(), funnels=(-0.02,0.2), canisters=(0.26,)), "navy")
put("Oliver Hazard Perry Frigate", ship(L=0.58, blocks=[[0.0,0.42,0.85,0.08,0.04]], masts=[[-0.1,0.16,"lattice"]], guns=(0.0,), vls=(), funnels=(0.1,), canisters=(-0.34,)), "navy")
put("Arleigh Burke Flight III", ship(L=0.68, blocks=[[-0.12,0.18,0.82,0.09,0.15],[0.12,0.16,0.7,0.05,0.1]], masts=[[-0.08,0.12,"pyramid"]], vls=(-0.24,0.28), funnels=(0.05,0.18),
    aegis=True, aegis_z=-0.12, ciws=[[0.0,0.36,0.04]], radar=""), "navy")
put("Constellation-class Frigate", ship(L=0.64, blocks=[[-0.08,0.26,0.84,0.09,0.08]], masts=[[-0.1,0.13,"enclosed"]], vls=(-0.24,), funnels=(0.12,), canisters=(0.04,), aegis=True, aegis_z=-0.1, radar=""), "navy")
put("Udaloy-class Destroyer", ship(L=0.7, blocks=[[-0.12,0.2,0.78,0.08,0.1],[0.12,0.18,0.7,0.06,0.1]], masts=[[-0.08,0.17,"lattice"],[0.1,0.14,"lattice"]], guns=(-0.34,-0.28), vls=(), funnels=(0.0,0.14),
    canisters=(-0.16,), radar="dish"), "navy")
put("Slava-class Cruiser", ship(L=0.74, beam=0.13, blocks=[[-0.06,0.24,0.72,0.1,0.1]], masts=[[-0.06,0.18,"pyramid"]], guns=(-0.33,), vls=(0.22,), funnels=(0.1,),
    canisters=(-0.2,-0.12), radar="dish"), "navy")
put("Admiral Gorshkov Frigate", ship(L=0.62, blocks=[[-0.06,0.28,0.8,0.09,0.12]], masts=[[-0.06,0.16,"pyramid"]], vls=(-0.24,-0.18), funnels=(0.1,), aegis=True, aegis_z=-0.08, radar=""), "navy")
put("Type 42 Destroyer", ship(L=0.62, blocks=[[-0.06,0.24,0.75,0.08,0.12],[0.14,0.1,0.6,0.05,0.1]], masts=[[-0.08,0.15,"lattice"],[0.08,0.11,"lattice"]], vls=(), funnels=(0.04,),
    radar="dish", canisters=()), "navy")
put("Type 051 Luda Destroyer", ship(L=0.66, blocks=[[-0.1,0.16,0.7,0.07,0.15],[0.12,0.12,0.6,0.05,0.1]], masts=[[-0.08,0.16,"lattice"]], guns=(-0.32,0.32), vls=(), funnels=(0.0,0.1),
    canisters=(-0.18,0.2), radar="dish", helideck=False), "navy")
put("Type 054A Frigate", ship(L=0.6, blocks=[[-0.06,0.3,0.82,0.09,0.08]], masts=[[-0.08,0.13,"enclosed"]], vls=(-0.24,), funnels=(0.1,), canisters=(0.0,), radar="bar"), "navy")
put("Hatsuyuki-class Destroyer", ship(L=0.62, blocks=[[-0.08,0.22,0.75,0.08,0.1],[0.12,0.12,0.65,0.05,0.1]], masts=[[-0.06,0.15,"lattice"]], vls=(), funnels=(0.08,),
    canisters=(0.0,), radar="dish"), "navy")
put("Akizuki-class Destroyer", ship(L=0.68, blocks=[[-0.1,0.22,0.8,0.09,0.1],[0.12,0.16,0.7,0.06,0.1]], masts=[[-0.08,0.14,"enclosed"],[0.1,0.1,"enclosed"]], vls=(-0.24,), funnels=(0.02,0.14),
    aegis=True, aegis_z=-0.1, radar=""), "navy")
put("Georges Leygues Frigate", ship(L=0.62, blocks=[[-0.08,0.24,0.75,0.08,0.12]], masts=[[-0.04,0.18,"lattice"]], vls=(), funnels=(0.06,), canisters=(0.18,), radar="dish"), "navy")
put("FDI Amiral Ronarc'h", ship(L=0.6, blocks=[[-0.06,0.3,0.85,0.1,0.06]], masts=[[-0.1,0.16,"enclosed"]], vls=(-0.24,), funnels=(), canisters=(0.06,), radar=""), "navy")
put("Lutjens-class Destroyer", ship(L=0.64, blocks=[[-0.08,0.2,0.72,0.07,0.1]], masts=[[-0.08,0.15,"lattice"],[0.12,0.13,"lattice"]], guns=(-0.32,0.32), vls=(), funnels=(0.0,0.16),
    canisters=(0.24,), radar="dish", helideck=False), "navy")
put("Bremen-class Frigate", ship(L=0.6, blocks=[[-0.06,0.28,0.78,0.08,0.1]], masts=[[-0.06,0.15,"lattice"]], vls=(), funnels=(0.06,), canisters=(-0.18,)), "navy")
put("Sachsen-class Frigate", ship(L=0.64, blocks=[[-0.08,0.24,0.8,0.1,0.08],[0.12,0.14,0.7,0.06,0.08]], masts=[[-0.1,0.15,"enclosed"]], vls=(-0.24,), funnels=(0.04,), canisters=(0.0,), radar="", aegis=True, aegis_z=-0.1), "navy")
put("ORP Pulaski (Perry)", ship(L=0.58, blocks=[[0.0,0.42,0.85,0.08,0.04]], masts=[[-0.1,0.15,"lattice"]], guns=(0.02,), vls=(), funnels=(0.12,), canisters=(-0.34,)), "navy")
put("Island-class Patrol Boat", ship(L=0.34, beam=0.08, blocks=[[-0.06,0.26,0.75,0.05,0.12]], masts=[[-0.06,0.07,"lattice"]], guns=(-0.32,), vls=(), funnels=(), helideck=False, radar="bar", gun_size=0.6), "navy")
put("Sa'ar 5 Corvette", ship(L=0.52, beam=0.1, blocks=[[-0.04,0.3,0.8,0.08,0.08]], masts=[[-0.06,0.13,"pyramid"]], vls=(-0.22,), canisters=(0.14,), funnels=(), radar="bar"), "navy")
put("Alvand-class Frigate", ship(L=0.52, blocks=[[-0.04,0.24,0.7,0.07,0.12]], masts=[[-0.04,0.13,"lattice"]], vls=(), funnels=(0.1,), canisters=(0.22,), radar="dish", helideck=False), "navy")
put("Shahid Soleimani Corvette", ship(L=0.5, beam=0.12, blocks=[[-0.02,0.32,0.8,0.07,0.06]], masts=[[-0.04,0.12,"enclosed"]], vls=(-0.2,0.24), funnels=(), canisters=(), radar=""), "navy")
put("Choe Hyon-class Destroyer", ship(L=0.7, blocks=[[-0.1,0.24,0.8,0.1,0.1],[0.14,0.14,0.7,0.06,0.1]], masts=[[-0.08,0.14,"enclosed"]], vls=(-0.26,0.26), funnels=(0.06,), aegis=True, aegis_z=-0.1, radar=""), "navy")

# Drone boat: a tiny low hull.
put("Magura V5 Sea Drone", ship(L=0.24, beam=0.06, blocks=[[0.08,0.18,0.6,0.02,0.3]], masts=[[0.1,0.025,"enclosed"]], mast_base=0.02, guns=(), vls=(), funnels=(), helideck=False, radar="", freeboard=0.02), "navy", pal="navy_dark")

# Submarines.
def sub(L=0.6, R=0.035, sail_z=-0.18, sail_h=0.05, sail_l=0.09, **kw):
    d = {"kind":"sub","L":L,"R":R,"sail_z":sail_z,"sail_h":sail_h,"sail_l":sail_l}
    d.update(kw); return d
put("Los Angeles-class Submarine", sub(L=0.68, R=0.034, sail_z=-0.2, sail_h=0.052), pal="sub_black")
put("Virginia-class Submarine", sub(L=0.7, R=0.036, sail_z=-0.22, sail_h=0.05, sail_l=0.1, sail_planes=False, pumpjet=True), pal="sub_black")
put("Kilo-class Submarine", sub(L=0.5, R=0.04, sail_z=-0.08, sail_h=0.04, sail_l=0.12, sail_planes=False), pal="sub_black")
put("Akula-class Submarine", sub(L=0.7, R=0.042, sail_z=-0.08, sail_h=0.045, sail_l=0.14, sail_planes=False, pumpjet=False), pal="sub_black")
put("Yasen-M Submarine", sub(L=0.72, R=0.042, sail_z=-0.16, sail_h=0.045, sail_l=0.13, sail_planes=False, hatches=[0.02, 0.08]), pal="sub_black")
put("Trafalgar-class Submarine", sub(L=0.6, R=0.038, sail_z=-0.16, sail_h=0.05, sail_l=0.08, sail_planes=False, pumpjet=True), pal="sub_black")
put("Astute-class Submarine", sub(L=0.66, R=0.042, sail_z=-0.2, sail_h=0.05, sail_l=0.1, sail_planes=False, pumpjet=True), pal="sub_black")
put("Type 035 Ming Submarine", sub(L=0.52, R=0.035, sail_z=-0.06, sail_h=0.05, sail_l=0.1, sail_planes=False), pal="sub_black")
put("Type 039A Yuan Submarine", sub(L=0.52, R=0.04, sail_z=-0.12, sail_h=0.048, sail_l=0.1), pal="sub_black")
put("Type 093 Shang Submarine", sub(L=0.68, R=0.042, sail_z=-0.18, sail_h=0.05, sail_l=0.11), pal="sub_black")
put("Oyashio-class Submarine", sub(L=0.56, R=0.04, sail_z=-0.16, sail_h=0.055, sail_l=0.1), pal="sub_black")
put("Soryu-class Submarine", sub(L=0.58, R=0.04, sail_z=-0.16, sail_h=0.055, sail_l=0.1, x_tail=True), pal="sub_black")
put("Taigei-class Submarine", sub(L=0.6, R=0.041, sail_z=-0.17, sail_h=0.05, sail_l=0.1, x_tail=True), pal="sub_black")
put("Rubis-class Submarine", sub(L=0.5, R=0.036, sail_z=-0.14, sail_h=0.05, sail_l=0.08), pal="sub_black")
put("Suffren-class Submarine", sub(L=0.62, R=0.042, sail_z=-0.18, sail_h=0.048, sail_l=0.1, x_tail=True, pumpjet=True), pal="sub_black")
put("Type 206 Submarine", sub(L=0.42, R=0.032, sail_z=-0.08, sail_h=0.04, sail_l=0.08, sail_planes=False), pal="sub_black")
put("Type 212A Submarine", sub(L=0.5, R=0.04, sail_z=-0.16, sail_h=0.05, sail_l=0.12, sail_planes=False, x_tail=True), pal="sub_black")
put("ORP Orzel (Kilo)", sub(L=0.5, R=0.04, sail_z=-0.08, sail_h=0.042, sail_l=0.12, sail_planes=False), pal="sub_black")
put("Dolphin-class Submarine", sub(L=0.52, R=0.038, sail_z=-0.14, sail_h=0.05, sail_l=0.1, sail_planes=False), pal="sub_black")
put("Dolphin II Submarine", sub(L=0.56, R=0.04, sail_z=-0.15, sail_h=0.052, sail_l=0.1, sail_planes=False, x_tail=True), pal="sub_black")
put("Ghadir Midget Submarine", sub(L=0.34, R=0.028, sail_z=-0.04, sail_h=0.035, sail_l=0.08, sail_planes=False), pal="sub_black")
put("Kilo-class Tareq", sub(L=0.5, R=0.04, sail_z=-0.08, sail_h=0.04, sail_l=0.12, sail_planes=False, x_tail=False, pumpjet=False, R2=1), pal="sub_black")
put("Fateh-class Submarine", sub(L=0.44, R=0.036, sail_z=-0.1, sail_h=0.045, sail_l=0.1), pal="sub_black")
put("Romeo-class Submarine", sub(L=0.52, R=0.034, sail_z=-0.04, sail_h=0.05, sail_l=0.11, sail_planes=False), pal="sub_black")
put("Sang-O Submarine", sub(L=0.36, R=0.034, sail_z=-0.02, sail_h=0.04, sail_l=0.08, sail_planes=False), pal="sub_black")
put("Hero Kim Kun Ok", sub(L=0.56, R=0.042, sail_z=-0.06, sail_h=0.06, sail_l=0.16, sail_planes=False, hatches=[-0.02, 0.06, 0.14]), pal="sub_black")

# Carriers.
def flattop(L=0.74, beam=0.12, deck_w=0.2, angle=9.0, ski_jump=False, islands=None, parked=4, helo_only=False, radar="bar", **kw):
    d = {"kind":"carrier","L":L,"beam":beam,"deck_w":deck_w,"angle":angle,"ski_jump":ski_jump,"islands":islands or [[0.15,0.16,0.08]],
         "parked":parked,"helo_only":helo_only,"radar":radar}
    d.update(kw); return d
put("Nimitz-class Carrier", flattop(L=0.76, deck_w=0.22, islands=[[0.12,0.12,0.09]], parked=6), "navy")
put("Gerald R. Ford-class Carrier", flattop(L=0.78, deck_w=0.23, islands=[[0.22,0.1,0.085]], parked=6, radar=""), "navy")
put("America-class Assault Ship", flattop(L=0.7, deck_w=0.18, angle=0.0, islands=[[0.08,0.16,0.09]], parked=4, helo_only=True), "navy")
put("Admiral Kuznetsov", flattop(L=0.74, deck_w=0.2, ski_jump=True, islands=[[0.08,0.16,0.1]], parked=4, radar="dish"), "navy", pal="navy_blue")
put("Invincible-class Carrier", flattop(L=0.66, deck_w=0.15, angle=0.0, ski_jump=True, islands=[[0.06,0.2,0.08]], parked=3), "navy")
put("Queen Elizabeth-class Carrier", flattop(L=0.76, deck_w=0.2, angle=0.0, ski_jump=True, islands=[[-0.08,0.1,0.09],[0.18,0.1,0.08]], parked=5), "navy")
put("Liaoning", flattop(L=0.74, deck_w=0.2, ski_jump=True, islands=[[0.08,0.15,0.1]], parked=4, radar=""), "navy")
put("Shandong", flattop(L=0.74, deck_w=0.21, ski_jump=True, islands=[[0.1,0.13,0.1]], parked=5, radar=""), "navy")
put("Fujian", flattop(L=0.78, deck_w=0.23, islands=[[0.18,0.1,0.09]], parked=6, radar=""), "navy")
put("Izumo-class Carrier", flattop(L=0.7, deck_w=0.18, angle=0.0, islands=[[0.06,0.2,0.08]], parked=3, helo_only=True, radar=""), "navy")
put("Clemenceau-class Carrier", flattop(L=0.68, deck_w=0.18, angle=8.0, islands=[[0.06,0.12,0.09]], parked=4, radar="dish"), "navy")
put("Charles de Gaulle", flattop(L=0.7, deck_w=0.2, angle=8.5, islands=[[0.0,0.14,0.08]], parked=5), "navy")
put("Makran Forward Base Ship", flattop(L=0.72, beam=0.14, deck_w=0.16, angle=0.0, islands=[[-0.3,0.18,0.1]], parked=2, helo_only=True, radar="dish"), "navy")

# Naval helicopters (grey, with a search radar under the nose).
for n, kw in [
    ("MH-60R Seahawk", dict(style="utility", blades=4, L=0.46, R=0.27, bw=0.05, bh=0.056, stubs=True, stub_span=0.09, nose_sensor=True)),
    ("SH-60B Seahawk", dict(style="utility", blades=4, L=0.46, R=0.27, bw=0.05, bh=0.055, stubs=True, stub_span=0.08)),
    ("Ka-27PL Helix", dict(style="coax", blades=3, L=0.42, R=0.26, bw=0.06, bh=0.064, tail_rotor="none", stubs=False)),
    ("Ka-29 Helix-B", dict(style="coax", blades=3, L=0.42, R=0.26, bw=0.062, bh=0.066, tail_rotor="none", stubs=True, stub_span=0.1)),
    ("Merlin HM2", dict(style="utility", blades=5, L=0.52, R=0.29, bw=0.055, bh=0.062, nose_sensor=True)),
    ("Wildcat HMA2", dict(style="light", blades=4, L=0.4, R=0.25, bw=0.05, bh=0.056, stubs=True, stub_span=0.09, nose_sensor=True, mast_radar=False)),
    ("Z-9C", dict(style="light", blades=4, L=0.38, R=0.23, bw=0.046, bh=0.052, tail_rotor="fenestron", stubs=True, stub_span=0.07, nose_sensor=True)),
    ("Z-18F", dict(style="utility", blades=6, L=0.58, R=0.32, bw=0.062, bh=0.07, nose_sensor=True)),
    ("SH-60K", dict(style="utility", blades=4, L=0.47, R=0.27, bw=0.052, bh=0.058, stubs=True, stub_span=0.09, nose_sensor=True)),
    ("NH90 Caiman Marine", dict(style="utility", blades=4, L=0.46, R=0.26, bw=0.055, bh=0.06, stubs=True, stub_span=0.08, nose_sensor=True)),
    ("AS565 Panther", dict(style="light", blades=4, L=0.38, R=0.22, bw=0.044, bh=0.05, tail_rotor="fenestron", stubs=True, stub_span=0.06, nose_sensor=True)),
    ("Sea Lynx Mk88A", dict(style="light", blades=4, L=0.39, R=0.24, bw=0.048, bh=0.054, stubs=True, stub_span=0.07)),
    ("NH90 Sea Lion", dict(style="utility", blades=4, L=0.46, R=0.26, bw=0.055, bh=0.062, nose_sensor=True)),
    ("Mi-14PL Haze (Poland)", dict(style="utility", blades=5, L=0.54, R=0.3, bw=0.06, bh=0.06, nose_sensor=True, stubs=False)),
    ("AW101 Merlin (Poland)", dict(style="utility", blades=5, L=0.52, R=0.29, bw=0.056, bh=0.062, stubs=True, stub_span=0.08, nose_sensor=True)),
    ("Mi-14PL Haze", dict(style="utility", blades=5, L=0.54, R=0.3, bw=0.06, bh=0.061, nose_sensor=False, stubs=False)),
    ("AS565 Atalef", dict(style="light", blades=4, L=0.38, R=0.22, bw=0.044, bh=0.051, tail_rotor="fenestron", stubs=True, stub_span=0.07)),
    ("SH-3D Sea King (IRIN)", dict(style="utility", blades=5, L=0.54, R=0.3, bw=0.058, bh=0.062, stubs=False)),
]:
    put(n, heli(**kw), pal="heli_grey")

# Carrier jets.
put("F/A-18E Super Hornet", jet(**dict(EAG, L=0.56, span=0.4, chord=0.22, sweep=0.12, lerx=True, cant=20, intake="side", stores=4)), "air", pal="air_us")
put("F-35C Lightning II", jet(**dict(STEALTH, engines=1, span=0.4, chord=0.28)), "air", pal="air_stealth")
put("F-14B Tomcat", jet(**dict(EAG, L=0.62, span=0.5, sweep=0.18, chord=0.18, seats=2, cant=5, stores=4)), "air", pal="air_us")
put("Su-33 Flanker-D", jet(**dict(SU27, canards=True, L=0.6)), "air", pal="air_ru_grey")
put("MiG-29K", jet(**dict(SU27, L=0.5, span=0.35, cant=8, stores=4)), "air", pal="air_ru_blue")
put("J-15 Flying Shark", jet(**dict(SU27, canards=True, L=0.6, stores=4)), "air", pal="air_cn")
put("J-35", jet(**dict(STEALTH, L=0.56, span=0.38, cant=22)), "air", pal="air_stealth")
put("Rafale M", jet(**dict(TYPH, L=0.5, intake="side", stores=4)), "air", pal="air_eu")
put("Super Etendard", jet(**dict(wing="swept", L=0.46, span=0.3, engines=1, tails=1, intake="side", chord=0.16, sweep=0.14, tip_chord=0.05, stores=2)), "air", pal="air_eu")
put("Sea Harrier FA2", jet(**dict(wing="swept", L=0.44, span=0.3, engines=1, tails=1, intake="side", chord=0.16, sweep=0.12, tip_chord=0.05, stores=3, dihedral=-8)), "air", pal="air_us_dark")
put("F-35B (JMSDF)", jet(**dict(STEALTH, engines=1, fuse_w=0.037, stores=1)), "air", pal="air_us_dark")

# Variants (tools/variants.py): the base unit's look with small changes.
from variants import VARIANTS, deep_merge
for vname, vbase, vyear, vextra in VARIANTS:
    d = deep_merge({k: v for k, v in L[vbase].items() if k != "seed"}, vextra.get("look", {}))
    d.update({k: v for k, v in paint(vname, d.get("palette"), "ground").items() if k == "seed"})
    L[vname] = d

missing = [n for n in U if n not in L]
print("missing", missing)
# Make sure every look is unique.
seen = {}
for n, d in L.items():
    k = json.dumps({kk: vv for kk, vv in d.items() if kk != "seed"}, sort_keys=True)
    seen.setdefault(k, []).append(n)
dups = [v for v in seen.values() if len(v) > 1]
print("identical shapes (differ only by camo seed):", dups)
json.dump({"_notes": "3D look of every unit, used by Scripts/View3D/vehicle_builder.gd. Generated by tools/looks.py.", "looks": L},
          open('../Data/unit_looks.json', 'w'), indent=1)
print(len(L))
