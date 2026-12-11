import Toybox.Application;
import Toybox.Complications;
import Toybox.Lang;
import Toybox.System;

//! ⭐⭐ COMPLICATION „GB IOB" PRO CIFERNÍKY (1.28.0, 30. 9. 2026).
//!
//! CO TO JE
//! --------
//! Poslední IOB ze serveru jako TEXT S HODINOVÝM ČASEM, např. `1,5 14:05`
//! (desetinná čárka, 24h). Ciferník, který umí CIQ complications (Face It,
//! editor ciferníku na fēnixu 8, případně CGM Connect — ❔ viz
//! `docs/tester1/VYZKUM-CIFERNIK.md`), si ji vybere podle popisku „GB IOB".
//!
//! ⛔⛔ PROČ ČAS A ⛔ NE HOLÉ ČÍSLO. Complication ⛔ nenese stáří a po výpadku
//! na ciferníku ZŮSTANE poslední hodnota. Stará nula IOB je nejhorší možná
//! hodnota (W41). Absolutní čas po výpadku ⛔ nelže — jen stárne a uživatel
//! to vidí proti hodinám. ⛔ Relativní „před 5 min" by zkamenělo a lhalo.
//!
//! ⚠️ ČAS = KDY DORAZILA ÚSPĚŠNÁ ODPOVĚĎ (`cg_at`), ⛔ NE „čas stažení minus
//! `iob_measured_ago_s`". To pole je stáří poslední DÁVKY inzulinu, ⛔ ne
//! výpočtu IOB (rozbor 7. 9., `GlucoBiteCurrent.K_IOB_AGO`) — server IOB
//! počítá v okamžiku odpovědi, takže platí právě teď.
//!
//! PRAVIDLA (⛔ neměnit samostatně):
//!   * publikuje se ⛔ JEN z pozadí a ⛔ jen po ÚSPĚŠNÉM uložení `/current`
//!     (i přiloženého k `/batch`). Důkaz úspěchu = `cg_at == now`
//!     (`GlucoBiteCurrent._store200`/204 ho posunou AŽ po hodnotách).
//!     ⛔ Z popředí/glance se volat NESMÍ (podle vývojářů publikace mimo
//!     pozadí padá na nezachytitelnou chybu) — proto to není ve sdíleném
//!     `GlucoBiteCurrent.store`.
//!   * neúspěch ⇒ ⛔ nepublikovat nic (stará hodnota s časem nelže, stárne),
//!   * neznámé IOB ⇒ `-- 14:05`; bez tokenu ⇒ `--` (jednou). ⛔⛔ NIKDY `0`
//!     za neznámou hodnotu (DK11).
//!   * vše v `try` + `Toybox has :Complications` — ⛔ nesmí shodit cyklus.
//!
//! 🧯 JAK TO VYJMOUT (kdyby build `ComplicationPublisher` u `widget` odmítl):
//! smazat tenhle soubor, `resources/complications/`, `ComplicationIcon`
//! v `drawables.xml` + `complication_icon.svg`, řetězce `ComplIob*`,
//! oprávnění v `manifest.xml` a tři volání `GlucoBiteComplication.*`
//! v `GlucoBiteBackground.mc`. Postup: `docs/tester1/zaznamy/W128.md`.
(:background)
module GlucoBiteComplication {

    //! ⚠️ Musí sedět s `id` v `resources/complications/complications.xml`
    //! a ⛔ nesmí se měnit (ciferník by o nastavené pole přišel).
    const ID_IOB = 0;
    //! ⭐⭐ 1.29.0 (W-CIF): complication „GB DATA" pro ciferník GlucoBite Face.
    //! `access="private"` ⇒ čtou ji ⛔ JEN aplikace podepsané naším klíčem.
    //! ⛔ Id neměnit (ciferník ji hledá podle popisku, ale stabilita je pravidlo).
    //! Formát `G1` — viz `garmin-widget/docs/NAVRH-CIFERNIK-C2-2026-10-23.md` 4.1:
    //! `G1;jednotka;glyk;trend;měřeno;staženo;IOB;dolní;horní;delta;start;krok;hodnoty;bolus`
    //! (⭐ 1.30.0: 14. pole `bolus` = unix čas posledního bolusu; přidává se jen NA KONEC)
    //! čísla ×10 jako celé číslo, ⛔ prázdné = nevíme (⛔ NIKDY 0 za neznámou, DK11).
    const ID_DATA = 1;
    //! 3 h po 5 min. Ciferník nabízí 1 h / 3 h (majitel O2, 23. 10. 2026).
    const SER_MAX = 36;
    //! „`--` už publikováno" (bez tokenu) — ať se to neposílá každý cyklus.
    const K_UNKNOWN = "cx_unk";

    //! Po úspěšném `/current` z pozadí. `now` = čas předaný do `store()`.
    function publish(now as Lang.Number) as Void {
        try {
            var at = Application.Storage.getValue(GlucoBiteCurrent.K_FETCHED);
            if (!(at instanceof Lang.Number) || (at as Lang.Number) != now) { return; }
            var t = "--";
            var iob = Application.Storage.getValue(GlucoBiteCurrent.K_IOB);
            if (iob instanceof Lang.Float) {
                t = (iob as Lang.Float).format("%.1f");
                var dot = t.find(".");
                // ⭐ 1.28.1 (zeštíhlení): `as Lang.String` místo lokálních kopií
                // a kontroly `null` — `substring` v mezích `0…length()` na
                // řetězci s nalezenou tečkou `null` nevrací (a `try` výš je
                // pojistka). Výsledek stejný: `1,5`, `-0,3`.
                if (dot != null) {
                    t = (t.substring(0, dot) as Lang.String) + ","
                        + (t.substring(dot + 1, t.length()) as Lang.String);
                }
            }
            var ct = System.getClockTime();
            _send(t + " " + ct.hour.format("%02d") + ":" + ct.min.format("%02d"));
            if (Application.Storage.getValue(K_UNKNOWN) != null) {
                Application.Storage.deleteValue(K_UNKNOWN);
            }
            // ⭐ 1.29.0: uvnitř `try` (test `…_a_nic_neshodi` hlídá celé tělo).
            _data(now);
        } catch (e) {}
    }

    //! ⭐ 1.29.0: „GB DATA" — ⛔ jen z `publish()` (tedy po úspěšném uložení).
    //! Jen čte to, co `GlucoBiteCurrent.store()` už uložil; ⛔ nic nepočítá
    //! kromě `měřeno = staženo − measured_ago_s` (stáří si ciferník dopočítává sám).
    //! ⚠️ Paměť pozadí (G6): psáno co nejúsporněji — ⛔ nic nepřidávat bez měření.
    function _data(now as Lang.Number) as Void {
        try {
            var s = Application.Storage;
            var ago = s.getValue(GlucoBiteCurrent.K_MEAS_AGO);
            var t = "G1;" + _str(s.getValue(GlucoBiteCurrent.K_UNIT))
                + ";" + _x10(s.getValue(GlucoBiteCurrent.K_GLUCOSE))
                + ";" + _str(s.getValue(GlucoBiteCurrent.K_TREND))
                + ";" + ((ago instanceof Lang.Number) ? (now - ago).toString() : "")
                + ";" + now
                + ";" + _x10(s.getValue(GlucoBiteCurrent.K_IOB))
                + ";" + _x10(s.getValue(GlucoBiteCurrent.K_LOW))
                + ";" + _x10(s.getValue(GlucoBiteCurrent.K_HIGH))
                + ";" + _x10(s.getValue(GlucoBiteCurrent.K_DELTA)) + ";";
            var st = s.getValue(GlucoBiteCurrent.K_SER_START);
            var sd = s.getValue(GlucoBiteCurrent.K_SER_STEP);
            var sv = s.getValue(GlucoBiteCurrent.K_SER_VAL);
            if (st instanceof Lang.Number && sd instanceof Lang.Number && sv instanceof Lang.Array) {
                var n = sv.size();
                var i = n > SER_MAX ? n - SER_MAX : 0;
                t += (st + i * sd) + ";" + sd + ";";
                for (var j = i; j < n; j++) {
                    t += (j > i ? "," : "") + _x10(sv[j]);
                }
            } else {
                t += ";;";
            }
            // 💉 1.30.0: 14. pole = čas posledního bolusu (ciferník 0.1.0 ho ignoruje).
            var ba = s.getValue(GlucoBiteCurrent.K_BOLUS_AT);
            t += ";" + ((ba instanceof Lang.Number) ? ba.toString() : "");
            _sendData(t);
        } catch (e) {}
    }

    //! Číslo ×10 zaokrouhlené na celé (`7.4` → `74`, `-0.3` → `-3`); jinak `""`.
    //! ⚠️ `* 10`, ⛔ ne `* 10.0` — test DK11 hlídá, že v modulu není literál „0.0".
    function _x10(v) as Lang.String {
        if (v instanceof Lang.Float || v instanceof Lang.Number) {
            var x = v * 10;
            return (x < 0 ? x - 0.5 : x + 0.5).toNumber().toString();
        }
        return "";
    }

    function _str(v) as Lang.String {
        return (v instanceof Lang.String) ? v : "";
    }

    //! Bez tokenu (odpárováno): ciferník dostane `--`, ⛔ jednou.
    function unknown() as Void {
        try {
            if (Application.Storage.getValue(K_UNKNOWN) != null) { return; }
            _send("--");
            // ⭐ 1.29.0: ciferník dostane „odpárováno", ⛔ ne poslední glykémii.
            _sendData("G1;X");
            Application.Storage.setValue(K_UNKNOWN, 1);
        } catch (e) {}
    }

    function _send(text as Lang.String) as Void {
        if (Toybox has :Complications) {
            Complications.updateComplication(ID_IOB, { :value => text } as Complications.Data);
        }
    }

    //! ⭐ 1.29.0: totéž pro „GB DATA" (samostatně — `_send` hlídá test 1.28).
    function _sendData(text as Lang.String) as Void {
        if (Toybox has :Complications) {
            Complications.updateComplication(ID_DATA, { :value => text } as Complications.Data);
        }
    }
}
