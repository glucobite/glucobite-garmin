import Toybox.Application;
import Toybox.Lang;
// ⭐ 1.28.0: `System.getSystemStats().freeMemory` — strop fronty podle volné
// paměti (viz `enqueue`). V pozadí je `System` dostupný (`_sampleBattery`).
import Toybox.System;
import Toybox.Time;

//! Lokální fronta vzorků v hodinkách (widget v2, 2026-08-26).
//!
//! PROČ TO EXISTUJE
//! ---------------
//! Widget v1 při výpadku spojení jednoduše přišel o měření — poslat se
//! nepodařilo a nikde se nic neuložilo. Fronta drží vzorky do doby, než je
//! server potvrdí.
//!
//! ⭐ POŘADÍ OPERACÍ JE ZÁVAZNÉ:
//!   1. přečti nové vzorky      → `GlucoBiteSamples.collect`
//!   2. přidej je do fronty     → `enqueue` (+ posun LOKÁLNÍHO kurzoru)
//!   3. pošli obsah fronty      → `snapshot`
//!   4. AŽ PO POTVRZENÍ serveru → `clearSent` + `GlucoBiteCursors.applyServerCursor`
//!
//! Kdyby se krok 4 udělal dřív (hned po odeslání), ztratila by se data při
//! každém neúspěšném requestu — a nikdo by se to nedozvěděl, protože hodinky
//! by si myslely, že je odeslaly.
//!
//! ⭐ LOKÁLNÍ KURZOR SE POSOUVÁ UŽ V KROKU 2 (oprava 2026-08-27).
//! Do 27. 8. se posouval JEN serverový kurzor v kroku 4, ale `collect` čte
//! historii OD KURZORU — takže po každé neúspěšné dávce příští cyklus přečetl
//! TYTÉŽ vzorky znovu a `enqueue` je přidal PODRUHÉ. Fronta rostla, dávka
//! rostla, selhávala spolehlivěji: jednosměrná past, ze které se to samo
//! nikdy nedostalo (na Venu Sq 2 se to projevilo jako `Sit: -102` a 194
//! vzorků ve frontě). Držitelem dat je FRONTA, ne kurzor — dokud vzorek leží
//! tady, je v bezpečí, i když ho server ještě nepotvrdil.
//! Viz `GlucoBiteCursors` a ⚠️ varování u `_cut` (do 1.27.0 `_trim`).
//!
//! ⚠️ PAMĚŤ. Connect IQ má tvrdé limity a přeplněné `Application.Storage`
//! aplikaci shodí. Proto je `MAX_SAMPLES` strop a při přetečení se zahazují
//! NEJSTARŠÍ vzorky — čerstvá data mají přednost. Ztráta staré hodnoty tepu
//! je nepříjemná; pád background service znamená, že nepřijde nic.
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md`.
(:background)
module GlucoBiteQueue {

    const KEY = "q_v2";

    //! Strop fronty. ~~Při 9 metrikách a pětiminutovém cyklu (reálně ~15 vzorků
    //! za cyklus) odpovídá zhruba dvěma až třem hodinám provozu bez spojení.~~
    //!
    //! ═══ 🔴⭐⭐ 1.28.0 (30. 9. 2026): 500 → 150 — OOM SMYČKA FRONTY ═══
    //! 29. 9. vypadlo BLE hodinky ↔ telefon, fronta na Venu Sq 2 narostla na
    //! 117 vzorků a od té chvíle pozadí padalo KAŽDÝCH 300 s na `Out Of Memory`
    //! přesně v `_save` (`CIQ_LOG.YML`, `pc 0x1000047b`). OOM nejde chytit ⇒
    //! kurzor se neposunul ⇒ příští cyklus stejný vstup ⇒ ⛔ věčná smyčka
    //! a s ní i mrtvé `/current` z pozadí. Rozbor:
    //! `docs/WIDGET-POZADI-ROZBOR-2026-09-30.md`, kap. 9.
    //! ⭐ 500 bylo na Venu Sq 2 ⛔ NEDOSAŽITELNÉ: jedna položka `[metrika, ts,
    //! hodnota]` stojí po načtení ~40–50 B a pozadí má z 32 kB volných jen
    //! jednotky kB. 117 se ještě NAČÍST dalo, 117 + nové ⛔ ULOŽIT už ne.
    //! ⭐ 150 = pevný HORNÍ strop pro hodinky s víc pamětí (fēnix 8 — ❔ kolik,
    //! nevíme), tedy ~1 h výpadku při ~15 vzorcích za cyklus. ⛔ Skutečnou mez
    //! řídí dvě adaptivní pojistky pod ním: volná paměť (`enqueue`) a strop
    //! naučený z pádu (`CAP_KEY`). Cena, poctivě: při výpadku delším než
    //! ~20–60 min (podle modelu) se zahazují nejstarší vzorky (`q_dropped`,
    //! 7/19). Dnes se při zaseknutí ztrácelo ⛔ VŠECHNO.
    const MAX_SAMPLES = 150;

    // ═══ ⭐⭐⭐ 1.28.0 — POJISTKA PROTI SMYČCE PÁDŮ (`bg_stage`) ══════════════
    //
    // OOM nejde chytit (`try` nepomůže, proces zmizí). ⭐ Jde ale poznat
    // DODATEČNĚ: těsně před rizikovým krokem se do Storage zapíše razítko
    // fáze a po úspěchu se smaže. Když na začátku příštího cyklu pořád visí,
    // minulý cyklus umřel — a `crashCheck` podle fáze provede nápravu.
    // ⇒ Zaseknutí stojí nejvýš 1–2 cykly (5–10 min), ⛔ ne navždy.
    //   -4     … `enqueue` NAČÍTÁ frontu (`_load`, ořez, přidání nových)
    //   N > 0  … `enqueue` ukládá frontu o N položkách (zapisuje `enqueue`)
    //   -1     … sken historie aktivit (`GlucoBiteActivities.collect`)
    //   -2     … běží sama náprava (`recover`)
    //   -3     … odeslání dávky, až po callback (`GlucoBiteBackground`)
    // ⚠️ Proč i `-4`: 1.28.0 má v pozadí víc kódu ⇒ méně volné haldy, a na
    // zaseknutých hodinkách (fronta 117) může spadnout už samotné NAČTENÍ.
    // Bez razítka by to byla stará smyčka. Náprava = smazat frontu bez
    // načtení (načíst ji nejde — to je ten pád).
    // ⚠️ Cena: 3–4 malé zápisy do Storage za cyklus (proti 20–60, které
    // cyklus dělá tak jako tak). Bez nich se smyčka pádů ⛔ nedá přerušit.
    const STAGE_KEY = "bg_stage";
    const STAGE_ACT = -1;
    const STAGE_FIX = -2;
    const STAGE_SEND = -3;
    const STAGE_LOAD = -4;
    //! ⭐ Kolikrát pozadí umřelo uprostřed cyklu. ⛔ NIKDY se nemaže (ani při
    //! odpárování) — jako `batch_floor_n`: je to vlastnost hodinek. Kreslí
    //! ho stránka 5/19 (`Pady`), s ním i čas posledního pádu.
    const OOM_N_KEY = "bg_oom_n";
    const OOM_AT_KEY = "bg_oom_at";
    //! ⭐ Strop fronty NAUČENÝ z pádu (2/3 velikosti, která spadla). ⛔ Nemaže
    //! se — paměť hodinek se odpárováním nezvětší.
    const CAP_KEY = "q_cap";
    //! Kolikrát se fronta musela smazat CELÁ (spadla i náprava). ⛔ Nemaže se.
    const WIPE_KEY = "q_wiped";
    //! ⭐ Revize R-3: jedno visící razítko odeslání (`-3`) — viz `crashCheck`.
    const SEND_X_KEY = "bg_send_x";
    //! Podlaha naučeného stropu — ~2 běžné cykly vzorků.
    const MIN_CAP = 30;
    //! Odhad paměti na položku, když ho nejde změřit (fronta < 10 položek).
    const PER_ITEM = 50;
    //! Rezerva na serializaci v `setValue` (bajty).
    const RESERVE = 1536;

    //! ⚠️ STROP ADAPTIVNÍ DÁVKY, NE PEVNÁ VELIKOST DÁVKY (přepsáno 2026-08-27).
    //!
    //! Původní text tvrdil: „Bluetooth dává 400–800 B/s, 200 vzorků je ~12 kB,
    //! víc nemá smysl." To bylo **špatně odvozené** a stálo nás to celý přenos:
    //! omezující není PROPUSTNOST (pomalý přenos by jen trval dlouho), ale
    //! **VELIKOST JEDNOHO REQUESTU**. Když ji request překročí, Connect IQ ho
    //! vůbec neodešle a vrátí `-102 BLE_REQUEST_TOO_LARGE`. Neodejde nic —
    //! ani ta část, která by se vešla.
    //!
    //! ⚠️ Přesný limit **Garmin nedokumentuje a liší se podle modelu**
    //! (Venu Sq 2 ho na ~12 kB dávce odmítala). Proto se tady žádné pevné
    //! číslo NEHÁDÁ — skutečná velikost dávky se učí za běhu (`shrink`/`grow`)
    //! a žije v `Application.Storage` pod klíčem `batch_limit`.
    const MAX_BATCH = 120;

    //! Výchozí velikost dávky: 40 vzorků ≈ 2,4 kB JSON — s velkou rezervou
    //! pod limitem i toho nejskoupějšího modelu.
    const DEFAULT_BATCH = 40;

    //! Podlaha. Pod tohle se nezmenšuje: kdyby ani 10 vzorků (~600 B) neprošlo,
    //! velikost NENÍ příčina a další zmenšování by jen zpomalilo odesílání.
    const MIN_BATCH = 10;

    //! O kolik se dávka po úspěchu zvětšuje. Malý krok schválně — hledáme
    //! strop opatrně zdola, ne skokem přes něj.
    const GROW_STEP = 8;

    //! ⚠️ NÁZEV JE DOHODNUTÝ s diagnostickou obrazovkou — NEMĚNIT.
    //! ⭐ 1.25.0 (nález #3): hodnota je ROZPOČET CELÉ DÁVKY ve vzorcích —
    //! aktivity z něj ukrajují (`ACT_WEIGHT`), ⛔ už nejde jen o blok vzorků.
    const LIMIT_KEY = "batch_limit";

    // ═══ ⭐⭐⭐ 1.25.0 — ROZPOČET PRO CELOU DÁVKU VČETNĚ AKTIVIT (nález #3) ═══
    //
    // 🔴 CO BYLO ŠPATNĚ. `batch_limit` škrtil jen blok VZORKŮ. Vedle něj jel
    // v témže requestu blok aktivit s PEVNÝM stropem 20 kusů, na který
    // `shrink()` ⛔ nedosáhl. Když request přetekl kvůli aktivitám, půlení
    // vzorků ⛔ nepomohlo: dávka padala dál, `shrink()` dojel na podlahu a
    // 1.19.0 tam dala jen VENTIL (`floorHit()` → dávka bez aktivit).
    // ⛔ Ventil není rozpočet: aktivity se z něj nikdy nedostaly dál než
    // „všechny, nebo žádná".
    //
    // ⭐ ŘEŠENÍ: JEDNO číslo, dva bloky. Aktivita „stojí" `ACT_WEIGHT` vzorků
    // a ukrajuje z téhož `batch_limit`. Když se limit půlí, zmenší se OBA
    // bloky — a učení za běhu (`grow`/`shrink`) tak poprvé míří na velikost
    // CELÉHO requestu, ⛔ ne jen jeho části.
    //
    // ⭐ PROČ TO NEPOTŘEBUJE ZMĚŘENÝ LIMIT V BAJTECH. Ten Garmin nedokumentuje
    // a liší se model od modelu — proto se `batch_limit` UČÍ. Jediné, co se
    // tady tvrdí, je POMĚR velikostí dvou tvarů JSON, které vyrábíme sami:
    //   vzorek   `[1757300120,74],`                                   ~17 B
    //   aktivita `{"start_ts":…,"end_ts":…,"duration_s":…,"sport":…,
    //             "src":"history","sub_sport":…,"distance_m":…}`     ~120 B
    // ⇒ ~7 : 1; `ACT_WEIGHT = 6` je mírně pod tím (aktivita bez sub_sport
    // a vzdálenosti má ~90 B). ⚠️ Kdyby byla váha vedle, systém stejně
    // konverguje — jen pomaleji: limit se učí na skutečném requestu.
    //
    // ⛔ Ventil z 1.19.0 ZŮSTÁVÁ jako poslední pojistka pod rozpočtem: kdyby
    // neprošla ani dávka na podlaze (1 aktivita + 4 vzorky), je příčina
    // jinde než ve velikosti — a aktivity se odloží celé.

    //! ⭐ Kolik VZORKŮ v rozpočtu dávky „stojí" jedna aktivita. Rozbor výš.
    const ACT_WEIGHT = 6;

    //! ⭐ Kolik aktivit se smí přiložit vedle vzorků (nejvýš POLOVINA rozpočtu,
    //! nejmíň jedna).
    //!
    //! ⚠️ Polovina, ⛔ ne „aktivity napřed a vzorkům zbytek": při limitu
    //! dělitelném vahou by vzorkům zbyla nula a fronta vzorků by stála, dokud
    //! se nevyprázdní fronta aktivit. ⚠️ Nejmíň jedna: aktivita je vzácná
    //! a nenahraditelná (vzorek tepu se za 5 min naměří nový, včerejší běh
    //! ne) — nesmí ji vytlačit ani podlaha.
    //! 📌 Výchozích 40 → 3 aktivity + 22 vzorků; strop 120 → 10 + 60;
    //!    podlaha 10 → 1 + 4. Doháněcí vlna (100+ aktivit po instalaci)
    //!    tedy odbaví 3 → 10 za cyklus, jak limit roste; ⛔ ne 20 najednou.
    //! ⚠️ `GlucoBiteActivities.MAX_BATCH` (20) zůstává jako horní strop.
    function actBudget() as Lang.Number {
        var n = batchLimit() / (2 * ACT_WEIGHT);
        return n < 1 ? 1 : n;
    }

    //! Kdy naposledy `shrink()` narazil na podlahu a dávka **i tak** selhala.
    //! To už není problém velikosti, ale něčeho jiného (spojení, server,
    //! příliš velký blok aktivit vedle vzorků…). Pojistka hlídá STAV: klíč se
    //! po první úspěšné dávce zase MAŽE, aby neukazoval dávno vyřešený problém.
    const FLOOR_HIT_KEY = "batch_floor_hit";

    //! Kolikrát se to za život instalace stalo. Na rozdíl od `batch_floor_hit`
    //! se NIKDY nemaže — jinak by po jedné úspěšné dávce nebylo poznat, že se
    //! něco dělo. (Stejný princip jako `q_dropped` a `act_dist_drop`.)
    const FLOOR_COUNT_KEY = "batch_floor_n";

    //! Přidej nasbírané vzorky do fronty.
    //! `collected` má tvar `{ "heart_rate" => [[ts, val], ...], ... }`.
    //!
    //! ═══ ⭐⭐⭐ 1.28.0 — STROP PODLE PAMĚTI, OŘEZ PŘED PŘIDÁNÍM ═══
    //! 🔴 Do 1.27.0: načti celou frontu → přidej nové → ořízni na 500 → ulož.
    //! Špička paměti byla fronta + nové + serializace, a strop 500 se na
    //! Venu Sq 2 ⛔ nikdy neuplatnil (pád přišel už u ~130).
    //! ⭐ Nově se místo spočítá PŘEDEM a ořezává se ⛔ před přidáním:
    //!   1. `freeMemory` před `_load()` a po něm ⇒ kolik stojí jedna položka
    //!      (změřeno na TĚCHTO hodinkách; meze 20–200 B, jinak `PER_ITEM`),
    //!   2. po přidání musí zbýt ≥ velikost × na-položku (serializace)
    //!      + `RESERVE` ⇒ `room`,
    //!   3. strop = menší z `MAX_SAMPLES` a naučeného `CAP_KEY` (`cap()`),
    //!   4. zahazují se NEJSTARŠÍ, vše do `q_dropped` (`_cut`).
    //! ⭐ Těsně před `_save` se zapíše razítko `STAGE_KEY` = velikost fronty
    //! (rozbor u `STAGE_KEY`). ⚠️ Nemaže se tady: přepíše ho další fáze
    //! cyklu a smaže `GlucoBiteBackground._unstage`.
    function enqueue(collected as Lang.Dictionary) as Void {
        try {
            if (collected == null || collected.size() == 0) { return; }

            var keys = collected.keys();
            var add = 0;
            for (var a = 0; a < keys.size(); a += 1) {
                var s = collected[keys[a]];
                if (s instanceof Lang.Array) { add += (s as Lang.Array).size(); }
            }
            var lim = cap();
            Application.Storage.setValue(STAGE_KEY, STAGE_LOAD);
            var f0 = _free();
            var q = _load();
            var n = q.size();
            // ⚠️ `f0 < 0` = `getSystemStats` selhalo ⇒ jen pevný strop.
            // ⭐ REVIZE W128: paměťová mez snižuje `lim` CELÝ (⛔ ne jen „kolik
            // starých nechat") — platí tak i pro konečný ořez po přidání.
            // Jinak by doháněcí vlna (až 30 vzorků/metriku po dlouhém stání
            // kurzoru) uložila `lim` položek přes paměťovou mez ⇒ OOM ⇒ náprava
            // ⇒ tentýž vstup ⇒ ⛔ nová smyčka (s `q_cap` na podlaze 30).
            if (f0 > 0) {
                var per = PER_ITEM;
                if (n >= 10) {
                    var d = (f0 - _free()) / n;
                    if (d >= 20 && d <= 200) { per = d; }
                }
                var room = (f0 - RESERVE) / (2 * per);
                if (room < lim) { lim = room; }
            }
            if (lim < 0) { lim = 0; }
            var keep = lim - add;
            if (keep < 0) { keep = 0; }
            if (n > keep) { q = _cut(q, n - keep); }

            // Nejnovější zařazený čas per metrika — z toho se hned posune
            // LOKÁLNÍ kurzor, aby se tytéž vzorky nečetly příští cyklus znovu.
            var newest = {};
            for (var i = 0; i < keys.size(); i += 1) {
                var metric = keys[i];
                var samples = collected[metric];
                if (!(samples instanceof Lang.Array)) { continue; }
                for (var j = 0; j < samples.size(); j += 1) {
                    // Plochý tvar [metrika, čas, hodnota] — dictionary na
                    // vzorek by v Application.Storage zabral násobně víc.
                    var ts = samples[j][0];
                    q.add([metric, ts, samples[j][1]]);
                    // Maximum se počítá, NE bere jako poslední prvek pole.
                    // `collect` sice vrací vzestupně, ale spoléhat se na cizí
                    // pořadí je přesně ten druh tiché závislosti, který se
                    // pozná až tím, že kurzor uteče dopředu.
                    if (ts instanceof Lang.Number) {
                        if (!newest.hasKey(metric)) {
                            newest[metric] = ts;
                        } else {
                            var prev = newest[metric];
                            if (prev instanceof Lang.Number && ts > prev) {
                                newest[metric] = ts;
                            }
                        }
                    }
                }
            }

            // Doháněcí vlna (nových víc než strop) ⇒ znovu zepředu, nejstarší.
            // ⭐ `lim` už zahrnuje i paměťovou mez (výš); zahozené jdou do
            // `q_dropped` a kurzor se za ně posune ⇒ smyčka nevznikne.
            if (q.size() > lim) { q = _cut(q, q.size() - lim); }
            Application.Storage.setValue(STAGE_KEY, q.size());
            _save(q);

            // ⭐ AŽ PO ÚSPĚŠNÉM `_save`. Kdyby zápis do Storage selhal (plná
            // paměť) a kurzor se posunul přesto, ty vzorky by nebyly ani ve
            // frontě, ani by se už nikdy nepřečetly — tichá ztráta.
            var nk = newest.keys();
            for (var k = 0; k < nk.size(); k += 1) {
                var m = nk[k];
                if (!(m instanceof Lang.String)) { continue; }
                var t = newest[m];
                if (t instanceof Lang.Number) {
                    GlucoBiteCursors.advanceLocal(m, t);
                }
            }
        } catch (e) {
            // ⚠️ 1.21.0: ⛔ BEZ POČÍTADLA (`q_enq_err` zrušeno).
            // Zápis do Storage je v pozadí paměť navíc a background service
            // právě na paměť padal (`CIQ_LOG.YML`, 8. 9. 2026).
            // ⭐ Kdo bude tuhle cestu ladit, ⛔ nepřidávej sem počítadlo —
            // vezmi `CIQ_LOG.YML` z hodinek. Je zadarmo a přesnější.
            //
            // ⚠️ Fronta nesmí shodit cyklus. Radši nezařadit, než spadnout.
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    //  Adaptivní velikost dávky
    // ═══════════════════════════════════════════════════════════════════════

    //! Kolik vzorků smí dnes odejít v jedné dávce.
    //!
    //! Hodnota se učí za běhu, protože skutečný limit velikosti requestu
    //! Garmin nedokumentuje a liší se podle modelu (viz `MAX_BATCH`).
    //! Nesmyslná uložená hodnota (poškozená Storage, starší verze widgetu)
    //! se ignoruje a spadne se na výchozích 40 — fail-safe, ne pád.
    function batchLimit() as Lang.Number {
        try {
            var v = Application.Storage.getValue(LIMIT_KEY);
            if (v instanceof Lang.Number && v >= MIN_BATCH && v <= MAX_BATCH) {
                return v;
            }
        } catch (e) {}
        return DEFAULT_BATCH;
    }

    //! Dávka se nevešla → na půl, nejmíň však `MIN_BATCH`.
    //!
    //! ⚠️ VOLAT JEN U CHYBY, KTERÁ ZNAMENÁ „MOC VELKÉ" — tedy **jen −102**.
    //! ⛔ 1.25.0 (nález #4): **`−101` UŽ NE.** `BLE_QUEUE_FULL` je plná fronta
    //! požadavků na telefonu, ⛔ ne velké tělo. Do 1.24.0 se po něm půlilo
    //! taky — tři `−101` za sebou tak srazily dávku 40 → 10 na podlahu a
    //! ventil odložil aktivity, ⛔ a to celé kvůli chybě, která s velikostí
    //! nesouvisí. Správná reakce na `−101` je počkat (`_handleError`).
    //! U výpadku spojení (−104) nebo chyby serveru by zmenšování bylo škodlivé:
    //! velikost s tím nemá co dělat a jen by se degradovala propustnost při
    //! každém odpojení telefonu.
    //!
    //! ⭐ 1.25.0: zmenšení už dosáhne i na blok aktivit — `batch_limit` je
    //! rozpočet CELÉ dávky (`ACT_WEIGHT`, `actBudget`). Stopa při dosažení
    //! podlahy zůstává: kdyby neprošla ani „1 aktivita + 4 vzorky", je
    //! příčina prokazatelně jinde než ve velikosti.
    function shrink() as Void {
        try {
            var cur = batchLimit();

            // Podlaha už byla dole a přesto to selhalo → příčina je JINDE.
            // Tichá porucha je v tomhle projektu zakázaná: zapiš stav i počet.
            if (cur <= MIN_BATCH) {
                Application.Storage.setValue(FLOOR_HIT_KEY, Time.now().value());
                // ⭐ REVIZE W128: sdílené `_bump` (méně kódu v pozadí, stejné chování).
                _bump(FLOOR_COUNT_KEY, 1);
                return;
            }

            var next = cur / 2;
            if (next < MIN_BATCH) { next = MIN_BATCH; }
            Application.Storage.setValue(LIMIT_KEY, next);
        } catch (e) {}
    }

    //! ⭐ 1.19.0: „Dávka je na podlaze a stejně to neprošlo?"
    //!
    //! Čte příznak `batch_floor_hit`, který nastavuje `shrink()`. Volá se
    //! z `GlucoBiteBackground` při skládání dávky — když je pravda, aktivity
    //! se do requestu ⛔ NEPŘILOŽÍ (viz nález #3 rozboru).
    //!
    //! ⚠️ Příznak ruší `grow()` po úspěšné dávce, takže tenhle stav ⛔ nikdy
    //! nezůstane viset: jakmile něco projde, aktivity se přikládají zas.
    function floorHit() as Lang.Boolean {
        try {
            return Application.Storage.getValue(FLOOR_HIT_KEY) != null;
        } catch (e) {
            return false;
        }
    }

    //! Dávka prošla → příště zkus o `GROW_STEP` víc, nejvýš `MAX_BATCH`.
    //!
    //! 📌 Roste se i po dávce, která limit nevyčerpala (fronta byla kratší).
    //! Je to vědomé zjednodušení: limit se projeví teprve tehdy, když je co
    //! posílat, a kdyby byl mezitím přestřelený, nejbližší −102 ho zase
    //! půlí. Konverguje to k pravdě zdola a nepotřebuje to další stav.
    function grow() as Void {
        try {
            // Pojistka hlídá STAV: dávka právě prošla, takže „narazili jsme
            // na podlahu" je neaktuální. Počítadlo `batch_floor_n` zůstává.
            Application.Storage.deleteValue(FLOOR_HIT_KEY);
            // ⭐ R-3: dávka prošla ⇒ jedno visící `-3` byl timeout, ne pád.
            Application.Storage.deleteValue(SEND_X_KEY);

            var cur = batchLimit();
            if (cur >= MAX_BATCH) { return; }
            var next = cur + GROW_STEP;
            if (next > MAX_BATCH) { next = MAX_BATCH; }
            Application.Storage.setValue(LIMIT_KEY, next);
        } catch (e) {}
    }

    //! Vezmi z fronty dávku k odeslání a slož ji do tvaru pro API.
    //!
    //! Vrací `{ "metrics" => { "heart_rate" => [[ts, val], ...] }, "count" => N }`
    //! nebo `null`, když není co posílat.
    //!
    //! ⭐ 1.25.0: `actCount` = kolik aktivit jede v témže requestu. Každá
    //! ukrojí `ACT_WEIGHT` vzorků z rozpočtu (nález #3, rozbor u `ACT_WEIGHT`).
    //! ⚠️ Volající bere aktivity PŘED vzorky (`actBudget` je nejvýš půlka),
    //! takže tady vždycky zbude aspoň něco; pojistka `< 1` je jen proti
    //! budoucí změně konstant, ⛔ ne běžná cesta.
    //!
    //! ⚠️ Fronta se TÍMTO NEMAŽE. Smaže se až `clearSent` po potvrzení.
    function snapshot(actCount as Lang.Number) as Lang.Dictionary or Null {
        try {
            var q = _load();
            if (q.size() == 0) { return null; }

            // ⚠️ NE `MAX_BATCH` (to je jen strop učení) — naučená hodnota.
            var limit = batchLimit() - actCount * ACT_WEIGHT;
            if (limit < 1) { limit = 1; }
            var take = q.size() < limit ? q.size() : limit;
            var metrics = {};
            for (var i = 0; i < take; i += 1) {
                var item = q[i];
                var metric = item[0];
                if (!metrics.hasKey(metric)) {
                    metrics[metric] = [];
                }
                metrics[metric].add([item[1], item[2]]);
            }
            return { "metrics" => metrics, "count" => take };
        } catch (e) {
            return null;
        }
    }

    //! Zahoď prvních `count` vzorků — VOLAT AŽ PO POTVRZENÍ SERVEREM.
    //!
    //! Počet, ne obsah: fronta je FIFO a `snapshot` bere vždy od začátku,
    //! takže se mezitím nemůže rozejít. Kdyby mezitím něco přibylo na konec,
    //! zůstane to ve frontě pro příští dávku.
    function clearSent(count as Lang.Number) as Void {
        try {
            if (count == null || count <= 0) { return; }
            var q = _load();
            if (count >= q.size()) {
                Application.Storage.deleteValue(KEY);
                return;
            }
            // ⭐ 1.28.0: `slice` místo ruční smyčky — kopíruje se jen vnější
            // pole odkazů (položky se nesdvojují), a je to méně kódu v pozadí.
            // ⚠️ Pád tady (callback dávky) chytá razítko `STAGE_SEND`.
            _save(q.slice(count, q.size()));
        } catch (e) {}
    }

    // ═══ ⭐⭐⭐ 1.28.0 — STROP FRONTY A NÁPRAVA PO PÁDU ══════════════════════

    //! Efektivní strop fronty: menší z `MAX_SAMPLES` a naučeného `CAP_KEY`.
    //! ⭐ Čte ho i stránka 6/19 (`Fronta 117/150`).
    //! ⭐ 1.28.1: bez vlastního `try` — oba volající ho mají (`enqueue` celý
    //! v `try`, 6/19 `try { qCap = GlucoBiteQueue.cap(); }`). Zmizela tím i
    //! `var c = null` (revize W128: nejistá typová inference).
    function cap() as Lang.Number {
        var c = Application.Storage.getValue(CAP_KEY);
        if (c instanceof Lang.Number && c >= MIN_CAP && c < MAX_SAMPLES) { return c; }
        return MAX_SAMPLES;
    }

    //! ⭐ Volá `GlucoBiteBackground.onTemporalEvent` PŘED sběrem.
    //! Visí razítko ⇒ minulý cyklus umřel ⇒ `bg_oom_n` + čas a náprava podle fáze.
    //! Vrací: 0 = nic, 1 = ⛔ v tomhle cyklu nesbírat vůbec (ať projde
    //! `/current` a dávka), 2 = ⛔ nesbírat aktivity.
    //! ⚠️ Nesebrané vzorky se ⛔ neztrácí — lokální kurzor se neposunul,
    //! přečtou se příští cyklus.
    //! ⭐ 1.28.1 (zeštíhlení, chování beze změny): 7 vnitřních `try` → 2.
    //! Volající (`onTemporalEvent`) má `try { crash = crashCheck(now); }` ⇒
    //! výjimka ze Storage = 0 (normální cyklus) a razítko smaže `_unstage`
    //! na konci cyklu. Razítko se maže HNED po přečtení (dřív v každé větvi
    //! zvlášť) — `recover` si pro svoje načtení zapíše vlastní `STAGE_FIX`.
    //! `try` zůstává jen tam, kde by výjimka změnila výsledek: čas pádu
    //! (ať náprava proběhne i při plné Storage) a `recover` (revize W128 R-2:
    //! i po výjimce v nápravě se v tomhle cyklu nesbírá ⇒ `return 1`).
    function crashCheck(now as Lang.Number) as Lang.Number {
        var st = Application.Storage.getValue(STAGE_KEY);
        if (!(st instanceof Lang.Number)) { return 0; }
        var s = st as Lang.Number;
        Application.Storage.deleteValue(STAGE_KEY);
        // ⭐ Revize R-3 (30. 9.): razítko odeslání nechá viset i systémový
        // limit ~30 s na běh pozadí při pomalé síti — ⛔ to není pád na paměť.
        // Jedno visící `-3` se proto jen poznamená (`SEND_X_KEY`); za pád se
        // počítá (a dávka zmenší) až DRUHÉ po sobě. Poznámku maže `grow()`
        // po úspěšné dávce.
        if (s == STAGE_SEND && Application.Storage.getValue(SEND_X_KEY) == null) {
            Application.Storage.setValue(SEND_X_KEY, 1);
            return 0;
        }
        _bump(OOM_N_KEY, 1);
        try { Application.Storage.setValue(OOM_AT_KEY, now); } catch (e) {}
        if (s == STAGE_ACT) { return 2; }
        if (s == STAGE_SEND) {
            // Druhé visící `-3` po sobě = pád ⇒ menší dávka (menší tělo i odpověď).
            Application.Storage.deleteValue(SEND_X_KEY);
            shrink();
            return 0;
        }
        try { recover(s); } catch (e) {}
        return 1;
    }

    //! Náprava po pádu při ukládání fronty o `stage` položkách:
    //! nauč strop 2/3 (podlaha `MIN_CAP`) a frontu ořízni na polovinu nového
    //! stropu (nejstarší, do `q_dropped`). ⛔ Když spadla i sama náprava
    //! (visí `STAGE_FIX`) nebo už NAČTENÍ fronty (`STAGE_LOAD`), fronta se
    //! smaže CELÁ přes `deleteValue` — to paměť nepotřebuje — a započte se
    //! do `q_wiped`. (Kolik vzorků v ní bylo, ⛔ nevíme — zjistit to = načíst.)
    function recover(stage as Lang.Number) as Void {
        if (stage == STAGE_FIX || stage == STAGE_LOAD) {
            Application.Storage.deleteValue(KEY);
            _bump(WIPE_KEY, 1);
        } else {
            var c = stage * 2 / 3;
            if (c < MIN_CAP) { c = MIN_CAP; }
            Application.Storage.setValue(CAP_KEY, c);
            Application.Storage.setValue(STAGE_KEY, STAGE_FIX);
            var q = _load();
            c = c / 2;
            if (q.size() > c) { _save(_cut(q, q.size() - c)); }
            // ⭐ 1.28.1: `STAGE_FIX` se maže jen tady — v druhé větvi razítko
            // už smazal `crashCheck` hned po přečtení.
            Application.Storage.deleteValue(STAGE_KEY);
        }
    }


    // ⭐ `pending()` a `clear()` se 2026-09-08 přestěhovaly DOSLOVA do
    // `GlucoBiteInfoFg.queuePending()` / `.clearQueue()`: volá je jen otevřený
    // widget (diagnostika, odpárování, potvrzení účtu), ⛔ nikdy pozadí.
    // Komentář o `batch_limit` (⛔ nemaže se, je to vlastnost hodinek) šel s nimi.

    // ── vnitřní ────────────────────────────────────────────────────────────

    function _load() as Lang.Array {
        var v = Application.Storage.getValue(KEY);
        if (v instanceof Lang.Array) { return v; }
        return [];
    }

    function _save(q as Lang.Array) as Void {
        Application.Storage.setValue(KEY, q);
    }

    //! ⭐ 1.28.0: volná paměť haldy, `-1` = nejde zjistit (⇒ jen pevný strop).
    function _free() as Lang.Number {
        try { return System.getSystemStats().freeMemory; } catch (e) { return -1; }
    }

    function _bump(key as Lang.String, by as Lang.Number) as Void {
        try {
            var v = Application.Storage.getValue(key);
            Application.Storage.setValue(key, (v instanceof Lang.Number) ? v + by : by);
        } catch (e) {}
    }

    //! Zahoď `drop` NEJSTARŠÍCH (zepředu). ⭐ 1.28.0: dřív `_trim` (ořez na
    //! pevný strop PO přidání, ruční kopie pole); teď ořez PŘED přidáním
    //! (`enqueue`) i po pádu (`recover`), přes `slice`.
    //!
    //! ⛔⛔ VAROVÁNÍ PRO TOHO, KDO TU BUDE PŘÍŠTĚ SAHAT (2026-08-27) ⛔⛔
    //! Od zavedení lokálního kurzoru (`GlucoBiteCursors.advanceLocal`) je
    //! tohle **JEDINÉ místo, kde se data ztrácejí nenávratně**. Lokální kurzor
    //! je v okamžiku ořezu už posunutý ZA zahozené vzorky, takže je `collect`
    //! nikdy znovu nepřečte. Ve frontě nejsou, v historii se pro nás „už staly".
    //! Pryč.
    //!
    //! Je to VĚDOMÝ KOMPROMIS: přeplněné `Application.Storage` shodí background
    //! service a pak nepřijde vůbec nic. Radši ztratit hodinu starý tep než
    //! službu. **Ale musí to být vidět** — proto `q_dropped` níž. Když
    //! `q_dropped` roste, NEJSOU to „chybějící data ze senzorů", je to tenhle
    //! ořez. Kdo by ten zápis odstranil, udělá z toho tichou ztrátu.
    function _cut(q as Lang.Array, drop as Lang.Number) as Lang.Array {
        // Stopa pro diagnostiku — ať je poznat, že se data zahazovala,
        // a nevypadá to jako by senzory prostě neměřily.
        _bump("q_dropped", drop);
        return q.slice(drop, q.size());
    }
}
