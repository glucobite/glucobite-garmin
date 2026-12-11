import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.Time;
import Toybox.UserProfile;

//! Zjištění, KTERÉ METRIKY REÁLNĚ VRACEJÍ DATA (widget v2, 2026-08-26).
//!
//! ═══ PROČ TOHLE VŮBEC EXISTUJE ═══
//! `SensorHistory has :getRespirationRateHistory` je na hodinkách VŽDY `false` —
//! taková funkce v Connect IQ není. Kód se přeložil, spustil, tvářil se, že
//! sbírá respiraci, a data nikdy nechodila. Nikdo si toho dlouho nevšiml,
//! protože widget hlásil jen „odesláno".
//!
//! ⭐ Tahle třída chyby se pozná JEDINĚ tak, že se ptáme na STAV
//! („vrací ta metrika něco?"), ne na příznak selhání („přišla chyba?").
//! Proto se u každé metriky sledují TŘI nezávislé věci:
//!
//!   1. **API**    — existuje na tomhle modelu vůbec ta cesta? (`has`)
//!   2. **VZOREK** — vrátí právě teď nějakou hodnotu?
//!   3. **SERVER** — kdy naposledy server potvrdil, že tu metriku dostal?
//!                   (kurzor z `GlucoBiteCursors`, posouvá se až po potvrzení)
//!
//! ═══ 🟡 OPRAVA FALEŠNÉHO POPLACHU „Dech: API nema" (2026-08-27) ═══
//! Sonda hlásila u respirace ČERVENĚ „API nema", zatímco v produkční databázi
//! respirace **normálně chodila** (8 vzorků za 3 h, 11–14 dechů/min, poslední
//! před 4 minutami). Příčina: sonda testovala
//! `SensorHistory has :getRespirationRateHistory`, ale sběr bere dech
//! z `ActivityMonitor.Info.respirationRate` (viz `GlucoBiteSamples._addDaily`).
//! **Ptali jsme se na jinou cestu, než kterou data tečou.**
//!
//! ⛔ Je to porušení pravidla, kvůli kterému tahle obrazovka vznikla: hlásit
//! se má STAV („tečou data?"), ne příznak jedné konkrétní implementace.
//! Falešný poplach je přitom horší než žádný — vycvičí uživatele ignorovat
//! červenou, a příště bude červená pravdivá.
//!
//! ⚠️⚠️ **PRAVIDLO PRO KAŽDOU BUDOUCÍ METRIKU:** `api` se MUSÍ ptát přesně tím
//! `has`, kterým se ptá `GlucoBiteSamples`. Když se ty dvě podmínky rozejdou,
//! diagnostika lže — v obou směrech.
//!
//! ═══ DVĚ SKUPINY = DVĚ CESTY ═══
//! `G_SENSOR` = `SensorHistory` (historie vzorků v čase).
//! `G_DAILY`  = `ActivityMonitor.Info` / `UserProfile` (stav „k teď").
//! Rozdělení není kosmetika: je to ta informace „tahle metrika v SensorHistory
//! není", jen podaná jako **zařazení**, ne jako červená chyba. Kreslí se
//! na dvou samostatných stránkách (viz `GlucoBiteDiag.drawMetrics`).
//!
//! ⚠️ SEZNAM METRIK SE MUSÍ DRŽET SHODNÝ s `GlucoBiteSamples.collect`
//! a s `GlucoBiteCursors.METRICS`. Kdyby se rozešly, diagnostika by mlčela
//! o něčem, co se sbírá (přesně tak tu do 27. 8. chyběl `resting_heart_rate`),
//! nebo hlásila „OK" u něčeho, co se nesbírá.
module GlucoBiteProbe {

    //! Metriky z `SensorHistory` — historie vzorků v čase.
    const G_SENSOR = "sensor";
    //! Metriky z `ActivityMonitor.Info` / `UserProfile` — stav „k teď".
    //!
    //! ═══ 🟡 PROČ JSOU DENNÍ METRIKY VE DVOU SKUPINÁCH (W30, 2026-08-28) ═══
    //! Denních metrik je **sedm** a na jednu stránku se nevejdou — widget
    //! zbytek schoval pod „+ 2 dalsi", tedy přesně ten tichý stav, který má
    //! tenhle projekt zakázaný. Majitel to nahlásil podruhé (poprvé to samé
    //! ve W23).
    //!
    //! ⛔ ROZDĚLENÍ JE JEDINÉ PŘÍPUSTNÉ ŘEŠENÍ: menší písmo se nepřečte
    //! a rolování uvnitř stránky by na fēnixu 8 (ovládání tlačítky) znamenalo
    //! další, jinak ovládanou obrazovku. Přidala se tedy STRÁNKA do TÉŽE
    //! smyčky, nic víc.
    //!
    //! ⚠️ Dělí se LOGICKY, ⛔ ne napůl: `G_DAILY` = co hodinky napočítaly za
    //! pohyb (kroky, kalorie, patra, vzdálenost), `G_DAILY2` = fyziologie
    //! a odvozené hodnoty (aktivní minuty, dech, klidový tep).
    //!
    //! ⚠️⚠️ KDO SEM PŘIDÁ METRIKU, ať přepočítá, že se stránka pořád vejde —
    //! rozpočet je ~6 řádků na kulatém fēnixu 8 (u okrajů je řádek užší, takže
    //! se dlouhá hodnota rozloží na dva). A ať ji zařadí do jedné z těchhle
    //! dvou skupin; metrika bez skupiny se ⛔ nevykreslí NIKDE.
    const G_DAILY = "daily";
    //! Druhá stránka denních metrik — viz `G_DAILY`.
    const G_DAILY2 = "daily2";

    //! Vrátí pole dictionary:
    //!   "group"    — `G_SENSOR` / `G_DAILY`, tj. KTEROU CESTOU to teče
    //!   "label"    — jak se to jmenuje česky
    //!   "api"      — Boolean, existuje ta cesta na tomhle modelu
    //!   "sample"   — Boolean, vrátila právě teď hodnotu
    //!   "sampleAt" — Number nebo null, ⭐ KDY ten vzorek VZNIKL (s od epochy)
    //!   "cursor"   — Number nebo null, poslední SERVEREM POTVRZENÝ čas
    //!
    //! ═══ ⭐ PROČ PŘIBYLO `sampleAt` (W-02, rozbor wearables 2026-09-09) ═══
    //! `sample` byl jen Boolean: „iterátor dal aspoň jednu hodnotu". Jenže
    //! `SensorHistory` vrací i vzorky STARÉ TÝDNY (jedno noční měření SpO₂
    //! z doby, kdy bylo zapnuté). Sběr (`GlucoBiteSamples`) přitom čte jen
    //! okno 2 h a server starší než 48 h odmítá ⇒ takový vzorek se ⛔ NIKDY
    //! neodešle ⇒ kurzor zůstane `null` ⇒ 10/19 svítilo oranžově
    //! `SpO2 neodeslano` **trvale a samo se nezhojilo** — u metriky, kterou
    //! majitel ⛔ vůbec neměří. Bez STÁŘÍ vzorku se „nemám co poslat" od
    //! „mám a neposlal jsem" ⛔ nedá rozeznat. Teď se dá (`drawMetrics`).
    //!
    //! ⚠️ Volá se JEN z otevřené diagnostiky (popředí) a jen jednou při
    //! zobrazení. Otevírat iterátory při každém překreslení je zbytečně drahé.
    //! ⛔ Modul NEMÁ `(:background)` — a nesmí ho dostat (rozpočet 32 kB).
    function run() as Lang.Array {
        var out = [];
        // ⚠️ `:period => 1` je tu ZÁMĚRNĚ Number = JEDEN (nejnovější) vzorek.
        // V `GlucoBiteSamples._opts` je to chyba (tam jde o okno sběru), tady
        // je to přesně ta otázka, kterou sonda klade: „kdy naposledy hodinky
        // něco naměřily?". ⛔ Nepřepisovat na Duration — načetlo by to
        // v popředí i dny historie kvůli jedné odpovědi.
        var opts = { :period => 1, :order => SensorHistory.ORDER_NEWEST_FIRST };
        // ⭐ Denní metriky (ActivityMonitor.Info / UserProfile) jsou stav
        // „k teď" — jejich vzorek vznikl právě teď, když existuje.
        var now = Time.now().value();

        // ── 1) Metriky z historie senzorů ───────────────────────────────────
        // ⚠️ Volání jsou ROZEPSANÁ SCHVÁLNĚ, žádná reflexe — stejně jako
        // v `GlucoBiteSamples`. Dynamické volání se v Monkey C projeví až
        // na zařízení a přesně tomu se tu snažíme předejít.
        var hasHr = (SensorHistory has :getHeartRateHistory);
        _add(out, G_SENSOR, "heart_rate", "Tep", hasHr,
             hasHr ? _probe(SensorHistory.getHeartRateHistory(opts)) : null);

        var hasStress = (SensorHistory has :getStressHistory);
        _add(out, G_SENSOR, "stress", "Stres", hasStress,
             hasStress ? _probe(SensorHistory.getStressHistory(opts)) : null);

        var hasBb = (SensorHistory has :getBodyBatteryHistory);
        _add(out, G_SENSOR, "body_battery", "Body Batt.", hasBb,
             hasBb ? _probe(SensorHistory.getBodyBatteryHistory(opts)) : null);

        var hasSpo2 = (SensorHistory has :getOxygenSaturationHistory);
        _add(out, G_SENSOR, "spo2", "SpO2", hasSpo2,
             hasSpo2 ? _probe(SensorHistory.getOxygenSaturationHistory(opts)) : null);

        // ⛔ RESPIRACE TU SCHVÁLNĚ NENÍ. `SensorHistory` ji nevystavuje (taková
        // funkce v Connect IQ neexistuje) a ptát se na ni tady byl přesně ten
        // falešný poplach popsaný v hlavičce. Dech je níž, mezi denními.

        // ── 2) Denní hodnoty z ActivityMonitor.Info ─────────────────────────
        // ⚠️ `has` se píše s DOSLOVNÝM symbolem, ne s proměnnou — proto jsou
        // téměř stejné bloky pod sebou místo jednoho cyklu. Ukecané, zato
        // se to spolehlivě přeloží.
        var info = null;
        try { info = ActivityMonitor.getInfo(); } catch (e) {}

        var stepsApi = false;
        var stepsVal = null;
        var calApi = false;
        var calVal = null;
        var floorsApi = false;
        var floorsVal = null;
        var respApi = false;
        var respVal = null;
        var distApi = false;
        var distVal = null;
        var amApi = false;
        var amVal = null;
        try {
            if (info != null) {
                if (info has :steps) { stepsApi = true; stepsVal = info.steps; }
                if (info has :calories) { calApi = true; calVal = info.calories; }
                if (info has :floorsClimbed) {
                    floorsApi = true;
                    floorsVal = info.floorsClimbed;
                }
                // ⭐ W27 — dvě nové denní metriky. `has` je tu ZÁMĚRNĚ TÝŽ
                // jako v `GlucoBiteSamples._addDaily`; kdyby se ty dvě
                // podmínky rozešly, sonda by lhala (viz hlavička souboru).
                if (info has :distance) {
                    distApi = true;
                    distVal = info.distance;
                }
                if (info has :activeMinutesDay) {
                    amApi = true;
                    var am = info.activeMinutesDay;
                    // ⚠️ `activeMinutesDay` je OBJEKT, ne číslo. Sběr posílá
                    // `.total`, takže se sonda ptá na totéž pole — jinak by
                    // hlásila „máme vzorek" i tehdy, kdyby `.total` chybělo.
                    if (am != null && am has :total) { amVal = am.total; }
                }
                // ⭐ DECH — ptáme se PŘESNĚ TOU CESTOU, kterou data tečou
                // (`GlucoBiteSamples._addDaily`, API 3.3.0, Venu Sq 2 ✅).
                // ⛔ NEVRACET zpátky na `SensorHistory` — viz hlavička.
                if (info has :respirationRate) {
                    respApi = true;
                    respVal = info.respirationRate;
                }
            }
        } catch (e) {}

        // ⚠️ `has` říká jen „pole existuje". Že v něm něco JE, je druhá
        // otázka — přesně ta, kvůli které tenhle modul vznikl.
        //
        // ⚠️⚠️ A NULA JE VZOREK. `stepsVal != null` je schválně, ne
        // `stepsVal > 0`: „0 kroků" znamená, že hodinky měřily a naměřily
        // nulu. Kdyby tu bylo `> 0`, ukázala by sonda ráno „bez vzorku"
        // u metriky, která funguje — falešný poplach, přesně ta chyba,
        // kvůli které tenhle modul vznikl.
        // ⭐ `_at(val, now)` = „hodnota je → vzorek vznikl teď", jinak null.
        // ── Stránka „Denni data" — co hodinky napočítaly za pohyb ───────────
        _add(out, G_DAILY, "steps", "Kroky", stepsApi, _at(stepsVal, now));
        _add(out, G_DAILY, "calories", "Kalorie", calApi, _at(calVal, now));
        _add(out, G_DAILY, "floors", "Patra", floorsApi, _at(floorsVal, now));
        _add(out, G_DAILY, "distance", "Vzdalenost", distApi, _at(distVal, now));

        // ── Stránka „Denni data 2" — fyziologie a odvozené hodnoty ──────────
        _add(out, G_DAILY2, "active_minutes", "Akt. minuty", amApi,
             _at(amVal, now));
        _add(out, G_DAILY2, "respiration", "Dech", respApi, _at(respVal, now));

        // ── 3) Klidový tep z UserProfile ────────────────────────────────────
        // ⭐ DOPLNĚNO 2026-08-27. `resting_heart_rate` se sbírá od 26. 8.
        // (`GlucoBiteSamples._addDaily`) a je i v `GlucoBiteCursors.METRICS`,
        // ale v sondě CHYBĚL — takže jediná metrika, která nahrazuje ŠPATNÝ
        // serverový dopočet `MIN(HR)` a jde rovnou do lékařského reportu,
        // neměla na hodinkách žádnou kontrolu. Kdyby přestala chodit, nikdo
        // by se to nedozvěděl.
        //
        // ⚠️ Je to SEDMIDENNÍ PRŮMĚR počítaný Garminem, ne hodnota dne —
        // proto se mění pomalu a „starý" kurzor u něj není podezřelý.
        var rhrApi = false;
        var rhrVal = null;
        try {
            if (Toybox has :UserProfile) {
                var prof = UserProfile.getProfile();
                if (prof != null && prof has :averageRestingHeartRate) {
                    rhrApi = true;
                    rhrVal = prof.averageRestingHeartRate;
                }
            }
        } catch (e) {}
        _add(out, G_DAILY2, "resting_heart_rate", "Klidovy tep", rhrApi,
             _at(rhrVal, now));

        return out;
    }

    //! Denní hodnota → čas vzorku: hodnota existuje ⇒ „teď", jinak null.
    //! ⚠️⚠️ NULA JE VZOREK (viz komentář nad stránkou „Denni data"): test je
    //! `!= null`, ⛔ ne `> 0`. „0 kroků ráno" = hodinky měřily a naměřily nulu.
    function _at(val, now as Lang.Number) as Lang.Number or Null {
        return (val != null) ? now : null;
    }

    //! ⚠️ `sampleAt` je ZÁMĚRNĚ `Number or Null` a `sample` se z něj odvozuje —
    //! ⛔ dvě nezávislá pole by se mohla rozejít („sample true, sampleAt null")
    //! a diagnostika by lhala v obou směrech.
    function _add(out as Lang.Array, group as Lang.String, key as Lang.String,
                  label as Lang.String, api as Lang.Boolean,
                  sampleAt as Lang.Number or Null) as Void {
        out.add({
            "group" => group,
            "label" => label,
            "api" => api,
            "sample" => (sampleAt != null),
            "sampleAt" => sampleAt,
            "cursor" => _cursor(key)
        });
    }

    //! Poslední čas, který u metriky POTVRDIL SERVER. Kurzory posouvá
    //! `GlucoBiteBackground` až po odpovědi 200 — takže je to opravdový důkaz
    //! doručení, ne jen „odeslali jsme to".
    //!
    //! ⭐ TOHLE JE TA NEJSILNĚJŠÍ ODPOVĚĎ NA OTÁZKU „tečou data?" — proto má
    //! při vykreslování PŘEDNOST před `api` i `sample` (viz
    //! `GlucoBiteDiag.drawMetrics`). Když server metriku prokazatelně dostal,
    //! je jedno, co si myslíme o cestě, kterou k nám přitekla.
    function _cursor(key as Lang.String) as Lang.Number or Null {
        try {
            return GlucoBiteCursors.get(key);
        } catch (e) {
            return null;
        }
    }

    //! Vrátí ČAS (s od epochy) prvního vzorku s hodnotou, nebo `null`, když
    //! iterátor žádnou hodnotu nedá.
    //! ⚠️ Vzorek může existovat a mít `data == null` (hodinky v tu chvíli
    //! neměřily), proto se zkusí pár následujících — ale jen pár, tohle běží
    //! při otevření obrazovky.
    //! ⭐ W-02: dřív Boolean („něco tam je"), teď čas — bez něj se nedá
    //! rozeznat týden starý spot-check od vzorku z poslední hodiny (viz
    //! hlavička `run()`). Vzorek s hodnotou, ale bez `when` (nemělo by nastat)
    //! se hlásí jako „teď", ⛔ ne jako `null` — hodnota prokazatelně JE.
    function _probe(iter) as Lang.Number or Null {
        try {
            if (iter == null) { return null; }
            var s = iter.next();
            var guard = 0;
            while (s != null && guard < 5) {
                if (s.data != null) {
                    var w = s.when;
                    if (w != null) { return w.value(); }
                    return Time.now().value();
                }
                s = iter.next();
                guard += 1;
            }
        } catch (e) {}
        return null;
    }
}
