import Toybox.Application;
import Toybox.Lang;
// ⭐ 1.28.1: `Time.now()` v `pairStatus()` (přestěhováno z `GlucoBitePairing`).
import Toybox.Time;

//! Aktuální glykémie a IOB — ČTENÍ a FORMÁTOVÁNÍ pro displej (1.23.0, 2026-09-08).
//!
//! ═══ 🔴⭐⭐ PROČ TENHLE MODUL EXISTUJE — PAMĚŤOVÁ DIETA POZADÍ ═══════════════
//!
//! 🔴 CO SE OPRAVUJE. Background service padal **každých 5 minut** na
//! `Out Of Memory` (`CIQ_LOG.YML` z Venu Sq 2, 8. 9. 2026), nakonec už při
//! samotném zavádění procesu. Background má **32 kB** a nahrává se do něj
//! `AppBase` + **všechno** s anotací `(:background)`. `GlucoBiteCurrent` byl
//! `(:background)` celý — 68 funkcí — a pozadí z nich volalo **16**. Zbylých
//! ~50 (snapshot, formátování, čtení měřidel, stav glance…) leželo v 32 kB
//! rozpočtu jen proto, že sdílely soubor se `store()`.
//!
//! ⭐ ŘEŠENÍ: rozdělit podle toho, KDO to volá, ⛔ ne podle toho, čeho se to
//! týká. Tady je všechno, co volá **jen UI** (glance karta, otevřený widget,
//! diagnostika). Zůstává to jedna datová vrstva — jen ve dvou souborech.
//!
//! ⭐⭐ ANOTACE `(:glance)` — ⛔ NESMAZAT, ⛔ NEZAMĚNIT ZA `(:background)`.
//!   * `(:glance)` ⇒ modul je v glance rozsahu i v plné aplikaci, ⛔ ale ⛔ NE
//!     v pozadí. Glance ho POTŘEBUJE (`snapshot`, `iobLine`, `fmtGlucose`,
//!     `noteGlanceDrawn`, prahy) — bez anotace by karta spadla na
//!     „Symbol Not Found" a systém by kreslil jen ikonu (přesně vada W22).
//!   * `(:background)` by vrátilo celý modul do 32 kB pozadí a s ním i pád,
//!     kvůli kterému vznikl.
//!
//! ⛔⛔ HRANICE, KTERÁ SE NESMÍ POSUNOUT:
//!   * ⛔ Odsud se ⛔ NIKDY nevolá nic z `GlucoBiteBackground`, `GlucoBiteQueue`,
//!     `GlucoBiteSamples`, `GlucoBiteActivities`, `GlucoBiteCursors` — nemá
//!     to důvod (čte se jen Storage) a hlídá se to jen očima.
//!   * ⛔ `(:background)` kód (`GlucoBiteBackground`, `GlucoBitePairing`,
//!     `GlucoBiteWidgetApp`…) ⛔ NIKDY nevolá `GlucoBiteInfo.*`. V pozadí ten
//!     symbol ⛔ neexistuje → runtime pád, ⛔ NE chyba překladu — překladač to
//!     ⛔ neohlídá. Kdo z pozadí potřebuje něco odsud, ať to PŘESUNE do
//!     `GlucoBiteCurrent`, ⛔ ne ať přidá volání.
//!   * Zápis do `cg_*` (`store`, `reset`, měřidla) zůstal v `GlucoBiteCurrent`.
//!     Tenhle modul zapisuje jen STAV GLANCE (`cg_gl*`, `cg_gf*`) — vlastnost
//!     widgetu, kterou nikdo jiný nepíše.
//!
//! ⭐ Klíče `cg_*` vlastní `GlucoBiteCurrent` (jediný registr, viz tam) —
//! tady se čtou jako `GlucoBiteCurrent.K_…`. Výjimkou jsou `K_GLANCE_AT` /
//! `K_GLANCE_OK`, které nikdo jiný nečte ani nepíše, a proto bydlí tady.
//!
//! ⭐ STÁŘÍ SE POČÍTÁ ZNOVU PŘI KAŽDÉM VYKRESLENÍ (viz `snapshot()`), a od
//! 1.17.0 totéž platí pro IOB — pravidla i důvody jsou u jednotlivých funkcí,
//! přenesené doslovně; hlavička `GlucoBiteCurrent` je k tomu vysvětluje.
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md` a `docs/NAVRH-UI-WIDGET-V2.md`.
//!
//! ═══ ⭐ DRUHÉ KOLO DIETY (2026-09-08, po 1.23.0) ═══
//! Glance byla i po rozdělení na 97,7 % rozpočtu. Co z tohohle modulu volá
//! JEN otevřený widget (měřidla pro stránku „Baterie", `stats`, `series`,
//! `fmtAgo`, `lastErrorAny/At`, `lastBackgroundFetch`, stav glance pro
//! diagnostiku), se přestěhovalo DOSLOVA do neanotovaného `GlucoBiteInfoFg`.
//! ⛔ Tady zůstává jen to, co glance karta opravdu volá. Kdo přidává funkci,
//! kterou glance nepotřebuje, ať ji dá do `GlucoBiteInfoFg`.
(:glance)
module GlucoBiteInfo {

    //! ⭐ POJISTKA: kdy naposledy KRESLILA GLANCE (čas hodinek) a jestli
    //! kreslení dopadlo (`1`), nebo spadlo do náhradní karty (`0`).
    //! ⛔ Nemaže se při odpárování — viz `noteGlanceDrawn()` níž.
    const K_GLANCE_AT = "cg_glat";
    const K_GLANCE_OK = "cg_glok";

    //! Práh čerstvosti. ⚠️ ZÁMĚRNĚ 15 minut — shodně se serverem
    //! (`CURRENT_STALE_AFTER`) i s telefonem. Jedno číslo, jeden význam.
    const STALE_AFTER_S = 15 * 60;

    //! Nad tímhle stářím se číslo ÚPLNĚ SCHOVÁ. Hodinka stará glykémie už
    //! nevypovídá nic a na zápěstí svádí k tomu vzít ji vážně.
    const HIDE_AFTER_S = 60 * 60;

    // ═══ 🔴⭐⭐ IOB MÁ VLASTNÍ OCHRANU PROTI ZASTARÁNÍ (1.17.0, 2026-09-07) ════
    //
    // 🔴 CO SE OPRAVUJE. Do 1.16.0 `snapshot()` spočítalo stáří GLYKÉMIE
    // a podle něj ji ztlumilo (`fresh`) nebo úplně schovalo (`hide`) —
    // ⛔ ale IOB přidalo do výsledku VŽDYCKY, když ve storage leželo. Obě
    // obrazovky ho pak kreslily ⛔ normální bílou a ⛔ bez jediného slova
    // o stáří. Na fotce z Venu Sq 2 ze 7. 9. 2026 je vidět `IOB 0,0 j` bíle,
    // zatímco nad ním poctivě stojí `pred 6 min` u glykémie.
    //
    // ⛔⛔ PROČ TO JE HORŠÍ, NEŽ VYPADÁ. **Nula napsaná jistě je ta nejhorší
    // hodnota, která může zastarat** — čte se jako „nemáš v sobě inzulín".
    // A IOB je číslo, podle kterého se rozhoduje o dávce. Tři hodiny stará
    // nula po výpadku spojení říká pravý opak pravdy a ⛔ vypadá úplně stejně
    // jako čerstvá.
    //
    // ⭐⭐ ODKUD SE BERE STÁŘÍ VÝPOČTU IOB — a proč ⛔ NE ze serveru:
    //   * `iob_measured_ago_s` ze serveru je **stáří poslední DÁVKY inzulinu**,
    //     ⛔ ne stáří výpočtu (rozbor 7. 9., bod 1). Jako časovač je ⛔ nepoužitelné.
    //   * ⛔⛔ **Hodinky si úbytek IOB NESMÍ dopočítávat vlastní formulí.**
    //     To by byl výpočet dávkovacího čísla na zápěstí — přesně to, co je
    //     v tomhle projektu zakázané (`GlucoBiteDoplnkovaAppka`: kalkulačka je
    //     serverová, hodinky jsou displej).
    //   * ⭐ Zbývá jediný poctivý údaj: **kdy dorazila poslední úspěšná odpověď,
    //     která IOB obsahovala** = `K_FETCHED`. Že to sedí, zaručuje atomický
    //     zápis v `_store200` (bod B) a to, že 204 `K_IOB` MAŽE: `cg_iob`
    //     ⛔ nikdy nepřežije odpověď, ve které IOB nebylo.
    //
    // ⚠️ Prahy jsou ZÁMĚRNĚ shodné s glykémií (jedno číslo, jeden význam).
    // Vlastní konstanty tu jsou proto, aby se daly rozejít bez hledání, ⛔ ne
    // proto, že by se dnes lišily.
    //! Nad tímhle stářím se IOB kreslí VÝSTRAŽNĚ a se stářím vedle sebe.
    const IOB_STALE_AFTER_S = STALE_AFTER_S;
    //! Nad tímhle stářím se ČÍSLO IOB ⛔ NEUKÁŽE VŮBEC — jen „IOB neaktualni".
    const IOB_HIDE_AFTER_S = HIDE_AFTER_S;

    // ── Čtení ────────────────────────────────────────────────────────────────

    //! Stav displeje k `now`. Vrací dictionary — viz `docs/NAVRH-UI-WIDGET-V2.md`.
    //!
    //! Klíče:
    //!   "state"   — "notoken" | "pairing" | "never" | "nodata" | "ok"
    //!   "glucose" — Float nebo null
    //!   "unit"    — String
    //!   "trend"   — String
    //!   "age"     — skutečné stáří hodnoty v sekundách, nebo ⛔ null = NEZNÁME
    //!   "fresh"   — Boolean, `age <= STALE_AFTER_S` a server neřekl `stale`
    //!   "hide"    — Boolean, `age > HIDE_AFTER_S` → číslo NEUKAZOVAT
    //!   "iob"     — Float nebo null
    //!   ⭐ "iobAge"   — stáří POSLEDNÍHO ÚSPĚŠNÉHO VÝPOČTU IOB (sekundy),
    //!                  ⛔ **ne** stáří poslední dávky inzulinu
    //!   ⭐ "iobFresh" — Boolean, `iobAge <= IOB_STALE_AFTER_S`
    //!   ⭐ "iobHide"  — Boolean → ⛔ číslo IOB NEUKAZOVAT VŮBEC
    //!   ⭐ "doseAge"  — stáří poslední DÁVKY inzulinu (server `iob_measured_ago_s`),
    //!                  ⛔ jen informativní; ⛔ NIKDY jako časovač zastarání IOB
    //!   "err"     — ⭐ AKTUÁLNÍ chybový kód nebo null (překonaná chyba = null)
    function snapshot(now as Lang.Number) as Lang.Dictionary {
        var out = {
            "state" => "never",
            "glucose" => null,
            "unit" => "mmol/L",
            "trend" => "unknown",
            "age" => null,
            "fresh" => false,
            "hide" => true,
            "iob" => null,
            "iobAge" => null,
            // ⛔⛔ VÝCHOZÍ STAV JE „NEUKAZOVAT". Kdo přidá cestu, která IOB
            // naplní a na tyhle dva klíče zapomene, dostane ⭐ pomlčku,
            // ⛔ ne mlčky zastaralé číslo.
            "iobFresh" => false,
            "iobHide" => true,
            "doseAge" => null,
            // ⛔ NE `_int(K_ERR)`: od 27. 8. 2026 se chyba po úspěchu nemaže,
            // takže syrový klíč obsahuje i dávno vyřešené kódy.
            "err" => lastError()
        };

        var unit = _str(GlucoBiteCurrent.K_UNIT);
        if (unit != null) { out["unit"] = unit; }

        // 1) Bez tokenu nemá cenu řešit nic dalšího.
        var token = null;
        try { token = Application.Storage.getValue("jwt_token"); } catch (e) {}
        if (!(token instanceof Lang.String) || token.equals("")) {
            out["state"] = "notoken";
            return out;
        }

        // 2) Token je, ale server ho odmítl → uživatel musí zasáhnout.
        var pairing = null;
        try { pairing = Application.Storage.getValue("needs_pairing"); } catch (e) {}
        if (pairing != null && pairing == true) {
            out["state"] = "pairing";
            return out;
        }

        var fetched = _int(GlucoBiteCurrent.K_FETCHED);
        if (fetched == null) {
            out["state"] = "never";
            return out;
        }

        var state = _str(GlucoBiteCurrent.K_STATE);
        if (state != null && state.equals("nodata")) {
            out["state"] = "nodata";
            return out;
        }

        var g = _float(GlucoBiteCurrent.K_GLUCOSE);
        if (g == null) {
            out["state"] = "nodata";
            return out;
        }

        out["state"] = "ok";
        out["glucose"] = g;

        var trend = _str(GlucoBiteCurrent.K_TREND);
        if (trend != null) { out["trend"] = trend; }

        // ⭐ Přepočet stáří — viz komentář v hlavičce modulu.
        var sinceFetch = now - fetched;
        if (sinceFetch < 0) { sinceFetch = 0; }   // přehozené hodiny hodinek

        var measAgo = _int(GlucoBiteCurrent.K_MEAS_AGO);
        if (measAgo == null) {
            // ⛔⛔ CHYBĚJÍCÍ STÁŘÍ MĚŘENÍ ⛔ NESMÍ ZNAMENAT „ČERSTVÉ" (1.17.0).
            // Do 1.16.0 se za něj dosazoval čas od stažení (`sinceFetch`),
            // což je u čerstvě staženého vzorku skoro nula — takže hodnota
            // neznámého stáří se kreslila ⛔ zeleně a se šipkou trendu.
            // ⭐ Nově: stáří ⛔ neznáme, tedy ⛔ není čerstvé. Číslo se pořád
            // ukáže (samo o sobě může být v pořádku), ale ⛔ bez šipky
            // a s poctivým „stari nezname" místo „pred 2 min".
            out["age"] = null;
            out["fresh"] = false;
            // Schovat se musí až tehdy, když je staré i samo STAŽENÍ.
            out["hide"] = sinceFetch > HIDE_AFTER_S;
        } else {
            var age = (measAgo as Lang.Number) + sinceFetch;
            out["age"] = age;
            out["fresh"] = age <= STALE_AFTER_S;
            out["hide"] = age > HIDE_AFTER_S;
        }

        // ⭐ SERVEROVÉ `stale` (1.17.0). ⛔ Smí čerstvost jen ODEBRAT.
        // ⚠️ Server ho spočítal ve své minulosti, takže „false" o ničem
        // nevypovídá — od té doby hodnota stárla dál. Ale „true" platí
        // navždycky: co bylo zastaralé tehdy, není čerstvé ani teď.
        // ⭐ Kontrakt v2.4: *„Když `stale = true`, hodinky NESMÍ ukázat číslo
        // jako aktuální."*
        var srvStale = _int(GlucoBiteCurrent.K_SRV_STALE);
        if (srvStale != null && (srvStale as Lang.Number) == 1) {
            out["fresh"] = false;
        }

        var iob = _float(GlucoBiteCurrent.K_IOB);
        if (iob != null) {
            // ⛔ IOB je INFORMATIVNÍ. Nic na hodinkách z něj nesmí počítat dávku.
            out["iob"] = iob;

            // ⭐⭐ STÁŘÍ VÝPOČTU IOB = ČAS OD POSLEDNÍ ÚSPĚŠNÉ ODPOVĚDI (1.17.0).
            // ⛔ ZÁMĚRNĚ se do něj ⛔ NEPŘIČÍTÁ `iob_measured_ago_s`: to je
            // stáří poslední DÁVKY, ⛔ ne výpočtu (viz `K_IOB_AGO`).
            // ⭐ Že `cg_iob` a `cg_at` patří k sobě, zaručuje `_store200`
            // (zapisuje čas AŽ po hodnotách) a 204 (maže `cg_iob`).
            out["iobAge"] = sinceFetch;
            out["iobFresh"] = sinceFetch <= IOB_STALE_AFTER_S;
            out["iobHide"] = sinceFetch > IOB_HIDE_AFTER_S;

            // ⛔ Jen informace „kdy si naposledy píchl". ⛔ Nic se podle ní
            // nerozhoduje a dnes ji ⛔ žádná obrazovka nekreslí — je tu proto,
            // aby si ji příště nikdo nespletl s `iobAge`.
            var doseAgo = _int(GlucoBiteCurrent.K_IOB_AGO);
            if (doseAgo != null) {
                out["doseAge"] = (doseAgo as Lang.Number) + sinceFetch;
            }
        }

        return out;
    }

    // ═══ ⭐⭐ JEDNO SDÍLENÉ PRAVIDLO ZOBRAZENÍ IOB (bod A, 1.17.0) ═══════════
    //
    // ⛔⛔ TOHLE JE JEDINÉ MÍSTO, KDE SE ROZHODUJE, JAK SE IOB NAPÍŠE.
    // Kreslí ho DVĚ obrazovky (`GlucoBiteWidgetView._drawGlucose` a
    // `GlucoBiteGlanceView`) a do 1.16.0 měla každá vlastní jednořádkovou
    // logiku — obě shodně špatnou (bílá barva, žádné stáří). ⛔ Kdo přidá
    // třetí obrazovku, ať zavolá tuhle funkci; ⛔ ať si nepíše vlastní.
    //
    // ⚠️ Vrací `[text, level]`, ⛔ ne barvu: barvy vlastní `GlucoBiteDraw`
    // a tenhle modul se do glance nahrává i bez něj. Převod dělá
    // `GlucoBiteDraw.levelColor()`.
    //   level 0 = normální · 1 = chybí (šedě) · 2 = zastaralé · 3 = neplatné
    //
    //! `withAge = true` → k textu se přilepí stáří. ⚠️ Glance posílá `false`:
    //! delší text by tam přerostl měřenou šířku a IOB by z karty ⛔ zmizelo
    //! celé (`showIob` ustupuje glykémii). ⭐ Pravidlo i prahy jsou ale
    //! pro obě obrazovky TÁŽ — liší se jen délka textu.
    function iobLine(snap as Lang.Dictionary, withAge as Lang.Boolean)
            as Lang.Array {
        var value = _toFloat(snap["iob"]);
        if (value == null) { return ["IOB --", 1]; }

        var age = null;
        var rawAge = snap["iobAge"];
        if (rawAge instanceof Lang.Number) { age = rawAge as Lang.Number; }

        // ⛔⛔ SKRYTÍ ČÍSLA. Nula (ani jakékoli jiné číslo) stará přes hodinu
        // netvrdí nic o inzulinu v těle — a `IOB 0,0 j` se čte jako
        // „nemáš v sobě nic". ⭐ Pomlčka je bezpečnější než staré číslo.
        // ⚠️ Chybějící příznak (`null`) se bere jako „skrýt": ⛔ neznalost
        // ⛔ nesmí vyjít jako čerstvost.
        var hide = snap["iobHide"];
        if (hide == null || hide == true) {
            if (withAge) { return ["IOB neaktualni " + fmtAgoShort(age), 3]; }
            return ["IOB ?", 3];
        }

        var text = "IOB " + fmt1(value as Lang.Float) + " j";
        var fresh = snap["iobFresh"];
        if (fresh != null && fresh == true) { return [text, 0]; }

        // Mezistav: číslo se ukáže, ale ⭐ výstražně a se stářím vedle sebe.
        if (withAge) { return [text + " " + fmtAgoShort(age), 2]; }
        return [text, 2];
    }

    //! ⌚ 1.18.0: „Víme JISTĚ, že IOB je nula?" — ⛔ NE „nemáme IOB".
    //!
    //! ⭐ PROČ TAHLE FUNKCE EXISTUJE
    //! Majitel si vyžádal, aby se `IOB 0,0 j` na **glance
    //! kartě** nekreslilo: *„když je nad nula → zobrazit; když je nula →
    //! neukazovat."* Nula tam nenese informaci a bere místo.
    //!
    //! ⛔⛔ ALE „NULA" A „NEVÍM" SE ⛔ NESMÍ SLOUČIT.
    //! Tahle funkce vrací `true` ⛔ **jen** když server IOB poslal, hodnota je
    //! použitelná (⛔ ne zastaralá) a je nulová. Zastaralé (`IOB ?`) ani
    //! chybějící (`IOB --`) IOB ⛔ **`true` nevrací** — jinak by z glance
    //! zmizelo varování, kvůli kterému 1.17.0 vznikla, a prázdné místo by
    //! se četlo jako „nemáš v sobě inzulín".
    //!
    //! ⚠️ PRÁH 0,05, ⛔ NE `== 0.0`. Dva důvody, oba věcné:
    //!   1. rovnost dvou `Float` je vždycky ošidná,
    //!   2. ⭐ na displeji se IOB kreslí na **jedno desetinné místo**
    //!      (`fmt1`), takže cokoli pod 0,05 se stejně vykreslí jako `0,0`.
    //!      ⇒ Skrývá se přesně to, co by se ukázalo jako nula. ⛔ Nic víc.
    //!
    //! ⛔ Na stránce 1/19 se ⛔ NEPOUŽÍVÁ. Tam `IOB 0,0 j` zůstává vždycky —
    //! výslovné rozhodnutí majitele: „server IOB spočítal a vyšla nula" je
    //! jiná informace než „nevím", a v otevřeném widgetu je na ni místo.
    function iobIsConfirmedZero(snap as Lang.Dictionary) as Lang.Boolean {
        var value = _toFloat(snap["iob"]);
        if (value == null) { return false; }
        // Stejná podmínka jako v `iobLine`: chybějící příznak = „skrýt",
        // tedy ⛔ neznáme čerstvost ⇒ ⛔ nemůžeme tvrdit, že je to nula.
        var hide = snap["iobHide"];
        if (hide == null || hide == true) { return false; }
        // ⛔⛔ A NULA SE POTVRZUJE JEN ČERSTVÁ (audit INT05, V4-I, 2026-09-26).
        // Do 1.26.0 tu kontrola končila u `iobHide` (> 60 min), takže nula
        // stará 15–60 min z karty ZMIZELA — a prázdné místo se čte jako
        // „nemáš v sobě inzulín", i když je to jen „před 40 min to byla nula".
        // ⭐ Nad `IOB_STALE_AFTER_S` se tedy nula ⛔ neskrývá a `iobLine` ji
        // nakreslí výstražně (level 2) — neznámo ≠ 0.
        // ⚠️ Chybějící příznak (`null`) = ⛔ neznáme čerstvost ⇒ `false`.
        // ⚠️ Jednořádkový `if` ZÁMĚRNĚ: test
        // `backend/tests/test_widget_v4i_2026_09_2x.py` tuhle funkci
        // překládá do Pythonu a víceřádkovým blokům ⛔ nerozumí (spadne nahlas).
        var fresh = snap["iobFresh"];
        if (fresh == null || fresh != true) { return false; }
        return (value as Lang.Float) < 0.05;
    }


    //! Kdy naposledy dorazila odpověď z `/current` (čas hodinek), nebo `null`.
    function lastFetch() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_FETCHED);
    }


    // ── ⭐⭐ POJISTKA: „kreslí glance vůbec?" ─────────────────────────────────
    //
    // PROČ TO TU JE (27. 8. 2026). Glance přestala ve verzi 1.3.0 kreslit —
    // spadla na paměťový limit vlastního procesu a systém místo ní ukázal
    // výchozí kartu, tedy **jen ikonu a jméno aplikace**. To vypadá úplně
    // stejně jako „tahle aplikace glance nemá", takže se týden nikdo nedozvěděl,
    // že je něco rozbité. Uvnitř glance to nešlo chytit ani `try/catch` — pád
    // na paměť zabije celý proces dřív, než se kód rozběhne.
    //
    // ⭐ Pojistka proto hlídá STAV („kreslila glance?"), ne příznak selhání
    // (pravidlo z KB). Glance si při každém vykreslení zapíše čas, otevřený
    // widget ho ukáže na stránce 9/9. „Glance: NIKDY" je jediný způsob, jak se
    // o téhle vadě z hodinek dozvědět.
    //
    // ⚠️ Klíč ZÁMĚRNĚ nemaže `GlucoBiteInfoFg.resetCurrent()` (odpárování). Je to
    // údaj o zdraví widgetu, ne uživatelská data — a po odpárování je potřeba
    // stejně. Proto taky bydlí tady, ⛔ ne v registru klíčů `cg_*` v
    // `GlucoBiteCurrent`: nikdo jiný ho nečte ani nepíše.

    //! Nejkratší rozestup dvou zápisů. ⚠️ Glance se překresluje často a zápis
    //! do `Storage` je zápis do flash; pět minut stačí (background cyklus jede
    //! taky po pěti) a opotřebení je zanedbatelné.
    const GLANCE_NOTE_MIN_S = 5 * 60;

    //! Glance právě vykreslila. Volá se z `GlucoBiteGlanceView.onUpdate`.
    //! `ok = false` znamená, že kreslení vyhodilo výjimku a karta ukázala
    //! náhradní text — glance proces tedy BĚŽÍ, ale něco uvnitř je rozbité.
    //! ⛔ Nesmí nic vyhodit — je to poslední věc, kterou glance dělá.
    function noteGlanceDrawn(now as Lang.Number, ok as Lang.Boolean) as Void {
        try {
            var flag = ok ? 1 : 0;
            var write = false;

            // ⚠️ Změna výsledku se zapisuje HNED, i uprostřed brzdicího okna.
            // Přechod „kreslí ↔ nekreslí" je přesně ta informace, kvůli které
            // tenhle záznam existuje; odložit ho o pět minut nemá smysl.
            var oldFlag = _int(K_GLANCE_OK);
            if (oldFlag == null || oldFlag != flag) { write = true; }

            var last = _int(K_GLANCE_AT);
            if (last == null) {
                write = true;
            } else {
                var since = now - last;
                // `since < 0` = přehozené hodiny hodinek → zapsat znovu.
                if (since < 0 || since >= GLANCE_NOTE_MIN_S) { write = true; }
            }

            if (!write) { return; }
            Application.Storage.setValue(K_GLANCE_AT, now);
            Application.Storage.setValue(K_GLANCE_OK, flag);
        } catch (e) {}
    }


    //! Glance právě POSÍLÁ `/current`. ⚠️ Volat TĚSNĚ PŘED `makeWebRequest` —
    //! razítko je zároveň brzda (throttle), takže se musí zapsat i tehdy, když
    //! request vzápětí selže. Jinak by se pokus opakoval při každém vykreslení.
    function noteGlanceFetchTry(now as Lang.Number) as Void {
        try {
            Application.Storage.setValue(GlucoBiteCurrent.K_GFETCH_AT, now);
            Application.Storage.setValue(GlucoBiteCurrent.K_GFETCH_RC, 0);
        } catch (e) {}
    }

    //! Odpověď na glance request dorazila (jakákoli, i chybová).
    function noteGlanceFetchResult(code as Lang.Number) as Void {
        try {
            Application.Storage.setValue(GlucoBiteCurrent.K_GFETCH_RC, code);
        } catch (e) {}
    }

    //! Kdy glance naposledy ZKUSILA stáhnout data, nebo `null` = nikdy.
    function lastGlanceFetch() as Lang.Number or Null {
        return _int(GlucoBiteCurrent.K_GFETCH_AT);
    }


    // ═══ 🔴 CHYBA STAHOVÁNÍ JE STAV, NE ZÁZNAM V KRONICE (2026-08-27) ═══════
    //
    // Do téhle chvíle se `cg_err` při úspěchu MAZALO, takže „aktuální chyba"
    // seděla — ale zároveň se tím ztratila informace „bylo to před chvílí".
    // Nově se drží obojí a rozhoduje POROVNÁNÍ RAZÍTEK:
    //
    //   `cg_errat` (kdy selhalo) vs. `cg_at` (kdy naposledy uspělo)
    //
    // ⛔ `lastError()` proto vrací kód **jen když je chyba aktuální**. Čtou ho
    // dvě místa (patička stránky 1/9 a stránka „Chyby") a obě se ptají na
    // současný stav — kdyby vracel i překonanou chybu, hlásily by hodinky
    // „Neni BLE spojeni" nad čerstvě staženou glykémií.
    //
    // ⚠️ Chyba BEZ razítka (zbytek po starší verzi widgetu) se považuje za
    // NEAKTUÁLNÍ. Stejné pravidlo jako u `pair_msgat` v `GlucoBitePairing
    // .status()`: chybějící razítko ⛔ nesmí znamenat „platí navěky".

    //! Je poslední chyba `/current` pořád aktuální?
    function _errCurrent() as Lang.Boolean {
        var err = _int(GlucoBiteCurrent.K_ERR);
        if (err == null) { return false; }
        var at = _int(GlucoBiteCurrent.K_ERR_AT);
        if (at == null) { return false; }
        var ok = _int(GlucoBiteCurrent.K_FETCHED);
        if (ok == null) { return true; }   // úspěšně se nestáhlo nikdy
        // ⚠️ Lokální NE-NULL kopie: typový kontroler SDK si `Number or Null`
        // po `== null` návratu nemusí zúžit (v projektu ověřená past).
        var atN = at as Lang.Number;
        var okN = ok as Lang.Number;
        return atN > okN;
    }

    //! Aktuální chyba stahování, nebo `null`. ⛔ Překonaná chyba = `null`.
    function lastError() as Lang.Number or Null {
        if (!_errCurrent()) { return null; }
        return _int(GlucoBiteCurrent.K_ERR);
    }


    // ── Prahy ────────────────────────────────────────────────────────────────

    //! ⚠️ Prahy se BEROU ZE SERVERU. Když je (zatím) neposílá, použije se
    //! výchozí konsenzuální hodnota ve SPRÁVNÉ JEDNOTCE — porovnávat 3.9 proti
    //! hodnotě v mg/dL by obarvilo úplně všechno červeně.
    function lowThreshold(unit as Lang.String) as Lang.Float {
        var v = _float(GlucoBiteCurrent.K_LOW);
        if (v != null) { return v; }
        return _isMgdl(unit) ? 70.0 : 3.9;
    }

    function highThreshold(unit as Lang.String) as Lang.Float {
        var v = _float(GlucoBiteCurrent.K_HIGH);
        if (v != null) { return v; }
        return _isMgdl(unit) ? 180.0 : 10.0;
    }

    function _isMgdl(unit as Lang.String or Null) as Lang.Boolean {
        return unit != null && unit.equals("mg/dL");
    }

    // ── Formátování ──────────────────────────────────────────────────────────

    //! Glykémie k zobrazení. mg/dL bez desetinné části, mmol/L na jedno místo
    //! a s ČESKOU DESETINNOU ČÁRKOU.
    function fmtGlucose(value as Lang.Float or Null, unit as Lang.String or Null)
            as Lang.String {
        if (value == null) { return "--"; }
        if (_isMgdl(unit)) {
            return value.toNumber().toString();
        }
        return fmt1(value);
    }

    //! Jedno desetinné místo s čárkou: 6.4 → „6,4".
    function fmt1(value as Lang.Float) as Lang.String {
        var s = value.format("%.1f");
        var dot = s.find(".");
        if (dot != null) {
            var head = s.substring(0, dot);
            var tail = s.substring(dot + 1, s.length());
            if (head != null && tail != null) {
                return head + "," + tail;
            }
        }
        return s;
    }


    //! Krátká varianta pro glance, kde je málo místa: „4 min", „2 h".
    function fmtAgoShort(seconds as Lang.Number or Null) as Lang.String {
        if (seconds == null) { return "?"; }
        if (seconds < 60) { return "ted"; }
        if (seconds < 3600) { return (seconds / 60) + " min"; }
        var h = seconds / 3600;
        if (h < 48) { return h + " h"; }
        return (h / 24) + " dny";
    }

    // ═══ ⭐ 1.28.1: STAV PÁROVÁNÍ PRO UI (přestěhováno z `GlucoBitePairing`) ═══
    //
    // 🔴 PROČ TADY. `GlucoBitePairing` je `(:background)` a `status()` +
    // `pendingHint()` v něm stály ~330 B kódu 32 kB pozadí — přitom je volá
    // JEN glance karta (`GlucoBiteGlanceView._drawPairing`), otevřený widget
    // a diagnostika. 1.28.0 pozadí přetekla (hlavička `.prg` 32 333 B), proto
    // se stěhují sem (vzor 1.24.0). Glance je potřebuje ⇒ `(:glance)`, ⛔ ne `Fg`.
    // ⭐ Tělo přeneseno DOSLOVA (jen konstanty a pomůcky plným jménem
    // `GlucoBitePairing.…` — stejně jako to dělá `GlucoBitePairingFg`), bez
    // klíče `"hasCode"` (App Settings, stará cesta smazaná v 1.28.1).
    // ⚠️ Pozadí tyhle dvě funkce ⛔ NESMÍ volat (v pozadí `GlucoBiteInfo`
    // neexistuje) — a nevolá: pozadí potřebuje jen `isBusy`/`shouldPair`/`tryPair`.

    //! Co má UI ukázat. Klíče:
    //!   "hint"    — „j***@example.org" nebo null (s kým je spárováno)
    //!   "at"      — kdy se spárovalo (unix) nebo null
    //!   "msg"     — důvod / průběh, nebo null (starší než `MSG_TTL_S` = null)
    //!   "busy"    — běží něco, co má UI ukázat jako „Paruji…"
    //!               ⛔ ZÁMĚRNĚ **false** u tichého `/pair-poll` — jinak by kód
    //!               na displeji problikával každých 10 s. Zámek proti souběhu
    //!               je jiná otázka a odpovídá na ni `isBusy()`.
    //!   "pairing" — ⭐ párování běží
    //!   "pending" — ⭐⭐ dorazil token a ČEKÁ NA POTVRZENÍ na hodinkách
    //!   "pendHint"— s kým se chce spárovat („l***@…"), nebo `null`
    //!               ⛔ `null` NENÍ „nevadí": UI to musí ukázat jako varování,
    //!               je to jediná informace, podle které se pozná cizí účet.
    //!
    //! ⛔ Samotný kód se sem ZÁMĚRNĚ nedává — view si ho čte přímo ze
    //! `Storage["pair_code"]`, ať existuje jen jedno místo pravdy.
    function pairStatus() as Lang.Dictionary {
        var now = Time.now().value();
        var busy = GlucoBitePairing._num(GlucoBitePairing.K_BUSY);
        var busyNow = (busy != null) && ((now - busy) < GlucoBitePairing.BUSY_TIMEOUT_S);
        var kind = GlucoBitePairing._num(GlucoBitePairing.K_BUSY_KIND);
        // ⚠️ TICHÉ JSOU DVA DRUHY:
        //   * `/pair-poll` — jinak by kód na displeji problikával každých 10 s,
        //     přesně když si ho uživatel opisuje;
        //   * `/unpair` — uživatel právě dal „Odparovat" a widget mu ukazuje
        //     start nového párování; „Paruji hodinky…" by v tu chvíli tvrdilo
        //     pravý opak toho, co se děje.
        // ⚠️ Na zámek proti souběhu (`isBusy()`) to nemá vliv — ten drží
        //    u OBOU. Tohle je jen o tom, co se ukáže na displeji.
        var quiet = (kind != null) && ((kind == GlucoBitePairing.REQ_POLL)
            || (kind == GlucoBitePairing.REQ_UNPAIR));

        var msg = GlucoBitePairing._str(GlucoBitePairing.K_MSG);
        var msgAt = GlucoBitePairing._num(GlucoBitePairing.K_MSG_AT);
        // ⛔ CHYBĚJÍCÍ RAZÍTKO = PROŠLÉ, ne „věčné" (oprava 2026-08-27).
        // Podmínka `msgAt != null && …` znamenala, že záznam BEZ `pair_msgat`
        // (zbytek po starší verzi widgetu, která razítko neukládala) nevypršel
        // NIKDY — přesně ten stav „chybová hláška trčí na displeji tři dny",
        // proti kterému `MSG_TTL_S` vzniklo.
        if (msg != null) {
            if (msgAt == null) {
                msg = null;
            } else if ((now - (msgAt as Lang.Number)) > GlucoBitePairing.MSG_TTL_S) {
                // Stará hláška už nic nevysvětluje, jen mate.
                msg = null;
            }
        }
        return {
            "hint" => GlucoBitePairing._str(GlucoBitePairing.K_HINT),
            "at" => GlucoBitePairing._num(GlucoBitePairing.K_AT),
            "msg" => msg,
            "busy" => busyNow && !quiet,
            "pairing" => GlucoBitePairing.isPairing(),
            "pending" => GlucoBitePairing.hasPendingToken(),
            "pendHint" => pendingHint()
        };
    }

    //! S kým se to chce spárovat („l***@…"), nebo `null`.
    //! ⛔ `null` NENÍ „nevadí" — je to varování, které UI musí ukázat.
    function pendingHint() as Lang.String or Null {
        if (!GlucoBitePairing.hasPendingToken()) { return null; }
        return GlucoBitePairing._str(GlucoBitePairing.K_PEND_HINT);
    }

    // ── Vnitřní pomůcky ──────────────────────────────────────────────────────
    // ⚠️ ZÁMĚRNÁ KOPIE čtecích pomůcek z `GlucoBiteCurrent` (`_int`, `_float`,
    // `_str`, `_toFloat`). Podtržítkové funkce jsou v tomhle projektu konvencí
    // „vnitřní" a ⛔ nikde se nevolají přes hranici modulu — a tenhle modul
    // nemá být důvod tu konvenci prolomit. Jsou to čtyři funkce po pěti řádcích;
    // v glance rozsahu se tím platí pár desítek bajtů, v pozadí ⛔ nic (tenhle
    // modul tam není). ⛔ Zápisové pomůcky (`_putIf`, `_putIfOk`, `_del`) se
    // ⛔ NEKOPÍRUJÍ — tenhle modul do `cg_*` klíčů ⛔ nezapisuje nic kromě
    // stavu glance, a to napřímo přes `Application.Storage`.
    // Všechno ze Storage může chybět (čerstvá instalace, nespárováno) i mít
    // jiný typ, než čekáme (starší verze widgetu). Proto všude typová kontrola.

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
        return _toFloat(v);
    }

    function _str(key as Lang.String) as Lang.String or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.String) { return v; }
        return null;
    }

    //! JSON dává čísla jako Number, Float i Double podle zápisu — sjednotit.
    function _toFloat(v) as Lang.Float or Null {
        if (v instanceof Lang.Float) { return v; }
        if (v instanceof Lang.Number) { return v.toFloat(); }
        if (v instanceof Lang.Double) { return v.toFloat(); }
        return null;
    }
}
