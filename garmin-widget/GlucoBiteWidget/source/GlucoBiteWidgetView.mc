import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! HLAVNÍ OBRAZOVKA — devatenáct stránek dat (widget v2, přepis 2026-08-27,
//! rozšíření 2026-08-28 a 2026-08-31).
//!
//! ═══ 🟡 DVANÁCT → DEVATENÁCT (W37, 2026-08-31) ═══
//! Potřetí totéž: majitel poslal fotky se `+ 2 dalsi` a `+ 3 dalsi`.
//! ⛔ Menší písmo ani rolování ⛔ NE — rozdělit. Tentokrát se ale ⭐ **opravil
//! i ten omyl, kvůli kterému se to vracelo**: v komentářích se roky psalo, že
//! se na stránku vejde „~9 řádků". Z fotek se dá dopočítat, že jich je ŠEST.
//! Nové stránky se proto staví na PĚT a šestý slot je rezerva na kulatý
//! fēnix 8. Skutečný rozpočet daného zařízení ⭐ ukazuje stránka „Zdravi"
//! a stejná pojistka hlásí, kdyby se přesto někde něco oříznulo.
//! Seznam stránek a pravidla jsou u konstant `PAGE_*` níž a v `GlucoBiteDiag`.
//!
//! ═══ 🟡 DEVĚT → JEDENÁCT (W30, 2026-08-28) ═══
//! Majitel: *„na strance 7/9 je zase `+ 2 dalsi`"*. Po W27 přibyly denní
//! metriky „Vzdalenost" a „Akt. minuty" a sedm řádků se přestalo vejít.
//! ⛔ Menší písmo ani rolování ⛔ NE — potřetí totéž řešení: **rozdělit**.
//!   * denní metriky → „Denni data" (pohyb) + „Denni data 2" (fyziologie),
//!   * aktivity → „Aktivity" (stav) + „Aktivity 2" (proč se něco nezařadilo).
//! ⚠️ Kdo přidá řádek na kteroukoli stránku, ať OVĚŘÍ, že se pořád vejde —
//! na kulatém fēnixu 8 je u okrajů řádek užší a dlouhá hodnota se rozloží
//! na dva. Rozpočet a pravidla jsou v hlavičce `GlucoBiteDiag`.
//!
//! ═══ CO SE ZMĚNILO 27. 8. 2026 ═══
//! 0. 🟡 **PĚT STRÁNEK → DEVĚT** (druhá vlna téhož dne). Tři z pěti se
//!    nevešly a widget zbytek jen SCHOVAL pod „+3 dalsi" / „+2 dalsi" —
//!    majitel: *„to by chtělo je vidět taky"*. Obsah se rozdělil LOGICKY
//!    (spojení / přenos / chyby / senzory / denní / aktivity / zařízení),
//!    ne mechanicky napůl, a tak, aby se **`+N dalsi` neobjevilo nikde**.
//!    ⛔ ŽÁDNÝ NOVÝ ZPŮSOB OVLÁDÁNÍ: jen víc stránek v TÉŽE smyčce. Rolování
//!    uvnitř stránky nebo druhá osa by na fēnixu 8 (bez dotyku) znamenaly
//!    další, jinak ovládanou obrazovku.
//! 1. **PĚT STRÁNEK MÍSTO DVOU OBRAZOVEK.** Majitel to řekl na rovinu: „data
//!    mám rád, nevadí mi ani 5 obrazovek — abychom se dozvěděli všechno, jak
//!    to funguje". Stránky drží JEDNA view a JEDEN delegát, takže je ovládání
//!    všude stejné a číslo stránky („3/9") vždycky sedí.
//! 2. **OVLÁDÁNÍ TLAČÍTKY.** Cílíme i na fēnix 8, který se ovládá primárně
//!    tlačítky. Navigace proto jede přes `BehaviorDelegate` (`onNextPage` /
//!    `onPreviousPage` / `onSelect` / `onBack`) — Garmin je namapuje na
//!    tlačítka i na dotyk.
//!    🪤 W40: do 1.15.0 tu stálo „fēnix 8 dotyk NEMÁ". ⛔ Je to omyl — dotyk
//!    má, i Solar varianty. Ovládání tlačítky je povinné dál (uživatel si
//!    dotyk může vypnout), ⛔ ale ⛔ ne z tohohle důvodu. Rozbor a zdroje
//!    jsou v hlavičce `GlucoBiteDelegate.mc`.
//!    ⛔ V UI proto nejsou texty typu „táhni prstem"; popisky jsou neutrální.
//! 3. **NIC SE NEPŘEKRÝVÁ.** Popisek a hodnota se měří a rozkládají —
//!    viz `GlucoBiteDrawFg.labelValue` a spol.
//! 4. **„6,7" MÍSTO „6 7".** Číslicové fonty desetinnou čárku nemají; kreslí
//!    se — viz `GlucoBiteDraw.bigNumber`.
//!
//! ═══ ŽELEZNÁ PRAVIDLA ═══
//! ⛔ Widget NIKDY nealarmuje — žádné vibrace, žádné pípání. Alarmy jsou
//!    výhradně na telefonu, ten má spolehlivé doručení a dedup.
//! ⛔ Z widgetu se NIKDY nepočítá dávka inzulínu. IOB je informativní údaj.
//! ⛔ Zastaralá glykémie se nesmí tvářit jako čerstvá (viz `GlucoBiteCurrent`).
//! ⛔ **Bez spárování se glykémie NEZOBRAZÍ VŮBEC** — ani na stránce 1, ani na
//!    statistikách. Stará hodnota z doby, kdy hodinky přístup ještě měly, by
//!    se tvářila jako platná. Platí i pro každou nově přidanou stránku.
//! ⚠️ Žádné rozměry natvrdo — všechno z `dc.getWidth()/getHeight()`.
//!
//! ⚠️ TIR/TAR/TBR, průměr a POČET MĚŘENÍ server posílá **od W20**
//!    (`stats` v odpovědi `/current`), prahy taky. ⛔ GRAF (`series`) zatím
//!    NE — widget ho parsovat umí, ale nedostane ho, a stránka 2 to říká
//!    otevřeně slovem „nedostupne".
//!    ⛔ ZÁMĚRNĚ se nic nedopočítává na hodinkách: vymyšlené TIR by vypadalo
//!    stejně důvěryhodně jako to skutečné.
class GlucoBiteWidgetView extends WatchUi.View {

    // ── Stránky ──────────────────────────────────────────────────────────────
    // ⚠️ Pořadí je od „co chci vidět nejčastěji" k „co řeším, když něco nejde".
    //
    // ⚠️⚠️ KAŽDÁ STRÁNKA SE MUSÍ VEJÍT CELÁ. Když se obsah přestane vejít,
    // ⛔ NEZMENŠOVAT písmo a ⛔ NEZAVÁDĚT rolování — přidat stránku.
    // Rozpad obsahu, rozpočet i pravidla barev jsou v `GlucoBiteDiag`.
    //
    // ═══ 🔴 ROZPOČET: ŠEST ŘÁDKŮ, PLÁNUJ S PĚTI (opraveno W37) ═══
    // Do W37 tu stálo „zhruba devět řádků". ⛔ Byl to odhad a byl špatně:
    // z fotek reálného Venu Sq 2 (7 řádků → 5 + „+2 dalsi") se dopočítá
    // `capacity = 6`. Stránka s velkým stavem nahoře („Spojeni") má PĚT.
    // ⭐ Nové stránky se proto staví na PĚT řádků včetně legendy — šestý slot
    // je rezerva na kulatý fēnix 8, kde je řádek u okrajů užší
    // (`GlucoBiteDrawFg.inset`) a dlouhá hodnota se rozloží na dva.
    // ⭐ Skutečné číslo pro DANÉ zařízení ukazuje stránka „Zdravi" („Vejde se").
    //
    // ═══ ⭐⭐ PĚT PLATÍ I NA KULATÉM — ROZHODNUTO W40 (2026-09-03) ═══
    //
    // Otázka zněla: na kruhu se vejde míň řádků, ⭐ nemá se tedy rozpočet
    // snížit (a stránky předem rozdělit)? ⛔ NE. Odůvodnění, ať to nikdo
    // nemusí řešit znovu:
    //
    // 1. ⛔ JEDNO ČÍSLO NEMŮŽE PLATIT PRO ŠEST ZAŘÍZENÍ. Cíle jdou od
    //    **260×260** (fēnix 8 Solar 47 mm) po **454×454** (fēnix 8 47 mm) —
    //    to je 3× plocha. Snížit rozpočet na ten nejmenší by z 19 stránek
    //    udělalo ~25 a ⛔ potrestalo by to zrovna velké modely, kde je místa
    //    nejvíc. A víc stránek = víc stisků tlačítka ⛔ přesně na zařízení,
    //    které se ovládá tlačítky.
    //
    // 2. ⭐⭐ NA KRUHU NENÍ HLAVNÍ RIZIKO „MÍŇ SLOTŮ", ALE ZALOMENÍ ŘÁDKU.
    //    Slotů je na 454px kruhu naopak VÍC než na Venu Sq 2. Co se rozbíjí,
    //    je jednotlivý řádek: u okraje je tětiva užší, `labelValue` ho
    //    rozloží na dva a rozpočet přeteče. ⛔ To se rozdělením stránky
    //    NEOPRAVÍ — zalomí se stejně, jen o stránku vedle. Závisí to na
    //    DATECH (dlouhý `user_hint`, dlouhá chybová hláška), ⛔ ne na tom,
    //    kolik řádků stránka má.
    //
    // 3. ⭐ POJISTKA UŽ EXISTUJE A JE MĚŘENÁ, ⛔ ne odhadnutá. `drawRows`
    //    počítá kapacitu z `dc` na místě, přetečení hlásí ČERVENĚ
    //    („! chybi N radku“) a ⭐ ZAPÍŠE ho (`_noteOverflow`) — stránka
    //    „Zdravi" pak řekne i to, NA KTERÉ stránce se to stalo. Tichá ztráta
    //    se tím mění na závadu, kterou tester vyfotí.
    //
    // 4. ⛔ NIKDO Z NÁS FĒNIX 8 NEMÁ. Rozdělit naslepo všech 19 stránek by
    //    znamenalo velký zásah do ⛔ jediného fyzicky ověřeného zařízení
    //    (Venu Sq 2, majitel ho používá denně) kvůli displeji, který nikdo
    //    neviděl. ⭐ To je špatný poměr rizika a užitku.
    //
    // ⭐ POSTUP JE TEDY: rozpočet zůstává **5**, zařízení si skutečné číslo
    // změří samo a řekne ho na stránce 17/19 — a **teprve podle fotky od
    // testera** se rozdělí ta stránka, která se opravdu nevešla.
    // ⛔ Ani pak ⛔ nezmenšovat písmo a ⛔ nezavádět rolování.
    //
    // ═══ 🟡 12 → 19 STRÁNEK (W37, 2026-08-31) ═══
    // Majitel poslal fotky se `+ 2 dalsi` („Zarizeni") a `+ 3 dalsi`
    // („Spotreba") a napsal: *„asi musíme 12 obrazovek ještě rozšířit"*.
    // Rozdělilo se VŠECHNO, co bylo přes rozpočet nebo těsně pod ním — ne jen
    // ty dvě stránky z fotek:
    //   * statistiky → rozdělení celku (sloupce, graf) / čísla,
    //   * spojení → stav + účet / „kdy naposledy",
    //   * přenos → co se veze / co se ztratilo (kumulativní počítadla),
    //   * chyby → co platí teď / co už neplatí,
    //   * aktivity 2 → chybějící pole / sport, vzdálenost a fronta,
    //   * zařízení → co to je / ⭐ jestli to funguje („Zdravi"),
    //   * spotřeba → kolik to stojí / za co se to utratilo („Radio").
    // ⛔ ŽÁDNÝ NOVÝ ZPŮSOB OVLÁDÁNÍ — jen víc stránek v TÉŽE smyčce.
    const PAGE_GLUCOSE  = 0;   //!  1/19 glykémie, trend, IOB, graf
    const PAGE_STATS    = 1;   //!  2/19 TIR — rozdělení celku + graf
    const PAGE_STATS2   = 2;   //!  3/19 hypo, průměr, počet měření
    const PAGE_STATUS   = 3;   //!  4/19 spojení + účet, odpárování
    const PAGE_RECENT   = 4;   //!  5/19 kdy naposledy odešlo / běželo / stáhlo
    const PAGE_TRANSFER = 5;   //!  6/19 fronta, velikost dávky, režim
    const PAGE_LOSSES   = 6;   //!  7/19 ztráty od instalace (kumulativní)
    const PAGE_ERRORS   = 7;   //!  8/19 chyby, které platí TEĎ
    const PAGE_ERRORS2  = 8;   //!  9/19 vyřešené chyby (šedě, s časem)
    const PAGE_SENSORS  = 9;   //! 10/19 metriky ze SensorHistory
    const PAGE_DAILY    = 10;  //! 11/19 denní metriky — pohyb
    const PAGE_DAILY2   = 11;  //! 12/19 denní metriky — fyziologie
    const PAGE_ACTS     = 12;  //! 13/19 aktivity — stav sběru
    const PAGE_ACTS2    = 13;  //! 14/19 aktivity — chybějící pole
    const PAGE_ACTS3    = 14;  //! 15/19 aktivity — sport, vzdálenost, fronta
    const PAGE_DEVICE   = 15;  //! 16/19 verze, model, displej, Connect IQ
    //! ⭐⭐ 17/19 ZDRAVÍ — glance, síť z glance, timer sběru (W36)
    //! a ⭐ pojistka „vejde se všechno na stránky?" (W37).
    const PAGE_HEALTH   = 16;
    //! ⭐⭐ 18/19 SPOTŘEBA — baterie, doba měření, probuzení, rádio celkem.
    //!
    //! ═══ 11 → 12 STRÁNEK (W33, 2026-08-28) ═══
    //! Majitel: *„zdá se mi, že hodinky se teď RAZANTNĚ rychleji vybíjejí"* —
    //! a ⛔ neměl jak zjistit, jestli jakákoli oprava zabrala. Dojem proti
    //! dojmu se nedá vyhrát; tahle stránka z toho dělá čísla, která jdou
    //! porovnat před/po.
    const PAGE_BATTERY  = 17;
    //! ⭐⭐ 19/19 RÁDIO — rozpad oken (odeslano / stazeno / z glance) a ⭐ kolik
    //! se jich ušetřilo (`Prilozeno`). ⚠️ Právě tenhle rozpad se do W37
    //! schovával pod `+ 3 dalsi`, takže po opravě W35 nebylo vidět, jestli
    //! zabrala — tedy přesně to, kvůli čemu měření vzniklo.
    const PAGE_RADIO    = 18;
    const PAGE_COUNT    = 19;

    private var _fetcher as GlucoBiteFetcher;
    private var _page as Lang.Number;
    private var _metrics as Lang.Array or Null;

    function initialize() {
        View.initialize();
        _fetcher = new GlucoBiteFetcher();
        _page = PAGE_GLUCOSE;
        _metrics = null;
    }

    // ⭐ 2026-09-08: `fetcher()` a `page()` odstraněny — mrtvý kód (skript přes
    // všechny `.mc` nenašel jediné volání; delegát i diagnostika dostávají
    // `_fetcher` parametrem). Pravidlo „jedna sdílená instance, dvě paralelní
    // stahování by na Venu Sq 2 shodila BLE" platí dál — instance je jen jedna.

    function onLayout(dc as Graphics.Dc) as Void {
    }

    function onShow() as Void {
        // ⭐⭐ ÚPLNĚ NEJDŘÍV: POTVRZENÍ ÚČTU (P0 oprava 2026-08-27).
        //
        // Když token dorazil v BACKGROUND CYKLU (nebo při minulém otevření),
        // leží NEPOUŽITÝ v `pair_pending_token` a čeká, až uživatel na
        // HODINKÁCH odsouhlasí, s jakým účtem se to páruje. Tohle je jediné
        // místo, kde se na to jde zeptat: `GlucoBitePairing` běží i v background
        // service a ⛔ nesmí se tam sáhnout na `WatchUi`.
        //
        // ⛔ Když se dialog otevře, `onShow` KONČÍ. Párovat dál nemá smysl
        // (kód už server spotřeboval) a stahovat data taky ne (token ještě
        // neplatí — a dokud ho uživatel nepotvrdí, ani platit nemá).
        //
        // ⚠️ Nehrozí smyčka: po odpovědi se dialog zavře, zavolá se znovu
        // `onShow`, ale odložený token už je buď použitý, nebo zahozený.
        if (_askPairConfirm()) { return; }

        // ⭐ PÁROVÁNÍ MÁ PŘEDNOST (2026-08-26) — a tohle je jeho PRIMÁRNÍ
        // MÍSTO V POPŘEDÍ.
        //
        // PROČ PRÁVĚ TADY, a ne v `AppBase.onStart()`: `onStart` běží i pro
        // GLANCE a glance ⛔ nesmí volat síť. `onShow` plné obrazovky je
        // naopak jednoznačný okamžik „uživatel otevřel widget".
        //
        // `tryPair` si sám hlídá zámek i cooldown, takže rychlé zavření
        // a otevření widgetu nespustí sérii requestů.
        //
        // ⚠️ `onShow` se volá i po zavření potvrzovacího dialogu (odpárování).
        // Číslo stránky se tu ZÁMĚRNĚ neresetuje — uživatel by se po potvrzení
        // ocitl jinde, než kde tlačítko zmáčkl.
        try {
            GlucoBitePairing.enableForeground();
            GlucoBitePairing.tryPair(false);
            // ⭐ Tikání pro OTOČENÉ PÁROVÁNÍ (2026-08-27): doptává se serveru,
            // jestli už uživatel kód v appce potvrdil, a překresluje odpočet
            // platnosti. Spouští se JEN odsud (plná obrazovka), ⛔ nikdy
            // z glance, a samo se zastaví, jakmile je spárováno.
            GlucoBitePairPoll.start();
        } catch (e) {
            // Párování nikdy nesmí zabránit zobrazení widgetu.
        }

        // Otevření widgetu = dobrý okamžik na čerstvá data. `refresh` si sám
        // hlídá minimální rozestup.
        // ⛔ Ne ale během párování — viz `_pairingBusy`.
        if (_pairingBusy()) { return; }
        _fetcher.refresh(false);
    }

    function onHide() as Void {
        // ⚠️ POVINNÉ: běžící timer by po zavření widgetu držel procesor
        // a překresloval obrazovku, kterou nikdo nevidí. Rozdělané párování
        // se neztratí — dokončí ho background cyklus nebo příští otevření.
        try { GlucoBitePairPoll.stop(); } catch (e) {}
    }

    // ═══ Ovládání ═══════════════════════════════════════════════════════════
    // ⚠️ Volá `GlucoBiteDelegate`. Tady je jen chování, ne mapování tlačítek —
    // to dělá `WatchUi.BehaviorDelegate` a je společné pro dotyk i tlačítka.

    function nextPage() as Void {
        _page = (_page + 1) % PAGE_COUNT;
        WatchUi.requestUpdate();
    }

    function prevPage() as Void {
        _page = (_page + PAGE_COUNT - 1) % PAGE_COUNT;
        WatchUi.requestUpdate();
    }

    //! Zpět: z libovolné stránky nejdřív na první, teprve z ní ven z widgetu.
    //! Vrací `true`, když si stisk vzala obrazovka (widget se nezavírá).
    //!
    //! PROČ: na páté stránce je „zpět" nejbližší cesta zpátky ke glykémii.
    //! Zavřít widget omylem uprostřed prohlížení dat by bylo otravné.
    function goBack() as Lang.Boolean {
        if (_page != PAGE_GLUCOSE) {
            _page = PAGE_GLUCOSE;
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    //! Akce aktuální stránky (tlačítko START / potvrzení / dotyk doprostřed).
    //! ⚠️ Co dělá, je na každé stránce napsané v patičce — akce, kterou není
    //! vidět, je pro uživatele stejná jako žádná.
    function activate() as Lang.Boolean {
        if (_page == PAGE_GLUCOSE || _page == PAGE_STATS
                || _page == PAGE_STATS2) {
            // ⭐ Druhá cesta k potvrzení účtu. Primární je `onShow()`; tohle je
            // záchrana pro případ, že se dialog při otevření nepodařilo
            // otevřít — jinak by stav „Cekam na potvrzeni" nešel z hodinek
            // vůbec pohnout. ⚠️ Vrací `true`, jen když se dialog OPRAVDU
            // otevřel; jinak se pokračuje obnovením.
            if (_page == PAGE_GLUCOSE && _askPairConfirm()) { return true; }
            refreshNow();
            return true;
        }
        if (_page == PAGE_STATUS) {
            _confirmUnpair();
            return true;
        }
        if (_page == PAGE_SENSORS || _page == PAGE_DAILY
                || _page == PAGE_DAILY2) {
            // Sonda se pustí znovu — po zapnutí měření na hodinkách má člověk
            // šanci si ověřit, že se to změnilo, bez zavírání widgetu.
            // ⚠️ Sonda je JEDNA pro obě stránky (`GlucoBiteProbe.run()` vrací
            // všechny metriky a stránky si je jen filtrují podle skupiny),
            // takže se přeměří obojí najednou. To je záměr: dvě sondy by
            // znamenaly dvakrát otevírat iterátory historie.
            _metrics = null;
            WatchUi.requestUpdate();
            return true;
        }
        // ═══ ⭐⭐⭐ 1.20.0 — „ROZJET SBER" (stránka 6/19 „Prenos") ═════════════
        //
        // 🔴 PROČ TO VZNIKLO. 8. 9. 2026 se hodinky dostaly do stavu, kdy
        // **cyklus běžel, fronta byla prázdná a přesto se nic neodesílalo**.
        // Podezřelý byl zamrzlý čtecí kurzor — a ⛔ jediná páka, která ho na
        // hodinkách uměla vynulovat, byla `GlucoBiteInfoFg.resetCursors()` schovaná
        // uvnitř **ODPÁROVÁNÍ**.
        //
        // ⛔⛔ To je špatně hned dvakrát:
        //   1. odpárování je ⛔ **nevratné** a shodí i token a párování,
        //   2. ⛔ **smaže všechna počítadla** — tedy přesně ty důkazy, podle
        //      kterých se dá zjistit, co se vlastně stalo.
        // ⇒ ⭐ Náprava závady ⛔ NESMÍ být zabalená do destruktivního úkonu.
        //
        // ⭐ CO TO DĚLÁ: posune čtecí kurzory na „čti znovu od teď".
        // ⛔ NEMAŽE token, párování, frontu ani počítadla ztrát.
        // ⚠️ CENA, POCTIVĚ: vzorky starší než tenhle okamžik, které ještě
        // neodešly, se ⛔ už nepřečtou. Proto **potvrzovací dialog** — na
        // rozdíl od „měř znovu" to ⛔ není zadarmo.
        if (_page == PAGE_TRANSFER) {
            _confirmResetCursors();
            return true;
        }
        if (_page == PAGE_HEALTH) {
            // ⭐ „Zkontroluj to znovu": zapomene poslední zaznamenané oříznutí
            // stránky (řádek „Vejde se"). ⛔ Nemaže žádná data ani nastavení,
            // proto tu ⛔ NENÍ potvrzovací dialog.
            // ⚠️ Zkouška: vynulovat, projít všechny stránky dokola a vrátit se
            // sem. Když tu pak stojí „ano", vejde se všechno.
            try { GlucoBiteDiag.resetOverflow(); } catch (e) {}
            WatchUi.requestUpdate();
            return true;
        }
        // ⚠️ OBĚ stránky měření (W37): „Spotreba" i „Radio" ukazují JEDNO
        // společné měření, takže reset musí jít z obou. Kdyby šel jen
        // z první, uživatel na „Radiu" zmáčkne výběr a ⛔ nestane se nic —
        // a akce, která nic nedělá, je horší než žádná.
        if (_page == PAGE_BATTERY || _page == PAGE_RADIO) {
            // ⭐ Začni měřit spotřebu od téhle chvíle.
            //
            // ⚠️ ⛔ NEMAŽE TO ŽÁDNÁ DATA — jen vynuluje počítadla rádiových
            // oken a uloží aktuální stav baterie jako novou referenci.
            // Proto tu (na rozdíl od „Odparovat") ⛔ NENÍ potvrzovací dialog:
            // omylem zmáčknuté „měř znovu" nestojí nic než jedno měření.
            //
            // ⚠️ Samo se to resetuje i při nabíjení (viz
            // `GlucoBiteCurrent.noteBattery`) — tohle je jen ruční cesta pro
            // případ, že chce člověk začít měřit hned, bez nabíječky.
            // ⚠️ Přes `GlucoBiteDiag`, ⛔ ne přímo — ten už `Toybox.System`
            // importuje a umí si stav baterie přečíst i tehdy, když background
            // cyklus po instalaci ještě ani jednou neproběhl.
            try { GlucoBiteDiag.resetMeters(); } catch (e) {}
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    //! Ruční obnovení. Vrací `true`, když request odešel.
    function refreshNow() as Lang.Boolean {
        if (_pairingBusy()) {
            WatchUi.requestUpdate();
            return false;
        }
        var started = _fetcher.refresh(true);
        WatchUi.requestUpdate();
        return started;
    }

    //! ⚠️ VŽDYCKY přes potvrzení. Odpárování zahodí i neodeslanou frontu.
    function _confirmUnpair() as Void {
        try {
            WatchUi.pushView(
                new WatchUi.Confirmation("Odparovat hodinky?"),
                new GlucoBiteUnpairDelegate(self),
                WatchUi.SLIDE_UP);
        } catch (e) {
            // Kdyby dialog na některém modelu nešel otevřít, ⛔ NEODPÁROVAT
            // potichu. Bez potvrzení se nemaže nic.
        }
    }

    //! Potvrzeno → uveď widget do stavu čerstvé instalace.
    //! ⭐ Dialog k „rozjet sber" — ⛔ vlastní, ⛔ ne sdílený s odpárováním.
    function _confirmResetCursors() as Void {
        try {
            WatchUi.pushView(
                new WatchUi.Confirmation("Rozjet sber znovu?"),
                new GlucoBiteResetCursorsDelegate(self),
                WatchUi.SLIDE_UP);
        } catch (e) {
        }
    }

    //! ⭐⭐ Posune čtecí kurzory na „teď" — ⛔ NIC nemaže.
    //!
    //! ⛔ ZÁMĚRNĚ **NEVOLÁ** `GlucoBiteInfoFg.clearQueue()` ani `unpair()`.
    //! Fronta zůstává (co v ní je, má pořád odejít), token zůstává,
    //! ⭐ **počítadla zůstávají** — bez nich by se po zásahu už nedalo zjistit,
    //! co vlastně bylo špatně, a to je přesně ta chyba, kterou 1.20.0 opravuje.
    function resetCursorsNow() as Void {
        try { GlucoBiteInfoFg.resetCursors(); } catch (e) {}
        WatchUi.requestUpdate();
    }

    function unpairNow() as Void {
        try { GlucoBiteDiag.unpair(); } catch (e) {}
        _metrics = null;
        _page = PAGE_GLUCOSE;   // ať je hned vidět výsledek: „Ziskavam kod..."
        // ⭐ Rozjeď párování ZNOVU. Ticker se po spárování sám zastavil, takže
        // bez tohohle by widget po odpárování jen ukazoval „Ziskavam kod..."
        // a čekal na zavření a otevření.
        try { GlucoBitePairPoll.start(); } catch (e) {}
        WatchUi.requestUpdate();
    }

    // ═══ ⭐⭐ POTVRZENÍ PÁROVÁNÍ NA HODINKÁCH ═══════════════════════════════
    // Proč to existuje, je rozepsané u `GlucoBitePairConfirmDelegate`
    // v `GlucoBiteDelegate.mc`. Krátce: kód se na displeji rozsvítí SÁM, takže
    // ho může opsat kdokoli, kdo se podívá — a bez tohohle dialogu by tím
    // připojil cizí hodinky ke svému účtu (cizí glykémie a IOB na cizím
    // zápěstí + zdravotní data majitele v účtu útočníka).

    //! Čeká nepotvrzený token? ⚠️ Jen ZJIŠTĚNÍ pro kreslení a popisky —
    //! samotný dialog otevírá `_askPairConfirm`.
    function _pendingConfirm() as Lang.Boolean {
        try { return GlucoBitePairing.hasPendingToken(); } catch (e) { return false; }
    }

    //! Čeká nepotvrzený token? Pak se zeptej. Vrací `true`, když se dialog
    //! opravdu otevřel (volající pak nemá dělat nic dalšího).
    function _askPairConfirm() as Lang.Boolean {
        var pending = false;
        var hint = null;
        try {
            pending = GlucoBitePairing.hasPendingToken();
            if (pending) { hint = GlucoBiteInfo.pendingHint(); }
        } catch (e) {
            return false;
        }
        if (!pending) { return false; }

        // ⚠️⚠️ CHYBĚJÍCÍ ÚČET JE VAROVÁNÍ, NE PRÁZDNÉ MÍSTO.
        // `user_hint` je JEDINÁ informace, podle které uživatel pozná cizí
        // účet. Kdyby ho server neposlal a dialog by tu měl mezeru, člověk by
        // odklikl „Ano" a nevěděl by k čemu. Potvrzení se přesto vyžaduje —
        // ⛔ „nemám co ukázat" nikdy neznamená „spáruj potichu".
        var who = "Ucet nelze overit!";
        if (hint instanceof Lang.String && !hint.equals("")) {
            // ⚠️ Lokální ne-null kopie — `String or Null` do skládání řetězce
            // je v tomhle projektu ověřená past typového kontroleru.
            who = hint as Lang.String;
        }

        // ⚠️ POŘADÍ SLOV JE ZÁMĚR: účet je na PRVNÍM řádku, vysvětlení až za
        // ním. Systémový dialog dlouhý text usekne na KONCI — kdyby bylo
        // vysvětlení první, na malém displeji by zmizelo to podstatné.
        var prompt = "Sparovat s\n" + who + "?\n"
            + "Uvidis glykemii a inzulin tohoto uctu.";

        try {
            WatchUi.pushView(
                new WatchUi.Confirmation(prompt),
                new GlucoBitePairConfirmDelegate(self),
                WatchUi.SLIDE_UP);
            return true;
        } catch (e) {
            // ⛔ Když dialog na některém modelu nejde otevřít, ⛔ NESPÁROVAT.
            // Token zůstane odložený a widget na stránce 1 napíše, že se čeká
            // na potvrzení. Radši nespárováno než spárováno bez vědomí
            // uživatele — stejné pravidlo jako u `_confirmUnpair`.
            return false;
        }
    }

    //! ⭐ „Ano" na hodinkách → teprve TEĎ se token použije.
    function pairConfirmed() as Void {
        try { GlucoBitePairingFg.confirmPending(); } catch (e) {}
        _metrics = null;
        _page = PAGE_GLUCOSE;   // ať je hned vidět výsledek
        WatchUi.requestUpdate();
    }

    //! ⭐ „Ne" (nebo cokoli, co není výslovné ano) → zahodit token i kód.
    //!
    //! ⚠️ Ticker se tu ZÁMĚRNĚ nerozjíždí ručně: po zavření dialogu se volá
    //! `onShow()`, které párování i tikání spustí samo. Dvojí start by byl
    //! jen další místo, kde se to může rozejít.
    function pairRejected() as Void {
        try { GlucoBitePairingFg.rejectPending(); } catch (e) {}
        _metrics = null;
        _page = PAGE_GLUCOSE;
        WatchUi.requestUpdate();
    }

    //! ⛔ Během párování se NESAHÁ na síť.
    //!
    //! Dva důvody, oba praktické:
    //!   1. Venu Sq 2 umí při dvou souběžných requestech odpojit BLE
    //!      (známý problém z v1) — a párování se rozjede právě ve chvíli,
    //!      kdy se widget otevírá.
    //!   2. Request by šel se STARÝM tokenem, který se za vteřinu mění.
    //!      Vrátil by 401 a nastavil `needs_pairing` právě ve chvíli, kdy se
    //!      hodinky úspěšně párují.
    function _pairingBusy() as Lang.Boolean {
        try { return GlucoBitePairing.isBusy(); } catch (e) { return false; }
    }

    // ═══ Kreslení ═══════════════════════════════════════════════════════════

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);

        dc.setColor(GlucoBiteDraw.C_BG, GlucoBiteDraw.C_BG);
        dc.clear();

        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        // ⭐ W39: SVISLÝ ROZSAH JE ZÁVISLÝ NA TVARU DISPLEJE, ⛔ ne konstanta.
        // Do 1.14.0 tu stálo `h - tinyH - 2` a `h * 0.04` — dvě čísla platná
        // jen pro hranatý displej. Na kruhu tím patička spadla do 2px pruhu
        // nade dnem, kde je tětiva tak úzká, že `inset()` vrátila strop a na
        // text zbylo ~8 px → ⛔ patička (jediná nápověda k tlačítku START)
        // se nevykreslila vůbec. Rozbor je v hlavičce `GlucoBiteDrawFg.topY`.
        // ⛔ Na Venu Sq 2 vracejí obě funkce původní hodnoty — ani pixel jinak.
        var footerY = GlucoBiteDrawFg.footerTop(dc, tinyH);
        var y = GlucoBiteDrawFg.topY(dc);

        var snap = GlucoBiteInfo.snapshot(Time.now().value());
        var state = snap["state"] as Lang.String;
        // ⛔ Bez tokenu / s odmítnutým tokenem se glykémie NEUKAZUJE NIKDE.
        var paired = !state.equals("notoken") && !state.equals("pairing");

        // ⭐⭐ POJISTKA PROTI NÁVRATU „+N dalsi" (W37): diagnostika musí vědět,
        // KTEROU stránku kreslí — jinak by uměla říct „něco se oříznulo", ale
        // ⛔ ne kde. Čte se to na stránce „Zdravi" (řádek „Vejde se").
        // ⚠️ 1-based, ať sedí s číslem v hlavičce.
        try { GlucoBiteDiag.setPage(_page + 1); } catch (e) {}

        y = _header(dc, w, cx, y, _pageTitle(paired));

        var action = "";
        if (_page == PAGE_GLUCOSE) {
            if (paired) {
                _drawGlucose(dc, w, h, cx, pad, y, footerY, snap);
                action = "vyber: obnovit";
            } else {
                _drawPairCode(dc, w, h, cx, pad, y, footerY, state);
                // ⚠️ Akce, kterou není vidět, je pro uživatele stejná jako
                // žádná — a tahle je jediná cesta ze stavu „Cekam na potvrzeni".
                if (_pendingConfirm()) { action = "vyber: potvrdit ucet"; }
            }
        } else if (_page == PAGE_STATS) {
            _drawStats(dc, w, h, cx, pad, y, footerY, snap, paired);
            if (paired) { action = "vyber: obnovit"; }
        } else if (_page == PAGE_STATS2) {
            _drawStats2(dc, w, cx, pad, y, footerY, snap, paired);
            if (paired) { action = "vyber: obnovit"; }
        } else if (_page == PAGE_STATUS) {
            GlucoBiteDiag.drawStatus(dc, y, footerY);
            action = "vyber: odparovat";
        } else if (_page == PAGE_RECENT) {
            GlucoBiteDiag.drawRecent(dc, y, footerY);
        } else if (_page == PAGE_TRANSFER) {
            GlucoBiteDiag.drawTransfer(dc, y, footerY);
            // ⭐ 1.20.0: náprava zaseknutého sběru bez odpárování.
            action = "vyber: rozjet sber";
        } else if (_page == PAGE_LOSSES) {
            GlucoBiteDiag.drawLosses(dc, y, footerY);
        } else if (_page == PAGE_ERRORS) {
            GlucoBiteDiag.drawErrors(dc, _fetcher, y, footerY);
        } else if (_page == PAGE_ERRORS2) {
            GlucoBiteDiag.drawPastErrors(dc, _fetcher, y, footerY);
        } else if (_page == PAGE_SENSORS) {
            _ensureMetrics();
            GlucoBiteDiag.drawMetrics(dc, _metrics, GlucoBiteProbe.G_SENSOR,
                y, footerY);
            action = "vyber: zmerit znovu";
        } else if (_page == PAGE_DAILY) {
            _ensureMetrics();
            GlucoBiteDiag.drawMetrics(dc, _metrics, GlucoBiteProbe.G_DAILY,
                y, footerY);
            action = "vyber: zmerit znovu";
        } else if (_page == PAGE_DAILY2) {
            _ensureMetrics();
            GlucoBiteDiag.drawMetrics(dc, _metrics, GlucoBiteProbe.G_DAILY2,
                y, footerY);
            action = "vyber: zmerit znovu";
        } else if (_page == PAGE_ACTS) {
            GlucoBiteDiag.drawActivities(dc, y, footerY);
        } else if (_page == PAGE_ACTS2) {
            GlucoBiteDiag.drawActivityLosses(dc, y, footerY);
        } else if (_page == PAGE_ACTS3) {
            GlucoBiteDiag.drawActivityQueue(dc, y, footerY);
        } else if (_page == PAGE_DEVICE) {
            GlucoBiteDiag.drawDevice(dc, y, footerY);
        } else if (_page == PAGE_HEALTH) {
            GlucoBiteDiag.drawHealth(dc, y, footerY);
            // ⚠️ Akce, kterou není vidět, je pro uživatele stejná jako žádná.
            action = "vyber: kontrola znovu";
        } else if (_page == PAGE_BATTERY) {
            GlucoBiteDiag.drawBattery(dc, y, footerY);
            action = "vyber: merit znovu";
        } else if (_page == PAGE_RADIO) {
            GlucoBiteDiag.drawRadio(dc, y, footerY);
            action = "vyber: merit znovu";
        }

        _drawFooter(dc, pad, footerY, action);
    }

    //! Sonda metrik se pouští JEDNOU (nebo po vyžádání) — otevírat iterátory
    //! historie při každém překreslení je zbytečně drahé.
    function _ensureMetrics() as Void {
        if (_metrics != null) { return; }
        try {
            _metrics = GlucoBiteProbe.run();
        } catch (e) {
            _metrics = null;
        }
    }

    //! ⚠️ Nadpisy jsou KRÁTKÉ schválně — vedle nich stojí „6/19" a
    //! `GlucoBiteDraw.rowEnds` při nedostatku místa ustupuje LEVÝM textem,
    //! tedy právě nadpisem. Na kulatém fēnixu 8 je horní řádek nejužší
    //! z celého displeje.
    function _pageTitle(paired as Lang.Boolean) as Lang.String {
        if (_page == PAGE_GLUCOSE) { return paired ? "Glykemie" : "Parovani"; }
        if (_page == PAGE_STATS) { return "Statistiky"; }
        if (_page == PAGE_STATS2) { return "Statistiky 2"; }
        if (_page == PAGE_STATUS) { return "Spojeni"; }
        if (_page == PAGE_RECENT) { return "Naposledy"; }
        if (_page == PAGE_TRANSFER) { return "Prenos"; }
        if (_page == PAGE_LOSSES) { return "Ztraty"; }
        if (_page == PAGE_ERRORS) { return "Chyby"; }
        // ⚠️ „Chyby drive", ⛔ ne „Vyresene chyby": vedle nadpisu stojí „9/19"
        // a `GlucoBiteDraw.rowEnds` při nedostatku místa ustupuje LEVÝM
        // textem, tedy nadpisem. Na kulatém fēnixu 8 je horní řádek nejužší
        // z celého displeje — proto jsou všechny nadpisy KRÁTKÉ.
        if (_page == PAGE_ERRORS2) { return "Chyby drive"; }
        if (_page == PAGE_SENSORS) { return "Senzory"; }
        if (_page == PAGE_DAILY) { return "Denni data"; }
        if (_page == PAGE_DAILY2) { return "Denni data 2"; }
        if (_page == PAGE_ACTS) { return "Aktivity"; }
        if (_page == PAGE_ACTS2) { return "Aktivity 2"; }
        if (_page == PAGE_ACTS3) { return "Aktivity 3"; }
        if (_page == PAGE_DEVICE) { return "Zarizeni"; }
        if (_page == PAGE_HEALTH) { return "Zdravi"; }
        if (_page == PAGE_BATTERY) { return "Spotreba"; }
        return "Radio";
    }

    //! Hlavička: název stránky vlevo, „3/19" vpravo.
    //! ⚠️ Číslo stránky je povinné na KAŽDÉ stránce — bez něj člověk neví,
    //! kolik dat mu ještě uteklo a jestli je na konci.
    function _header(dc as Graphics.Dc, w as Lang.Number, cx as Lang.Number,
                     y as Lang.Number, title as Lang.String) as Lang.Number {
        var font = Graphics.FONT_XTINY;
        var lh = dc.getFontHeight(font);
        var pad = GlucoBiteDrawFg.inset(dc, y, lh, GlucoBiteDrawFg.basePad(dc));
        var pageNum = (_page + 1).toString() + "/" + PAGE_COUNT;
        GlucoBiteDraw.rowEnds(dc, pad, w - 2 * pad, y, font, title, pageNum,
            GlucoBiteDraw.C_MUTED, GlucoBiteDraw.C_DIM);
        y += lh;
        dc.setColor(GlucoBiteDraw.C_LINE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(pad, y, w - pad, y);
        return y + 3;
    }

    //! Patička: co udělá výběr, plus nenápadná nápověda k navigaci.
    //! ⛔ Chyba a průběh mají přednost — když se něco nedaří, je to důležitější
    //! než nápověda k ovládání.
    //! ⛔ Žádné „stisk" ani „táhni" — na fēnixu se ovládá tlačítky, na Venu
    //! dotykem, a `BehaviorDelegate` obojí sjednocuje.
    function _drawFooter(dc as Graphics.Dc, pad as Lang.Number,
                         y as Lang.Number, action as Lang.String) as Void {
        var w = dc.getWidth();
        var lh = dc.getFontHeight(Graphics.FONT_XTINY);
        var p = GlucoBiteDrawFg.inset(dc, y, lh, pad);
        var avail = w - 2 * p;

        if (_fetcher.isBusy()) {
            dc.setColor(GlucoBiteDraw.C_INFO, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, y, Graphics.FONT_XTINY,
                GlucoBiteDraw.fitText(dc, "Aktualizuji...",
                    Graphics.FONT_XTINY, avail),
                Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }

        var err = GlucoBiteInfo.lastError();
        if (err != null && _page == PAGE_GLUCOSE) {
            // ⛔ Ne holý kód. Uživatel musí poznat, jestli je problém u něj.
            dc.setColor(GlucoBiteDraw.C_HIGH, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, y, Graphics.FONT_XTINY,
                GlucoBiteDraw.fitText(dc, _fetcher.errorText(err),
                    Graphics.FONT_XTINY, avail),
                Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }

        GlucoBiteDrawFg.footerHints(dc, p, avail, y, action, "dalsi >");
    }

    // ═══ Stránka 1/19 — glykémie ════════════════════════════════════════════

    function _drawGlucose(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                          cx as Lang.Number, pad as Lang.Number,
                          y as Lang.Number, footerY as Lang.Number,
                          snap as Lang.Dictionary) as Void {
        var unit = snap["unit"] as Lang.String;
        var low = GlucoBiteInfo.lowThreshold(unit);
        var high = GlucoBiteInfo.highThreshold(unit);
        var fresh = snap["fresh"] as Lang.Boolean;
        var hasValue = (snap["state"] as Lang.String).equals("ok")
            && !(snap["hide"] as Lang.Boolean);

        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        var avail = w - 2 * pad;

        // ── 1. Glykémie + trend ─────────────────────────────────────────────
        var valueText = "--";
        var color = GlucoBiteDraw.C_MUTED;
        if (hasValue) {
            var g = snap["glucose"] as Lang.Float;
            // ⚠️ Barva podle pásma (nízko / v cíli / vysoko) a u staré hodnoty
            // šedá — barva je na hodinkách to první, co člověk vidí.
            valueText = GlucoBiteInfo.fmtGlucose(g, unit);
            color = GlucoBiteDraw.glucoseColor(g, low, high, fresh);
        }
        var showArrow = hasValue && fresh;

        // ⚠️ Font se vybírá podle výšky, ale ZÁROVEŇ se kontroluje ŠÍŘKA.
        // „13,9" s šipkou je znatelně širší než „6,7" a na užším displeji by
        // uteklo mimo obrazovku.
        var valueH = (h * 0.24).toNumber();
        var bigFont = GlucoBiteDraw.bigNumberFont(dc, valueH);
        var valueW = GlucoBiteDraw.bigNumberWidth(dc, bigFont, valueText);
        var arrowR = _arrowRadius(valueH);
        var groupW = valueW + (showArrow ? (2 * arrowR + 10) : 0);
        var tries = 0;
        while (groupW > avail && tries < 4) {
            valueH = (valueH * 0.8).toNumber();
            bigFont = GlucoBiteDraw.bigNumberFont(dc, valueH);
            valueW = GlucoBiteDraw.bigNumberWidth(dc, bigFont, valueText);
            arrowR = _arrowRadius(valueH);
            groupW = valueW + (showArrow ? (2 * arrowR + 10) : 0);
            tries += 1;
        }

        var blockH = dc.getFontHeight(bigFont);
        var gx = cx - groupW / 2;
        var vcy = y + blockH / 2;
        GlucoBiteDraw.bigNumber(dc, gx, vcy, bigFont, valueText, color);
        if (showArrow) {
            // ⚠️ Šipka jen u čerstvé hodnoty — u staré by tvrdila něco
            // o vývoji, který dávno neplatí.
            GlucoBiteDraw.trendArrow(dc, gx + valueW + 10 + arrowR, vcy,
                arrowR, color, snap["trend"] as Lang.String);
        }
        y += blockH + 2;

        // ── 2. Jednotka a stáří ─────────────────────────────────────────────
        // ⚠️ Jednotka se VŽDY píše — tester s mg/dL musí vidět, v čem to je.
        // ⚠️ Dvojice se centruje JAKO CELEK a měří se; dřív se kreslila na
        // pevné pozice a slepila se v „mmol/pred 2 min".
        var ageText = "";
        var ageColor = GlucoBiteDraw.C_MUTED;
        var state = snap["state"] as Lang.String;
        if (state.equals("nodata")) {
            ageText = "zadna CGM data";
        } else if (state.equals("never")) {
            ageText = "ceka na prvni data";
        } else if (snap["hide"] as Lang.Boolean) {
            // ⛔ Číslo schované — musí být vidět PROČ.
            ageText = "bez dat " + GlucoBiteInfo.fmtAgoShort(snap["age"] as Lang.Number);
            ageColor = GlucoBiteDraw.C_LOW;
        } else if (snap["age"] == null) {
            // ⭐ 1.17.0: server neposlal `measured_ago_s` (nebo poslal nesmysl).
            // ⛔ Do 1.16.0 se za něj dosadil čas od stažení, takže hodnota
            // NEZNÁMÉHO stáří se kreslila jako čerstvá. ⭐ Nově je to vidět.
            // ⚠️ `fresh` je v tomhle stavu `false`, takže se ⛔ nekreslí ani
            // šipka trendu — a to je správně: bez stáří neznamená nic.
            ageText = "stari nezname";
            ageColor = GlucoBiteDraw.C_LOW;
        } else if (!fresh) {
            ageText = GlucoBiteInfoFg.fmtAgo(snap["age"] as Lang.Number);
            ageColor = GlucoBiteDraw.C_HIGH;
        } else {
            ageText = GlucoBiteInfoFg.fmtAgo(snap["age"] as Lang.Number);
        }
        y += GlucoBiteDrawFg.pairCentered(dc, cx, y, Graphics.FONT_XTINY,
            unit, ageText, GlucoBiteDraw.C_MUTED, ageColor, avail);
        y += (h * 0.015).toNumber();

        // ── 3. IOB ──────────────────────────────────────────────────────────
        // ⛔ INFORMATIVNÍ. Nic se z toho na hodinkách nepočítá.
        //
        // ═══ 🔴⭐⭐ IOB UŽ NESVÍTÍ BÍLE BEZ OHLEDU NA STÁŘÍ (1.17.0) ═══════
        // 🔴 Do 1.16.0 tu stálo `dc.setColor(iob == null ? C_DIM : C_TEXT, …)`
        // — tedy ⛔ **jediná otázka byla „máme číslo?"**, ⛔ nikdy „je ještě
        // platné?". Na fotce ze 7. 9. 2026 je `IOB 0,0 j` bíle a bez stáří,
        // zatímco o řádek výš je u glykémie poctivé `pred 6 min`.
        // ⛔⛔ Nula napsaná jistě se čte jako „nemáš v sobě inzulín" — a IOB
        // je číslo, podle kterého se rozhoduje o dávce.
        // ⭐ Rozhodování je teď na JEDNOM místě pro obě obrazovky:
        // `GlucoBiteInfo.iobLine()`. ⛔ Nevracet sem vlastní podmínku.
        // ⚠️ `withAge = true`: na hlavní obrazovce je na stáří místo a
        // `fitFont` si font podle šířky sám zmenší.
        // ⚠️ Lokálka se ZÁMĚRNĚ nejmenuje `iobLine` — stejné jméno jako funkce
        // modulu je v tomhle projektu ověřená past.
        var iobRow = GlucoBiteInfo.iobLine(snap, true);
        var iobText = iobRow[0] as Lang.String;
        var iobFont = GlucoBiteDraw.fitFont(dc, iobText, avail,
            (h * 0.10).toNumber());
        dc.setColor(GlucoBiteDraw.levelColor(iobRow[1] as Lang.Number),
            Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, iobFont, iobText, Graphics.TEXT_JUSTIFY_CENTER);
        y += dc.getFontHeight(iobFont) + 2;

        // ── 3b. 💉 1.30.0: čas od posledního bolusu (majitel 23. 10.) ───────
        // Stáří z ABSOLUTNÍHO času dávky (server ho zná jen ze synchronizovaných
        // dávek). ⭐ Stejné pravidlo čerstvosti jako IOB: data stará přes hodinu
        // ⇒ „bolus ?" (mohl přibýt novější, o kterém hodinky nevědí), mezistav
        // oranžově. ⛔ Nic se nepočítá kromě stáří.
        var bTxt = _bolusText(snap);
        if (bTxt != null) {
            var bLvl = (snap["iobFresh"] == true) ? 1 : 2;
            if (snap["iobHide"] == null || snap["iobHide"] == true) { bLvl = 3; }
            dc.setColor(GlucoBiteDraw.levelColor(bLvl), Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_XTINY, bTxt as Lang.String, Graphics.TEXT_JUSTIFY_CENTER);
            y += tinyH + 2;
        }

        // ── 4. Graf posledních hodin ────────────────────────────────────────
        // Vykreslí se JEN když řadu pošle server. ⛔ Nic se nedopočítává.
        var vals = GlucoBiteInfoFg.series();
        if (vals != null && y + tinyH * 2 < footerY) {
            var graphH = footerY - y - 4;
            var maxH = (h * 0.22).toNumber();
            if (graphH > maxH) { graphH = maxH; }
            // ⚠️ W39: graf je OBDÉLNÍK, ⛔ ne řádek textu. Na kulatém displeji
            // by mu rohy vyjely z kruhu (cílové pásmo se kreslí `fillRectangle`
            // přes celou šířku). `inset` s výškou celého grafu vrátí odsazení
            // pro jeho NEJHORŠÍ okraj, takže se celý vejde dovnitř.
            var gpad = GlucoBiteDrawFg.inset(dc, y, graphH, pad);
            GlucoBiteDrawFg.sparkline(dc, gpad, y, w - 2 * gpad, graphH,
                vals, low, high);
        }
    }

    //! 💉 „bolus pred 2 h 15 min" / „bolus ?" (data přes hodinu) / „bolus --"
    //! (server žádný bolus nezná). `null` = řádek nekreslit (nespárováno, bez dat).
    function _bolusText(snap as Lang.Dictionary) as Lang.String or Null {
        var st = snap["state"];
        if (!(st instanceof Lang.String) || !(st as Lang.String).equals("ok")) { return null; }
        if (snap["iobHide"] == null || snap["iobHide"] == true) { return "bolus ?"; }
        var at = Application.Storage.getValue(GlucoBiteCurrent.K_BOLUS_AT);
        if (!(at instanceof Lang.Number)) { return "bolus --"; }
        var s = Time.now().value() - (at as Lang.Number);
        if (s < 60) { return "bolus ted"; }
        var m = s / 60;
        if (m < 60) { return "bolus pred " + m + " min"; }
        if (m < 24 * 60) { return "bolus pred " + (m / 60) + " h " + (m % 60) + " min"; }
        return "bolus pred " + (m / 1440) + " dny";
    }

    function _arrowRadius(valueH as Lang.Number) as Lang.Number {
        var r = (valueH * 0.22).toNumber();
        if (r < 6) { r = 6; }
        return r;
    }

    // ═══ Stránka 2/19 — statistiky: ROZDĚLENÍ CELKU ═════════════════════════

    //! Tři sloupce (pod cílem / v cíli / nad cílem) a graf.
    //!
    //! ⛔ TADY SE NIC NEDOPOČÍTÁVÁ. Hodinky mají po ruce jen poslední hodnotu;
    //! TIR spočítané z jednoho čísla by vypadalo stejně důvěryhodně jako
    //! skutečné.
    //!
    //! ═══ ⚠️ ČÍSLA SE ODSTĚHOVALA NA „Statistiky 2" (W37, 2026-08-31) ═══
    //! Sloupce s popisky a oknem zaberou skoro TŘI ze šesti slotů, takže na
    //! řádky pod nimi zbývaly přesně tři — a tři jich tu bylo („Pod 3,9",
    //! „Prumer", „Pocet mereni"). Nula rezervy: stačilo, aby se jeden řádek
    //! na kulatém fēnixu 8 rozložil na dva, a poslední by zmizel pod
    //! `+ 1 dalsi`. Na fotkách z Venu Sq 2 to ještě vyšlo — ⛔ což je přesně
    //! ten druh „funguje to náhodou", který se tady neplánuje.
    function _drawStats(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                        cx as Lang.Number, pad as Lang.Number,
                        y as Lang.Number, footerY as Lang.Number,
                        snap as Lang.Dictionary,
                        paired as Lang.Boolean) as Void {
        var maxW = w - 2 * pad;

        // ⛔ Bez spárování se tu neukáže nic z dat — viz železná pravidla.
        if (!paired) {
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Nejdriv sparuj hodinky - viz stranka 1.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
            return;
        }

        // ⛔⛔ STARÉ STATISTIKY SE NETVÁŘÍ JAKO AKTUÁLNÍ (INT04, V4-I).
        // ⚠️ MUSÍ být PŘED `stats()` — ⛔ ani graf se u starých dat nekreslí.
        var stAge = GlucoBiteInfoFg.statsAge(Time.now().value());
        if (!GlucoBiteInfoFg.statsFresh(stAge)) {
            _drawStatsStale(dc, cx, y, footerY, maxW, stAge);
            return;
        }

        var st = GlucoBiteInfoFg.stats();
        var tir = st["tir"];
        var tar = st["tar"];
        var below = st["below"];
        var hasBands = (tir != null) || (below != null) || (tar != null);

        if (hasBands) {
            y = _drawBands(dc, w, pad, y, st);
        } else {
            // ⚠️ Chybějící údaj je napsaný SLOVY, ⛔ ne pomlčkou. „--" na místě
            // procenta si člověk přečte jako nulu — a „0 % v cíli" je něco
            // úplně jiného než „nevím".
            // ⭐ O116 → B (V4-20): po 204 (server nemá data ze senzoru — např.
            // sundaný senzor) přesná věta místo „zatim neposila server",
            // která zněla jako chyba serveru. Druhá věta tu pak nedává smysl.
            var nodata = _stavBezDatSenzoru(snap);
            var lh0 = dc.getFontHeight(Graphics.FONT_XTINY);
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                _statsMissingText(nodata, "Rozdeleni casu zatim neposila server."),
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
            y += 2;
            if (!nodata && y + lh0 * 2 <= footerY) {
                y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                    "Widget si je zamerne nedopocitava.",
                    Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_DIM);
                y += 2;
            }
        }

        // Graf, když ho server pošle. ⛔ Nic se nedopočítává.
        var vals = GlucoBiteInfoFg.series();
        if (vals != null && y + (h * 0.12).toNumber() < footerY) {
            var graphH = footerY - y - 4;
            var maxH = (h * 0.28).toNumber();
            if (graphH > maxH) { graphH = maxH; }
            var unit0 = snap["unit"] as Lang.String;
            // ⚠️ W39: viz stejné místo na stránce 1/19 — obdélník grafu se
            // na kulatém displeji musí vejít do kruhu i rohy.
            var gpad = GlucoBiteDrawFg.inset(dc, y, graphH, pad);
            GlucoBiteDrawFg.sparkline(dc, gpad, y, w - 2 * gpad, graphH, vals,
                GlucoBiteInfo.lowThreshold(unit0),
                GlucoBiteInfo.highThreshold(unit0));
        }
    }

    // ═══ Stránka 3/19 — statistiky: ČÍSLA ═══════════════════════════════════

    //! Hypoglykémie, průměr, počet měření.
    //!
    //! ⚠️ Chybějící údaj je napsaný slovem „nedostupne", ⛔ NE pomlčkou —
    //! viz `_drawStats`. Nejvíc řádků: **3 + dvouřádkové vysvětlení = 5**
    //! (rozpočet 6).
    function _drawStats2(dc as Graphics.Dc, w as Lang.Number,
                         cx as Lang.Number, pad as Lang.Number,
                         y as Lang.Number, footerY as Lang.Number,
                         snap as Lang.Dictionary,
                         paired as Lang.Boolean) as Void {
        var maxW = w - 2 * pad;

        // ⛔ Bez spárování se tu neukáže nic z dat — viz železná pravidla.
        if (!paired) {
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Nejdriv sparuj hodinky - viz stranka 1.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
            return;
        }

        // ⛔⛔ STARÉ STATISTIKY SE NETVÁŘÍ JAKO AKTUÁLNÍ (INT04, V4-I) —
        // stejná brána jako na stránce 2/19, ⛔ PŘED `stats()`.
        var stAge = GlucoBiteInfoFg.statsAge(Time.now().value());
        if (!GlucoBiteInfoFg.statsFresh(stAge)) {
            _drawStatsStale(dc, cx, y, footerY, maxW, stAge);
            return;
        }

        var unit = snap["unit"] as Lang.String;
        var st = GlucoBiteInfoFg.stats();
        var tir = st["tir"];
        var tbr = st["tbr"];
        var tar = st["tar"];
        var below = st["below"];
        var avg = st["avg"];
        var hasBands = (tir != null) || (below != null) || (tar != null);

        var rows = [];

        // ⭐ Klinická hypoglykémie — SAMOSTATNÝ řádek, ⛔ ne čtvrtý sloupec.
        // Práh 3,9 mmol/L je konsenzus (ATTD 2019), ne osobní preference, takže
        // se s cílem uživatele může překrývat. Kdyby stálo vedle sloupců,
        // sečetlo by se s nimi nad 100 % — přesně to hlásil majitel 27. 8.
        // (17 % nizko + 88 % v cili + 0 % vysoko = 105 %).
        if (tbr != null) {
            rows.add(["Pod 3,9 (hypo)",
                (tbr as Lang.Number).toString() + " %",
                GlucoBiteDraw.C_LOW]);
        }

        // ── Průměr ──────────────────────────────────────────────────────────
        // ⭐ OPRAVA USEKNUTÉHO POPISKU (2026-08-27, W22).
        // Na displeji byl řádek „Prumer 2.    4,7 mmol/L": popisek „Prumer 24 h"
        // se i s hodnotou nevešel a `labelValue` ho podle svého pořadí ústupků
        // zkrátil. ⛔ Useknuté „2." není informace, je to překlep na displeji.
        //
        // ŘEŠENÍ je vyhodit REDUNDANCI, ne zkracovat natvrdo: okno statistik
        // („za 24 h") už je vypsané o řádek výš pod sloupci (`_drawBands`). Když
        // sedí s oknem průměru — což je normální stav, server posílá obojí za
        // 24 h — nemá cenu ho psát dvakrát a popisek je prostě „Prumer".
        // Jinak se použije kompaktní „Prumer 24h" (bez mezery, ta ušetří dost
        // na to, aby se řádek vešel i na kulatém fēnixu).
        var avgWin = st["avgWindowH"];
        var bandWin = st["windowH"];
        var avgLabel = "Prumer";
        if (avgWin != null) {
            var sameWindow = hasBands && (bandWin != null)
                && ((avgWin as Lang.Number) == (bandWin as Lang.Number));
            if (!sameWindow) {
                avgLabel = "Prumer " + (avgWin as Lang.Number).toString() + "h";
            }
        }
        if (avg == null) {
            rows.add([avgLabel, "nedostupne", GlucoBiteDraw.C_DIM]);
        } else {
            rows.add([avgLabel,
                GlucoBiteInfo.fmtGlucose(avg as Lang.Float, unit) + " " + unit,
                GlucoBiteDraw.C_TEXT]);
        }

        // ── Počet měření ────────────────────────────────────────────────────
        // ⭐ 2026-08-27 (W22): server `stats.count` posílá od W20, widget ho
        // ale nečetl a řádek tvrdil „nedostupne" i ve chvíli, kdy číslo v
        // odpovědi bylo. Stará poznámka „server neposílá vůbec" byla NEPLATNÁ.
        // ⚠️ Je to počet měření, která do statistik SKUTEČNĚ vstoupila —
        // fantomové hodnoty (senzor mimo tělo, warm-up, po expiraci) server
        // odfiltruje stejně jako v lékařském reportu. Proto může být nižší,
        // než kolik jich CGM za okno nasbíralo, a ⛔ nedopočítává se tu.
        var count = st["count"];
        if (count == null) {
            rows.add(["Pocet mereni", "nedostupne", GlucoBiteDraw.C_DIM]);
        } else {
            rows.add(["Pocet mereni", (count as Lang.Number).toString(),
                GlucoBiteDraw.C_TEXT]);
        }

        y = GlucoBiteDiag.drawRows(dc, y, footerY, rows);
        y += 2;

        // ── Proč to chybí ───────────────────────────────────────────────────
        // ⚠️ Bez tohohle vysvětlení vypadá stránka jako rozbitý widget.
        // Chyba je na straně serveru a uživatel s ní nic neudělá.
        // ⚠️ JEDNA VĚTA, ⛔ ne dvě (W37): rozpočet je 6 slotů, řádky zaberou
        // až tři a věta se na Venu Sq 2 rozloží na dva. Druhá věta
        // („widget si je nedopočítává") je na stránce „Statistiky", kde je
        // na ni místo. `centeredParagraph` si ⛔ nehlídá patičku sám, takže
        // tenhle strop je jediné, co brání kreslení přes ni.
        if (avg == null || st["count"] == null) {
            var lh = dc.getFontHeight(Graphics.FONT_XTINY);
            if (y + lh * 2 <= footerY) {
                // ⭐ O116 → B (V4-20): po 204 přesnější důvod (viz `_drawStats`).
                GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                    _statsMissingText(_stavBezDatSenzoru(snap),
                        "Chybejici cisla neposila server."),
                    Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
            }
        }
    }

    // ═══ ⭐ O116 → B (V4-20, 2026-09-26) — „server nemá data ze senzoru" ═════
    //
    // 🗣️ Majitel 26. 9.: otázky V4 dle doporučení ⇒ O116 B. Po odpovědi 204
    // (`GlucoBiteCurrent.store`: `cg_state = "nodata"`, statistiky smazané,
    // `cg_at` čerstvé) psala stránka 2/19 „Rozdeleni casu zatim neposila
    // server." a 3/19 „Chybejici cisla neposila server." — pravdivé, ale
    // znělo to jako chyba serveru. Modelová situace: senzor sundaný ⇒ server
    // nemá čerstvá data ⇒ teď „Server nema data ze senzoru."
    //
    // ⚠️ Paměť: ⛔ žádný nový klíč ani zápis v pozadí — stav „nodata" už
    // pozadí ukládá (`K_STATE`) a `snapshot()` ho vrací v `snap["state"]`.
    // Text i funkce jsou jen tady (plná aplikace, neanotovaný view) ⇒ G3b
    // beze změny, glance beze změny. Bez diakritiky (font hodinek).

    //! `true` = poslední úspěšná odpověď byla 204 / bez hodnoty (server nemá
    //! data ze senzoru). `snap["state"]` plní vždy `GlucoBiteInfo.snapshot()`.
    function _stavBezDatSenzoru(snap as Lang.Dictionary) as Lang.Boolean {
        var state = snap["state"];
        return (state instanceof Lang.String) && (state as Lang.String).equals("nodata");
    }

    //! Věta pod chybějícími statistikami: po 204 přesný důvod, jinak `other`.
    function _statsMissingText(nodata as Lang.Boolean, other as Lang.String) as Lang.String {
        if (nodata) { return "Server nema data ze senzoru."; }
        return other;
    }

    // ═══ ⭐⭐ Stránky 2/19 a 3/19 — STATISTIKY NEJSOU AKTUÁLNÍ (INT04, V4-I) ══
    //
    // 🔴 Do 1.26.0 se procenta kreslila bez ohledu na stáří: po dni bez
    // telefonu stálo na 2/19 bílé „v cili 88 %" za „posledních 24 h", které
    // už dávno neplatilo. ⭐ Nad `GlucoBiteInfo.STALE_AFTER_S` (15 min od
    // posledního stažení) se ⛔ ŽÁDNÉ číslo ani graf neukáže — jen tohle.
    // ⭐ „Nevím" je bezpečnější než staré číslo (DK11).
    //
    // ⚠️ Napsané SLOVY, ⛔ ne pomlčkami (viz `_drawStats`: „--" se čte jako 0).
    // ⚠️ Nejvíc 2 odstavce (~4 řádky) z rozpočtu 6 — druhý se kreslí jen,
    // když se vejde nad patičku (`centeredParagraph` si ji nehlídá sám).
    function _drawStatsStale(dc as Graphics.Dc, cx as Lang.Number,
                             y as Lang.Number, footerY as Lang.Number,
                             maxW as Lang.Number,
                             age as Lang.Number or Null) as Void {
        y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
            "Statistiky nejsou aktualni.",
            Graphics.FONT_XTINY, maxW, GlucoBiteDraw.levelColor(2));
        y += 2;
        var lh = dc.getFontHeight(Graphics.FONT_XTINY);
        if (y + lh * 2 <= footerY) {
            var lastText = "Zatim nic nestazeno.";
            if (age != null) {
                lastText = "Naposledy stazeno "
                    + GlucoBiteInfoFg.fmtAgo(age as Lang.Number) + ".";
            }
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y, lastText,
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
        }
    }

    //! Trojice sloupců pod cílem / v cíli / nad cílem. Kreslí se jen tehdy,
    //! když aspoň jedno číslo dorazilo ze serveru.
    //!
    //! ⛔⛔ TŘI ČÍSLA VEDLE SEBE = ROZDĚLENÍ CELKU. Kdo je vidí pod popisky,
    //! sečte je — a musí mu vyjít 100 %. Proto tu smí být VÝHRADNĚ trojice
    //! z JEDNÉ sady prahů, tedy z cílového rozmezí uživatele:
    //!   `below` (pod cílem) + `tir` (v cíli) + `tar` (nad cílem).
    //!
    //! ⛔ `tbr` (klinická hypo pod FIXNÍMI 3,9 mmol/L) sem NEPATŘÍ. Dokud tu
    //! stálo místo `below`, ukazoval widget uživateli s cílem začínajícím pod
    //! 3,9 součet přes sto procent — reálně „17 nizko / 88 v cili / 0 vysoko"
    //! = 105 % (nález 2026-08-27). `tbr` má vlastní řádek „Pod 3,9 (hypo)".
    //!
    //! ⚠️ Zbývá jen zaokrouhlení: tři celá čísla můžou dát 99 nebo 101.
    //! ⛔ NIKDY to nedorovnávat dopočtem jednoho pásma ze zbylých dvou —
    //! tím by se z chyby zaokrouhlení stala vymyšlená hodnota.
    function _drawBands(dc as Graphics.Dc, w as Lang.Number, pad as Lang.Number,
                        y as Lang.Number, st as Lang.Dictionary) as Lang.Number {
        var numFont = GlucoBiteDrawFg.textFont(dc,
            (dc.getHeight() * 0.075).toNumber());
        var numH = dc.getFontHeight(numFont);
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);

        // ⭐⭐ W40: TŘI SLOUPCE JSOU BLOK, ⛔ ne řádek — a na kruhu se musí
        // vejít i jejich krajní sloupce.
        //
        // 🔴 Do 1.15.0 se tu bral `pad` (= `basePad`, konstantní okraj) a
        // ⛔ tětiva se nepočítala vůbec. Přitom je to nejširší souvislý blok
        // na celé obrazovce: **dva** krajní texty jsou zarovnané doprostřed
        // svých třetin, tedy skoro na okraji. Blok je navíc VYSOKÝ
        // (`numH + tinyH`) — u kruhu rozhoduje jeho spodní hrana, ne horní.
        // ⭐ Stejné řešení jako W39 u grafu: `inset()` s výškou CELÉHO bloku
        // vrátí odsazení pro jeho nejhorší okraj.
        // ⛔ Na hranatém displeji vrací `inset()` rovnou `pad` → Venu Sq 2 se
        // nezmění ani o pixel.
        pad = GlucoBiteDrawFg.inset(dc, y, numH + tinyH, pad);
        var colW = (w - 2 * pad) / 3;

        // ⚠️ Hodnoty se berou ze slovníku až tady — předávat je jednotlivě
        // znamenalo míchat anotované a neanotované parametry v jedné hlavičce
        // a to je s typovým kontrolorem SDK zbytečná loterie.
        var values = [st["below"], st["tir"], st["tar"]];
        var windowH = st["windowH"];
        // ⚠️ Bez diakritiky (viz NAVRH-UI-WIDGET-V2) a krátké — popisek se
        // musí vejít do třetiny šířky i na malém kulatém displeji, proto
        // projde `fitText` stejně jako číslo nad ním.
        var labels = ["pod cilem", "v cili", "nad cilem"];
        var colors = [GlucoBiteDraw.C_LOW, GlucoBiteDraw.C_IN, GlucoBiteDraw.C_HIGH];

        for (var i = 0; i < 3; i += 1) {
            var colCx = pad + colW * i + colW / 2;
            var v = values[i];
            var text = (v == null) ? "?" : (v as Lang.Number).toString() + " %";
            dc.setColor(v == null ? GlucoBiteDraw.C_DIM : colors[i] as Lang.Number,
                Graphics.COLOR_TRANSPARENT);
            dc.drawText(colCx, y, numFont,
                GlucoBiteDraw.fitText(dc, text, numFont, colW),
                Graphics.TEXT_JUSTIFY_CENTER);
            dc.setColor(GlucoBiteDraw.C_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(colCx, y + numH - 2, Graphics.FONT_XTINY,
                GlucoBiteDraw.fitText(dc, labels[i] as Lang.String,
                    Graphics.FONT_XTINY, colW),
                Graphics.TEXT_JUSTIFY_CENTER);
        }
        y += numH + tinyH;

        if (windowH != null) {
            dc.setColor(GlucoBiteDraw.C_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, y, Graphics.FONT_XTINY,
                "za " + (windowH as Lang.Number).toString() + " h",
                Graphics.TEXT_JUSTIFY_CENTER);
            y += tinyH;
        }
        return y + 2;
    }

    // ═══ Stránka 1/19 bez spárování — PÁROVACÍ KÓD ══════════════════════════

    //! ⭐ OTOČENÉ PÁROVÁNÍ (příprava, 2026-08-27).
    //!
    //! Nově si kód vyžádají HODINKY a uživatel ho opíše v mobilní appce.
    //! ⚠️ TADY JE JEN ZOBRAZENÍ. Samotný protokol (request na server, obnova
    //! kódu, čekání na potvrzení) dělá někdo jiný — tenhle kód se ho ani
    //! nepokouší volat. Čte se výhradně z `Application.Storage`:
    //!   `pair_code`     — String, např. „K7M4-P2XQ"
    //!   `pair_code_exp` — Number, unix čas konce platnosti
    //! ⚠️ Jména klíčů jsou DOHODNUTÁ, neměnit.
    //!
    //! ⛔ TADY SE NIKDY NEUKAZUJE GLYKÉMIE. `onUpdate` sem odbočí dřív, než se
    //! cokoli z dat vykreslí — stará hodnota z doby, kdy hodinky ještě přístup
    //! měly, by se tvářila jako platná.
    //!
    //! ⚠️ Dokud běží starý směr párování (kód z appky → App Settings v Garmin
    //! Connect), zůstává návod k němu jako záložní cesta. Až protokol dosedne,
    //! může zmizet.
    function _drawPairCode(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                           cx as Lang.Number, pad as Lang.Number,
                           y as Lang.Number, footerY as Lang.Number,
                           state as Lang.String) as Void {
        var maxW = w - 2 * pad;
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        var now = Time.now().value();

        var busy = false;
        try {
            var pair = GlucoBiteInfo.pairStatus();
            busy = pair.hasKey("busy") && pair["busy"] == true;
        } catch (e) {}
        var pending = _pendingConfirm();

        // ⭐⭐ ČEKÁ SE NA POTVRZENÍ ÚČTU — má přednost přede vším ostatním.
        //
        // ⚠️ POJISTKA HLÁSÍ STAV, NE PŘÍZNAK SELHÁNÍ: token dorazil v background
        // cyklu, ale bez stisku na hodinkách se nepoužije. Kdyby tu widget
        // mlčel (nebo dál ukazoval „Ziskavam kod..."), vypadalo by to jako
        // porouchané párování a uživatel by čekal na kód, který nepřijde.
        if (pending) {
            _drawPendingConfirm(dc, w, h, cx, pad, y, footerY);
            return;
        }

        // ⚠️ Hláška se bere přes `GlucoBiteDiag.pairMsg()` — jedno místo, které
        // ohlídá typ i to, že se stará hláška po půl hodině přestane ukazovat.
        var msg = GlucoBiteDiag.pairMsg();

        // Právě se vyměňuje kód za přístup — nic jiného teď neplatí.
        if (busy) {
            dc.setColor(GlucoBiteDraw.C_INFO, Graphics.COLOR_TRANSPARENT);
            var bf = GlucoBiteDraw.fitFont(dc, "Paruji...", maxW,
                (h * 0.12).toNumber());
            dc.drawText(cx, y, bf, "Paruji...", Graphics.TEXT_JUSTIFY_CENTER);
            y += dc.getFontHeight(bf) + 4;
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Vymenuji parovaci kod za pristup k tvym datum.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_TEXT);
            return;
        }

        var code = GlucoBiteDiag.str("pair_code");
        var exp = GlucoBiteDiag.num("pair_code_exp");
        var expired = (code != null) && (exp != null) && (exp <= now);

        if (code != null && !expired) {
            _drawCodeBlock(dc, w, h, cx, pad, y, footerY, code as Lang.String,
                exp, now);
            return;
        }

        // ── Kód zatím není (nebo propadl) ───────────────────────────────────
        var title = expired ? "Kod vyprsel" : "Ziskavam kod...";
        var titleColor = expired ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_INFO;
        if (state.equals("pairing")) {
            // Token existuje, ale server ho odmítl — to není totéž jako
            // „ještě jsme se nepárovali".
            title = "Sparuj znovu";
            titleColor = GlucoBiteDraw.C_HIGH;
        }
        var tf = GlucoBiteDraw.fitFont(dc, title, maxW, (h * 0.12).toNumber());
        dc.setColor(titleColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, tf, title, Graphics.TEXT_JUSTIFY_CENTER);
        y += dc.getFontHeight(tf) + 4;

        // ⛔ Když párování zrovna selhalo, DŮVOD má přednost před obecným
        // návodem — bez něj by uživatel opisoval tentýž propadlý kód dokola.
        // ⛔ Nikdy tu není samotný kód ani HTTP číslo.
        if (msg != null) {
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y, msg as Lang.String,
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_HIGH);
            y += 4;
        }

        if (y + tinyH * 2 <= footerY) {
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Az se kod objevi, opis ho v aplikaci GlucoBite.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_TEXT);
            y += 4;
        }
        // Záložní cesta — ⚠️ funguje JEN u verze z obchodu. Sideloadovaná
        // Connect IQ aplikace se v Garmin Connect Mobile vůbec neobjeví,
        // takže žádné App Settings nemá a kód není kam zadat (zjištění z W11,
        // viz `docs/CHANGELOG-GARMIN.md`). Proto je to napsané rovnou.
        if (y + tinyH * 2 <= footerY) {
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Zaloha (jen verze z obchodu): kod z appky vloz v Garmin "
                + "Connect, Nastaveni widgetu.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_DIM);
        }
    }

    //! ⭐⭐ „Cekam na potvrzeni" — token dorazil, ale ještě se NEPOUŽIL.
    //!
    //! Nastane hlavně tehdy, když token vyzvedl BACKGROUND CYKLUS: dialog se
    //! z background service otevřít nedá (`WatchUi` tam neexistuje), takže
    //! token leží v `pair_pending_token` a čeká na otevření widgetu.
    //!
    //! ⛔ TADY SE NIKDY NEUKAZUJE GLYKÉMIE — widget je pořád NESPÁROVANÝ
    //! (`jwt_token` je prázdný) a data, která by šla ukázat, by byla stará
    //! nebo cizí.
    //!
    //! ⚠️ Účet se kreslí co největším písmem: je to jediná informace, podle
    //! které uživatel pozná, že se hodinky chystají spárovat s cizím účtem.
    //!
    //! ⚠️ Hint se ZÁMĚRNĚ nepředává parametrem, ale čte se tady. Dva důvody:
    //!   1. `GlucoBiteInfo.pendingHint()` vrací rovnou `String or Null`,
    //!      kdežto hodnota ze slovníku `status()` je netypovaná — a míchat
    //!      anotované a neanotované parametry v jedné hlavičce je s typovým
    //!      kontrolorem SDK zbytečná loterie (viz `_drawBands`).
    //!   2. Je to jedno místo pravdy, stejně jako u `pair_code`.
    function _drawPendingConfirm(dc as Graphics.Dc, w as Lang.Number,
                                 h as Lang.Number, cx as Lang.Number,
                                 pad as Lang.Number, y as Lang.Number,
                                 footerY as Lang.Number) as Void {
        var maxW = w - 2 * pad;
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);

        var hint = null;
        try { hint = GlucoBiteInfo.pendingHint(); } catch (e) {}

        var title = "Potvrd ucet";
        var tf = GlucoBiteDraw.fitFont(dc, title, maxW, (h * 0.11).toNumber());
        dc.setColor(GlucoBiteDraw.C_INFO, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, tf, title, Graphics.TEXT_JUSTIFY_CENTER);
        y += dc.getFontHeight(tf) + 4;

        // ⚠️⚠️ CHYBĚJÍCÍ ÚČET = VAROVÁNÍ, ⛔ NE prázdné místo. Prázdný řádek by
        // si člověk přečetl jako „nic zvláštního"; tohle musí zarazit.
        var who = "Ucet nelze overit!";
        var whoColor = GlucoBiteDraw.C_LOW;
        if (hint instanceof Lang.String && !hint.equals("")) {
            who = hint as Lang.String;
            whoColor = GlucoBiteDraw.C_TEXT;
        }
        // ⚠️ Font podle VÝŠKY I ŠÍŘKY a text se pro jistotu ještě zkrátí —
        // maskovaný e-mail může být dlouhý („l***@nejakadlouhadomena.cz").
        var wf = GlucoBiteDraw.fitFont(dc, who, maxW, (h * 0.16).toNumber());
        dc.setColor(whoColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, wf, GlucoBiteDraw.fitText(dc, who, wf, maxW),
            Graphics.TEXT_JUSTIFY_CENTER);
        y += dc.getFontHeight(wf) + 4;

        // ⚠️ Formulace odpovídá PATIČCE („vyber: potvrdit ucet"). Tuhle
        // obrazovku uživatel vidí jen tehdy, když se dialog nepodařilo otevřít
        // sám od sebe — musí z ní tedy být poznat, jak ho vyvolat ručně.
        // ⛔ Žádné „stisk" ani „ťukni": na fēnixu se ovládá tlačítky, na Venu
        // dotykem a `BehaviorDelegate` obojí sjednocuje.
        if (y + tinyH * 2 <= footerY) {
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Cekam na potvrzeni - potvrd ucet vyberem.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_TEXT);
            y += 2;
        }
        if (y + tinyH <= footerY) {
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Bez potvrzeni se zadna data neukazi ani neodesilaji.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_DIM);
        }
    }

    //! Samotný kód. ⚠️ Čte se z HODINEK NA ZÁPĚSTÍ a opisuje do telefonu —
    //! čitelnost je tu důležitější než elegance, proto co největší font
    //! a rozdělení na dva řádky, když se na jeden nevejde slušně velký.
    function _drawCodeBlock(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                            cx as Lang.Number, pad as Lang.Number,
                            y as Lang.Number, footerY as Lang.Number,
                            code as Lang.String, exp as Lang.Number or Null,
                            now as Lang.Number) as Void {
        var maxW = w - 2 * pad;
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);

        // Dole si necháme místo na odpočet (1 řádek) a instrukci (2 řádky).
        var reserve = tinyH * 3 + 6;
        var codeH = footerY - y - reserve;
        if (codeH < tinyH) { codeH = tinyH; }

        // ⚠️ STROP VELIKOSTI JE `FONT_LARGE`. Kód obsahuje PÍSMENA, takže na něj
        // nejdou použít `FONT_NUMBER_*` (mají jen číslice). Větší písmo na
        // hodinkách prostě není — víc už se z toho vytěžit nedá.
        //
        // ⚠️ Pravidlo dělení je MĚŘITELNÉ, ne odhadnuté: když se kód nevejde
        // na jeden řádek ani ve FONT_MEDIUM, rozdělí se na dva. Jinak by na
        // úzkém displeji skončil v nejmenším písmu, které se na zápěstí
        // nepřečte. Formát kódu je „K7M4-P2XQ" (kontrakt v1.2, sekce 2b),
        // takže se dělí přesně v pomlčce.
        var lines = [code];
        if (dc.getTextWidthInPixels(code, Graphics.FONT_MEDIUM) > maxW) {
            lines = _splitCode(code);
        }

        var lineH = codeH / lines.size();
        // Strop výšky řádku — na velkém kulatém displeji by se jinak font
        // vyhoupl do velikosti, ve které se dva řádky srazí k sobě.
        var maxLineH = (h * 0.30).toNumber();
        if (lineH > maxLineH) { lineH = maxLineH; }

        var widest = lines[0] as Lang.String;
        for (var i = 1; i < lines.size(); i += 1) {
            var candidate = lines[i] as Lang.String;
            if (dc.getTextWidthInPixels(candidate, Graphics.FONT_XTINY)
                    > dc.getTextWidthInPixels(widest, Graphics.FONT_XTINY)) {
                widest = candidate;
            }
        }
        var font = GlucoBiteDraw.fitFont(dc, widest, maxW, lineH);
        var fh = dc.getFontHeight(font);

        dc.setColor(GlucoBiteDraw.C_TEXT, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i += 1) {
            dc.drawText(cx, y, font, lines[i] as Lang.String,
                Graphics.TEXT_JUSTIFY_CENTER);
            y += fh;
        }
        y += 2;

        // ── Zbývající platnost ──────────────────────────────────────────────
        // ⚠️ Bez odpočtu člověk neví, jestli má opisovat, nebo počkat na nový.
        if (exp != null) {
            var left = (exp as Lang.Number) - now;
            if (left < 0) { left = 0; }
            var color = (left < 60) ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_MUTED;
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, y, Graphics.FONT_XTINY,
                "plati jeste " + _fmtCountdown(left),
                Graphics.TEXT_JUSTIFY_CENTER);
            y += tinyH;
        }

        if (y + tinyH <= footerY) {
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Zadejte tento kod v aplikaci GlucoBite",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_MUTED);
        }
    }

    //! Rozdělí kód na dva řádky — přednostně v pomlčce („K7M4-P2XQ"), jinak
    //! v polovině. Oddělovač se nekreslí; dva řádky ho nahradí.
    function _splitCode(code as Lang.String) as Lang.Array {
        var idx = code.find("-");
        if (idx != null) {
            var a = code.substring(0, idx);
            var b = code.substring(idx + 1, code.length());
            // ⚠️ Lokální ne-null kopie — `substring` vrací `String or Null`.
            if (a != null && b != null) {
                return [a as Lang.String, b as Lang.String];
            }
        }
        var half = code.length() / 2;
        if (half < 1) { return [code]; }
        var h1 = code.substring(0, half);
        var h2 = code.substring(half, code.length());
        if (h1 != null && h2 != null) {
            return [h1 as Lang.String, h2 as Lang.String];
        }
        return [code];
    }

    //! „9:05". Vteřiny se doplňují nulou, jinak by „9:5" vypadalo jako chyba.
    function _fmtCountdown(seconds as Lang.Number) as Lang.String {
        var m = seconds / 60;
        var s = seconds % 60;
        var ss = (s < 10) ? "0" + s.toString() : s.toString();
        return m.toString() + ":" + ss;
    }
}
