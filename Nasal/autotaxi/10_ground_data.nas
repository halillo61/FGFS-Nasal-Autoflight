# --- Veri Katmani: groundnet.xml + parking.xml + apt.parking() ---

var collectSceneryRoots = func {
    var roots = [];
    var seen  = {};
    var addRoot = func(p) {
        if (p == nil) return;
        var s = string.trim("" ~ p);
        if (size(s) == 0) return;
        if (substr(s, size(s) - 1, 1) == "/") s = substr(s, 0, size(s) - 1);
        if (!contains(seen, s)) {
            seen[s] = 1;
            append(roots, s);
        }
    };

    addRoot(getprop("/sim/terrasync/scenery-dir"));

    var scNode = props.globals.getNode("/sim/fg-scenery");
    if (scNode != nil) {
        var v0 = scNode.getValue();
        if (v0 != nil and size("" ~ v0) > 0) {
            foreach (var seg; split(":", "" ~ v0)) addRoot(seg);
        }
        foreach (var ch; scNode.getChildren()) {
            var cv = ch.getValue();
            if (cv != nil and size("" ~ cv) > 0) {
                foreach (var seg2; split(":", "" ~ cv)) addRoot(seg2);
            }
        }
    }

    var fgRoot = getprop("/sim/fg-root") or "";
    if (size(fgRoot) > 0) addRoot(fgRoot ~ "/Scenery");
    return roots;
};

var findAirportXmlPath = func(icao, suffix) {
    var id = string.uc(string.trim(icao or ""));
    if (size(id) < 3) return nil;
    var rel = "/Airports/" ~ substr(id, 0, 1) ~ "/" ~ substr(id, 1, 1) ~ "/" ~ substr(id, 2, 1) ~ "/" ~ id ~ suffix;
    foreach (var root; collectSceneryRoots()) {
        var full = root ~ rel;
        if (io.stat(full) != nil) return full;
    }
    return nil;
};

var detectFallbackTaxiSide = func(runways) {
    if (size(runways) == 0) return [0, 0.0];
    var mainRw = runways[0];
    foreach (var rw; runways) {
        if ((rw.length or 0.0) > (mainRw.length or 0.0)) mainRw = rw;
    }
    var rLen = math.max(300.0, mainRw.length or 1200.0);
    var rHdg = mainRw.heading or 0.0;
    var p0   = geo.Coord.new().set_latlon(mainRw.lat, mainRw.lon);

    var rightHits = 0; var rightSum = 0.0;
    var leftHits  = 0; var leftSum  = 0.0;

    foreach (var frac; [0.25, 0.50, 0.75]) {
        var base = geo.Coord.new(p0).apply_course_distance(rHdg, rLen * frac);
        foreach (var off; [35.0, 55.0, 75.0, 100.0, 130.0, 160.0]) {
            var pr = geo.Coord.new(base).apply_course_distance(normdeg360(rHdg + 90.0), off);
            if (isHardSurfaceAt(pr.lat(), pr.lon())) { rightHits += 1; rightSum += off; }
            var pl = geo.Coord.new(base).apply_course_distance(normdeg360(rHdg - 90.0), off);
            if (isHardSurfaceAt(pl.lat(), pl.lon())) { leftHits += 1; leftSum += off; }
        }
    }

    if (rightHits == 0 and leftHits == 0) return [0, 0.0];
    if (rightHits >= leftHits) return [1, rightSum / rightHits];
    return [-1, leftSum / leftHits];
};

var buildGraphFromTaxiLines = func(data) {
    if (data == nil or size(data.taxiLines) == 0) return;

    var nextId  = 30000;
    var nodeIds = [];
    var segs    = [];
    var endIds  = {};

    var snapOrCreate = func(c, isEnd = 0) {
        var cLat = c.lat(); var cLon = c.lon();
        var bestId = nil; var bestD = 10.0;
        foreach (var nid; nodeIds) {
            var nd = data.nodes[nid];
            if (math.abs(cLat - nd.lat) > 0.0002 or math.abs(cLon - nd.lon) > 0.0004) continue;
            var d = c.distance_to(nd.coord);
            if (d < bestD) { bestD = d; bestId = nid; }
        }
        if (bestId != nil) {
            if (isEnd) endIds[bestId] = 1;
            return bestId;
        }
        var nid = nextId;
        nextId += 1;
        data.nodes[nid] = {
            idx: nid, lat: cLat, lon: cLon, coord: c,
            isOnRunway: isPointOnAnyRunway(data.runways, c, 24.0) ? 1 : 0,
            isParking: 0
        };
        if (!contains(data.adj, nid)) data.adj[nid] = [];
        append(nodeIds, nid);
        if (isEnd) endIds[nid] = 1;
        return nid;
    };

    foreach (var ln; data.taxiLines) {
        var nPts = size(ln);
        if (nPts < 2) continue;
        var prevNid = snapOrCreate(ln[0], 1);
        for (var i = 1; i < nPts; i += 1) {
            var curNid = snapOrCreate(ln[i], (i == nPts - 1));
            if (curNid != prevNid) {
                append(segs, [prevNid, curNid]);
            }
            prevNid = curNid;
        }
    }

    # --- T-Kavsak Bolme: Cizgi ucu baska segmentin govdesine < 15 m ise segmenti bol ---
    var endList = keys(endIds);
    foreach (var eNid; endList) {
        var eNd = data.nodes[eNid];
        if (eNd == nil) continue;
        var eLat = eNd.lat; var eLon = eNd.lon;
        var bestIdx = -1;
        var bestPerp = 15.0;
        var bestProjC = nil;

        for (var si = 0; si < size(segs); si += 1) {
            var u = segs[si][0]; var v = segs[si][1];
            if (u == eNid or v == eNid) continue;
            var nu = data.nodes[u]; var nv = data.nodes[v];
            if (nu == nil or nv == nil) continue;
            var minLa = math.min(nu.lat, nv.lat) - 0.0003;
            var maxLa = math.max(nu.lat, nv.lat) + 0.0003;
            var minLo = math.min(nu.lon, nv.lon) - 0.0005;
            var maxLo = math.max(nu.lon, nv.lon) + 0.0005;
            if (eLat < minLa or eLat > maxLa or eLon < minLo or eLon > maxLo) continue;

            var segLen = nu.coord.distance_to(nv.coord);
            if (segLen < 6.0) continue;
            var segBrg = nu.coord.course_to(nv.coord);
            var dU     = nu.coord.distance_to(eNd.coord);
            var ang    = normdeg180(nu.coord.course_to(eNd.coord) - segBrg) * D2R;
            var projM  = dU * math.cos(ang);
            var perpM  = math.abs(dU * math.sin(ang));
            if (projM > 3.0 and projM < (segLen - 3.0) and perpM < bestPerp) {
                bestPerp  = perpM;
                bestIdx   = si;
                bestProjC = geo.Coord.new(nu.coord).apply_course_distance(segBrg, projM);
            }
        }

        if (bestIdx >= 0 and bestProjC != nil) {
            var oldU = segs[bestIdx][0];
            var oldV = segs[bestIdx][1];
            var midNid = snapOrCreate(bestProjC, 0);
            segs[bestIdx] = [oldU, midNid];
            append(segs, [midNid, oldV]);
            if (midNid != eNid) append(segs, [eNid, midNid]);
        }
    }

    var seenS = {};
    var totalLenM = 0.0;
    var tmpArcs = [];
    foreach (var sg; segs) {
        var u = sg[0]; var v = sg[1];
        if (u == v) continue;
        var k = (u < v) ? (u ~ ":" ~ v) : (v ~ ":" ~ u);
        if (contains(seenS, k)) continue;
        seenS[k] = 1;
        var dM = data.nodes[u].coord.distance_to(data.nodes[v].coord);
        if (dM < 0.5 or dM > 3000.0) continue;
        totalLenM += dM;
        var cM = (data.nodes[u].isOnRunway or data.nodes[v].isOnRunway) ? (dM * 10.0) : dM;
        append(data.adj[u], { to: v, costM: cM, distM: dM, pushback: 0, name: "LINE120" });
        append(data.adj[v], { to: u, costM: cM, distM: dM, pushback: 0, name: "LINE120" });
        append(tmpArcs, [u, v, 1]);
    }
    foreach (var ta; tmpArcs) append(data.arcs, ta);

    # Mevcut parklari en yakin 120 dugumune bagla
    foreach (var pk; data.parkings) {
        if (contains(data.adj, pk.idx) and size(data.adj[pk.idx]) > 0) continue;
        var nearN = nil; var nearD = 140.0;
        foreach (var nid; nodeIds) {
            var d = pk.coord.distance_to(data.nodes[nid].coord);
            if (d < nearD) { nearD = d; nearN = nid; }
        }
        if (nearN != nil) {
            if (!contains(data.adj, pk.idx)) data.adj[pk.idx] = [];
            append(data.adj[pk.idx], { to: nearN, costM: nearD, distM: nearD, pushback: 0, name: "PARK" });
            append(data.adj[nearN], { to: pk.idx, costM: nearD, distM: nearD, pushback: 0, name: "PARK" });
        }
    }

    if (size(tmpArcs) >= 12 and totalLenM >= 300.0) {
        data.hasGroundnet = 1;
        print(sprintf("autotaxi: %s network built from 120 taxi lines | nodes=%d | edges=%d | length=%.0fm",
                      data.aptId, size(nodeIds), size(tmpArcs), totalLenM));
    } else {
        print(sprintf("autotaxi: %s insufficient 120 taxi lines (edges=%d, %.0fm) -> awaiting full surface scan",
                      data.aptId, size(tmpArcs), totalLenM));
    }
};

var loadAirportGroundData = func(icao) {
    var id = string.uc(string.trim(icao or ""));
    if (size(id) < 3) return nil;
    if (contains(airportCache, id)) return airportCache[id];

    var errA = [];
    var apt  = call(airportinfo, [id], nil, nil, errA);
    var rwys = (size(errA) == 0 and apt != nil) ? getUniqueRunways(apt) : [];
    var rwyMap = {};
    if (size(errA) == 0 and apt != nil and apt.runways != nil) {
        foreach (var rId; keys(apt.runways)) {
            if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
            var rw = apt.runways[rId];
            if (rw == nil or rw.lat == nil or rw.lon == nil) continue;
            rwyMap[rId] = rw;
        }
    }

    var data = {
        aptId:        id,
        aptObj:       (size(errA) == 0) ? apt : nil,
        hasGroundnet: 0,
        hasAptCache:  0,
        scannedReady: 0,
        scanBounds:   nil,
        pavements:    [],
        taxiLines:    [],
        parkings:     [],
        nodes:        {},
        adj:          {},
        arcs:         [],
        runways:      rwys,
        rwyMap:       rwyMap,
        fallbackSide: 0,
        fallbackOffM: 0.0
    };

    var gPath = findAirportXmlPath(id, ".groundnet.xml");
    if (gPath == nil) gPath = findAirportXmlPath(id, ".parking.xml");

    if (gPath != nil) {
        var rawArcs = [];
        var startFn = func(name, attr) {
            if (name == "Parking") {
                var idx = contains(attr, "index") ? num(attr["index"]) : nil;
                var lat = contains(attr, "lat") ? parseCoord(attr["lat"]) : nil;
                var lon = contains(attr, "lon") ? parseCoord(attr["lon"]) : nil;
                if (idx != nil and lat != nil and lon != nil) {
                    var pname = contains(attr, "name") ? ("" ~ attr["name"]) : "P";
                    var pnum  = contains(attr, "number") ? ("" ~ attr["number"]) : "";
                    var lbl   = string.trim(pname ~ (size(pnum) > 0 ? pnum : ""));
                    if (size(lbl) == 0) lbl = "P" ~ idx;
                    var hdg   = contains(attr, "heading") ? (num(attr["heading"]) or 0.0) : 0.0;
                    var rad   = contains(attr, "radius") ? (num(attr["radius"]) or 18.0) : 18.0;
                    var ptype = contains(attr, "type") ? ("" ~ attr["type"]) : "ga";
                    var c     = geo.Coord.new().set_latlon(lat, lon);
                    var rec   = {
                        idx: idx, name: pname, number: pnum, label: lbl,
                        lat: lat, lon: lon, coord: c, heading: hdg, radius: rad, type: ptype,
                        synthetic: 0
                    };
                    append(data.parkings, rec);
                    data.nodes[idx] = { idx: idx, lat: lat, lon: lon, coord: c, isOnRunway: 0, isParking: 1 };
                }
            } elsif (name == "node") {
                var idx = contains(attr, "index") ? num(attr["index"]) : nil;
                var lat = contains(attr, "lat") ? parseCoord(attr["lat"]) : nil;
                var lon = contains(attr, "lon") ? parseCoord(attr["lon"]) : nil;
                if (idx != nil and lat != nil and lon != nil) {
                    var onRwy = (contains(attr, "isOnRunway") and ("" ~ attr["isOnRunway"]) == "1") ? 1 : 0;
                    var c     = geo.Coord.new().set_latlon(lat, lon);
                    data.nodes[idx] = { idx: idx, lat: lat, lon: lon, coord: c, isOnRunway: onRwy, isParking: 0 };
                }
            } elsif (name == "arc") {
                var b = contains(attr, "begin") ? num(attr["begin"]) : nil;
                var e = contains(attr, "end") ? num(attr["end"]) : nil;
                if (b != nil and e != nil and b != e) {
                    var pb = (contains(attr, "isPushBackRoute") and ("" ~ attr["isPushBackRoute"]) == "1") ? 1 : 0;
                    var nm = contains(attr, "name") ? ("" ~ attr["name"]) : "";
                    append(rawArcs, [b, e, pb, nm]);
                }
            }
        };

        var errX = [];
        call(parsexml, [gPath, startFn, func(n) {}, func(d) {}], nil, nil, errX);
        if (size(errX) == 0 and size(keys(data.nodes)) > 0) {
            var seenUndir = {};
            var addEdge = func(u, v, costM, dM, pb, nm) {
                if (!contains(data.adj, u)) data.adj[u] = [];
                foreach (var ex; data.adj[u]) {
                    if (ex.to == v) return;
                }
                append(data.adj[u], { to: v, costM: costM, distM: dM, pushback: pb, name: nm });
            };
            foreach (var a; rawArcs) {
                var u = a[0]; var v = a[1];
                if (!contains(data.nodes, u) or !contains(data.nodes, v)) continue;
                var c1 = data.nodes[u].coord;
                var c2 = data.nodes[v].coord;
                var dM = c1.distance_to(c2);
                if (dM < 0.2 or dM > 4000.0) continue;

                var paved = 1;
                if (size(rawArcs) <= 250) {
                    var midLat = (c1.lat() + c2.lat()) * 0.5;
                    var midLon = (c1.lon() + c2.lon()) * 0.5;
                    var sfArc = inspectSurfaceAt(midLat, midLon);
                    # Scenery yuklu degilse (sfArc[2] == 0) groundnet arc'ini cezalandirma
                    paved = sfArc[2] ? sfArc[0] : 1;
                }
                var onRwyArc = (data.nodes[u].isOnRunway or data.nodes[v].isOnRunway) ? 1 : 0;
                var costM  = paved ? (onRwyArc ? (dM * 12.0) : dM) : (dM * 10.0);

                addEdge(u, v, costM, dM, a[2], a[3]);
                addEdge(v, u, costM, dM, a[2], a[3]);
                var k = (u < v) ? (u ~ ":" ~ v) : (v ~ ":" ~ u);
                if (!contains(seenUndir, k)) {
                    seenUndir[k] = 1;
                    append(data.arcs, [u, v, paved]);
                }
            }
            if (size(data.arcs) > 0) {
                data.hasGroundnet = 1;
            }
        }
    }

    # --- apt_cache/<2-harf>/<ICAO>.xml (110/120/1201-1202/1300) Okuyucu ---
    var fgHome = getprop("/sim/fg-home") or "";
    if (size(fgHome) > 0 and size(id) >= 2) {
        var cPath = fgHome ~ "/Export/apt_cache/" ~ substr(id, 0, 2) ~ "/" ~ id ~ ".xml";
        if (io.stat(cPath) != nil) {
            var curPav  = nil;
            var curRing = nil;
            var curLine = nil;
            var cNodes  = {};
            var cEdges  = [];
            var cParks  = [];
            var cStart  = func(name, attr) {
                if (name == "pavement") {
                    var surf = contains(attr, "surface") ? ("" ~ attr["surface"]) : "1";
                    if (surf != "15") curPav = [];
                    else curPav = nil;
                } elsif (name == "ring" and curPav != nil) {
                    curRing = [];
                } elsif (name == "line") {
                    curLine = [];
                } elsif (name == "pt") {
                    var la = contains(attr, "lat") ? num(attr["lat"]) : nil;
                    var lo = contains(attr, "lon") ? num(attr["lon"]) : nil;
                    if (la != nil and lo != nil) {
                        var ptC = geo.Coord.new().set_latlon(la, lo);
                        if (curRing != nil) append(curRing, ptC);
                        elsif (curLine != nil) append(curLine, ptC);
                    }
                } elsif (name == "node") {
                    var nid = contains(attr, "id") ? num(attr["id"]) : nil;
                    var la  = contains(attr, "lat") ? num(attr["lat"]) : nil;
                    var lo  = contains(attr, "lon") ? num(attr["lon"]) : nil;
                    if (nid != nil and la != nil and lo != nil) {
                        var nc = geo.Coord.new().set_latlon(la, lo);
                        cNodes[nid] = {
                            idx: nid, lat: la, lon: lo, coord: nc,
                            isOnRunway: isPointOnAnyRunway(data.runways, nc, 24.0) ? 1 : 0,
                            isParking: 0
                        };
                    }
                } elsif (name == "edge") {
                    var b = contains(attr, "begin") ? num(attr["begin"]) : nil;
                    var e = contains(attr, "end") ? num(attr["end"]) : nil;
                    var ow = (contains(attr, "oneway") and ("" ~ attr["oneway"]) == "1") ? 1 : 0;
                    if (b != nil and e != nil and b != e) append(cEdges, [b, e, ow]);
                } elsif (name == "parking") {
                    var la = contains(attr, "lat") ? num(attr["lat"]) : nil;
                    var lo = contains(attr, "lon") ? num(attr["lon"]) : nil;
                    if (la != nil and lo != nil) {
                        var nm  = contains(attr, "name") ? ("" ~ attr["name"]) : "P";
                        var hdg = contains(attr, "heading") ? (num(attr["heading"]) or 0.0) : 0.0;
                        var pt  = contains(attr, "type") ? ("" ~ attr["type"]) : "ga";
                        append(cParks, { name: nm, lat: la, lon: lo, heading: hdg, type: pt });
                    }
                }
            };
            var cEnd = func(name) {
                if (name == "ring" and curPav != nil and curRing != nil) {
                    if (size(curRing) >= 3) append(curPav, curRing);
                    curRing = nil;
                } elsif (name == "pavement" and curPav != nil) {
                    if (size(curPav) > 0) append(data.pavements, curPav);
                    curPav = nil;
                } elsif (name == "line" and curLine != nil) {
                    if (size(curLine) >= 2) append(data.taxiLines, curLine);
                    curLine = nil;
                }
            };
            var errC = [];
            call(parsexml, [cPath, cStart, cEnd, func(d) {}], nil, nil, errC);
            if (size(errC) == 0) {
                data.hasAptCache = 1;
                var useTaxiLinesFirst = 0;
                if (!data.hasGroundnet and size(cEdges) > 0) {
                    if (!useTaxiLinesFirst) {
                        foreach (var nid; keys(cNodes)) {
                            data.nodes[nid] = cNodes[nid];
                            if (!contains(data.adj, nid)) data.adj[nid] = [];
                        }
                        var seenC = {};
                        foreach (var ce; cEdges) {
                            var u = ce[0]; var v = ce[1];
                            if (!contains(data.nodes, u) or !contains(data.nodes, v)) continue;
                            var dM = data.nodes[u].coord.distance_to(data.nodes[v].coord);
                            if (dM < 0.2 or dM > 4000.0) continue;
                            var cM = (data.nodes[u].isOnRunway or data.nodes[v].isOnRunway) ? (dM * 12.0) : dM;
                            append(data.adj[u], { to: v, costM: cM, distM: dM, pushback: 0, name: "APT" });
                            if (!ce[2]) append(data.adj[v], { to: u, costM: cM, distM: dM, pushback: 0, name: "APT" });
                            var ak = (u < v) ? (u ~ ":" ~ v) : (v ~ ":" ~ u);
                            if (!contains(seenC, ak)) {
                                seenC[ak] = 1;
                                append(data.arcs, [u, v, 1]);
                            }
                        }
                        if (size(data.arcs) > 0) data.hasGroundnet = 1;
                    }
                }
                if (size(data.parkings) == 0 and size(cParks) > 0) {
                    var pIdx = 15000;
                    foreach (var cp; cParks) {
                        var pc = geo.Coord.new().set_latlon(cp.lat, cp.lon);
                        append(data.parkings, {
                            idx: pIdx, name: cp.name, number: "", label: cp.name,
                            lat: cp.lat, lon: cp.lon, coord: pc, heading: cp.heading,
                            radius: 18.0, type: cp.type, synthetic: 0
                        });
                        data.nodes[pIdx] = { idx: pIdx, lat: cp.lat, lon: cp.lon, coord: pc, isOnRunway: 0, isParking: 1 };
                        pIdx += 1;
                    }
                }
            }
        }
    }

    if (!data.hasGroundnet and size(data.taxiLines) > 0) {
        buildGraphFromTaxiLines(data);
    }

    if (size(data.parkings) == 0 and data.aptObj != nil) {
        var errP = [];
        var navParks = call(func(a) { return a.parking(); }, [data.aptObj], nil, nil, errP);
        if (size(errP) == 0 and navParks != nil and typeof(navParks) == "vector") {
            var pIdx = 10000;
            foreach (var np; navParks) {
                if (np == nil or !contains(np, "lat") or !contains(np, "lon")) continue;
                var la = np.lat; var lo = np.lon;
                if (la == nil or lo == nil) continue;
                var lbl = contains(np, "name") ? ("" ~ np.name) : ("P" ~ pIdx);
                var hdg = contains(np, "heading") ? (np.heading or 0.0) : 0.0;
                var c   = geo.Coord.new().set_latlon(la, lo);
                append(data.parkings, {
                    idx: pIdx, name: lbl, number: "", label: lbl,
                    lat: la, lon: lo, coord: c, heading: hdg, radius: 18.0, type: "ga",
                    synthetic: 0
                });
                pIdx += 1;
            }
        }
    }

    if (!data.hasGroundnet) {
        var fb = detectFallbackTaxiSide(rwys);
        data.fallbackSide = fb[0];
        data.fallbackOffM = fb[1];
    }

    airportCache[id] = data;
    print(sprintf("autotaxi: %s loaded | groundnet=%d | park=%d | nodes=%d | arcs=%d | fbSide=%d",
                  id, data.hasGroundnet, size(data.parkings), size(keys(data.nodes)), size(data.arcs), data.fallbackSide));
    return data;
};

