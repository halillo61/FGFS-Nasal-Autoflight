# ==============================================================================
# MSFS Mouse Yoke & HUD Oyun Ici Ayar Penceresi (Canvas Dialog)
# Acma / Kapama: Alt + J  veya  Ust Menu -> View -> MSFS Mouse Yoke Ayarlari
# Tum ayarlar otomatik olarak autosave_2024_1.xml dosyasina kaydedilir.
# ==============================================================================

var ROOT = "/sim/msfs-mouse";

var dialogWin = nil;
var menuAdded = 0;

var getP = func(name, defVal) {
    var v = getprop(ROOT ~ "/" ~ name);
    return (v == nil) ? defVal : v;
};

var setP = func(name, val) {
    setprop(ROOT ~ "/" ~ name, val);
};

var closeDialog = func {
    if (dialogWin != nil) {
        var w = dialogWin;
        dialogWin = nil;
        w.del();
    }
};

var openDialog = func {
    if (dialogWin != nil) {
        closeDialog();
        return;
    }

    var win = canvas.Window.new([455, 695], "dialog");
    win.setTitle("MSFS Mouse Yoke Ayarlari  [Alt+J]");
    win.del = func {
        dialogWin = nil;
        call(canvas.Window.del, [], me);
    };
    dialogWin = win;

    var root = win.getCanvas(1)
        .set("background", canvas.style.getColor("bg_color"))
        .createGroup();

    var vbox = canvas.VBoxLayout.new();
    vbox.setContentsMargin(10);
    vbox.setSpacing(6);
    win.setLayout(vbox);

    # --- Yardimci: Deger (+/-) satiri ---
    var addStepperRow = func(title, propName, step, minV, maxV, fmtFn) {
        var row = canvas.HBoxLayout.new();
        row.setSpacing(6);

        var lbl = canvas.gui.widgets.Label.new(root, canvas.style, {})
            .setText(title)
            .setFixedSize(215, 24);
        row.addItem(lbl);

        var valLbl = canvas.gui.widgets.Label.new(root, canvas.style, {})
            .setText(fmtFn(getP(propName, minV)))
            .setFixedSize(70, 24);

        var btnMinus = canvas.gui.widgets.Button.new(root, canvas.style, {})
            .setText("-")
            .setFixedSize(34, 24)
            .listen("clicked", func {
                var cur = getP(propName, minV);
                var nv = math.clamp(cur - step, minV, maxV);
                setP(propName, nv);
                valLbl.setText(fmtFn(nv));
            });

        var btnPlus = canvas.gui.widgets.Button.new(root, canvas.style, {})
            .setText("+")
            .setFixedSize(34, 24)
            .listen("clicked", func {
                var cur = getP(propName, minV);
                var nv = math.clamp(cur + step, minV, maxV);
                setP(propName, nv);
                valLbl.setText(fmtFn(nv));
            });

        row.addItem(btnMinus);
        row.addItem(valLbl);
        row.addItem(btnPlus);
        vbox.addItem(row);
        return valLbl;
    };

    # --- 1) UCAK PROFILI ---
    var r1 = canvas.gui.widgets.HorizontalRule.new(root, canvas.style, {});
    r1.setText("Ucak Profili");
    vbox.addItem(r1);

    var profInfo = canvas.gui.widgets.Label.new(root, canvas.style, {});
    var updateProfLabel = func {
        var mode = getP("profile-mode", "auto");
        var act = contains(globals, "msfs_mouse") ? msfs_mouse.getProfileLabel() : mode;
        var modeTxt = (mode == "auto") ? ("Otomatik -> " ~ act) : ("Sabit: " ~ act);
        profInfo.setText("Aktif Profil: " ~ modeTxt);
    };
    updateProfLabel();
    vbox.addItem(profInfo);

    var profRow = canvas.HBoxLayout.new();
    profRow.setSpacing(6);
    var presets = [
        ["Oto", "auto"],
        ["Genel (GA)", "ga"],
        ["Savas Jeti", "jet"],
        ["Helikopter", "heli"]
    ];
    foreach (var pr; presets) {
        (func(label, key) {
            var b = canvas.gui.widgets.Button.new(root, canvas.style, {})
                .setText(label)
                .setFixedSize(94, 26)
                .listen("clicked", func {
                    setP("profile-mode", key);
                    if (contains(globals, "msfs_mouse")) {
                        msfs_mouse.refreshProfile(key != "auto" ? 1 : 0);
                    }
                    updateProfLabel();
                    gui.popupTip("Profil: " ~ label, 1.5);
                });
            profRow.addItem(b);
        })(pr[0], pr[1]);
    }
    vbox.addItem(profRow);

    # --- 2) HASSASIYET VE EGIRILER ---
    var r2 = canvas.gui.widgets.HorizontalRule.new(root, canvas.style, {});
    r2.setText("Yoke, Gaz & Yumusatma");
    vbox.addItem(r2);

    var lblDz  = addStepperRow("Olu Bolge (Deadzone):", "deadzone", 0.005, 0.00, 0.12,
                               func(v) sprintf("%.1f%%", v * 100.0));
    var lblCub = addStepperRow("Egri Sertligi (Kubik):", "curve-cubic", 0.05, 0.00, 0.85,
                               func(v) sprintf("%.0f%%", v * 100.0));
    var lblThr = addStepperRow("Gaz (Throttle) Hizi:", "throttle-sens", 0.2, 0.6, 3.4,
                               func(v) sprintf("%.1fx", v));
    var lblTau = addStepperRow("Hidrolik Yumusatma (ms):", "smoothing-tau", 0.005, 0.010, 0.090,
                               func(v) sprintf("%.0f ms", v * 1000.0));
    var lblSc  = addStepperRow("Yoke HUD Boyutu:", "yoke-hud-scale", 0.10, 0.80, 1.60,
                               func(v) sprintf("%.0f%%", v * 100.0));

    # --- 3) OZELLIK ANAHTARLARI ---
    var r3 = canvas.gui.widgets.HorizontalRule.new(root, canvas.style, {});
    r3.setText("Ozellikler & HUD");
    vbox.addItem(r3);

    var addToggle = func(label, fullProp, onChange = nil) {
        var cb = canvas.gui.widgets.CheckBox.new(root, canvas.style, {})
            .setText(label)
            .setChecked(getprop(fullProp) ? 1 : 0);
        cb.listen("toggled", func(e) {
            var v = int(e.detail.checked);
            setprop(fullProp, v);
            if (onChange != nil) onChange(v);
        });
        vbox.addItem(cb);
        return cb;
    };

    addToggle("Hidrolik Yoke Yumusatma Filtresi", ROOT ~ "/smoothing-enabled");
    addToggle("Hiza Duyarli Yer Rudder'i (Taksi / Kalkis)", ROOT ~ "/smart-ground-rudder");
    addToggle("Sol Tik Birakinca Rudder Merkezlensin", ROOT ~ "/rudder-autocenter");
    addToggle("Kokpitte Sag Tik Birakinca Kamera Ortalansin", ROOT ~ "/cockpit-glance-reset");
    addToggle("TrackIR Tarzi Kafa Egilmesi (Yan Bakis)", ROOT ~ "/head-lean-enabled");
    addToggle("Dinamik G-Force & Inis Kafa Hissi", ROOT ~ "/head-motion-enabled");
    addToggle("Sol Ust Yoke HUD & Havaalani Sinirlari (Alt+H)", "/sim/yoke-hud/enabled", func(v) {
        if (contains(globals, "yoke_hud")) yoke_hud.setEnabled(v);
    });
    addToggle("3D Havaalani & Pist Sinir Vurgusu (Kokpit)", ROOT ~ "/airport-bounds-enabled");
    addToggle("3D Havaalani ICAO Isim Etiketleri", ROOT ~ "/airport-labels-enabled");
    addToggle("Yaklasma Tuneli & HUD (Yoke Modu / Alt+G)", "/sim/approach-assist/enabled", func(v) {
        if (contains(globals, "approach_hud")) approach_hud.setEnabled(v);
    });
    addToggle("Inis Kalitesi Analiz Karti (Butter Meter)", ROOT ~ "/landing-card-enabled");
    addToggle("Inis Takimi & Yukseklik (Callout) Uyarilari", ROOT ~ "/callouts-enabled");
    addToggle("Minimalist Ust Seyir Seridi (Alt+K)", ROOT ~ "/cruise-strip-enabled");

    # --- 4) ALT BUTONLAR ---
    var foot = canvas.HBoxLayout.new();
    foot.setSpacing(8);

    var btnRadar = canvas.gui.widgets.Button.new(root, canvas.style, {})
        .setText("Radar [Alt+M]")
        .setFixedSize(108, 28)
        .listen("clicked", func {
            if (contains(globals, "tactical_radar")) tactical_radar.toggle();
        });

    var btnAuto = canvas.gui.widgets.Button.new(root, canvas.style, {})
        .setText("Autoland [Alt+L]")
        .setFixedSize(118, 28)
        .listen("clicked", func {
            if (contains(globals, "tactical_radar")) tactical_radar.onAutolandTrigger();
        });

    var btnReset = canvas.gui.widgets.Button.new(root, canvas.style, {})
        .setText("Sifirla")
        .setFixedSize(84, 28)
        .listen("clicked", func {
            setP("profile-mode", "auto");
            setP("deadzone", 0.03);
            setP("curve-cubic", 0.60);
            setP("throttle-sens", 1.6);
            setP("smoothing-enabled", 1);
            setP("smoothing-tau", 0.035);
            setP("smart-ground-rudder", 1);
            setP("rudder-autocenter", 1);
            setP("cockpit-glance-reset", 1);
            setP("head-lean-enabled", 1);
            setP("head-motion-enabled", 1);
            setP("yoke-hud-scale", 1.20);
            setP("airport-bounds-enabled", 1);
            setP("airport-labels-enabled", 1);
            setP("landing-card-enabled", 1);
            setP("callouts-enabled", 1);
            setP("cruise-strip-enabled", 1);
            if (contains(globals, "msfs_mouse")) msfs_mouse.refreshProfile(0);
            gui.popupTip("Ayarlar varsayilana sifirlandi", 1.8);
            closeDialog();
            openDialog();
        });

    var btnClose = canvas.gui.widgets.Button.new(root, canvas.style, {})
        .setText("Kapat")
        .setFixedSize(76, 28)
        .listen("clicked", func { closeDialog(); });

    foot.addItem(btnRadar);
    foot.addItem(btnAuto);
    foot.addStretch(1);
    foot.addItem(btnReset);
    foot.addItem(btnClose);
    vbox.addItem(foot);
};

var toggle = func {
    openDialog();
};

var addMenubarItem = func {
    if (menuAdded) return;
    var viewMenu = props.globals.getNode("/sim/menubar/default/menu[1]");
    if (viewMenu == nil) return;

    foreach (var it; viewMenu.getChildren("item")) {
        if (it.getValue("name") == "msfs-mouse-settings") {
            menuAdded = 1;
            return;
        }
    }

    var item = viewMenu.addChild("item");
    item.setValue("name", "msfs-mouse-settings");
    item.setValue("label", "MSFS Mouse Yoke Ayarlari...");
    item.setValue("key", "Alt-J");
    var b = item.addChild("binding");
    b.setValue("command", "nasal");
    b.setValue("script", "if (contains(globals, \"msfs_settings\")) msfs_settings.toggle();");
    menuAdded = 1;
    fgcommand("gui-redraw");
};

setlistener("/sim/signals/fdm-initialized", func(n) {
    if (!n.getValue()) return;
    settimer(addMenubarItem, 1.0);
    print("msfs_settings: yuklendi (Alt+J / View menusu)");
}, 1, 0);
