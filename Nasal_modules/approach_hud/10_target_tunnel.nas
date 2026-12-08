# --- 3D HUD-Yesili Yaklasma Tuneli ---

var clearTunnel = func {
    foreach (var n; tunnelNodes) {
        if (n != nil) n.remove();
    }
    tunnelNodes = [];
    tunnelBuiltFor = "";
};

var setupRunwayCoords = func(rwy, aptElevM) {
    var rwyHdg = rwy.heading or 0.0;
    var thr = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    var td  = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
    td.apply_course_distance(rwyHdg, (rwy.threshold or 0.0) + TOUCHDOWN_OFFSET_M);

    var g = geodinfo(td.lat(), td.lon());
    var elevM = (g != nil) ? g[0] : (aptElevM or 0.0);

    lockedThrCoord = thr;
    lockedTdCoord  = td;
    lockedRwyElevM = elevM;
};

var buildTunnel = func(rwy, aptElevM, key) {
    clearTunnel();
    if (rwy == nil or modelPath == "") return;

    setupRunwayCoords(rwy, aptElevM);
    var rwyHdg = rwy.heading or 0.0;
    var backCourse = rwyHdg + 180.0;
    foreach (var distM; TUNNEL_SEG_CENTERS_M) {
        var pos = geo.Coord.new().set_latlon(lockedTdCoord.lat(), lockedTdCoord.lon());
        pos.apply_course_distance(backCourse, distM);
        pos.set_alt(lockedRwyElevM + (distM * TAN_GS) + TUNNEL_ALT_OFFSET_M);

        var err = [];
        var node = call(geo.put_model, [modelPath, pos, rwyHdg, -GLIDE_ANGLE_DEG, 0.0], nil, nil, err);
        if (size(err) == 0 and node != nil) {
            append(tunnelNodes, node);
        }
    }
    tunnelBuiltFor = key;
};

# --- Plansiz Ucusta ve Acik Denizde Akilli Havaalani & Pist Secimi ---

var scoreAirportList = func(airports, ac, acHdg, maxDistNM) {
    var bestScore = 1e9;
    var bestApt   = nil;
    var bestRwyId = nil;
    var bestRwy   = nil;

    foreach (var apt; airports) {
        if (apt == nil or apt.runways == nil) continue;
        foreach (var rId; keys(apt.runways)) {
            if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
            var rwy = apt.runways[rId];
            if (rwy == nil or rwy.lat == nil or rwy.lon == nil) continue;

            var thr = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
            var distNM = ac.distance_to(thr) * M_TO_NM;
            if (maxDistNM > 0 and distNM > maxDistNM) continue;

            var bearing = ac.course_to(thr);
            var aheadErr = math.abs(normdeg180(bearing - acHdg));

            var rwyHdg = rwy.heading or 0.0;
            var radialFromThr = thr.course_to(ac);
            var locErr = math.abs(normdeg180(radialFromThr - (rwyHdg + 180.0)));
            var hdgErr = math.abs(normdeg180(acHdg - rwyHdg));

            var score = distNM * 3.2;

            # Arka tarafta kalan havaalanlarina ceza (cok yakin degilse)
            if (distNM > 1.5 and aheadErr > 75.0) {
                score += (aheadErr - 75.0) * 2.4 + 80.0;
            } else {
                score += aheadErr * 0.45;
            }

            score += locErr * 0.70 + hdgErr * 0.60;

            if ((rwy.length or 0) < 900.0) score += 12.0;

            if (lockedAptId == apt.id and lockedRwyId == rId) {
                score -= 18.0;
            }

            if (score < bestScore) {
                bestScore = score;
                bestApt   = apt;
                bestRwyId = rId;
                bestRwy   = rwy;
            }
        }
    }

    if (bestApt == nil) return nil;
    return { apt: bestApt, rwyId: bestRwyId, rwy: bestRwy };
};

# --- Akilli Inis Angajmani & Cok Pistli / Paralel Pist Secimi ---
var findEngagedRunway = func(airports, ac, acHdg, acAltFt, iasKt, vsFpm) {
    if (airports == nil or size(airports) == 0) return nil;

    var bestScore = 1e9;
    var bestApt   = nil;
    var bestRwyId = nil;
    var bestRwy   = nil;

    foreach (var apt; airports) {
        if (apt == nil or apt.runways == nil) continue;
        var aptElevM = apt.elevation or 0.0;

        foreach (var rId; keys(apt.runways)) {
            if (rId == nil or size(rId) == 0 or rId[0] == `H`) continue;
            var rwy = apt.runways[rId];
            if (rwy == nil or rwy.lat == nil or rwy.lon == nil) continue;

            var rwyHdg = rwy.heading or 0.0;
            var td = geo.Coord.new().set_latlon(rwy.lat, rwy.lon);
            td.apply_course_distance(rwyHdg, (rwy.threshold or 0.0) + TOUCHDOWN_OFFSET_M);

            var distTdM = ac.distance_to(td);
            var distNM  = distTdM * M_TO_NM;
            var key     = apt.id ~ ":" ~ rId;
            var isCur   = (engagedKey == key);

            # 0) Ucak sinifina gore yaklasma hizi ve tirmanis/pas-gecme filtresi
            var maxIas = isCur ? dropMaxIasKt : engageMaxIasKt;
            if (iasKt > maxIas) continue;

            var maxVs = isCur ? DROP_MAX_VS_FPM : ENGAGE_MAX_VS_FPM;
            if (vsFpm > maxVs) continue;

            var minNM = isCur ? ENGAGE_DROP_MIN_NM : ENGAGE_MIN_NM;
            var maxNM = isCur ? ENGAGE_DROP_MAX_NM : ENGAGE_MAX_NM;
            if (distNM < minNM or distNM > maxNM) continue;

            # 1) Pistin yaklasma tarafinda (final koridoru) olma kontrolu
            var backCourse = rwyHdg + 180.0;
            var radial = td.course_to(ac);
            var locSigned = normdeg180(radial - backCourse);
            var locErr = math.abs(locSigned);
            var maxLoc = isCur ? 30.0 : 22.0;
            if (locErr > maxLoc) continue;

            # 2) Ucak burnunun ve rotanin bu piste yonelik olma kontrolu
            var hdgErr   = math.abs(normdeg180(acHdg - rwyHdg));
            var brgToTd  = ac.course_to(td);
            var aheadErr = math.abs(normdeg180(brgToTd - acHdg));
            var maxHdg   = isCur ? 48.0 : 35.0;
            var maxAhead = isCur ? 42.0 : 30.0;
            if (hdgErr > maxHdg or aheadErr > maxAhead) continue;

            # 3) Gercekci inis irtifasi ve alt suzulus acisi kontrolu
            var relAltFt  = acAltFt - (aptElevM * M_TO_FT);
            var idealGsFt = distTdM * TAN_GS * M_TO_FT;
            var maxAltFt  = math.min(7500.0, idealGsFt + (isCur ? 3200.0 : 2800.0));
            if (relAltFt < 40.0 or relAltFt > maxAltFt) continue;

            if (distNM > 1.2) {
                var gsDeg = math.atan2(relAltFt / M_TO_FT, distTdM) * 180.0 / math.pi;
                var minGs = isCur ? DROP_MIN_GS_DEG : ENGAGE_MIN_GS_DEG;
                if (gsDeg < minGs) continue;
            }

            # 4) Cok pistli / paralel pist ayrimi: dik sapma + ileri rota izdusumu
            var xtrackM = distTdM * math.abs(math.sin(locSigned * D2R));
            var projDist = math.min(distTdM * 0.75, 2500.0);
            var proj = geo.Coord.new(ac).apply_course_distance(acHdg, projDist);
            var projDistTd = proj.distance_to(td);
            var projRadial = (projDistTd > 10.0) ? td.course_to(proj) : backCourse;
            var projXtrackM = projDistTd * math.abs(math.sin(normdeg180(projRadial - backCourse) * D2R));

            var score = (xtrackM * 0.045) + (projXtrackM * 0.065) +
                        (locErr * 1.4) + (hdgErr * 0.9) + (aheadErr * 0.8) +
                        (distNM * 1.8);

            if ((rwy.length or 0.0) < 800.0) score += 8.0;
            if (isCur) score -= 18.0;

            if (score < bestScore) {
                bestScore = score;
                bestApt   = apt;
                bestRwyId = rId;
                bestRwy   = rwy;
            }
        }
    }

    if (bestApt == nil) return nil;
    return { apt: bestApt, rwyId: bestRwyId, rwy: bestRwy };
};

var scanStep = func {
    var alAct = getprop("/sim/autoland/active") ? 1 : 0;
    if (!enabled or (!isPanelShown() and !alAct)) return;

    var ac = geo.aircraft_position();
    if (ac == nil) return;
    var acHdg   = getAircraftHeading();
    var acAltFt = getprop("/position/altitude-ft") or 0.0;
    var iasKt   = getAirspeedKt();
    var vsFpm   = getVerticalSpeedFpm();

    var canEngage = updateFlightPhase();
    var prioInfo  = getPriorityTargetInfo();
    var prioApt   = nil;
    if (prioInfo != nil) {
        var pErr = [];
        prioApt = call(airportinfo, [prioInfo.id], nil, nil, pErr);
        if (size(pErr) > 0) prioApt = nil;
    }

    var airports = findAirportsWithinRange(MAX_SCAN_NM);
    if (airports == nil) airports = [];
    if (prioApt != nil) {
        var hasP = 0;
        foreach (var a; airports) {
            if (a != nil and a.id == prioApt.id) { hasP = 1; break; }
        }
        if (!hasP) append(airports, prioApt);
    }

    # 1) Oncelik: Ucak gemisi angajmani (Nimitz / Eisenhower vb.)
    var carrierRes = nil;
    if (canEngage and (prioInfo == nil or !prioInfo.strict)) {
        carrierRes = findEngagedCarrier(ac, acHdg, acAltFt, iasKt, vsFpm);
    }

    if (carrierRes != nil) {
        tunnelEngaged   = 1;
        engagedKey      = carrierRes.key;
        lockedIsCarrier = 1;
        lockedTargetTag = "CVN";
        lockedAptId     = "CVN";
        lockedAptName   = carrierRes.name;
        lockedRwyId     = carrierRes.rwyId;
        lockedRwyObj    = nil;
        lockedAptElevM  = carrierRes.elevM;
        lockedRwyElevM  = carrierRes.elevM;
        lockedRwyHdg    = carrierRes.hdg;
        lockedRwyLenM   = carrierRes.lenM;
        lockedThrCoord  = carrierRes.coord;
        lockedTdCoord   = carrierRes.coord;

        var now = getprop("/sim/time/elapsed-sec") or 0.0;
        if (tunnelBuiltFor != carrierRes.key or (now - carrierLastBuild) >= 4.5) {
            buildCarrierTunnel(carrierRes.coord, carrierRes.hdg, carrierRes.elevM, carrierRes.key);
        }
        updateHudVisibility();
        return;
    }

    lockedIsCarrier = 0;
    lockedTargetTag = "";

    # 2) Havaalani inis angajmani (Autoland veya manuel pist seciliyse direkt ona kilitlen)
    var manualRwyId = getprop(MANUAL_RWY_PROP) or "";
    var alActive    = getprop("/sim/autoland/active") ? 1 : 0;
    var engagedRes  = nil;

    if (prioApt != nil and size(manualRwyId) > 0 and prioApt.runways != nil and contains(prioApt.runways, manualRwyId)) {
        var mRwy = prioApt.runways[manualRwyId];
        if (mRwy != nil and mRwy.lat != nil and mRwy.lon != nil) {
            var mThr = geo.Coord.new().set_latlon(mRwy.lat, mRwy.lon);
            var mDistNM = ac.distance_to(mThr) * M_TO_NM;
            # Autoland aktifken secilen pistin 3D tuneli havada oldugun surece (35 NM'e kadar) kesintisiz acik kalir
            if (alActive and !isOnGroundRaw() and mDistNM <= 35.0) {
                engagedRes = { apt: prioApt, rwyId: manualRwyId, rwy: mRwy };
            }
        }
    }

    if (engagedRes == nil and canEngage) {
        if (prioApt != nil and prioInfo.strict) {
            engagedRes = findEngagedRunway([prioApt], ac, acHdg, acAltFt, iasKt, vsFpm);
        }
        if (engagedRes == nil and size(airports) > 0) {
            engagedRes = findEngagedRunway(airports, ac, acHdg, acAltFt, iasKt, vsFpm);
        }
    }

    var res = engagedRes;
    if (res != nil) {
        tunnelEngaged = 1;
        engagedKey = res.apt.id ~ ":" ~ res.rwyId;
        if (alActive) {
            lockedTargetTag = "AUTO";
        } elsif (prioInfo != nil and res.apt.id == prioInfo.id) {
            lockedTargetTag = prioInfo.tag;
        }
    } else {
        tunnelEngaged = 0;
        engagedKey = "";
        if (size(tunnelNodes) > 0) {
            clearTunnel();
        }
        if (prioApt != nil and size(manualRwyId) > 0 and prioApt.runways != nil and contains(prioApt.runways, manualRwyId)) {
            res = { apt: prioApt, rwyId: manualRwyId, rwy: prioApt.runways[manualRwyId] };
            lockedTargetTag = alActive ? "AUTO" : prioInfo.tag;
        }
        if (res == nil and prioApt != nil and prioInfo.strict) {
            res = scoreAirportList([prioApt], ac, acHdg, 0);
            if (res != nil) lockedTargetTag = prioInfo.tag;
        }
        if (res == nil and prioApt != nil) {
            var pCoord = geo.Coord.new().set_latlon(prioApt.lat, prioApt.lon);
            if ((ac.distance_to(pCoord) * M_TO_NM) <= 120.0) {
                res = scoreAirportList([prioApt], ac, acHdg, 0);
                if (res != nil) lockedTargetTag = prioInfo.tag;
            }
        }
        if (res == nil and size(airports) > 0) {
            res = scoreAirportList(airports, ac, acHdg, MAX_SCAN_NM);
        }
        if (res == nil) {
            var nearest = airportinfo();
            if (nearest != nil) {
                res = scoreAirportList([nearest], ac, acHdg, 0);
            }
        }
    }

    if (res == nil) {
        if (lockedAptId != nil) {
            lockedAptId    = nil;
            lockedAptName  = "";
            lockedRwyId    = nil;
            lockedRwyObj   = nil;
            lockedThrCoord = nil;
            lockedTdCoord  = nil;
            clearTunnel();
        }
        updateHudVisibility();
        return;
    }

    var key = res.apt.id ~ ":" ~ res.rwyId;
    if (res.apt.id != lockedAptId or res.rwyId != lockedRwyId) {
        lockedAptId    = res.apt.id;
        lockedAptName  = res.apt.name or "";
        lockedRwyId    = res.rwyId;
        lockedRwyObj   = res.rwy;
        lockedAptElevM = res.apt.elevation or 0.0;
        lockedRwyHdg   = res.rwy.heading or 0.0;
        lockedRwyLenM  = res.rwy.length or 0.0;
        setupRunwayCoords(res.rwy, lockedAptElevM);
    }

    # 3D tunel SADECE bir piste inis icin angaje olununca kurulur
    if (tunnelEngaged and tunnelBuiltFor != key) {
        buildTunnel(lockedRwyObj, lockedAptElevM, key);
    }

    updateHudVisibility();
};

