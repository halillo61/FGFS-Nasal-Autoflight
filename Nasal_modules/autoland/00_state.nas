# ==============================================================================
# Evrensel 3 Katmanli Adaptif Autoland, TO/GA & Engelden Kacinan Oto-Seyir v30
#
# KATMAN 1 (Otomatik Kaynak Kod & Property Okuma - Streaming parsexml):
#   - Ucus basinda aktif ucagin YASim/JSBSim XML dosyasini (parsexml) ve canli
#     property agacini tarar: kanat alani/agirlik (W/S fizigi), approach hiz/AoA,
#     stall limiti, gercek CG-tekerlek yuksekligi, tehlikeli spoiler suruklemesi,
#     kareli stick, wing-sweep, FLCS/CAS olu bolgesi, ters itki ve fren parasutu.
#   - Ozel inis takimi / hava freni olan ucaklarda (MiG-15bis vb.) hem standart
#     hem de ucagin kendi Shift+G klavye baglantisini dogrulayarak acar.
#
# KATMAN 2 (Ucus Ici Canli Adaptif Sistem Tanimlama - 25 Hz):
#   - CRUISE / HOLD / BASE / APPROACH boyunca ucagin gercek roll ve pitch tepkisini
#     olcup kazanc carpanlarini (adaptPitchGain, adaptRollGain) ve gercek stick
#     olu bolgesini (adaptAilDz) ucus sirasinda otomatik kalibre eder.
#
# KATMAN 3 (Canli Agirlik & AoA Tabanli Hiz Optimizasyonu):
#   - Inis yaklasmasinda canli hucum acisina (AoA) gore yaklasma hizini (liveVapp)
#     otomatik ayarlar: agir yakitta stall olmaz, hafifken pist ustunde yuzmez.
#
# ENGELDEN KACINAN OTO-SEYIR (CRUISE) & KARELERE BOLUNMUS 30 NM DIJKSTRA:
#   - Radardan secilen hedefe otomatik ucar, geodinfo() ile onundeki araziyi tarar:
#     * Enlemesine kisa tepe/engel -> etrafindan yanal dolasir (SAGDAN/SOLDAN DOLAS)
#     * Set halinde sira dag -> otomatik tirmanip uzerinden asar (SIRA DAG ASILIYOR)
#   - 192 dugumlu 30 NM polar Dijkstra taramasi karelere bolunerek (takilmasiz)
#     calisir ve yuklenmemis arazi karolarinda (nil) 14.5/9.5 NM'de oto-yenilenir.
#   - Saf Oto-Seyirde 30 NM'de pist krokisini acar; 5.5 NM'e kadar pist
#     secilmezse sakin bekleme turuna (HOLD) girer.
# ==============================================================================

var DT               = 0.04;      # 25 Hz ucus kontrol dongusu
var TERRAIN_SCAN_DT  = 0.50;      # 2 Hz on-arazi taramasi (geodinfo)
var M_TO_FT          = 3.28084;
var FT_TO_M          = 1.0 / 3.28084;
var M_TO_NM          = 1.0 / 1852.0;
var NM_TO_M          = 1852.0;
var D2R              = math.pi / 180.0;
var R2D              = 180.0 / math.pi;
var GLIDE_DEG        = 3.0;
var TAN_GS           = math.sin(GLIDE_DEG * D2R) / math.cos(GLIDE_DEG * D2R);
var TOUCHDOWN_OFF_M  = 274.0;

var ACTIVE_PROP      = "/sim/autoland/active";
var PHASE_PROP       = "/sim/autoland/phase";
var VNAV_PROP        = "/sim/autoland/vnav-enabled";

# --- Dahili Durum ---
var initialized      = 0;
var active           = 0;
var phase            = "IDLE";    # IDLE / CRUISE / HOLD / BASE / TURNIN / APPROACH / FLARE / ROLLOUT / GOAROUND
var cruiseOnly       = 0;         # 1 = sadece hedefe oto-seyir (pist henuz secilmedi)
var krokiPrompted    = 0;
var baseInterceptStg = 0;         # 0: Base noktasina git, 1: Tünele dik yaklas
var turnInSign       = 1.0;       # TURNIN tek-hamle donus yonu (-1 sol, +1 sag)
var turnInStartSide  = 1.0;       # TURNIN baslangic tarafi (+1 sag, -1 sol)
var turnInStartTime  = 0.0;
var goAroundTime     = 0.0;
var goAroundReason   = "";

var targetAptId      = "";
var targetRwyId      = "";
var targetRwyHdg     = 0.0;
var targetRwyLenM    = 2000.0;
var targetRwyElevM   = 0.0;
var targetAptCoord   = nil;
var targetThrCoord   = nil;
var targetTdCoord    = nil;
var targetBaseCoord  = nil;
var targetFafCoord   = nil;
var baseSideSign     = 1.0;

# Katman 1: Ucak profili + yerdeyken gercek olculen CG-tekerlek yuksekligi
var prof              = nil;
var isHeli            = 0;
var measuredGearHgtFt = 0.0;
var xmlInfo           = nil;

# Katman 2: Canli ucus ici adaptif ogrenme durumu (ucus boyunca korunur!)
var adaptPitchGain   = 1.0;
var adaptRollGain    = 1.0;
var adaptAilDz       = 0.0;
var adaptMilThr      = 0.96;      # Canli ogrenilen kuru tam guc (MIL / AB-oncesi) gaz esigi
var milThrLearned    = 0;
var milThrLogged     = 0;
var tPosIsTwoScale   = 0;         # 1 = JSBSim 0..2 throttle-pos-norm olcegi (1.0=MIL, 2.0=AB)
var abLagSec         = 0.0;
var stuckRollSec     = 0.0;
var lastPitchRateSgn = 0;
var pitchFlipCount   = 0.0;
var lastRollRateSgn  = 0;
var rollFlipCount    = 0.0;
var learnSamples     = 0.0;
var lastStepSec      = 0.0;
var gaSinkSec        = 0.0;
var rolloutRudInt    = 0.0;

# Katman 3: Canli agirlik / AoA tabanli yaklasma hizi
var liveVapp         = 145.0;

# Oto-Seyir, VNAV (Tirmanis/Seyir/TOD) & Arazi Kacinma durumu
var baseCruiseAltFt       = 4500.0;
var cruiseTgtAltFt        = 4500.0;
var vnavCruiseAltFt       = 12000.0;
var vnavStage             = "OFF";     # OFF / CLIMB / LEVEL / DESCENT
var vnavTodPrompted       = 0;
var vnavTodLogged         = 0;
var lastTerrainScan       = 0.0;
var avoidMode             = "CLEAR";   # CLEAR / LEFT / RIGHT / CLIMB
var avoidSide             = 0;         # -1 sol, +1 sag, 0 yok
var avoidAngleDeg         = 0.0;
var avoidLockSec          = 0.0;
var terrainReqAltFt       = 0.0;
var terrainClearSec       = 0.0;
var appRidgeFloorFt       = -999.0;
var turnTerrainFloorFt    = -999.0;
var sbLatchOn             = 0;
var approachRouteWps      = [];        # 30 NM Dijkstra vadi/yaklasma rotasi [{coord, lat, lon, altFt, terrFt}]
var approachRouteIdx      = 0;
var approachRouteBuiltNm  = 999.0;
var approachRouteUnloaded = 0;         # 1 = rota/tunel dugumlerinde yuklenmemis arazi karosu (nil) vardi
var isMountainApproach    = 0;
var routeJob              = nil;       # Karelere bolunmus asenkron 192-dugumlu Dijkstra tarama isi

# Evrensel TO/GA (Cold & Dark Oto-Motor -> Kalkis -> 30NM+500ft Tirmanis -> Duz Ucus & Kalibrasyon)
var togaHdg              = 0.0;
var togaSafeAltFt        = 4500.0;
var togaMaxTerrFt        = 0.0;
var togaDepAptId         = "";
var togaUseRwyCtr        = 0;
var togaStartSec         = 0.0;
var togaRunReadySec      = 0.0;
var togaMenuTriggered    = 0;
var togaCustomStartUsed  = 0;
var togaJsbForced        = 0;
var togaLiftoffRecorded  = 0;
var togaCalibLogged      = 0;
var togaCalibStartSec    = 0.0;
var lastRouteRebuildSec  = -100.0;

# Kontrolcu durum degiskenleri
var ctrlTimer        = nil;
var pitchInt         = 0.0;
var xtrackInt        = 0.0;
var prevRightOffM    = nil;
var lastTargetRoll   = 0.0;
var thrInt           = 0.0;
var smoothAil        = 0.0;
var smoothElev       = 0.0;
var smoothRud        = 0.0;
var smoothThr        = 0.5;
var smoothSpdBrk     = 0.0;
var smoothTgtVs      = 0.0;
var smoothTgtPitch   = 3.0;
var smoothTgtRoll    = 0.0;
var lastIasKt        = 150.0;
var lastRollDeg      = 0.0;
var lastPitchDeg     = 0.0;
var flareEntryPitch  = 7.0;
var flareStartTime   = 0.0;
var flareRetardOn    = 0;
var elevRefreshed    = 0;
var lastAppLogNm     = 99.0;
var touchdownTime    = 0.0;
var gearCmdSent      = 0;
var gearCmdTime      = 0.0;
var gearFallbackDone = 0;
var flapStage        = 0;

# Ust durum bandi
var bannerWin        = nil;
var bannerBg         = nil;
var bannerTxt        = nil;
var bannerShown      = 0;
var bannerMasterOn   = 1;
var bannerLastTxt    = "AUTOLAND";
var bannerLastAmber  = 0;

