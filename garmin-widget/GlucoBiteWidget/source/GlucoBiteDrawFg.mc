import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;

//! Kreslicí pomůcky, které používá JEN OTEVŘENÝ WIDGET (hlavní obrazovka
//! a diagnostika) — ⛔ glance karta ani pozadí je nevolají.
//!
//! ═══ ⭐⭐ PROČ TENHLE SOUBOR EXISTUJE — PAMĚŤOVÁ DIETA GLANCE (2026-09-08, po 1.23.0) ═══
//!
//! 🔴 CO SE OPRAVUJE. Glance proces měřený v simulátoru (Venu Sq 2, 1.23.0)
//! seděl na **58,5 z 59,9 kB** — rezerva 1,4 kB. Glance se nahrává jako
//! „všechno `(:background)` + všechno `(:glance)`" (ověřeno v hlavičce `.prg`:
//! konec glance kódu = 37 174 B = přesně `<Code>` ze simulátoru). Modul
//! `GlucoBiteDraw` byl `(:glance)` CELÝ (~5,7 kB kódu), ⭐ ale glance z něj
//! volá jen 14 funkcí (číslo, čárka, šipka, `rowEnds`, fonty, barvy) —
//! zbylých **24 funkcí (~4,1 kB)** leželo v glance rozpočtu jen proto,
//! že sdílely soubor.
//!
//! ⭐ ŘEŠENÍ (stejné jako `GlucoBiteCurrent` → `GlucoBiteInfo` v 1.23.0):
//! rozdělit podle toho, KDO to volá, ⛔ ne podle toho, čeho se to týká.
//! Tady je všechno, co volá jen `GlucoBiteWidgetView` a `GlucoBiteDiag`.
//! ⭐ Kód přenesen DOSLOVA, ⛔ bez změny jediného výpočtu — jen odkazy na to,
//! co zůstalo v `GlucoBiteDraw` (barvy, `ROW_GAP`, `pickFont`, `fitText`),
//! dostaly plné jméno modulu.
//!
//! ⛔⛔ ANOTACE: ŽÁDNÁ — a to ZÁMĚRNĚ. Neanotovaný modul je jen v plné
//! aplikaci. Kdo sem dá `(:glance)`, vrátí těch 4 kB do glance rozpočtu;
//! kdo dá `(:background)`, přidá je i do 32 kB pozadí.
//!
//! ⛔⛔ HRANICE, KTERÁ SE NESMÍ POSUNOUT:
//!   * ⛔ `GlucoBiteGlanceView` ⛔ NIKDY nevolá `GlucoBiteDrawFg.*`. V glance
//!     procesu ten symbol ⛔ neexistuje → runtime pád „Symbol Not Found",
//!     ⛔ NE chyba překladu — překladač scope ⛔ neohlídá. Kdo z glance
//!     potřebuje něco odsud, ať to PŘESUNE zpět do `GlucoBiteDraw`.
//!   * ⭐ Opačný směr je v pořádku: tenhle modul smí volat `GlucoBiteDraw`
//!     (a dělá to), protože `(:glance)` kód je v plné aplikaci vždycky.
//!   * ⚠️ Většina funkcí tady předpokládá, že `dc` je CELÝ displej
//!     (`inset`, `topY`, `footerTop`, `centeredParagraph`) — další důvod,
//!     proč do glance nepatří (viz komentáře u nich, přenesené doslova).
//!
//! Pravidla kreslení (žádné rozměry natvrdo, žádné unicode symboly,
//! čitelnost před efekty) platí stejně jako v hlavičce `GlucoBiteDraw`.
module GlucoBiteDrawFg {

    function textFont(dc as Graphics.Dc, maxH as Lang.Number) as Graphics.FontType {
        return GlucoBiteDraw.pickFont(dc, maxH, [
            Graphics.FONT_LARGE,
            Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL,
            Graphics.FONT_TINY,
            Graphics.FONT_XTINY
        ]);
    }

    // ── Okraje ───────────────────────────────────────────────────────────────

    //! Základní vodorovný okraj obrazovky.
    //!
    //! ⚠️ NA KULATÉM DISPLEJI VÍC. Venu Sq 2 je hranatý a použitelná šířka se
    //! rovná šířce displeje; na fēnixu je to kruh a u horního i dolního okraje
    //! zbývá z řádku podstatně míň. Přesný výpočet tětivy dělá `inset()` —
    //! tohle je jen bezpečnější výchozí hodnota, ze které `inset` vychází.
    function basePad(dc as Graphics.Dc) as Lang.Number {
        var w = dc.getWidth();
        var p = _isRound() ? (w * 0.11).toNumber() : (w * 0.06).toNumber();
        if (p < 6) { p = 6; }
        return p;
    }

    // ── ⭐⭐ SVISLÝ ROZSAH OBSAHU — W39 (2026-09-03) ─────────────────────────
    //
    // 🔴 CO SE NAŠLO. `inset()` počítal tětivu správně už od 27. 8., jenže
    // hlavní obrazovka mu dávala takové `y`, že správná odpověď byla „skoro
    // nula". Rozvržení totiž drželo DVĚ ČÍSLA ZE ČTVERCOVÉHO DISPLEJE:
    //     y0      = 4 % výšky          (první řádek = hlavička)
    //     footerY = h - vyska - 2      (patička 2 px nade dnem)
    // Na hranatém Venu Sq 2 je to v pořádku — tam je řádek u kraje stejně
    // široký jako uprostřed. Na KRUHU je 2 px nade dnem tětiva široká
    // ~2*sqrt(2*r), tedy u 416px displeje **~58 px** — a po přičtení okraje
    // vyšla `inset()` na strop `w/2 - 4`, takže na patičku zbylo **~8 px**.
    // `fitText` z toho udělá prázdný řetězec → ⛔ PATIČKA SE NEVYKRESLÍ VŮBEC.
    //
    // ⚠️⚠️ PROČ TO JE ZÁVADA, NE KOSMETIKA. Patička je JEDINÉ místo, kde je
    // napsáno, co udělá tlačítko START („vyber: obnovit", „vyber: odparovat",
    // „vyber: potvrdit ucet"). Na fēnixu 8 se ovládá výhradně tlačítky —
    // uživatel by tam měl funkční tlačítka a ⛔ žádnou nápovědu, co dělají.
    // Přesně podle pravidla z `activate()`: akce, kterou není vidět, je pro
    // uživatele stejná jako žádná. Totéž nahoře: hlavička („Glykemie 1/19")
    // by na 416px kruhu dostala ~70 px a zbylo by z ní jen číslo stránky.
    //
    // ⭐ ŘEŠENÍ: obsah na kulatém displeji ZAČÍNÁ NÍŽ A KONČÍ VÝŠ. Tětiva se
    // tím posune do míst, kde je široká. ⛔ Neřeší se to menším písmem ani
    // rolováním — stejné pravidlo jako u `+N dalsi` ve W37.
    //
    // ⛔ NA HRANATÉM DISPLEJI SE NEMĚNÍ ANI PIXEL. Obě funkce vracejí přesně
    // to, co bylo natvrdo v `GlucoBiteWidgetView.onUpdate` — Venu Sq 2 je
    // jediné fyzicky ověřené zařízení a tenhle commit se ho nesmí dotknout.
    //
    // ⛔⛔ NEVOLAT Z `GlucoBiteGlanceView`. Stejně jako `inset()` tyhle funkce
    // předpokládají, že `dc` je CELÝ displej. Glance dostane úzký proužek
    // uprostřed a `dc.getHeight()` je tam výška proužku, ⛔ ne průměr kruhu —
    // výpočet by vyšel nesmyslně. Glance kreslí uprostřed displeje, kde je
    // tětiva nejširší, a vystačí si s `basePad()`.

    //! První `y`, na které se smí kreslit obsah.
    function topY(dc as Graphics.Dc) as Lang.Number {
        var h = dc.getHeight();
        // 13 % vs 4 %: u 416px kruhu se tím tětiva hlavičky zvedne
        // ze ~160 px na ~280 px.
        return _isRound() ? (h * 0.13).toNumber() : (h * 0.04).toNumber();
    }

    //! `y`, na kterém začíná patička o výšce `rowH` (poslední kreslený řádek).
    function footerTop(dc as Graphics.Dc, rowH as Lang.Number) as Lang.Number {
        var h = dc.getHeight();
        // ⭐ #15 (27. 10. 2026, simulátor SDK 9.2.0): Venu X1 (448×486, hranatý
        // s velkými zaoblenými rohy) měl patičku 2 px nade dnem ⇒ „vyber:
        // obnovit" / „dalsi >" useknuté rohem displeje. Na vysokém hranatém
        // displeji (h ≥ 400) se patička zvedne o h/32 (486 ⇒ 15 px).
        // ⛔ Venu Sq 2 (h = 360) beze změny — práh podle výšky, ⛔ ne seznam modelů.
        if (!_isRound()) { return h - rowH - (h >= 400 ? h / 32 : 2); }
        // Spodek patičky na 90 % výšky, ⛔ ne 2 px nade dnem.
        return (h * 0.90).toNumber() - rowH;
    }

    // ── Ikonky stavu ─────────────────────────────────────────────────────────

    //! Fajfka „funguje to". Kreslená, ne znak `✓`.
    function checkMark(dc as Graphics.Dc, cx as Lang.Number, cy as Lang.Number,
                       r as Lang.Number, color as Lang.Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(r < 6 ? 2 : 3);
        dc.drawLine(cx - r, cy, cx - r / 3, cy + r);
        dc.drawLine(cx - r / 3, cy + r, cx + r, cy - r);
        dc.setPenWidth(1);
    }

    //! Křížek „nefunguje".
    function crossMark(dc as Graphics.Dc, cx as Lang.Number, cy as Lang.Number,
                       r as Lang.Number, color as Lang.Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(r < 6 ? 2 : 3);
        dc.drawLine(cx - r, cy - r, cx + r, cy + r);
        dc.drawLine(cx + r, cy - r, cx - r, cy + r);
        dc.setPenWidth(1);
    }

    //! Vykřičník v kolečku — „pozor, ale nespadlo to".
    function warnMark(dc as Graphics.Dc, cx as Lang.Number, cy as Lang.Number,
                      r as Lang.Number, color as Lang.Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawLine(cx, cy - r, cx, cy + r / 3);
        dc.fillRectangle(cx - 1, cy + r - 2, 2, 2);
        dc.setPenWidth(1);
    }

    // ── Text ─────────────────────────────────────────────────────────────────

    //! Rozlámání textu na řádky podle skutečné šířky. Dělí se po slovech;
    //! slovo delší než řádek se nechá přetéct (radši nečitelně než zmizet).
    function wrap(dc as Graphics.Dc, text as Lang.String,
                  font as Graphics.FontType, maxW as Lang.Number) as Lang.Array {
        var lines = [];
        var words = _split(text, " ");
        var current = "";
        for (var i = 0; i < words.size(); i += 1) {
            var word = words[i] as Lang.String;
            var candidate = current.equals("") ? word : current + " " + word;
            if (dc.getTextWidthInPixels(candidate, font) <= maxW) {
                current = candidate;
            } else {
                if (!current.equals("")) { lines.add(current); }
                current = word;
            }
        }
        if (!current.equals("")) { lines.add(current); }
        return lines;
    }

    //! Vykreslí zabalený text na střed, vrátí y pod posledním řádkem.
    //!
    //! ═══ ⭐⭐ W40 (2026-09-03): ODSTAVEC SE NA KRUHU ZÚŽÍ SÁM ═══
    //!
    //! 🔴 CO SE NAŠLO. `centeredParagraph` má **29 volání** napříč widgetem
    //! (13× hlavní obrazovka, 15× diagnostika, 1× tady) a jako JEDINÁ kreslicí
    //! funkce v projektu ⛔ **nepočítala tětivu vůbec** — brala `maxW`, které
    //! jí volající spočítal z konstantního okraje (`w - 2 * basePad`).
    //! W39 to vědomě nechal být s odůvodněním „přepsat 25 volání naslepo je
    //! víc rizika než užitku". ⭐ To odůvodnění platí — ⛔ ale závěr byl
    //! zbytečný: nemuselo se přepsat ani JEDNO volání. Šířku si umí zúžit
    //! sama funkce, protože jako jediná ví, kolik řádků z textu vyjde.
    //!
    //! ⭐ JAK. Nejdřív se text zabalí do `maxW` → z počtu řádků vyjde VÝŠKA
    //! bloku → `inset()` s touhle výškou vrátí odsazení pro jeho **nejhorší
    //! okraj** → když je užší, zabalí se znovu. Nejvýš tři průchody: každé
    //! zúžení může přidat řádek, ale posloupnost je klesající a shora omezená,
    //! takže se ⛔ nezacyklí. Je to přesně ten postup, kterým W39 srovnal graf
    //! (sparkline) — jen aplikovaný na text.
    //!
    //! ⛔⛔ NA HRANATÉM DISPLEJI SE NEPROVEDE ANI JEDNA INSTRUKCE NAVÍC.
    //! Celý blok je za `_isRound()`. Venu Sq 2 dostane bajt za bajt totéž
    //! rozvržení jako v 1.15.0 — je to jediné fyzicky ověřené zařízení.
    //!
    //! ⛔⛔ NEVOLAT Z GLANCE. Stejně jako `inset()`/`topY()`/`footerTop()`
    //! tahle funkce od téhle chvíle předpokládá, že `dc` je CELÝ displej.
    //! ✅ Ověřeno 3. 9. 2026: `GlucoBiteGlanceView` ji nevolá (a nevolá ani
    //! `wrap`) — glance si vystačí s `rowEnds` a `fitFont`. ⛔ Ať to tak
    //! zůstane.
    function centeredParagraph(dc as Graphics.Dc, cx as Lang.Number, y as Lang.Number,
                               text as Lang.String, font as Graphics.FontType,
                               maxW as Lang.Number, color as Lang.Number) as Lang.Number {
        var lh = dc.getFontHeight(font);
        var boxW = maxW;

        if (_isRound()) {
            var scr = dc.getWidth();
            // Okraj, se kterým volající počítal — z něj `inset()` vychází jako
            // ze spodní meze. ⚠️ `maxW` může být (teoreticky) širší než displej.
            var pad0 = (scr - maxW) / 2;
            if (pad0 < 0) { pad0 = 0; }
            for (var pass = 0; pass < 3; pass += 1) {
                var n = wrap(dc, text, font, boxW).size();
                if (n < 1) { n = 1; }
                var p = inset(dc, y, n * lh, pad0);
                var avail = scr - 2 * p;
                // ⛔ Pojistka proti nule: `inset()` má strop `w/2 - 4`, takže
                // v degenerovaném případě (odstavec těsně u okraje displeje)
                // by vyšlo ~8 px a `wrap` by vrátil samé přetečené řádky.
                // Radši ošklivě přes okraj než prázdno — text je informace.
                if (avail < 16) { avail = 16; }
                if (avail >= boxW) { break; }
                boxW = avail;
            }
        }

        var lines = wrap(dc, text, font, boxW);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i += 1) {
            dc.drawText(cx, y, font, lines[i] as Lang.String,
                Graphics.TEXT_JUSTIFY_CENTER);
            y += lh;
        }
        return y;
    }

    //! Vrátí `text` bez `prefix`, nebo prázdný řetězec, když předpona nesedí.
    //! ⚠️ `substring` vrací `String or Null` a překladač si ne-null neodvodí —
    //! proto lokální kopie a testy, ne řetězení volání.
    function _stripPrefix(text as Lang.String,
                          prefix as Lang.String) as Lang.String {
        if (text.length() <= prefix.length()) { return ""; }
        var head = text.substring(0, prefix.length());
        if (head == null) { return ""; }
        if (!(head as Lang.String).equals(prefix)) { return ""; }
        var tail = text.substring(prefix.length(), text.length());
        if (tail == null) { return ""; }
        return tail as Lang.String;
    }

    //! `String.split` v Monkey C nemá jednotné chování napříč verzemi SDK,
    //! proto vlastní dělení — ukecanější, zato jisté.
    function _split(text as Lang.String, sep as Lang.String) as Lang.Array {
        var out = [];
        var rest = text;
        while (true) {
            var idx = rest.find(sep);
            if (idx == null) { break; }
            var head = rest.substring(0, idx);
            var tail = rest.substring(idx + sep.length(), rest.length());
            if (head == null || tail == null) { break; }
            if (!head.equals("")) { out.add(head); }
            rest = tail;
        }
        if (!rest.equals("")) { out.add(rest); }
        return out;
    }

    //! Řádek „popisek vlevo — hodnota vpravo" v pruhu širokém `w` od `x`.
    //! Vrací y POD řádkem (může jich být víc než jeden — viz pořadí ústupků).
    function labelValue(dc as Graphics.Dc, x as Lang.Number, w as Lang.Number,
                        y as Lang.Number, font as Graphics.FontType,
                        label as Lang.String, value as Lang.String,
                        labelColor as Lang.Number,
                        valueColor as Lang.Number) as Lang.Number {
        var lh = dc.getFontHeight(font);
        var right = x + w;
        var lw = dc.getTextWidthInPixels(label, font);
        var vw = dc.getTextWidthInPixels(value, font);

        // 0. Vejde se to tak, jak je.
        if (lw + GlucoBiteDraw.ROW_GAP + vw <= w) {
            dc.setColor(labelColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, label, Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, y, font, value, Graphics.TEXT_JUSTIFY_RIGHT);
            return y + lh;
        }

        // 3. Sama hodnota je delší než řádek → popisek nahoru, hodnota zalomená
        //    pod něj. Typicky dlouhá chybová hláška („Neni BLE spojeni…").
        if (vw > w) {
            dc.setColor(labelColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, label, Graphics.TEXT_JUSTIFY_LEFT);
            y += lh;
            var lines = wrap(dc, value, font, w);
            dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
            for (var i = 0; i < lines.size(); i += 1) {
                dc.drawText(right, y, font, lines[i] as Lang.String,
                    Graphics.TEXT_JUSTIFY_RIGHT);
                y += lh;
            }
            return y;
        }

        // 1. Zkrácený popisek — ale jen když z něj zbude aspoň něco čitelného.
        var shortLabel = GlucoBiteDraw.fitText(dc, label, font, w - vw - GlucoBiteDraw.ROW_GAP);
        if (shortLabel.length() >= 4) {
            dc.setColor(labelColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, shortLabel, Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(right, y, font, value, Graphics.TEXT_JUSTIFY_RIGHT);
            return y + lh;
        }

        // 2. Dva řádky.
        dc.setColor(labelColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, label, Graphics.TEXT_JUSTIFY_LEFT);
        y += lh;
        dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(right, y, font, value, Graphics.TEXT_JUSTIFY_RIGHT);
        return y + lh;
    }

    //! Dvojice textů vycentrovaná JAKO CELEK (např. „mmol/L  pred 4 min").
    //! Vrací výšku řádku.
    function pairCentered(dc as Graphics.Dc, cx as Lang.Number, y as Lang.Number,
                          font as Graphics.FontType,
                          left as Lang.String, right as Lang.String,
                          leftColor as Lang.Number, rightColor as Lang.Number,
                          maxW as Lang.Number) as Lang.Number {
        var lh = dc.getFontHeight(font);
        var rw = dc.getTextWidthInPixels(right, font);
        var l = left;
        var lw = dc.getTextWidthInPixels(l, font);
        if (lw + GlucoBiteDraw.ROW_GAP + rw > maxW) {
            l = GlucoBiteDraw.fitText(dc, left, font, maxW - rw - GlucoBiteDraw.ROW_GAP);
            lw = l.equals("") ? 0 : dc.getTextWidthInPixels(l, font);
        }
        if (l.equals("")) {
            dc.setColor(rightColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, font, right, Graphics.TEXT_JUSTIFY_CENTER);
            return lh;
        }
        var total = lw + GlucoBiteDraw.ROW_GAP + rw;
        var sx = cx - total / 2;
        dc.setColor(leftColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(sx, y, font, l, Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(rightColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(sx + lw + GlucoBiteDraw.ROW_GAP, y, font, right, Graphics.TEXT_JUSTIFY_LEFT);
        return lh;
    }

    //! Patička: vlevo AKCE, vpravo navigace.
    //!
    //! ⛔ Když se oba texty nevejdou, ustoupí NAVIGACE a akce se vycentruje.
    //! Radši jedna čitelná nápověda než dvě slepené („stisk: obnovidolu: stav").
    //! Číslo stránky nahoře řekne o navigaci to podstatné i tak.
    function footerHints(dc as Graphics.Dc, x as Lang.Number, w as Lang.Number,
                         y as Lang.Number, action as Lang.String,
                         nav as Lang.String) as Void {
        var font = Graphics.FONT_XTINY;
        dc.setColor(GlucoBiteDraw.C_DIM, Graphics.COLOR_TRANSPARENT);

        if (action.equals("")) {
            if (!nav.equals("")) {
                dc.drawText(x + w, y, font, GlucoBiteDraw.fitText(dc, nav, font, w),
                    Graphics.TEXT_JUSTIFY_RIGHT);
            }
            return;
        }

        var aw = dc.getTextWidthInPixels(action, font);
        var nw = dc.getTextWidthInPixels(nav, font);
        if (nav.equals("") || aw + GlucoBiteDraw.ROW_GAP * 2 + nw > w) {
            // ⭐⭐ W40: KDYŽ SE AKCE NEVEJDE CELÁ, USTOUPÍ ⛔ PŘEDPONA „vyber: ",
            // ⛔ ne podstatné jméno.
            //
            // 🔴 Proč to vzniklo: patička na kulatém displeji je nejužší řádek
            // na obrazovce. Dopočet pro nejmenší cílový model
            // (fēnix 8 Solar 47 mm, **260×260**, `FONT_XTINY` 21 px — obojí
            // z device reference Garminu, staženo 3. 9. 2026) dává na patičku
            // ~128 px. „vyber: potvrdit ucet" je v tom písmu ~200 px, takže
            // `fitText` z toho udělal **„vyber: potv."** — ⛔ zbyl návod
            // k ovládání a zmizelo, CO se vlastně potvrzuje.
            // ⭐ „potvrdit ucet" je informace; „vyber:" je jen sloveso, které
            // uživatel po prvním použití widgetu stejně zná.
            //
            // ⚠️ Toho posledního se to týká nejvíc: „vyber: potvrdit ucet" je
            // JEDINÁ cesta ze stavu „Cekam na potvrzeni", tedy z dokončení
            // párování — a na fēnixu 8 se ovládá výhradně tlačítky.
            //
            // ⛔ Na Venu Sq 2 se ⛔ NIC nemění, dokud se text vejde: celá
            // větev se spustí až ve chvíli, kdy by `fitText` stejně sekal.
            var act = action;
            if (aw > w) {
                var stripped = _stripPrefix(act, "vyber: ");
                if (!stripped.equals("")
                        && dc.getTextWidthInPixels(stripped, font) <= w) {
                    act = stripped;
                }
            }
            dc.drawText(x + w / 2, y, font, GlucoBiteDraw.fitText(dc, act, font, w),
                Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        dc.drawText(x, y, font, action, Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(x + w, y, font, nav, Graphics.TEXT_JUSTIFY_RIGHT);
    }

    // ── Sparkline ────────────────────────────────────────────────────────────

    //! Jednoduchý graf posledních hodin.
    //!
    //! `vals` je pole hodnot ve stejné jednotce jako prahy; `null` uvnitř
    //! znamená MEZERU V DATECH a čára se v ní přeruší.
    //! ⛔ Mezera se NESPOJUJE rovnou čarou — vypadalo by to jako měření,
    //! které neproběhlo.
    function sparkline(dc as Graphics.Dc, x as Lang.Number, y as Lang.Number,
                       w as Lang.Number, h as Lang.Number, vals as Lang.Array,
                       low as Lang.Float, high as Lang.Float) as Void {
        if (vals == null || vals.size() < 2 || w <= 4 || h <= 4) { return; }

        // Rozsah osy y: data + cílové pásmo, ať je pásmo vždycky vidět.
        var minV = low;
        var maxV = high;
        var seen = 0;
        for (var i = 0; i < vals.size(); i += 1) {
            var v = _num(vals[i]);
            if (v == null) { continue; }
            seen += 1;
            if (v < minV) { minV = v; }
            if (v > maxV) { maxV = v; }
        }
        if (seen < 2) { return; }

        var span = maxV - minV;
        if (span <= 0.0001) { span = 1.0; }
        // Malý odstup od okrajů, ať se čára nelepí na rám.
        minV = minV - span * 0.08;
        maxV = maxV + span * 0.08;
        span = maxV - minV;

        // Cílové pásmo jako tmavá výplň — orientační bod bez popisků.
        var yHigh = _mapY(high, minV, span, y, h);
        var yLow = _mapY(low, minV, span, y, h);
        dc.setColor(GlucoBiteDraw.C_BAND, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(x, yHigh, w, yLow - yHigh);
        dc.setColor(GlucoBiteDraw.C_LINE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(x, yHigh, x + w, yHigh);
        dc.drawLine(x, yLow, x + w, yLow);

        // Čára. Krok se počítá z počtu bodů, ne z pevné šířky.
        //
        // ⚠️ `hasPrev` MÍSTO `prevX = null` (oprava 2026-08-26).
        // Původně se předchozí bod držel jako nullable a před kreslením se
        // testovalo `if (prevX != null)`. Překladač Monkey C ale z téhle
        // podmínky **neodvodí, že `prevY` je taky ne-null**, a `drawLine`
        // odmítne `Null` v parametrech 1 a 2:
        //   „Invalid 'Null' passed as parameter 1 of type 'PolyType<Number…>'"
        // Souřadnice jsou teď obyčejná čísla a „mám předchozí bod?" nese
        // samostatný boolean. Žádné null, žádné hádání typů.
        var n = vals.size();
        var prevX = 0;
        var prevY = 0;
        var hasPrev = false;
        dc.setPenWidth(2);
        for (var i = 0; i < n; i += 1) {
            var v = _num(vals[i]);
            if (v == null) {
                hasPrev = false;   // mezera v datech → přeruš čáru
                continue;
            }
            var px = x + (w * i) / (n - 1);
            var py = _mapY(v, minV, span, y, h);
            if (hasPrev) {
                dc.setColor(_pointColor(v, low, high), Graphics.COLOR_TRANSPARENT);
                dc.drawLine(prevX, prevY, px, py);
            }
            prevX = px;
            prevY = py;
            hasPrev = true;
        }
        dc.setPenWidth(1);

        // Poslední bod zvýraznit — je to „teď".
        if (hasPrev) {
            dc.fillCircle(prevX, prevY, 3);
        }
    }

    function _pointColor(v as Lang.Float, low as Lang.Float,
                         high as Lang.Float) as Lang.Number {
        if (v < low) { return GlucoBiteDraw.C_LOW; }
        if (v > high) { return GlucoBiteDraw.C_HIGH; }
        return GlucoBiteDraw.C_IN;
    }

    function _mapY(v as Lang.Float, minV as Lang.Float, span as Lang.Float,
                   y as Lang.Number, h as Lang.Number) as Lang.Number {
        var rel = (v - minV) / span;
        if (rel < 0.0) { rel = 0.0; }
        if (rel > 1.0) { rel = 1.0; }
        return y + h - (rel * h).toNumber();
    }

    function _num(v) as Lang.Float or Null {
        if (v instanceof Lang.Float) { return v; }
        if (v instanceof Lang.Number) { return v.toFloat(); }
        if (v instanceof Lang.Double) { return v.toFloat(); }
        return null;
    }

    // ── Tvar displeje ────────────────────────────────────────────────────────

    //! Vodorovný odsazení pro řádek na výšce `y` o výšce `rowH`.
    //!
    //! Na hranatém displeji (Venu Sq 2) je to konstantní okraj. Na kulatém se
    //! počítá tětiva kružnice, aby text u horního a dolního okraje neutekl mimo.
    //! ⚠️ Od 27. 8. 2026 widget cílí i na **fēnix 8**, který je kulatý —
    //! tohle přestalo být pojistka do budoucna a je to ostrá cesta.
    //!
    //! ⚠️ Parametr se jmenuje `minPad`, ne `basePad`. Modul má od téhož dne
    //! i funkci `basePad()` a stejnojmenný parametr by ji zastínil.
    function inset(dc as Graphics.Dc, y as Lang.Number, rowH as Lang.Number,
                   minPad as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (!_isRound()) { return minPad; }

        var r = (w < h ? w : h) / 2.0;
        // Nejhorší (nejvzdálenější od středu) okraj řádku.
        var dyTop = (y - h / 2.0).abs();
        var dyBot = (y + rowH - h / 2.0).abs();
        var dy = dyTop > dyBot ? dyTop : dyBot;
        if (dy >= r) { return (w / 2) - 2; }
        var half = _sqrt(r * r - dy * dy);

        // ⚠️ POLOVIČNÍ PŘÍDAVEK U KRAJE (W39). Původně se k odsazení tětivy
        // přičítal CELÝ `minPad` (11 % šířky na každé straně). Jenže tětiva
        // sama už od okraje displeje odstup drží — u krajních řádků se tak
        // 11 % počítalo DVAKRÁT a řádek se zbytečně dusil.
        // ⛔ Uprostřed displeje se nemění nic: tam je `half ≈ r`, přídavek
        // vyjde menší než `minPad` a pojistka o dva řádky níž ho stejně
        // zvedne zpátky na plný okraj.
        // ⛔ Hranatého displeje se to netýká — ten se vrátil už nahoře.
        var m = minPad / 2;
        if (m < 6) { m = 6; }
        var pad = (w / 2.0) - half + m;
        if (pad < minPad) { pad = minPad; }
        if (pad > w / 2 - 4) { pad = w / 2 - 4; }
        return pad.toNumber();
    }

    // ── ⭐⭐ TVAR DISPLEJE — JEDNO MÍSTO PRAVDY (W40, 2026-09-03) ────────────
    //
    // ⭐ ODKUD JSOU KONSTANTY. `Toybox.System`, sekce `ScreenShape`
    // (https://developer.garmin.com/connect-iq/api-docs/Toybox/System.html,
    // staženo 3. 9. 2026):
    //     SCREEN_SHAPE_ROUND        = 1   (API 1.2.0)
    //     SCREEN_SHAPE_SEMI_ROUND   = 2   (API 1.2.0)
    //     SCREEN_SHAPE_RECTANGLE    = 3   (API 1.2.0)
    //     SCREEN_SHAPE_SEMI_OCTAGON = 4   (API 3.3.0)
    // ⚠️ Všechny čtyři jsou ≤ `minApiLevel` 5.0.0, takže se na ně smí sáhnout.
    //
    // 🪤 CO SE TU OPRAVILO. Do 1.15.0 tahle funkce znala ⛔ JEN `ROUND`.
    // Semi-round (vívoactive 3, FR 235) i semi-octagon (Instinct) se tvářily
    // jako **hranaté** — a hranatá větev ⛔ nepočítá tětivu vůbec, takže by
    // texty u horního a dolního okraje ujely mimo displej. Dnes v manifestu
    // takový model není, ⭐ ale přesně tenhle druh tichého předpokladu je
    // důvod, proč se widget nikdy nepostavil pro nic jiného než Venu Sq 2.
    //
    // ⭐ NEHRANATÝ = POČÍTEJ TĚTIVU. Je to ZÁMĚRNĚ konzervativní: u semi-round
    // a semi-octagon je skutečná plocha o něco ŠIRŠÍ než kruh (mají rovnou
    // bradu / zkosené rohy), takže vyjde odsazení o kus větší, než je nutné.
    // ⛔ Chybějící okraj je vada, přebytečný okraj je jen ošklivost.
    //
    // ⚠️ CACHE. `screenShape` je vlastnost ZAŘÍZENÍ a za běhu se nemění.
    // `getDeviceSettings()` přitom vyrábí nový objekt při každém volání
    // a `inset()` se volá **pro každý řádek** (19 stránek × až 6 řádků).
    // ⛔ Nesmí se cachovat nic, co se mění — tohle se nemění.

    //! 0 = ještě nezjištěno. ⚠️ `SCREEN_SHAPE_*` jsou 1–4, takže 0 je bezpečná
    //! značka „nevím". ⛔ Neinicializovat na `SCREEN_SHAPE_RECTANGLE` — pak by
    //! nešlo poznat „hranatý" od „ještě jsem se nezeptal".
    var _shapeCache = 0;

    function _shape() as Lang.Number {
        if (_shapeCache != 0) { return _shapeCache; }
        // ⛔ Když se tvar zjistit nedá, bere se HRANATÝ — to je chování, které
        // je fyzicky ověřené na Venu Sq 2. Fail-safe je „jako dosud".
        var s = System.SCREEN_SHAPE_RECTANGLE;
        try {
            var ds = System.getDeviceSettings();
            if (ds != null && ds has :screenShape) {
                var raw = ds.screenShape;
                // ⚠️ Ne-null kopie s typovým testem: `screenShape` je
                // netypovaná vlastnost a přiřazení `Null` do `Lang.Number`
                // je přesně to, co typový kontrolor SDK odmítá.
                if (raw instanceof Lang.Number) { s = raw as Lang.Number; }
            }
        } catch (e) {}
        _shapeCache = s;
        return s;
    }

    //! Název tvaru pro diagnostiku (stránka 16/19 „Zarizeni", řádek `Displej`).
    //!
    //! ⚠️⚠️ TOHLE JE JEDINÝ ZDROJ. Do 1.15.0 si `GlucoBiteDiag.displayInfo()`
    //! tvar zjišťoval SÁM a znal jen `SCREEN_SHAPE_ROUND` — takže na
    //! semi-round zařízení by rozvržení počítalo tětivu, ⛔ ale diagnostika
    //! by psala „hranaty". ⭐ Na zařízení, které nikdo z nás nemá v ruce, je
    //! fotka diagnostiky JEDINÝ důkaz — a nesmí lhát.
    function shapeName() as Lang.String {
        var s = _shape();
        if (s == System.SCREEN_SHAPE_ROUND) { return "kulaty"; }
        if (s == System.SCREEN_SHAPE_SEMI_ROUND) { return "polokulaty"; }
        if (s == System.SCREEN_SHAPE_SEMI_OCTAGON) { return "osmiuhelnik"; }
        return "hranaty";
    }

    function _isRound() as Lang.Boolean {
        var s = _shape();
        return s == System.SCREEN_SHAPE_ROUND
            || s == System.SCREEN_SHAPE_SEMI_ROUND
            || s == System.SCREEN_SHAPE_SEMI_OCTAGON;
    }

    //! Newtonova iterace — `Math.sqrt` sice existuje, ale tohle je pár řádků
    //! a nezávisí na tom, co který model umí. Přesnost tu stačí pixelová.
    function _sqrt(v as Lang.Float) as Lang.Float {
        if (v <= 0.0) { return 0.0; }
        var x = v;
        for (var i = 0; i < 12; i += 1) {
            x = 0.5 * (x + v / x);
        }
        return x;
    }
}
