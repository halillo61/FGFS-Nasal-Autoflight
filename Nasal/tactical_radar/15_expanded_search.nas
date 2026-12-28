# ==============================================================================
# Taktik Radar - Buyutulmus Radar Modu, Geometri Olcekleme & ICAO Arama Modulu
# ==============================================================================

var icaoBtnGrp = nil;
var curWinW    = 316;
var curWinH    = 346;
var curWinX    = -1;
var curWinY    = -1;

var ensureUi = func {
    if (icaoBtnGrp != nil or radarRoot == nil) return;

    icaoBtnGrp = radarRoot.createChild("group");
    icaoBtnGrp.createChild("path")
        .rect(244, 38, 62, 20, {"border-radius": 5})
        .setColorFill(0.08, 0.18, 0.23, 0.88)
        .setColor(0.50, 0.86, 0.94, 0.72)
        .setStrokeLineWidth(1.0);
    icaoBtnGrp.createChild("text")
        .setText("ICAO")
        .setAlignment("center-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.88, 0.96, 0.98, 0.96)
        .setTranslation(275, 48);
    icaoBtnGrp.hide();
};

var hideExpandedUi = func {
    if (icaoBtnGrp != nil) icaoBtnGrp.hide();
};

var syncExpandedUi = func {
    ensureUi();
    if (btnMapTxt != nil) {
        btnMapTxt.setText(expanded ? "SHRINK" : "MAP");
        btnMapTxt.setFontSize(expanded ? 7.8 : 9.5);
    }
    if (icaoBtnGrp != nil) {
        if (expanded and !krokiMode and !groundMode) {
            icaoBtnGrp.show();
        } else {
            icaoBtnGrp.hide();
        }
    }
};

var getMaxRangeIdx = func {
    return expanded ? (size(RANGES_NM) - 1) : 5;
};

var getAirportCap = func {
    return expanded ? 50 : 28;
};

var applyWindowGeometry = func(force = 0) {
    if (radarWin == nil) return;
    var w = getprop("/sim/startup/xsize") or 1920;
    var h = getprop("/sim/startup/ysize") or 1080;

    var targetW = WIN_W;
    var targetH = WIN_H;
    var targetX = int(math.max(18, w - targetW - 18));
    var targetY = int(math.max(280, h - targetH - 22));

    if (expanded) {
        var sc = groundMode ? 2.35 : EXP_SCALE;
        targetW = int(WIN_W * sc);
        targetH = int(WIN_H * sc);
        targetX = int(math.max(20, (w - targetW) * 0.5));
        targetY = int(math.max(40, (h - targetH) * 0.5));
    }

    if (!force and targetW == curWinW and targetH == curWinH and targetX == curWinX and targetY == curWinY) {
        return;
    }

    curWinW = targetW;
    curWinH = targetH;
    curWinX = targetX;
    curWinY = targetY;

    radarWin.setSize(curWinW, curWinH);
    if (radarCanvas != nil) {
        radarCanvas.set("size[0]", curWinW);
        radarCanvas.set("size[1]", curWinH);
        radarCanvas.set("view[0]", WIN_W);
        radarCanvas.set("view[1]", WIN_H);
    }
    radarWin.setPosition(curWinX, curWinY);
};

var submitIcaoSearch = func {
    var raw = getprop(SEARCH_PROP) or "";
    var txt = string.uc(string.trim(raw));
    if (size(txt) < 3) {
        gui.popupTip("Enter at least 3-4 ICAO characters (e.g. LTFM)", 2.2);
        return;
    }
    var err = [];
    var apt = call(airportinfo, [txt], nil, nil, err);
    if (size(err) > 0 or apt == nil) {
        gui.popupTip("Airport not found: " ~ txt, 2.5);
        return;
    }
    setManualTarget(apt.id);
};

var openIcaoSearchDialog = func {
    var dlgName = "addon-radar-icao-search";
    setprop(SEARCH_PROP, getprop(TARGET_PROP) or "");
    fgcommand("dialog-close", props.Node.new({ "dialog-name": dlgName }));

    var dlg = gui.Widget.new();
    dlg.set("name", dlgName);
    dlg.set("layout", "vbox");

    var hdr = dlg.addChild("group");
    hdr.set("layout", "hbox");
    hdr.addChild("text").set("label", "Search Airport (ICAO)");
    hdr.addChild("empty").set("stretch", "1");
    var xBtn = hdr.addChild("button");
    xBtn.set("pref-width", 20);
    xBtn.set("pref-height", 20);
    xBtn.set("legend", "X");
    xBtn.set("key", "Esc");
    xBtn.setBinding("dialog-close");

    dlg.addChild("hrule");

    var msg = dlg.addChild("text");
    msg.set("label", "Click box and enter ICAO (e.g. LTFM, LTBS, LFMN, EDDF, KJFK):");

    var inp = dlg.addChild("input");
    inp.set("name", "icao-input");
    inp.set("halign", "fill");
    inp.set("pref-width", 220);
    inp.set("live", 1);
    inp.set("property", SEARCH_PROP);
    inp.setBinding("dialog-apply");

    var btns = dlg.addChild("group");
    btns.set("layout", "hbox");
    btns.addChild("empty").set("stretch", "1");

    var okBtn = btns.addChild("button");
    okBtn.set("legend", "SEARCH");
    okBtn.set("default", 1);
    okBtn.set("key", "Enter");
    okBtn.setBinding("dialog-apply");
    okBtn.setBinding("nasal", "tactical_radar.submitIcaoSearch();");
    okBtn.setBinding("dialog-close");

    var cancelBtn = btns.addChild("button");
    cancelBtn.set("legend", "CANCEL");
    cancelBtn.set("key", "Esc");
    cancelBtn.setBinding("dialog-close");

    fgcommand("dialog-new", dlg.prop());
    fgcommand("dialog-show", props.Node.new({ "dialog-name": dlgName }));
};

var handleExpandedClick = func(x, y) {
    if (expanded and !krokiMode and !groundMode and
        x >= 244 and x <= 306 and y >= 38 and y <= 58) {
        openIcaoSearchDialog();
        return 1;
    }
    return 0;
};

var toggleExpand = func {
    expanded = !expanded;
    if (expanded) {
        enabled = 1;
    } else {
        if (rangeIdx > 5) rangeIdx = 5;
    }
    if (contains(globals, "tactical_radar_kroki") and contains(tactical_radar_kroki, "markDirty")) {
        tactical_radar_kroki.markDirty();
    }
    applyWindowGeometry(1);
    updateRadarVisibility();
    if (!krokiMode and !groundMode) {
        refreshNavData(1);
    }
    drawCompactRadar();
};
