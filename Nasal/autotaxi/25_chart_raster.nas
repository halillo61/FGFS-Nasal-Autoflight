# --- Ekrandaki Haritadan (Pavement + Runway) 2D Izgara Rota Cozucu & Ayri Taksi Logu ---

var RASTER_CACHE = {};

var taxiLog = func(msg) {
    var home = getprop("/sim/fg-home") or "";
    if (size(home) == 0) return;
    var path = home ~ "/Export/autotaxi_debug.log";
    var tSec = getprop("/sim/time/elapsed-sec") or 0.0;
    var line = sprintf("[%.2fs] %s\n", tSec, msg);
    call(func {
        var f = io.open(path, "a");
        if (f != nil) {
            io.write(f, line);
            io.close(f);
        }
    }, [], nil, nil, var err = []);
};

var _xyFromRef = func(ref, lat, lon) {
    var dLat = (lat - ref[0]) * 111320.0;
    var dLon = (lon - ref[1]) * 111320.0 * ref[2];
    return [dLon, dLat];
};

var _coordFromXy = func(ref, x, y) {
    var lat = ref[0] + (y / 111320.0);
    var lon = ref[1] + (x / (111320.0 * ref[2]));
    return geo.Coord.new().set_latlon(lat, lon);
};

var _pointInRing = func(x, y, ring) {
    var n = size(ring);
    if (n < 3) return 0;
    var inside = 0;
    var j = n - 1;
    for (var i = 0; i < n; i += 1) {
        var xi = ring[i][0]; var yi = ring[i][1];
        var xj = ring[j][0]; var yj = ring[j][1];
        if (((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi)) {
            inside = !inside;
        }
        j = i;
    }
    return inside;
};

var _buildLocalPavements = func(data, ref) {
    var out = [];
    if (!contains(data, "pavements") or size(data.pavements) == 0) return out;
    foreach (var pav; data.pavements) {
        if (size(pav) == 0) continue;
        var rings = [];
        var minX = 1e9; var maxX = -1e9;
        var minY = 1e9; var maxY = -1e9;
        foreach (var rg; pav) {
            if (size(rg) < 3) continue;
            var pts = [];
            foreach (var c; rg) {
                var xy = _xyFromRef(ref, c.lat(), c.lon());
                append(pts, xy);
                if (size(rings) == 0) {
                    if (xy[0] < minX) minX = xy[0];
                    if (xy[0] > maxX) maxX = xy[0];
                    if (xy[1] < minY) minY = xy[1];
                    if (xy[1] > maxY) maxY = xy[1];
                }
            }
            if (size(pts) >= 3) append(rings, pts);
        }
        if (size(rings) > 0) {
            append(out, { rings: rings, minX: minX, maxX: maxX, minY: minY, maxY: maxY });
        }
    }
    return out;
};

var _buildLocalRunways = func(data, ref) {
    var out = [];
    if (size(data.runways) == 0) return out;
    foreach (var rw; data.runways) {
        var rLen = math.max(200.0, rw.length or 1000.0);
        var rWid = math.max(18.0, rw.width or 45.0);
        var hdg  = (rw.heading or 0.0) * D2R;
        var c0   = _xyFromRef(ref, rw.lat, rw.lon);
        var fx   = math.sin(hdg); var fy = math.cos(hdg);
        var rx   = math.cos(hdg); var ry = -math.sin(hdg);
        append(out, {
            x0: c0[0], y0: c0[1], len: rLen, halfW: (rWid * 0.5) + 4.0,
            fx: fx, fy: fy, rx: rx, ry: ry
        });
    }
    return out;
};

var _isInsideRunway = func(x, y, rwys) {
    foreach (var r; rwys) {
        var dx = x - r.x0; var dy = y - r.y0;
        var along = (dx * r.fx) + (dy * r.fy);
        if (along < -6.0 or along > (r.len + 6.0)) continue;
        var side = math.abs((dx * r.rx) + (dy * r.ry));
        if (side <= r.halfW) return 1;
    }
    return 0;
};

var _isInsidePavement = func(x, y, pavs) {
    foreach (var p; pavs) {
        if (x < p.minX or x > p.maxX or y < p.minY or y > p.maxY) continue;
        if (!_pointInRing(x, y, p.rings[0])) continue;
        var inHole = 0;
        for (var h = 1; h < size(p.rings); h += 1) {
            if (_pointInRing(x, y, p.rings[h])) { inHole = 1; break; }
        }
        if (!inHole) return 1;
    }
    return 0;
};

var getChartRaster = func(data) {
    if (data == nil or data.aptObj == nil or !contains(data, "pavements") or size(data.pavements) == 0) return nil;
    var id = data.aptId;
    if (contains(RASTER_CACHE, id)) return RASTER_CACHE[id];

    var ref = [data.aptObj.lat, data.aptObj.lon, math.max(0.2, math.cos(data.aptObj.lat * D2R))];
    var pavs = _buildLocalPavements(data, ref);
    if (size(pavs) == 0) return nil;
    var rwys = _buildLocalRunways(data, ref);

    var minX = 1e9; var maxX = -1e9;
    var minY = 1e9; var maxY = -1e9;
    foreach (var p; pavs) {
        if (p.minX < minX) minX = p.minX;
        if (p.maxX > maxX) maxX = p.maxX;
        if (p.minY < minY) minY = p.minY;
        if (p.maxY > maxY) maxY = p.maxY;
    }
    foreach (var r; rwys) {
        var x1 = r.x0 + r.fx * r.len; var y1 = r.y0 + r.fy * r.len;
        if (r.x0 < minX) minX = r.x0; if (r.x0 > maxX) maxX = r.x0;
        if (r.y0 < minY) minY = r.y0; if (r.y0 > maxY) maxY = r.y0;
        if (x1 < minX) minX = x1; if (x1 > maxX) maxX = x1;
        if (y1 < minY) minY = y1; if (y1 > maxY) maxY = y1;
    }
    minX -= 40.0; maxX += 40.0;
    minY -= 40.0; maxY += 40.0;

    var span = math.max(maxX - minX, maxY - minY);
    var cellM = math.clamp(span / 210.0, 10.0, 16.0);
    var cols  = int((maxX - minX) / cellM) + 1;
    var rows  = int((maxY - minY) / cellM) + 1;
    var total = cols * rows;
    var grid  = setsize([], total);
    var edgePen = setsize([], total);
    var aspCnt = 0; var rwyCnt = 0;

    for (var cy = 0; cy < rows; cy += 1) {
        var wy = minY + ((cy + 0.5) * cellM);
        var rowOff = cy * cols;
        for (var cx = 0; cx < cols; cx += 1) {
            var wx = minX + ((cx + 0.5) * cellM);
            var val = 0;
            if (_isInsideRunway(wx, wy, rwys)) {
                val = 2;
                rwyCnt += 1;
            } elsif (_isInsidePavement(wx, wy, pavs)) {
                val = 1;
                aspCnt += 1;
            }
            grid[rowOff + cx] = val;
            edgePen[rowOff + cx] = 1.0;
        }
    }

    # Cime komsu asfalt hucrelerine hafif kenar cezasi ver (rota otomatik serit ortalar)
    for (var ey = 1; ey < rows - 1; ey += 1) {
        var er = ey * cols;
        for (var ex = 1; ex < cols - 1; ex += 1) {
            var eIdx = er + ex;
            if (grid[eIdx] != 1) continue;
            if (grid[eIdx - 1] == 0 or grid[eIdx + 1] == 0 or
                grid[eIdx - cols] == 0 or grid[eIdx + cols] == 0) {
                edgePen[eIdx] = 2.4;
            }
        }
    }

    var rs = {
        aptId: id, ref: ref, minX: minX, minY: minY,
        cellM: cellM, cols: cols, rows: rows, grid: grid, edgePen: edgePen,
        aspCnt: aspCnt, rwyCnt: rwyCnt
    };
    RASTER_CACHE[id] = rs;
    taxiLog(sprintf("RASTER BUILD %s | %dx%d cell=%.1fm | asphalt=%d rwy=%d pavs=%d",
                    id, cols, rows, cellM, aspCnt, rwyCnt, size(pavs)));
    return rs;
};

var _snapCell = func(rs, x, y, preferAsphalt = 1) {
    var cx0 = math.clamp(int((x - rs.minX) / rs.cellM), 0, rs.cols - 1);
    var cy0 = math.clamp(int((y - rs.minY) / rs.cellM), 0, rs.rows - 1);
    var best = -1; var bestScore = 1e9;
    for (var rad = 0; rad <= 8; rad += 1) {
        for (var dy = -rad; dy <= rad; dy += 1) {
            var cy = cy0 + dy;
            if (cy < 0 or cy >= rs.rows) continue;
            for (var dx = -rad; dx <= rad; dx += 1) {
                var cx = cx0 + dx;
                if (cx < 0 or cx >= rs.cols) continue;
                var idx = (cy * rs.cols) + cx;
                var v = rs.grid[idx];
                if (v == 0) continue;
                var d = math.sqrt((dx * dx) + (dy * dy));
                var sc = d + ((preferAsphalt and v == 2) ? 2.2 : 0.0);
                if (sc < bestScore) { bestScore = sc; best = idx; }
            }
        }
        if (best >= 0 and rad >= 2) break;
    }
    return best;
};

var _rasterLineClear = func(rs, i1, i2, allowRunway = 1) {
    var x1 = math.mod(i1, rs.cols); var y1 = int(i1 / rs.cols);
    var x2 = math.mod(i2, rs.cols); var y2 = int(i2 / rs.cols);
    var dx = x2 - x1; var dy = y2 - y1;
    var steps = int(math.max(math.abs(dx), math.abs(dy)) * 2.0);
    if (steps <= 1) return 1;
    for (var s = 1; s < steps; s += 1) {
        var t = s / steps;
        var cx = int(x1 + (dx * t) + 0.5);
        var cy = int(y1 + (dy * t) + 0.5);
        if (cx < 0 or cx >= rs.cols or cy < 0 or cy >= rs.rows) return 0;
        var v = rs.grid[(cy * rs.cols) + cx];
        if (v == 0) return 0;
        if (!allowRunway and v == 2) return 0;
    }
    return 1;
};

var solveChartRasterRoute = func(data, startCoord, goalCoord, label = "", preferAsphaltGoal = 1) {
    var rs = getChartRaster(data);
    if (rs == nil) return nil;

    var sxy = _xyFromRef(rs.ref, startCoord.lat(), startCoord.lon());
    var gxy = _xyFromRef(rs.ref, goalCoord.lat(), goalCoord.lon());
    var sIdx = _snapCell(rs, sxy[0], sxy[1], 0);
    var gIdx = _snapCell(rs, gxy[0], gxy[1], preferAsphaltGoal);
    if (sIdx < 0 or gIdx < 0) {
        taxiLog(sprintf("RASTER MISS %s %s | sIdx=%d gIdx=%d", data.aptId, label, sIdx, gIdx));
        return nil;
    }

    var gx = math.mod(gIdx, rs.cols);
    var gy = int(gIdx / rs.cols);

    var gScore = {};
    var prev   = {};
    var closed = {};
    var heap   = [[0.0, sIdx]];
    gScore[sIdx] = 0.0;

    var hPush = func(item) {
        append(heap, item);
        var i = size(heap) - 1;
        while (i > 0) {
            var p = int((i - 1) / 2);
            if (heap[p][0] <= heap[i][0]) break;
            var tmp = heap[p]; heap[p] = heap[i]; heap[i] = tmp;
            i = p;
        }
    };
    var hPop = func {
        var top = heap[0];
        var last = pop(heap);
        if (size(heap) > 0) {
            heap[0] = last;
            var i = 0; var n = size(heap);
            while (1) {
                var l = (2 * i) + 1; var r = l + 1; var s = i;
                if (l < n and heap[l][0] < heap[s][0]) s = l;
                if (r < n and heap[r][0] < heap[s][0]) s = r;
                if (s == i) break;
                var tmp = heap[i]; heap[i] = heap[s]; heap[s] = tmp;
                i = s;
            }
        }
        return top;
    };

    var dirs = [
        [1, 0, 1.0], [-1, 0, 1.0], [0, 1, 1.0], [0, -1, 1.0],
        [1, 1, 1.4142], [-1, 1, 1.4142], [1, -1, 1.4142], [-1, -1, 1.4142]
    ];

    var found = 0; var guard = 0;
    while (size(heap) > 0 and guard < 35000) {
        guard += 1;
        var cur = hPop();
        var u = cur[1];
        if (contains(closed, u)) continue;
        closed[u] = 1;
        if (u == gIdx) { found = 1; break; }
        var ux = math.mod(u, rs.cols);
        var uy = int(u / rs.cols);
        var du = gScore[u];
        foreach (var dr; dirs) {
            var nx = ux + dr[0]; var ny = uy + dr[1];
            if (nx < 0 or nx >= rs.cols or ny < 0 or ny >= rs.rows) continue;
            var v = (ny * rs.cols) + nx;
            if (contains(closed, v)) continue;
            var vt = rs.grid[v];
            if (vt == 0) continue;
            var stepCost = dr[2] * ((vt == 2) ? 10.0 : rs.edgePen[v]);
            var ng = du + stepCost;
            if (!contains(gScore, v) or ng < gScore[v]) {
                gScore[v] = ng;
                prev[v] = u;
                var hx = gx - nx; var hy = gy - ny;
                hPush([ng + math.sqrt((hx * hx) + (hy * hy)), v]);
            }
        }
    }

    if (!found) {
        taxiLog(sprintf("RASTER NO PATH %s %s | expanded=%d", data.aptId, label, guard));
        return nil;
    }

    var rev = [];
    var curN = gIdx; var g2 = 0;
    while (curN != nil and g2 < 2000) {
        g2 += 1;
        append(rev, curN);
        if (curN == sIdx) break;
        curN = contains(prev, curN) ? prev[curN] : nil;
    }
    var raw = [];
    for (var i = size(rev) - 1; i >= 0; i -= 1) append(raw, rev[i]);

    # Duz cizgi sikistirma (string-pulling): asfalt/pist disina cikmadan maksimum duzlestir
    var pulled = [raw[0]];
    var i0 = 0; var rn = size(raw);
    while (i0 < rn - 1) {
        var bestJ = i0 + 1;
        var allowRwy = (rs.grid[raw[i0]] == 2) ? 1 : 0;
        for (var j = rn - 1; j > i0 + 1; j -= 1) {
            if (_rasterLineClear(rs, raw[i0], raw[j], allowRwy or (rs.grid[raw[j]] == 2))) {
                bestJ = j;
                break;
            }
        }
        append(pulled, raw[bestJ]);
        i0 = bestJ;
    }

    var wps = [];
    foreach (var ci; pulled) {
        var cx = math.mod(ci, rs.cols);
        var cy = int(ci / rs.cols);
        var wx = rs.minX + ((cx + 0.5) * rs.cellM);
        var wy = rs.minY + ((cy + 0.5) * rs.cellM);
        var c = _coordFromXy(rs.ref, wx, wy);
        append(wps, { lat: c.lat(), lon: c.lon(), coord: c, idx: -10 });
    }
    if (size(wps) > 0 and wps[size(wps) - 1].coord.distance_to(goalCoord) > 3.0) {
        append(wps, { lat: goalCoord.lat(), lon: goalCoord.lon(), coord: goalCoord, idx: -10 });
    }

    taxiLog(sprintf("RASTER OK %s %s | expanded=%d raw=%d pulled=%d wps=%d",
                    data.aptId, label, guard, size(raw), size(pulled), size(wps)));
    return wps;
};
