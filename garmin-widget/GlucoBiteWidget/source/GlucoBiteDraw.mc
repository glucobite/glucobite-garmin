import Toybox.Graphics;
import Toybox.Lang;

//! Kreslicí pomůcky sdílené glancí, hlavní obrazovkou i diagnostikou
//! (widget v2, 2026-08-26).
//!
//! PRAVIDLA, KTERÁ SE TU DODRŽUJÍ
//! ------------------------------
//! 1. ⚠️ ŽÁDNÉ ROZMĚRY NATVRDO. Všechno vychází z `dc.getWidth()/getHeight()`.
//!    Venu Sq 2 je hranatý, fēnix 8 kulatý — pevné souřadnice by na kruhu
//!    utekly mimo displej.
//!    🪤 Do W39 tu stálo „240×280". ⛔ Nesouhlasí to s W37, který rozměr
//!    odečetl z FOTEK reálného zařízení a uvádí **320×360**. Číslo tu proto
//!    radši nestojí žádné: ⭐ pravdu říká stránka **16/19 „Zarizeni"**
//!    (`Displej`), která ho čte z `dc` na místě.
//! 1b. ⚠️ A ROZMĚRY NEJSOU JEN ŠÍŘKA. Na kruhu je i SVISLÁ poloha rozměr:
//!    tentýž řádek je uprostřed displeje široký a u kraje skoro nulový.
//!    Viz `topY()` / `footerTop()` / `inset()`.
//! 2. ⚠️ ŽÁDNÉ UNICODE SYMBOLY. Šipka trendu i fajfka se KRESLÍ, nepíšou.
//!    Znak, který ve fontu chybí, se na hodinkách vykreslí jako prázdno nebo
//!    obdélníček — a zrovna šipka trendu je informace, ne ozdoba.
//! 3. Čitelnost před efekty. Hodinky se čtou za pochodu.
//!
//! ═══⭐⭐ ANOTACE `(:glance)` — NESMAZAT (oprava W22, 2026-08-27) ═══
//! Glance je vlastní proces s vlastním, mnohem menším paměťovým rozpočtem.
//! Nahraje se do něj `AppBase` + všechno `(:background)` + všechno `(:glance)`.
//! Tenhle modul glance potřebuje (kreslí jím číslo, šipku i spodní řádek),
//! ⛔ takže bez anotace by v glance procesu **neexistoval** a karta by se
//! nevykreslila vůbec — systém by místo ní ukázal výchozí glance, tedy jen
//! ikonu a jméno „GlucoBite". Přesně tahle vada se objevila ve verzi 1.3.0.
//! ⚠️ `(:glance)` modul NEVYŘAZUJE z otevřeného widgetu — anotovaný kód se
//! nahrává „v glance NEBO v plné aplikaci", takže `GlucoBiteWidgetView`
//! i `GlucoBiteDiag` ho vidí dál.
//! ⛔ Do tohohle modulu se nesmí dostat závislost na neanotovaném kódu.
//! Dnes nezávisí na ničem z projektu — jen na `Graphics` a `Lang`.
//!
//! ═══ ⭐⭐ ROZDĚLENÍ PODLE SCOPE (2026-09-08, po 1.23.0) ═══
//! Tady zůstalo JEN to, co volá glance karta (`GlucoBiteGlanceView`):
//! barvy, fonty, `fitText`, `rowEnds`, šipka trendu a velké číslo s čárkou.
//! Všechno, co používá jen otevřený widget (`inset`, `topY`, `footerTop`,
//! `centeredParagraph`, `wrap`, `labelValue`, `pairCentered`, `footerHints`,
//! `sparkline`, ikonky stavu, tvar displeje…), se přestěhovalo DOSLOVA do
//! `GlucoBiteDrawFg` (neanotovaný = jen plná aplikace). Důvod: glance byla
//! na 97,7 % svého rozpočtu a ~4,1 kB kódu v ní leželo bez užitku.
//! ⛔ Kdo sem přidá funkci, kterou glance nevolá, ať ji dá do `GlucoBiteDrawFg`.
(:glance)
module GlucoBiteDraw {

    // ── Barvy ────────────────────────────────────────────────────────────────
    const C_BG     = 0x000000;
    const C_TEXT   = 0xFFFFFF;
    const C_MUTED  = 0x999999;
    const C_DIM    = 0x555555;
    const C_LINE   = 0x333333;
    const C_IN     = 0x44DD44;  //! v cílovém rozmezí
    const C_LOW    = 0xFF4444;  //! nízká
    const C_HIGH   = 0xFFAA00;  //! vysoká
    const C_STALE  = 0x777777;  //! zastaralé — schválně nevýrazné
    const C_INFO   = 0x55AAFF;
    const C_BAND   = 0x113311;  //! výplň cílového pásma v grafu

    //! Nejmenší přípustná mezera mezi popiskem a hodnotou na jednom řádku.
    //! Viz sekce „Řádky, které se NIKDY nepřekryjí".
    const ROW_GAP = 6;

    //! ⭐ Převod „úrovně důvěryhodnosti" na barvu (1.17.0, 2026-09-07).
    //!
    //! ⚠️ Vzniklo kvůli IOB: pravidlo, KDY je hodnota zastaralá, patří k datům
    //! (`GlucoBiteInfo.iobLine`), ⛔ ne ke kreslení. Jenže barvy vlastní
    //! tenhle modul a datová vrstva na něm ⛔ nesmí viset (do 2026-09-08 to byl
    //! `GlucoBiteCurrent`, který se nahrává do backgroundu, kde žádné
    //! `Graphics` nejsou; `GlucoBiteInfo` je dnes `(:glance)` jako tenhle
    //! modul, ale hranici „data ⛔ neznají barvy" to nemění). ⭐ Proto se mezi
    //! nimi předává ČÍSLO ÚROVNĚ a překlad na barvu je tady.
    //!   0 = normální · 1 = chybí (šedě) · 2 = zastaralé · 3 = neplatné
    function levelColor(level as Lang.Number) as Lang.Number {
        if (level == 1) { return C_DIM; }
        if (level == 2) { return C_HIGH; }
        if (level == 3) { return C_LOW; }
        return C_TEXT;
    }

    // ── Fonty ────────────────────────────────────────────────────────────────

    //! Největší z nabídnutých fontů, který se vejde do výšky `maxH`.
    //! Když se nevejde ani ten nejmenší, vrátí se poslední (menší už není).
    function pickFont(dc as Graphics.Dc, maxH as Lang.Number,
                      fonts as Lang.Array) as Graphics.FontType {
        for (var i = 0; i < fonts.size(); i += 1) {
            var f = fonts[i] as Graphics.FontType;
            if (dc.getFontHeight(f) <= maxH) {
                return f;
            }
        }
        return fonts[fonts.size() - 1] as Graphics.FontType;
    }

    //! Velké číslice. ⚠️ FONT_NUMBER_* obsahují JEN číslice a pár znaků
    //! (`. , : -`) — písmena se jimi kreslit nedají. Jednotka a popisky proto
    //! jdou vždy běžným fontem.
    function bigNumberFont(dc as Graphics.Dc, maxH as Lang.Number) as Graphics.FontType {
        return pickFont(dc, maxH, [
            Graphics.FONT_NUMBER_HOT,
            Graphics.FONT_NUMBER_MEDIUM,
            Graphics.FONT_NUMBER_MILD,
            Graphics.FONT_LARGE,
            Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL,
            Graphics.FONT_TINY,
            Graphics.FONT_XTINY
        ]);
    }


    //! Největší textový font, ve kterém se `text` vejde do `maxW` × `maxH`.
    //!
    //! ⚠️ ROZHODUJE ŠÍŘKA, NE VÝŠKA (oprava 2026-08-27). `textFont` vybírá jen
    //! podle výšky — párovací kód „K7M4-P2XQ" se do FONT_LARGE na 240px displeji
    //! výškově vejde, ale šířkou přeteče mimo obrazovku. Proto se tady měří obojí.
    function fitFont(dc as Graphics.Dc, text as Lang.String,
                     maxW as Lang.Number, maxH as Lang.Number) as Graphics.FontType {
        var fonts = [
            Graphics.FONT_LARGE,
            Graphics.FONT_MEDIUM,
            Graphics.FONT_SMALL,
            Graphics.FONT_TINY,
            Graphics.FONT_XTINY
        ];
        for (var i = 0; i < fonts.size(); i += 1) {
            var f = fonts[i] as Graphics.FontType;
            if (dc.getFontHeight(f) <= maxH
                    && dc.getTextWidthInPixels(text, f) <= maxW) {
                return f;
            }
        }
        return Graphics.FONT_XTINY;
    }


    // ── Barva podle glykémie ─────────────────────────────────────────────────

    //! ⚠️ `value`, `low` i `high` MUSÍ být ve stejné jednotce. Prahy chodí
    //! ze serveru už v jednotce uživatele — hodinky nic nepřepočítávají.
    function glucoseColor(value as Lang.Float or Null,
                          low as Lang.Float, high as Lang.Float,
                          fresh as Lang.Boolean) as Lang.Number {
        if (value == null) { return C_MUTED; }
        // ⛔ Zastaralá hodnota NIKDY nedostane „zdravou" zelenou. Barva je
        // na hodinkách to první, co člověk vidí, a zelená čte jako „klid".
        if (!fresh) { return C_STALE; }
        if (value < low) { return C_LOW; }
        if (value > high) { return C_HIGH; }
        return C_IN;
    }

    // ── Šipka trendu ─────────────────────────────────────────────────────────

    //! Nakreslí šipku trendu se středem v (cx, cy) a poloměrem `r`.
    //! Kreslí se polygonem, ne znakem — viz pravidlo 2 v hlavičce.
    //! `unknown` = otazník, ne šipka. Neznámý trend se nesmí tvářit jako rovný.
    function trendArrow(dc as Graphics.Dc, cx as Lang.Number, cy as Lang.Number,
                        r as Lang.Number, color as Lang.Number,
                        trend as Lang.String or Null) as Void {
        if (trend == null || trend.equals("unknown")) {
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            var f = pickFont(dc, 2 * r, [Graphics.FONT_MEDIUM, Graphics.FONT_SMALL,
                                        Graphics.FONT_TINY, Graphics.FONT_XTINY]);
            dc.drawText(cx, cy, f, "?",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }

        // Otočení bez trigonometrie — pět pevných dvojic (cos, sin).
        // Osa y na displeji roste DOLŮ, proto „nahoru" = záporné y.
        var c = 1.0;
        var s = 0.0;
        if (trend.equals("rising_fast")) { c = 0.0; s = 1.0; }
        else if (trend.equals("rising")) { c = 0.707; s = 0.707; }
        else if (trend.equals("falling")) { c = 0.707; s = -0.707; }
        else if (trend.equals("falling_fast")) { c = 0.0; s = -1.0; }
        // flat → c = 1, s = 0 (šipka doprava)

        // Tvar šipky v jednotkových souřadnicích (x doprava, y dolů).
        var shape = [
            [-1.0, -0.22], [0.25, -0.22], [0.25, -0.60], [1.0, 0.0],
            [0.25, 0.60], [0.25, 0.22], [-1.0, 0.22]
        ];

        var pts = [];
        for (var i = 0; i < shape.size(); i += 1) {
            var x = shape[i][0];
            var y = shape[i][1];
            // rotace proti směru hodinových ručiček v obrazovkových souřadnicích
            var rx = x * c + y * s;
            var ry = -x * s + y * c;
            pts.add([cx + (rx * r).toNumber(), cy + (ry * r).toNumber()]);
        }

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts);
    }


    // ── Řádky, které se NIKDY nepřekryjí ─────────────────────────────────────
    //
    // ⭐ PROČ TOHLE VZNIKLO (2026-08-27)
    // Na screenshotech z Venu Sq 2 se texty slévaly do nečitelné kaše:
    //   „Sluzba bez…pred 2 min", „Odesilani…Sit: -102",
    //   „stisk: obnovidolu: stav", „mmol/pred 2 min".
    // Příčina byla vždycky stejná: popisek se kreslil doleva a hodnota doprava
    // na PEVNÉ pozice, bez jediné kontroly, jestli se mezi ně vejde mezera.
    // Od téhle chvíle se šířka MĚŘÍ (`getTextWidthInPixels`) a když se to
    // nevejde, řádek se rozloží — nikdy se nenechá přetéct.
    //
    // ⚠️ Pořadí ústupků je záměrné a všude stejné:
    //   1. zkrátit POPISEK (nese nejmíň informace),
    //   2. rozdělit na dva řádky,
    //   3. hodnotu zalomit.
    // ⛔ HODNOTA SE NIKDY NEZKRACUJE. Useknuté „6,7" na „6," nebo „-10" místo
    //    „-104" by se dalo přečíst jako úplně jiný údaj.

    //! Zkrátí text tak, aby se vešel do `maxW`; useknutí značí tečka.
    //! Vrátí prázdný řetězec, když ani jedno písmeno s tečkou se nevejde.
    function fitText(dc as Graphics.Dc, text as Lang.String,
                     font as Graphics.FontType, maxW as Lang.Number) as Lang.String {
        if (maxW <= 0) { return ""; }
        if (dc.getTextWidthInPixels(text, font) <= maxW) { return text; }
        var n = text.length();
        while (n > 1) {
            n -= 1;
            var cut = text.substring(0, n);
            // ⚠️ `substring` vrací `String or Null` a překladač si z podmínky
            // sám neodvodí ne-null. Proto lokální ne-null kopie.
            if (cut == null) { return ""; }
            var candidate = (cut as Lang.String) + ".";
            if (dc.getTextWidthInPixels(candidate, font) <= maxW) { return candidate; }
        }
        return "";
    }


    //! Dva konce JEDNOHO řádku tam, kde druhý řádek k dispozici není (glance).
    //! ⚠️ Když se oba nevejdou, ustoupí LEVÝ text. Pravý (stáří hodnoty) je ta
    //! informace, bez které by se stará glykémie tvářila jako čerstvá.
    function rowEnds(dc as Graphics.Dc, x as Lang.Number, w as Lang.Number,
                     y as Lang.Number, font as Graphics.FontType,
                     left as Lang.String, right as Lang.String,
                     leftColor as Lang.Number, rightColor as Lang.Number) as Void {
        var lw = dc.getTextWidthInPixels(left, font);
        var rw = dc.getTextWidthInPixels(right, font);
        var l = left;
        if (lw + ROW_GAP + rw > w) {
            l = fitText(dc, left, font, w - rw - ROW_GAP);
        }
        if (!l.equals("")) {
            dc.setColor(leftColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, y, font, l, Graphics.TEXT_JUSTIFY_LEFT);
        }
        dc.setColor(rightColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + w, y, font, right, Graphics.TEXT_JUSTIFY_RIGHT);
    }


    // ── Velké číslo s českou desetinnou čárkou ───────────────────────────────
    //
    // ⭐ OPRAVA „6 7" MÍSTO „6,7" (2026-08-27)
    // Na hlavní obrazovce se glykémie vykreslovala jako „6 7" — místo čárky
    // mezera. V glance přitom „6,7" bylo správně.
    //
    // PROČ: hlavní obrazovka má na číslo víc místa, takže `bigNumberFont`
    // vybere `FONT_NUMBER_HOT`. Číslicové fonty ale desetinnou ČÁRKU nemají
    // (tečku ano) a chybějící glyf se vykreslí jako prázdno. Glance je nízká,
    // vejde se do ní jen obyčejný textový font — a ten čárku má. Odtud ten
    // rozdíl mezi oběma obrazovkami.
    //
    // ŘEŠENÍ je stejné jako u šipky trendu (pravidlo 2 v hlavičce souboru):
    // znak, na který se nedá spolehnout, se NAKRESLÍ. ⛔ Přepnout na tečku by
    // bylo jednodušší, ale „6.7" není český zápis a v appce ani v reportu se
    // tečka nikde nepoužívá.

    //! Rozdělí „6,7" na [„6", „7"]. Bez čárky vrátí jednoprvkové pole.
    function _commaParts(text as Lang.String) as Lang.Array {
        var idx = text.find(",");
        if (idx == null) { return [text]; }
        var head = text.substring(0, idx);
        var tail = text.substring(idx + 1, text.length());
        if (head == null || tail == null) { return [text]; }
        return [head as Lang.String, tail as Lang.String];
    }

    // ═══ 🔴⭐ ČÁRKA PŘESTALA VYPADAT JAKO ŠIPKA DOLŮ (1.17.0, 2026-09-07) ════
    //
    // 🔴 CO BYLO ŠPATNĚ. Na fotce z Venu Sq 2 (7. 9. 2026, stránka 1/19
    // i glance karta) je glykémie vidět jako **`5▼1 →`**. Ten trojúhelník
    // mezi pětkou a jedničkou ⛔ NENÍ šipka — je to naše nakreslená desetinná
    // čárka. Dopočet ze starých rozměrů:
    //     `_commaUnit = 0,11 × výška fontu`, tvar vysoký `4 ×` jednotku
    //     ⇒ výška čárky ≈ **44 % výšky číslic**
    //     ⇒ sahá ~0,52 výšky fontu **pod střed řádku**, tedy NÍŽ než číslice
    // Opticky z toho nebyla čárka, ale klín mířící dolů — a stál ⛔ **hned
    // vedle skutečné šipky trendu**. `5▼1 →` se dá přečíst jako
    // „5, klesá, 1, rovně". ⛔ U appky o glykémii je záměna šipky za čárku
    // ta nejhorší možná.
    //
    // ⭐ CO SE ZMĚNILO — TŘI ČÍSLA, ŽÁDNÁ JINÁ LOGIKA:
    //   1. **jednotka 0,11 → 0,055** ⇒ čárka je široká ~0,11 výšky fontu
    //      (dřív 0,22) a vysoká ~0,165 (dřív 0,44),
    //   2. **tvar 4 jednotky vysoký → 3** ⇒ sedí na účaří a pod ně visí
    //      jen ocásek (~0,055 výšky fontu místo 0,22),
    //   3. **rozestup se odvázal od velikosti tvaru** — jinak by se s menší
    //      čárkou slepilo „5" a „1" do „51". Drží se na 0,20 výšky fontu
    //      (dřív 0,33), s pojistkou, aby se do něj tvar vždycky vešel.
    // ⛔ Tvar zůstal KONVEXNÍ — `fillPolygon` jiné než konvexní nezaručuje.
    // ⚠️⚠️ Poměry jsou odvozené z fotky, ⛔ ne změřené v pixelech na SDK.
    // ⭐ Ověřit se to dá ⛔ jen další fotkou téže stránky.

    //! Kolik místa zabere nakreslená čárka i s mezerou za ní.
    //! ⚠️ ZÁMĚRNĚ z výšky fontu, ⛔ ne jako násobek `_commaUnit`: rozestup mezi
    //! číslicemi je otázka ČITELNOSTI, ⛔ ne velikosti glyfu. Kdyby na něm visel,
    //! zmenšení čárky by „5,1" slepilo do „51".
    function _commaWidth(dc as Graphics.Dc, font as Graphics.FontType) as Lang.Number {
        var w = (dc.getFontHeight(font) * 0.20).toNumber();
        // Pojistka: mezera nesmí být užší než sám tvar (2 × jednotka) plus
        // jedna jednotka odsazení, jinak by se čárka dotkla další číslice.
        var s = _commaUnit(dc, font);
        if (w < 3 * s) { w = 3 * s; }
        return w;
    }

    //! Základní jednotka tvaru čárky. ⚠️ 0,11 → **0,055** (1.17.0) — rozbor výš.
    function _commaUnit(dc as Graphics.Dc, font as Graphics.FontType) as Lang.Number {
        var s = (dc.getFontHeight(font) * 0.055).toNumber();
        if (s < 2) { s = 2; }
        return s;
    }

    //! Šířka čísla vykresleného přes `bigNumber`.
    function bigNumberWidth(dc as Graphics.Dc, font as Graphics.FontType,
                            text as Lang.String) as Lang.Number {
        var parts = _commaParts(text);
        if (parts.size() < 2) { return dc.getTextWidthInPixels(text, font); }
        return dc.getTextWidthInPixels(parts[0] as Lang.String, font)
            + _commaWidth(dc, font)
            + dc.getTextWidthInPixels(parts[1] as Lang.String, font);
    }

    //! Vykreslí číslo od `x` doprava, svisle vycentrované na `cy`.
    function bigNumber(dc as Graphics.Dc, x as Lang.Number, cy as Lang.Number,
                       font as Graphics.FontType, text as Lang.String,
                       color as Lang.Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var parts = _commaParts(text);
        if (parts.size() < 2) {
            dc.drawText(x, cy, font, text,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var head = parts[0] as Lang.String;
        var tail = parts[1] as Lang.String;
        dc.drawText(x, cy, font, head,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        var hw = dc.getTextWidthInPixels(head, font);
        _drawComma(dc, x + hw, cy, font, color);
        dc.drawText(x + hw + _commaWidth(dc, font), cy, font, tail,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Čárka jako malý čtyřúhelník s ocáskem dolů. Konvexní — `fillPolygon`
    //! jiné než konvexní tvary nezaručuje.
    //!
    //! ⭐ 1.17.0: tvar je nižší a ⭐ SEDÍ NA ÚČAŘÍ. Pod ně visí jen `1 × s`
    //! (dřív `2 × s` při dvojnásobné jednotce, tedy 4× hlouběji) — rozbor
    //! a čísla jsou u `_commaUnit` výš.
    //! ⚠️ Body zůstávají v pořadí, které je konvexní i po zkrácení:
    //!   (0,−2s) → (2s,−2s) → (s,+s) → (0,0)   [relativně k `base`]
    function _drawComma(dc as Graphics.Dc, x as Lang.Number, cy as Lang.Number,
                        font as Graphics.FontType, color as Lang.Number) as Void {
        var s = _commaUnit(dc, font);
        // `TEXT_JUSTIFY_VCENTER` centruje celý řádek včetně dolního přetahu,
        // takže spodek číslic je kousek nad dnem řádku.
        var base = cy + (dc.getFontHeight(font) * 0.30).toNumber();
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [x, base - 2 * s],
            [x + 2 * s, base - 2 * s],
            [x + s, base + s],
            [x, base]
        ]);
    }


}
