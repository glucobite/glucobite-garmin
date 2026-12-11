import Toybox.Application;
import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.UserProfile;

//! Čtení VZORKŮ z historie hodinek (widget v2, 2026-08-26).
//!
//! ROZDÍL PROTI v1
//! ---------------
//! v1: `getBodyBatteryHistory({:period => 1})` → jeden vzorek, zbytek zahozen.
//! v2: čteme VŠE od kurzoru (`GlucoBiteCursors`) po `now`.
//!
//! Garmin negarantuje ani pevné intervaly vzorků, ani dostupnost celého
//! požadovaného rozsahu — liší se to podle modelu, metriky a režimu hodinek.
//! Proto se s tím pracuje jako s „co dostaneme, to pošleme", ne jako s
//! kompletní historií. Rozsah je nutné ZMĚŘIT na Venu Sq 2 i fēnix 8.
//!
//! ⚠️ KAŽDÉ ČTENÍ JE V TRY/CATCH A KONTROLUJE `null`.
//! Stejná funkce může na jednom modelu existovat a na jiném ne, i když je
//! v API. Nepokrytá výjimka v background service shodí celý cyklus a vzorky
//! se ztratí.
(:background)
module GlucoBiteSamples {

    //! Tvrdý strop na jeden běh čtení JEDNÉ metriky. Bez něj by se po dlouhém
    //! výpadku natáhlo do paměti tolik vzorků, že by aplikace spadla.
    //!
    //! ═══ PROČ 60 A NE 120 (sníženo 2026-08-27) ═══
    //! Metriky s historií jsou čtyři (HR, stres, body battery, SpO₂), denních
    //! hodnot je **sedm** (kroky, kalorie, patra, vzdálenost, aktivní minuty,
    //! dech, klidový tep — poslední dvě přibyly 2026-08-27 / W27). Nejhorší
    //! cyklus tedy přinese `4 × 60 + 7 = 247` vzorků.
    //! ⚠️ Kdo přidá další denní metriku, ať tenhle součet přepočítá: strop
    //! fronty je 500 a nejhorší cyklus se do ní musí vejít CELÝ.
    //!   • fronta má strop 500 → i ten nejhorší cyklus se do ní vejde CELÝ.
    //!     ⚠️ 1.28.0: strop je 150 a podle volné paměti (`GlucoBiteQueue.enqueue`),
    //!     doháněcí vlna se tedy může oříznout — nejstarší, do `q_dropped`.
    //!     Při dosavadních 120 to bylo `4 × 120 + 5 = 485`, takže stačilo, aby
    //!     ve frontě už něco leželo, a `_trim` (od 1.28.0 `_cut`) začal zahazovat.
    //!   • odeslat za cyklus zvládneme 40 vzorků (výchozí `batch_limit`) až 120
    //!     (naučený strop) — víc než 245 číst nemá kdo poslat.
    //!   • 60 vzorků = přesně dvouhodinové okno prvního běhu
    //!     (`FIRST_RUN_WINDOW_S`) při kadenci 1 vzorek / 2 min. První běh je
    //!     ten největší, a ten se musí vejít bez ořezu.
    //!
    //! ❓ **Skutečnou kadenci `SensorHistory` neznáme** — Garmin ji
    //! nedokumentuje a research 26. 8. ji označil za neznámou, která tohle celé
    //! limituje. ~~Proto se nehádá: když se strop vyčerpá, počítá se to do
    //! `s_trunc`.~~ ⭐ 1.25.0: zásah stropu už ⛔ NENÍ ztráta ani se nepočítá
    //! — zbytek se dočte příští cyklus. Hustší kadence jen prodlouží dohánění.
    //!
    //! ⛔ NESNIŽOVAT „aby to odpovídalo velikosti dávky". Čtení a odesílání mají
    //! různé role: fronta je nárazník mezi nimi a přetečení fronty se aspoň
    //! počítá (`q_dropped`), kdežto ořez při čtení bere vzorky, které do fronty
    //! nikdy nedorazily. Viz ⚠️ u `_drain`.
    //! ⚠️ 1.22.0: **60 → 30.** ⛔ Ne kosmetika — pole vzorků je druhá největší
    //! alokace v pozadí hned po iterátoru, a background service padal na
    //! **Out Of Memory** (`CIQ_LOG.YML`, 8. 9. 2026).
    //! ⭐ 30 vzorků á ~2 min = **hodina historie na metriku a cyklus**, tedy
    //! dvanáctinásobek toho, co pětiminutový cyklus normálně přinese.
    //! ⚠️ Ořez se počítá do `s_trunc` (7/19 „Neprecteno celkem") — ⭐ kdyby
    //! tam po téhle změně začalo přibývat, je to signál vrátit se nahoru
    //! (⛔ až AŽ bude paměťový rozpočet vyřešený).
    //! ⭐⭐ 1.25.0 (nález #7): strop UŽ NENÍ ZTRÁTA. Čte se od nejstaršího
    //! a kurzor se posune jen za to, co se opravdu zařadilo — zbytek se
    //! dočte příští cyklus (30 vzorků za cyklus ≫ ~2–3 nové za cyklus).
    //! `s_trunc` od té doby počítá něco jiného, viz `TRUNC_KEY`.
    const MAX_PER_METRIC = 30;

    //! ⭐⭐⭐ 1.22.0 — JAK DALEKO ZPĚT SE VŮBEC PTÁME `SensorHistory`.
    //!
    //! ⛔ Bez `:period` vrací Connect IQ **dostupnou historii** = klidně
    //! několik dní vzorků → ⛔ **Out Of Memory už při otevření iterátoru**.
    //! ⭐ Rozbor je u `opts` v `collect()`.
    //!
    //! ⚠️ 2 h ⛔ není odhad: je to `FIRST_RUN_WINDOW_S` z `GlucoBiteBackground`,
    //! tedy nejdelší rozsah, jaký kdy potřebujeme přečíst najednou.
    //! ⛔ Zvyšovat jen s důkazem z `CIQ_LOG.YML`, že je na to místo.
    //! ⭐ 1.25.0: je to už jen STROP. Skutečné okno se počítá od kurzoru
    //! (`_opts`), takže v běžném cyklu je ~6 min, ⛔ ne 2 h.
    const HISTORY_WINDOW_S = 2 * 60 * 60;

    //! ⭐ 1.25.0: o kolik se okno iterátoru natáhne ZA kurzor (nález #7).
    //!
    //! ⚠️ PROČ TO NENÍ NULA. `now` se bere na začátku cyklu a iterátor si
    //! „teď" počítá sám, o kus později (čtyři metriky za sebou, zápisy do
    //! Storage mezi nimi). Okno `now − from` by tak mohlo začít o vteřinu
    //! ZA kurzorem a vzorek těsně nad ním by ⛔ nikdy nevyšel — kurzor je
    //! už za ním. 🪤 Tichá ztráta jednoho vzorku za cyklus, nikde vidět.
    //! ⭐ Překryv nic nestojí: vzorky `ts <= from` `_drain` přeskočí.
    const WINDOW_MARGIN_S = 60;

    //! Diagnostika: kolikrát byl kurzor metriky DÁL ZPĚT než `HISTORY_WINDOW_S`,
    //! takže se vzorky mezi kurzorem a začátkem okna ⛔ nepřečetly (po výpadku
    //! delším než 2 h). Pozitivní detekce — bez toho se „hodinky nic
    //! nenaměřily" nedá odlišit od „nedosáhli jsme tam".
    //! ⭐ 1.25.0: do té doby to počítalo zásah `MAX_PER_METRIC` — ten už
    //! ztráta není (čte se od nejstaršího, zbytek se dočte příští cyklus).
    //! ⚠️ Samo se to zastaví: první cyklus po výpadku posune kurzor na konec
    //! přečtené dávky a další cyklus už je uvnitř okna. Číslo tedy roste
    //! o ~4 (metriky) na jeden dlouhý výpadek, ⛔ ne pořád.
    const TRUNC_KEY = "s_trunc";

    //! ⭐ Kolikrát ⛔ nešel OTEVŘÍT iterátor historie jedné metriky (1.17.0).
    //! ⚠️ ⛔ NENÍ to totéž co `TRUNC_KEY`: tam se něco přečetlo a část se
    //! zahodila, tady se ⛔ nepřečetlo NIC. Kreslí to stránka 7/19 „Ztraty"
    //! jako řádek `Senzor selhal`.
    const ITER_FAIL_KEY = "s_iter_n";

    //! Která metrika selhala naposled — ⛔ jen pro ladění, ⛔ nikde se nekreslí.
    //! ⭐ Bez toho by počítadlo řeklo „něco se pokazilo" a ⛔ ne co.
    const ITER_FAIL_M = "s_iter_m";

    // ═══ ⛔ 1.21.0 — ODSUD ZMIZELA POČÍTADLA SBĚRU (`s_coll_*`) ═══════════════
    //
    // 🔴 PROČ. 8. 9. 2026 se ukázalo, že background service padá na
    // **Out Of Memory** (`CIQ_LOG.YML`). ⇒ ⛔ Každý řádek v `(:background)`
    // scope je položka v paměťovém rozpočtu, který **už byl přečerpaný**.
    //
    // 🪤 A počítadla sběru byla ⛔ nejhorší možná volba: přidal jsem je proto,
    // abych tu poruchu **našel** — ⇒ ⭐⭐ **diagnostika spotřebovávala přesně
    // ten zdroj, který došel.** Zvětšovala problém, který měla změřit.
    //
    // ⭐ Tutéž odpověď dá `CIQ_LOG.YML` z hodinek — ⛔ **zadarmo**, mimo náš
    // paměťový rozpočet, a přesněji (dá i řádek a typ chyby).
    // 📌 `docs/CLAUDE-KNOWLEDGE-GOTCHAS.md` → „BACKGROUND SERVICE MÁ PAMĚŤOVÝ
    //    STROP" · `docs/prirucka/20-BUILD-WIDGET.md`
    //
    // ⛔⛔ NEVRACET je sem. Když bude potřeba měřit sběr, ⭐ patří to do
    // **popředí** (otevřený widget), ⛔ ne do pozadí.

    //! ⭐⭐ JAK ČASTO POSÍLAT DENNÍ KUMULATIVNÍ HODNOTY (W33, 2026-08-28).
    //!
    //! ═══ 240 → 570 s: PROČ TO NENÍ KOSMETIKA ═══
    //! 🔴 Práh 240 s byl **fakticky vypnutá brzda**: cyklus jede po 300 s,
    //! takže `ts - last` vyšlo vždycky ~300 > 240 a všech **sedm** denních
    //! metrik (kroky, kalorie, patra, vzdálenost, aktivní minuty, dech,
    //! klidový tep) odcházelo KAŽDÝ cyklus. To je 7 × 288 = **2 016 vzorků
    //! denně** o hodnotách, které se buď mění pomalu, nebo jsou to kumulativní
    //! počítadla, kde stejně zajímá jen poslední hodnota dne.
    //! Vedle toho každý takový vzorek stojí ještě jeden zápis do flash
    //! (posun lokálního kurzoru v `GlucoBiteQueue.enqueue`).
    //!
    //! ⭐ 570 s vyjde na **každý druhý cyklus** (jeden se vejde pod práh,
    //! druhý ne) → 7 × 144 = 1 008 vzorků denně. Polovina vzorků i polovina
    //! kurzorových zápisů pryč, a dávka je znatelně menší, takže je rádio
    //! kratší dobu vzhůru.
    //!
    //! ⚠️ CO ZA TO PLATÍME, POCTIVĚ: rozlišení denních počítadel klesne
    //! z 5 na 10 minut. U kumulativních hodnot to znamená, že poslední vzorek
    //! před půlnocí (kdy se počítadla nulují) může být až o 10 minut starší,
    //! tedy denní součet kroků může být nepatrně podstřelený. ⛔ Klinicky to
    //! nic nemění a v reportu se to nepozná; kdyby to někdy vadilo, je to
    //! JEDNO ČÍSLO tady.
    //!
    //! ⛔ NEZVYŠOVAT DÁL bez rozmyslu. Nad ~870 s vypadne každý třetí cyklus
    //! a chyba u půlnočního odečtu roste. ⛔ A ⛔ NIKDY to nesmí sáhnout na
    //! metriky ze `SensorHistory` (tep, stres, body battery, SpO₂) — ty mají
    //! vlastní historii a vzorek, který se nepřečte, se ⛔ nedožene.
    const DAILY_MIN_GAP_S = 570;

    //! Přečte nové vzorky všech dostupných metrik.
    //!
    //! Vrací `{ "heart_rate" => [[ts, val], ...], ... }` — jen metriky, které
    //! něco vrátily. Prázdné se vynechávají, ať dávka zbytečně neroste.
    function collect(now as Lang.Number, firstRunWindowS as Lang.Number)
            as Lang.Dictionary {
        var out = {};

        // ⚠️ Volání jsou ROZEPSANÁ SCHVÁLNĚ, ne přes dynamické
        // `SensorHistory.method(symbol).invoke()`. Reflexe nad modulem není
        // v Monkey C spolehlivá a chyba by se projevila až na zařízení.
        // Ukecanější, zato přeložitelné.
        // ═══ ⭐⭐⭐ 1.22.0 — `:period` OMEZUJE ITERÁTOR. TOHLE JE TA OPRAVA. ═══
        //
        // 🔴🔴 CO SE STALO. `CIQ_LOG.YML` z hodinek doložil, že background
        // service padal na **Out Of Memory** — a to **přesně na řádku, kde se
        // otevírá tenhle iterátor**, ⭐ ve chvíli, kdy `out` bylo ještě PRÁZDNÉ.
        // ⇒ ⛔ Nebylo to nasbíranými vzorky. Byl to **sám iterátor**.
        //
        // ⭐⭐ PROČ: bez `:period` znamená `SensorHistory` „**dostupná
        // historie**" (doloženo dokumentací Garminu, ověřeno nezávislým
        // rozborem 8. 9. 2026). Na hodinkách, které měří nepřetržitě, to je
        // ⛔ **mnoho dní vzorků** — a to se do 32 kB pozadí ⛔ nevejde.
        //
        // ⭐⭐⭐ ŘEŠENÍ: říct rovnou, jak daleko nás to zajímá.
        // ⛔ Dál než `MAX_SAMPLE_AGE_S` (48 h) stejně nikdy nečteme — server
        // starší vzorky odmítá jako `stale_sample`. ⭐ A 2 h je okno prvního
        // běhu (`FIRST_RUN_WINDOW_S`), tedy nejdelší rozsah, jaký kdy
        // potřebujeme přečíst najednou.
        //
        // 🪤 ⛔ NEZAMĚŇOVAT S CHYBOU WIDGETU v1! Ten měl `:period => 1`, což je
        // **JEDEN VZOREK** (Number = počet vzorků) — proto přicházel o data.
        // ⭐ Tady je to `Time.Duration`, tedy **časové okno**, ⛔ ne počet.
        // To jsou dvě úplně jiné věci a rozdíl mezi nimi je celý ten rozbor.
        //
        // ⚠️ CENA, POCTIVĚ: po výpadku delším než 2 h se starší vzorky
        // ⛔ nepřečtou. ⭐ Ale dnes se nečte **NIC A NIKDY**, takže je to
        // ⛔ v každém případě zlepšení — a strop stáří 48 h stejně platil.
        //
        // ═══ ⭐⭐⭐ 1.25.0 (nález #7) — OD KURZORU, NEJSTARŠÍ NAPŘED ═══════════
        //
        // 🔴 CO BYLO ŠPATNĚ. `ORDER_NEWEST_FIRST` + strop `MAX_PER_METRIC`:
        // po výpadku se vzalo 30 NEJNOVĚJŠÍCH, kurzor skočil na ten poslední
        // a všechno mezi starým kurzorem a těmi třiceti se ⛔ už nikdy
        // nepřečetlo (počítalo se to do `s_trunc`, ⛔ ale nešlo to dohnat).
        //
        // ⭐ NOVĚ: `ORDER_OLDEST_FIRST` a okno `:period` se počítá OD KURZORU
        // (`_opts`). Vezme se nejstarších 30 NAD kurzorem, kurzor se posune
        // jen za ně — a zbytek přijde na řadu příští cyklus. ⛔ Nic se
        // nepřeskakuje. Dohánění: 30 za cyklus proti ~2–3 novým za cyklus.
        //
        // ⭐⭐ A PAMĚŤ TÍM KLESÁ, ⛔ NE ROSTE: v běžném cyklu je kurzor ~5 min
        // starý, takže okno je ~6 min místo 2 h. Dvouhodinové okno (to, které
        // od 1.22.0 prokazatelně běží) se otevře jen při dohánění po výpadku
        // — tedy přesně tam, kde se otevíralo dosud. Horší než dnes to není
        // v žádném stavu.
        //
        // ⭐ SAMOUZDRAVENÍ: kdyby iterátor s krátkým oknem z nějakého důvodu
        // nic nevrátil, kurzor se nepohne a příští cyklus je okno o 5 min
        // delší — až po strop 2 h. ⛔ Vzorek se tím neztratí, jen počká.
        //
        // ⚠️ `from` se počítá PER METRIKA (každá má vlastní kurzor) a jde do
        // `_drain` jako parametr — ⛔ ne dvakrát `readFrom` (Storage čtení).
        // ⚠️ Volání `readFrom` je UVNITŘ `try` každé metriky — stejné pravidlo
        // jako u otevření iterátoru níž.

        // ═══ 🔴⭐⭐ KAŽDÝ ITERÁTOR VE VLASTNÍM `try` (bod 6 rozboru, 1.17.0) ══
        //
        // 🔴 CO BYLO ŠPATNĚ. `_drain()` má uvnitř `try` — jenže **iterátor
        // vzniká při vyhodnocení ARGUMENTU**, tedy ⛔ ještě než se do toho
        // `try` vůbec vstoupí. Výjimka z `SensorHistory.getStressHistory()`
        // tak opustila ⛔ **celé `collect()`**:
        //   * tep byl v tu chvíli už přečtený, ale ⛔ **nezařadil se do
        //     fronty** (`enqueue` běží až po návratu z `collect`) ⇒ ztracený,
        //   * body battery, SpO₂ ani denní hodnoty se ⛔ nečetly vůbec,
        //   * a `GlucoBiteBackground` to spolkl jedním `catch (e) {}`, takže
        //     to ⛔ nikde nebylo vidět.
        // ⚠️ `has :getStressHistory` ověřuje jen EXISTENCI API, ⛔ ne úspěch
        // konkrétního volání — přesně ta past, na které projekt spálil měsíc
        // dat s respirací.
        //
        // ⭐ NOVĚ: obaleno je i OTEVŘENÍ iterátoru. Problémová metrika se
        // zapíše (`ITER_FAIL_KEY`) a ⭐ **ostatní se dokončí**.
        // ⛔ Neslučovat zpátky do jednoho `try` — ušetří to čtyři řádky
        // a vrátí přesně tuhle chybu. (Stejné pravidlo jako u `_addDaily`.)
        var from = 0;
        try {
            if (SensorHistory has :getHeartRateHistory) {
                from = GlucoBiteCursors.readFrom("heart_rate", now, firstRunWindowS);
                _drain(out, "heart_rate", from,
                       SensorHistory.getHeartRateHistory(_opts(now, from)));
            }
        } catch (e) { _noteIterFail("heart_rate"); }

        try {
            if (SensorHistory has :getStressHistory) {
                from = GlucoBiteCursors.readFrom("stress", now, firstRunWindowS);
                _drain(out, "stress", from,
                       SensorHistory.getStressHistory(_opts(now, from)));
            }
        } catch (e) { _noteIterFail("stress"); }

        try {
            if (SensorHistory has :getBodyBatteryHistory) {
                from = GlucoBiteCursors.readFrom("body_battery", now, firstRunWindowS);
                _drain(out, "body_battery", from,
                       SensorHistory.getBodyBatteryHistory(_opts(now, from)));
            }
        } catch (e) { _noteIterFail("body_battery"); }
        // ⛔ RESPIRACE ZDE NENÍ SCHVÁLNĚ (oprava 2026-08-26).
        //
        // Původně tu bylo `if (SensorHistory has :getRespirationRateHistory)`.
        // Jenže **taková funkce v SensorHistory neexistuje** — modul jich má
        // sedm a respirace mezi nimi není. Podmínka byla tedy VŽDY `false`,
        // větev se nikdy nespustila a data o dechu nikdy nechodila.
        //
        // ⚠️ A NIC TO NEOHLÁSILO. Přeložilo se to, spustilo se to, běželo to.
        // `has` na neexistující metodu prostě vrátí `false` — je to tichá
        // porucha, kterou nezachytí ani překladač, ani runtime.
        // (Proto má diagnostika widgetu ukazovat, které metriky reálně
        // vracejí data — viz `GlucoBiteProbe.mc`.)
        //
        // Dech se bere z `ActivityMonitor.Info.respirationRate` — viz `_addDaily`.
        try {
            if (SensorHistory has :getOxygenSaturationHistory) {
                from = GlucoBiteCursors.readFrom("spo2", now, firstRunWindowS);
                _drain(out, "spo2", from,
                       SensorHistory.getOxygenSaturationHistory(_opts(now, from)));
            }
        } catch (e) { _noteIterFail("spo2"); }

        // Kumulativní denní hodnoty nemají historii vzorků — bere se aktuální
        // stav jako jeden vzorek s časem „teď".
        // ⭐ 1.17.0: i tohle má vlastní `try`. `_addDaily` má sice uvnitř
        // try/catch na každé pole, ale ⛔ `ActivityMonitor.getInfo()` a
        // `UserProfile.getProfile()` jsou volání, u kterých se to nedá slíbit
        // napříč modely — a spadnout tady by znamenalo zahodit ⛔ všechny
        // metriky ze `SensorHistory`, které jsou už přečtené.
        try {
            _addDaily(out, now);
        } catch (e) { _noteIterFail("daily"); }


        return out;
    }


    //! ⭐ Zapiš, že se metriku ⛔ nepodařilo ani otevřít (1.17.0).
    //! ⛔ Nesmí nic vyhodit — je to poslední záchrana v cestě, která právě
    //! selhala. Proto vlastní try/catch a žádný návrat, na kterém by co viselo.
    function _noteIterFail(metric as Lang.String) as Void {
        _bump(ITER_FAIL_KEY, 1);
        try {
            Application.Storage.setValue(ITER_FAIL_M, metric);
        } catch (e) {}
    }

    //! ⭐ 1.25.0 (nález #7): volby iterátoru — OD KURZORU, NEJSTARŠÍ NAPŘED.
    //!
    //! `:period` je `Time.Duration` = ČASOVÉ OKNO zpět od „teď".
    //! 🪤 ⛔ NIKDY sem nedávat `Number`: to je POČET VZORKŮ — přesně ta chyba,
    //! na kterou doplatil widget v1 (`:period => 1` = jeden vzorek).
    //!
    //! Okno = `now − from` (+ `WINDOW_MARGIN_S`), stropované `HISTORY_WINDOW_S`.
    //! ⚠️ Když je kurzor dál než strop (výpadek > 2 h), vzorky mezi kurzorem
    //! a začátkem okna se ⛔ nepřečtou — to je jediná zbylá ztráta při čtení
    //! a počítá se do `TRUNC_KEY`. Detail u té konstanty.
    //! ⚠️ Spodní mez: `readFrom` smí vrátit kurzor až 5 min V BUDOUCNU
    //! (`FUTURE_TOLERANCE_S`) → `now − from` záporné → ⛔ záporná `Duration`
    //! by byla hazard. Proto se okno nikdy nezmenší pod `WINDOW_MARGIN_S`.
    function _opts(now as Lang.Number, from as Lang.Number) as Lang.Dictionary {
        var span = now - from;
        if (span > HISTORY_WINDOW_S) { _bump(TRUNC_KEY, 1); }
        span += WINDOW_MARGIN_S;
        if (span > HISTORY_WINDOW_S) { span = HISTORY_WINDOW_S; }
        if (span < WINDOW_MARGIN_S) { span = WINDOW_MARGIN_S; }
        return {
            :order => SensorHistory.ORDER_OLDEST_FIRST,
            :period => new Time.Duration(span)
        };
    }

    //! Vysbírá nové vzorky z už otevřeného iterátoru.
    //!
    //! Iterátor si otevírá volající (viz `collect`) — díky tomu tu není žádná
    //! reflexe a každé volání SensorHistory je v kódu vidět.
    //! `from` = kurzor metriky (`GlucoBiteCursors.readFrom`), spočítaný
    //! volajícím, protože ho potřebuje i `_opts`.
    function _drain(out as Lang.Dictionary, metric as Lang.String,
                    from as Lang.Number, iter) as Void {
        try {
            if (iter == null) { return; }

            // ⭐ ORDER_OLDEST_FIRST (1.25.0): vzorky na kurzoru a před ním se
            // PŘESKOČÍ (⛔ ne `break` — leží na začátku, ne na konci), první
            // nad kurzorem je nejstarší nepřečtený a od něj se bere nejvýš
            // `MAX_PER_METRIC`. Co zbylo, je NOVĚJŠÍ než kurzor po `enqueue`
            // ⇒ příští cyklus. Přeskočení je levné: bez `_sampleValue`, bez
            // alokace — a díky oknu od kurzoru (`_opts`) je jich pár.
            // ⚠️ Vzorek bez času se taky jen přeskočí; dřív utnul čtení.
            var samples = [];
            var sample = iter.next();
            while (sample != null && samples.size() < MAX_PER_METRIC) {
                var ts = _sampleTime(sample);
                if (ts != null && ts > from) {
                    var val = _sampleValue(sample);
                    if (val != null) {
                        samples.add([ts, val]);
                    }
                }
                sample = iter.next();
            }

            if (samples.size() > 0) {
                // ⭐ Už je to VZESTUPNĚ (nejstarší napřed) — server i kurzor
                // pracují s „poslední timestamp". `_reverse` z 1.24.0 odpadl.
                out[metric] = samples;
            }
        } catch (e) {
            // Jedna nedostupná metrika nesmí shodit zbytek dávky.
        }
    }

    //! Denní kumulativní hodnoty (kroky, kalorie, patra, vzdálenost,
    //! aktivní minuty, dech). Nejsou to vzorky v čase — je to stav „k teď".
    //!
    //! ═══ ⭐ JEDNO POLE = JEDEN TRY/CATCH (přepsáno 2026-08-27, W27) ═══
    //! Do W27 byla VŠECHNA pole v JEDNOM `try`. Stačilo, aby výjimku hodilo
    //! čtení **prvního** pole, a přišli jsme o všechna ostatní — přestože
    //! s nimi nebylo nic špatně. To je přesně ta chyba, kterou zadání
    //! pojmenovává jako „ptát se na ZAŘÍZENÍ místo na ZÁZNAM":
    //! jedna nedostupná položka rozhodovala o celé dávce.
    //!
    //! ⚠️ Vyplnění polí se může lišit **okamžik od okamžiku**, ne jen model
    //! od modelu (patra po restartu, dech než se poprvé změří, vzdálenost
    //! bez GPS…). Proto se každé pole ptá samo za sebe a chybějící se prostě
    //! vynechá — server ho uloží jako NULL a konzument sekci vypustí.
    //!
    //! ⛔ NESLUČOVAT ZPĚT DO JEDNOHO `try`. Ušetří to šest řádků a vrátí
    //!    chybu, kvůli které tenhle komentář existuje.
    //! ⛔ `has` se píše s DOSLOVNÝM symbolem, ne přes proměnnou — proto
    //!    skoro stejné bloky pod sebou místo cyklu. Ukecané, zato
    //!    přeložitelné (reflexe se v Monkey C projeví až na zařízení).
    function _addDaily(out as Lang.Dictionary, now as Lang.Number) as Void {
        var info = null;
        try {
            info = ActivityMonitor.getInfo();
        } catch (e) {
            info = null;
        }
        if (info != null) {
            // Kroky a kalorie mají `has` doplněný 2026-08-27. Do té doby se
            // četly natvrdo — na modelu, kde by pole chybělo, by výjimka
            // sebrala i všechno ostatní (viz hlavička).
            // ⚠️ NULA JE PLATNÁ HODNOTA. `_addSingle` zahazuje jen `null`,
            // takže „0 kroků" dojde na server jako 0, ne jako chybějící údaj.
            // Den v posteli a den bez hodinek jsou dvě různá tvrzení.
            try {
                if (info has :steps) {
                    _addSingle(out, "steps", now, info.steps);
                }
            } catch (e) {}
            try {
                if (info has :calories) {
                    _addSingle(out, "calories", now, info.calories);
                }
            } catch (e) {}
            try {
                if (info has :floorsClimbed) {
                    _addSingle(out, "floors", now, info.floorsClimbed);
                }
            } catch (e) {}
            // ⭐ VZDÁLENOST (doplněno 2026-08-27, W27).
            // ⚠️⚠️ `ActivityMonitor.Info.distance` je v **CENTIMETRECH**
            // (dokumentace: „Distance traveled in centimeters"), kdežto
            // serverová metrika `distance` je v METRECH. Bez dělení stem
            // by denní 8 km dorazilo jako 800 000 „metrů" a server by to
            // zahodil jako `out_of_range` (strop 1 000 000 m) — tiše.
            // ⛔ Neplést s `UserProfile.UserActivity.distance` u AKTIVIT,
            //    ta JE v metrech (viz `GlucoBiteActivities._distance`).
            try {
                if (info has :distance) {
                    var cm = info.distance;
                    if (cm != null) {
                        _addSingle(out, "distance", now,
                                   ((cm as Lang.Number) / 100).toNumber());
                    }
                }
            } catch (e) {}
            // ⭐ AKTIVNÍ MINUTY (doplněno 2026-08-27, W27).
            // ⚠️ `activeMinutesDay` NENÍ číslo, ale objekt `ActiveMinutes`
            // s poli `moderate` / `vigorous` / `total`. Posíláme `total`,
            // protože server má jeden sloupec a Garmin `total` počítá
            // s vahou (intenzivní minuta = 2×) — rozpad by musel mít
            // vlastní sloupce a vlastní popis v reportu.
            try {
                if (info has :activeMinutesDay) {
                    var am = info.activeMinutesDay;
                    if (am != null && am has :total) {
                        _addSingle(out, "active_minutes", now, am.total);
                    }
                }
            } catch (e) {}
            // Dech — JEDINÝ zdroj, který CIQ nabízí (API 3.3.0, Venu Sq 2 ✅).
            // `SensorHistory` respiraci nevystavuje, viz komentář v `collect`.
            try {
                if (info has :respirationRate) {
                    _addSingle(out, "respiration", now, info.respirationRate);
                }
            } catch (e) {}
        }

        // ⭐ KLIDOVÝ TEP — Garminem spočítaný, ne náš odhad (2026-08-26).
        //
        // Server ho dosud dopočítával jako `MIN(heart_rate)` za den. To je
        // špatně dvakrát:
        //   1. minimum za den NENÍ klidový tep (je to nejnižší zachycená
        //      hodnota, třeba při usínání),
        //   2. s hustšími daty z widgetu v2 (~1440 vzorků/den místo ~288)
        //      by minimum kleslo systematicky → klidový tep v LÉKAŘSKÉM
        //      REPORTU by se posunul dolů, aniž by se na pacientovi cokoli
        //      změnilo. Doktorka by viděla „zlepšení", které je artefakt.
        //
        // ⚠️ `ActivityMonitor.Info.restingHeartRate` NEEXISTUJE (ověřeno
        // v dokumentaci). Správný zdroj je `UserProfile.getProfile()
        // .averageRestingHeartRate` — dle dokumentace *„sedmidenní průměr
        // klidového tepu"*, API 3.2.0, Venu Sq 2 podporuje.
        //
        // 📌 Je to SEDMIDENNÍ PRŮMĚR, ne hodnota dne. Report to musí takhle
        // i popsat — jinak by to byla jiná lež než ta předchozí.
        try {
            if (Toybox has :UserProfile) {
                var prof = UserProfile.getProfile();
                if (prof != null && prof has :averageRestingHeartRate) {
                    _addSingle(out, "resting_heart_rate", now,
                               prof.averageRestingHeartRate);
                }
            }
        } catch (e) {}
    }

    //! ⚠️⚠️ **NULA NENÍ CHYBĚJÍCÍ HODNOTA.** Zahazuje se JEN `null`.
    //! „0 kroků" (celý den v posteli) a „kroky se neměřily" (hodinky
    //! v šuplíku) jsou dvě různá tvrzení a v lékařském reportu se nesmí
    //! splést. ⛔ Nikdy sem nepsat `if (value == null || value == 0)`.
    function _addSingle(out as Lang.Dictionary, metric as Lang.String,
                        ts as Lang.Number, value as Lang.Number or Null) as Void {
        if (value == null) { return; }
        // U kumulativních hodnot se posílá jen jednou za ~4 minuty — jinak by
        // se při každém probuzení posílalo totéž číslo s novým časem.
        //
        // ⚠️ ZÁMĚRNĚ `sinceFor`, ne `get` (změna 2026-08-27). S holým `get`
        // (serverový kurzor) tahle brzda při každém výpadku spojení přestala
        // platit: kurzor stál, takže mimořádné probuzení (dokončená aktivita,
        // otevřený widget) přidalo do fronty další „kroky" o pár sekund dál.
        // Lokální kurzor se posouvá hned při zařazení, takže brzda platí vždy.
        // ⚠️ W33: práh je konstanta `DAILY_MIN_GAP_S` (570 s), ⛔ ne 240
        // natvrdo. Rozbor, proč se zvedl, je u té konstanty.
        var last = GlucoBiteCursors.sinceFor(metric);
        if (last != null && ts - last < DAILY_MIN_GAP_S) { return; }
        out[metric] = [[ts, value]];
    }

    //! Zvyš počítadlo v Storage. Diagnostika nesmí shodit sběr, proto try/catch.
    function _bump(key as Lang.String, by as Lang.Number) as Void {
        try {
            var v = Application.Storage.getValue(key);
            Application.Storage.setValue(key, (v instanceof Lang.Number) ? v + by : by);
        } catch (e) {}
    }

    //! Čas vzorku v sekundách od epochy.
    function _sampleTime(sample) as Lang.Number or Null {
        try {
            if (sample.when != null) {
                return sample.when.value();
            }
        } catch (e) {}
        return null;
    }

    //! Hodnota vzorku jako číslo. `null` = vzorek existuje, ale hodnota chybí
    //! (hodinky ji v ten okamžik nezměřily) — takový vzorek se přeskočí,
    //! ale NEPŘERUŠÍ čtení, protože další už hodnotu mít může.
    function _sampleValue(sample) as Lang.Number or Null {
        try {
            if (sample.data != null) {
                return sample.data.toNumber();
            }
        } catch (e) {}
        return null;
    }

    // ⭐ `_reverse` zrušeno 1.25.0: čte se `ORDER_OLDEST_FIRST`, pole je
    // vzestupné rovnou. −62 B kódu v pozadí.
}
