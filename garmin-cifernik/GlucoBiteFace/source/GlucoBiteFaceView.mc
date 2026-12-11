import Toybox.Complications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

//! ⌚ Vykreslení ciferníku — návrh C2 „velký graf" + C3 úsporný režim.
//!
//! ROZVRŽENÍ (zlomky výšky displeje, ⛔ žádné pixely natvrdo):
//!   0,12  pole hodinek (3 volitelná, `FaceSettings`)
//!   0,31  čas + datum (vlevo) · glykémie + šipka + delta (vpravo)
//!   0,47–0,74  graf: pásmo cíle, čára „teď", ⭐ ŠRAFOVANÁ MEZERA výpadku s popiskem
//!   0,81  IOB  ·  0,89  stáří dat (normálně / oranžově / červeně)
//! Kulatý displej: šířky z tětivy (`FaceDraw.chord`). Ladit na fēnix 8 Solar 260×260.
//!
//! ⛔⛔ BEZPEČÍ (stejná doktrína jako widget):
//!   * stáří se přepočítává při KAŽDÉM vykreslení (min. 1× za minutu) z času měření;
//!   * 15–60 min: číslo šedě, ⛔ bez šipky a delty, IOB s časem, oranžová mezera;
//!   * > 60 min: číslo ⛔ vůbec („--"), IOB „neaktualni", červená mezera s délkou výpadku;
//!   * ⛔ žádný výpočet IOB/dávky; ⛔ ciferník není alarm.
class GlucoBiteFaceView extends WatchUi.WatchFace {

    var _sleep as Boolean = false;

    function initialize() {
        WatchFace.initialize();
        FaceData.find(method(:onCompl));
    }

    //! Nová hodnota „GB DATA" — přečte se v `onUpdate` (`FaceData.refresh`).
    function onCompl(id as Complications.Id) as Void {
        WatchUi.requestUpdate();
    }

    function onEnterSleep() as Void {
        _sleep = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _sleep = false;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        FaceData.refresh(method(:onCompl));
        dc.setColor(FaceDraw.C_TEXT, Graphics.COLOR_BLACK);
        dc.clear();
        var ds = System.getDeviceSettings();
        var round = ds.screenShape == System.SCREEN_SHAPE_ROUND;
        var now = Time.now().value();
        var burn = (ds has :requiresBurnInProtection) && ds.requiresBurnInProtection;
        if (_sleep && burn) {
            _drawAod(dc, round, now);
        } else {
            _drawFull(dc, round, now, ds);
        }
    }

    // ═══ C2 — plné vykreslení ═══════════════════════════════════════════════

    function _drawFull(dc as Graphics.Dc, round as Boolean, now as Number,
                       ds as System.DeviceSettings) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var xt = Graphics.FONT_XTINY;

        _drawFields(dc, (h * 0.12).toNumber());

        // ── Čas + glykémie ──────────────────────────────────────────────────
        var yRow = (h * 0.31).toNumber();
        var span = (FaceDraw.chord(dc, round, (h * 0.23).toNumber()) * 0.88).toNumber();
        var x0 = (w - span) / 2;
        var x1 = x0 + span;

        var timeStr = _timeStr();
        // ⭐ Čas MENŠÍ než glykémie (návrh C2): čas je i jinde, glykémie jen tady.
        var tf = FaceDraw.pickFont(dc, (h * 0.12).toNumber(), [Graphics.FONT_NUMBER_MEDIUM,
            Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_MEDIUM]);
        dc.setColor(FaceDraw.C_TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x0, yRow, tf, timeStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        var timeW = dc.getTextWidthInPixels(timeStr, tf);

        var yDate = yRow + dc.getFontHeight(tf) / 2 + dc.getFontHeight(xt) / 2;
        var di = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var days = ["Ne", "Po", "Ut", "St", "Ct", "Pa", "So"];
        var dateStr = days[(di.day_of_week as Number) - 1] + " " + di.day + ".";
        dc.setColor(FaceDraw.C_GREY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x0, yDate, xt, dateStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        if (!ds.phoneConnected) {
            var ps = dc.getFontHeight(xt);
            FaceDraw.phone(dc, x0 + dc.getTextWidthInPixels(dateStr, xt) + ps, yDate, ps, true);
        }

        // Glykémie vpravo.
        var ok = FaceData.state == FaceData.ST_OK;
        var age = ok ? FaceData.gluAge(now) : null;
        var lvl = ok ? FaceData.level(age) : 2;
        var g = FaceData.glu;
        var gText = (lvl < 2 && g != null) ? FaceData.fmt10(g as Number) : "--";
        var gCol = lvl == 0 ? _rangeColor() : (lvl == 1 ? FaceDraw.C_GREY : FaceDraw.C_DIM);
        if (g == null) { gCol = FaceDraw.C_DIM; }
        var showArrow = lvl == 0 && g != null;
        var ar = (h * 0.034).toNumber();
        var arW = showArrow ? 2 * ar + 4 : 0;
        var room = x1 - x0 - timeW - 6 - arW;
        var gf = FaceDraw.bigNumberFont(dc, (h * 0.24).toNumber());
        var fonts = [Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD,
            Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL];
        for (var i = 0; i < fonts.size() && FaceDraw.bigNumberWidth(dc, gf, gText) > room; i++) {
            if (dc.getFontHeight(fonts[i] as Graphics.FontType) < dc.getFontHeight(gf)) { gf = fonts[i] as Graphics.FontType; }
        }
        var gW = FaceDraw.bigNumberWidth(dc, gf, gText);
        FaceDraw.bigNumber(dc, x1 - arW - gW, yRow, gf, gText, gCol);
        if (showArrow) {
            var ax = x1 - ar;
            FaceDraw.trendArrow(dc, ax, yRow - ar / 2, ar, gCol, FaceData.trend);
            // Delta pod glykémií vpravo (zrcadlo data vlevo) — ⛔ přes číslo.
            var dl = FaceData.fmtDelta();
            if (dl != null) {
                dc.setColor(FaceDraw.C_GREY, Graphics.COLOR_TRANSPARENT);
                dc.drawText(x1, yDate, xt, (dl as String) + (FaceData.isMgdl() ? "" : " mmol"),
                    Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            }
        }

        // ── Graf ────────────────────────────────────────────────────────────
        var gy = (h * 0.47).toNumber();
        var gh = (h * 0.27).toNumber();
        var gw = round ? (FaceDraw.chord(dc, true, gy + gh) * 0.92).toNumber() : (w * 0.88).toNumber();
        var gx = (w - gw) / 2;
        _drawGraph(dc, gx, gy, gw, gh, now, lvl, age, FaceSettings.graphSeconds(), false);

        // ── IOB ─────────────────────────────────────────────────────────────
        var yI = (h * 0.81).toNumber();
        var iobTxt = "IOB --";
        var iobCol = FaceDraw.C_DIM;
        var iobAt = "";
        if (ok && FaceData.iob != null) {
            var il = FaceData.level(FaceData.iobAge(now));
            if (il == 0) {
                iobTxt = "IOB " + FaceData.fmtDec(FaceData.iob as Number) + " j";
                iobCol = FaceDraw.C_IOB;
            } else if (il == 1) {
                iobTxt = "IOB " + FaceData.fmtDec(FaceData.iob as Number) + " j";
                iobCol = FaceDraw.C_GREY;
                iobAt = " " + FaceData.fmtClock(FaceData.fetched as Number);
            } else {
                iobTxt = "IOB neaktualni";
                iobCol = FaceDraw.C_GREY;
            }
        }
        // 💉 0.2.0: za IOB čas od posledního bolusu (stejná čerstvost jako IOB).
        var bTxt = ok ? "  " + FaceData.fmtBolus(now) : "";
        var bCol = (ok && FaceData.level(FaceData.iobAge(now)) == 0) ? FaceDraw.C_GREY : FaceDraw.C_WARN;
        _drawIobRow(dc, w / 2, yI, (FaceDraw.chord(dc, round, yI) * 0.92).toNumber(),
            [Graphics.FONT_TINY, Graphics.FONT_XTINY],
            [iobTxt, iobAt, bTxt], [iobCol, FaceDraw.C_WARN, bCol]);

        // ── Stáří dat ───────────────────────────────────────────────────────
        var yA = (h * 0.895).toNumber();
        var aTxt = _statusText();
        var aCol = FaceDraw.C_BAD;
        if (ok && age != null) {
            if (lvl == 0) {
                aTxt = FaceData.fmtAgo(age as Number);
                aCol = FaceDraw.C_GREY;
            } else if (lvl == 1) {
                aTxt = FaceData.fmtClock(FaceData.measured as Number) + " (" + FaceData.fmtDur(age as Number) + ")";
                aCol = FaceDraw.C_WARN;
            } else {
                aTxt = "bez dat " + FaceData.fmtDur(age as Number);
            }
        } else if (ok) {
            aTxt = "stari ?";
        }
        dc.setColor(aCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, yA, xt, aTxt, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Řádek z několika barevných kusů, vycentrovaný; první font, se kterým se
    //! vejde do `maxW` (jinak nejmenší).
    function _drawIobRow(dc as Graphics.Dc, cx as Number, y as Number, maxW as Number,
                         fonts as Array, parts as Array, cols as Array) as Void {
        var f = fonts[fonts.size() - 1] as Graphics.FontType;
        for (var i = 0; i < fonts.size(); i++) {
            var tw = 0;
            for (var j = 0; j < parts.size(); j++) {
                tw += dc.getTextWidthInPixels(parts[j] as String, fonts[i] as Graphics.FontType);
            }
            if (tw <= maxW) { f = fonts[i] as Graphics.FontType; break; }
        }
        var total = 0;
        for (var j = 0; j < parts.size(); j++) { total += dc.getTextWidthInPixels(parts[j] as String, f); }
        var x = cx - total / 2;
        for (var j = 0; j < parts.size(); j++) {
            var p = parts[j] as String;
            if (p.length() == 0) { continue; }
            dc.setColor(cols[j] as Number, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, f, p, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            x += dc.getTextWidthInPixels(p, f);
        }
    }

    //! Čas podle nastavení hodinek (24h / 12h) — stejný formát jako `FaceData.fmtClock`.
    function _timeStr() as String {
        var ct = System.getClockTime();
        return _hm(ct.hour, ct.min);
    }

    function _hm(hour as Number, min as Number) as String {
        if (!System.getDeviceSettings().is24Hour) {
            var h = hour % 12;
            return (h == 0 ? 12 : h) + ":" + min.format("%02d");
        }
        return hour.format("%02d") + ":" + min.format("%02d");
    }

    function _rangeColor() as Number {
        var g = FaceData.glu;
        if (g == null) { return FaceDraw.C_DIM; }
        if (FaceData.low != null && (g as Number) < (FaceData.low as Number)) { return FaceDraw.C_LOW; }
        if (FaceData.high != null && (g as Number) > (FaceData.high as Number)) { return FaceDraw.C_HIGH; }
        return FaceDraw.C_IN;
    }

    //! Text místo stáří, když data nejsou (stav zdroje).
    function _statusText() as String {
        var s = FaceData.state;
        if (s == FaceData.ST_NOWIDGET) { return "chybi widget GlucoBite"; }
        if (s == FaceData.ST_UNPAIRED) { return "widget neni sparovany"; }
        if (s == FaceData.ST_BADFMT) { return "aktualizuj widget"; }
        if (s == FaceData.ST_WAIT) { return "cekam na data widgetu"; }
        return "";
    }

    // ── Pole hodinek ────────────────────────────────────────────────────────

    function _drawFields(dc as Graphics.Dc, y as Number) as Void {
        var f = Graphics.FONT_XTINY;
        var s = (dc.getFontHeight(f) * 0.75).toNumber();
        var kinds = [];
        var texts = [];
        var total = 0;
        for (var i = 0; i < 3; i++) {
            var k = FaceSettings.get(i);
            if (k == FaceSettings.F_NONE) { continue; }
            var v = FaceFields.value(k);
            var t = v == null ? "--" : v as String;
            kinds.add(k);
            texts.add(t);
            total += s + 3 + dc.getTextWidthInPixels(t, f);
        }
        if (kinds.size() == 0) { return; }
        var gap = s;
        total += gap * (kinds.size() - 1);
        var x = (dc.getWidth() - total) / 2;
        for (var i = 0; i < kinds.size(); i++) {
            FaceDraw.icon(dc, kinds[i] as Number, x + s / 2, y, s);
            dc.setColor(FaceDraw.C_TEXT, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + s + 3, y, f, texts[i] as String, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            x += s + 3 + dc.getTextWidthInPixels(texts[i] as String, f) + gap;
        }
    }

    // ── Graf ────────────────────────────────────────────────────────────────

    //! `thin` = úsporný režim: jen tenká křivka, ⛔ plochy, ⛔ šrafy.
    function _drawGraph(dc as Graphics.Dc, gx as Number, gy as Number, gw as Number, gh as Number,
                        now as Number, lvl as Number, age as Number or Null, win as Number,
                        thin as Boolean) as Void {
        if (FaceData.state != FaceData.ST_OK) {
            if (!thin) {
                dc.setColor(FaceDraw.C_DIM, Graphics.COLOR_TRANSPARENT);
                dc.drawRectangle(gx, gy, gw, gh);
                dc.setColor(FaceDraw.C_WARN, Graphics.COLOR_TRANSPARENT);
                dc.drawText(gx + gw / 2, gy + gh / 2, Graphics.FONT_XTINY, _statusText(),
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            }
            return;
        }
        var f = FaceData.isMgdl() ? 18 : 1;
        var vmin = 20 * f;
        var vmax = 160 * f;
        var right = gx + gw - 1;

        if (!thin) {
            // Pásmo cíle.
            if (FaceData.low != null && FaceData.high != null) {
                var yH = _y(FaceData.high as Number, gy, gh, vmin, vmax);
                var yL = _y(FaceData.low as Number, gy, gh, vmin, vmax);
                dc.setColor(FaceDraw.C_BAND, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(gx, yH, gw, yL - yH);
            }
            // Mřížka po hodinách.
            dc.setColor(FaceDraw.C_DIM, Graphics.COLOR_TRANSPARENT);
            for (var k = 1; k * 3600 < win; k++) {
                var xg = right - (k * 3600 * gw / win);
                for (var yy = gy; yy < gy + gh; yy += 4) { dc.drawPoint(xg, yy); }
            }
        }

        // ⭐ Mezera výpadku: od posledního měření po „teď" — šrafy + délka.
        if (!thin && lvl > 0 && age != null) {
            var mx = right - ((age as Number) * gw / win);
            if (mx < gx) { mx = gx; }
            var gc = lvl == 1 ? FaceDraw.C_WARN : FaceDraw.C_BAD;
            dc.setColor(gc, Graphics.COLOR_TRANSPARENT);
            for (var xh = mx + 2; xh < right; xh += 5) { dc.drawLine(xh, gy, xh, gy + gh); }
            var lab = FaceData.fmtDur(age as Number);
            var lf = Graphics.FONT_XTINY;
            var lw = dc.getTextWidthInPixels(lab, lf) + 6;
            var lh = dc.getFontHeight(lf);
            var lx = (mx + right) / 2;
            if (lx - lw / 2 < gx) { lx = gx + lw / 2; }
            if (lx + lw / 2 > right) { lx = right - lw / 2; }
            // Popisek u HORNÍ hrany (křivka bývá v pásmu cíle, ⛔ přes ni).
            var ly = gy + lh / 2;
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.fillRectangle(lx - lw / 2, gy, lw, lh);
            dc.setColor(gc, Graphics.COLOR_TRANSPARENT);
            dc.drawText(lx, ly, lf, lab, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // Křivka (jen sousední body; `null` = mezera, ⛔ nespojovat).
        var col = lvl == 0 ? FaceDraw.C_TEXT : (lvl == 1 ? FaceDraw.C_GREY : FaceDraw.C_DIM);
        var st = FaceData.sStart;
        var sd = FaceData.sStep;
        var vs = FaceData.vals;
        var lastX = null;
        var lastY = null;
        if (st != null && sd != null) {
            dc.setColor(col, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(thin ? 1 : (gh > 90 ? 3 : 2));
            var px = null;
            var py = null;
            for (var i = 0; i < vs.size(); i++) {
                var t = (st as Number) + i * (sd as Number);
                var v = vs[i];
                if (t > now || v == null) { px = null; continue; }
                var x = right - ((now - t) * gw / win);
                if (x < gx) { px = null; continue; }
                var y = _y(v as Number, gy, gh, vmin, vmax);
                if (px != null) { dc.drawLine(px as Number, py as Number, x, y); }
                px = x;
                py = y;
                lastX = x;
                lastY = y;
            }
            dc.setPenWidth(1);
            if (lastX != null && !thin) {
                dc.fillCircle(lastX as Number, lastY as Number, gh > 90 ? 4 : 3);
            }
        }

        // Čára „teď".
        dc.setColor(thin ? FaceDraw.C_DIM : FaceDraw.C_TEXT, Graphics.COLOR_TRANSPARENT);
        for (var yy = gy; yy < gy + gh; yy += 6) { dc.drawLine(right, yy, right, yy + 3); }
    }

    function _y(v as Number, gy as Number, gh as Number, vmin as Number, vmax as Number) as Number {
        var c = v < vmin ? vmin : (v > vmax ? vmax : v);
        return gy + gh - ((c - vmin) * gh / (vmax - vmin));
    }

    // ═══ C3 — úsporný režim (AMOLED) ════════════════════════════════════════

    //! ⭐ 0.2.0 (majitel 23. 10.: „větší, využít velikost displeje"): přes celou
    //! plochu — čas, VELKÁ glykémie, tenká křivka, IOB + bolus, stáří. ⛔ Plochy
    //! a šrafy (AMOLED); obsah se každou minutu posune o pár px (vypálení).
    function _drawAod(dc as Graphics.Dc, round as Boolean, now as Number) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var ct = System.getClockTime();
        var sh = (ct.min % 3 - 1) * 3;
        var cx = w / 2 + sh;

        var tf = FaceDraw.pickFont(dc, (h * 0.16).toNumber(), [Graphics.FONT_NUMBER_MEDIUM,
            Graphics.FONT_NUMBER_MILD, Graphics.FONT_LARGE, Graphics.FONT_MEDIUM]);
        dc.setColor(FaceDraw.C_GREY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.17).toNumber() + sh, tf, _hm(ct.hour, ct.min),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        var ok = FaceData.state == FaceData.ST_OK;
        var age = ok ? FaceData.gluAge(now) : null;
        var lvl = ok ? FaceData.level(age) : 2;
        var g = FaceData.glu;
        var gText = (lvl < 2 && g != null) ? FaceData.fmt10(g as Number) : "--";
        var gCol = lvl == 0 ? _rangeColor() : (lvl == 1 ? FaceDraw.C_GREY : FaceDraw.C_DIM);
        var gf = FaceDraw.bigNumberFont(dc, (h * 0.26).toNumber());
        var gW = FaceDraw.bigNumberWidth(dc, gf, gText);
        var ar = (h * 0.035).toNumber();
        var arW = (lvl == 0 && g != null) ? 2 * ar + 6 : 0;
        var gy = (h * 0.38).toNumber() + sh;
        var gx = cx - (gW + arW) / 2;
        FaceDraw.bigNumber(dc, gx, gy, gf, gText, gCol);
        if (arW > 0) {
            FaceDraw.trendArrow(dc, gx + gW + 6 + ar, gy, ar, gCol, FaceData.trend);
        }

        var gTop = (h * 0.53).toNumber() + sh;
        var gH = (h * 0.16).toNumber();
        var gw = round ? (FaceDraw.chord(dc, true, gTop + gH) * 0.88).toNumber() : (w * 0.86).toNumber();
        _drawGraph(dc, cx - gw / 2, gTop, gw, gH, now, lvl, age, FaceSettings.graphSeconds(), true);

        // IOB + bolus (stejná pravidla jako plný režim, jen bez pozadí).
        var yI = (h * 0.77).toNumber() + sh;
        if (ok) {
            var il = FaceData.level(FaceData.iobAge(now));
            var iobTxt = "IOB --";
            var iobCol = FaceDraw.C_DIM;
            if (FaceData.iob != null && il < 2) {
                iobTxt = "IOB " + FaceData.fmtDec(FaceData.iob as Number) + " j";
                iobCol = il == 0 ? FaceDraw.C_IOB : FaceDraw.C_GREY;
            } else if (FaceData.iob != null) {
                iobTxt = "IOB neaktualni";
                iobCol = FaceDraw.C_GREY;
            }
            _drawIobRow(dc, cx, yI, (FaceDraw.chord(dc, round, yI) * 0.92).toNumber(),
                [Graphics.FONT_TINY, Graphics.FONT_XTINY],
                [iobTxt, "  " + FaceData.fmtBolus(now)],
                [iobCol, il == 0 ? FaceDraw.C_GREY : FaceDraw.C_WARN]);
        }

        var aTxt = _statusText();
        var aCol = FaceDraw.C_BAD;
        if (ok && age != null) {
            if (lvl == 0) { aTxt = FaceData.fmtAgo(age as Number); aCol = FaceDraw.C_GREY; }
            else if (lvl == 1) { aTxt = FaceData.fmtClock(FaceData.measured as Number) + " (" + FaceData.fmtDur(age as Number) + ")"; aCol = FaceDraw.C_WARN; }
            else { aTxt = "bez dat " + FaceData.fmtDur(age as Number); }
        } else if (ok) {
            aTxt = "stari ?";
        }
        dc.setColor(aCol, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.87).toNumber() + sh, Graphics.FONT_XTINY, aTxt,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
