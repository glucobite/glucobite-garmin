import Toybox.Application;
import Toybox.Lang;

//! Čtení a údržba uložených dat, které používá JEN OTEVŘENÝ WIDGET
//! (hlavní obrazovka a diagnostika) — ⛔ glance karta ani pozadí je nevolají.
//!
//! ═══ ⭐⭐ PROČ TENHLE SOUBOR EXISTUJE — PAMĚŤOVÁ DIETA POZADÍ A GLANCE ═══
//! (2026-09-08, po 1.23.0)
//!
//! 🔴 CO SE OPRAVUJE. Glance proces (= `AppBase` + všechno `(:background)`
//! + všechno `(:glance)`) seděl v simulátoru na 58,5 z 59,9 kB a pozadí
//! (32 kB) padalo na `Out Of Memory`. Rozdělení `GlucoBiteCurrent` →
//! `GlucoBiteInfo` v 1.23.0 pomohlo, ⭐ ale v obou rozsazích dál ležel kód,
//! který volá jen otevřený widget:
//!   * v `(:glance)` `GlucoBiteInfo`: měřidla pro stránku „Baterie", `stats`,
//!     `series`, `fmtAgo`, historie chyb a stav glance pro diagnostiku,
//!   * v `(:background)` modulech: `reset()` / `clear()` / `pending()` —
//!     volá je jen odpárování (`GlucoBiteDiag.unpair`), potvrzení účtu
//!     (`GlucoBitePairingFg._activate`) a diagnostické stránky.
//!
//! ⭐ ŘEŠENÍ: stejné pravidlo jako u 1.23.0 — dělit podle toho, KDO volá.
//! Kód je přenesen DOSLOVA (jen odkazy na klíče dostaly plné jméno modulu,
//! který je vlastní). ⛔ Žádná funkce se neztratila, jen se přejmenovala
//! podle modulu, odkud přišla: `GlucoBiteCurrent.reset()` → `resetCurrent()`,
//! `GlucoBiteActivities.reset()` → `resetActivities()`, `GlucoBiteCursors
//! .reset()` → `resetCursors()`, `GlucoBiteQueue.clear()` → `clearQueue()`,
//! `GlucoBiteQueue.pending()` → `queuePending()`, `GlucoBiteActivities
//! .pending()` → `activitiesPending()`.
//!
//! ⛔⛔ ANOTACE: ŽÁDNÁ — ZÁMĚRNĚ. Neanotovaný modul je jen v plné aplikaci.
//! `(:glance)` by vrátilo měřidla do glance rozpočtu, `(:background)` by
//! všechno vrátilo do 32 kB pozadí.
//!
//! ⛔⛔ HRANICE, KTERÁ SE NESMÍ POSUNOUT:
//!   * ⛔ `(:background)` ani `(:glance)` kód ⛔ NIKDY nevolá `GlucoBiteInfoFg.*`.
//!     V těch procesech symbol ⛔ neexistuje → runtime pád „Symbol Not Found",
//!     ⛔ NE chyba překladu. Kdo tam něco odsud potřebuje, ať to PŘESUNE
//!     do `GlucoBiteInfo` (glance) nebo `GlucoBiteCurrent` (pozadí).
//!   * ⭐ Opačný směr je v pořádku: tenhle modul smí volat cokoli.
//!
//! ⚠️ VÝJIMKA Z KONVENCE PODTRŽÍTEK. `resetCurrent()` volá
//! `GlucoBiteCurrent._clearStats()` a `._clearSeries()` přes hranici modulu.
//! Alternativa — opsat sem seznam statistických klíčů — by znamenala DVA
//! seznamy, které se rozejdou při prvním novém klíči. ⭐ Jeden seznam pravdy
//! je důležitější než konvence; je to jediné takové místo v tomhle souboru.
//! Čtecí pomůcky `_int`/`_float` jsou naopak vlastní KOPIE (stejně jako
//! v `GlucoBiteInfo`) — jsou to dvě funkce po pěti řádcích a plná aplikace
//! na paměť netlačí.
module GlucoBiteInfoFg {

    // ── Čtení (jen otevřený widget) ──────────────────────────────────────────
    // ⭐ Přeneseno doslova z `GlucoBiteInfo` (2026-09-08). Klíče `cg_*`
    // vlastní `GlucoBiteCurrent`, `K_GLANCE_*` vlastní `GlucoBiteInfo`.

    //! Statistiky (pásma, průměr). `null` u položky = server ji neposlal.
    //!
    //! ⚠️ DVĚ RŮZNÉ VĚCI, KTERÉ SE NESMÍ SEČÍST DOHROMADY:
    //!   * `below` + `tir` + `tar` = rozdělení celku dle CÍLE UŽIVATELE (100 %),
    //!   * `tbr` = klinická hypoglykémie pod FIXNÍMI 3,9 mmol/L (ATTD 2019),
    //!     samostatný údaj — s `tir` se může překrývat.
    function stats() as Lang.Dictionary {
        return {
            "tir" => _int(GlucoBiteCurrent.K_TIR),
            "tar" => _int(GlucoBiteCurrent.K_TAR),
            "tbr" => _int(GlucoBiteCurrent.K_TBR),
            "below" => _int(GlucoBiteCurrent.K_BELOW),
            "windowH" => _int(GlucoBiteCurrent.K_STATWIN),
            "avg" => _float(GlucoBiteCurrent.K_AVG),
            "avgWindowH" => _int(GlucoBiteCurrent.K_AVGWIN),
            "count" => _int(GlucoBiteCurrent.K_COUNT)
        };
    }

    // ═══ ⭐⭐ STÁŘÍ STATISTIK (audit INT04, V4-I, 2026-09-26) ═══════════════
    //
    // 🔴 CO SE OPRAVUJE. `stats()` vracelo uložená procenta ⛔ bez času
    // a stránky 2/19 a 3/19 je kreslily bílou, ať byla stará 5 minut, nebo
    // den (telefon vybitý, hodinky mimo dosah). Glykémie na 1/19 přitom
    // poctivě zešedla a zmizela — statistiky vedle ní dál tvrdily „aktuální".
    //
    // ⭐ ODKUD SE BERE ČAS: `K_FETCHED` (`cg_at`), ⛔ žádný nový klíč.
    // Platí to proto, že KAŽDÁ cesta, která `cg_at` posune, statistiky buď
    // zapíše (`_store200`, 200 s `stats`), nebo smaže (`_store200` bez
    // `stats`, a od V4-I i 204 v `GlucoBiteCurrent.store`). Chyba sítě `cg_at`
    // neposune ⇒ statistiky stárnou spolu s ním.
    // ⚠️ Proč ne vlastní `K_STATS_AT` (návrh v zadání): byl by to další zápis
    // do flash KAŽDÝ cyklus (čas se mění vždy — `_putIf` nepomůže) a další
    // kód v 32 kB pozadí, a nesl by tutéž informaci. Rozbor v záznamu V4-I.
    //
    // ⚠️ Práh = `GlucoBiteInfo.STALE_AFTER_S` (15 min) — jedno číslo, jeden
    // význam, stejně jako glykémie a IOB. Normálně se stahuje každých 5 min.

    //! Kolik sekund je od stažení, ze kterého statistiky pocházejí.
    //! ⛔ `null` = nevíme (nikdy nestaženo) — ⛔ NESMÍ se číst jako „čerstvé".
    function statsAge(now as Lang.Number) as Lang.Number or Null {
        var at = _int(GlucoBiteCurrent.K_FETCHED);
        if (at == null) { return null; }
        var age = now - (at as Lang.Number);
        if (age < 0) { age = 0; }
        return age;
    }

    //! Smí se statistiky ukázat jako AKTUÁLNÍ? ⛔ Neznámé stáří = `false`.
    //! ⚠️ Jednořádkové `if` ZÁMĚRNĚ — test
    //! `backend/tests/test_widget_v4i_2026_09_2x.py` tyhle dvě funkce překládá
    //! do Pythonu a víceřádkovým blokům ⛔ nerozumí (spadne nahlas).
    function statsFresh(age as Lang.Number or Null) as Lang.Boolean {
        if (age == null) { return false; }
        return (age as Lang.Number) <= GlucoBiteInfo.STALE_AFTER_S;
    }

    //! Řada pro sparkline, nebo `null` když ji server neposlal.
    function series() as Lang.Array or Null {
        var v = null;
        try { v = Application.Storage.getValue(GlucoBiteCurrent.K_SER_VAL); } catch (e) { return null; }
        if (v instanceof Lang.Array && v.size() >= 2) { return v; }
        return null;
    }

    //! Kdy naposledy dorazila glykémie **z pozadí** (⛔ `null` = nikdy).
    function lastBackgroundFetch() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_BG_FETCHED);
    }

    //! Kdy glance naposledy kreslila, nebo `null` = ⛔ NIKDY (od instalace
    //! téhle verze). `null` znamená, že glance vůbec nenaběhla — typicky pád
    //! na paměťový limit glance procesu, který se zevnitř chytit nedá.
    function lastGlanceDraw() as Lang.Number or Null {
        return _int(GlucoBiteInfo.K_GLANCE_AT);
    }

    //! Dopadlo poslední vykreslení glance dobře? `false` i tehdy, když glance
    //! nekreslila nikdy — čte se vždycky spolu s `lastGlanceDraw()`.
    function lastGlanceOk() as Lang.Boolean {
        var v = _int(GlucoBiteInfo.K_GLANCE_OK);
        return (v != null) && (v == 1);
    }

    //! Výsledek posledního glance requestu. Významy viz `K_GFETCH_RC`.
    function lastGlanceFetchCode() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_GFETCH_RC);
    }

    // ═══ MĚŘIDLA — ČTENÍ (pro stránku „Baterie") ════════════════════════════
    // ⚠️ `lastAttachedAt()` a `lastTimerRegister()` tu ⛔ NEJSOU — čte je pozadí
    // (`GlucoBiteBackground._canDefer`, `GlucoBiteWidgetApp._timerNeedsRegister`),
    // takže zůstaly v `GlucoBiteCurrent`.
    function radioTx() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_RF_TX); }
    function radioRx() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_RF_RX); }
    function radioRxUi() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_RF_RXUI); }
    function attachedCount() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_ATT_N); }
    function wakeCount() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_BG_N); }
    function skipCount() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_SKIP_N); }
    function batteryNow() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_BAT_NOW); }
    function batteryRef() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_BAT_V); }
    function meterSince() as Lang.Number or Null { return _int(GlucoBiteCurrent.K_BAT_AT); }

    //! Poslední chyba BEZ ohledu na aktuálnost — ⛔ jen pro řádek „Drive
    //! stahovani" v diagnostice. Kdo tímhle nahradí `lastError()`, vrátí na
    //! displej trvalou lež.
    function lastErrorAny() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_ERR);
    }

    //! Kdy k poslední chybě došlo (čas hodinek), nebo `null`.
    //! ⚠️ Čte se VÝHRADNĚ spolu s `lastErrorAny()` — samotné razítko bez kódu
    //! nic neříká a samotný kód bez razítka se nesmí zobrazit.
    function lastErrorAt() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_ERR_AT);
    }

    //! „ted", „pred 4 min", „pred 2 h".
    //! ⚠️ Bez diakritiky — viz rozhodnutí v `docs/NAVRH-UI-WIDGET-V2.md`.
    function fmtAgo(seconds as Lang.Number or Null) as Lang.String {
        if (seconds == null) { return "?"; }
        if (seconds < 60) { return "ted"; }
        if (seconds < 3600) { return "pred " + (seconds / 60) + " min"; }
        var h = seconds / 3600;
        if (h < 48) { return "pred " + h + " h"; }
        return "pred " + (h / 24) + " dny";
    }

    // ── Údržba: reset a fronty (jen otevřený widget) ─────────────────────────
    // ⭐ Přeneseno doslova z `(:background)` modulů (2026-09-08) — viz hlavička.
    // ⛔ Pořadí a seznam mazaných klíčů se NEMĚNÍ; každý má u sebe důvod.

    //! Zahoď vše. Volá se při rozpárování — data starého účtu nesmí zůstat
    //! na displeji pod novým uživatelem.
    //! ⭐ Do 1.23.0 `GlucoBiteCurrent.reset()`; přeneseno doslova.
    //! ⚠️ `_clearStats`/`_clearSeries` se volají přes hranici modulu — viz
    //! hlavička souboru, proč je to tady výjimka z konvence.
    function resetCurrent() as Void {
        try {
            Application.Storage.deleteValue(GlucoBiteCurrent.K_GLUCOSE);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_UNIT);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_TREND);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_MEAS_AGO);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_IOB);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_IOB_AGO);
            // ⭐ 1.30.0: delta (chyběla už v 1.29.0) a čas posledního bolusu jsou
            // data ÚČTU — ⛔ nesmí přežít odpárování (cizí „bolus před 20 min").
            Application.Storage.deleteValue(GlucoBiteCurrent.K_DELTA);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_BOLUS_AT);
            // ⭐ 1.17.0: serverové `stale` je vlastnost ODPOVĚDI, tedy účtu —
            // ⛔ nesmí přežít odpárování. Kdyby zůstalo `1`, první čerstvá
            // hodnota nového účtu by se kreslila jako zastaralá.
            Application.Storage.deleteValue(GlucoBiteCurrent.K_SRV_STALE);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_FETCHED);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_STATE);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_ERR);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_ERR_AT);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_LOW);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_HIGH);
            // ⭐ W31: stav glance requestu se ZÁMĚRNĚ maže — na rozdíl od
            // `GlucoBiteInfo.K_GLANCE_AT`/`K_GLANCE_OK`, které zůstávají.
            // ⚠️ Rozdíl: „kreslí glance?" je vlastnost WIDGETU a platí i po
            // odpárování. „Jak dopadl poslední request?" je vlastnost ÚČTU —
            // `401` po starém tokenu by na novém účtu svítilo červeně, dokud
            // by se glance neotevřela, a to je přesně ta historie vydávaná za
            // současnost, kterou tenhle projekt zakazuje.
            Application.Storage.deleteValue(GlucoBiteCurrent.K_GFETCH_AT);
            Application.Storage.deleteValue(GlucoBiteCurrent.K_GFETCH_RC);
            GlucoBiteCurrent._clearStats();
            GlucoBiteCurrent._clearSeries();
        } catch (e) {}
    }

    //! Kolik aktivit čeká na odeslání. Pro diagnostiku ve widgetu.
    //! ⭐ Do 1.23.0 `GlucoBiteActivities.pending()`. Čte frontu stejně jako
    //! tamní `_loadQueue()` (pole pod `QUEUE_KEY`, jinak prázdno).
    function activitiesPending() as Lang.Number {
        try {
            var q = Application.Storage.getValue(GlucoBiteActivities.QUEUE_KEY);
            // ⚠️ Lokální kopie po `instanceof` — typový kontroler SDK si
            // zúžení sám neodvodí (v projektu ověřená past).
            if (q instanceof Lang.Array) { var arr = q as Lang.Array; return arr.size(); }
            return 0;
        } catch (e) {
            return 0;
        }
    }

    //! Zahoď všechno. Volá se při rozpárování / změně účtu — aktivity starého
    //! uživatele se nesmí poslat pod novým tokenem.
    //! ⭐ Do 1.23.0 `GlucoBiteActivities.reset()`; přeneseno doslova.
    function resetActivities() as Void {
        try {
            Application.Storage.deleteValue(GlucoBiteActivities.QUEUE_KEY);
            Application.Storage.deleteValue(GlucoBiteActivities.CURSOR_KEY);
            Application.Storage.deleteValue(GlucoBiteActivities.EVENTS_KEY);
            // ⭐ W33: ⛔ POVINNÉ. Bez smazání razítka skenu by se po
            // přepárování na nový účet čekalo až půl hodiny, než se historie
            // vůbec podívá — a vypadalo by to, že sběr aktivit nefunguje.
            Application.Storage.deleteValue(GlucoBiteActivities.SCAN_AT_KEY);
            Application.Storage.deleteValue(GlucoBiteActivities.SCAN_MORE_KEY);
            // ⭐ W38: série „bez času" patří ke starému účtu stejně jako
            // kurzor. Kdyby přežila, nový účet by po přepárování zbytečně
            // zrychlil sken (⛔ neškodné, ale je to lež o stavu).
            Application.Storage.deleteValue(GlucoBiteActivities.NOTIME_STREAK_KEY);
        } catch (e) {}
    }


    //! Zahoď všechny kurzory. Má se volat při rozpárování / změně účtu —
    //! data nového uživatele nesmí navázat na kurzor toho starého.
    //! ⭐ Do 1.23.0 `GlucoBiteCursors.reset()`; přeneseno doslova.
    //!
    //! ⛔ MAŽOU SE OBA PREFIXY. Kdyby zůstal jen lokální, nový účet by nikdy
    //! nedostal historii starší než okamžik přepnutí (kurzor by byl napřed
    //! a `collect` by ji přeskočil) — a poznalo by se to až tím, že „widget
    //! po přepárování nic neposílá".
    //!
    //! ⚠️ 2026-08-27 (aktualizováno): starší text tvrdil, že tuhle funkci
    //! **nikdo nevolá**. To už NEPLATÍ — volá ji `GlucoBitePairingFg._activate`
    //! (po úspěšném spárování, tedy až po potvrzení účtu NA HODINKÁCH)
    //! a `GlucoBiteDiag.unpair()`.
    //! ⛔ Kdo to volání odstraní, naváže data nového účtu na kurzor toho
    //! starého.
    function resetCursors() as Void {
        try {
            var metrics = GlucoBiteCursors.METRICS;
            for (var i = 0; i < metrics.size(); i += 1) {
                Application.Storage.deleteValue(GlucoBiteCursors.PREFIX + metrics[i]);
                Application.Storage.deleteValue(GlucoBiteCursors.LOCAL_PREFIX + metrics[i]);
            }
        } catch (e) {}
    }

    //! Kolik vzorků čeká. Pro diagnostiku ve widgetu.
    //! ⭐ Do 1.23.0 `GlucoBiteQueue.pending()`. Čte frontu stejně jako tamní
    //! `_load()` (pole pod `KEY`, jinak prázdno).
    function queuePending() as Lang.Number {
        try {
            var q = Application.Storage.getValue(GlucoBiteQueue.KEY);
            // ⚠️ Lokální kopie po `instanceof` — typový kontroler SDK si
            // zúžení sám neodvodí (v projektu ověřená past).
            if (q instanceof Lang.Array) { var arr = q as Lang.Array; return arr.size(); }
            return 0;
        } catch (e) {
            return 0;
        }
    }

    //! Vyprázdni frontu. Má se volat při rozpárování / změně účtu —
    //! data starého uživatele se nesmí poslat pod novým tokenem.
    //! ⭐ Do 1.23.0 `GlucoBiteQueue.clear()`; přeneseno doslova.
    //!
    //! ⚠️ 2026-08-27 (aktualizováno): starší text tvrdil, že tuhle funkci
    //! **nikdo nevolá**. To už NEPLATÍ — volá ji `GlucoBitePairingFg._activate`
    //! (po úspěšném spárování, tedy až po potvrzení účtu NA HODINKÁCH,
    //! spolu s `resetCursors()` a
    //! `resetActivities()`) a `GlucoBiteDiag.unpair()`.
    //! ⛔ Kdo tyhle dvě volání odstraní, vrátí ZÁMĚNU DAT MEZI ÚČTY: fronta
    //! předchozího uživatele by odešla pod NOVÝM tokenem.
    //!
    //! ⛔ `batch_limit` se ZÁMĚRNĚ nemaže: je to vlastnost HODINEK a jejich
    //! BLE stacku, ne uživatele. Po přepárování by se jinak zbytečně učil znovu
    //! od 40 a první dávky by zas mohly narazit na `-102`.
    function clearQueue() as Void {
        try {
            Application.Storage.deleteValue(GlucoBiteQueue.KEY);
        } catch (e) {}
    }

    // ── Vnitřní pomůcky ──────────────────────────────────────────────────────
    // ⚠️ ZÁMĚRNÁ KOPIE čtecích pomůcek z `GlucoBiteInfo` (viz hlavička).
    // Všechno ze Storage může chybět i mít jiný typ — proto typová kontrola.

    function _int(key as Lang.String) as Lang.Number or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.Number) { return v; }
        if (v instanceof Lang.Float) { return v.toNumber(); }
        return null;
    }

    function _float(key as Lang.String) as Lang.Float or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.Float) { return v; }
        if (v instanceof Lang.Number) { return v.toFloat(); }
        if (v instanceof Lang.Double) { return v.toFloat(); }
        return null;
    }
}
