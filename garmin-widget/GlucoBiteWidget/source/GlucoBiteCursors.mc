import Toybox.Application;
import Toybox.Lang;

//! Kurzory „odkud dál" pro každou metriku zvlášť (widget v2, 2026-08-26).
//!
//! PROČ TO EXISTUJE
//! ---------------
//! Widget v1 volal SensorHistory s `:period => 1` — doslova „dej mi jeden
//! vzorek". Garmin přitom vzorkuje průběžně a drží historii. Zahazovali jsme
//! tedy většinu naměřených dat a při jakémkoli výpadku i ta zbylá.
//!
//! Nově se čte VŠE od posledního potvrzeného vzorku. K tomu je potřeba pamatovat
//! si, kde jsme skončili — a to per metrika, protože každá má jinou kadenci
//! i jinou dostupnost podle modelu hodinek.
//!
//! ═══ DVA KURZORY NA METRIKU (oprava 2026-08-27) ═══
//!
//! **lokální** (`lc_<metrika>`) = „co už jsem PŘEČETL a zařadil do fronty".
//!     Posouvá se HNED při zařazení (`GlucoBiteQueue.enqueue`).
//! **serverový** (`cur_<metrika>`) = „co má potvrzeně server".
//!     Posouvá se AŽ po `200` (`applyServerCursor`).
//!
//! `sinceFor` = **max(lokální, serverový)** a čte se podle něj historie.
//!
//! 🪤 PROČ TO VZNIKLO — past, která se sama krmila:
//! Do 27. 8. existoval jen serverový kurzor a `GlucoBiteSamples.collect` četl
//! historii od něj. Jenže dokud dávka neprošla, kurzor stál → příští cyklus
//! přečetl TYTÉŽ vzorky a `enqueue` je zařadil PODRUHÉ. Fronta rostla, dávka
//! rostla, spolehlivěji narážela na limit velikosti requestu (`-102`) a tím
//! rostla dál. Jednosměrná past: jakmile se limit jednou překročil, systém
//! se z toho sám nikdy nedostal. (Venu Sq 2, 194 vzorků ve frontě, `Sit: -102`.)
//!
//! ⭐ PROČ TO NEROZBÍJÍ ZÁRUKU „NIC SE NEZTRATÍ":
//! **Data drží FRONTA, ne kurzor.** Kurzor jen říká, odkud číst historii.
//! Dokud vzorek leží ve frontě, je v bezpečí i bez potvrzení serverem —
//! `clearSent` ho smaže teprve po `200`. Když se dávka ztratí cestou, pošle se
//! z fronty znovu a server ji zahodí jako duplicitu (idempotence podle
//! `device_id + metrika + čas`). Serverový kurzor navíc zůstává jako druhá
//! pojistka: kdyby lokální o data přišel (přeinstalace, poškozená Storage),
//! `max()` nás srovná zpátky na to, co server opravdu má.
//!
//! ⚠️ JEDINÁ DÍRA — a je vědomá: když `GlucoBiteQueue._cut()` (do 1.27.0 `_trim()`) zahodí nejstarší
//! vzorky kvůli stropu 500, **lokální kurzor je už posunutý za ně** → ta data
//! jsou nenávratně pryč. Radši ztratit staré vzorky než shodit službu, ale
//! musí to být VIDĚT: počítá se to do `q_dropped`. Detail u `_cut`.
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md`.
(:background)
module GlucoBiteCursors {

    //! Prefix klíčů SERVEROVÉHO kurzoru v Application.Storage. Krátký schválně
    //! — Connect IQ má omezenou paměť a klíče se drží celé.
    //! ⛔ PREFIX NEMĚNIT — existující instalace by přišly o potvrzený stav
    //! a poslaly by celé okno znovu.
    const PREFIX = "cur_";

    //! Prefix LOKÁLNÍHO kurzoru („přečteno a zařazeno do fronty").
    const LOCAL_PREFIX = "lc_";

    //! Metriky, které umíme číst a posílat.
    //!
    //! ⛔ SPÁNEK, TEPLOTA KŮŽE A HRV TU SCHVÁLNĚ NEJSOU — Connect IQ je
    //! NEVYSTAVUJE. Ověřeno, nezkoušet znovu. Na tyhle tři je jediná cesta Oura.
    const METRICS = [
        "heart_rate",
        "stress",
        "body_battery",
        "steps",
        "calories",
        "floors",
        // ⭐ DOPLNĚNO 2026-08-27 (W27). Server obě metriky přijímal
        // v `BATCH_METRICS` a od migrace 0078 pro ně má i sloupce
        // v `garmin_daily_data` (`distance_meters`, `active_minutes`) —
        // ale hodinky je NIKDY NEPOSLALY, takže sloupce zůstávaly NULL.
        // Komentář v `services/garmin_service.py` to i přiznával:
        // „Widget je dnes NEPOSÍLÁ → sloupce zůstanou NULL."
        //
        // ⚠️ `distance` je v METRECH (server má rozsah 0–1 000 000 m).
        // `ActivityMonitor.Info.distance` je ale v **CENTIMETRECH** —
        // převod je v `GlucoBiteSamples._addDaily`. ⛔ Nepřehazovat.
        // (Pozor na záměnu: `UserProfile.UserActivity.distance` u AKTIVIT
        // je naopak rovnou v metrech. Dvě různé třídy, dvě různé jednotky.)
        "distance",
        // Aktivní minuty = `ActivityMonitor.Info.activeMinutesDay.total`
        // (API 2.1.0). ⚠️ NENÍ to Number, ale objekt `ActiveMinutes` —
        // posílá se `.total`, ne `.moderate`/`.vigorous`.
        "active_minutes",
        // Dech — z `ActivityMonitor.Info.respirationRate`, NE ze SensorHistory
        // (ta ho nevystavuje; do 26. 8. jsme ho kvůli tomu nikdy nesbírali).
        "respiration",
        "spo2",
        // Klidový tep POČÍTANÝ GARMINEM (7denní průměr). Nahrazuje serverový
        // dopočet `MIN(HR)`, který byl špatně a s hustšími daty by se zhoršil.
        "resting_heart_rate"
    ];

    //! Nejstarší vzorek, který má ještě smysl posílat.
    //! Server starší odmítne jako `stale_sample` (viz kontrakt).
    const MAX_SAMPLE_AGE_S = 48 * 60 * 60;

    //! Přečti SERVEROVÝ kurzor metriky. `null` = server z ní ještě nic nepotvrdil.
    //!
    //! ⚠️ Na „odkud číst historii" se NEPTEJ tímhle, ale `sinceFor` — jinak se
    //! vrátí past z hlavičky souboru (čtení dokola a duplicity ve frontě).
    function get(metric as Lang.String) as Lang.Number or Null {
        try {
            var v = Application.Storage.getValue(PREFIX + metric);
            if (v instanceof Lang.Number) { return v; }
        } catch (e) {}
        return null;
    }

    //! Přečti LOKÁLNÍ kurzor metriky. `null` = z téhle metriky jsme ještě nic
    //! nezařadili do fronty.
    function getLocal(metric as Lang.String) as Lang.Number or Null {
        try {
            var v = Application.Storage.getValue(LOCAL_PREFIX + metric);
            if (v instanceof Lang.Number) { return v; }
        } catch (e) {}
        return null;
    }

    //! Odkud číst historii dané metriky — **max(lokální, serverový)**.
    //!
    //! Lokální je normálně napřed (zařazujeme dřív, než server potvrdí).
    //! Serverový může být napřed po přeinstalaci nebo když se lokální ztratil —
    //! pak nemá smysl tahat znovu to, co server prokazatelně má.
    //!
    //! ⚠️ Null-narrowing: porovnání je schválně uvnitř větve jištěné `&&`
    //! v jednom výrazu. Rozepsané do dvou `if` nad sebou překladač
    //! zúžení typu nemusí uznat (`Invalid 'Null' passed as parameter`).
    function sinceFor(metric as Lang.String) as Lang.Number or Null {
        var s = get(metric);
        var l = getLocal(metric);
        if (l != null && s != null) { return l > s ? l : s; }
        if (l != null) { return l; }
        return s;
    }

    //! Posuň SERVEROVÝ kurzor — VOLAT AŽ PO POTVRZENÍ SERVEREM.
    //!
    //! Kurzor se pohybuje jen dopředu. Kdyby server vrátil starší hodnotu
    //! (rozhozené hodiny, přehraná odpověď), necháme svůj — jinak bychom
    //! poslali tatáž data znovu dokola.
    function advance(metric as Lang.String, ts as Lang.Number or Null) as Void {
        if (!(ts instanceof Lang.Number)) { return; }
        try {
            var current = get(metric);
            if (current != null && ts <= current) { return; }
            Application.Storage.setValue(PREFIX + metric, ts);
        } catch (e) {}
    }

    //! Posuň LOKÁLNÍ kurzor — VOLAT AŽ PO ZAŘAZENÍ DO FRONTY, ne po přečtení.
    //!
    //! ⛔ Volá to výhradně `GlucoBiteQueue.enqueue`, a to až po úspěšném zápisu
    //! fronty do Storage. Kdyby se to volalo hned po přečtení ze SensorHistory
    //! a zápis fronty selhal (plná paměť), vzorky by nebyly ani ve frontě, ani
    //! by se už nikdy nepřečetly — přesně ta tichá ztráta, kvůli které se
    //! serverový kurzor posouvá až po `200`.
    //!
    //! Taky jen dopředu — vzorek s bláznivým časem (rozhozené hodinky) by jinak
    //! utnul všechno další.
    function advanceLocal(metric as Lang.String, ts as Lang.Number or Null) as Void {
        if (!(ts instanceof Lang.Number)) { return; }
        try {
            var current = getLocal(metric);
            if (current != null && ts <= current) { return; }
            Application.Storage.setValue(LOCAL_PREFIX + metric, ts);
        } catch (e) {}
    }

    //! Zpracuj `cursor` z odpovědi serveru (viz kontrakt, endpoint /batch).
    //! Server vrací poslední čas, který u dané metriky SKUTEČNĚ má — tím se
    //! obě strany srovnají, i kdyby se odpověď na předchozí dávku ztratila.
    function applyServerCursor(cursor as Lang.Dictionary or Null) as Void {
        if (!(cursor instanceof Lang.Dictionary)) { return; }
        for (var i = 0; i < METRICS.size(); i += 1) {
            var m = METRICS[i];
            if (cursor.hasKey(m)) {
                advance(m, cursor[m]);
            }
        }
    }

    //! Od jakého času číst historii dané metriky.
    //!
    //! Bez kurzoru (první spuštění, po přeinstalaci) se vezme okno
    //! `firstRunWindowS` zpět — ne celá dostupná historie. Kdybychom při prvním
    //! spuštění poslali všechno, co hodinky mají, první dávka by přetekla limit
    //! a přes BLE (400–800 B/s) by se přenášela nesmyslně dlouho.
    //!
    //! ⚠️ Bere `sinceFor`, tedy max(lokální, serverový) — NE `get`.

    //! ⭐ Tolerance dopředu. Hodinky a server se můžou o kousek rozcházet
    //! a legitimní vzorek smí být „o chlup napřed". ⛔ Hodina už ne.
    const FUTURE_TOLERANCE_S = 300;

    function readFrom(metric as Lang.String, now as Lang.Number,
                      firstRunWindowS as Lang.Number) as Lang.Number {
        var c = sinceFor(metric);
        var floorTs = now - MAX_SAMPLE_AGE_S;
        if (c == null) {
            var start = now - firstRunWindowS;
            return start > floorTs ? start : floorTs;
        }

        // ═══ ⛔⛔⛔ 1.20.0 — KURZOR Z BUDOUCNOSTI ZASTAVÍ SBĚR NAVŽDY ═════════
        //
        // 🔴 CO SE STALO 8. 9. 2026. Hodinky přestaly sbírat data v minutě,
        // kdy se přehrával widget — a ⛔ **nešlo to poznat ze žádné z 19
        // stránek**: služba běžela, chyby žádné, všechna počítadla ztrát nula,
        // fronta prázdná. ⭐ Jen se prostě nic nesbíralo.
        //
        // ⭐⭐ MECHANISMUS. `_drain()` bere jen vzorky, pro které platí
        // `ts > from`. Když je `from` v budoucnosti, neplatí to pro **žádný**
        // ⇒ ⛔ neprojde ani jeden, a to u **všech metrik najednou**.
        // (⭐ 1.25.0: platí beze změny i po přechodu na `ORDER_OLDEST_FIRST`
        // — tam se vzorky pod kurzorem přeskakují místo utnutí, výsledek je
        // stejný: nic. A okno `_opts` by z budoucího kurzoru vyšlo záporné,
        // proto má vlastní spodní mez.)
        //
        // ⛔⛔ A SAMO SE TO NESPRAVÍ. `sinceFor()` bere **maximum** z obou
        // kurzorů a oba jsou **monotónní** (dopředu, nikdy zpět).
        // ⇒ Jediná náprava byla `reset()` — schovaná uvnitř **ODPÁROVÁNÍ**.
        //
        // ⭐ ODKUD SE TAKOVÉ RAZÍTKO VEZME: buď ze serveru
        // (`applyServerCursor`, tedy CIZÍ vstup — jiné pásmo, jiné jednotky,
        // milisekundy místo sekund), nebo ze `SensorHistory` po restartu
        // hodinek, než si zařízení srovná čas. ⚠️ Sideload widgetu hodinky
        // **restartuje**, což tu shodu okolností vysvětluje.
        //
        // ⭐⭐⭐ OPRAVA JE ZÁMĚRNĚ TADY, PŘI ČTENÍ — ⛔ ne jen při zápisu.
        // Zápisové pojistky (níž v `advance`/`advanceLocal`) chrání DALŠÍ
        // případy; tahle **uzdraví i hodinky, které už poškozený kurzor mají
        // uložený**, ⛔ bez odpárování a ⛔ bez zásahu uživatele.
        // ⇒ Fail-safe směr: radši vzorek přečíst dvakrát než ⛔ nikdy.
        // ⚠️ 1.21.0: ⛔ BEZ POČÍTADLA. Zápis do Storage je v pozadí paměť
        // navíc a background service právě na paměť padal (viz `CIQ_LOG.YML`).
        // ⭐ Ochrana zůstává — ⛔ mizí jen její evidence.
        if (c > now + FUTURE_TOLERANCE_S) {
            var back = now - firstRunWindowS;
            return back > floorTs ? back : floorTs;
        }

        // I s kurzorem platí strop stáří — po dlouhém výpadku nemá smysl
        // tahat data, která server stejně odmítne.
        return c > floorTs ? c : floorTs;
    }

    // ⭐ `reset()` (smaž oba prefixy kurzorů při odpárování) se 2026-09-08
    // přestěhovalo DOSLOVA do `GlucoBiteInfoFg.resetCursors()`: volá ho jen
    // otevřený widget, ⛔ nikdy pozadí. `PREFIX`/`LOCAL_PREFIX`/`METRICS`
    // zůstávají tady — jediný registr metrik.
}
