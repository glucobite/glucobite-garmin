import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

//! Kreslicí pomůcky ciferníku.
//!
//! ⭐ PŘEVZATO Z WIDGETU (`garmin-widget/GlucoBiteWidget/source/GlucoBiteDraw.mc`,
//! 23. 10. 2026): `pickFont`, `bigNumberFont`, `bigNumber` s KRESLENOU čárkou
//! a `trendArrow`. Důvody tam (čárka ve fontech čísel chybí a jako klín vedle
//! šipky se dala splést se šipkou; šipka se kreslí polygonem, ⛔ ne znakem).
//! ⚠️ Kdo opraví jedno, ať zkontroluje druhé.
//!
//! PRAVIDLA: ⛔ žádné rozměry natvrdo (vše z `dc`), ⛔ žádné Unicode symboly,
//! barvy jen z 64barevné palety MIP (fēnix 8 Solar) ⇒ AMOLED i MIP stejně.
module FaceDraw {

    const C_TEXT   = 0xFFFFFF;
    const C_GREY   = 0xAAAAAA;
    const C_DIM    = 0x555555;
    const C_IN     = 0x55FF55;
    const C_HIGH   = 0xFFFF55;
    const C_LOW    = 0xFF5555;
    const C_WARN   = 0xFFAA00;
    const C_BAD    = 0xFF5555;
    const C_IOB    = 0x55AAFF;
    const C_BAND   = 0x005500;

    function pickFont(dc as Graphics.Dc, maxH as Number, fonts as Array) as Graphics.FontType {
        for (var i = 0; i < fonts.size(); i += 1) {
            var f = fonts[i] as Graphics.FontType;
            if (dc.getFontHeight(f) <= maxH) { return f; }
        }
        return fonts[fonts.size() - 1] as Graphics.FontType;
    }

    function bigNumberFont(dc as Graphics.Dc, maxH as Number) as Graphics.FontType {
        return pickFont(dc, maxH, [
            Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_NUMBER_MILD,
            Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
            Graphics.FONT_TINY, Graphics.FONT_XTINY
        ]);
    }

    function textFont(dc as Graphics.Dc, maxH as Number) as Graphics.FontType {
        return pickFont(dc, maxH, [
            Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
            Graphics.FONT_TINY, Graphics.FONT_XTINY
        ]);
    }

    //! Šířka tětivy kruhu ve výšce `y` (u hranatého displeje celá šířka).
    function chord(dc as Graphics.Dc, round as Boolean, y as Number) as Number {
        var w = dc.getWidth();
        if (!round) { return w; }
        var r = w / 2.0;
        var d = y - dc.getHeight() / 2.0;
        var q = r * r - d * d;
        return q <= 0 ? 0 : (2 * Math.sqrt(q)).toNumber();
    }

    // ── Velké číslo s kreslenou čárkou (z widgetu) ───────────────────────────

    function _commaParts(text as String) as Array {
        var idx = text.find(",");
        if (idx == null) { return [text]; }
        var head = text.substring(0, idx);
        var tail = text.substring(idx + 1, text.length());
        if (head == null || tail == null) { return [text]; }
        return [head as String, tail as String];
    }

    function _commaUnit(dc as Graphics.Dc, font as Graphics.FontType) as Number {
        var s = (dc.getFontHeight(font) * 0.055).toNumber();
        return s < 2 ? 2 : s;
    }

    function _commaWidth(dc as Graphics.Dc, font as Graphics.FontType) as Number {
        var w = (dc.getFontHeight(font) * 0.20).toNumber();
        var s = _commaUnit(dc, font);
        return w < 3 * s ? 3 * s : w;
    }

    function bigNumberWidth(dc as Graphics.Dc, font as Graphics.FontType, text as String) as Number {
        var p = _commaParts(text);
        if (p.size() < 2) { return dc.getTextWidthInPixels(text, font); }
        return dc.getTextWidthInPixels(p[0] as String, font) + _commaWidth(dc, font)
            + dc.getTextWidthInPixels(p[1] as String, font);
    }

    //! Číslo od `x` doprava, svisle na středu `cy`.
    function bigNumber(dc as Graphics.Dc, x as Number, cy as Number,
                       font as Graphics.FontType, text as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var p = _commaParts(text);
        var j = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;
        if (p.size() < 2) { dc.drawText(x, cy, font, text, j); return; }
        var head = p[0] as String;
        dc.drawText(x, cy, font, head, j);
        var hw = dc.getTextWidthInPixels(head, font);
        var s = _commaUnit(dc, font);
        var base = cy + (dc.getFontHeight(font) * 0.30).toNumber();
        var cx = x + hw;
        dc.fillPolygon([[cx, base - 2 * s], [cx + 2 * s, base - 2 * s], [cx + s, base + s], [cx, base]]);
        dc.drawText(x + hw + _commaWidth(dc, font), cy, font, p[1] as String, j);
    }

    // ── Šipka trendu (z widgetu) ─────────────────────────────────────────────

    //! `unknown` = otazník — neznámý trend se ⛔ nesmí tvářit jako rovný.
    function trendArrow(dc as Graphics.Dc, cx as Number, cy as Number, r as Number,
                        color as Number, trend as String) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (trend.equals("unknown")) {
            dc.drawText(cx, cy, textFont(dc, 2 * r), "?",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var c = 1.0;
        var s = 0.0;
        if (trend.equals("rising_fast")) { c = 0.0; s = 1.0; }
        else if (trend.equals("rising")) { c = 0.707; s = 0.707; }
        else if (trend.equals("falling")) { c = 0.707; s = -0.707; }
        else if (trend.equals("falling_fast")) { c = 0.0; s = -1.0; }
        var shape = [[-1.0, -0.22], [0.25, -0.22], [0.25, -0.60], [1.0, 0.0],
                     [0.25, 0.60], [0.25, 0.22], [-1.0, 0.22]];
        var pts = [];
        for (var i = 0; i < shape.size(); i += 1) {
            var x = shape[i][0];
            var y = shape[i][1];
            pts.add([cx + ((x * c + y * s) * r).toNumber(), cy + ((-x * s + y * c) * r).toNumber()]);
        }
        dc.fillPolygon(pts);
    }

    // ── Ikony polí (kreslené, ⛔ znaky) ───────────────────────────────────────

    //! `kind` = `FaceSettings.F_*`; střed (x, cy), velikost `s`.
    function icon(dc as Graphics.Dc, kind as Number, x as Number, cy as Number, s as Number) as Void {
        var h = s / 2;
        if (kind == 0) {          // tep: srdce
            dc.setColor(C_LOW, Graphics.COLOR_TRANSPARENT);
            var r = s / 4 + 1;
            dc.fillCircle(x - r + 1, cy - r / 2, r);
            dc.fillCircle(x + r - 1, cy - r / 2, r);
            dc.fillPolygon([[x - 2 * r + 1, cy - r / 2 + 1], [x + 2 * r - 1, cy - r / 2 + 1], [x, cy + h]]);
        } else if (kind == 1) {   // kroky: dvě šlápoty
            dc.setColor(C_GREY, Graphics.COLOR_TRANSPARENT);
            dc.fillEllipse(x - s / 5, cy - s / 6, s / 6 + 1, s / 4 + 1);
            dc.fillEllipse(x + s / 5, cy + s / 6, s / 6 + 1, s / 4 + 1);
        } else if (kind == 2) {   // Body Battery: blesk (2 trojúhelníky — konvexní)
            dc.setColor(C_IOB, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x + h / 2, cy - h], [x - h / 2, cy + 1], [x + 1, cy + 1]]);
            dc.fillPolygon([[x - h / 2, cy + h], [x + h / 2, cy - 1], [x - 1, cy - 1]]);
        } else if (kind == 3) {   // baterie
            dc.setColor(C_GREY, Graphics.COLOR_TRANSPARENT);
            dc.drawRectangle(x - h, cy - s / 4, s - 2, s / 2 + 1);
            dc.fillRectangle(x + h - 2, cy - s / 8, 2, s / 4 + 1);
            dc.fillRectangle(x - h + 2, cy - s / 4 + 2, s - 6, s / 2 - 3);
        } else if (kind == 4) {   // notifikace: obálka
            dc.setColor(C_GREY, Graphics.COLOR_TRANSPARENT);
            dc.drawRectangle(x - h, cy - s / 3, s, 2 * s / 3);
            dc.drawLine(x - h, cy - s / 3, x, cy);
            dc.drawLine(x, cy, x + h, cy - s / 3);
        }
    }

    //! Telefon (obrys); `off` = přeškrtnutý (oranžově).
    function phone(dc as Graphics.Dc, x as Number, cy as Number, s as Number, off as Boolean) as Void {
        dc.setColor(off ? C_WARN : C_GREY, Graphics.COLOR_TRANSPARENT);
        var w = s / 2;
        dc.drawRoundedRectangle(x - w / 2, cy - s / 2, w, s, 2);
        if (off) {
            dc.setPenWidth(2);
            dc.drawLine(x - w, cy + s / 2, x + w, cy - s / 2);
            dc.setPenWidth(1);
        }
    }
}
