# FGFS-Nasal-Autoflight — Tam Kapsamlı Davranış & Regresyon Sözleşmesi (`INVARIANTS.md`)

> Her kural doğrudan kaynak koddan çıkarılmıştır. Büyük güncelleme öncesi/sonrası `python3 scripts/check_invariants.py` çalıştırılır. Kodda tespit edilen gerçek açıklar **Bölüm 10 (Sınav Bulguları & Bilinen Eksikler)** altında listelenir.

---

## 1. Yükleme Sırası, AddOn & Standby Mimarisi (`addon-main.nas`, `addon-config.xml`)
- **Deterministik yükleme sırası (`addon-main.nas:33-89`):** `addon_mouse` → `mouse_settings`, `yoke_hud`, `airport_hud`, `flight_assist` → `approach_hud` → `autotaxi` → `autoland` → `tactical_radar_kroki` → `tactical_radar`. Duplicate namespace guard aktif.
- **Açılış varsayılanları (`addon-main.nas:30-31`):** `/sim/autoflight/enabled = 1`, `/sim/autoflight-mouse/enabled = 0` (stok fareye açılışta dokunulmaz).
- **Non-intrusive `addon-config.xml`:** `<mice>` override **yok**; `<autopilot n="950">` (`Systems/autoflight-inner-loops.xml`, `n="100"` ile çakışmaz).
- **Kısayollar (`addon-config.xml:19-103`):** `Alt+G` Approach HUD, `Alt+H` Yoke HUD, `Alt+J` Settings, `Alt+K` Cruise Strip, `Alt+L` Autoland/Kroki, `Alt+M` Radar, `Alt+P` Tüm Paneller, `Alt+T` Force Trim, `Ctrl+Alt+T` Reset Trim.
- **Standby (`AddOn Active / Standby`):** `/sim/autoflight/enabled = 0` → paneller gizlenir, `smoothTimer`/`headMotion` durur, stok `Mouse (Default)` geri yüklenir.
- **`Alt+P` ilk açılış kuralı (`flight_assist.nas:419-431`):** Yalnızca ilk `Alt+P` açılışında (`!firstPanelOpenDone`) `Mouse (AddOn)` otomatik açılır; sonraki `Alt+P` yalnızca UI aç/kapatır.
- **Toast:** `showSuiteToast` `"overlay"` (2024.2 `canvas.Window._CLASS` varsa) + `capture-events: 0`.

---

## 2. AddOn Mouse, Kamera & STOVL (`Nasal/addon_mouse/`, `Systems/addon-mouse-modes.xml`)
- **Mod 0 (işaretçi):** Dokunulmaz; sağ-tık bırakınca **auto-center YAPILMAZ**.
- **Mod 1 (`Tab` — Yoke):** `constrained=false`, `pass-through=false`, `crosshair`.
  - LMB drag = rudder (yer ölçeklemesi: `gs <= 20 kt` → `%100`, `20..90+ kt` → `%38`).
  - MMB drag = throttle (`-(dy/h)*sens`), MMB click = `yokeLocked` toggle (gaz modu).
  - Wheel: gaz modunda `0.005` (`Alt`), `0.02` (normal), `0.05` (`Shift`); normalde trim `0.0001`/`0.001`/`0.01`; `Ctrl+Wheel` zoom, `Ctrl+MMB` zoom reset, `Shift+MMB` Force Trim.
- **Mod 2 (`Tab` 2.) / Mod 3 (RMB hold):** Mutlak ekran-kenar kamera (`±150°` hdg, `±70°` pitch, `VIEW_DEADZONE=0.02`, `VIEW_EDGE_MARGIN=0.05`).
- **`stockMouseBackup` + `reinit(input)` (`10_modes_input.nas:372-436`):** Stok `button[0]` ve `button[2]` korunur; yalnızca `addon-mouse-modes.xml` alt düğümleri üzerine yazılır; aç/kapa sonrası `fgcommand("reinit", {subsystem: "input"})` zorunludur.
- **`fromYoke` RMB auto-center (`10_modes_input.nas:533-599`):** `resetCockpitViewSmooth()` (`0.18s`, `normdeg180`) **yalnızca** `fromYoke == 1` ve `cfgGlanceReset` ve kokpit içindeyken çalışır.
- **Anti-snap pickup (`00_profile_physics.nas:278-308`):** `YOKE_PICKUP_RADIUS = 0.12`; `|dx|` veya `|dy| > 0.12` ise kilitlenir, imleç `±0.12` içine girince devralır.
- **Hidrolik yumuşatma:** `SMOOTH_DT = 0.016s` (~60 Hz), `smoothing-tau = 0.035s` (`0.005..0.15`).
- **Force Trim (`10_modes_input.nas:3-25`):** `newT = clamp(curT + curE * 0.85, -1, 1)`, elevator `0.14s`'de `0`'a gider; `resetTrim` `0.18s`.
- **STOVL / Auto-Hover (`00_profile_physics.nas:256-260`):** `auto-hover-cmd > 0.5` veya `stovl-blend > 0.5` iken `rudderAutoCenter` ve yoke-lock rudder sıfırlama kapatılır.
- **Head-lean / Head-motion:** Varsayılan kapalı (`0`). `head-lean` `|relH| > 65°` üstünde `0.14m` (max `0.25m`), uçağın dahili `pilot_view_limiter`'ı varsa pasif. View değişiminde `clearHeadMotion(0)`.
- **Autopilot çıkışı:** `autoland.stop()` koşulsuz `addon_mouse.onAutopilotReleased()` çağırır (`yokeLocked=0`, `yokePickup=0`, `lastThrottleY=nil`).

---

## 3. Piste Angajman, Yaklaşma Tüneli & Görsel HUD (`Nasal/approach_hud/`)
### Angajman Eşikleri & Histerezis (`00_state_aircraft.nas:12-27`, `10_target_tunnel.nas:104-195`)
- **Uçuş fazı:** `MIN_TUNNEL_AGL_FT = 60.0`; yer→hava geçişinde `DEPARTURE_HOLD_SEC = 25.0` boyunca angajman bloke.
- **Hız kategorileri (engage / drop kt):** `heli` `95/112`, `light_jet` `205/230`, `fighter` `265/295`, `heavy` `245/270`, `ga` `115/132` (`vfe ∈ (110, 240]` ise `max(115, vfe*1.10)` / `+20`).
- **Kara pisti kapıları (yeni angajman / elde tutma):**
  - `VS`: `<= 350 / <= 650 fpm`
  - `distTd`: `0.25..13.0 NM` / `0.18..14.5 NM`
  - `locErr`: `<= 22° / <= 30°` | `hdgErr`: `<= 35° / <= 48°` | `aheadErr`: `<= 30° / <= 42°`
  - `relAltFt`: `[40, min(7500, idealGs + 2800/3200)]` ft
  - `min GS` (`distNM > 1.2` iken): `>= 0.9° / >= 0.45°`
  - Skor: `xtrack*0.045 + projXtrack*0.065 + locErr*1.4 + hdgErr*0.9 + aheadErr*0.8 + distNM*1.8` (`len<800m: +8`, `isCur: -18`).
- **Uçak gemisi (`findEngagedCarrier`):** `deckHdg = shipHdg - 9.0`, `GLIDE = 3.5°`, `deckElev = 20m`, `dist 0.16..8.0 / 0.10..9.0 NM`, `loc 24/30°`, `hdg 38/46°`, `ahead 32/42°`, `relAlt [40, min(5000, gs+2200)] ft`, `4.5s`'de bir yeniden kurulum.
- **Autoland bypass (`10_target_tunnel.nas:267-276`):** `autoland/active` + `!onGround` + `manual-target-rwy` geçerli + `dist <= 35.0 NM` → tüm kapıları (AGL/hold/VS/IAS/loc/GS) bypass edip `[AUTO]` olarak zorla angaje olur.
- **Tünel geometrisi:** Kara `13` segment (`[750..12750]m`), `GLIDE = 3.0°`, `TOUCHDOWN_OFFSET_M = 274m`, `TUNNEL_ALT_OFFSET_M = 4.0m`. Carrier `6` segment (`[650..5650]m`), `+2.5m`.
- **İki katmanlı tünel rengi & fade (`20_canvas_hud.nas:429-478`):**
  - `updateTunnelVisuals()` `hudStep()` içinde `isPanelShown()` erken dönüşünden **önce** çalışır.
  - Yeşil `(0.16, 0.96, 0.48)`, Turuncu `(1.00, 0.64, 0.14)` (`loc>=2°` veya `gsErr>=0.25°`), Kırmızı `(1.00, 0.26, 0.22)` (`loc>=5°` veya `gsErr>=0.65°`). `FLARE`/`ROLLOUT` veya (`dist<0.25NM && loc<3°`) → yeşil.
  - Fade: `min(distFade(0.60→0.08NM), aglFade(250→35ft))`; `wall-alpha = ta * 0.06`, `line-alpha = ta * 0.28`, `tk = 0.22`.
- **Ortak property köprüsü:** `/sim/approach-assist/engaged`, `engaged-apt`, `engaged-rwy` (+ `eta-sec`).
- **Gear uyarısı & callout (`20_canvas_hud.nas:289-357`):** Sabit iniş takımı değilse `agl ∈ (25, 550)`, `vs < -120`, `ias <= dropMax`, `gearPos < 0.85` → `! LANDING GEAR UP !`. Sesli/görsel irtifa: `[500, 400, 300, 200, 100, 50, 30, 20, 10] ft`.

---

## 4. 3D Havaalanı & Pist Sınır HUD'ı (`Nasal/airport_hud.nas`, `Models/hud_*.xml`)
- **Slot/menzil:** `4` havaalanı + `4` pist slotu. `SCAN_RANGE_NM = 45.0`, prio `<= 80.0`, `OCEAN_MAX_NM = 65.0`. `SCAN_DT = 0.5s`, `FADE_LERP_SEC = 1.0s`.
- **Görünürlük kapıları:** `isEnabled() && isCockpitView() && isAirborne()`; kalkışta `400 ft AGL`'ye kadar gizli (`TAKEOFF_SHOW_AGL_FT`), sonra `90 ft AGL`'ye kadar açık (`LANDING_HIDE_AGL_FT`). Yüklemede havadaysa (`>= 200 ft`) direkt açılır.
- **Sönümleme (fade):** Havaalanı `3.0 → 1.5 NM`, Pist `0.90 → 0.15 NM`.
- **Renk & alpha ayrımı (Katman 1 = "Nereye gidiyorum?"):**
  - `hud_apt_0..3.xml`: `wall-alpha`, `wire-alpha`, `label-alpha` ayrı.
  - `hud_rwy_0..3.xml`: `wall-alpha`, `wire-alpha` ayrı.
  - `hud_tunnel.xml`: `tunnel-wall-alpha`, `tunnel-line-alpha` ayrı.
  - Aktif alan: parlak yeşil `(0.20, 1.00, 0.50)`, `wall=0.08*f`, `wire=0.90*f`, etiket açık.
  - Diğer alanlar (aktif varken): koyu soluk mavi `(0.10, 0.24, 0.42)`, `wall=0.02*f`, `wire=0.24*f`, `label-alpha=0.0`.
  - Aktif alanda hedef pist: parlak yeşil (`wall=0.12*f`, `wire=0.92*f`); diğer pistler: çok soluk mavi (`wall=0.015*f`, `wire=0.20*f`).
- **Slot yeniden kullanımı / anti-flash (`0→1`):** `wasAct == 0` → `rwyK = 1.0` (eski değerden lerp etmez). Gizli slotta `alpha = 0.0`. Aktif pistte `wall <= rwyFade * 0.12`, `wire <= rwyFade * 0.92` tavanlı.
- **Reciprocal eşleşme:** `rwyMatchesId` ters pist numarasını (`mod(n+17,36)+1` ve `L↔R`, `C↔C`) eşler.

---

## 5. Yoke HUD, Flight Assist & Settings (`yoke_hud.nas`, `flight_assist.nas`, `mouse_settings.nas`)
- **Yoke HUD:** `264×200`, `25 Hz`, durum önceliği: `AUTOPILOT` → `MONITOR` → `LOCK / THR` → `CENTER CURSOR` → `YOKE`. Üstte canlı `txtMouseBadge` (`Mouse (AddOn)` yeşil / `AddOn: Standby` turuncu / `Mouse (Default)` gri).
- **Butter Meter:** `>= 6s` havada & `maxAgl >= 60ft`; `0.65s` peak-G. Dereceler: `<=85` BUTTER, `<=165` SMOOTH, `<=265` GOOD, `<=420` FIRM, `>420` HARD.
- **Top Cruise Strip (`Alt+K`):** `815×32`, `y=30`, dış kameralarda da görünür.

---

## 6. Tactical Radar & Kroki (`Nasal/tactical_radar/`, `Nasal/tactical_radar_kroki/`)
- **Boyut & menzil:** Kompakt `316×346`, geniş `1.85×` (`groundMode 2.35×`). `RANGES_NM = [10,20,40,80,120,180,300,500,800]` (kompakt max `180 NM`, geniş max `800 NM`). Çizim `5 Hz`, NavDB `3s` (`>=250 NM` → `12s`).
- **`X` butonu (`10_events_window.nas`):** `expanded == 1` (`MAP`/`KROKI`/`PARK-TAXI`) iken **kapatmaz, küçültür** (`expanded=0`, `rangeIdx<=5`); yalnızca kompaktken kapatır.
- **`Cancel AL` / `Cancel Cruise`:** `autoland.stop(...)` **+** `setManualTarget("")` çağırır (civar alanlar tek tıkta normale döner).
- **Otomatik yer krokisi:** İnişte kendiliğinden açılmaz (`PARK / GND` manuel). Kalkışta `gs >= 45 kt` veya `agl > 40 ft` → otomatik küçülür.
- **ICAO arama:** Yalnızca `expanded` radar modunda (`>= 3` karakter).
- **Ground view:** Zoom `0.35..12.0`, doluluk yenileme `1.5s`, seçince `expanded=0`.

---

## 7. Autotaxi (`Nasal/autotaxi/`)
- **Döngü & tarama:** `DT = 0.05s` (20 Hz), `SCAN_DT = 0.05s`, `GRID_STEP_M = 10.0m`, `[-2600, 2600]m` sınır. `HARD_MAT_KEYS` (`asphalt, concrete, tarmac, taxi, apron, pa_, pc_, runway`), pist pad `28m`.
- **3 katmanlı veri:** (1) `groundnet.xml` / `parking.xml` → (2) `Export/apt_cache/*.xml` + `taxiLines` graf (`snap 10m`) → (3) `apt.parking()` fallback.
- **ETA-adaptive tarayıcı:** Hedef `max(12, eta - 60)s`; normal `10..28`, acil (`<3.5km` veya dar ETA) `24..45` nokta/tick. `<4` park varsa max `24` sentetik `S1..S24` (`42m` aralık).
- **Dijkstra & yumuşatma:** `max 35000` pop, `pushback +25m`, `>125°` dönüş `+140`, `>95°` `+25`, çim `+600`. `smoothTaxiRoute` string-pull (yalnızca grid `idx>=50000`), asfalt ortalama (`3..24m`), köşe fillet (`rF 7..14m`).
- **Trafik/Helikopter doluluğu:** `isParkingOccupied(coord, radM=38.0)` (`/ai/models`: `aircraft, multiplayer, helicopter, tanker, wingman, groundvehicle`, kendi callsign hariç).
- **Hız, direksiyon, fren, primer:** Temel `14 kt`; trafik `0` (`<45m` önde veya `<26m` yanda), yavaşlama `45..85m`; `geodinfo` engel kontrolü `20/38m` (`> +2.5m` → hold). Off-pavement `> 2.8s` → acil duruş. Primer penceresinde gaz `[0.12, 0.45]`. `gs <= 1.2 kt` → parking brake `1`.

---

## 8. Autoland: Engel Aşma, Derin Vadi, VNAV, TO/GA, FBW & SysID (`Nasal/autoland/`, `Systems/autoflight-inner-loops.xml`)
- **Zamanlama:** `DT = 0.04s` (25 Hz, `simulatedTime = 1`), `TERRAIN_SCAN_DT = 0.50s` (2 Hz).
- **İleri engel tarama (`30_adaptive_terrain_banner.nas`):**
  - Terminal (`maxLook 1.5..5.5 NM`): `clearMargin 550ft`, `ridgeClearance 850ft`, `clearHold 2.0s`, ±`28°` yan kaçınma (`+700ft` açıksa `±26°`, `4.5s` kilit), yoksa `CLIMB`.
  - Seyir (`maxLook 3.5..20 NM`): `clearMargin 1050ft`, `ridgeClearance 1700ft`, `clearHold 5.0s`, ±`18°/34°/48°` duvar testi (`+1000ft`), açıksa `±22°/36°` (`5.0s` kilit), yoksa `CLIMB` (`+1700ft`, `4.0s` kilit).
- **30 NM 192-düğüm dilimli Polar Dijkstra (`40_route_planner.nas`):**
  - Halkalar `[3.5, 5.5, 8.2, 11.2, 14.5, 18.5, 23.5, 29.0] NM` × `24` açı (`15°`), tick başı 1 halka (`24 geodinfo`).
  - **Yüklenmemiş karo (`geodinfo == nil`) koruması:** `anyLoaded` iken `rwyElFt + 900ft`; `14.5/9.5 NM` içinde otomatik yeniden kurulum (`>8s` aralık).
  - **Derin vadi (`mtnMode`):** `r<=2` (3.5–8.2 NM, `±75°`) veya rota max'ı `> rwyElFt + 1250ft` → `mtnMode=1`:
    - `BASE`/`TURNIN` bank `clamp(maxBank*1.5, 35..46°)`, `APPROACH` max climb `1800 fpm`, derin dalış `deepDiveVs = fast ? -3850 : -2200 fpm`, GA high gate `1050m/260ft`, inner pitch `[min-5.5..-13°, max+3..22°]`.
- **Yüksek irtifa / VNAV (`50_vnav_starts.nas`, `65_phase_cruise_hold.nas`):**
  - `vCruise` katmanları: `<150: FL095`, `>=150: FL125`, `>=280: FL200`, `>=420: FL240` (koridor zirvesi `+2200ft` tabanı).
  - `DESCENT`: `nmPerKft = 3.45` (hızlı) / `3.15`; `Mach > 0.78` ise `0.82` sınırı; `>0.84` min throttle `0.0`; `>0.85` speedbrake.
- **Alçak uçuş / Go-Around / Gear / Flap:**
  - Gear down: `dist<=5.5NM || relAlt<=1700ft` + hız kapısı (`Shift+G` fallback `1.8s`).
  - Gear up: `TOGA_CLIMB` `wAGL>=35ft && VS>=250fpm`.
  - GA tetikleyicileri: `TOO HIGH`, `HIGH SINK RATE (0.75s)`, `OVERSPEED (vApp+36)`, `OFF CENTERLINE (>110m)`, `UNALIGNED (>28°)`, `OVERSHOT RWY`, `END OF RWY`.
- **TO/GA & `primerThrottleWindow` (`c172p`):**
  - `use-primer == 1` & `oil-temp <= 75°F` iken gaz `[0.12, 0.45]` kilitli; `TOGA_START` primer penceresi bitip `1.2s` stabil çalışmadan `TOGA_ROLL`'a geçmez.
  - `forceWait`: light GA `15s`, custom `45s`, generic `3.5s`.
- **Kısa pist (`<1200m`) vs normal flare:**
  - TD offset: `<1200m` `clamp(len*0.10, 75..274)`, normal `clamp(len*0.14, 110..274)`.
  - Flare VS: `<1200m` `clamp(-(wAGL*10.5+135), -700, -140)`, normal `clamp(-(wAGL*8.5+75), -650, -85)`.
- **Property Rules XML & FBW/F-16 kalkanları (`Systems/autoflight-inner-loops.xml`, `80_inner_loops.nas`, `70_phase_approach.nas`, `25_aircraft_sysid.nas`):**
  - XML kapısı: `enabled && inner/active && inner/xml-enabled`. Geçersiz `<u_min>`/`<u_max>` yok.
  - `aileron-out` için `xml-roll-closed`, `elevator-out` için `xml-pitch-closed` şart. Deadzone/FBW (F-16) `smoothAil`/`smoothElev` değerini `applyStickCurve()` **öncesinde** uygular.
  - `bankPitchFf` yalnızca `!prof.fbw` iken aktif.
  - `xtrackInt`: `vApp >= 100 kt` → `0.0015 / ±1.8° / 40m / 6°`; yavaş uçak → `0.0035 / ±3.5° / 55m / 8°`.
  - `sysidObserve`: `!prof.fbw` iken `rollAuth`/`pitchAuth`; `speed-up > 1.5` veya `simDt > 0.12` iken kapalı.
  - Çıkış (`ROLLOUT`, `TOGA_START`, `stop()`): `inner/active=0`, `xml-roll-closed=0`, `xml-pitch-closed=0`.

---

## 9. Sınav Bulguları & Bilinen Gerçek Eksikler (Henüz Düzeltilmemiş)
Bu bölüm, kod tabanı taramasında gerçek olarak tespit edilen ve kullanıcı onayı bekleyen açık kusurlardır:
1. **`approach_hud` `reinit` bug'ı (`20_canvas_hud.nas:750-757`):** `lockedAptId = ""` atanıyor (`nil` değil); `"" != nil` doğru döndüğü için eski koordinat/angajman kalabilir.
2. **`airport_hud` & `flight_assist` `reinit` eksikliği:** `reachedClimbAgl`, `wasAirborne`, `cardTimer` `reinit`'te sıfırlanmıyor.
3. **`approach_hud.setEnabled(0)` `manualPin` sıfırlamıyor** (`yoke_hud` sıfırlıyor).
4. **`mouse_settings.nas`:** `yoke-hud-scale` UI tavanı `1.60` (`yoke_hud.nas` `1.65`); unset property'lerde `minV`'den adım atıyor.
5. **`autotaxi` timer sızıntısı (`40_controller_api.nas:366-386`):** Varışta `active=0` yapılıyor ama `taxiTimer.stop()` çağrılmıyor (20 Hz boş döngü).
6. **`autotaxi` acil çim duruşu `"TAXI COMPLETE"` diyor** (`40_controller_api.nas:347-386`).
7. **`autotaxi/20_grid_scanner.nas:110-127`:** Cache yazma/okumada literal newline karakterleri (`\n` yerine).
8. **`addon_mouse/10_modes_input.nas:585-586`:** `mode 2 → mode 3` geçişinde `rmbFromYoke` güncellenmiyor (eski değeri taşıyabilir).
9. **`autoland/40_route_planner.nas:451-505`:** `initControlState()` `smoothTgtRoll`'u sıfırlamıyor; `triggerGoAround()` `smoothTgtPitch`/`pitchInt`'i sıfırlamıyor.
10. **`autoland/25_aircraft_sysid.nas:137`:** `sysidObserve()` içinde `prof == nil` koruması yok; ayrıca `flareBias` zıplamada otomatik `-0.45°` basıyor (düz/burun-aşağı teması ağırlaştırabilir).
11. **`autoland/10_aircraft_systems.nas:236-260`:** `isEngineRunning()` yalnızca `engine[0/1]` kontrol ediyor (3/4 motorlu uçaklarda eksik).
12. **`autoland/50_vnav_starts.nas:397`:** `startToga()`, `active = 1` yapmadan önce `triggerUniversalAutostart(0)` çağırıyor → `togaMenuTriggered` `0` kalıyor (toggle autostart uçaklarda 2. çağrıda kapatma riski).
13. **`autoland/40_route_planner.nas:76-93`:** Yüklenmemiş karoya verilen `+900ft`, komşu yüklü düğüme `0.85` oranında (`+765ft`) sızıyor.
14. **Ertelenen Paket B (2026-12-23):** Birleşik uçak taksonomisi (`piston/turboprop/jet`, motor sayısı, iniş takımı, sınıfa göre flare VS) ve #11–#12 düzeltmeleri.
