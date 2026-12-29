# ==============================================================================
# Modern Dairesel Aviyonik Yoke HUD (Sol Ust)
# - Buyutulmus & olceklenebilir kadran (/sim/autoflight-mouse/yoke-hud-scale)
# - Merkezde ince hareketleri belirginlestiren gorsel buyutme (pow 0.70)
# - Capraz Roll/Pitch cubuklari + Rudder + Parlayip Sonen THR & TRM olcekleri
# Yalnizca Mode 1 (Yoke modu) aktifken gorunur. Kisayol: Alt + H
# ==============================================================================

var BASE_W      = 264;
var BASE_H      = 200;

var CX          = 132;   # Dairesel kadran merkezi X
var CY          = 92;    # Dairesel kadran merkezi Y
var DIAL_R      = 52.0;  # Buyutulmus dairesel kadran yaricapi

var RUD_Y       = 164;   # Alt Rudder cubugu Y
var RUD_HW      = 66.0;  # Rudder yarim genisligi

var TAPE_TOP    = 40.0;  # Sol THR / Sag TRM dikey cubuk ust Y
var TAPE_H      = 104.0; # Dikey cubuk yuksekligi
var THR_X       = 36.0;  # Sol Throttle ekseni X
var TRM_X       = 228.0; # Sag Trim ekseni X

var IDLE_ALPHA  = 0.28;  # Degisiklik yokken THR/TRM sakin gorunurlugu
var FADE_HOLD   = 1.5;   # Degisiklikten sonra tam parlak kalma suresi (sn)
var FADE_OUT    = 0.8;   # Yumusak sonme suresi (sn)
var HUD_DT      = 0.04;  # 25 Hz akici guncelleme

var SCALE_PROP  = "/sim/autoflight-mouse/yoke-hud-scale";

# --- Dahili Durum ---
var initialized       = 0;
var enabled           = 1;
var manualPin         = 0;     # Alt+H / Alt+P ile Mouse Yoke disinda da goruntuleme kilidi
var lastNonGlanceMode = 0;

var hudWin      = nil;
var hudCanvas   = nil;
var hudRoot     = nil;

var bgCard      = nil;
var dialRing    = nil;
var pickupRing  = nil;
var rollBar     = nil;
var pitchBar    = nil;
var tetherLine  = nil;
var stickPip    = nil;
var rudFill     = nil;
var rudPip      = nil;
var txtStatus   = nil;
var txtMouseBadge = nil;
var lastMouseBadge = "";
var txtTelem    = nil;
var lastState   = "";

var thrScale    = nil;
var thrFill     = nil;
var thrPtr      = nil;
var thrLbl      = nil;
var thrValTxt   = nil;
var lastThr     = nil;
var thrTimer    = 0.0;

var trmScale    = nil;
var trmFill     = nil;
var trmPtr      = nil;
var trmLbl      = nil;
var trmValTxt   = nil;
var lastTrm     = nil;
var trmTimer    = 0.0;

var hudTimer    = nil;
var hudShown    = 0;

# Ekran ustu Yoke Yakalama (Pickup) Hedef Reticle'i
var PICKUP_W    = 220;
var PICKUP_H    = 140;
var pickupWin   = nil;
var pickupRingOuter = nil;
var pickupRingInner = nil;
var pickupCross = nil;
var pickupTxt   = nil;
var pickupShown = 0;
var pickupPhase = 0.0;

# --- Yardimci Fonksiyonlar ---

var isStandby = func {
    var v = getprop("/sim/autoflight/enabled");
    return (v != nil and !v) ? 1 : 0;
};

var isYokeMode = func {
    var mode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (mode != 3) lastNonGlanceMode = mode;
    if (mode == 1) return 1;
    # Yoke modundan anlik sag-tik yan bakisa (Mode 3) gecince panel kirpmasin
    if (mode == 3 and lastNonGlanceMode == 1) return 1;
    return 0;
};

var isAutolandActive = func {
    return getprop("/sim/autoland/active") ? 1 : 0;
};

var shouldShowHud = func {
    return !isStandby() and enabled and (isYokeMode() or isAutolandActive() or manualPin);
};

# Kucuk merkez hareketlerini kadranda net gostermek icin yumusak gorsel buyutme
var visCurve = func(v) {
    v = math.clamp(v, -1.0, 1.0);
    var a = math.abs(v);
    if (a < 0.001) return 0.0;
    var m = math.pow(a, 0.70);
    return v < 0 ? -m : m;
};

var getThrottleNorm = func {
    if (contains(globals, "controls") and contains(controls, "engines")) {
        foreach (var e; controls.engines) {
            if (e.selected != nil and !e.selected.getValue()) continue;
            var t = e.controls.getNode("throttle");
            if (t != nil and t.getValue() != nil) {
                return math.clamp(t.getValue(), 0.0, 1.0);
            }
        }
    }
    return math.clamp(getprop("/controls/engines/engine[0]/throttle") or 0.0, 0.0, 1.0);
};

var applyScaleAndPosition = func {
    if (hudWin == nil) return;
    var sc = math.clamp(getprop(SCALE_PROP) or 1.20, 0.80, 1.65);
    var wPx = int(BASE_W * sc);
    var hPx = int(BASE_H * sc);
    hudWin.setSize(wPx, hPx);
    if (hudCanvas != nil) {
        hudCanvas.set("size[0]", wPx);
        hudCanvas.set("size[1]", hPx);
    }
    hudWin.setPosition(18, 42);
};

var createHud = func {
    if (hudWin != nil) return;

    var sc = math.clamp(getprop(SCALE_PROP) or 1.20, 0.80, 1.65);
    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    hudWin = canvas.Window.new([int(BASE_W * sc), int(BASE_H * sc)], winType, "yoke-hud", 0, 0);
    hudWin.set("capture-events", 0);
    hudWin.setPosition(18, 42);

    hudCanvas = hudWin.createCanvas();
    hudCanvas.set("view[0]", BASE_W);
    hudCanvas.set("view[1]", BASE_H);
    hudCanvas.setColorBackground(0.0, 0.0, 0.0, 0.0);
    hudRoot = hudCanvas.createGroup();

    # === 1) ORTAK AEROSLATE PASTEL CAM ARKAPLAN ===
    bgCard = hudRoot.createChild("path")
        .rect(1, 1, BASE_W - 2, BASE_H - 2, {"border-radius": 10})
        .setColorFill(0.04, 0.07, 0.08, 0.80)
        .setColor(0.46, 0.82, 0.68, 0.48)
        .setStrokeLineWidth(1.1);

    hudRoot.createChild("path")
        .moveTo(10, 24).lineTo(BASE_W - 10, 24)
        .setColor(0.48, 0.78, 0.68, 0.18)
        .setStrokeLineWidth(0.9);

    txtStatus = hudRoot.createChild("text")
        .setText("YOKE")
        .setAlignment("left-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11.5)
        .setColor(0.52, 0.92, 0.74, 0.96)
        .setTranslation(12, 7);

    txtMouseBadge = hudRoot.createChild("text")
        .setText("Mouse (Default)")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(8.8)
        .setColor(0.68, 0.76, 0.80, 0.85)
        .setTranslation(CX, 8);

    hudRoot.createChild("text")
        .setText("[Alt+H] [Alt+J]")
        .setAlignment("right-top")
        .setFont("LiberationFonts/LiberationSans-Regular.ttf")
        .setFontSize(9.0)
        .setColor(0.56, 0.70, 0.66, 0.68)
        .setTranslation(BASE_W - 12, 8);

    # === 2) DAIRESEL AVIYONIK ROLL / PITCH KADRANI ===
    hudRoot.createChild("path")
        .circle(DIAL_R, CX, CY)
        .setColorFill(0.02, 0.05, 0.06, 0.62)
        .setStrokeLineWidth(0.0);

    dialRing = hudRoot.createChild("path")
        .circle(DIAL_R, CX, CY)
        .setColor(0.48, 0.86, 0.72, 0.62)
        .setStrokeLineWidth(1.3);

    hudRoot.createChild("path")
        .circle(DIAL_R * 0.50, CX, CY)
        .setColor(0.48, 0.82, 0.70, 0.26)
        .setStrokeLineWidth(0.9)
        .setStrokeDashArray([3, 3]);

    var ticks = hudRoot.createChild("path");
    for (var deg = 0; deg < 360; deg += 30) {
        var rad = deg * math.pi / 180.0;
        var isCardinal = (math.mod(deg, 90) == 0);
        var rIn = DIAL_R - (isCardinal ? 7.0 : 3.8);
        ticks.moveTo(CX + math.cos(rad) * rIn, CY + math.sin(rad) * rIn)
             .lineTo(CX + math.cos(rad) * DIAL_R, CY + math.sin(rad) * DIAL_R);
    }
    ticks.setColor(0.52, 0.86, 0.72, 0.50)
         .setStrokeLineWidth(1.0);

    hudRoot.createChild("path")
        .moveTo(CX - DIAL_R + 7, CY).lineTo(CX + DIAL_R - 7, CY)
        .moveTo(CX, CY - DIAL_R + 7).lineTo(CX, CY + DIAL_R - 7)
        .setColor(0.48, 0.82, 0.70, 0.22)
        .setStrokeLineWidth(0.9);

    pickupRing = hudRoot.createChild("path")
        .circle(8.5, CX, CY)
        .setColor(0.50, 0.86, 0.72, 0.42)
        .setStrokeLineWidth(1.1);

    rollBar = hudRoot.createChild("path")
        .setColor(0.52, 0.90, 0.74, 0.54)
        .setStrokeLineWidth(1.2);

    pitchBar = hudRoot.createChild("path")
        .setColor(0.52, 0.90, 0.74, 0.54)
        .setStrokeLineWidth(1.2);

    tetherLine = hudRoot.createChild("path")
        .setColor(0.54, 0.92, 0.76, 0.72)
        .setStrokeLineWidth(1.6)
        .setStrokeLineCap("round");

    stickPip = hudRoot.createChild("path")
        .moveTo(0, -5.8).lineTo(5.8, 0).lineTo(0, 5.8).lineTo(-5.8, 0).close()
        .setColorFill(0.52, 0.94, 0.76, 0.96)
        .setColor(0.94, 0.98, 0.96, 0.92)
        .setStrokeLineWidth(0.9)
        .setTranslation(CX, CY);

    # === 3) SOL DIKEY THROTTLE (GAZ) OLCEGI ===
    var abY = TAPE_TOP + TAPE_H * (1.0 - 0.82);

    thrLbl = hudRoot.createChild("text")
        .setText("THR")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.72, 0.88, 0.82, IDLE_ALPHA)
        .setTranslation(THR_X, 27);

    thrScale = hudRoot.createChild("path")
        .moveTo(THR_X, TAPE_TOP).lineTo(THR_X, TAPE_TOP + TAPE_H)
        .moveTo(THR_X - 7, TAPE_TOP).lineTo(THR_X + 2, TAPE_TOP)
        .moveTo(THR_X - 4, TAPE_TOP + TAPE_H * 0.25).lineTo(THR_X, TAPE_TOP + TAPE_H * 0.25)
        .moveTo(THR_X - 7, TAPE_TOP + TAPE_H * 0.50).lineTo(THR_X + 2, TAPE_TOP + TAPE_H * 0.50)
        .moveTo(THR_X - 4, TAPE_TOP + TAPE_H * 0.75).lineTo(THR_X, TAPE_TOP + TAPE_H * 0.75)
        .moveTo(THR_X - 7, TAPE_TOP + TAPE_H).lineTo(THR_X + 2, TAPE_TOP + TAPE_H)
        .moveTo(THR_X, abY).lineTo(THR_X + 5, abY)
        .setColor(0.50, 0.86, 0.72, IDLE_ALPHA)
        .setStrokeLineWidth(1.1);

    thrFill = hudRoot.createChild("path")
        .setColor(0.52, 0.90, 0.74, IDLE_ALPHA)
        .setStrokeLineWidth(4.0)
        .setStrokeLineCap("round");

    thrPtr = hudRoot.createChild("path")
        .moveTo(0, 0).lineTo(6, -3.5).lineTo(6, 3.5).close()
        .setColorFill(0.52, 0.90, 0.74, IDLE_ALPHA)
        .setStrokeLineWidth(0.0);

    thrValTxt = hudRoot.createChild("text")
        .setText("0%")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(10.0)
        .setColor(0.86, 0.96, 0.92, IDLE_ALPHA)
        .setTranslation(THR_X, TAPE_TOP + TAPE_H + 5);

    # === 4) SAG DIKEY ELEVATOR TRIM OLCEGI ===
    var trmMidY = TAPE_TOP + (TAPE_H / 2.0);

    trmLbl = hudRoot.createChild("text")
        .setText("TRM")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.70, 0.88, 0.94, IDLE_ALPHA)
        .setTranslation(TRM_X, 27);

    trmScale = hudRoot.createChild("path")
        .moveTo(TRM_X, TAPE_TOP).lineTo(TRM_X, TAPE_TOP + TAPE_H)
        .moveTo(TRM_X - 2, TAPE_TOP).lineTo(TRM_X + 7, TAPE_TOP)
        .moveTo(TRM_X, TAPE_TOP + TAPE_H * 0.25).lineTo(TRM_X + 4, TAPE_TOP + TAPE_H * 0.25)
        .moveTo(TRM_X - 5, trmMidY).lineTo(TRM_X + 7, trmMidY)
        .moveTo(TRM_X, TAPE_TOP + TAPE_H * 0.75).lineTo(TRM_X + 4, TAPE_TOP + TAPE_H * 0.75)
        .moveTo(TRM_X - 2, TAPE_TOP + TAPE_H).lineTo(TRM_X + 7, TAPE_TOP + TAPE_H)
        .setColor(0.50, 0.84, 0.92, IDLE_ALPHA)
        .setStrokeLineWidth(1.1);

    trmFill = hudRoot.createChild("path")
        .setColor(0.50, 0.86, 0.94, IDLE_ALPHA)
        .setStrokeLineWidth(3.6)
        .setStrokeLineCap("round");

    trmPtr = hudRoot.createChild("path")
        .moveTo(0, 0).lineTo(-6, -3.5).lineTo(-6, 3.5).close()
        .setColorFill(0.50, 0.86, 0.94, IDLE_ALPHA)
        .setStrokeLineWidth(0.0);

    trmValTxt = hudRoot.createChild("text")
        .setText("+0%")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(10.0)
        .setColor(0.84, 0.94, 0.98, IDLE_ALPHA)
        .setTranslation(TRM_X, TAPE_TOP + TAPE_H + 5);

    # === 5) ALT RUDDER CUBUGU + TELEMETRI ===
    hudRoot.createChild("text")
        .setText("L")
        .setAlignment("right-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.62, 0.80, 0.75, 0.72)
        .setTranslation(CX - RUD_HW - 5, RUD_Y);

    hudRoot.createChild("text")
        .setText("R")
        .setAlignment("left-center")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(9.0)
        .setColor(0.62, 0.80, 0.75, 0.72)
        .setTranslation(CX + RUD_HW + 5, RUD_Y);

    hudRoot.createChild("path")
        .moveTo(CX - RUD_HW, RUD_Y).lineTo(CX + RUD_HW, RUD_Y)
        .moveTo(CX, RUD_Y - 5).lineTo(CX, RUD_Y + 5)
        .moveTo(CX - RUD_HW, RUD_Y - 3.5).lineTo(CX - RUD_HW, RUD_Y + 3.5)
        .moveTo(CX + RUD_HW, RUD_Y - 3.5).lineTo(CX + RUD_HW, RUD_Y + 3.5)
        .moveTo(CX - RUD_HW * 0.5, RUD_Y - 2.5).lineTo(CX - RUD_HW * 0.5, RUD_Y + 2.5)
        .moveTo(CX + RUD_HW * 0.5, RUD_Y - 2.5).lineTo(CX + RUD_HW * 0.5, RUD_Y + 2.5)
        .setColor(0.48, 0.82, 0.70, 0.48)
        .setStrokeLineWidth(1.1);

    rudFill = hudRoot.createChild("path")
        .setColor(0.52, 0.90, 0.74, 0.90)
        .setStrokeLineWidth(3.4)
        .setStrokeLineCap("round");

    rudPip = hudRoot.createChild("path")
        .moveTo(0, -4.8).lineTo(4.8, 0).lineTo(0, 4.8).lineTo(-4.8, 0).close()
        .setColorFill(0.52, 0.94, 0.76, 0.96)
        .setColor(0.94, 0.98, 0.96, 0.90)
        .setStrokeLineWidth(0.9)
        .setTranslation(CX, RUD_Y);

    txtTelem = hudRoot.createChild("text")
        .setText("R +0%   P +0%   Y +0%")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationMono-Bold.ttf")
        .setFontSize(10.0)
        .setColor(0.88, 0.95, 0.92, 0.90)
        .setTranslation(CX, 179);
};

var createPickupOverlay = func {
    if (pickupWin != nil) return;

    var winType = contains(canvas.Window, "_CLASS") ? "overlay" : nil;
    pickupWin = canvas.Window.new([PICKUP_W, PICKUP_H], winType, "yoke-pickup-target", 0, 0);
    pickupWin.set("capture-events", 0);

    var pCanvas = pickupWin.createCanvas();
    pCanvas.setColorBackground(0.0, 0.0, 0.0, 0.0);
    var pRoot = pCanvas.createGroup();

    var pcx = PICKUP_W / 2.0;
    var pcy = PICKUP_H / 2.0;
    var hw  = 86.0;
    var hh  = 50.0;
    var br  = 16.0;

    # Yakalama bolgesinin dis kose parantezleri + kesikli sinir
    pickupRingOuter = pRoot.createChild("path")
        .moveTo(pcx - hw, pcy - hh + br).lineTo(pcx - hw, pcy - hh).lineTo(pcx - hw + br, pcy - hh)
        .moveTo(pcx + hw - br, pcy - hh).lineTo(pcx + hw, pcy - hh).lineTo(pcx + hw, pcy - hh + br)
        .moveTo(pcx - hw, pcy + hh - br).lineTo(pcx - hw, pcy + hh).lineTo(pcx - hw + br, pcy + hh)
        .moveTo(pcx + hw - br, pcy + hh).lineTo(pcx + hw, pcy + hh).lineTo(pcx + hw, pcy + hh - br)
        .setColor(1.0, 0.78, 0.18, 0.92)
        .setStrokeLineWidth(2.2)
        .setStrokeLineCap("round");

    # Dis kesikli alan cercevesi (hafif koyu dolgu ile parlak bulut uzerinde bile net)
    pRoot.createChild("path")
        .rect(pcx - hw, pcy - hh, hw * 2.0, hh * 2.0, {"border-radius": 8})
        .setColorFill(0.05, 0.03, 0.0, 0.22)
        .setColor(1.0, 0.78, 0.18, 0.40)
        .setStrokeLineWidth(1.1)
        .setStrokeDashArray([5, 5]);

    # Ic parlayan hedef halkasi
    pickupRingInner = pRoot.createChild("path")
        .circle(20.0, pcx, pcy)
        .setColor(1.0, 0.84, 0.22, 0.95)
        .setStrokeLineWidth(2.0);

    # Merkez nisangah artisi
    pickupCross = pRoot.createChild("path")
        .moveTo(pcx - 28, pcy).lineTo(pcx - 8, pcy)
        .moveTo(pcx + 8, pcy).lineTo(pcx + 28, pcy)
        .moveTo(pcx, pcy - 28).lineTo(pcx, pcy - 8)
        .moveTo(pcx, pcy + 8).lineTo(pcx, pcy + 28)
        .circle(2.5, pcx, pcy)
        .setColor(1.0, 0.92, 0.45, 0.96)
        .setStrokeLineWidth(1.6)
        .setStrokeLineCap("round");

    pickupTxt = pRoot.createChild("text")
        .setText("CATCH YOKE")
        .setAlignment("center-top")
        .setFont("LiberationFonts/LiberationSans-Bold.ttf")
        .setFontSize(11)
        .setColor(1.0, 0.86, 0.30, 0.96)
        .setTranslation(pcx, pcy + 27);

    pickupWin.hide();
    pickupShown = 0;
};

var updatePickupOverlay = func {
    if (pickupWin == nil) return;

    var hasMouse = contains(globals, "addon_mouse") and ishash(globals["addon_mouse"]) and
                   contains(addon_mouse, "yokePickup") and contains(addon_mouse, "yokeLocked") and
                   (!contains(addon_mouse, "isMouseActive") or addon_mouse.isMouseActive());
    var needPickup = !isStandby() and isYokeMode() and hasMouse and
                     addon_mouse.yokePickup and !addon_mouse.yokeLocked;

    if (!needPickup) {
        if (pickupShown) {
            pickupWin.hide();
            pickupShown = 0;
        }
        return;
    }

    var w = getprop("/sim/startup/xsize") or 1920;
    var h = getprop("/sim/startup/ysize") or 1080;
    var tx = ((addon_mouse.pickupTargetX * 0.5) + 0.5) * w;
    var ty = (0.5 - (addon_mouse.pickupTargetY * 0.5)) * h;

    pickupWin.setPosition(int(tx - (PICKUP_W / 2.0)), int(ty - (PICKUP_H / 2.0)));

    if (!pickupShown) {
        pickupWin.show();
        pickupShown = 1;
    }

    # Dikkat cekici yumusak nabiz efekti
    pickupPhase += HUD_DT * 6.5;
    var pulse = 0.72 + (0.28 * math.sin(pickupPhase));
    pickupRingOuter.setColor(1.0, 0.78, 0.18, pulse);
    pickupRingInner.setColor(1.0, 0.86, 0.25, pulse);
    pickupTxt.setColor(1.0, 0.86, 0.30, pulse);
};

var updateThrottleVisual = func(thr, alpha) {
    var isHigh = (thr >= 0.82);
    var r = isHigh ? 0.96 : 0.52;
    var g = isHigh ? 0.78 : 0.90;
    var b = isHigh ? 0.42 : 0.74;

    var botY = TAPE_TOP + TAPE_H;
    var curY = botY - (thr * TAPE_H);

    thrScale.setColor(r, g, b, 0.62 * alpha);
    thrLbl.setColor(0.74, 0.88, 0.82, 0.90 * alpha);

    thrFill.reset();
    if (thr > 0.005) {
        thrFill.moveTo(THR_X, botY).lineTo(THR_X, curY)
               .setColor(r, g, b, 0.94 * alpha);
    }

    thrPtr.setTranslation(THR_X + 3, curY);
    thrPtr.setColorFill(r, g, b, 0.96 * alpha);

    thrValTxt.setColor(isHigh ? 0.98 : 0.88, isHigh ? 0.86 : 0.96, isHigh ? 0.58 : 0.92, 0.96 * alpha);
    thrValTxt.setText(sprintf("%.0f%%", thr * 100.0));
};

var updateTrimVisual = func(trm, alpha) {
    var r = 0.50;
    var g = 0.86;
    var b = 0.94;

    var midY = TAPE_TOP + (TAPE_H / 2.0);
    var curY = midY - (trm * (TAPE_H / 2.0));

    trmScale.setColor(r, g, b, 0.62 * alpha);
    trmLbl.setColor(0.70, 0.88, 0.94, 0.90 * alpha);

    trmFill.reset();
    if (math.abs(trm) > 0.004) {
        trmFill.moveTo(TRM_X, midY).lineTo(TRM_X, curY)
               .setColor(r, g, b, 0.94 * alpha);
    }

    trmPtr.setTranslation(TRM_X - 3, curY);
    trmPtr.setColorFill(r, g, b, 0.96 * alpha);

    trmValTxt.setColor(0.84, 0.94, 0.98, 0.96 * alpha);
    trmValTxt.setText(sprintf("%+.0f%%", trm * 100.0));
};

var calcFadeAlpha = func(t, minAlpha = nil) {
    var base = (minAlpha != nil) ? minAlpha : IDLE_ALPHA;
    if (t <= 0.0) return base;
    if (t >= FADE_OUT) return 1.0;
    return base + ((1.0 - base) * (t / FADE_OUT));
};

var updateVisibility = func {
    var show = shouldShowHud() ? 1 : 0;
    if (hudWin != nil and show != hudShown) {
        hudShown = show;
        if (show) {
            hudWin.show();
        } else {
            hudWin.hide();
        }
    }
    updatePickupOverlay();
};

var hudStep = func {
    if (isStandby()) return;
    # Yakalama hedefi Yoke HUD kapali olsa bile Mode 1'de calisir
    updatePickupOverlay();

    if (!shouldShowHud() or hudWin == nil) return;

    var ail  = math.clamp(getprop("/controls/flight/aileron") or 0.0, -1.0, 1.0);
    var elev = math.clamp(getprop("/controls/flight/elevator") or 0.0, -1.0, 1.0);
    var rud  = math.clamp(getprop("/controls/flight/rudder") or 0.0, -1.0, 1.0);

    # Ince hareketleri belirginlestiren gorsel olcek (sayisal yuzde gercek degeri gosterir)
    var vAil  = visCurve(ail);
    var vElev = visCurve(elev);
    var vRud  = visCurve(rud);

    var rxOff = vAil * (DIAL_R - 2.0);
    var pyOff = -vElev * (DIAL_R - 2.0);

    var rSpanY = math.sqrt(math.max(0.0, (DIAL_R * DIAL_R) - (rxOff * rxOff)));
    var pSpanX = math.sqrt(math.max(0.0, (DIAL_R * DIAL_R) - (pyOff * pyOff)));

    rollBar.reset();
    if (rSpanY > 1.0) {
        rollBar.moveTo(CX + rxOff, CY - rSpanY).lineTo(CX + rxOff, CY + rSpanY);
    }

    pitchBar.reset();
    if (pSpanX > 1.0) {
        pitchBar.moveTo(CX - pSpanX, CY + pyOff).lineTo(CX + pSpanX, CY + pyOff);
    }

    var mag = math.sqrt((vAil * vAil) + (vElev * vElev));
    var px = vAil;
    var py = -vElev;
    if (mag > 1.0) {
        px = px / mag;
        py = py / mag;
    }
    var sx = CX + (px * (DIAL_R - 2.0));
    var sy = CY + (py * (DIAL_R - 2.0));

    stickPip.setTranslation(sx, sy);

    tetherLine.reset();
    if (mag > 0.025) {
        tetherLine.moveTo(CX, CY).lineTo(sx, sy);
    }

    var rx = CX + (vRud * RUD_HW);
    rudPip.setTranslation(rx, RUD_Y);
    rudFill.reset();
    if (math.abs(vRud) > 0.01) {
        rudFill.moveTo(CX, RUD_Y).lineTo(rx, RUD_Y);
    }

    txtTelem.setText(sprintf("R %+3.0f%%   P %+3.0f%%   Y %+3.0f%%",
                             ail * 100.0, elev * 100.0, rud * 100.0));

    var state = "active";
    var inThrottleMode = 0;
    var alOn = isAutolandActive();
    var inYoke = isYokeMode();
    if (alOn) {
        state = "autoland";
    } elsif (!inYoke) {
        state = "monitor";
    } elsif (contains(globals, "addon_mouse") and ishash(globals["addon_mouse"]) and
             contains(addon_mouse, "yokeLocked") and contains(addon_mouse, "yokePickup") and
             (!contains(addon_mouse, "isMouseActive") or addon_mouse.isMouseActive())) {
        if (addon_mouse.yokeLocked) {
            state = "locked";
            inThrottleMode = 1;
        } elsif (addon_mouse.yokePickup) {
            state = "pickup";
        }
    }

    if (state != lastState) {
        lastState = state;
        if (state == "autoland") {
            txtStatus.setText("AUTOPILOT");
            txtStatus.setColor(0.50, 0.88, 0.96, 0.96);
            bgCard.setColor(0.48, 0.84, 0.92, 0.56);
            dialRing.setColor(0.50, 0.86, 0.94, 0.70);
            pickupRing.setColor(0.50, 0.86, 0.94, 0.42);
        } elsif (state == "monitor") {
            txtStatus.setText("MONITOR");
            txtStatus.setColor(0.68, 0.86, 0.80, 0.92);
            bgCard.setColor(0.46, 0.80, 0.68, 0.42);
            dialRing.setColor(0.48, 0.82, 0.70, 0.56);
            pickupRing.setColor(0.48, 0.82, 0.70, 0.36);
        } elsif (state == "locked") {
            txtStatus.setText("LOCK / THR");
            txtStatus.setColor(0.96, 0.82, 0.46, 0.96);
            bgCard.setColor(0.94, 0.80, 0.44, 0.62);
            dialRing.setColor(0.94, 0.80, 0.44, 0.72);
            pickupRing.setColor(0.94, 0.80, 0.44, 0.58);
        } elsif (state == "pickup") {
            txtStatus.setText("CENTER CURSOR");
            txtStatus.setColor(0.96, 0.82, 0.46, 0.96);
            bgCard.setColor(0.94, 0.80, 0.44, 0.72);
            dialRing.setColor(0.94, 0.80, 0.44, 0.78);
            pickupRing.setColor(0.96, 0.84, 0.48, 0.92);
        } else {
            txtStatus.setText("YOKE");
            txtStatus.setColor(0.52, 0.92, 0.74, 0.96);
            bgCard.setColor(0.46, 0.82, 0.68, 0.48);
            dialRing.setColor(0.48, 0.86, 0.72, 0.62);
            pickupRing.setColor(0.50, 0.86, 0.72, 0.42);
        }
    }

    if (txtMouseBadge != nil) {
        var mb = "Mouse (Default)";
        if (contains(globals, "addon_mouse") and contains(addon_mouse, "getMouseModeBadge")) {
            mb = addon_mouse.getMouseModeBadge();
        }
        if (mb != lastMouseBadge) {
            lastMouseBadge = mb;
            txtMouseBadge.setText(mb);
            if (mb == "Mouse (AddOn)") {
                txtMouseBadge.setColor(0.28, 0.90, 0.58, 0.98);
            } elsif (mb == "AddOn: Standby") {
                txtMouseBadge.setColor(0.96, 0.60, 0.26, 0.96);
            } else {
                txtMouseBadge.setColor(0.68, 0.76, 0.80, 0.85);
            }
        }
    }

    var minTapeAlpha = (!inYoke or alOn) ? 0.68 : IDLE_ALPHA;

    var thr = getThrottleNorm();
    if (lastThr == nil) {
        lastThr = thr;
    } elsif (math.abs(thr - lastThr) > 0.002) {
        lastThr = thr;
        thrTimer = FADE_HOLD + FADE_OUT;
    }
    if (inThrottleMode) {
        thrTimer = FADE_HOLD + FADE_OUT;
    } elsif (thrTimer > 0.0) {
        thrTimer -= HUD_DT;
        if (thrTimer < 0.0) thrTimer = 0.0;
    }
    updateThrottleVisual(thr, calcFadeAlpha(thrTimer, minTapeAlpha));

    var trm = math.clamp(getprop("/controls/flight/elevator-trim") or 0.0, -1.0, 1.0);
    if (lastTrm == nil) {
        lastTrm = trm;
    } elsif (math.abs(trm - lastTrm) > 0.0004) {
        lastTrm = trm;
        trmTimer = FADE_HOLD + FADE_OUT;
    } elsif (trmTimer > 0.0) {
        trmTimer -= HUD_DT;
        if (trmTimer < 0.0) trmTimer = 0.0;
    }
    updateTrimVisual(trm, calcFadeAlpha(trmTimer, minTapeAlpha));
};

var setEnabled = func(val) {
    enabled = val ? 1 : 0;
    if (!enabled) manualPin = 0;
    setprop("/sim/yoke-hud/enabled", enabled);
    updateVisibility();
};

var isPanelShown = func {
    return shouldShowHud() ? 1 : 0;
};

var setPanelMaster = func(on) {
    manualPin = on ? 1 : 0;
    setEnabled(on ? 1 : 0);
};

var toggle = func {
    if (isStandby()) { gui.popupTip("AddOn: Standby", 1.6); return; }
    var visNow = shouldShowHud();
    if (!visNow) {
        # Yoke/Autoland disindaysa (Mode 0/2) Alt+H ile ac ve sabitle; Yoke icindeyse sadece enabled=1 yap
        manualPin = (!isYokeMode() and !isAutolandActive()) ? 1 : 0;
        setEnabled(1);
        gui.popupTip("Yoke HUD & Airport Bounds: ON (Alt+H)", 1.8);
    } else {
        manualPin = 0;
        setEnabled(0);
        gui.popupTip("Yoke HUD & Airport Bounds: OFF (Alt+H)", 1.8);
    }
};

var init = func {
    if (initialized) return;
    initialized = 1;

    var scNode = props.globals.getNode(SCALE_PROP);
    if (scNode == nil or scNode.getValue() == nil) {
        scNode = props.globals.initNode(SCALE_PROP, 1.20, "DOUBLE");
    }
    scNode.setAttribute("userarchive", 1);

    var ykEnNode = props.globals.initNode("/sim/yoke-hud/enabled", 1, "BOOL");
    ykEnNode.setAttribute("userarchive", 0);
    ykEnNode.setBoolValue(1);
    enabled = getprop("/sim/yoke-hud/enabled") ? 1 : 0;
    lastNonGlanceMode = getprop("/devices/status/mice/mouse[0]/mode") or 0;
    if (lastNonGlanceMode == 3) lastNonGlanceMode = 0;

    createHud();
    createPickupOverlay();
    updateVisibility();

    setlistener("/devices/status/mice/mouse[0]/mode", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/current-view/internal", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/current-view/view-number", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/autoland/active", func { updateVisibility(); }, 0, 0);
    setlistener("/sim/autoflight/enabled", func { updateVisibility(); }, 0, 0);
    setlistener(SCALE_PROP, func { applyScaleAndPosition(); }, 0, 0);
    setlistener("/sim/yoke-hud/enabled", func(n) {
        enabled = n.getValue() ? 1 : 0;
        if (!enabled) manualPin = 0;
        updateVisibility();
    }, 0, 0);

    hudTimer = maketimer(HUD_DT, hudStep);
    hudTimer.start();

    print("yoke_hud: loaded (Scale=", getprop(SCALE_PROP), " | Alt+H)");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (n.getValue()) init();
}, 1, 0);
