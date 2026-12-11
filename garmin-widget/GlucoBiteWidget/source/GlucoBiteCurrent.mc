import Toybox.Application;
import Toybox.Lang;

//! Aktuální glykémie a IOB — datová vrstva displeje, ZÁPIS (widget v2, 2026-08-26).
//!
//! CO TO JE
//! --------
//! Jediné místo, kde se drží odpověď z `GET /api/v1/garmin-ciq/current`.
//! Zapisuje sem `GlucoBiteFetcher` (popředí) a může sem zapisovat i background
//! service (`store()` je proto `(:background)` a NESAHÁ na WatchUi).
//!
//! ═══ 🔴⭐⭐ ROZDĚLENO NA DVA SOUBORY — PAMĚŤOVÁ DIETA POZADÍ (2026-09-08) ═══
//! Background service padal každých 5 minut na `Out Of Memory` (`CIQ_LOG.YML`
//! z Venu Sq 2). Pozadí má **32 kB** a nahrává se do něj **všechno**
//! `(:background)` — a tenhle modul měl 68 funkcí, z nichž pozadí volá **16**.
//! Zbytek (čtení `snapshot()`, `iobLine()`, formátování, čtení měřidel, stav
//! glance) se přestěhoval do **`GlucoBiteInfo`** s anotací `(:glance)`, která
//! ho z pozadí vyřadí a v glance i plné aplikaci nechá.
//!
//! ⭐ CO TU ZŮSTÁVÁ A PROČ — pravidlo je „volá to pozadí?", ⛔ ne „souvisí to":
//!   * `store()` + `_store200`/`_storeSeries`/`_putIf`/`_putIfOk`/`_del`/
//!     `_same`/`_d*` — zápis odpovědi (`GlucoBiteBackground.onCurrentReceive`).
//!   * `genOk()`, `generation()` — generace spárování (každý request).
//!   * `reset()` — volá `GlucoBitePairing._activate` (pozadí).
//!   * měřidla ZÁPIS (`noteWake`, `noteRadio`, `noteBattery`+`resetMeters`,
//!     `noteSendSkipped`, `noteCurrentAttached`, `noteBackgroundFetch`).
//!   * `lastAttachedAt()` — čte `GlucoBiteBackground._canDefer`.
//!   * ⚠️ `secondsOf()`, `noteTimerRegistered()`, `lastTimerRegister()` — čte
//!     je `GlucoBiteWidgetApp` (AppBase), a ten se do pozadí nahrává VŽDY
//!     (`getServiceDelegate` → `_ensureTimerRegistered`). 🪤 Tohle je snadné
//!     přehlédnout: AppBase nemá anotaci, a přesto je v 32 kB rozpočtu.
//!   * `noteRadioUi()` — volá jen UI, ale je to tři řádky nad `_bumpKey`,
//!     který tu stejně je; kopírovat `_bumpKey` do `GlucoBiteInfo` by stálo
//!     víc, než se ušetří.
//!   * všechny klíče `K_*` — ⭐ jediný registr klíčů `cg_*`; `GlucoBiteInfo`
//!     je čte jako `GlucoBiteCurrent.K_…`. Konstanta je pár bajtů.
//!
//! ⛔⛔ KDO SEM PŘIDÁ FUNKCI, KTEROU POZADÍ NEVOLÁ, ať ji dá do `GlucoBiteInfo`.
//! ⛔⛔ A KDO Z POZADÍ ZAVOLÁ `GlucoBiteInfo.*`, dostane runtime pád
//! „Symbol Not Found" — ⛔ překladač to NEOHLÍDÁ (AppBase odkazuje na
//! neanotované View třídy a překládá se to bez chyby).
//!
//! ⛔ ŽÁDNÉ SÍŤOVÉ VOLÁNÍ TADY NENÍ. Tenhle modul jen ukládá a čte — proto se
//! z něj smí volat odkudkoli (popředí, background, glance).
//! ⚠️ OD W31 (2026-08-28) SEM PÍŠOU **TŘI** CESTY, ne dvě: `GlucoBiteFetcher`
//! (popředí), `GlucoBiteBackground` (pozadí) a nově `GlucoBiteGlanceNet`
//! (glance). ⭐ Všechny přes `store()`, tedy do týchž klíčů — právě proto se
//! číslo na kartě a v otevřeném widgetu ⛔ nemůže rozejít.
//! ⚠️ Dřívější poznámka „glance nesmí na síť" byla NAŠE opatrnost, ⛔ ne
//! omezení Connect IQ; doložení je v hlavičce `GlucoBiteGlanceView`.
//!
//! ⭐ STÁŘÍ SE POČÍTÁ ZNOVU PŘI KAŽDÉM VYKRESLENÍ.
//! Server pošle `measured_ago_s` platné v okamžiku odpovědi. Kdybychom ho jen
//! zobrazili, ukazovaly by hodinky „před 2 min" i hodinu po posledním stažení.
//! Skutečné stáří = `measured_ago_s + (teď − kdy jsme odpověď dostali)`.
//! Ze stejného důvodu se `stale` NEBERE jen ze serveru — server ho spočítal
//! v minulosti a od té doby hodnota stárla dál.
//!
//! ⛔ ZASTARALÁ GLYKÉMIE SE NESMÍ TVÁŘIT JAKO ČERSTVÁ. Nad `STALE_AFTER_S`
//! je hodnota šedá a s viditelným stářím, nad `HIDE_AFTER_S` se číslo
//! NEZOBRAZÍ VŮBEC — pomlčka je bezpečnější než staré číslo.
//! (Prahy i `snapshot()` jsou od 2026-09-08 v `GlucoBiteInfo`; pravidlo platí.)
//!
//! ⭐⭐ A OD 1.17.0 (2026-09-07) TOTÉŽ PLATÍ PRO **IOB** — do té doby ⛔ ne.
//! Tři věci, které to drží pohromadě (⛔ ani jednu nerušit samostatně):
//!   1. `GlucoBiteInfo.snapshot()` vrací `iobFresh` / `iobHide` a ⭐ jediné
//!      pravidlo zobrazení je `GlucoBiteInfo.iobLine()`; obě obrazovky ho volají.
//!   2. `_store200()` zapíše `cg_at` ⭐ AŽ PO hodnotách a jen když dosedly
//!      (`_putIfOk`) — bez toho by stáří IOB lhalo stejně jako stáří glykémie.
//!   3. 204 maže `cg_iob` — jinak by `cg_at` z prázdné odpovědi omládlo IOB.
//!      ⭐ Od V4-I (INT04) maže 204 ze stejného důvodu i statistiky.
//! ⛔ Hodinky si úbytek IOB ⛔ NEDOPOČÍTÁVAJÍ. ⛔ A `iob_measured_ago_s`
//! ze serveru ⛔ NENÍ časovač (je to stáří poslední dávky, ⛔ ne výpočtu).
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md` a `docs/NAVRH-UI-WIDGET-V2.md`.
(:background)
module GlucoBiteCurrent {

    // ═══ ⭐⭐ VERZE WIDGETU — JEDINÝ LITERÁL V CELÉM KÓDU (1.17.0, 2026-09-07) ══
    //
    // 🔴 PROČ SE SEM PŘESTĚHOVALA. Verze žila jen v `GlucoBiteDiagView
    // .WIDGET_VERSION`, což je ⛔ NEANOTOVANÝ modul — background service
    // (`GlucoBiteBackground`) ho ⛔ nevidí. A právě background má od 1.17.0
    // posílat verzi na server v těle `POST /garmin-ciq/batch` (bod H zadání,
    // návrh v `docs/prirucka/40-VERZE-A-KOMPATIBILITA.md`, kapitola 7).
    //
    // ⭐ `GlucoBiteCurrent` je `(:background)`, takže je v ⭐ background,
    // ⭐ glance i ⭐ plné aplikaci — jediné místo, odkud verzi vidí všichni.
    // ⚠️ `GlucoBiteDiagView.WIDGET_VERSION` zůstal (stránka 16/19 ho kreslí),
    // ale je to už jen ALIAS na tuhle konstantu ⇒ ⛔ v kódu ⛔ NEJDE zvednout
    // jen jednu z nich.
    //
    // ⛔⛔ DRUHÉ MÍSTO ZŮSTÁVÁ `manifest.xml` (`version="…"`) a ⛔ nedá se
    // s tímhle sloučit: manifest čte instalátor Garminu ⛔ PŘED spuštěním kódu
    // a Connect IQ verzi aplikace za běhu ⛔ nevystavuje. ⭐ Jak zabránit
    // rozejití těch dvou, je popsané v `docs/changelog/CHANGELOG-WIDGET.md`.
    //
    // 🪤🪤 **PROČ 1.26.0 A NE 1.25.0** (9. 9. 2026). 1.25.0 se přeložila
    // ⭐ DVAKRÁT s ⛔ různým obsahem: v 07:14 (W47) a v 11:35 (W48, SpO2).
    // Ta první je nasazená na zápěstí a doložená ⇒ ⛔ dvě různé binárky pod
    // jedním číslem, které stránka 16/19 ⛔ nerozliší. ⭐ Doklad je v
    // `docs/changelog/EVIDENCE-BUILDU-WIDGET.md` — dva řádky `1.25.0`
    // s ⛔ JINÝM SHA-256. ⇒ Od téhle chvíle to hlídá brána **G3c**
    // v `build-widget.ps1`: verzi s řádkem „nasazeno ANO" ⛔ nepřeloží.
    const WIDGET_VERSION = "1.31.0";

    // ── Klíče v Application.Storage ──────────────────────────────────────────
    // ⚠️ Prefix `cg_` (current glucose). NEZAMĚŇOVAT s `cur_`, což jsou kurzory
    // odesílání senzorů v `GlucoBiteCursors`. Dva různé světy, podobný prefix.
    const K_GLUCOSE  = "cg_glu";
    const K_UNIT     = "cg_unit";
    const K_TREND    = "cg_trend";
    const K_MEAS_AGO = "cg_ago";
    const K_IOB      = "cg_iob";
    //! ⚠️⚠️ STÁŘÍ POSLEDNÍ DÁVKY INZULINU (server `iob_measured_ago_s`),
    //! ⛔⛔ **NE stáří výpočtu IOB**. Rozbor bezpečnosti ze 7. 9. 2026 na tohle
    //! výslovně upozorňuje: ⛔ tenhle údaj se ⛔ NESMÍ použít jako časovač
    //! zastarání IOB. Člověk, který si sedm hodin nepíchl, má `iob_measured_ago_s`
    //! = 7 h, a přitom je jeho IOB spočítané před minutou a je správně.
    //! ⭐ Stáří VÝPOČTU se bere z `K_FETCHED` — viz `GlucoBiteInfo.snapshot()`.
    const K_IOB_AGO  = "cg_iobago";
    //! ⭐ 1.29.0 (W-CIF): změna glykémie za 5 min ze serveru (`delta`, jednotky
    //! odpovědi). ⛔ Hodinky ji NEPOČÍTAJÍ — jen předají ciferníku (`GB DATA`).
    //! Kritická jako trend (patří ke stejnému měření) ⇒ `_putIfOk`; 204 ji maže.
    const K_DELTA    = "cg_delta";
    //! 💉 1.30.0 (W-CIF 2, majitel 23. 10.): unix čas POSLEDNÍHO BOLUSU (rychlý
    //! inzulin) = staženo − `last_bolus_ago_s`, zaokrouhleno na minuty (⛔ zápis
    //! do flash každý cyklus kvůli sekundovému rozdílu hodin). Kritické jako IOB:
    //! starší čas bolusu s čerstvým `cg_at` by tvrdil „dlouho nic" ⇒ riziko dvojí
    //! dávky. Chybí ⇒ smazat (⛔ 0); 204 maže.
    const K_BOLUS_AT = "cg_bolat";
    //! ⭐ Serverové `stale` z odpovědi `/current` (1 / 0 / chybí).
    //! ⛔ Smí čerstvost jen ODEBRAT, ⛔ nikdy přidat — viz `GlucoBiteInfo.snapshot()`.
    const K_SRV_STALE = "cg_srvstale";
    //! ⭐ Čas hodinek, kdy dorazila ÚSPĚŠNÁ odpověď (200 nebo 204).
    //! ⚠️ Má dvě role: počítá se z něj stáří hodnoty A ZÁROVEŇ je to
    //! „naposledy fungovalo stahování" — proti němu se poměřuje `K_ERR_AT`.
    const K_FETCHED  = "cg_at";
    const K_STATE    = "cg_state";   //! "ok" | "nodata"
    //! Poslední HTTP/síťový kód `/current`. ⛔ NENÍ to „aktuální chyba" —
    //! po úspěchu se nemaže. Aktuálnost rozhoduje `GlucoBiteInfo.lastError()`.
    const K_ERR      = "cg_err";
    const K_ERR_AT   = "cg_errat";   //! kdy k té chybě došlo

    // Volitelná rozšíření odpovědi (server je zatím NEPOSÍLÁ — viz návrh v docs).
    const K_LOW      = "cg_low";     //! dolní práh cíle v JEDNOTKÁCH ODPOVĚDI
    const K_HIGH     = "cg_high";    //! horní práh cíle
    const K_TIR      = "cg_tir";
    const K_TAR      = "cg_tar";
    const K_TBR      = "cg_tbr";
    //! ⭐ % času POD CÍLEM UŽIVATELE (`v < low_threshold`), kontrakt v1.9.
    //! ⛔ NENÍ to `K_TBR`! To má fixní klinický práh 3,9 mmol/L a s TIR se
    //! u cíle začínajícího pod 3,9 překrývá. Rozdělení celku (tři sloupce na
    //! stránce Statistiky) se kreslí z `K_BELOW + K_TIR + K_TAR`.
    const K_BELOW    = "cg_below";
    const K_STATWIN  = "cg_statwin"; //! okno TIR/TAR/TBR v hodinách
    const K_AVG      = "cg_avg";
    const K_AVGWIN   = "cg_avgwin";  //! okno průměru v hodinách
    //! ⭐ Kolik měření se do statistik SKUTEČNĚ započítalo (server od W20).
    //! ⚠️ Není to „kolik jich CGM naměřilo" — fantomové hodnoty (senzor mimo
    //! tělo, warm-up, po expiraci) se filtrují stejně jako v lékařském reportu.
    const K_COUNT    = "cg_cnt";
    const K_SER_VAL  = "cg_sv";      //! Array hodnot (může obsahovat null = mezera)
    const K_SER_START= "cg_ss";      //! čas prvního vzorku (unix)
    const K_SER_STEP = "cg_sd";      //! rozestup vzorků v sekundách

    //! ⭐ STAV CESTY „GLANCE → SÍŤ" (W31, 2026-08-28).
    //!
    //! ⛔ NEZAMĚŇOVAT s `K_FETCHED` (`cg_at`). `cg_at` je „kdy naposledy
    //! DORAZILA úspěšná odpověď" — a zapisuje ho background, popředí i glance
    //! dohromady. Tohle je stav JEDNÉ z těch tří cest, té nejnovější a jediné,
    //! kterou nejde ověřit překladem ani v simulátoru.
    //!
    //! `K_GFETCH_RC` má tři významy a všechny tři jsou potřeba:
    //!   `null` → glance se o síť ⛔ nikdy nepokusila,
    //!   `0`    → request ODEŠEL, ale ⛔ odpověď nikdy nedorazila (typicky
    //!            proto, že systém glance proces po vykreslení ukončil —
    //!            viz „Background UI Update" v `GlucoBiteGlanceView`),
    //!   jinak  → poslední HTTP / Connect IQ kód.
    //! ⚠️ Sentinel `0` se zapisuje PŘI ODESLÁNÍ, ne po něm. Kdyby se zapisoval
    //! až v callbacku, stav „nikdy nedorazila odpověď" by nešlo odlišit od
    //! „nikdy jsme to nezkusili" — a to je právě ta otázka, kvůli které to tu je.
    const K_GFETCH_AT = "cg_gfat";
    const K_GFETCH_RC = "cg_gfrc";

    // ═══ ⭐⭐ MĚŘIDLA SPOTŘEBY (W33, 2026-08-28) ══════════════════════════════
    //
    // 🔴 PROČ TO VZNIKLO. Majitel nahlásil, že se hodinky proti widgetu v1
    // „RAZANTNĚ rychleji vybíjejí" — a ⛔ neměl jak zjistit, jestli jakákoli
    // oprava zabrala. Dojem proti dojmu. Tyhle čtyři klíče z toho dělají číslo.
    //
    // ⭐ NEJDRAŽŠÍ JE RÁDIO, proto se počítá po SMĚRECH. Jedno rádiové okno =
    // jeden `makeWebRequest`, ať dopadne jakkoli (i `-104` stálo probuzení
    // rádia). Počítá se PŘI ODESLÁNÍ, ⛔ ne v callbacku — request, na který
    // nedorazí odpověď, baterii stál úplně stejně.
    //
    // ⚠️ Okno měření se resetuje SAMO při nabíjení (viz `noteBattery`), takže
    // odpovídá přesně tomu, co majitel umí udělat rukama: „nabij na 100 %,
    // po 24 h se podívej". ⛔ Bez toho by čísla po měsíci provozu byla
    // nesrovnatelná s čímkoli.
    //
    //! Kolik requestů ODEŠLO (dávka vzorků/aktivit — `/batch`, `/data`).
    const K_RF_TX  = "rf_tx";
    //! ⭐⭐ Kolik requestů STÁHLO **Z POZADÍ** (`/current` z background cyklu).
    //!
    //! ⚠️⚠️ ZMĚNA VÝZNAMU (W35, 2026-08-31). Do 1.10.0 se sem počítaly VŠECHNY
    //! tři cesty (pozadí + glance + otevřený widget) dohromady — a tím se to
    //! číslo stalo ⛔ NEPOUŽITELNÝM právě k tomu, k čemu vzniklo.
    //!
    //! 🔴 KONKRÉTNĚ: přiložená glykémie (W34) má `- stazeno` srazit skoro na
    //! nulu. Jenže když se do stejného čísla počítá i pár stažení z glance,
    //! majitel ⛔ nepozná rozdíl mezi „oprava nezabrala" a „oprava zabrala
    //! a tohle jsou requesty, které si vyžádal sám pohledem na kartu".
    //! Měřidlo má měřit to, co chceme řídit — a řídit umíme jen pozadí.
    //!
    //! ⛔ Kdo sem vrátí volání z `GlucoBiteFetcher` nebo `GlucoBiteGlanceNet`,
    //! vrátí i tu nerozlišitelnost. Na ty je `K_RF_RXUI` níž.
    const K_RF_RX  = "rf_rx";
    //! ⭐ Kolik requestů STÁHLO NA POKYN UŽIVATELE — glance karta
    //! (`GlucoBiteGlanceNet`) a otevřený widget (`GlucoBiteFetcher`).
    //!
    //! ⚠️ Tohle číslo se ⛔ NEDÁ řídit kódem: roste tím, jak často se majitel
    //! dívá. Proto je vedle `K_RF_RX`, ⛔ ne v něm — do součtu „Radio celkem"
    //! patří (rádio se probudilo), do hodnocení optimalizací ⛔ ne.
    const K_RF_RXUI = "rf_rxui";
    //! ⭐⭐ Kolikrát přišla glykémie ROVNOU S ODPOVĚDÍ NA DÁVKU (klíč `current`).
    //! ⛔ NENÍ to rádiové okno — je to okno **UŠETŘENÉ**. Do součtu se proto
    //! nepřičítá; kreslí se vedle něj jako doklad, že W34 opravdu funguje.
    const K_ATT_N  = "cg_attn";
    //! ⭐ Kdy naposledy dávka glykémii přinesla. ⛔ Není to jen diagnostika:
    //! čte to `GlucoBiteBackground._canDefer` a rozhoduje se podle toho, jestli
    //! má vůbec smysl odkládat dávku (viz tam). Proto se ⛔ NENULUJE při resetu
    //! měřidel — reset je ruční/nabíjecí úkon a ⛔ nesmí přepnout kadenci
    //! odesílání.
    const K_ATT_AT = "cg_attat";
    //! Kolik bylo probuzení pětiminutového background cyklu.
    const K_BG_N   = "bg_n";
    //! ⭐⭐ Kdy naposledy ÚSPĚŠNĚ proběhla registrace pětiminutového timeru
    //! (`Background.registerForTemporalEvent`, viz `GlucoBiteWidgetApp`).
    //!
    //! ⛔ NENÍ to počítadlo a ⛔ NENULUJE se ani při resetu měřidel, ani při
    //! odpárování (`deleteKeys` v `GlucoBiteDiagView`) — je to stav ZAŘÍZENÍ,
    //! ⛔ ne stav účtu, a naplánovaná událost odpárování přežije taky. Kdyby se
    //! mazalo, ztratila by se záložní reference pro pojistku
    //! `GlucoBiteWidgetApp.TIMER_WATCHDOG_S`. Právě proto se dá na stránce
    //! „Zarizeni" přečíst odpověď na otázku, kvůli které vznikl:
    //! **mění se to číslo při každém pohledu na glance kartu?** Když ano,
    //! oprava z W36 nezabrala a widget si sběr dat přeplánovává pod rukama.
    const K_REG_AT = "bg_reg_at";
    //! ⭐ Kolik cyklů ZÁMĚRNĚ nic neodeslalo (spořicí kadence — viz
    //! `GlucoBiteBackground.SEND_MIN_GAP_S`). ⛔ Není to ztráta ani chyba;
    //! je to přesně ta úspora, kterou má tahle stránka doložit.
    const K_SKIP_N = "bg_skip";
    //! Stav baterie na začátku okna měření (procenta, Number) a kdy to bylo.
    const K_BAT_V  = "bat_ref_v";
    const K_BAT_AT = "bat_ref_at";
    //! Poslední známý stav baterie — aby stránka nemusela sahat na `System`
    //! (a `Toybox.System` se tím nemusel tahat do tohohle modulu).
    const K_BAT_NOW = "bat_now";

    //! O kolik procent musí baterie STOUPNOUT, aby se to počítalo za nabíjení
    //! a okno měření se resetovalo. ⚠️ Ne 1 %: hodnota kolísá s teplotou
    //! a zátěží a jediný náhodný poskok nahoru by měření vynuloval.
    const BAT_CHARGE_STEP = 5;

    //! Horní mez důvěryhodného `measured_ago_s`. Cokoli mimo `0 … 24 h` je
    //! rozbitá odpověď a ⛔ NESMÍ se uložit — viz `_store200`.
    //! ⚠️ Chybějící stáří ⛔ NEZNAMENÁ „čerstvé" (viz `GlucoBiteInfo.snapshot()`).
    const MEAS_AGO_MAX_S = 24 * 60 * 60;

    //! ⭐ Kód „odpověď se nepodařilo uložit" pro `K_ERR`.
    //! ⚠️ ZÁMĚRNĚ malé kladné číslo: HTTP kódy začínají na 100 a chyby
    //! Connect IQ jsou záporné, takže se s ničím nepotká. Text k němu je
    //! v `GlucoBiteFetcher.errorText`.
    const ERR_STORE = 1;

    //! ⭐⭐ GENERACE SPÁROVÁNÍ (bod E rozboru, 1.17.0).
    //! ⚠️ Klíč vlastní `GlucoBitePairing` (`generation()` / `bumpGeneration()`);
    //! tenhle modul ho jen ČTE — stejně jako čte `needs_pairing`. ⛔ Nesmí ho
    //! měnit a ⛔ nesmí kvůli němu vzniknout závislost na `GlucoBitePairing`.
    const PAIR_GEN_KEY = "pair_gen";

    //! ⭐ Kdy server naposledy odmítl náš token (401). ⚠️ Vlastní ho taky
    //! `GlucoBitePairing` (`GlucoBitePairing.K_REJECT_AT`) — tady se jen
    //! zapisuje spolu s `needs_pairing`, aby razítko a příznak nešly rozdělit.
    const PAIR_REJECT_KEY = "pair_rej_at";

    //! Kolik bodů grafu si nejvýš uložíme. Connect IQ má omezenou paměť
    //! a přeplněné Storage aplikaci shodí.
    const MAX_SERIES = 72;

    // ── Zápis ────────────────────────────────────────────────────────────────

    // ═══ ⭐⭐ GENERACE SPÁROVÁNÍ — POZDNÍ ODPOVĚĎ NESMÍ NAPLNIT CIZÍ CACHE ════
    //
    // 🔴 CO SE OPRAVUJE (bod 8 rozboru ze 7. 9. 2026, 1.17.0). Síťové callbacky
    // (`GlucoBiteFetcher`, `GlucoBiteGlanceNet`, `GlucoBiteBackground`) zapisovaly
    // do společné cache `cg_*` ⛔ bez jakékoli kontroly, jestli pořád patří
    // témuž spárování. Když uživatel uprostřed rozpracovaného requestu widget
    // ODPÁRUJE (nebo se spáruje s jiným účtem), ⛔ stará odpověď dorazí PO
    // úklidu a smazanou cache znovu naplní. Na displeji by se pak ukázala
    // ⛔ **data předchozího účtu**.
    //
    // ⭐ ŘEŠENÍ: každé spárování má vlastní GENERAČNÍ ČÍSLO. Odesílatel si ho
    // zachytí PŘED `makeWebRequest`, callback ho předá sem a zápis proběhne
    // ⛔ jen při shodě. Odpárování i nové spárování generaci zvednou.
    //
    // ⚠️ Samotné zrušení requestu by ⛔ NESTAČILO: odpověď už může být
    // připravená k doručení a Connect IQ callback stejně zavolá.
    //
    //! Je odpověď zachycená v generaci `gen` pořád platná?
    //! ⚠️ `gen == null` = volající generaci neřeší (⛔ nemá nastat; je to
    //! pojistka pro případ, že by se sem někdo doplnil bez ní).
    function genOk(gen as Lang.Number or Null) as Lang.Boolean {
        if (gen == null) { return true; }
        var cur = _int(PAIR_GEN_KEY);
        var curN = (cur == null) ? 0 : (cur as Lang.Number);
        return (gen as Lang.Number) == curN;
    }

    //! Aktuální generace spárování (0 = ⛔ nikdy se nespárovalo/neodpárovalo).
    //! ⚠️ Volá se TĚSNĚ PŘED `makeWebRequest` a hodnota se nese s requestem.
    function generation() as Lang.Number {
        var cur = _int(PAIR_GEN_KEY);
        return (cur == null) ? 0 : (cur as Lang.Number);
    }

    //! Ulož odpověď `/current`. Volá se z popředí i (volitelně) z backgroundu.
    //!
    //! `gen` = generace spárování zachycená PŘED odesláním requestu (viz výš).
    //! `responseCode` je kód z `makeWebRequest` — kladný = HTTP, záporný =
    //! chyba Connect IQ (např. −104 bez BLE spojení).
    function store(gen as Lang.Number or Null, responseCode as Lang.Number,
            data, now as Lang.Number) as Void {
        try {
            // ⛔⛔ ODPOVĚĎ Z JINÉHO SPÁROVÁNÍ SE ZAHAZUJE CELÁ — včetně chyb.
            // I zápis `cg_err` by byl tvrzení o účtu, který už na hodinkách
            // není.
            if (!genOk(gen)) { return; }

            if (responseCode == 200 && data instanceof Lang.Dictionary) {
                _store200(data, now);
                return;
            }

            if (responseCode == 204) {
                // 204 = uživatel nemá žádná použitelná CGM data.
                // ⛔ Staré číslo se MAŽE. Kdybychom ho nechali, hodinky by
                // dál ukazovaly hodnotu, o které server právě řekl, že ji nemá.
                _putIf(K_STATE, "nodata");
                _del(K_GLUCOSE);
                // ⛔⛔ A S NÍM I IOB (1.17.0). `K_FETCHED` se o dva řádky níž
                // posune na `now`, a stáří IOB se ⭐ počítá právě z něj — kdyby
                // tu `cg_iob` zůstalo, ⛔ zestárlá hodnota by se rázem tvářila
                // jako čerstvě spočítaná. Tohle je ta jediná cesta, kterou by
                // ochrana z bodu A šla obejít.
                _del(K_IOB);
                _del(K_IOB_AGO);
                // ⛔⛔ A I STATISTIKY (audit INT04, V4-I, 2026-09-26). Stejná
                // past jako u IOB: `K_FETCHED` níž omládne a stránky 2/19
                // a 3/19 by pak staré „v cili 88 %" kreslily jako čerstvé.
                // ⭐ Stáří statistik = stáří `K_FETCHED` (viz
                // `GlucoBiteInfoFg.statsAge`) platí JEN díky tomu, že každá
                // cesta, která posune `K_FETCHED`, statistiky buď zapíše
                // (`_store200`), nebo smaže (tady). ⛔ Kdo tenhle řádek zruší,
                // vrátí staré procenta s čerstvým časem.
                // ⚠️ Paměť pozadí: jeden řádek, `_clearStats` tu už je; ⛔ žádný
                // nový klíč ani zápis do flash (`_del` sahá jen na existující).
                _clearStats();
                // ⛔⛔ 1.29.0 (W-CIF): TOTÉŽ PRO DELTU A ŘADU GRAFU. Ciferník
                // „GB DATA" kreslí řadu s časem `K_FETCHED` — stará řada by
                // s omládlým razítkem vypadala jako čerstvá. `_del` sahá jen
                // na existující klíče (žádný zápis do flash navíc).
                _del(K_DELTA);
                _del(K_BOLUS_AT);
                _clearSeries();
                // ⭐ 204 JE ÚSPĚCH CESTY: server odpověděl, jen nemá co poslat.
                // `K_FETCHED` = poslední ÚSPĚŠNÉ stažení, a tím se případná
                // starší chyba stává historií (viz `GlucoBiteInfo._errCurrent`).
                // ⛔ `K_ERR` se ZÁMĚRNĚ nemaže — drží se kvůli řádku
                // „Drive stahovani" v diagnostice. Rozhoduje razítko.
                Application.Storage.setValue(K_FETCHED, now);
                return;
            }

            // ⚠️ 401 = token neplatí (typicky po rotaci JWT_SECRET_KEY).
            // 25. 8. 2026 widget v tomhle stavu jen tiše selhával dokola.
            // Příznak čte UI a ukáže, CO S TÍM.
            if (responseCode == 401) {
                Application.Storage.setValue("needs_pairing", true);
                // ⭐ 1.17.0 (bod C): razítko odmítnutí se zapisuje SPOLU
                // s příznakem. Podle něj se rozhoduje, kdy se smí token
                // JEDNOU ZA DLOUHO znovu ověřit — viz
                // `GlucoBitePairing.shouldRecheckToken`. ⛔ Příznak bez razítka
                // by znamenal, že se ověřuje hned v příštím cyklu, tedy přesně
                // to opakování, které se tímhle ruší.
                Application.Storage.setValue(PAIR_REJECT_KEY, now);
            }

            // Hodnota se ZÁMĚRNĚ nemaže — jen zestárne a UI ji podle stáří
            // zešedne nebo schová. Krátký výpadek sítě nemá mazat displej.
            // ⚠️ `K_ERR` přes `_putIf` (opakovaná stejná chyba nic nepřepisuje),
            // ⛔ `K_ERR_AT` VŽDY — razítko je to, co rozhoduje o aktuálnosti,
            // a ⛔ bez něj se chyba vůbec nezobrazí (viz `GlucoBiteInfo._errCurrent`).
            _putIf(K_ERR, responseCode);
            Application.Storage.setValue(K_ERR_AT, now);
        } catch (e) {
            // Displej nesmí shodit background service ani widget.
        }
    }

    // ═══ 🔴⭐⭐ NOVÝ ČAS AŽ PO NOVÝCH HODNOTÁCH (bod B, 1.17.0, 2026-09-07) ════
    //
    // 🔴 CO SE OPRAVUJE. Do 1.16.0 tahle funkce zapsala `cg_at` (= „tohle je
    // čerstvé") **jako druhý řádek**, tedy ⛔ DŘÍV než glykémii, jednotku
    // a stáří měření. A protože `_putIf()` chyby zápisu ⛔ POLYKÁ (`catch (e) {}`),
    // stačilo, aby se kterýkoli z těch zápisů nepovedl — typicky zaplněná
    // flash; Garmin selhání zápisu do `Storage` dokumentuje — a na hodinkách
    // zůstala ⛔ **stará hodnota s novým časem**. ⇒ Displej označí starý údaj
    // za čerstvější, než je. U appky o glykémii je to ten nejhorší směr chyby.
    //
    // ⭐ NOVÉ POŘADÍ — a proč přesně takhle:
    //   1. **Ověř odpověď v paměti.** Nesmyslné `measured_ago_s` se ⛔ vůbec
    //      neuloží (a chybějící ⛔ NEZNAMENÁ „čerstvé" — viz `GlucoBiteInfo.snapshot()`).
    //   2. **Zapiš hodnoty a OVĚŘ, že dosedly** (`_putIfOk` čte zpátky).
    //   3. **Teprve pak `cg_state` a `cg_at`.** Když krok 2 selhal, ⛔ čas se
    //      NEPOSUNE: hodnoty (staré i nově zapsané) prostě stárnou dál a UI
    //      je podle stáří ztlumí nebo schová. ⭐ Fail-safe je vždycky směrem
    //      k „je to starší, než si myslíš".
    //   4. Volitelná rozšíření (`stats`, `series`, prahy) — ⛔ NEkritická:
    //      nemluví o čerstvosti glykémie, takže ⛔ neblokují razítko.
    //
    //! ⚠️ Nekritická pole dál jdou přes `_putIf` (W33, 2026-08-28): do flash se
    //! sáhne ⛔ JEN když se hodnota opravdu změnila. ⛔ Kdo to vrátí na
    //! `setValue`, vrátí i těch 5 500 zbytečných zápisů denně.
    //! ⚠️ Kritická pole jdou přes `_putIfOk`, což je totéž PLUS zpětné čtení.
    //! Cena: ~5 čtení navíc na cyklus (jen u polí, která se opravdu změnila).
    function _store200(d as Lang.Dictionary, now as Lang.Number) as Void {
        // ── 1) OVĚŘ ODPOVĚĎ V PAMĚTI ────────────────────────────────────────
        var glucose = _dFloat(d, "glucose");

        // ⚠️ Jednotka se NEPŘEPOČÍTÁVÁ. Server posílá hodnotu už v jednotce
        // uživatele; hodinky ji jen zobrazí i s popiskem. Tester s mg/dL
        // nesmí na zápěstí vidět mmol/L.
        var unitRaw = d["unit"];
        var unit = (unitRaw instanceof Lang.String)
            ? (unitRaw as Lang.String) : "mmol/L";

        var trendRaw = d["trend"];
        var trend = (trendRaw instanceof Lang.String)
            ? (trendRaw as Lang.String) : "unknown";

        // ⛔⛔ NEPLATNÉ STÁŘÍ SE NEUKLÁDÁ. Záporné („z budoucnosti") ani
        // dvoudenní `measured_ago_s` není údaj, je to rozbitá odpověď —
        // a `GlucoBiteInfo.snapshot()` z chybějícího stáří ⛔ NEUDĚLÁ „čerstvé".
        var measAgo = _dInt(d, "measured_ago_s");
        if (measAgo != null) {
            var ma = measAgo as Lang.Number;
            if (ma < 0 || ma > MEAS_AGO_MAX_S) { measAgo = null; }
        }

        var iob = _dFloat(d, "iob_u");
        var doseAgo = _dInt(d, "iob_measured_ago_s");
        var srvStale = _dBool(d, "stale");

        // ── 2) ZAPIŠ HODNOTY A OVĚŘ, ŽE DOSEDLY ─────────────────────────────
        // ⛔ Žádný brzký návrat: i když se jeden zápis nepovede, ostatní se
        // pokusí projít. Rozhodne až souhrn.
        var ok = true;
        if (!_putIfOk(K_GLUCOSE, glucose)) { ok = false; }
        if (!_putIfOk(K_UNIT, unit)) { ok = false; }
        if (!_putIfOk(K_TREND, trend)) { ok = false; }
        if (!_putIfOk(K_MEAS_AGO, measAgo)) { ok = false; }
        // ⭐ IOB je kritické STEJNĚ jako glykémie — je to číslo, podle kterého
        // se rozhoduje o dávce (viz sekce o `IOB_STALE_AFTER_S`).
        if (!_putIfOk(K_IOB, iob)) { ok = false; }
        if (!_putIfOk(K_IOB_AGO, doseAgo)) { ok = false; }
        if (!_putIfOk(K_SRV_STALE, srvStale)) { ok = false; }
        // ⭐ 1.29.0: chybějící `delta` (dnešní server) ⇒ klíč se smaže, ⛔ ne 0.
        if (!_putIfOk(K_DELTA, _dFloat(d, "delta"))) { ok = false; }
        // 💉 1.30.0: čas posledního bolusu (absolutní ⇒ stáří si UI počítá samo).
        var bAgo = _dInt(d, "last_bolus_ago_s");
        var bAt = null;
        if (bAgo != null && (bAgo as Lang.Number) >= 0) {
            bAt = ((now - (bAgo as Lang.Number)) / 60) * 60;
        }
        if (!_putIfOk(K_BOLUS_AT, bAt)) { ok = false; }

        // ── 3) TEPRVE TEĎ ČAS ───────────────────────────────────────────────
        if (!ok) {
            // ⛔ `cg_at` se NEPOSUNE ⇒ hodnoty dál stárnou a UI je ztlumí.
            // ⭐ A řekne se to nahlas: `cg_err` + razítko ⇒ na stránce „Chyby"
            // i v patičce 1/19 je vidět, že se poslední odpověď neuložila.
            // (Pojistka hlásí STAV, ⛔ ne ticho.)
            try {
                Application.Storage.setValue(K_ERR, ERR_STORE);
                Application.Storage.setValue(K_ERR_AT, now);
            } catch (e) {}
            return;
        }

        _putIf(K_STATE, "ok");
        // ⭐ `K_FETCHED` je zároveň „naposledy úspěšně staženo". Tím se stará
        // chyba stává HISTORIÍ, aniž by se musela mazat — a diagnostika ji
        // pak umí ukázat jako „pred 20 min" místo aktuálního stavu.
        // ⛔ `K_ERR` / `K_ERR_AT` se tu ZÁMĚRNĚ nemažou; rozhoduje razítko
        // (`GlucoBiteInfo._errCurrent`). Viz sekce „chyba je stav" tam.
        // ⭐⭐ A JE TO ZÁROVEŇ RAZÍTKO STÁŘÍ IOB — proto až tady, až jsou
        // hodnoty prokazatelně uložené.
        Application.Storage.setValue(K_FETCHED, now);

        // Token evidentně platí → příznak „znovu spárovat" je neaktuální.
        // Pojistka hlídá STAV („funguje to?"), ne jen příznak selhání.
        // ⭐ 1.17.0: s ním i razítko odmítnutí — ⛔ jedno bez druhého by
        // znamenalo, že se stav „čeká na nové spárování" nedá zhasnout.
        _del("needs_pairing");
        _del(PAIR_REJECT_KEY);

        // ── 4) Volitelná rozšíření ─────────────────────────────────────────
        // Server je zatím neposílá. Chybějící pole = blok se prostě nevykreslí,
        // ⛔ NIKDY se nedosazuje odhad. Vymyšlené TIR je horší než žádné.
        _putIf(K_LOW, _dFloat(d, "low_threshold"));
        _putIf(K_HIGH, _dFloat(d, "high_threshold"));

        var stats = d["stats"];
        if (stats instanceof Lang.Dictionary) {
            // ⚠️ Procenta se ZAOKROUHLUJÍ (`_dPct`), ne utínají. `toNumber()`
            // na Float utíná k nule, takže tři pásma vedle sebe systematicky
            // podstřelovala (88,9 → 88). Na desetiny to nikdo nečte, ale
            // součet trojice to posouvalo.
            _putIf(K_TIR, _dPct(stats, "tir"));
            _putIf(K_TAR, _dPct(stats, "tar"));
            _putIf(K_TBR, _dPct(stats, "tbr"));
            // ⭐ Kontrakt v1.9 (2026-08-27): „pod cílem" = `v < low_threshold`.
            // TOHLE patří do trojice sloupců, protože `below + tir + tar` je
            // rozdělení celku. ⛔ `tbr` (FIXNÍ práh 3,9) do ní NEPATŘÍ: u cíle
            // začínajícího pod 3,9 se s `tir` překrývá a součet vyleze nad
            // 100 % (reálně viděno „17 / 88 / 0" = 105 %). Ukazuje se zvlášť.
            // ⚠️ Starý server pole neposílá → `null` → sloupec napíše „?".
            _putIf(K_BELOW, _dPct(stats, "below"));
            _putIf(K_STATWIN, _dInt(stats, "window_h"));
            _putIf(K_AVG, _dFloat(stats, "avg"));
            _putIf(K_AVGWIN, _dInt(stats, "avg_window_h"));
            // ⭐ 2026-08-27: server `count` posílá od W20, widget ho do téhle
            // chvíle NEČETL a stránka 2/9 poctivě psala „nedostupne".
            _putIf(K_COUNT, _dInt(stats, "count"));
        } else {
            _clearStats();
        }

        var series = d["series"];
        if (series instanceof Lang.Dictionary) {
            _storeSeries(series);
        } else {
            _clearSeries();
        }
    }

    //! Řada pro sparkline. Formát `{start, step_s, values:[...]}` — schválně
    //! bez timestampu u každého bodu, přes BLE (400–800 B/s) na velikosti záleží.
    function _storeSeries(s as Lang.Dictionary) as Void {
        var vals = s["values"];
        if (!(vals instanceof Lang.Array) || vals.size() == 0) {
            _clearSeries();
            return;
        }
        // Ořež na strop — bereme NEJNOVĚJŠÍ konec řady.
        var start = _dInt(s, "start");
        var step = _dInt(s, "step_s");
        var out = vals;
        if (vals.size() > MAX_SERIES) {
            var drop = vals.size() - MAX_SERIES;
            out = [];
            for (var i = drop; i < vals.size(); i += 1) {
                out.add(vals[i]);
            }
            if (start != null && step != null) {
                start = start + drop * step;
            }
        }
        Application.Storage.setValue(K_SER_VAL, out);
        _put(K_SER_START, start);
        _put(K_SER_STEP, step);
    }

    //! ⚠️ W33: přes `_del`, tedy ⛔ jen když tam opravdu něco je.
    //! Server dnes `series` NEPOSÍLÁ vůbec, takže `_clearSeries` běželo
    //! **každý cyklus** a mazalo tři klíče, které byly už dávno prázdné —
    //! tři zbytečná sáhnutí do flash 288× denně.
    function _clearStats() as Void {
        _del(K_TIR);
        _del(K_TAR);
        _del(K_TBR);
        _del(K_BELOW);
        _del(K_STATWIN);
        _del(K_AVG);
        _del(K_AVGWIN);
        _del(K_COUNT);
    }

    function _clearSeries() as Void {
        _del(K_SER_VAL);
        _del(K_SER_START);
        _del(K_SER_STEP);
    }

    // ⭐ `reset()` (zahoď vše při odpárování) se 2026-09-08 přestěhovalo DOSLOVA
    // do `GlucoBiteInfoFg.resetCurrent()`: volá ho jen otevřený widget
    // (`GlucoBiteDiag.unpair`, `GlucoBitePairingFg._activate`), ⛔ nikdy pozadí,
    // a v 32 kB pozadí zabíralo ~320 B kódu. ⚠️ `_clearStats`/`_clearSeries`
    // odsud volá přes hranici modulu — jediný seznam statistických klíčů
    // zůstává TADY. Kdo přidá klíč do `_clearStats`, má hotovo i pro reset.


    // ═══ ⭐⭐⭐ 1.20.0 — RAZÍTKO, NA KTERÉ POPŘEDÍ NESAHÁ ══════════════════════
    //
    // 🪤 PAST, KTEROU NAŠEL MAJITEL (8. 9. 2026):
    //   *„pozor když takhle listuju, tak se to jakoby manuálně aktualizuje."*
    //
    // A měl pravdu. `K_FETCHED` (`cg_at`) zapisuje **popředí i pozadí** —
    // `GlucoBiteFetcher.onResponse` i `GlucoBiteBackground.onCurrentReceive`
    // volají tutéž `store()`. A otevřený widget stahuje sám v `onShow`.
    // ⇒ ⛔⛔ Řádek `Stazeno` na 5/19 tedy ⛔ NEUMÍ odpovědět na otázku, kvůli
    //   které se na něj člověk dívá — **ve chvíli pozorování je už přepsaný
    //   tím, že pozoruje.**
    //
    // ⭐ PRAVIDLO: **když měření nejde provést, aniž ho akt měření změní,
    //   není to měření.** ⇒ Pozadí potřebuje vlastní razítko.
    //
    // ⛔ `K_BG_FETCHED` smí zapsat **VÝHRADNĚ** `GlucoBiteBackground`.
    // ⛔ Kdo sem pustí popředí, vrátí přesně tu past, kterou to řeší.
    const K_BG_FETCHED = "cg_bg_at";

    //! ⭐ Zapiš, že `/current` dorazilo **z pozadí**. ⛔ Volá jen background.
    //! ⚠️ Platí i pro glykémii PŘILOŽENOU k odpovědi na dávku — z pohledu
    //! „funguje stahování bez toho, aby se uživatel díval?" je to totéž,
    //! a od W34 je to dokonce ta hlavní cesta (99 % případů).
    function noteBackgroundFetch(ts as Lang.Number) as Void {
        try {
            Application.Storage.setValue(K_BG_FETCHED, ts);
        } catch (e) {}
    }

    // ═══ ⭐⭐ MĚŘIDLA SPOTŘEBY — ZÁPIS ═══════════════════════════════════════

    //! ⭐ Právě se otevírá RÁDIOVÉ OKNO. Volat TĚSNĚ PŘED `makeWebRequest`.
    //!
    //! `upload = true` u dávky (`/batch`, `/data`), `false` u stahování
    //! (`/current`). ⛔ Párovací requesty se ZÁMĚRNĚ nepočítají: jsou vzácné,
    //! jednorázové a smíchaly by se s provozním číslem, které má jít porovnat
    //! den ke dni.
    //!
    //! ⚠️ Jeden zápis do flash na request. Vůči 20–60 zápisům, které cyklus
    //! udělá tak jako tak, je to šum — a bez něj se úspora nedá doložit.
    //! ⚠️ VOLÁ SE VÝHRADNĚ Z BACKGROUND CYKLU. Pro requesty vyvolané pohledem
    //! uživatele je `noteRadioUi()` — rozbor je u `K_RF_RX`.
    function noteRadio(upload as Lang.Boolean) as Void {
        _bumpKey(upload ? K_RF_TX : K_RF_RX);
    }

    //! ⭐ Rádiové okno otevřené NA POKYN UŽIVATELE (glance karta, otevřený
    //! widget). ⛔ Záměrně jiné počítadlo než `noteRadio(false)` — viz `K_RF_RX`.
    function noteRadioUi() as Void {
        _bumpKey(K_RF_RXUI);
    }

    //! ⭐⭐ Glykémie dorazila PŘILOŽENÁ k odpovědi na dávku (W34) → tenhle
    //! cyklus ⛔ vůbec neotevřel druhé rádiové okno.
    //!
    //! ⚠️ Zapisuje se AŽ po úspěšném `store()`, tedy jen když se přiložené tělo
    //! opravdu uložilo. Kdyby se zapsalo dřív, `_canDefer` by se opíralo
    //! o „server něco poslal", ⛔ ne o „glykémie je na hodinkách".
    function noteCurrentAttached(now as Lang.Number) as Void {
        try {
            Application.Storage.setValue(K_ATT_AT, now);
        } catch (e) {}
        _bumpKey(K_ATT_N);
    }

    //! Background cyklus se právě probudil.
    function noteWake() as Void {
        _bumpKey(K_BG_N);
    }

    //! ⭐ Timer se právě ÚSPĚŠNĚ zaregistroval (W36).
    //! ⛔ Volat AŽ PO návratu z `Background.registerForTemporalEvent()` —
    //! razítko má znamenat „povedlo se", ⛔ ne „zkusilo se".
    //!
    //! ⚠️ Zápis do flash na každou registraci je ZÁMĚR, ne nedopatření:
    //! po opravě W36 se registruje řádově jednou za instalaci/restart, takže
    //! je to pár zápisů za život. A kdyby se registrovalo pořád dokola (tedy
    //! kdyby oprava nefungovala), je právě tenhle rostoucí zápis to jediné,
    //! z čeho to jde na zápěstí poznat.
    function noteTimerRegistered(now as Lang.Number) as Void {
        try { Application.Storage.setValue(K_REG_AT, now); } catch (e) {}
    }

    //! ⭐ Cyklus ZÁMĚRNĚ neodeslal dávku (spořicí kadence). ⛔ Ne chyba.
    function noteSendSkipped() as Void {
        _bumpKey(K_SKIP_N);
    }

    //! ⭐ Stav baterie z background cyklu.
    //!
    //! ⛔ TOHLE JE JEDINÉ MÍSTO, KTERÉ RESETUJE OKNO MĚŘENÍ. Reset nastane,
    //! když (a) referenci ještě nemáme, nebo (b) baterie vyskočila nahoru
    //! o `BAT_CHARGE_STEP` a víc, což znamená NABÍJENÍ.
    //!
    //! ⭐ Proč zrovna nabíjení: je to jediný okamžik, který umí uživatel
    //! zopakovat na povel („nabij na 100 %, za 24 h se podívej"), takže dvě
    //! měření před opravou a po ní jsou srovnatelná. Kdyby se okno resetovalo
    //! po pevné době, každý pohled by ukazoval jiný, nesrovnatelný výřez.
    //!
    //! ⚠️ `pct` je procento (0–100). Volající si ho čte ze `System`
    //! — ⛔ záměrně tady, aby se `Toybox.System` nemusel tahat do modulu,
    //! který se nahrává i do 32 kB glance procesu.
    function noteBattery(pct as Lang.Number, now as Lang.Number) as Void {
        try {
            _putIf(K_BAT_NOW, pct);
            var ref = _int(K_BAT_V);
            if (ref == null) {
                resetMeters(pct, now);
                return;
            }
            var refN = ref as Lang.Number;
            if (pct >= refN + BAT_CHARGE_STEP) {
                resetMeters(pct, now);
            }
        } catch (e) {}
    }

    //! Začni měřit znovu od téhle chvíle. Volá se při nabíjení a z ruční akce
    //! na stránce „Baterie".
    function resetMeters(pct as Lang.Number, now as Lang.Number) as Void {
        try {
            Application.Storage.setValue(K_BAT_V, pct);
            Application.Storage.setValue(K_BAT_AT, now);
            // ⚠️ I `K_BAT_NOW` — při RUČNÍM resetu (stránka 12/12 hned po
            // instalaci) ještě žádný background cyklus neproběhl a bez tohohle
            // by stránka ukazovala „?" u baterie, kterou právě odečetla.
            _putIf(K_BAT_NOW, pct);
            Application.Storage.setValue(K_RF_TX, 0);
            Application.Storage.setValue(K_RF_RX, 0);
            Application.Storage.setValue(K_RF_RXUI, 0);
            Application.Storage.setValue(K_ATT_N, 0);
            Application.Storage.setValue(K_BG_N, 0);
            Application.Storage.setValue(K_SKIP_N, 0);
            // ⛔ `K_ATT_AT` se ZÁMĚRNĚ nemaže. Je to STAV („funguje přiložená
            // glykémie?"), podle kterého se řídí kadence odesílání
            // (`GlucoBiteBackground._canDefer`) — vynulovat ho při nabíjení by
            // znamenalo, že se widget po každém nabití na 20 minut vrátí ke
            // staré, pomalejší kadenci. Počítadlo `K_ATT_N` je od toho oddělené
            // právě proto, aby se dalo nulovat bez následků.
        } catch (e) {}
    }

    // ═══ MĚŘIDLA — ČTENÍ, ⛔ JEN TO, CO ČTE POZADÍ ═══════════════════════════
    // Čtení pro stránku „Baterie" (`radioTx`, `wakeCount`, `batteryNow`…) je
    // v `GlucoBiteInfo` — pozadí ho nepotřebuje a v 32 kB by jen zabíralo.

    //! ⭐ Kdy naposledy dávka přinesla glykémii. Čte `_canDefer` i stránka 12/12.
    function lastAttachedAt() as Lang.Number or Null { return _int(K_ATT_AT); }
    //! ⭐ Kdy naposledy proběhla registrace timeru, nebo `null` = od instalace
    //! téhle verze ⛔ NIKDY. Čte `GlucoBiteWidgetApp._timerNeedsRegister()`
    //! (jako záložní reference, dokud neproběhl první cyklus) i stránka 11/12.
    function lastTimerRegister() as Lang.Number or Null { return _int(K_REG_AT); }

    function _bumpKey(key as Lang.String) as Void {
        try {
            var v = Application.Storage.getValue(key);
            Application.Storage.setValue(key,
                (v instanceof Lang.Number) ? (v as Lang.Number) + 1 : 1);
        } catch (e) {}
    }

    //! ⭐ Sekundy z hodnoty, která může být `Time.Duration`, `Time.Moment`,
    //! holé číslo, nebo `null`. Vrací `null`, když se přečíst ⛔ nedá.
    //!
    //! ═══ PROČ TOHLE EXISTUJE (W36, 2026-08-31) ═══
    //! Čte se tím návratová hodnota `Background.getTemporalEventRegisteredTime()`
    //! — dokumentace slibuje `Duration | Moment | null`. ⛔ Jenže widget se
    //! v tomhle prostředí nedá přeložit ani odladit v simulátoru, takže
    //! „dokumentace to slibuje" **není důkaz** — a `.value()` na holém čísle
    //! vyhodí výjimku. Přesně na tomhle se ve W30 zahodilo 103 tréninků
    //! (viz `GlucoBiteActivities._readSeconds`, odkud je tenhle vzor převzatý).
    //!
    //! ⛔ NEPOUŽÍVAT `has :value` — `has` na neexistující člen vrací TIŠE
    //! `false` a tenhle projekt na tom spálil měsíc dat s respirací.
    //! ⚠️ Rozlišit interval od okamžiku netřeba: interval je 300, unixové
    //! razítko jsou miliardy. Volající porovnává s očekávanou hodnotou.
    //! ⚠️ Cast `as Lang.…` i po `instanceof` — typový kontrolor SDK si
    //! netypovaný parametr po testu ⛔ NEMUSÍ zúžit (ověřená past projektu).
    function secondsOf(value) as Lang.Number or Null {
        if (value == null) { return null; }
        if (value instanceof Lang.Number) { return value as Lang.Number; }
        if (value instanceof Lang.Float) {
            return (value as Lang.Float).toNumber();
        }
        var inner = null;
        try {
            inner = value.value();
        } catch (e) {
            return null;
        }
        if (inner instanceof Lang.Number) { return inner as Lang.Number; }
        if (inner instanceof Lang.Float) {
            return (inner as Lang.Float).toNumber();
        }
        return null;
    }

    // ── Vnitřní pomůcky ──────────────────────────────────────────────────────
    // Všechno ze Storage může chybět (čerstvá instalace, nespárováno) i mít
    // jiný typ, než čekáme (starší verze widgetu). Proto všude typová kontrola.

    function _put(key as Lang.String, value) as Void {
        if (value == null) {
            Application.Storage.deleteValue(key);
        } else {
            Application.Storage.setValue(key, value);
        }
    }

    // ═══ ⭐⭐ ZÁPIS JEN PŘI ZMĚNĚ (W33, 2026-08-28) ══════════════════════════
    //
    // 🔴 CO SE TÍM OPRAVUJE. `_store200` běželo každých 5 minut a zapisovalo
    // do flash VŠECHNA pole odpovědi — včetně těch, které se ⛔ nemění nikdy
    // (`unit`, `trend` často, `low_threshold`, `high_threshold`) nebo skoro
    // nikdy (`stats.*`, okna, počet měření). Naměřeno čtením kódu: **~24
    // zápisů na cyklus, z toho typicky 5 nese novou informaci.**
    // 288 cyklů denně × 19 zbytečných zápisů ≈ **5 500 zápisů do flash za den**,
    // které nikomu nic neřeknou.
    //
    // ⚠️ Zápis do `Application.Storage` NENÍ zadarmo — je to serializace
    // a zápis do flash, tedy energie i opotřebení. Čtení je řádově levnější,
    // takže „přečti a porovnej" je výhodný obchod i v nejhorším případě
    // (hodnota se opravdu změnila → zaplatíme jedno čtení navíc).
    //
    // ⛔ CHOVÁNÍ SE TÍM NEMĚNÍ ANI O PÍSMENO. Uložená hodnota je po volání
    // vždycky ta, která se předala — jen se do flash nesahá, když už tam
    // přesně ta hodnota je.

    //! Ulož, ⛔ jen když je to jiné než to, co tam už leží.
    //! `null` = smaž (⛔ taky jen když tam něco je).
    function _putIf(key as Lang.String, value) as Void {
        var old = null;
        try { old = Application.Storage.getValue(key); } catch (e) {}
        if (value == null) {
            if (old != null) {
                try { Application.Storage.deleteValue(key); } catch (e) {}
            }
            return;
        }
        if (_same(old, value)) { return; }
        try { Application.Storage.setValue(key, value); } catch (e) {}
    }

    // ═══ 🔴⭐⭐ ZÁPIS, KTERÝ SE OVĚŘÍ (bod B, 1.17.0, 2026-09-07) ════════════
    //
    // 🔴 `_putIf` výš chyby zápisu ⛔ POLYKÁ (`catch (e) {}`) — a to je pro
    // nekritická pole správně (nemá cenu kvůli `stats.tir` shazovat cyklus).
    // ⛔ Jenže u glykémie, jednotky, stáří a IOB to znamenalo, že se ⛔ nedalo
    // poznat, jestli hodnota opravdu dosedla — a `cg_at` se zapsalo tak jako tak.
    //
    // ⭐ `_putIfOk` je totéž PLUS odpověď na otázku *„leží tam po návratu
    // opravdu ta hodnota, kterou jsem chtěl?"*. Podle ní se rozhoduje, jestli
    // se smí posunout čas.
    //
    // ⚠️ POČÍTÁ SE I „NEBYLO TŘEBA ZAPISOVAT" JAKO ÚSPĚCH. Když tam ta hodnota
    // už je, je stav po volání přesně ten požadovaný — a to je celá otázka.
    // ⚠️ Zpětné ČTENÍ je řádově levnější než zápis a děje se ⛔ jen u polí,
    // která se opravdu změnila (typicky 3–5 z osmi za cyklus).
    // ⛔ NENAHRAZUJE odolnost proti výpadku napájení UPROSTŘED zápisu — tu
    // Garmin negarantuje a ⛔ ověřit se nedá. Chrání proti selhání zápisu,
    // které API ohlásí (zaplněná flash, limit 32 kB na hodnotu).
    //
    //! Ulož a ⭐ ověř. `null` = smaž (a ověř, že je smazáno).
    //! Vrací `true`, když je po návratu ve `Storage` právě `value`.
    function _putIfOk(key as Lang.String, value) as Lang.Boolean {
        var old = null;
        try { old = Application.Storage.getValue(key); } catch (e) { return false; }

        if (value == null) {
            if (old == null) { return true; }
            try { Application.Storage.deleteValue(key); } catch (e) { return false; }
            var afterDel = null;
            try {
                afterDel = Application.Storage.getValue(key);
            } catch (e) { return false; }
            return afterDel == null;
        }

        if (_same(old, value)) { return true; }
        try { Application.Storage.setValue(key, value); } catch (e) { return false; }
        var after = null;
        try { after = Application.Storage.getValue(key); } catch (e) { return false; }
        // ⚠️ `_same` je vědomě KONZERVATIVNÍ (co si není jistá, prohlásí za
        // různé). Tady to hraje na správnou stranu: nejhorší následek je,
        // že se čas neposune u zápisu, který ve skutečnosti prošel — tedy
        // hodnota se bude tvářit STARŠÍ, ⛔ ne čerstvější.
        return _same(after, value);
    }

    //! Smaž, ⛔ jen když tam něco je.
    function _del(key as Lang.String) as Void {
        var old = null;
        try { old = Application.Storage.getValue(key); } catch (e) {}
        if (old == null) { return; }
        try { Application.Storage.deleteValue(key); } catch (e) {}
    }

    //! Jsou to tytéž hodnoty? ⚠️ Vědomě KONZERVATIVNÍ: co si nejsme jistí,
    //! prohlásíme za různé a zapíšeme. Nejhorší následek je jeden zápis navíc,
    //! kdežto falešné „je to stejné" by znamenalo NEULOŽENOU glykémii.
    //! ⛔ Nikdy sem nepřidávat porovnávání polí a slovníků — `series` se proto
    //! ukládá pořád napřímo.
    //! ⚠️ Všude `as Lang.…` i po `instanceof`: typový kontrolor SDK si
    //! netypovaný parametr po testu ⛔ NEMUSÍ zúžit (v projektu ověřená past).
    function _same(a, b) as Lang.Boolean {
        if (a == null || b == null) { return false; }
        if (a instanceof Lang.String && b instanceof Lang.String) {
            return (a as Lang.String).equals(b as Lang.String);
        }
        if (a instanceof Lang.Number && b instanceof Lang.Number) {
            return (a as Lang.Number) == (b as Lang.Number);
        }
        if (a instanceof Lang.Float && b instanceof Lang.Float) {
            return (a as Lang.Float) == (b as Lang.Float);
        }
        return false;
    }

    function _int(key as Lang.String) as Lang.Number or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.Number) { return v; }
        if (v instanceof Lang.Float) { return v.toNumber(); }
        return null;
    }

    function _dFloat(d as Lang.Dictionary, key as Lang.String) as Lang.Float or Null {
        if (!d.hasKey(key)) { return null; }
        return _toFloat(d[key]);
    }

    function _dInt(d as Lang.Dictionary, key as Lang.String) as Lang.Number or Null {
        if (!d.hasKey(key)) { return null; }
        var v = d[key];
        if (v instanceof Lang.Number) { return v; }
        if (v instanceof Lang.Float) { return v.toNumber(); }
        if (v instanceof Lang.Double) { return v.toNumber(); }
        return null;
    }

    //! ⭐ Boolean z odpovědi jako `1` / `0` / `null` (1.17.0).
    //!
    //! ⚠️ ZÁMĚRNĚ jako Number, ⛔ ne jako Boolean: `_same()` (a tedy `_putIf`
    //! i `_putIfOk`) umí porovnat String, Number a Float — Boolean by musel
    //! přibýt jako čtvrtá větev do funkce, která je schválně minimální.
    //! ⚠️ JSON může poslat i `0`/`1` místo `false`/`true`, proto obě větve.
    //! ⛔ Cokoli jiného = `null` = „server to neposlal", ⛔ ne „false".
    //! ⚠️ Boolean se pozná POROVNÁNÍM (`v == true`), ⛔ ne `instanceof
    //! Lang.Boolean`. Je to vzor, který se v tomhle projektu ověřeně přeloží
    //! a používá se všude jinde (`flag()` v `GlucoBiteDiag`, `hide`/`fresh`
    //! v glance). ⛔ Číslo se testuje PRVNÍ, ať se `1` nikdy nezkouší proti
    //! `true`.
    function _dBool(d as Lang.Dictionary, key as Lang.String) as Lang.Number or Null {
        if (!d.hasKey(key)) { return null; }
        var v = d[key];
        if (v == null) { return null; }
        if (v instanceof Lang.Number) {
            return ((v as Lang.Number) != 0) ? 1 : 0;
        }
        if (v == true) { return 1; }
        if (v == false) { return 0; }
        return null;
    }

    //! Procento z odpovědi → celé číslo ZAOKROUHLENÍM, ne ořezem.
    //!
    //! ⚠️ `toNumber()` na Float utíná směrem k nule (88,9 → 88). U tří pásem
    //! vedle sebe se ta ztráta sčítá a trojice pak systematicky podstřeluje.
    //! Procenta jsou vždy ≥ 0, takže „+0,5 a utnout" je zaokrouhlení — a
    //! `Toybox.Math` se kvůli tomu do `(:background)` modulu tahat nemusí.
    //!
    //! ⚠️ I po zaokrouhlení může trojice dát 99 nebo 101 (tři čísla po půlce
    //! se nikdy nesejdou přesně) — to je zaokrouhlení, ne chyba definice.
    //! Systematických „105 %" se tím netýká; ty způsobovala pásma z různých
    //! prahů, viz `K_BELOW`.
    function _dPct(d as Lang.Dictionary, key as Lang.String) as Lang.Number or Null {
        var v = _dFloat(d, key);
        if (v == null) { return null; }
        if (v <= 0.0) { return 0; }
        return (v + 0.5).toNumber();
    }

    //! JSON dává čísla jako Number, Float i Double podle zápisu — sjednotit.
    function _toFloat(v) as Lang.Float or Null {
        if (v instanceof Lang.Float) { return v; }
        if (v instanceof Lang.Number) { return v.toFloat(); }
        if (v instanceof Lang.Double) { return v.toFloat(); }
        return null;
    }
}
