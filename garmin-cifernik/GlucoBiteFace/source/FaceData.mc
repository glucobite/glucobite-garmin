import Toybox.Complications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;

//! ⭐⭐ DATA CIFERNÍKU — JEN z complication „GB DATA" widgetu GlucoBite.
//!
//! Formát `G1` (widget `GlucoBiteComplication.ID_DATA`, návrh kap. 4.1):
//! `G1;jednotka;glyk;trend;měřeno;staženo;IOB;dolní;horní;delta;start;krok;hodnoty`
//! čísla ×10 jako celá čísla, prázdné = nevíme, `G1;X` = widget není spárovaný.
//!
//! PRAVIDLA (⛔ neměnit samostatně):
//!   * ⛔ ŽÁDNÝ VÝPOČET. Ciferník nic nedopočítává (IOB, delta, trend jsou ze
//!     serveru). Jediné, co se tu počítá, je STÁŘÍ = teď − čas měření.
//!   * ⛔ STARÁ HODNOTA SE NESMÍ TVÁŘIT JAKO ČERSTVÁ. Prahy jsou ZÁMĚRNĚ stejné
//!     jako widget (`GlucoBiteInfo.STALE_AFTER_S` / `HIDE_AFTER_S`): do 15 min
//!     normálně, 15–60 min šedě a se stářím, nad 60 min číslo ⛔ vůbec.
//!   * ⛔ Chybějící ≠ 0 (DK11): prázdné pole = `null` a kreslí se `--`.
//!   * Stáří IOB = od „staženo" (server IOB počítá v okamžiku odpovědi) —
//!     ⛔ ne `iob_measured_ago_s` (to je stáří DÁVKY), viz widget.
module FaceData {

    const LABEL = "GB DATA";
    const STALE_S = 15 * 60;
    const HIDE_S = 60 * 60;

    //! Stav zdroje dat.
    enum {
        ST_NOWIDGET,   //! complication „GB DATA" nenalezena (widget chybí / < 1.29.0 / jiný klíč)
        ST_UNPAIRED,   //! widget je, ale není spárovaný (`G1;X`)
        ST_BADFMT,     //! neznámý formát (jiná verze widgetu)
        ST_WAIT,       //! complication existuje, hodnota zatím nepřišla
        ST_OK
    }

    var state as Number = ST_NOWIDGET;
    var unit as String = "";
    var glu as Number or Null = null;
    var trend as String = "unknown";
    var measured as Number or Null = null;
    var fetched as Number or Null = null;
    var iob as Number or Null = null;
    var low as Number or Null = null;
    var high as Number or Null = null;
    var delta as Number or Null = null;
    var sStart as Number or Null = null;
    var sStep as Number or Null = null;
    var vals as Array = [];
    //! 💉 0.2.0: unix čas posledního bolusu (14. pole, widget ≥ 1.30.0; starší ⇒ `null`).
    var bolusAt as Number or Null = null;

    var _id as Complications.Id or Null = null;
    var _raw as String or Null = null;

    //! Najde „GB DATA" a přihlásí se k odběru. Volá se při startu a pak
    //! z `refresh()`, dokud se nenajde (widget se mohl nainstalovat později).
    function find(cb as Method) as Void {
        try {
            if (_id == null) {
                var it = Complications.getComplications();
                var c = it.next();
                while (c != null) {
                    var lbl = c.longLabel;
                    if (lbl != null && lbl.equals(LABEL)) {
                        _id = c.complicationId;
                        break;
                    }
                    c = it.next();
                }
                if (_id != null) {
                    Complications.registerComplicationChangeCallback(cb);
                    Complications.subscribeToUpdates(_id as Complications.Id);
                    if (state == ST_NOWIDGET) { state = ST_WAIT; }
                }
            }
        } catch (e) {
            System.println("FACE find EXC " + e.getErrorMessage());
        }
    }

    //! ⭐ Čte hodnotu ZNOVU při každém vykreslení — kdyby callback na hodinkách
    //! nepřišel, ciferník nezamrzne (a i kdyby, stáří to přizná).
    function refresh(cb as Method) as Void {
        if (_id == null) { find(cb); }
        if (_id == null) { return; }
        try {
            var v = Complications.getComplication(_id as Complications.Id).value;
            if (v instanceof Lang.String && (_raw == null || !(v as String).equals(_raw))) {
                _raw = v as String;
                parse(_raw as String);
            }
        } catch (e) {
            System.println("FACE refresh EXC " + e.getErrorMessage());
        }
    }

    function parse(t as String) as Void {
        var f = _split(t, ";");
        if (f.size() < 2 || !(f[0] as String).equals("G1")) { state = ST_BADFMT; return; }
        if ((f[1] as String).equals("X")) { state = ST_UNPAIRED; return; }
        if (f.size() < 13) { state = ST_BADFMT; return; }
        unit = f[1] as String;
        glu = _num(f[2] as String);
        trend = (f[3] as String).length() > 0 ? f[3] as String : "unknown";
        measured = _num(f[4] as String);
        fetched = _num(f[5] as String);
        iob = _num(f[6] as String);
        low = _num(f[7] as String);
        high = _num(f[8] as String);
        delta = _num(f[9] as String);
        sStart = _num(f[10] as String);
        sStep = _num(f[11] as String);
        vals = [];
        var vs = f[12] as String;
        if (vs.length() > 0) {
            var parts = _split(vs, ",");
            for (var i = 0; i < parts.size(); i++) { vals.add(_num(parts[i] as String)); }
        }
        bolusAt = f.size() > 13 ? _num(f[13] as String) : null;
        state = ST_OK;
    }

    // ── Stáří ───────────────────────────────────────────────────────────────

    //! Stáří glykémie v s, nebo `null` (neznámé ⇒ zachází se jako se „schovat").
    function gluAge(now as Number) as Number or Null {
        if (measured == null) { return null; }
        var a = now - (measured as Number);
        return a < 0 ? 0 : a;
    }

    //! Stáří IOB = od posledního úspěšného stažení.
    function iobAge(now as Number) as Number or Null {
        if (fetched == null) { return null; }
        var a = now - (fetched as Number);
        return a < 0 ? 0 : a;
    }

    //! 0 = čerstvé, 1 = staré (šedě, se stářím), 2 = schovat.
    function level(age as Number or Null) as Number {
        if (age == null) { return 2; }
        if ((age as Number) <= STALE_S) { return 0; }
        if ((age as Number) <= HIDE_S) { return 1; }
        return 2;
    }

    // ── Formát ──────────────────────────────────────────────────────────────

    function isMgdl() as Boolean {
        return unit.find("mg") != null;
    }

    //! ×10 → text displeje: mmol `74` → `7,4`, mg/dl `1200` → `120`.
    function fmt10(v as Number) as String {
        if (isMgdl()) { return (v / 10).toString(); }
        var a = v < 0 ? -v : v;
        return (v < 0 ? "-" : "") + (a / 10) + "," + (a % 10);
    }

    //! ×10 → desetinné číslo bez ohledu na jednotku glykémie (IOB v jednotkách inzulinu).
    function fmtDec(v as Number) as String {
        var a = v < 0 ? -v : v;
        return (v < 0 ? "-" : "") + (a / 10) + "," + (a % 10);
    }

    function fmtDelta() as String or Null {
        if (delta == null) { return null; }
        return ((delta as Number) > 0 ? "+" : "") + fmt10(delta as Number);
    }

    //! „ted", „pred 7 min", „pred 1 h 12 min" (ASCII — fonty hodinek).
    function fmtAgo(s as Number) as String {
        var m = s / 60;
        if (m < 1) { return "ted"; }
        if (m < 60) { return "pred " + m + " min"; }
        return "pred " + (m / 60) + " h " + (m % 60) + " min";
    }

    //! 💉 Text bolusu podle čerstvosti dat (stejné pravidlo jako IOB):
    //! „bolus 2 h 15" · data přes hodinu ⇒ „bolus ?" · widget < 1.30 / server nezná ⇒ „bolus --".
    function fmtBolus(now as Number) as String {
        if (level(iobAge(now)) == 2) { return "bolus ?"; }
        if (bolusAt == null) { return "bolus --"; }
        var m = (now - (bolusAt as Number)) / 60;
        if (m < 1) { return "bolus ted"; }
        if (m < 60) { return "bolus " + m + " min"; }
        if (m < 24 * 60) { return "bolus " + (m / 60) + " h " + (m % 60).format("%02d"); }
        return "bolus " + (m / 1440) + " d";
    }

    //! Délka bez „pred": „24 min", „1 h 12 min".
    function fmtDur(s as Number) as String {
        var m = s / 60;
        if (m < 60) { return m + " min"; }
        return (m / 60) + " h " + (m % 60) + " min";
    }

    //! Hodinový čas z unix času (místní čas hodinek), ⭐ ve stejném formátu
    //! (24h / 12h) jako hodiny ciferníku — jinak „6:58" vedle „18:33" mate.
    function fmtClock(t as Number) as String {
        var i = Gregorian.info(new Time.Moment(t), Time.FORMAT_SHORT);
        var hr = i.hour as Number;
        if (!System.getDeviceSettings().is24Hour) {
            hr = hr % 12;
            if (hr == 0) { hr = 12; }
            return hr + ":" + (i.min as Number).format("%02d");
        }
        return hr.format("%02d") + ":" + (i.min as Number).format("%02d");
    }

    // ── Pomůcky ─────────────────────────────────────────────────────────────

    function _split(t as String, sep as String) as Array {
        var out = [];
        var rest = t;
        var i = rest.find(sep);
        while (i != null) {
            out.add(rest.substring(0, i));
            rest = rest.substring(i + 1, rest.length()) as String;
            i = rest.find(sep);
        }
        out.add(rest);
        return out;
    }

    function _num(s as String) as Number or Null {
        if (s.length() == 0) { return null; }
        return s.toNumber();
    }
}
