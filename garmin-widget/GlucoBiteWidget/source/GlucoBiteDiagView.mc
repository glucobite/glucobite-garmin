import Toybox.Application;
// ⚠️ Kvůli jedinému volání `Background.getTemporalEventRegisteredTime()`
// na stránce „Zarizeni" (W36). Diagnostika se ⛔ ZÁMĚRNĚ ptá systému sama
// a nevěří tomu, co si o registraci myslí aplikace — jinak by ukazovala
// vlastní přesvědčení místo skutečnosti.
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

//! DIAGNOSTICKÉ STRÁNKY — „funguje to?" napsané lidsky.
//!
//! ═══ CO SE ZMĚNILO 27. 8. 2026 ═══
//! Dřív to byla samostatná `WatchUi.View`, kterou si hlavní obrazovka
//! `pushView`ovala. Od přechodu na PĚT STRÁNEK v jedné obrazovce
//! (`GlucoBiteWidgetView`) je z toho **modul s vykreslovacími funkcemi**:
//! stránkování, ovládání i patičku řeší jedna view a jeden delegát.
//!
//! PROČ: dvě views znamenaly dvě různá ovládání a číslování „1/2" uvnitř
//! „1/2" zvenčí. Na hodinkách ovládaných TLAČÍTKY (fēnix 8) je jedna
//! jednoduchá smyčka stránek nesrovnatelně srozumitelnější.
//!
//! ═══ 🟡 ROZDĚLENÍ NA VÍC STRÁNEK (2026-08-27) ═══
//! Tři stránky se nevešly a widget zbytek jen SCHOVAL pod „+3 dalsi" /
//! „+2 dalsi". Majitel: *„já mám data rád, nevadí mi ani 5 obrazovek"* —
//! a pak: *„to by chtělo je vidět taky"*. Obsah se proto rozdělil LOGICKY
//! (ne mechanicky napůl) na tolik stránek, aby se `+N dalsi` NEOBJEVILO NIKDE.
//!
//! ═══ 🟡 DRUHÉ ROZDĚLENÍ: 9 → 11 STRÁNEK (W30, 2026-08-28) ═══
//! Majitel nahlásil `+ 2 dalsi` na stránce „Denni data" — po W27 tam přibyly
//! „Vzdalenost" a „Akt. minuty" a sedm metrik se přestalo vejít. Stejná vada
//! jako ve W23, stejné řešení: **rozdělit, ⛔ nezmenšovat a ⛔ nerolovat.**
//! Zároveň se rozdělily aktivity — stav zvlášť, ztráty zvlášť.
//!
//! ═══ 🔴🟡 TŘETÍ ROZDĚLENÍ: 12 → 19 STRÁNEK (W37, 2026-08-31) ═══
//! Z reálného Venu Sq 2 přišly fotky se `+ 2 dalsi` na „Zarizeni" a
//! `+ 3 dalsi` na „Spotreba". Majitel: *„je tam pár chyb — asi musíme
//! 12 obrazovek ještě rozšířit"*.
//!
//! ⭐⭐ TEPRVE TEĎ ZNÁME SKUTEČNÝ ROZPOČET — a byl to omyl o třetinu.
//! Do W37 se v komentářích psalo „~9 řádků". Z fotek se dá dopočítat přesně:
//! „Zarizeni" má 7 řádků, vykreslilo 5 a zbyly 2 → `drawRows` mělo
//! `capacity = 6` (jeden slot si bere hláška o zbytku, viz `drawRows`).
//! Stejně vychází „Spotreba" (8 řádků → 5 + „3 dalsi"). ⭐ **Reálný rozpočet
//! na Venu Sq 2 je ŠEST řádků `FONT_XTINY`, ⛔ ne devět.** Stránka se stavem
//! nahoře (velký nadpis + linka, dnes „Spojeni") má o slot míň, tedy PĚT.
//!
//! ⚠️⚠️ **PRAVIDLO PRO NOVÉ ŘÁDKY: nejvýš PĚT řádků na stránku**, a to včetně
//! legendy dole a včetně řádků, které se kreslí jen někdy. Šestý slot je
//! ZÁMĚRNĚ rezerva na kulatý fēnix 8: tam je řádek u okraje užší
//! (`GlucoBiteDrawFg.inset`) a dlouhá hodnota se rozloží na DVA řádky tam, kde
//! se na hranatém vejde na jeden. ⛔ Kdo počítá s šesti, staví na hraně.
//!
//! ⭐ ROZPOČET SE UŽ NEODHADUJE — MĚŘÍ SE. `rowCapacity()` ho spočítá z `dc`
//! a stránka „Zdravi" ho ukazuje na zápěstí (řádek „Vejde se"). Tamtéž se
//! objeví, KDYBY se někde `+N dalsi` přesto objevilo (viz `_noteOverflow`).
//!
//! Stránky, které tenhle modul kreslí (číslování drží `GlucoBiteWidgetView`):
//!    4/19 **Spojeni**      — ⭐ stav + s jakým účtem (`drawStatus`)
//!    5/19 **Naposledy**    — kdy naposledy odešlo / běžela služba / stáhlo se
//!    6/19 **Prenos**       — fronta, velikost dávky, režim (`drawTransfer`)
//!    7/19 **Ztraty**       — ⭐ počítadla ztrát OD INSTALACE (`drawLosses`)
//!    8/19 **Chyby**        — co neplatí TEĎ (`drawErrors`)
//!    9/19 **Chyby drive**  — vyřešené chyby, šedě a s časem (`drawPastErrors`)
//!   10/19 **Senzory**      — metriky ze `SensorHistory` (historie vzorků)
//!   11/19 **Denni data**   — pohyb: kroky, kalorie, patra, vzdálenost
//!   12/19 **Denni data 2** — fyziologie: aktivní minuty, dech, klidový tep
//!   13/19 **Aktivity**     — ⭐ stav sběru + co dělal poslední sken historie
//!   14/19 **Aktivity 2**   — ⭐ proč se aktivita zahodila (chybějící pole)
//!   15/19 **Aktivity 3**   — ⭐ sport, vzdálenost, fronta (`drawActivityQueue`)
//!   16/19 **Zarizeni**     — verze widgetu, model, displej, Connect IQ
//!   17/19 **Zdravi**       — ⭐⭐ funguje glance, timer sběru (W36) a
//!                            ⭐ vejde se všechno na stránky (W37)
//!   18/19 **Spotreba**     — ⭐⭐ baterie, doba měření, probuzení (W33)
//!   19/19 **Radio**        — ⭐⭐ rozpad rádiových oken (W35)
//!
//! ⛔ ŽÁDNÝ NOVÝ ZPŮSOB OVLÁDÁNÍ. Přidaly se jen stránky do TÉŽE smyčky
//! (`onNextPage` / `onPreviousPage` / `onSelect`), která funguje na dotyku
//! i na tlačítkách. Rolování uvnitř stránky ani druhá osa by na fēnixu 8
//! (bez dotyku) znamenaly další, jinak ovládanou obrazovku.
//!
//! ═══ ⭐⭐ BARVY: STAV SMÍ BÝT ČERVENÝ, HISTORIE ⛔ NIKDY (W37) ═══
//! Na „Aktivity 2" svítilo červeně `Trvani mi. 313 (33s)` — počítadlo od
//! instalace, které roste kvůli JEDINÉ 33sekundové položce v historii hodinek.
//! Validace ji odmítá správně (server by ji odmítl taky) a udělat se s tím
//! ⛔ nedá nic. Červená u něčeho normálního a neopravitelného je falešný
//! poplach — a ten uživatele za pár dní naučí ignorovat i tu pravdivou.
//!
//! ⚠️ PRAVIDLO, které platí na VŠECH stránkách tohohle modulu:
//!   * 🔴 `C_LOW` (červená)   = STAV, který platí TEĎ a něco s ním jde udělat
//!                              (nebo právě teď bere data).
//!   * 🟠 `C_HIGH` (oranžová) = STAV, který stojí za pozornost, ale není akční.
//!   * ⚪ `C_MUTED` (šedá)    = HISTORIE — všechna počítadla „od instalace".
//!                              ⛔ Nikdy červená ani oranžová. Závažnost se
//!                              pozná z toho, jestli číslo **roste**, ⛔ ne
//!                              z barvy; proto je pod nimi legenda.
//!
//! ⭐ POJISTKY HLÍDAJÍ STAV, NE PŘÍZNAK SELHÁNÍ.
//! Ptáme se „kdy naposledy něco dorazilo?", ne „přišla chyba?". Metrika, která
//! se nikdy nesbírala, žádnou chybu nevyvolá — a přesně tohle 25. 8. 2026
//! nikdo nepoznal u respirace.
//!
//! ⛔ Když token neplatí, MUSÍ tu být vidět, CO S TÍM — ne chybový kód.
//! ⛔ Na těchhle stránkách se NIKDY neukazuje glykémie (ani stará, ani nová).
//!    Jsou o technickém stavu; číslo patří na stránku 1, a ta se bez spárování
//!    vůbec nevykreslí.
module GlucoBiteDiag {

    //! Za jak dlouho po posledním úspěšném odeslání to přestaneme považovat
    //! za „připojeno". Background jede po 5 minutách, 16 dá prostor jednomu
    //! zmeškanému cyklu.
    const CONNECTED_WITHIN_S = 16 * 60;

    //! ⭐ Jak dlouho se ukazuje UŽ VYŘEŠENÁ chyba (šedě, s časem „pred 20 min").
    //!
    //! ⚠️ NENÍ to nula ani nekonečno. Nula by zahodila informaci „před chvílí
    //! to zlobilo", která vysvětlí chybějící kus dat v grafu. Nekonečno by
    //! po půl roce provozu ukazovalo chybu z loňska a na stránce by ⛔ ubíralo
    //! místo tomu, co platí teď. Šest hodin pokryje noc i pracovní den.
    const PAST_ERROR_TTL_S = 6 * 60 * 60;

    //! ⚠️ MUSÍ SEDĚT s `version` v `manifest.xml`. Connect IQ verzi aplikace
    //! za běhu nevystavuje, takže je to jediné místo, kde ji hodinky znají —
    //! a zároveň jediné, které se dá zapomenout přepsat. Když si tester stěžuje
    //! na chování staré verze, tohle číslo je první, co se ho zeptáme.
    //! ⚠️ 1.2.0 = `/current` každý cyklus + 9 stránek + oprava sondy dechu
    //! (2026-08-27). Bez bumpu by tester nepoznal, jestli má build s opravou.
    //! ⚠️ 1.3.0 = ⭐ „Odparovat" odvolá token i na SERVERU (`/unpair`, W21,
    //! 2026-08-27). Bez bumpu by na hodinkách nešlo poznat, jestli tenhle build
    //! odpárování jen předstírá (starší verze token na serveru nechávaly žít
    //! 365 dní) — a to je přesně otázka, kterou bude testování řešit.
    //! ⚠️ 1.4.0 = ⭐⭐ oprava GLANCE (W22, 2026-08-27). Ve 1.2.0/1.3.0 karta
    //! v seznamu glancí ukazovala jen jméno aplikace. ⚠️ Tohle číslo je jediný
    //! způsob, jak na zápěstí poznat, jestli je nasazený build s opravou —
    //! spolu s novým řádkem `Glance` o pár desítek řádků níž.
    //! ⚠️ 1.5.0 = ⭐ stránka „Statistiky" ukazuje ROZDĚLENÍ CELKU (W23,
    //! 2026-08-27). Do 1.4.0 stály vedle sebe „nizko / v cili / vysoko",
    //! kde „nizko" mělo fixní práh 3,9 a „v cili" práh uživatele — u cíle
    //! začínajícího pod 3,9 se pásma překrývala a součet dal 105 %.
    //! Nově „pod cilem / v cili / nad cilem" (vždy 100 %) + samostatný řádek
    //! „Pod 3,9 (hypo)". ⚠️ Vyžaduje server s polem `stats.below` (kontrakt
    //! v1.9); na starším serveru napíše levý sloupec „?".
    //! ⚠️ 1.6.0 = `minApiLevel` 3.2.0 → **5.0.0** + ⭐ dvě nové denní metriky
    //! (`distance`, `active_minutes`) + ⭐ sběr aktivit po JEDNOTLIVÝCH POLÍCH
    //! (W27, 2026-08-27). Na stránce metrik proto nově přibyly dva řádky —
    //! **„Vzdalenost" a „Akt. minuty"**. ⚠️ Tohle je jediný způsob, jak na
    //! zápěstí poznat, jestli je nasazený build s W27: když ty dva řádky
    //! nevidíš, běží ještě 1.5.0.
    //! ⚠️ Server pro obě metriky sloupce MÁ od migrace 0078 (W26) —
    //! do W27 zůstávaly NULL, protože je hodinky neposílaly.
    //! ⚠️ 1.7.0 = 🔴 ⭐ **vyřešené chyby konečně mizí** (W29, 2026-08-27).
    //! Do 1.6.0 se `last_error` mazalo jen úspěšnou dávkou, takže chyba
    //! „Neni BLE spojeni" na stránce „Chyby" trčela i hodiny po tom, co se spojení
    //! obnovilo. ⚠️ Jak poznat na zápěstí, že běží build s opravou: vyřešená
    //! chyba je nově **šedá a začíná „Drive"** („Drive odesilani — pred
    //! 20 min: …"). Když vidíš tutéž chybu oranžovou a bez času, běží 1.6.0.
    //! ⚠️ 1.8.0 = 🔴⭐⭐ **AKTIVITY SE PŘESTALY ZAHAZOVAT** (W30, 2026-08-28)
    //! + 9 stránek → **11**. Na zápěstí se build s opravou pozná třemi věcmi:
    //!   1. v hlavičce stránky je „x/11", ⛔ ne „x/9",
    //!   2. stránka „Aktivity" má nové řádky **Prohledano / Za kurzorem /
    //!      Prijato**,
    //!   3. přibyly stránky „Denni data 2" a „Aktivity 2" — a `+ N dalsi`
    //!      ⛔ nesmí být vidět NIKDE.
    //! ⚠️ 1.9.1 = ⭐ glance umí říct **„nacitam..."** (W32, 2026-08-28).
    //! Na zápěstí se build pozná takhle: přejeď na glance kartu ve chvíli, kdy
    //! jsou data starší než 2 min — v LEVÉM rohu spodního řádku bude místo
    //! `mmol/L` modré **`nacitam...`**, a při dalším zobrazení karty už tam
    //! bude zase jednotka a vedle ní ⭐ čerstvější hodnota. ⛔ Když levý roh
    //! nikdy nezmodrá, běží 1.9.0 (nebo je `GlucoBiteGlanceNet.ENABLED` na
    //! `false`).
    //! ⚠️ 1.10.0 = ⭐⭐ **ÚSPORA BATERIE + stránka „Spotreba"** (W33,
    //! 2026-08-28). Na zápěstí se build pozná třemi věcmi:
    //!   1. v hlavičce stránky je „x/12", ⛔ ne „x/11",
    //!   2. přibyla poslední stránka **„Spotreba"** s řádky `Baterie`,
    //!      `Radio celkem`, `- odeslano`, `- stazeno`, `Probuzeni`,
    //!   3. ⭐ `- odeslano` je po pár hodinách zhruba **poloviční** proti
    //!      `- stazeno` (spořicí kadence dávky). Když jsou obě stejné, běží
    //!      ještě 1.9.1.
    //! ⚠️ ⛔ POZOR NA ČTENÍ POČÍTADEL AKTIVIT: od 1.10.0 se historie prohledává
    //! jednou za půl hodiny, ⛔ ne každých pět minut. `act_skip_n` a spol.
    //! proto rostou **6× pomaleji** — ⛔ není to oprava zahazování, je to jiná
    //! kadence měření. Sledovat jde dál to, jestli číslo ROSTE.
    //! ⚠️ 1.11.0 = ⭐⭐ **měřidla spotřeby konečně měří to, co chceme řídit**
    //! (W35, 2026-08-31). Na zápěstí se build pozná na stránce „Spotreba":
    //!   1. přibyl řádek **`Prilozeno`** (⭐ kolikrát přišla glykémie rovnou
    //!      s dávkou = kolik rádiových oken se ušetřilo) — má být ≈ `odeslano`,
    //!   2. `- stazeno` spadne k **nule** (dřív ~6/h): odkládání dávky se
    //!      vypíná, když glykémii přiveze dávka sama,
    //!   3. `Probuzeni` už nemá „uspor N" (nebo má ~0),
    //!   4. stažení z glance mají vlastní řádek `- z glance`.
    //! ⚠️ Kdyby `Prilozeno` zůstalo na NULE, neposílá server klíč `current`
    //! v odpovědi na `/batch` — pak se widget sám vrátí ke kadenci z 1.10.0
    //! a `- stazeno` zůstane vysoko. ⛔ To je fail-safe, ne závada widgetu.
    //! ⚠️ 1.12.0 = ⭐⭐ **timer sběru se přestal přeplánovávat při každém pohledu
    //! na glance kartu** (W36, 2026-08-31). Na zápěstí se build pozná takhle:
    //!   1. na stránce „Zarizeni" (11/12) je nový řádek **`Timer`**,
    //!   2. ⭐ ZKOUŠKA, jestli oprava zabrala: zapamatuj si druhou půlku
    //!      hodnoty (`5 min, 3 h` — nebo rovnou `5 min, nesahano`), přejdi na
    //!      ciferník, přejeď na glance kartu a vrať se sem. **Musí zůstat, kde
    //!      bylo.** Když se pokaždé vrátí na `ted`, timer se pořád
    //!      přeplánovává a oprava ⛔ nezabrala.
    //!   3. první půlka má být `5 min`; `NEPLANOVAN` je 🔴 porucha sběru dat.
    //! ⚠️ 1.13.0 = 🔴⭐⭐ **`+ N dalsi` zmizelo úplně: 12 → 19 STRÁNEK**
    //! + ⭐ kumulativní počítadla přestala strašit červeně (W37, 2026-08-31).
    //! Na zápěstí se build pozná čtyřmi věcmi:
    //!   1. v hlavičce je „x/19", ⛔ ne „x/12",
    //!   2. ⛔ `+ N dalsi` ⛔ NENÍ VIDĚT NIKDE (a kdyby přesto bylo, je nově
    //!      ČERVENÉ a začíná vykřičníkem — nedá se přehlédnout),
    //!   3. na nové stránce **„Zdravi"** je řádek `Vejde se` = ⭐ „ano, 6 radku"
    //!      (skutečný, změřený rozpočet tohohle displeje). Kdyby se někde
    //!      něco oříznulo, stojí tu místo toho `NE! str.N chybi M` —
    //!      ⭐ **tohle je ta pojistka: stačí projít stránky jednou a vrátit se
    //!      sem, ⛔ nemusí se hlídat každá stránka zvlášť.**
    //!   4. `Trvani mimo` na „Aktivity 2" je ŠEDÉ, ⛔ ne červené.
    //! ⚠️ Řádky se přestěhovaly, ⛔ nezmizely: `Timer` a `Glance` jsou na
    //! „Zdravi" (17/19), rozpad rádia na „Radio" (19/19), vyřešené chyby
    //! („Drive odesilani") na „Chyby drive" (9/19).
    //!
    //! ⭐ 1.14.0 (W38, 2026-09-02) — jen diagnostika aktivit. Na zápěstí se
    //! pozná třemi věcmi (⛔ všechny na stránkách 13/19 a 14/19):
    //!   1. `Prohledano` má za číslem `, N hotovo` (kolik položek historie
    //!      server podle kurzoru UŽ MÁ) — do 1.13.0 tahle větev mlčela,
    //!   2. `Videno` se jmenuje **`Zarazeno`** (číslo znamená „zařazeno do
    //!      fronty", ⛔ ne „viděno v historii" — popisek sváděl ke špatnému
    //!      závěru),
    //!   3. `Bez casu` má závorku `(ted N)` = stav POSLEDNÍHO skenu vedle
    //!      počítadla od instalace.
    //!
    //! ⭐ 1.15.0 (W39, 2026-09-03) — ROZVRŽENÍ PRO KULATÝ DISPLEJ (fēnix 8).
    //! ⛔ Na hranatém Venu Sq 2 se nemění ani pixel — ověřuje se to tak, že
    //! stránka 16/19 „Zarizeni" ukazuje `Displej: … hranaty` a rozvržení
    //! vypadá stejně jako v 1.14.0. Na kulatém displeji se obsah posunul od
    //! krajů (jinak by patička s nápovědou k tlačítku START zmizela úplně) —
    //! rozbor v hlavičce `GlucoBiteDrawFg.topY`.
    //!
    //! ⭐ 1.16.0 (W40, 2026-09-03) — dokončení kulatého displeje. Na hranatém
    //! Venu Sq 2 se pozná ⛔ jediným novým řádkem `Ovladani` na téhle stránce.
    //!
    //! ⭐⭐ 1.17.0 (W41, 2026-09-07) — bezpečnostní balík z rozboru 7. 9.
    //! Na zápěstí se build pozná ⭐ **pěti** věcmi:
    //!   1. stránka 1/19: ⭐ desetinná čárka už ⛔ nevypadá jako šipka dolů
    //!      (`5,1 →` místo `5▼1 →`) — nejvíc vidět je to na velkém čísle,
    //!   2. stránky 10–12: legenda pod senzory je ⭐ **celá** (`cas = potvrzeno`,
    //!      ⛔ ne `:as = potvrzeno serverem` uříznuté z obou stran),
    //!   3. stránka 17/19 „Zdravi": řádek `Vejde se` ⭐ nově hlídá i ŠÍŘKU —
    //!      hodnota `NE! str.N sirka` je nový stav, který do 1.16.0 ⛔ neuměl
    //!      vzniknout (pojistka měřila jen výšku a přitom hlásila „ano"),
    //!   4. 🔴 **IOB má stáří**: po výpadku spojení delším než 15 min se
    //!      `IOB … j` obarví oranžově a připíše se stáří, nad hodinu se číslo
    //!      ⛔ NEUKÁŽE VŮBEC (`IOB neaktualni 2 h`). ⛔ Do 1.16.0 svítila
    //!      i tři hodiny stará nula bíle.
    //!   5. tahle stránka ukazuje `1.17.0`.
    //! ⚠️ Body 4 a 5 jdou ověřit hned; body 1–3 ⭐ jen fotkou; ⛔ zbytek
    //! balíku (odmítnutý token, generace spárování, izolace senzorů) se na
    //! zdravém widgetu ⛔ NEPROJEVÍ NIJAK — to je záměr.
    //!
    //! ⚠️⚠️ **LITERÁL VERZE TU UŽ NENÍ** (1.17.0). Je v
    //! `GlucoBiteCurrent.WIDGET_VERSION`, protože ho od téhle verze potřebuje
    //! i background service (posílá ho v `POST /garmin-ciq/batch`) a ta
    //! ⛔ NEANOTOVANÝ `GlucoBiteDiag` ⛔ nevidí. ⭐ Tenhle `const` je ALIAS,
    //! takže se ta dvě místa v kódu ⛔ nemůžou rozejít.
    //! 🪤 Kdyby překladač alias na cizí konstantu odmítl (⛔ v sandboxu se to
    //! ověřit nedá), náhrada je JEDEN řádek: napsat sem literál `"1.17.0"` —
    //! ⭐ ale pak jsou v kódu zase DVĚ místa a musí se hlídat obě.
    const WIDGET_VERSION = GlucoBiteCurrent.WIDGET_VERSION;

    // ═══ ⭐⭐ POJISTKA PROTI NÁVRATU „+N dalsi" ══════════════════════════════
    //
    // 🔴 PROČ TO TU JE. `+ N dalsi` se za tři měsíce vrátilo TŘIKRÁT (W23, W30,
    // W37) a pokaždé to našel až majitel na zápěstí — po vydání buildu. Ze
    // zdrojáku se to nedá spočítat (výška fontu a šířka řádku jsou vlastnost
    // ZAŘÍZENÍ) a v sandboxu se widget ⛔ ani nepřeloží.
    //
    // ⭐ POJISTKA SE PTÁ NA STAV („vešlo se všechno?"), ⛔ ne na příznak
    // selhání. Když `drawRows` musí cokoli oříznout, zapíše SI TO — číslo
    // stránky i počet chybějících řádků — a stránka „Zdravi" to ukáže
    // pohromadě. ⛔ Bez toho by se muselo projít 19 stránek a všech si
    // všimnout; takhle stačí projít je jednou a podívat se na jedno místo.
    //
    // ⚠️ CO POJISTKA NEVÍ: stránku, kterou nikdo nikdy nevykreslil. Proto je
    // „ano" na „Zdravi" odpověď o stránkách, které se od instalace kreslily —
    // zkouška je tedy „projdi všechny stránky, pak se vrať na Zdravi".
    // ⚠️ Záznam PŘEŽIJE zavření widgetu (je ve `Storage`), takže se nemusí
    // hledat ve chvíli, kdy se to zrovna stane.

    //! Číslo stránky (1-based), kterou právě kreslíme. Nastavuje ho
    //! `GlucoBiteWidgetView.onUpdate` — ⚠️ jinak by pojistka věděla „něco se
    //! oříznulo", ale ⛔ ne kde.
    var _pageNo = 0;
    //! Poslední zaznamenané oříznutí: číslo stránky a kolik řádků chybělo.
    //! `0` = od instalace se nic neoříznulo.
    var _overPage = 0;
    var _overRows = 0;
    var _overLoaded = false;
    //! ⭐ 1.17.0: stránka, na které se musela useknout legenda (šířka).
    //! ⚠️ Načítá se spolu s výškovým záznamem (`_loadOverflow`).
    var _wovPage = 0;

    //! ⚠️ Klíče jsou ZÁMĚRNĚ krátké — `Storage` je na hodinkách drahá.
    const K_OVER_P = "ui_over_p";
    const K_OVER_N = "ui_over_n";

    // ═══ 🪤⭐⭐ POJISTKA HLÍDALA JEN VÝŠKU — A PŘITOM HLÁSILA „ANO" ══════════
    //
    // 🔴 CO SE NAŠLO 7. 9. 2026. Na stránkách 10–12 byla legenda uříznutá
    // z obou stran (`:as = potvrzeno serverem`) a stránka 17/19 vedle toho
    // svítila ⭐ **zeleně `Vejde se ano, 6 radku`**. Ne proto, že by lhala
    // schválně: `_noteOverflow` počítá ⛔ **jen řádky, které se nevešly na
    // VÝŠKU** (`drawRows` → `rest = rows.size() - drawn`). O šířce ⛔ nevěděla
    // ⛔ NIC — a tvrdila „vejde se".
    //
    // ⛔⛔ To je horší než chybějící pojistka. Chybějící pojistka je „nevíme";
    // tahle říkala „✅ je to v pořádku" o polovině otázky, na kterou se
    // ⛔ neptala. Projektové pravidlo ✅ víme OK · ⛔ víme problém · ❔ nevíme
    // tím bylo porušené v tom nejhorším směru.
    //
    // ⭐ CO SE MĚŘÍ NOVĚ: stránka, na které musel `_legend()` text useknout.
    // ⚠️ ZÁMĚRNĚ **jen legendy**, ⛔ ne každé volání `fitText`:
    //   * `GlucoBiteDrawFg.labelValue` popisek ZKRACUJE SCHVÁLNĚ (`Bate.`,
    //     `Radio ce.`, `Prohleda.`) — je to řízený ústup ve prospěch hodnoty
    //     a děje se na většině stránek. Kdyby se počítal, ⭐ „Vejde se" by
    //     svítilo červeně pořád a ⛔ přestalo by se číst.
    //   * `footerHints` ustupuje navigační nápovědou — taky návrh, ⛔ ne vada.
    //   * ⛔ HODNOTA se nezkracuje NIKDY (pravidlo z `GlucoBiteDraw`).
    // ⇒ ⭐ Legenda je jediné místo, kde je useknutí ⛔ tichá ztráta informace.
    //
    // ⚠️⚠️ CO TAHLE POJISTKA POŘÁD NEVÍ (⛔ ať se na ni nespoléhá slepě):
    //   1. stránku, kterou nikdo nikdy nevykreslil (stejně jako u výšky),
    //   2. ⛔ **zahození navigační nápovědy `dalsi >`** v `footerHints` —
    //      to je vidět na 7 z 19 stránek a je to ⭐ vědomý ústup, ⛔ ne vada
    //      (nález N-5 z pozorování 7. 9.; řeší se rozdělením řady stránek,
    //      ⛔ ne tady),
    //   3. zkrácený popisek řádku (viz výš).
    //! Stránka, na které se musela useknout LEGENDA. `0` = ⛔ nic takového.
    const K_WOVER_P = "ui_wov_p";

    //! Kterou stránku kreslíme (1-based). ⛔ Nic nekreslí, jen si to pamatuje.
    function setPage(n as Lang.Number) as Void {
        _pageNo = n;
    }

    //! Kolik řádků `FONT_XTINY` se vejde mezi `y` a patičku.
    //! ⭐ TOHLE JE TEN ROZPOČET, o kterém se do W37 jen hádalo. Počítá se
    //! stejně jako v `drawRows` — ⛔ obě místa musí zůstat shodná.
    function rowCapacity(dc as Graphics.Dc, y as Lang.Number,
                         footerY as Lang.Number) as Lang.Number {
        var slot = dc.getFontHeight(Graphics.FONT_XTINY) + 2;
        if (slot < 1) { slot = 1; }
        var cap = (footerY - y) / slot;
        if (cap < 0) { cap = 0; }
        return cap;
    }

    //! Načte poslední zaznamenané oříznutí ze `Storage` (jednou za proces).
    function _loadOverflow() as Void {
        if (_overLoaded) { return; }
        _overLoaded = true;
        var p = num(K_OVER_P);
        var n = num(K_OVER_N);
        // ⚠️ Lokální ne-null kopie s castem — ověřená past typového kontroleru.
        if (p != null && n != null) {
            _overPage = p as Lang.Number;
            _overRows = n as Lang.Number;
        }
        // ⭐ 1.17.0: a k tomu záznam o ŠÍŘCE.
        var wp = num(K_WOVER_P);
        if (wp != null) { _wovPage = wp as Lang.Number; }
    }

    //! ⭐ Zapíše, že se na stránce `_pageNo` musela useknout LEGENDA (1.17.0).
    //! ⚠️ Zapisuje se JEN při změně — `onUpdate` běží při každém překreslení
    //! a `Storage` není zadarmo. Stejné pravidlo jako u `_noteOverflow`.
    //! ⛔ Nesmí nic vyhodit: je to pojistka, ⛔ ne funkce.
    function _noteWidthCut() as Void {
        _loadOverflow();
        if (_wovPage == _pageNo) { return; }
        _wovPage = _pageNo;
        try {
            Application.Storage.setValue(K_WOVER_P, _pageNo);
        } catch (e) {
            // ⛔ Nepovedený zápis nesmí shodit kreslení. Useknutá legenda
            // je na displeji vidět i tak.
        }
    }

    //! Zapíše, že se na stránce `_pageNo` nevešlo `rest` řádků.
    //! ⚠️ Zapisuje se JEN při změně — `onUpdate` běží při každém překreslení
    //! a `Storage` není zadarmo.
    function _noteOverflow(rest as Lang.Number) as Void {
        _loadOverflow();
        if (_overPage == _pageNo && _overRows == rest) { return; }
        _overPage = _pageNo;
        _overRows = rest;
        try {
            Application.Storage.setValue(K_OVER_P, _pageNo);
            Application.Storage.setValue(K_OVER_N, rest);
        } catch (e) {
            // ⛔ Nepovedený zápis nesmí shodit kreslení. Hláška „! chybi N
            // radku" na stránce zůstane vidět i tak.
        }
    }

    //! ⭐ „Zkontroluj to znovu" — zapomene poslední zaznamenané oříznutí.
    //! Volá výběr na stránce „Zdravi" (`GlucoBiteWidgetView.activate`).
    //!
    //! ⚠️ PROČ TO JDE SMAZAT. Záznam je ZÁMĚRNĚ lepivý (přežije zavření
    //! widgetu), jinak by se přehlédl. Jenže bez možnosti ho zrušit by po
    //! opravě svítil dál a nedalo by se ověřit, že je opravdu po problému —
    //! ⛔ a to je přesně ta „chyba, která nejde zhasnout", kterou tenhle
    //! projekt zakazuje (viz `PAST_ERROR_TTL_S` a W29).
    //! ⚠️ Zkouška po vynulování: projít všechny stránky a vrátit se sem.
    //! ⛔ Nemaže to žádná data ani nastavení.
    function resetOverflow() as Void {
        _overPage = 0;
        _overRows = 0;
        // ⭐ 1.17.0: ⛔ VÝŠKA I ŠÍŘKA POHROMADĚ. Kdyby se nulovala jen jedna,
        // „zkontroluj to znovu" by po opravě pořád svítilo červeně a akce by
        // vypadala jako rozbitá.
        _wovPage = 0;
        _overLoaded = true;
        try {
            Application.Storage.deleteValue(K_OVER_P);
            Application.Storage.deleteValue(K_OVER_N);
            Application.Storage.deleteValue(K_WOVER_P);
        } catch (e) {}
    }

    // ═══ Stránka 4/19 — stav spojení ════════════════════════════════════════

    //! Vykreslí stav do pruhu `y`…`footerY`. Vrací y pod posledním řádkem.
    //!
    //! ⚠️ 2026-08-27: parametr `fetcher` odsud ZMIZEL — sloužil jen k překladu
    //! chybových kódů, a chyby se přestěhovaly na stránku „Chyby"
    //! (`drawErrors`). Kdo ho sem vrací, ať s ním taky něco dělá.
    function drawStatus(dc as Graphics.Dc,
                        y as Lang.Number, footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var now = Time.now().value();

        // ⭐ POJISTKA SE PTÁ NA STAV, NE NA PŘÍZNAK SELHÁNÍ.
        // `needs_pairing` se nastaví až po 401 — na čerstvé instalaci žádné
        // 401 nikdy nepřijde, takže by diagnostika hlásila „Zatim neodeslano"
        // místo „Nesparovano". Proto se ptáme i na to, jestli přístup vůbec je.
        // ⚠️ Lokálka se ZÁMĚRNĚ nejmenuje `hasToken` — stejné jméno jako
        // funkce modulu by ji zastínilo a volání by se zacyklilo na sebe.
        var tokenOk = hasToken();
        var pairing = flag("needs_pairing") || !tokenOk;
        // ⭐⭐ Token dorazil, ale uživatel ho na hodinkách ještě nepotvrdil.
        // ⚠️ Je to VLASTNÍ STAV, ne „nesparovano": uživatel neudělal nic
        // špatně a nemá shánět nový kód — má jen otevřít widget a odpovědět.
        var pendingConfirm = false;
        try { pendingConfirm = GlucoBitePairing.hasPendingToken(); } catch (e) {}
        // ═══ ⛔⛔⛔ 1.20.0 — TENHLE ŘÁDEK LHAL A STÁL HODINU HLEDÁNÍ ══════════
        //
        // 🔴 CO SE STALO 8. 9. 2026. Tady svítilo oranžově „Cekam na spojeni".
        // Ve **stejné minutě** přitom platilo:
        //   1/19 glykémie **před 3 min** · 5/19 služba **před 2 min** ·
        //   6/19 fronta **0**, dávka **120** (maximum) · 8/19 **žádné chyby**.
        // ⇒ ⛔ Obrazovka tvrdila poruchu, která ⛔ NEEXISTOVALA.
        //
        // ⭐ PROČ: `last_sync` zapisuje **výhradně** `GlucoBiteBackground`
        // (`:863`, `:970`) a **jen po úspěšně ODESLANÉ dávce**.
        // ⇒ ⛔ Když není co poslat (prázdná fronta), razítko se ⛔ neaktualizuje
        //   — a po 16 minutách z toho vyjde hlášení o poruše spojení.
        // 🪤 Tvrdilo to **„stav spojení"**, měřilo **„jak dávno bylo co poslat"**.
        //   Tatáž vada jako „📡 Health Connect: data chybí".
        //
        // ⛔⛔ A CENA NEBYLA NULOVÁ: majitel se kvůli té hlášce ptal, jestli
        // nemá hodinky **přepárovat** — což by smazalo frontu i kurzory, tedy
        // přesně ty důkazy, podle kterých se vada dala rozhodnout.
        // ⇒ ⭐ Falešný poplach ⛔ NENÍ kosmetika.
        //
        // ⭐⭐ OPRAVA: spojení je **obousměrné**. Stahování jede každý cyklus
        // ⛔ bez ohledu na frontu, takže je to ten poctivější důkaz. Bere se
        // tedy **novější ze dvou** — odeslání NEBO stažení.
        //
        // ⛔⛔ A ZÁMĚRNĚ `lastBackgroundFetch()`, ⛔ NE `lastFetch()`:
        // `cg_at` přepisuje i otevřený widget, takže by tenhle řádek svítil
        // „Pripojeno" ⛔ vždycky, když se na něj člověk dívá — ⭐ tedy táž past
        // v novém kabátě. `cg_bg_at` píše ⛔ jen pozadí.
        // ⚠️ POČÍTÁ SE PŘES `-1`, ⛔ ne přes `Number or Null`.
        // Zúžení typu po větvi `== null` tenhle překladač uznat ⛔ NEMUSÍ
        // („Invalid 'Null' passed as parameter") — past doložená v tomhle
        // souboru na několika místech. ⭐ Jedno číslo, žádné casty.
        var lastSync = num("last_sync");
        var lastContact = -1;
        if (lastSync instanceof Lang.Number) {
            lastContact = lastSync as Lang.Number;
        }
        var lastBg = null;
        try { lastBg = GlucoBiteInfoFg.lastBackgroundFetch(); } catch (e) {}
        if (lastBg instanceof Lang.Number) {
            var bg = lastBg as Lang.Number;
            if (bg > lastContact) { lastContact = bg; }
        }
        var connected = !pairing && lastContact > 0
            && (now - lastContact) < CONNECTED_WITHIN_S;

        // ── Hlavní stav, formulovaný POZITIVNĚ ──────────────────────────────
        var font = GlucoBiteDrawFg.textFont(dc, (h * 0.10).toNumber());
        var iconR = (dc.getFontHeight(font) * 0.3).toNumber();
        if (iconR < 5) { iconR = 5; }

        var stateText = "";
        var stateColor = GlucoBiteDraw.C_MUTED;
        if (pendingConfirm) {
            // ⚠️ Napsané jako ÚKOL, ne jako závada.
            stateText = "Potvrd ucet";
            stateColor = GlucoBiteDraw.C_HIGH;
        } else if (pairing) {
            stateText = tokenOk ? "Sparuj znovu" : "Nesparovano";
            stateColor = GlucoBiteDraw.C_LOW;
        } else if (connected) {
            stateText = "Pripojeno";
            stateColor = GlucoBiteDraw.C_IN;
        } else if (lastContact <= 0) {
            // ⚠️ 1.20.0: `lastContact`, ⛔ ne `lastSync`. Hodinky, které jen
            // stahují (nemají zatím co poslat), ⛔ nejsou „zatím neodeslano" —
            // ⭐ o spojení tím víme všechno potřebné.
            stateText = "Zatim neodeslano";
            stateColor = GlucoBiteDraw.C_HIGH;
        } else {
            stateText = "Cekam na spojeni";
            stateColor = GlucoBiteDraw.C_HIGH;
        }

        // ⚠️ Ikona + text jako jeden vycentrovaný celek. Šířka se MĚŘÍ, jinak
        // se na užším displeji text s ikonou překryje.
        var maxW = w - 2 * pad;

        // ⭐⭐ W40: STAVOVÝ BLOK JE VYSOKÝ A JE ÚPLNĚ NAHOŘE — ⛔ na kruhu se
        // pro něj tětiva počítat MUSÍ.
        //
        // 🔴 Do 1.15.0 se tu bralo `maxW` (= konstantní okraj) a ⛔ tvar
        // displeje se neuvažoval vůbec. Přitom je to hned první věc pod
        // hlavičkou, tedy v pásmu, kde je kruh nejužší, a blok je VYSOKÝ:
        // font je vybraný na 10 % výšky displeje (`textFont` výš), takže
        // u kruhu rozhoduje jeho SPODNÍ hrana, ⛔ ne `y`.
        // ⚠️ Nejde o kosmetiku: „Nesparovano" / „Potvrd ucet" je hlavní
        // sdělení celé stránky a `fitText` by z něj u příliš velkého `maxW`
        // udělal ⛔ přetečený text mimo displej (fitText ořezává jen podle
        // zadané šířky — když je zadaná šířka lživá, ořez neproběhne).
        //
        // ⛔ ZÁMĚRNĚ VLASTNÍ PROMĚNNÁ, ⛔ ne přepsání `maxW`. `maxW` níž
        // krmí `centeredParagraph`, a ten si od W40 tětivu ⭐ počítá SÁM
        // (a pro svou vlastní výšku, která je jiná než výška tohoto bloku).
        // Zúžit mu vstup předem by znamenalo započítat okraj DVAKRÁT.
        //
        // ⛔ Na hranatém displeji vrací `inset()` rovnou `pad` → Venu Sq 2
        // dostane bajt za bajt totéž rozvržení jako v 1.15.0.
        var statePad = GlucoBiteDrawFg.inset(dc, y, dc.getFontHeight(font), pad);
        var stateW = w - 2 * statePad;
        var fitState = GlucoBiteDraw.fitText(dc, stateText, font,
            stateW - iconR * 2 - 8);
        var textW = dc.getTextWidthInPixels(fitState, font);
        var groupX = cx - (textW + iconR * 2 + 8) / 2;
        var lineCy = y + dc.getFontHeight(font) / 2;
        if (pendingConfirm) {
            // ⚠️ Vykřičník, ⛔ ne křížek: nic není rozbité, jen se čeká na
            // odpověď uživatele.
            GlucoBiteDrawFg.warnMark(dc, groupX + iconR, lineCy, iconR, stateColor);
        } else if (pairing) {
            GlucoBiteDrawFg.crossMark(dc, groupX + iconR, lineCy, iconR, stateColor);
        } else if (connected) {
            GlucoBiteDrawFg.checkMark(dc, groupX + iconR, lineCy, iconR, stateColor);
        } else {
            GlucoBiteDrawFg.warnMark(dc, groupX + iconR, lineCy, iconR, stateColor);
        }
        dc.setColor(stateColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(groupX + iconR * 2 + 8, y, font, fitState,
            Graphics.TEXT_JUSTIFY_LEFT);
        y += dc.getFontHeight(font) + 2;

        // ⭐⭐ ČEKÁ SE NA POTVRZENÍ ÚČTU — vlastní obrazovka, ⛔ NE „Nesparovano".
        //
        // Token dorazil (typicky v background cyklu), ale do `jwt_token` se
        // nezapíše, dokud uživatel na HODINKÁCH neodsouhlasí, s jakým účtem
        // se to páruje. Proč je ten stisk povinný, je rozepsané u
        // `GlucoBitePairConfirmDelegate`.
        if (pendingConfirm) {
            var pendWho = null;
            try { pendWho = GlucoBiteInfo.pendingHint(); } catch (e) {}
            // ⚠️⚠️ Chybějící účet je VAROVÁNÍ, ⛔ ne prázdné místo.
            var pendText = "Ucet nelze overit!";
            var pendColor = GlucoBiteDraw.C_LOW;
            if (pendWho instanceof Lang.String && !pendWho.equals("")) {
                pendText = pendWho as Lang.String;
                pendColor = GlucoBiteDraw.C_TEXT;
            }
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y, pendText,
                Graphics.FONT_XTINY, maxW, pendColor);
            y += 4;
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Potvrzeni najdes na strance 1.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_TEXT);
            return y;
        }

        // ⛔ Neplatný token není chybový kód, ale úkol pro uživatele.
        if (pairing) {
            // Když párování zrovna selhalo, DŮVOD má přednost před obecným
            // návodem — jinak uživatel opisuje tentýž propadlý kód dokola.
            // ⛔ Nikdy tu není samotný kód ani HTTP číslo.
            var reason = pairMsg();
            if (reason != null) {
                // ⚠️ Lokální ne-null kopie je záměr — předat `String or Null`
                // do parametru typovaného `String` umí typový kontrolor odmítnout.
                var reasonText = reason as Lang.String;
                y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y, reasonText,
                    Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_HIGH);
                y += 4;
            }
            GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Parovaci kod najdes na strance 1.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_TEXT);
            return y;
        }

        // ⭐ W40: i ODDĚLOVAČ je kreslený tvar a na kruhu musí končit uvnitř.
        // ⚠️ Je to jediná čára v celé diagnostice — `_header` v hlavní
        // obrazovce už tětivu počítal (dostává `pad` z `inset`), tady se
        // bral konstantní okraj a čára by kruhu ⛔ přečnívala přes okraj.
        // Výška 1 px: čára je vodorovná úsečka, ⛔ ne řádek textu.
        var linePad = GlucoBiteDrawFg.inset(dc, y, 1, pad);
        dc.setColor(GlucoBiteDraw.C_LINE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(linePad, y, w - linePad, y);
        y += 4;

        // ── S KÝM JE TO SPÁROVANÉ ───────────────────────────────────────────
        //
        // ═══ ⚠️ PROČ TU ZBYL JEDINÝ ŘÁDEK (W37, 2026-08-31) ═══
        // Do W37 tu byly ČTYŘI (`Ucet`, `Odeslano`, `Sluzba`, `Stazeno`)
        // a stránka měla rozpočet PĚT slotů (velký stav nahoře jeden sebere).
        // Vypadalo to, že to sedí — jenže `Ucet` s hodnotou „j***@example.org"
        // je na Venu Sq 2 na hranici šířky řádku a na kulatém fēnixu 8 už
        // za ní: `labelValue` ho rozloží na DVA řádky a pátý řádek vypadne
        // pod „+ 1 dalsi". Trojice „kdy naposledy" se proto přestěhovala na
        // vlastní stránku (`drawRecent`) — patří k sobě i významem.
        var rows = [];

        // ⭐ `user_hint` ze serveru, např. „j***@example.org" — nikdy celý
        // e-mail. Bez tohohle řádku není na hodinkách jak poznat, že se widget
        // spároval s cizím účtem (dva účty v rodině, testovací účet, překlep
        // v appce).
        var hint = pairHint();
        rows.add(["Ucet", hint == null ? "nesparovano" : hint as Lang.String,
            hint == null ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT]);

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ Stránka 5/19 — kdy naposledy ═══════════════════════════════════════

    //! Tři razítka „kdy naposledy": odešlo / běžela služba / stáhlo se.
    //!
    //! ⭐ PROČ VLASTNÍ STRÁNKA (W37): tyhle tři odpovídají na jednu otázku
    //! („teče to?") a čtou se jen dohromady. Na „Spojeni" seděly pod účtem,
    //! kde je vytlačoval dvouřádkový `Ucet` — viz `drawStatus`.
    //!
    //! ⚠️ Popisky schválně KRÁTKÉ a hodnoty v krátkém tvaru („2 min", ne
    //! „pred 2 min"). Delší varianta se na 240 px nevešla a slepila se
    //! s popiskem — viz `GlucoBiteDrawFg.labelValue`.
    //!
    //! Nejvíc řádků: ~~**3**~~ ⭐ 1.28.0: **5** (rozpočet 5) — `Pady`
    //! a `Fronta smaz.` se kreslí JEN když nejsou nula (zdravý widget je nemá).
    //! ⛔ Šestý sem už nepatří — rozděl stránku (hlavička souboru).
    function drawRecent(dc as Graphics.Dc, y as Lang.Number,
                        footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var now = Time.now().value();

        // ⛔ Bez přístupu tahle čísla nic neznamenají — a „nikdy / nikdy /
        // nestazeno" by vypadalo jako porucha, přestože je to jen nespárovaný
        // widget. ⚠️ Stejná pojistka jako v `drawStatus`: ptáme se i na to,
        // jestli přístup vůbec je, ⛔ ne jen na příznak `needs_pairing`.
        if (flag("needs_pairing") || !hasToken()) {
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Nesparovano - parovaci kod je na strance 1.",
                Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_MUTED);
        }

        var rows = [];

        // ⚠️ `x as Lang.Number` i uvnitř ternárního výrazu: zúžení typu po
        // `x == null ? … : …` překladač NEMUSÍ uznat a padá to na
        // „Invalid 'Null' passed as parameter". Cast je za běhu nulový.
        var lastSync = num("last_sync");
        rows.add(["Odeslano",
            lastSync == null
                ? "nikdy"
                : GlucoBiteInfo.fmtAgoShort(now - (lastSync as Lang.Number)),
            lastSync == null ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT]);

        var lastBg = num("last_bg_run");
        rows.add(["Sluzba",
            lastBg == null
                ? "nikdy"
                : GlucoBiteInfo.fmtAgoShort(now - (lastBg as Lang.Number)),
            lastBg == null ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT]);

        // ═══ ⭐⭐ „Stazeno" — ⛔ NENÍ TO STÁŘÍ GLYKÉMIE (přejmenováno W31) ═══
        //
        // 🔴 PROČ SE TEN ŘÁDEK PŘEJMENOVAL. Do W31 se jmenoval `Glykemie`
        // a ukazoval `now − cg_at`, tedy **jak dávno se naposledy něco
        // stáhlo**. Jenže „Glykemie: ted" každý přečte jako „glykémie je
        // z tohohle okamžiku" — a když vedle toho glance psala „9 min",
        // vypadalo to jako rozpor a dvakrát se kvůli tomu hledala neexistující
        // chyba. Rozpor to nebyl: byla to **dvě různá čísla o dvou různých
        // veličinách**, jen jedno z nich mělo lživý popisek.
        //   `Stazeno` = kdy naposledy DORAZILA odpověď z `/current`
        //               (⚠️ „ted" tu bude skoro vždycky, protože otevřený
        //                widget si stahuje vlastní data v `onShow`)
        //   stáří hodnoty = `measured_ago_s + (now − cg_at)` → stránka 1/19
        //               („pred 4 min") a glance. ⭐ Tyhle DVĚ se shodnout MUSÍ,
        //               kreslí se ze stejné `GlucoBiteInfo.snapshot()`.
        //
        // ⛔ Kdo sem vrátí popisek „Glykemie", vrátí i ten falešný rozpor.
        //
        // 📌 K ČEMU TO SLOUŽÍ: `/current` jede každý pětiminutový background
        // cyklus (a od W31 i z glance), takže při ZAVŘENÉM widgetu tu má stát
        // nejvýš „5 min". Když tu svítí víc, nefunguje background cyklus —
        // ⛔ ne CGM.
        var glucAt = GlucoBiteInfo.lastFetch();
        rows.add(["Stazeno",
            glucAt == null
                ? "nestazeno"
                : GlucoBiteInfo.fmtAgoShort(now - (glucAt as Lang.Number)),
            glucAt == null ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT]);

        // ═══ ⭐⭐⭐ 1.28.0 — „Pady": POZADÍ UMŘELO UPROSTŘED CYKLU ═══════════
        //
        // 🔴 29.–30. 9. 2026 padalo pozadí každých 5 min na `Out Of Memory`
        // a tahle stránka to ⛔ neuměla ukázat: `Sluzba` svítí čerstvě i nad
        // cyklem, který vzápětí spadne (`last_bg_run` se zapisuje jako první).
        // Svědek byl jen `CIQ_LOG.YML` přes kabel.
        // ⭐ Od 1.28.0 pád pozná další cyklus (`GlucoBiteQueue.crashCheck`)
        // a zapíše `bg_oom_n` + čas. ⚠️ „Pady" = cyklus ⛔ nedoběhl (OOM,
        // případně jiný pád nebo ukončení systémem) — ⛔ ne nutně jen paměť.
        // ⚠️ Počítadlo se ⛔ nemaže (historie ⇒ šedě); ⭐ oranžově jen když je
        // poslední pád čerstvý (< 30 min) — to je STAV. Po opravě se čeká
        // nejvýš 1–2 pády a pak klid (`Pady 2x, 3 h` šedě).
        // ⚠️ Čte se jen tady v popředí; ⛔ pozadí tenhle kód nevidí.
        var oomN = num(GlucoBiteQueue.OOM_N_KEY);
        if (oomN != null && (oomN as Lang.Number) > 0) {
            var oomAt = num(GlucoBiteQueue.OOM_AT_KEY);
            var oomAge = -1;
            if (oomAt != null) { oomAge = now - (oomAt as Lang.Number); }
            rows.add(["Pady", (oomN as Lang.Number).toString() + "x, "
                    + (oomAge < 0 ? "?" : GlucoBiteInfo.fmtAgoShort(oomAge)),
                (oomAge >= 0 && oomAge < 30 * 60)
                    ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_MUTED]);
        }
        // ⭐ Kolikrát se fronta musela smazat CELÁ (spadla i náprava). Vzorky
        // v ní jsou pryč a jejich počet ⛔ neznáme (zjistit ho = načíst frontu,
        // tedy přesně to, co padalo) ⇒ ⛔ nejsou v `Zahozeno celkem` (7/19).
        var wiped = num(GlucoBiteQueue.WIPE_KEY);
        if (wiped != null && (wiped as Lang.Number) > 0) {
            rows.add(["Fronta smaz.", (wiped as Lang.Number).toString() + "x",
                GlucoBiteDraw.C_MUTED]);
        }

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ Stránka 6/19 — přenos dat (co se veze a jak) ═══════════════════════

    //! Co se veze a jak velkými sousty.
    //!
    //! ⭐ PROČ VLASTNÍ STRÁNKA: tohle je jediné místo, kde je vidět, jestli
    //! hodinky data OPRAVDU DORUČUJÍ, nebo jen hromadí. Na stránce „Spojeni"
    //! se to mačkalo pod řádky o účtu a část se schovávala pod „+N dalsi" —
    //! tedy přesně ten tichý stav, který tenhle projekt zakazuje.
    //!
    //! ═══ ⚠️ ZTRÁTY SE ODSTĚHOVALY (W37, 2026-08-31) ═══
    //! Do W37 tu byly i tři kumulativní počítadla (`Zahozeno celkem`,
    //! `Neprecteno celkem`, `Podlaha celkem`). Se šesti řádky + dvouřádkovým
    //! varováním to bylo **8 slotů proti rozpočtu 6** — stránka se schovávala
    //! pod „+N dalsi" pokaždé, když se něco pokazilo, tedy přesně ve chvíli,
    //! kdy se na ni člověk dívá. Jsou teď na „Ztraty" (`drawLosses`).
    //!
    //! Nejvíc řádků: **3 + dvouřádkové varování = 5** (rozpočet 6).
    //! ⚠️ Řádky s nulou se ZÁMĚRNĚ nekreslí — nulové počítadlo není informace,
    //! ale šum.
    function drawTransfer(dc as Graphics.Dc, y as Lang.Number,
                          footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var maxW = w - 2 * pad;

        // ── ⭐ „Zmenšování dávky nepomáhá" ──────────────────────────────────
        // `batch_floor_hit` nastavuje adaptivní velikost dávky ve chvíli, kdy
        // se dávka zmenšila na minimum a POŘÁD to neprochází. To znamená, že
        // problém NENÍ velikost dávky (spojení, token, server) — a přesně tohle
        // by se v řádkovém výpisu ztratilo. Proto je to vidět jako varování.
        // ⚠️ Čte se jen „je to nastavené?" — hodnotu si vlastní jiný modul
        // a může to být čas i příznak. Do významu se jí tady nesahá.
        var floorHit = isSet("batch_floor_hit");
        if (floorHit) {
            y = GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Mensi davka uz nepomaha - je to jiny problem.",
                Graphics.FONT_XTINY, maxW, GlucoBiteDraw.C_LOW);
            y += 2;
        }

        var rows = [];

        var pending = 0;
        try { pending = GlucoBiteInfoFg.queuePending(); } catch (e) {}
        // ⭐ 1.28.0: `Fronta 117/150` — za lomítkem EFEKTIVNÍ strop (menší
        // z `MAX_SAMPLES` a stropu naučeného z pádu, `GlucoBiteQueue.cap`).
        // ⚠️ Skutečný strop v cyklu může být ještě nižší (volná paměť se měří
        // až v pozadí). Oranžově, když je fronta na stropu = zahazuje se.
        // (Do 1.27.0 oranžově až nad 300 — při OOM u ~130 se to nestalo nikdy.)
        var qCap = GlucoBiteQueue.MAX_SAMPLES;
        try { qCap = GlucoBiteQueue.cap(); } catch (e) {}
        rows.add(["Fronta", pending.toString() + "/" + qCap.toString(),
            pending >= qCap ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT]);

        // Velikost dávky si adaptivně řídí odesílání; když se zmenšila,
        // je to nejrychlejší vodítko, že spojení nestíhá.
        // ⭐ 1.25.0 (nález #3): číslo je rozpočet CELÉ dávky ve vzorcích —
        // aktivity z něj ukrajují po `GlucoBiteQueue.ACT_WEIGHT` (6) kusech
        // a dostanou nejvýš polovinu. `Davka 40` = např. 3 aktivity + 22 vzorků.
        var batchLimit = num("batch_limit");
        if (batchLimit != null) {
            rows.add(["Davka", batchLimit.toString(),
                floorHit ? GlucoBiteDraw.C_LOW : GlucoBiteDraw.C_MUTED]);
        }

        // ⭐ 1.28.1: řádek `Rezim starsi server` (`batch_unsupported`) smazán —
        // fallback na `/data` je pryč a klíč už nikdo nepíše; zbytek na
        // hodinkách by jinak svítil navždy. Maže ho odpárování (`deleteKeys`).


        // ═══ ⭐⭐⭐ 1.20.1 — „KURZOR": JEDINÉ ČÍSLO, KTERÉ ROZHODNE ═══════════
        //
        // 🔴 PROČ. 8. 9. 2026 se hledala příčina mrtvého sběru celé odpoledne
        // a pořád chyběl ten nejzákladnější údaj: **odkud widget vlastně
        // čte?** `_drain()` končí na prvním vzorku, kde `ts <= from` — takže
        // `from` rozhoduje o VŠEM. A ⛔ nikde nebyl vidět.
        //
        // ⛔⛔ 10/19 ukazuje `GlucoBiteCursors.get()` = **SERVEROVÝ** kurzor.
        // Skutečně použitý je `sinceFor()` = **maximum ze serverového
        // a LOKÁLNÍHO** — a ten lokální ⛔ nebyl vidět NIKDE.
        // ⇒ Obrazovka ukazovala jedno číslo a kód se řídil jiným.
        //
        // ⭐ Jak to číst (tep je zástupce, ostatní metriky se chovají stejně):
        //   `pred 5 min`  → ⭐ normální, sběr běží
        //   `pred 3 h`    → ⛔ dlouho se nic nezařadilo (⚠️ pozor: strop stáří
        //                    `MAX_SAMPLE_AGE_S` ho stejně stáhne dolů)
        //   `v budoucnu`  → ⛔⛔ tady je příčina; ⭐ zmáčkni „rozjet sber"
        //   `zadny`       → ⭐ čte se od okna první instalace
        // ⚠️ `now` si tahle funkce ZÁMĚRNĚ počítá sama — ⛔ na rozdíl od
        // `drawRecent` ho nemá v parametrech ani v lokálkách. (Právě na tom
        // spadl první pokus: `Cannot find symbol ':now' on type 'self'`.)
        var kNow = Time.now().value();
        var kurz = null;
        try { kurz = GlucoBiteCursors.sinceFor("heart_rate"); } catch (e) {}
        if (kurz instanceof Lang.Number) {
            var kd = kNow - (kurz as Lang.Number);
            rows.add(["Kurzor",
                kd < 0 ? "v budoucnu" : GlucoBiteInfo.fmtAgoShort(kd),
                kd < 0 ? GlucoBiteDraw.C_LOW : GlucoBiteDraw.C_MUTED]);
        } else {
            rows.add(["Kurzor", "zadny", GlucoBiteDraw.C_MUTED]);
        }

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ Stránka 7/19 — ⭐ co se cestou ztratilo (OD INSTALACE) ══════════════

    //! Kumulativní počítadla ztrát na cestě vzorků.
    //!
    //! ⛔⛔ VŠECHNO NA TÉHLE STRÁNCE JE HISTORIE, ⛔ NE STAV. Počítadla se
    //! nenulují (kromě odpárování), takže neodpovídají na „je to rozbité teď?",
    //! ale na „stalo se to někdy?". Proto:
    //!   * je pod nimi legenda „vse od instalace",
    //!   * ⛔ **nic tu není červené ani oranžové** (pravidlo barev v hlavičce
    //!     souboru). Aktuální stav („zmenšování dávky nepomáhá") má vlastní,
    //!     ČERVENÉ varování na stránce „Prenos" — a to samo zmizí, jakmile
    //!     problém pomine. Tady zůstane jen číslo.
    //!
    //! ⚠️ Nulové řádky se ZÁMĚRNĚ nekreslí. Zdravý widget tu proto nemá ani
    //! jeden — a to je správná odpověď, jen ji je potřeba říct nahlas
    //! (viz prázdný stav níž).
    //!
    //! Nejvíc řádků: **4 + legenda = 5** (rozpočet 6).
    //! ⚠️ 1.17.0 přidal `Senzor selhal` (3 → 4) ⇒ ⛔ stránka je na hraně
    //! doporučeného maxima. Kdo bude potřebovat pátý řádek, ⛔ ať nezmenšuje
    //! písmo ani nezavádí rolování — ⭐ ať stránku rozdělí (viz `drawDevice`).
    function drawLosses(dc as Graphics.Dc, y as Lang.Number,
                        footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        var rows = [];

        // Zahozené vzorky. Když k nim došlo, MUSÍ být vidět, jinak to vypadá,
        // že senzory prostě neměřily.
        //
        // ⭐ „CELKEM" V POPISKU NENÍ VÝPLŇ (W29, 2026-08-27). Bez toho slova
        // se číslo čte jako aktuální ztráta a vypadá to jako porucha, která
        // trvá. Stejné pravidlo jako u chyb na stránce „Chyby": ⛔ příznak bez
        // pravidla pro zrušení nesmí vypadat jako současnost.
        // ⚠️ ŠEDĚ, ⛔ ne červeně (W37): ta data jsou pryč a udělat se s tím
        // nedá nic. Barva by tu byla poplach bez akce — viz pravidlo barev
        // v hlavičce souboru.
        _lossRow(rows, "Zahozeno celkem", "q_dropped", GlucoBiteDraw.C_MUTED);

        // ⚠️ `s_trunc` = ~~vzorky, které se při čtení historie useknuly
        // stropem `MAX_PER_METRIC`~~ ⭐ 1.25.0 (nález #7): kolikrát byl kurzor
        // metriky dál zpět než okno čtení (2 h) — tedy po výpadku delším než
        // 2 h se vzorky mezi kurzorem a začátkem okna ⛔ nepřečetly. Zásah
        // stropu už ztráta NENÍ (čte se od nejstaršího, zbytek se dočte
        // příští cyklus). Číslo roste o ~4 (metriky) na jeden dlouhý výpadek
        // a pak se zastaví. Popisek „Neprecteno" platí dál. Bez tohohle řádku
        // o ztrátě nikdo neví — přidáno podle otevřeného bodu z W12
        // v `docs/CHANGELOG-GARMIN.md`.
        _lossRow(rows, "Neprecteno celkem", "s_trunc", GlucoBiteDraw.C_MUTED);

        // ⭐⭐ 1.19.0: kolik vzorků ODMÍTL SERVER (`rejected` v odpovědi na
        // `/batch`). Do 1.18.0 se to ⛔ vůbec nečetlo a hodinky mazaly
        // z fronty i to, co server nepřijal — a věta níž přesto tvrdila,
        // že se nic neztratilo. ⛔ HTTP 200 NENÍ potvrzení každé položky.
        //
        // ⚠️ Tenhle řádek dělá ze 4 pět. Rozpočet stránky je „nejvýš pět
        // včetně legendy", takže je to na hraně — ⭐ ale hlídá to pojistka
        // `Vejde se` na 17/19 („Zdravi"), která od 1.17.0 měří i ŠÍŘKU.
        // ⛔ Kdyby se to nevešlo, ⛔ NEZMENŠUJ písmo ani nezaváděj rolování:
        // rozděl stránku (viz pravidlo v hlavičce souboru).
        // ⭐ V praxi je vidět jen ten řádek, jehož počítadlo NENÍ nula —
        // pět naráz je krajní stav, ⛔ ne běžný.
        _lossRow(rows, "Server odmitl", "s_rejected", GlucoBiteDraw.C_MUTED);

        // ⭐⭐ 1.17.0: kolikrát ⛔ nešel OTEVŘÍT iterátor historie jedné metriky.
        //
        // ⚠️ ⛔ NENÍ to totéž co `Neprecteno celkem` o řádek výš: tam se něco
        // přečetlo a část se zahodila stropem, ⛔ tady se ⛔ nepřečetlo NIC.
        // 🔴 Do 1.16.0 taková výjimka shodila ⛔ **celý sběr** (iterátor vznikal
        // před vstupem do `try` — bod 6 rozboru ze 7. 9.) a ⛔ nikde to nebylo
        // vidět: `GlucoBiteBackground` to spolkl jedním `catch (e) {}`.
        // ⭐ Od 1.17.0 ostatní metriky doběhnou a tohle číslo řekne, že se to
        // stalo. ⛔ Zajímavé je jen to, jestli ROSTE — proto šedě, jako zbytek
        // stránky (pravidlo barev v hlavičce souboru).
        // ⚠️ Rozpočet stránky: 4 řádky + legenda = 5 (měřený rozpočet 6).
        // ⛔ Pátý řádek sem už nepatří — viz `drawDevice`.
        _lossRow(rows, "Senzor selhal", "s_iter_n", GlucoBiteDraw.C_MUTED);


        // Kolikrát dávka narazila na podlahu. `batch_floor_hit` se po prvním
        // úspěchu maže (= STAV, kreslí se jako varování na „Prenos"), tohle
        // počítadlo ne (= HISTORIE) — takže je vidět i problém, který se sám
        // dočasně spravil. ⚠️ Ty dva klíče spolu ZÁMĚRNĚ nesouhlasí a je to
        // v pořádku: varování tam mizí, číslo tady zůstává.
        var floorN = num("batch_floor_n");
        if (floorN != null && floorN > 0) {
            rows.add(["Podlaha celkem", floorN.toString() + "x",
                GlucoBiteDraw.C_MUTED]);
        }

        // ⭐ KDYŽ NENÍ CO HLÁSIT, ŘEKNI TO NAHLAS. Prázdná stránka vypadá jako
        // rozbitá diagnostika — a tohle je navíc ta odpověď, kvůli které sem
        // člověk přišel.
        if (rows.size() == 0) {
            var okText = "Nic se neztratilo.";
            var iconR = (tinyH * 0.3).toNumber();
            if (iconR < 5) { iconR = 5; }
            var tw = dc.getTextWidthInPixels(okText, Graphics.FONT_XTINY);
            var gx = cx - (iconR * 2 + 8 + tw) / 2;
            GlucoBiteDrawFg.checkMark(dc, gx + iconR, y + tinyH / 2, iconR,
                GlucoBiteDraw.C_IN);
            dc.setColor(GlucoBiteDraw.C_IN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(gx + iconR * 2 + 8, y, Graphics.FONT_XTINY, okText,
                Graphics.TEXT_JUSTIFY_LEFT);
            y += tinyH + 4;
            // ⭐ 1.19.0: tahle věta je teď PODLOŽENÁ.
            //
            // 🪤 Do 1.18.0 stála nad čtyřmi LOKÁLNÍMI počítadly — ⛔ ale
            // o vzorcích, které odmítl SERVER, hodinky nevěděly vůbec
            // (`rejected` se nečetlo). ⇒ Věta mohla být nepravdivá a nikdo
            // neměl jak to zjistit. Od 1.19.0 je mezi počítadly i
            // `s_rejected`, takže „žádný řádek" znamená doopravdy
            // „nic se neztratilo" — ⭐ včetně serverové strany.
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Zadny vzorek se od instalace neztratil.",
                Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_DIM);
        }

        y = drawRows(dc, y, footerY, rows);
        return _legend(dc, y, footerY, "vse od instalace");
    }

    // ═══ Stránka 8/19 — poslední chyby ══════════════════════════════════════

    //! Tři nezávislé cesty, tři nezávislé chyby. ⛔ Nikdy holý kód — uživatel
    //! musí poznat, jestli je problém u něj (viz `GlucoBiteFetcher.errorText`).
    //!
    //! ⭐ KDYŽ NENÍ CO HLÁSIT, ŘEKNI TO NAHLAS. Prázdná obrazovka vypadá jako
    //! rozbitá diagnostika; „Zadne chyby" je odpověď na otázku, kvůli které
    //! sem člověk přišel.
    //!
    //! ═══ 🔴 TAHLE STRÁNKA UKAZUJE STAV, ⛔ NE HISTORII (oprava 2026-08-27) ═══
    //! Hlášení z provozu: *„na strance 5/9 mi to pise chybu, ze neni spojeni
    //! BLE — ta chyba realne chvilku byla, ale uz spojeni je a aktualizace
    //! probihaji. Mazou se chyby, ktere jsou vyresene?"*
    //! Nemazaly. `last_error` se rušilo VÝHRADNĚ úspěšnou dávkou, takže když
    //! se spojení obnovilo ve chvíli, kdy nebylo co poslat, chyba tu trčela
    //! **navždy**. Detail v hlavičce `GlucoBiteBackground`.
    //!
    //! ⭐ NOVÉ PRAVIDLO — každá cesta má vlastní pár razítek:
    //!   * odesílání: `last_error_at` vs. `last_send_ok`,
    //!   * stahování: `cg_errat` vs. `cg_at` (rozhoduje `GlucoBiteCurrent`),
    //!   * párování:  `pair_msgat` + `MSG_TTL_S` (30 min, řeší si sám modul).
    //! Chyba starší než poslední úspěch té TÉŽE cesty ⛔ NENÍ aktuální stav.
    //! Ukáže se šedě jako „Drive odesilani — pred 20 min: …" a po
    //! `PAST_ERROR_TTL_S` zmizí úplně.
    //!
    //! ⛔⛔ CESTY SE NEPŘEBÍJEJÍ NAVZÁJEM. Úspěšné stahování NESMÍ smazat
    //! chybu odesílání a naopak — jsou to dva různé problémy s různým řešením
    //! a jeden z nich může trvat, zatímco druhý dávno běží.
    //!
    //! ═══ ⚠️ VYŘEŠENÉ CHYBY MAJÍ VLASTNÍ STRÁNKU (W37, 2026-08-31) ═══
    //! Dlouhá hláška se rozloží na DVA řádky (`GlucoBiteDrawFg.labelValue`),
    //! takže tři aktuální chyby zaberou až šest slotů — celý rozpočet stránky.
    //! Do W37 se za ně přidávaly ještě vyřešené a spoléhalo se na to, že je
    //! ořez sebere první. ⛔ Jenže „ořez" znamená `+ N dalsi`, tedy tichý
    //! stav — a ten je v tomhle projektu zakázaný. Vyřešené chyby se proto
    //! kreslí na vlastní stránce („Chyby drive", `drawPastErrors`).
    //! ⛔ Na tuhle stránku patří VÝHRADNĚ to, co platí TEĎ.
    function drawErrors(dc as Graphics.Dc, fetcher as GlucoBiteFetcher,
                        y as Lang.Number, footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var now = Time.now().value();
        var rows = [];   //! co platí TEĎ
        var past = [];   //! co už neplatí — kreslí je `drawPastErrors`

        _gatherErrors(fetcher, now, rows, past);

        if (rows.size() == 0) {
            // ⚠️ Ikona + text jako JEDEN vycentrovaný celek a šířka se MĚŘÍ —
            // stejný vzor jako u hlavního stavu na stránce „Spojeni". Pevné
            // pozice se na užším displeji překryjí.
            var lh = dc.getFontHeight(Graphics.FONT_XTINY);
            var iconR = (lh * 0.3).toNumber();
            if (iconR < 5) { iconR = 5; }
            var okText = "Zadne chyby";
            var tw = dc.getTextWidthInPixels(okText, Graphics.FONT_XTINY);
            var groupW = iconR * 2 + 8 + tw;
            var gx = cx - groupW / 2;
            GlucoBiteDrawFg.checkMark(dc, gx + iconR, y + lh / 2, iconR,
                GlucoBiteDraw.C_IN);
            dc.setColor(GlucoBiteDraw.C_IN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(gx + iconR * 2 + 8, y, Graphics.FONT_XTINY, okText,
                Graphics.TEXT_JUSTIFY_LEFT);
            y += lh + 4;
            // ⭐ Když se nedávno něco stalo, ⛔ nesmí to zmizet bez zmínky —
            // vysvětluje to díru v datech. Podrobnosti (co a kdy) jsou na
            // další stránce, tady stačí ukazatel.
            if (past.size() > 0) {
                return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                    "Nedavno vyresene chyby jsou na dalsi strance.",
                    Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_DIM);
            }
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Posledni odeslani, stahovani i parovani probehly bez chyby.",
                Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_DIM);
        }

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ Stránka 9/19 — ⭐ vyřešené chyby (HISTORIE) ═════════════════════════

    //! Co už neplatí — šedě a s časem („Drive odesilani — pred 20 min: …").
    //!
    //! ⭐ PROČ TO VŮBEC UKAZUJEME. Chyba, která před hodinou byla a teď není,
    //! vysvětlí chybějící kus dat v grafu. Bez ní by vypadal jako závada, která
    //! trvá. ⛔ Zároveň ⛔ NESMÍ vypadat jako současnost — proto šedě, s časem
    //! a se slovem „Drive". Po `PAST_ERROR_TTL_S` (6 h) zmizí úplně.
    //!
    //! Nejvíc řádků: **2 cesty × 2 řádky = 4** (rozpočet 6). ⚠️ Párování tu
    //! není: jeho hlášku ruší sám `GlucoBitePairing` po 30 minutách, takže
    //! „vyřešená" varianta u něj neexistuje.
    function drawPastErrors(dc as Graphics.Dc, fetcher as GlucoBiteFetcher,
                            y as Lang.Number,
                            footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var now = Time.now().value();
        var rows = [];
        var past = [];

        _gatherErrors(fetcher, now, rows, past);

        if (past.size() == 0) {
            // ⚠️ I prázdno se říká slovy — prázdná stránka vypadá jako rozbitá
            // diagnostika. ⛔ A rozlišuje se, jestli teď něco hoří: „nic
            // vyřešeného" při hořící chybě není dobrá zpráva.
            if (rows.size() > 0) {
                return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                    "Zadna vyresena chyba. Aktualni jsou na predchozi strance.",
                    Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_MUTED);
            }
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Za poslednich 6 hodin se nic nepokazilo.",
                Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_DIM);
        }

        y = drawRows(dc, y, footerY, past);
        return _legend(dc, y, footerY, "uz neplati");
    }

    //! Rozdělí chyby na „platí teď" (`rows`) a „už neplatí" (`past`).
    //!
    //! ⭐ JEDNO MÍSTO PRO OBĚ STRÁNKY. Kdyby si každá stránka rozhodovala
    //! sama, rozešly by se — a chyba by se buď ukázala dvakrát, nebo ⛔ ani
    //! jednou. Pravidla „co je ještě aktuální" jsou popsaná v hlavičce
    //! `drawErrors`.
    //!
    //! ⚠️ Pole se předávají a plní na místě (Monkey C je předává odkazem);
    //! vracet dvojici by znamenalo dictionary navíc při každém překreslení.
    function _gatherErrors(fetcher as GlucoBiteFetcher, now as Lang.Number,
                           rows as Lang.Array, past as Lang.Array) as Void {
        // ── Odesílání vzorků a aktivit (`/batch`, případně staré `/data`) ────
        // ⚠️ Chyba BEZ razítka (zbytek po widgetu starším než 1.7.0) se
        // považuje za NEAKTUÁLNÍ a nekreslí se vůbec. Chybějící razítko ⛔
        // nesmí znamenat „platí navěky" — stejné pravidlo jako u `pair_msgat`.
        // Sama se uklidí při nejbližší chybě, která už razítko zapíše.
        var err = num("last_error");
        var errAt = num("last_error_at");
        var sendOk = num("last_send_ok");
        if (err != null && errAt != null) {
            var eAt = errAt as Lang.Number;
            // ⚠️ Lokální ne-null kopie a `>` (ne `>=`): úspěch a chyba ve stejné
            // sekundě znamenají, že chyba byla první — cyklus končí úspěchem.
            var errFresh = (sendOk == null) || (eAt > (sendOk as Lang.Number));
            if (errFresh) {
                rows.add(["Odesilani", fetcher.errorText(err),
                    GlucoBiteDraw.C_HIGH]);
            } else if ((now - eAt) <= PAST_ERROR_TTL_S) {
                past.add(["Drive odesilani", _pastText(fetcher, err, now - eAt),
                    GlucoBiteDraw.C_DIM]);
            }
        }

        // ── Stahování glykémie a IOB (`/current`) ───────────────────────────
        // ⚠️ Aktuálnost tu ⛔ NEROZHODUJE tenhle soubor — `lastError()` vrací
        // kód jen tehdy, když ho nepřebil pozdější úspěch (`GlucoBiteCurrent`).
        var curErr = GlucoBiteInfo.lastError();
        if (curErr != null) {
            rows.add(["Stahovani", fetcher.errorText(curErr),
                GlucoBiteDraw.C_HIGH]);
        } else {
            var oldCur = GlucoBiteInfoFg.lastErrorAny();
            var oldAt = GlucoBiteInfoFg.lastErrorAt();
            if (oldCur != null && oldAt != null) {
                var oAt = oldAt as Lang.Number;
                if ((now - oAt) <= PAST_ERROR_TTL_S) {
                    past.add(["Drive stahovani",
                        _pastText(fetcher, oldCur, now - oAt),
                        GlucoBiteDraw.C_DIM]);
                }
            }
        }

        // Párování něco hlásí, i když token zatím funguje — typicky uživatel
        // zadal nový kód s překlepem. Bez tohohle řádku by to nikde nebylo
        // vidět a v Garmin Connect by trčel kód, který nikdy neprojde.
        //
        // ⭐ TAHLE CESTA SE MAZAT NEMUSÍ — a proto se tu nic nemění.
        // `GlucoBiteInfo.pairStatus()` hlášku zahodí po `MSG_TTL_S` (30 min)
        // a `_activate` / `_onInit(200)` ji ruší při úspěchu. Je to jediný
        // ze tří příznaků, který pravidlo „stav, ne historie" splňoval
        // od začátku. ⛔ Kdo sem sáhne, ať to nejdřív ověří tam.
        var msg = pairMsg();
        if (msg != null) {
            rows.add(["Parovani", msg as Lang.String, GlucoBiteDraw.C_HIGH]);
        }
    }

    //! „pred 20 min: Neni BLE spojeni s telefonem" — vyřešená chyba i s tím,
    //! jak je stará. ⛔ Bez toho času by se od aktuální chyby nedala odlišit,
    //! a přesně o to tu jde.
    //!
    //! ⚠️ Parametr je ZÁMĚRNĚ `Number or Null`, i když sem `null` nechodí:
    //! typový kontroler SDK si `Number or Null` po testu `!= null` nemusí
    //! zúžit a build spadne na „Invalid 'Null' passed as parameter"
    //! (v tomhle projektu ověřená past). `errorText` si `null` ošetří sám.
    function _pastText(fetcher as GlucoBiteFetcher, code as Lang.Number or Null,
                       ageS as Lang.Number) as Lang.String {
        var age = ageS;
        // Přehozené hodiny hodinek by daly záporné stáří. „ted" je nesmysl,
        // ale menší než záporné číslo na displeji.
        if (age < 0) { age = 0; }
        return "pred " + GlucoBiteInfo.fmtAgoShort(age) + ": "
            + fetcher.errorText(code);
    }

    // ═══ Stránky 10/19 až 12/19 — které metriky reálně vracejí data ═════════

    //! Vykreslí metriky JEDNÉ skupiny (`GlucoBiteProbe.G_SENSOR` / `G_DAILY` /
    //! `G_DAILY2`). ⚠️ Metrika bez skupiny se ⛔ nevykreslí NIKDE — kdo do
    //! sondy přidá další, musí ji zařadit a přepočítat, že se stránka vejde.
    //!
    //! ═══ 🟡 POŘADÍ ODPOVĚDÍ JE OPRAVENÉ (2026-08-27) ═══
    //! Dřív se ptalo `api → sample → cursor`, takže metrika, jejíž `has`
    //! neseděl, dostala ČERVENĚ „API nema" bez ohledu na to, že data
    //! prokazatelně chodila. Přesně tak vznikl falešný poplach „Dech: API nema"
    //! ve chvíli, kdy v produkční databázi ležela respirace stará 4 minuty.
    //!
    //! ⭐ Nově se ptáme od NEJSILNĚJŠÍHO DŮKAZU:
    //!   1. **kurzor** — server metriku POTVRDIL, že ji má → čas, zeleně.
    //!      ⛔ Tohle přebíjí všechno ostatní: data tečou, tečka.
    //!   2. **vzorek** — hodinky hodnotu mají, ale server ji ještě nepotvrdil.
    //!   3. **API**    — cesta na tomhle modelu vůbec není → POZNÁMKA, ⛔ ne
    //!      červená chyba. Není co spravovat a uživatel s tím nic neudělá.
    //!   4. jinak: hodinky metriku neměří → to je skutečný problém (oranžová).
    //!
    //! ═══ ⚪ TŘI STAVY, NE DVA (W-01/W-02/W-04, rozbor wearables 2026-09-09) ═══
    //! Bod 4 nahoře byl ŠPATNĚ a bod 2 byl NEÚPLNÝ. Majitel SpO₂ ⛔ vůbec
    //! neměří — a 10/19 přesto svítilo oranžově `SpO2 neodeslano`, trvale,
    //! protože v `SensorHistory` ležel jeden vzorek z doby, kdy SpO₂ zapnuté
    //! bylo. Sběr ho nikdy nepřečte (okno 2 h) a server by ho odmítl (48 h),
    //! takže „neodeslano" tvrdilo, že máme co posílat — ⛔ a neměli jsme.
    //! ⚠️ Trvale oranžový řádek nad stavem, který je v pořádku, je TRÉNINK
    //! IGNOROVAT ORANŽOVOU (pravidlo projektu).
    //!
    //! ⭐ Rozhoduje STÁŘÍ vzorku (`sampleAt` ze sondy) proti stropu, který
    //! server skutečně přijme (`GlucoBiteCursors.MAX_SAMPLE_AGE_S` = 48 h):
    //!   ✅ „mám a teče"    — kurzor ≤ 48 h → čas, zeleně (jako dřív)
    //!   ⛔ „mám a NETEČE"  — čerstvý vzorek (≤ 48 h), ale server ho nepotvrdil
    //!                       (kurzor `null` NEBO starší než 48 h) → `neodeslano`
    //!                       oranžově. ⭐ Teď je to PRAVDA: je co poslat.
    //!   ⚪ „NEMÁM"         — žádný čerstvý vzorek (starý spot-check, nebo nic)
    //!                       → `nemeri se` ŠEDĚ. Volba uživatele (SpO₂ vypnuté
    //!                       v hodinkách), ⛔ ne závada. Není co spravovat.
    //!   ➖ bez API         — `nepodporovano` šedě (beze změny)
    //! W-04: kurzor starší než 48 h už ⛔ není „zeleně navždy" — metrika
    //! potvrzená v červnu a od té doby nic je buď ⛔ (vzorek je, neodchází),
    //! nebo ⚪ (hodinky ji přestaly měřit). Obojí se pozná ze `sampleAt`.
    //! ⛔ Práh je jen 48 h, ⛔ ne 6 h: SpO₂ se měří jednou za noc a klidový tep
    //! je sedmidenní průměr — kratší práh by oranžově blikal ve zdravém stavu.
    function drawMetrics(dc as Graphics.Dc, metrics as Lang.Array or Null,
                         group as Lang.String,
                         y as Lang.Number, footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        // ⚠️ 1.17.0: `tinyH` odsud zmizelo — legenda se kreslí přes `_legend()`,
        // které si výšku i šířku měří samo (viz konec funkce).
        var now = Time.now().value();
        // ⭐ Strop stáří, který server ještě přijme — jediný práh pro „čerstvý".
        var freshS = GlucoBiteCursors.MAX_SAMPLE_AGE_S;

        if (metrics == null || metrics.size() == 0) {
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Sondu se nepodarilo spustit.", Graphics.FONT_XTINY,
                w - 2 * pad, GlucoBiteDraw.C_HIGH);
        }

        var src = metrics as Lang.Array;
        var rows = [];
        for (var i = 0; i < src.size(); i += 1) {
            var m = src[i] as Lang.Dictionary;
            // ⚠️ Lokální NE-NULL kopie a teprve pak `equals` — v tomhle projektu
            // ověřená past typového kontroleru SDK (viz `pairMsg` níž).
            var g = m["group"];
            if (!(g instanceof Lang.String)) { continue; }
            var gs = g as Lang.String;
            if (!gs.equals(group)) { continue; }

            var api = m["api"] as Lang.Boolean;
            var cursor = m["cursor"];
            var sampleAt = m["sampleAt"];

            // ⭐ „Čerstvý" = server by ho ještě přijal (≤ 48 h). Přehozené
            // hodiny (vzorek „z budoucna") se berou jako čerstvé — stáří < 0.
            // ⚠️ `instanceof`, ⛔ ne `!= null`: typový kontroler SDK si
            // `Number or Null` po testu na null nezúží (ověřená past).
            var cursorFresh = (cursor instanceof Lang.Number)
                && (now - (cursor as Lang.Number)) <= freshS;
            var sampleFresh = (sampleAt instanceof Lang.Number)
                && (now - (sampleAt as Lang.Number)) <= freshS;

            var text = "";
            var color = GlucoBiteDraw.C_IN;
            if (cursorFresh) {
                // ✅ NEJSILNĚJŠÍ DŮKAZ: server tuhle metriku prokazatelně má.
                text = GlucoBiteInfo.fmtAgoShort(now - (cursor as Lang.Number));
                color = GlucoBiteDraw.C_IN;
            } else if (sampleFresh) {
                // ⛔ Hodnotu MÁME (a je odeslatelná), ale server ji nepotvrdil
                // — buď nikdy, nebo naposledy před víc než 48 h (W-04).
                // ⭐ Tohle je jediný stav, kde „neodeslano" mluví pravdu.
                text = "neodeslano";
                color = GlucoBiteDraw.C_HIGH;
            } else if (!api) {
                // ➖ POZNÁMKA, NE CHYBA. Tenhle model tu cestu nemá — není co
                // spravovat. Červená by tu byla falešný poplach a vycvičila by
                // uživatele ignorovat i tu pravdivou.
                // ⚠️ Text je KRÁTKÝ schválně — vejde se i vedle nejdelšího
                // popisku („Klidovy tep") na užším kulatém displeji.
                text = "nepodporovano";
                color = GlucoBiteDraw.C_DIM;
            } else {
                // ⚪ Cesta existuje, ale žádný ČERSTVÝ vzorek: hodinky metriku
                // neměří (SpO₂ vypnuté, starý spot-check). Volba uživatele,
                // ⛔ ne závada ⇒ ŠEDĚ. Dřív oranžové „bez vzorku" / falešné
                // „neodeslano" (viz hlavička funkce). 9 znaků, vejde se.
                text = "nemeri se";
                color = GlucoBiteDraw.C_DIM;
            }
            rows.add([m["label"] as Lang.String, text, color]);
        }

        if (rows.size() == 0) {
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Zadna metrika teto skupiny.", Graphics.FONT_XTINY,
                w - 2 * pad, GlucoBiteDraw.C_MUTED);
        }

        y = drawRows(dc, y, footerY, rows);

        // ═══ 🔴⭐⭐ TAHLE LEGENDA BYLA UŘÍZNUTÁ Z OBOU STRAN (1.17.0) ════════
        //
        // 🔴 CO BYLO ŠPATNĚ. Do 1.16.0 se tu kreslilo natvrdo:
        //     `dc.drawText(cx, y, FONT_XTINY, "cas = potvrzeno serverem", …)`
        // ⛔ Žádné `fitText`, ⛔ žádné měření šířky. Text se vycentroval a co
        // přeteklo, to se ⛔ prostě neukázalo. Na fotkách z Venu Sq 2 ze
        // 7. 9. 2026 (stránky 10/19, 11/19 i 12/19) je vidět
        // `:as = potvrzeno serverem` — ⛔ chybí první písmeno **i poslední**.
        // ⭐ Všechny ostatní legendy v souboru jdou přes `_legend()`, které
        // text měří — a ty jsou na týchž fotkách v pořádku. Rozdíl byl přesně
        // v tom, jestli se měří, nebo ne.
        //
        // ⭐ DVĚ ZMĚNY, OBĚ POTŘEBA:
        //   1. jde to přes `_legend()` ⇒ ⭐ na žádném modelu už to ⛔ nemůže
        //      tiše přetéct (na kulatém fēnixu je tenhle řádek ještě užší),
        //   2. text je KRATŠÍ. Komentář o 280 řádků níž (`drawActivityLosses`)
        //      říká: *„na Venu Sq 2 se do řádku vejde jen ~20 znaků"*.
        //      `cas = potvrzeno serverem` má **24**. ⭐ `cas = potvrzeno` má
        //      **15** — a legendy, které přes `_legend()` prošly a vešly se
        //      (`vse od instalace` 16, `za dobu mereni` 14), to potvrzují.
        // ⛔ Slovo „serverem" se tím ztratilo. ⭐ Je to přijatelné: na téže
        // stránce stojí u nepotvrzených metrik `neodeslano`, takže „potvrzeno"
        // ⛔ nemá na koho jiného ukazovat. ⛔ Zmenšovat kvůli tomu písmo ⛔ ne
        // (pravidlo z hlavičky souboru).
        // ⭐ A `_legend()` od 1.17.0 ZAPÍŠE, když musel řezat — stránka
        // „Zdravi" to pak ukáže. Do 1.16.0 o šířce ⛔ nikdo nevěděl nic.
        return _legend(dc, y, footerY, "cas = potvrzeno");
    }

    // ═══ Stránka 13/19 — aktivity: STAV ═════════════════════════════════════

    //! Tréninky: jestli se vůbec sledují, co čeká ve frontě — a ⭐ **co dělal
    //! poslední sken historie**.
    //!
    //! ═══ 🔴 PROČ TU PŘIBYLO „Prohledano" A „Nove/prijato" ══════════════════
    //! Na reálném Venu Sq 2 svítilo „Neuplna akt. 103", „Posledni akt. zadna",
    //! „Akt. ve fronte 0" — a v serverové tabulce nula řádků. Z toho se dalo
    //! poznat, že se něco zahazuje, ale ⛔ **NE PROČ**. Dva řádky níž na to
    //! odpovídají bez serveru a bez logů (`Nove/prijato` = kolik položek bylo
    //! za kurzorem / kolik z nich prošlo):
    //!
    //!   `Prohledano = nejde otevrit` → historie není přístupná
    //!                                  (oprávnění / model)
    //!   `Prohledano = 0`             → historie je prázdná
    //!   `Prohledano > 0`, `0/0`      → všechno už je potvrzené, NEBO je
    //!                                  špatně kurzor / okno stáří
    //!   `Nove/prijato = 5/0` ČERVENĚ → padá VALIDACE POLÍ; **které pole,
    //!                                  je na stránce 14/19**
    //!   `Nove/prijato = 1/0 kratke` ŠEDĚ → ⭐ **⛔ NENÍ TO ZÁVADA** (W31):
    //!                                  v historii je jen položka kratší než
    //!                                  minuta, kterou by server odmítl taky.
    //!                                  „Nebylo co poslat" ⛔ nesmí vypadat
    //!                                  jako porucha — poplach bez závady je
    //!                                  pořád lež o stavu.
    //!
    //! ⭐ Jsou to hodnoty POSLEDNÍHO CYKLU (přepisují se), ⛔ ne počítadla.
    //! Proto v popisku není „celkem" — a proto z nich jde číst současnost.
    //!
    //! Nejvíc řádků: **5**, tedy PŘESNĚ NA HRANĚ doporučeného maxima (rozpočet
    //! Venu Sq 2 je 6, doporučení je 5 — viz hlavička souboru). Proto se
    //! „za kurzorem" a „přijato" vešly do JEDNOHO řádku a proto tu ⛔ není
    //! legenda. ⛔ Kdo sem přidá šestý řádek, ať ho dá na stránku 14/19 —
    //! tady už by vyrobil `+ 1 dalsi`.
    function drawActivities(dc as Graphics.Dc, y as Lang.Number,
                            footerY as Lang.Number) as Lang.Number {
        var now = Time.now().value();
        var rows = [];

        // ⭐ `act_reg_ok` = ÚSPĚCH registrace probuzení na konci aktivity,
        // ne příznak selhání. `has` na neexistující metodu vrací tiše `false`,
        // takže „nezaregistrovalo se" by se jinak nikde neprojevilo.
        var regOk = num("act_reg_ok");
        rows.add(["Konec aktivity", regOk == null ? "nesleduje se" : "sleduje se",
            regOk == null ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_IN]);

        var lastAct = num("cur_activity");
        rows.add(["Posledni akt.",
            lastAct == null
                ? "zadna"
                : GlucoBiteInfo.fmtAgoShort(now - (lastAct as Lang.Number)),
            lastAct == null ? GlucoBiteDraw.C_MUTED : GlucoBiteDraw.C_TEXT]);

        var actPending = 0;
        try { actPending = GlucoBiteInfoFg.activitiesPending(); } catch (e) {}
        rows.add(["Akt. ve fronte", actPending.toString(),
            GlucoBiteDraw.C_TEXT]);

        // ── ⭐ Poslední sken historie ───────────────────────────────────────
        var scanned = num("act_scan_n");
        var scanText = "jeste nebezel";
        var scanColor = GlucoBiteDraw.C_HIGH;
        if (scanned != null) {
            var sc = scanned as Lang.Number;
            if (sc < 0) {
                // ⛔ Historie nejde otevřít — chybějící oprávnění nebo model,
                // který `getUserActivityHistory` nemá. To je skutečná závada.
                scanText = "nejde otevrit";
                scanColor = GlucoBiteDraw.C_LOW;
            } else {
                scanText = sc.toString();
                scanColor = (sc == 0) ? GlucoBiteDraw.C_HIGH : GlucoBiteDraw.C_TEXT;
                // ═══ ⭐⭐ W38: „N hotovo" = POZITIVNÍ DŮKAZ, ⛔ ne ticho ══════
                // Do W38 se položka, kterou server podle kurzoru UŽ MÁ,
                // přeskakovala bez jediného čísla. Stav „všechno je odeslané"
                // a stav „kurzor přeskočil něco neodeslaného" proto vypadaly
                // na displeji STEJNĚ — obojí `Prohledano N` + `0/0`.
                // ⭐ Když `hotovo == Prohledano`, je `0/0` doložená odpověď
                // „v historii není nic, co by server neměl".
                // ⚠️ Hodnota je krátká schválně: `labelValue` popisek při
                // nedostatku místa zkracuje („Prohledan…"), ⛔ nezalamuje.
                // ⚠️ Tvar podmínky je OPSANÝ z `Trvani mimo` níž (`lenN != null
                // && lenN > 0` → `lenN.toString()`), protože ten se v tomhle
                // projektu ⭐ prokazatelně přeloží. ⛔ Nepřepisovat na
                // `(oldN as Lang.Number)` — typový kontrolor SDK se tu chová
                // jinak, než by člověk čekal, a ověřit to tu nejde.
                var oldN = num("act_old_n");
                if (oldN != null && oldN > 0) {
                    scanText = scanText + ", " + oldN.toString() + " hotovo";
                }
            }
        }
        rows.add(["Prohledano", scanText, scanColor]);

        // ⭐⭐ TENHLE ŘÁDEK JE TA ODPOVĚĎ. „Nove/prijato = 5/0" znamená, že
        // hodinky tréninky VIDÍ a widget je zahazuje — a stránka 14/19 rovnou
        // řekne, na kterém poli.
        //
        // ⚠️ ZÁMĚRNĚ JEDEN ŘÁDEK, ⛔ ne dva. Rozpočet stránky na Venu Sq 2 je
        // ~6 řádků a přesně jeho překročení vyrobilo `+ 2 dalsi`, kvůli
        // kterému se dnes stránky dělí. Dvě čísla, která se stejně čtou jen
        // spolu, se vejdou vedle sebe.
        // ═══ ⭐⭐ ČERVENÁ JEN NA SKUTEČNOU ZÁVADU (opraveno W31) ════════════
        //
        // 🔴 CO BYLO ŠPATNĚ. Řádek svítil červeně vždy, když `nove > 0`
        // a `prijato == 0`. Na reálných hodinkách tak bylo **červené `1/0`**
        // ve chvíli, kdy v historii ležela jediná 33sekundová položka —
        // tedy stav, kdy všechno funguje a **jen není co poslat**. Poplach
        // bez závady je pořád lež o stavu, jen opačným směrem než ticho.
        //
        // ⭐ ROZLIŠENÍ: `act_short_n` říká, kolik z těch nepřijatých spadlo
        // na neškodný důvod (trvání mimo ⟨60 s, 24 h⟩ — server takové odmítá
        // taky, viz `GlucoBiteActivities.MIN_DURATION_S`). Když to vysvětluje
        // VŠECHNY, není co hlásit.
        //   `1/0` šedě + „kratke"  → v historii je jen půlminutová položka;
        //                            ⛔ NENÍ to závada
        //   `5/0` červeně          → tréninky vidíme a padá VALIDACE POLÍ;
        //                            které pole, řekne stránka 14/19
        // ⛔ NEZVYŠOVAT kvůli tomu `MIN_DURATION_S`. Kratší záznam server
        // odmítne (`activity_bad_duration`) a nikdy by neposunul kurzor.
        var newN = num("act_new_n");
        var okN = num("act_ok_n");
        var shortN = num("act_short_n");
        var pairText = (newN == null ? "?" : newN.toString())
            + "/" + (okN == null ? "?" : okN.toString());
        var pairColor = GlucoBiteDraw.C_TEXT;
        if (okN != null && newN != null
                && (okN as Lang.Number) == 0 && (newN as Lang.Number) > 0) {
            // ⚠️ `shortN == null` = starší instalace, která to ještě
            // nezapisovala → chováme se jako dřív (červeně). Chybějící údaj
            // ⛔ nesmí sám o sobě něco umlčet.
            var explained = (shortN != null)
                && ((shortN as Lang.Number) >= (newN as Lang.Number));
            if (explained) {
                // ⭐ „Nebylo co poslat" — normální stav, ⛔ ne porucha.
                // Důvod je v textu, aby se nemuselo přepínat na 14/19.
                pairText = pairText + " kratke";
                pairColor = GlucoBiteDraw.C_MUTED;
            } else {
                // Vidíme nové aktivity a ani jedna neprojde → skutečná závada.
                pairColor = GlucoBiteDraw.C_LOW;
            }
        }
        rows.add(["Nove/prijato", pairText, pairColor]);

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ Stránka 14/19 — aktivity: CHYBĚJÍCÍ POLE ══════════════════════════

    //! ⭐ Rozpad „proč se aktivita nezařadila", po jednotlivých polích.
    //!
    //! ⛔ VŠECHNO NA TÉHLE STRÁNCE (i na navazující „Aktivity 3") JSOU
    //! POČÍTADLA ZA CELOU DOBU INSTALACE. Nikdy se nenulují (kromě
    //! odpárování), takže neodpovídají na „je to rozbité teď?", ale na „stalo
    //! se to někdy?". Proto je dole legenda — ⚠️ nahrazuje slovo „celkem"
    //! u popisků, které by se jinak nevešly na jeden řádek a `labelValue`
    //! by je rozlomil na dva.
    //!
    //! ═══ ⭐⭐ ŽÁDNÁ ČERVENÁ — TOHLE JE HISTORIE (W37, 2026-08-31) ═══════════
    //! 🔴 CO BYLO ŠPATNĚ. `Trvani mimo` svítilo na reálném Venu Sq 2 ČERVENĚ
    //! („313 (33s)") a bude svítit **navždy**: v historii hodinek leží jediná
    //! 33sekundová položka, kterou validace při každém skenu oprávněně zahodí.
    //! Je to tedy stav, kdy **všechno funguje správně** a udělat se s tím ⛔
    //! nedá nic. ⚠️ Sekce „Nove/prijato" na předchozí stránce kvůli témuž
    //! záznamu ve W35 správně zešedivěla — tenhle řádek zůstal červený,
    //! takže dvě místa o TÉŽE věci tvrdila každé něco jiného.
    //!
    //! ⭐ NOVÉ PRAVIDLO: **kumulativní počítadlo ⛔ NIKDY není červené ani
    //! oranžové.** Poplach patří výhradně STAVU, se kterým jde něco udělat —
    //! ten je na stránce „Aktivity" (`Nove/prijato`, `Prohledano`) a umí
    //! zhasnout. Závažnost se tady pozná z toho, jestli číslo **roste**
    //! (legenda dole to říká nahlas), ⛔ ne z barvy. Červená u něčeho
    //! normálního a neopravitelného je falešný poplach — a ten uživatele
    //! za pár dní naučí ignorovat i tu pravdivou.
    //!
    //! ⚠️ Historie se prochází každý sken, takže jedna trvale nečitelná
    //! položka přidá +1 při každém průchodu. Čísla jsou proto spíš RYCHLOST
    //! než počet — zajímavé je, jestli **rostou**.
    //!
    //! ⚠️ Nulové řádky se ZÁMĚRNĚ nekreslí. V pořádku fungující widget tu má
    //! jediný řádek („Videno") — a to je správná odpověď.
    //!
    //! ⚠️⚠️ ROZPOČET (W37): dřív tu bylo definováno OSM řádků proti rozpočtu 6
    //! s vysvětlením, že se důvody „v praxi vylučují". ⛔ To je spoléhání na
    //! shodu okolností, ne rozpočet — a přesně takhle se `+N dalsi` vrací.
    //! Nově jsou to **čtyři + legenda** a zbytek je na „Aktivity 3"
    //! (`drawActivityQueue`). ⛔ Kdyby se tu přesto objevilo `+ N dalsi`,
    //! ⛔ NEZMENŠOVAT písmo — rozdělit.
    function drawActivityLosses(dc as Graphics.Dc, y as Lang.Number,
                                footerY as Lang.Number) as Lang.Number {
        var rows = [];

        // ═══ ⭐⭐ W38: „Videno" → „Zarazeno" — POPISEK LHAL ══════════════════
        // 🔴 `act_seen_n` se zvyšuje VÝHRADNĚ v okamžiku, kdy aktivita spadne
        // DO FRONTY (`GlucoBiteActivities.collect`, `_bump(SEEN_COUNT_KEY,
        // added)`). ⛔ NENÍ to „kolik aktivit hodinky v historii viděly".
        // Majitel měl v historii dvě aktivity a četl tu `Videno 1` — a vyvodil
        // z toho, že se jedna ztratila. Ve skutečnosti to číslo říkalo
        // „jednu jsem zařadil k odeslání", což byla pravda a nebyla to závada.
        // ⭐ Popisek, který svádí ke špatnému závěru, je stejná lež o stavu
        // jako chybějící údaj — jen se hůř hledá.
        var seen = num("act_seen_n");
        rows.add(["Zarazeno", seen == null ? "0" : seen.toString(),
            GlucoBiteDraw.C_MUTED]);

        // ⭐ W30: rozpad podle POLE, které chybělo. Bez něj se u předchozí
        // verze vědělo jen „103 neúplných" a nešlo poznat, které pole zlobí.
        //
        // ═══ ⭐ „Bez casu" JE ŠEDĚ, ⛔ NE ČERVENĚ (W35, 2026-08-31) ══════════
        // ⚠️ `UserProfile.UserActivity.startTime` je v dokumentaci
        // **`Time.Moment or Null`** — `null` je tedy LEGITIMNÍ stav záznamu
        // (přerušený/nedokončený zápis, ručně přidaná položka), ⛔ ne porucha
        // widgetu ani hodinek.
        //
        // ⛔ ZACHRÁNIT SE TO NEDÁ a ⛔ ani nesmí. `start_ts` je JEDINÝ klíč
        // idempotence na serveru (`user_id, device_id, start_ts`) A ZÁROVEŇ
        // kurzor. Dopočítat ho z čehokoli jiného (z `now`, z trvání) by
        // znamenalo VYMYSLET čas tréninku a poslat ho do lékařských dat —
        // tenhle projekt vymýšlení hodnot zakazuje, a tady by to navíc rozbilo
        // idempotenci (tentýž trénink by se uložil při každém skenu znovu).
        // ⭐ Zahodit je tedy JEDINÁ správná odpověď; počítadlo zůstává, aby
        // bylo vidět, KOLIK toho tak přichází — ale poplach z toho ⛔ nedělá.
        // ⚠️ Kdyby tohle číslo rostlo stejným tempem jako `Prohledano`
        // (tj. každý sken), ⭐ TEPRVE PAK je to nález: znamenalo by to, že
        // `item.startTime` vyhazuje výjimku, ⛔ ne že v historii leží jeden
        // pokažený záznam.
        //
        // ═══ ⭐⭐ W38: „(ted N)" — JEDNO ČÍSLO UŽ NESTAČILO ═══════════════════
        // 🔴 Majitel nad `Bez casu 5` napsal: *„to je divný, že 5 nemá čas —
        // aktivity by tam měly být dvě."* Rozpor byl ZDÁNLIVÝ: historie se
        // prochází při KAŽDÉM skenu, takže JEDNA nečitelná položka přidá +1
        // pokaždé. „5" tedy nikdy neznamenalo pět aktivit, znamenalo pět
        // PRŮCHODŮ — a ⛔ z jednoho kumulativního čísla se to poznat nedalo.
        // ⭐ Závorka je stav POSLEDNÍHO SKENU:
        //     `5 (ted 0)` = stalo se to pětkrát kdysi, ⛔ teď se to neděje
        //     `5 (ted 2)` = děje se to TEĎ a jde o dvě položky historie
        // ⚠️ `(ted 0)` se kreslí i při nule — ⛔ právě ta nula je ta odpověď
        //    („neděje se to"), a mlčení by zase nechalo hádat.
        var stN = num("act_sk_st");
        if (stN != null && stN > 0) {
            var stText = stN.toString();
            var stNow = num("act_st_n");
            if (stNow != null) {
                stText = stText + " (ted " + stNow.toString() + ")";
            }
            rows.add(["Bez casu", stText, GlucoBiteDraw.C_MUTED]);
        }
        // ⚠️ ŠEDĚ od W37 (dřív červeně). Je to počítadlo od instalace, tedy
        // historie — a ta se ⛔ nebarví na poplach. Kdyby `duration` opravdu
        // přestalo být čitelné, poroste to při KAŽDÉM skenu a pozná se to
        // z čísla, ⛔ ne z barvy (viz legenda dole).
        _lossRow(rows, "Bez trvani", "act_sk_du", GlucoBiteDraw.C_MUTED);

        // ⚠️ K počtu se přilepí POSLEDNÍ ZAMÍTNUTÁ HODNOTA. Kdyby trvání
        // chodilo v jiné jednotce, „12 (45s)" nebo „12 (2700000s)" to prozradí
        // hned — a to je jediný způsob, jak se to z hodinek dozvědět.
        //
        // ⭐⭐ TENHLE ŘÁDEK BYL TEN FALEŠNÝ POPLACH (W37). „313 (33s)" červeně
        // = jediná 33sekundová položka v historii, kterou validace odmítá
        // SPRÁVNĚ (`MIN_DURATION_S` = 60 s; server by ji odmítl taky).
        // ⛔ NEZVYŠOVAT kvůli tomu `MIN_DURATION_S` — kratší záznam by server
        // odmítl (`activity_bad_duration`) a kurzor by se nikdy neposunul.
        // ⭐ Správná odpověď je ŠEDÁ: nic se neděje a udělat se nedá nic.
        // Závorka s hodnotou zůstává — ta je tu ta informace.
        var lenN = num("act_sk_len");
        if (lenN != null && lenN > 0) {
            var lenText = lenN.toString();
            var badDur = num("act_sk_dv");
            if (badDur != null) {
                lenText = lenText + " (" + badDur.toString() + "s)";
            }
            rows.add(["Trvani mimo", lenText, GlucoBiteDraw.C_MUTED]);
        }

        y = drawRows(dc, y, footerY, rows);
        // ⚠️ Text je KRÁTKÝ schválně — na Venu Sq 2 se do řádku vejde jen
        // ~20 znaků a `fitText` by delší legendu usekl tečkou. Vysvětlení
        // („zajímavé je, jestli roste") patří do komentáře, ⛔ ne na displej.
        return _legend(dc, y, footerY, "vse od instalace");
    }

    // ═══ Stránka 15/19 — aktivity: SPORT, VZDÁLENOST A FRONTA ═══════════════

    //! Zbytek počítadel k aktivitám: co dorazilo chudší a co čeká ve frontě.
    //!
    //! ⭐ PROČ VLASTNÍ STRÁNKA (W37): osm počítadel na jedné stránce se
    //! vešlo jen díky předpokladu, že se důvody navzájem vylučují. To není
    //! rozpočet, to je naděje — a přesně takhle se `+N dalsi` vrací potřetí.
    //!
    //! ⛔ Taky VŠECHNO HISTORIE od instalace → ⛔ žádná červená, jen legenda.
    //! Nejvíc řádků: **4 + legenda = 5** (rozpočet 6).
    //!
    //! ⚠️ Nulové řádky se nekreslí, takže zdravý widget tu má prázdno —
    //! a to se ⭐ říká nahlas, ⛔ nenechává se na prázdné obrazovce.
    function drawActivityQueue(dc as Graphics.Dc, y as Lang.Number,
                               footerY as Lang.Number) as Lang.Number {
        var w = dc.getWidth();
        var cx = w / 2;
        var pad = GlucoBiteDrawFg.basePad(dc);
        var rows = [];

        // ⚠️ Aktivita bez sportu se od W30 **posílá** (doplní se
        // `SPORT_GENERIC`). Není to ztráta, jen chudší záznam — o důvod víc,
        // proč to nemá být barevné.
        _lossRow(rows, "Bez sportu", "act_sport0", GlucoBiteDraw.C_MUTED);
        _lossRow(rows, "Bez vzdal.", "act_dist_drop", GlucoBiteDraw.C_MUTED);

        // ⚠️ „Odlozeno" NENÍ ztráta — fronta bere nejstarší dvacítku a zbytek
        // přijde na řadu v dalším cyklu. Během doháněcí vlny to poroste.
        _lossRow(rows, "Odlozeno", "act_q_defer", GlucoBiteDraw.C_MUTED);

        // ⛔ Tohle by od W30 mělo zůstat na nule navždy. Když poroste, zahazuje
        // aktivity ještě někdo další — viz `GlucoBiteActivities.QUEUE_DROP_KEY`.
        // ⚠️ ŠEDĚ (W37): i tak je to historie. Že je to nález, se pozná z toho,
        // že řádek vůbec EXISTUJE (nulové se nekreslí) a že číslo roste.
        _lossRow(rows, "Zahozeno", "act_q_drop", GlucoBiteDraw.C_MUTED);

        if (rows.size() == 0) {
            return GlucoBiteDrawFg.centeredParagraph(dc, cx, y,
                "Nic se neodkladalo ani nezahazovalo.",
                Graphics.FONT_XTINY, w - 2 * pad, GlucoBiteDraw.C_DIM);
        }

        y = drawRows(dc, y, footerY, rows);
        // ⚠️ Text je KRÁTKÝ schválně — na Venu Sq 2 se do řádku vejde jen
        // ~20 znaků a `fitText` by delší legendu usekl tečkou. Vysvětlení
        // („zajímavé je, jestli roste") patří do komentáře, ⛔ ne na displej.
        return _legend(dc, y, footerY, "vse od instalace");
    }

    //! Řádek počítadla, který se kreslí JEN při nenulové hodnotě.
    //! ⚠️ Nulové počítadlo není informace, ale šum — a šum bere místo tomu,
    //! co informace je.
    //! ⚠️ Parametr `color` zůstal, i když dnes všichni volající posílají
    //! `C_MUTED`: až bude potřeba odlišit STAV od HISTORIE, ať se to dá udělat
    //! na jednom místě. ⛔ Kdo sem pošle `C_LOW`, ať si přečte pravidlo barev
    //! v hlavičce souboru.
    function _lossRow(rows as Lang.Array, label as Lang.String,
                      key as Lang.String, color as Lang.Number) as Void {
        var v = num(key);
        if (v == null || v <= 0) { return; }
        rows.add([label, v.toString(), color]);
    }

    //! Vysvětlivka pod řádky (šedě, na střed). Kreslí se, jen když na ni
    //! zbylo místo — ⛔ nikdy přes patičku.
    //! ⚠️ Legenda se do rozpočtu stránky POČÍTÁ jako plnohodnotný řádek
    //! (a delší text jako dva).
    //!
    //! ⭐⭐ 1.17.0: KDYŽ MUSÍ ŘEZAT, ⭐ ŘEKNE TO. `fitText` sice zaručí, že text
    //! ⛔ nepřeteče mimo displej — ⛔ ale useknutá legenda je pořád ztracená
    //! informace, a do 1.16.0 o ní ⛔ nikdo nevěděl. Viz `_noteWidthCut`.
    function _legend(dc as Graphics.Dc, y as Lang.Number,
                     footerY as Lang.Number, text as Lang.String) as Lang.Number {
        var lh = dc.getFontHeight(Graphics.FONT_XTINY);
        if (y + lh > footerY) { return y; }
        var pad = GlucoBiteDrawFg.inset(dc, y, lh, GlucoBiteDrawFg.basePad(dc));
        var w = dc.getWidth();
        var shown = GlucoBiteDraw.fitText(dc, text, Graphics.FONT_XTINY,
            w - 2 * pad);
        // ⭐ Porovnání s původním textem je celá detekce — ⛔ žádné druhé
        // měření, ⛔ žádná změna v `GlucoBiteDraw` (ten se nahrává i do glance
        // a nesmí ztloustnout).
        if (!shown.equals(text)) { _noteWidthCut(); }
        dc.setColor(GlucoBiteDraw.C_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, y, Graphics.FONT_XTINY, shown,
            Graphics.TEXT_JUSTIFY_CENTER);
        return y + lh;
    }

    // ═══ Stránka 16/19 — zařízení (KDO A CO) ════════════════════════════════

    //! ⚠️ Tahle stránka je jediné místo, kde se na hodinkách dá zjistit VERZE
    //! widgetu a model. Bez toho se testovací zpětná vazba nedá zařadit
    //! („nefunguje mi to" — ve které verzi?).
    //!
    //! ═══ 🔴 TADY SE `+ 2 dalsi` OBJEVILO NAPOSLED (W37, 2026-08-31) ═══
    //! Fotka z Venu Sq 2: `Verze` · `Glance` · `Glance sit` · `Timer` · `Model`
    //! · **`+ 2 dalsi`** — schovaly se `Displej` a `Connect IQ`. Sedm řádků
    //! proti rozpočtu ŠEST (komentář tu roky sliboval „~9", což byl omyl —
    //! dopočet je v hlavičce souboru).
    //!
    //! ⭐ ROZDĚLENO PODLE OTÁZKY, NA KTEROU STRÁNKA ODPOVÍDÁ, ⛔ ne napůl:
    //!   * „Zarizeni" (tady) = **CO to je** — verze, model, displej, Connect IQ.
    //!     Statické údaje, které se nemění a opisují se do hlášení o chybě.
    //!   * „Zdravi" (`drawHealth`) = **FUNGUJE TO** — glance, síť z glance,
    //!     timer sběru, vejde se všechno na stránky. Samé pojistky, které
    //!     se čtou dohromady a každá umí zhasnout.
    //!
    //! Nejvíc řádků: **5** (strop 5, měřený rozpočet Venu Sq 2 je 6).
    //! ⚠️ W40 přidal `Ovladani` (4 → 5) — ⛔ stránka je tím NA STROPU
    //! a další řádek sem už nepatří. Kdo bude potřebovat šestý, ⛔ ať
    //! nezmenšuje písmo ani nezavádí rolování — ⭐ ať stránku rozdělí.
    function drawDevice(dc as Graphics.Dc, y as Lang.Number,
                        footerY as Lang.Number) as Lang.Number {
        var rows = [];

        rows.add(["Verze", WIDGET_VERSION, GlucoBiteDraw.C_TEXT]);

        var model = "?";
        try { model = GlucoBitePairing.deviceModel(); } catch (e) {}
        rows.add(["Model", model, GlucoBiteDraw.C_MUTED]);

        rows.add(["Displej", displayInfo(dc), GlucoBiteDraw.C_MUTED]);

        // ⭐⭐ W40: JAK SE TOHLE ZAŘÍZENÍ DÁ OVLÁDAT.
        // ⚠️ Majitel fēnix 8 NEMÁ — jediný důkaz o tom, co widget na kulatých
        // hodinkách vidí, je FOTKA téhle stránky od testera. Tvar displeje
        // (`Displej`) na ní už je; ⛔ chybělo to druhé, kvůli čemu se W39/W40
        // vůbec dělaly — jestli má uživatel dotyk, nebo jen tlačítka.
        // ⭐ Zodpoví to otázku, na kterou se z dokumentace odpovědět NEDÁ:
        // `isTouchScreen` je podle Garminu *„has a touch screen AND it is
        // enabled in settings"*, takže tester s vypnutým dotykem uvidí
        // „jen tlacitka" i na hodinkách, které dotyk fyzicky mají.
        // ⚠️ Rozpočet: stránka tím jde ze 4 řádků na PĚT (strop je 5, měřený
        // rozpočet Venu Sq 2 je 6) — ⛔ víc sem už nepřidávat, viz hlavička.
        rows.add(["Ovladani", inputInfo(), GlucoBiteDraw.C_MUTED]);

        var ciq = connectIqVersion();
        if (!ciq.equals("")) {
            rows.add(["Connect IQ", ciq, GlucoBiteDraw.C_MUTED]);
        }

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ ⭐⭐ Stránka 17/19 — ZDRAVÍ WIDGETU ═════════════════════════════════

    //! Čtyři pojistky, které se ptají na STAV („funguje to?"), ⛔ ne na
    //! příznak selhání. Patří k sobě: každá hlídá jeden tichý způsob, jakým
    //! widget v minulosti přestal fungovat, aniž by to kdokoli poznal.
    //!
    //!   `Glance`     — kreslí se karta v seznamu glancí? (W22)
    //!   `Glance sit` — dorazí glance odpověď ze serveru? (W31)
    //!   `Timer`      — je sběr naplánovaný a nepřeplánovává se? (W36)
    //!   `Vejde se`   — ⭐ nevešlo se někde všechno na stránku? (W37)
    //!
    //! ⭐ VÝBĚR na téhle stránce = „zkontroluj to znovu" (`resetOverflow`):
    //! zapomene poslední zaznamenané oříznutí. ⛔ Nemaže žádná data.
    //!
    //! Nejvíc řádků: **4** (rozpočet 6).
    function drawHealth(dc as Graphics.Dc, y as Lang.Number,
                        footerY as Lang.Number) as Lang.Number {
        // ⚠️ Kapacita se MĚŘÍ TEĎ a TADY, dřív než se cokoli nakreslí —
        // je to rozpočet prázdné stránky, tedy to číslo, se kterým se počítá
        // při přidávání řádků.
        var cap = rowCapacity(dc, y, footerY);
        var rows = [];

        // ⭐⭐ POJISTKA „kreslí glance?" (2026-08-27, W22).
        //
        // PROČ TU JE. Ve verzi 1.3.0 glance přestala kreslit — spadla na
        // paměťový limit vlastního procesu a systém místo ní ukázal výchozí
        // kartu, tedy jen ikonu a jméno aplikace. Od „tahle aplikace glance
        // nemá" se to nedalo rozeznat a nikdo z toho nepoznal, že je něco
        // rozbité. Uvnitř glance se to chytit nedá (pád na paměť zabije celý
        // proces), takže se ptáme ZVENČÍ a na STAV: kdy glance naposledy
        // kreslila? Čas si zapisuje `GlucoBiteGlanceView.onUpdate`.
        //
        // ⚠️ „NIKDY" hned po instalaci je normální, dokud uživatel na glance
        // poprvé nepřejede. Když tam „NIKDY" zůstane i po přejetí z ciferníku,
        // je glance rozbitá.
        var glanceAt = null;
        var glanceOk = false;
        try {
            glanceAt = GlucoBiteInfoFg.lastGlanceDraw();
            glanceOk = GlucoBiteInfoFg.lastGlanceOk();
        } catch (e) {}
        if (glanceAt == null) {
            // ⛔ Karta v seznamu glancí ukazuje jen jméno aplikace.
            rows.add(["Glance", "NIKDY", GlucoBiteDraw.C_LOW]);
        } else {
            var glanceAgo = Time.now().value() - (glanceAt as Lang.Number);
            if (glanceAgo < 0) { glanceAgo = 0; }
            var glanceColor = GlucoBiteDraw.C_TEXT;
            if (glanceAgo > 24 * 60 * 60) { glanceColor = GlucoBiteDraw.C_HIGH; }
            var glanceText = GlucoBiteInfoFg.fmtAgo(glanceAgo);
            if (!glanceOk) {
                // Glance běží, ale kreslení padá → karta ukazuje náhradní text.
                glanceText = "chyba, " + glanceText;
                glanceColor = GlucoBiteDraw.C_LOW;
            }
            rows.add(["Glance", glanceText, glanceColor]);
        }

        // ═══ ⭐⭐ „Glance sit" — FUNGUJE STAHOVÁNÍ Z GLANCE? (W31) ═══════════
        //
        // PROČ TU JE. Od W31 si glance smí stáhnout `/current` sama
        // (`GlucoBiteGlanceNet`) — Garmin to výslovně povoluje, viz hlavička
        // `GlucoBiteGlanceView`. ⛔ Jenže na zařízeních s „Background UI
        // Update" (Venu Sq 2 a další nehudební modely) systém glance proces
        // po vykreslení UKONČÍ, takže odpověď nemusí stihnout dorazit.
        // Jestli k tomu dochází, se ⛔ nedá zjistit ze zdrojáku ani ze
        // simulátoru — jen odsud, z hodinek.
        //
        // ⭐ Ptá se to na STAV („dorazila odpověď?"), ne na příznak selhání.
        // Právě proto se sentinel `0` zapisuje už při ODESLÁNÍ requestu.
        //
        // JAK TO ČÍST:
        //   `nezkousela`   → glance se o síť nepokusila. Normální hned po
        //                    instalaci, nebo když jsou data čerstvá (brzda
        //                    `FRESH_ENOUGH_S`) — ⛔ není to závada.
        //   `bez odpovedi` → request odešel, odpověď nikdy nedorazila.
        //                    Očekávané na „Background UI Update" zařízeních:
        //                    data se pak projeví až při příštím vykreslení.
        //   `ok, pred …`   → ⭐ stahování z glance funguje celé.
        //   `neodeslano`   → `makeWebRequest` vyhodil výjimku (kód −1).
        //   číslo          → poslední HTTP / Connect IQ kód (401, −104, …).
        var gfRc = null;
        var gfAt = null;
        try {
            gfRc = GlucoBiteInfoFg.lastGlanceFetchCode();
            gfAt = GlucoBiteInfo.lastGlanceFetch();
        } catch (e) {}
        if (gfRc == null) {
            rows.add(["Glance sit", "nezkousela", GlucoBiteDraw.C_MUTED]);
        } else {
            // ⚠️ Lokální ne-null kopie — zúžení typu po `== null` větvi
            // překladač uznat NEMUSÍ (past ověřená v tomhle projektu).
            var rc = gfRc as Lang.Number;
            // ⚠️ Ne `when` — v Monkey C to sice klíčové slovo není, ale v půlce
            // jazyků ano a překlad se tu nedá vyzkoušet.
            var gfWhen = "";
            if (gfAt != null) {
                var gfAgo = Time.now().value() - (gfAt as Lang.Number);
                if (gfAgo < 0) { gfAgo = 0; }
                gfWhen = ", " + GlucoBiteInfo.fmtAgoShort(gfAgo);
            }
            var gfText = rc.toString() + gfWhen;
            var gfColor = GlucoBiteDraw.C_LOW;
            if (rc == 0) {
                gfText = "bez odpovedi" + gfWhen;
                gfColor = GlucoBiteDraw.C_HIGH;
            } else if (rc == -1) {
                gfText = "neodeslano" + gfWhen;
            } else if (rc == 200 || rc == 204) {
                gfText = "ok" + gfWhen;
                gfColor = GlucoBiteDraw.C_IN;
            }
            rows.add(["Glance sit", gfText, gfColor]);
        }

        // ═══ ⭐⭐ „Timer" — JE SBĚR NAPLÁNOVANÝ, A NEPŘEPLÁNOVÁVÁ SE? ═════════
        // (W36, 2026-08-31)
        //
        // PROČ TU JE. Do 1.11.0 se pětiminutový timer registroval při každém
        // `onStart` — tedy i při každém vykreslení glance karty, protože Venu
        // Sq 2 pro glance spouští celý životní cyklus aplikace. Registrace se
        // tím ⛔ přeplánovala od té chvíle, takže **noční pohled na kartu ve
        // 4:30 posunul nejbližší cyklus z 4:31 na 4:35** a ve sběru vznikla
        // díra. Ze zdrojáku ani ze simulátoru se to ⛔ nedá ověřit — jen odsud.
        //
        // JAK TO ČÍST (⭐ tohle je celý smysl řádku):
        //   `5 min, pred 2 dny` → ⭐ OPRAVA FUNGUJE. Systém potvrzuje
        //                         pětiminutový plán a widget na něj nesahá.
        //   `5 min, nesahano`   → ⭐⭐ NEJLEPŠÍ MOŽNÝ STAV: plán platí a widget
        //                         do něj od instalace vůbec nezasáhl.
        //   `5 min, ted`        → registrovalo se právě teď. Normální po
        //                         instalaci, po restartu hodinek a po spárování.
        //   ⛔ **Když se ta druhá půlka vynuluje pokaždé, když se podíváš na
        //      glance kartu, oprava NEZABRALA.** To je ta zkouška.
        //   `NEPLANOVAN, …`     → 🔴 systém nemá naplánováno NIC. Sběr dat
        //                         stojí. (Otevřený widget to sám opraví hned
        //                         při příštím startu, takže tady by se to
        //                         objevit skoro nemělo — o to je to vážnější.)
        //   `jiny plan, …`      → registrováno, ale ⛔ ne na pět minut.
        //
        // ⚠️ Řádek se ptá na STAV ze DVOU nezávislých zdrojů (systémové API
        // + vlastní razítko), ⛔ ne na příznak selhání — pravidlo pozitivní
        // detekce z KB. Kdyby lhal jeden, druhý to ukáže.
        var regAt = null;
        var regSecs = null;
        try { regAt = GlucoBiteCurrent.lastTimerRegister(); } catch (e) {}
        try {
            regSecs = GlucoBiteCurrent.secondsOf(
                Background.getTemporalEventRegisteredTime());
        } catch (e) {}

        // ⭐ „nesahano" = od instalace téhle verze se ⛔ NEregistrovalo ani
        // jednou. ⚠️ To NENÍ chyba — v kombinaci s `5 min` je to ten úplně
        // nejlepší možný stav (plán platí a widget do něj nezasahuje).
        // ⚠️ Lokální ne-null kopie s castem — viz past u „Glance sit" výš.
        var regWhen = "nesahano";
        if (regAt != null) {
            var regAgo = Time.now().value() - (regAt as Lang.Number);
            if (regAgo < 0) { regAgo = 0; }
            regWhen = GlucoBiteInfo.fmtAgoShort(regAgo);
        }
        if (regSecs == null) {
            // ⛔ Bez razítka — „kdy se registrovalo" odpovídá na otázku
            // „přeplánovává se to?", a ta má smysl jen když se vůbec plánuje.
            rows.add(["Timer", "NEPLANOVAN", GlucoBiteDraw.C_HIGH]);
        } else {
            var regN = regSecs as Lang.Number;
            if (regN == 5 * 60) {
                rows.add(["Timer", "5 min, " + regWhen, GlucoBiteDraw.C_TEXT]);
            } else {
                rows.add(["Timer", "jiny plan, " + regWhen, GlucoBiteDraw.C_LOW]);
            }
        }

        // ═══ ⭐⭐ „Vejde se" — NEZŮSTALO NĚKDE `+ N dalsi`? (W37) ════════════
        //
        // 🔴 PROČ TU JE. `+ N dalsi` se vrátilo TŘIKRÁT (W23, W30, W37)
        // a pokaždé ho našel až majitel na fotce z hodinek — po vydání buildu.
        // Ze zdrojáku se to spočítat ⛔ NEDÁ: výška fontu i šířka řádku jsou
        // vlastnost ZAŘÍZENÍ, a widget se v prostředí, kde vznikají tyhle
        // změny, ⛔ ani nepřeloží.
        //
        // ⭐ Ptá se to na STAV („vešlo se všechno?"), ⛔ ne na příznak selhání,
        // a odpovídá ZA VŠECHNY STRÁNKY najednou — `drawRows` si každé
        // oříznutí zapíše (`_noteOverflow`) a záznam přežije zavření widgetu.
        //
        // JAK TO ČÍST:
        //   `ano, 6 radku`     → ⭐ nic se od instalace neoříznulo a rozpočet
        //                        téhle stránky je 6 řádků (⚠️ SKUTEČNÝ, změřený
        //                        na tomhle displeji — do W37 se jen odhadoval,
        //                        a odhad byl o třetinu vedle).
        //   `NE! str.7 chybi 2` → 🔴 na sedmé stránce se nevešly dva řádky.
        //                        ⛔ NEZMENŠOVAT písmo a ⛔ nezavádět rolování —
        //                        rozdělit stránku, viz hlavička souboru.
        //
        // ⚠️ CO TO NEVÍ: stránku, kterou nikdo nikdy nevykreslil. Zkouška je
        // proto „projdi všechny stránky dokola a vrať se sem".
        //
        // ⚠️ Rozhoduje POČET chybějících řádků, ⛔ ne číslo stránky: kdyby se
        // stránka někdy nakreslila bez `setPage` (číslo by zůstalo 0), nález
        // by se s podmínkou „známe stránku" ztratil — a tichá ztráta je přesně
        // to, co tahle pojistka hlídá. Bez čísla se napíše „str.?".
        // ⭐⭐ 1.17.0: ROZHODUJE VÝŠKA **I** ŠÍŘKA.
        // 🪤 Do 1.16.0 se tu odpovídalo ⛔ jen na výšku — a zelené „ano" tím
        // tvrdilo něco, co se ⛔ vůbec neměřilo (rozbor u `K_WOVER_P`).
        // ⚠️ Pořadí je záměrné: výška bere data po ŘÁDCÍCH (chybí celý údaj),
        // šířka po PÍSMENECH (údaj tam je, jen useknutý) — když nastane obojí,
        // ⭐ hlásí se ta horší.
        _loadOverflow();
        if (_overRows > 0) {
            var whereText = (_overPage > 0) ? ("str." + _overPage) : "str.?";
            rows.add(["Vejde se",
                "NE! " + whereText + " chybi " + _overRows,
                GlucoBiteDraw.C_LOW]);
        } else if (_wovPage > 0) {
            // ⭐ Přesně ten stav, který 7. 9. 2026 na hodinkách byl a
            // ⛔ nedal se přečíst: legenda na 10.–12. stránce uříznutá,
            // pojistka zelená.
            rows.add(["Vejde se", "NE! str." + _wovPage + " sirka",
                GlucoBiteDraw.C_LOW]);
        } else {
            rows.add(["Vejde se", "ano, " + cap + " radku",
                GlucoBiteDraw.C_IN]);
        }

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ ⭐⭐ Stránka 18/19 — SPOTŘEBA ══════════════════════════════════════
    //
    // 🔴 PROČ TAHLE STRÁNKA VZNIKLA (W33, 2026-08-28).
    // Majitel: *„zdá se mi, že hodinky se teď RAZANTNĚ rychleji vybíjejí"*.
    // ⛔ Na to se nedalo odpovědět — widget o vlastní spotřebě nevěděl nic.
    // A hlavně: po jakékoli opravě neexistoval způsob, jak zjistit, jestli
    // zabrala. Dojem proti dojmu.
    //
    // ⭐ CO SE TU MĚŘÍ A PROČ ZROVNA TOHLE:
    //   * **Rádio** — nejdražší věc, kterou hodinky dělají, a zároveň ta,
    //     která se mezi v1 a v2 zdvojnásobila (1 → 2 requesty na cyklus).
    //     Dělí se na `odeslano` (dávka vzorků) a `stazeno` (`/current`),
    //     protože každá půlka se řeší jinak: dávka se dá zředit, glykémie ⛔ ne.
    //
    // ═══ ⭐⭐ W35 (2026-08-31): MĚŘIDLO MĚŘÍ TO, CO CHCEME ŘÍDIT ════════════
    // 🔴 CO BYLO ŠPATNĚ. `- stazeno` sčítalo TŘI cesty: pozadí, glance
    // a otevřený widget. Přiložená glykémie (W34) přitom umí zrušit ⛔ jen tu
    // první — takže z jednoho čísla ⛔ nešlo poznat, jestli oprava zabrala.
    // Na reálném zařízení z toho vzniklo přesně to nedorozumění: `stazeno 6/h`
    // vypadalo jako „nefunguje to", přestože 71 ze 78 stažení byly ÚSPORNÉ
    // cykly (dávka se odložila → nebylo k čemu glykémii přiložit) a zbytek
    // byly pohledy na glance kartu.
    //
    // ⭐ NOVĚ SE DÁ ODPOVĚDĚT NA KAŽDOU OTÁZKU ZVLÁŠŤ:
    //   `- stazeno`   → `/current` **z pozadí**. ⭐ Má být ~0. Když není,
    //                   přiložená glykémie nefunguje.
    //   `- z glance`  → co si vyžádal majitel pohledem. ⛔ Nejde řídit kódem.
    //   `Prilozeno`   → ⭐ kolik oken se UŠETŘILO (glykémie přišla s dávkou).
    //                   Má být ≈ `odeslano`. ⛔ Do součtu nepatří.
    //   `Probuzeni`   → `uspor` má být od W35 ~0: odkládat dávku nemá smysl,
    //                   když glykémie jezdí s ní (`_canDefer`, bod ⑤).
    //   * **Probuzeni** — kolikrát se rozběhl background cyklus. Kontrolní
    //     číslo: má vyjít ~12/h. Když jich je výrazně míň, systém cykly
    //     zahazuje (a chybí data); víc být nemůže.
    //   * **Usporeno** — kolik cyklů ZÁMĚRNĚ neposlalo dávku (spořicí kadence
    //     W33). ⛔ Není to porucha, je to doklad, že úspora běží.
    //   * **Baterie** — úbytek přepočtený na 24 h. Tohle je to jediné číslo,
    //     na kterém majiteli doopravdy záleží; zbytek vysvětluje proč.
    //
    // ⚠️ OKNO MĚŘENÍ SE RESETUJE PŘI NABÍJENÍ (a ručně výběrem). Právě proto
    // jde porovnávat „před opravou" a „po opravě": obojí se měří od plné
    // baterie stejným způsobem. ⛔ Bez resetu by čísla po týdnech provozu
    // splynula do nesrovnatelného průměru.
    //
    // ═══ ⚠️ ROZPOČET: OSM ŘÁDKŮ PROTI ŠESTI (opraveno W37, 2026-08-31) ═══
    // 🔴 Fotka z Venu Sq 2: `Bate. 2 % (-36 %/den)` · `Merim 24 h` ·
    // `Radio cel. 302 (12/h)` · `- odeslano 175 (7/h)` · `- stazeno 118 (4/h)`
    // · **`+ 3 dalsi`** — schovaly se `- z glance`, `Prilozeno` a `Probuzeni`,
    // tedy PRÁVĚ TA TŘI ČÍSLA, kvůli kterým W35 vzniklo. Komentář o „rozpočtu
    // ~9 řádků" byl omyl; skutečný rozpočet je ŠEST (dopočet v hlavičce
    // souboru).
    //
    // ⭐ ROZDĚLENO PODLE OTÁZKY, ⛔ ne napůl:
    //   * „Spotreba" (tady) = **KOLIK TO STOJÍ** — baterie, doba měření,
    //     probuzení a rádio CELKEM. Tohle je ta odpověď pro majitele.
    //   * „Radio" (`drawRadio`) = **ZA CO SE TO UTRATILO** — rozpad celku na
    //     odeslano / stazeno / z glance a ušetřená okna (`Prilozeno`).
    //     ⭐ `Radio celkem` je na obou stránkách kotva, podle které se rozpad
    //     dá sečíst.
    // ⚠️ Obě stránky umí „mer znovu" (výběr) — reset je společný.

    //! Vykreslí stránku spotřeby. Vrací y pod posledním řádkem.
    //! Nejvíc řádků: **4** (rozpočet 6).
    function drawBattery(dc as Graphics.Dc, y as Lang.Number,
                         footerY as Lang.Number) as Lang.Number {
        var now = Time.now().value();
        var rows = [];

        var since = null;
        var refPct = null;
        var nowPct = null;
        var tx = null;
        var rx = null;
        var rxUi = null;
        var wakes = null;
        var saved = null;
        try {
            since = GlucoBiteInfoFg.meterSince();
            refPct = GlucoBiteInfoFg.batteryRef();
            nowPct = GlucoBiteInfoFg.batteryNow();
            tx = GlucoBiteInfoFg.radioTx();
            rx = GlucoBiteInfoFg.radioRx();
            rxUi = GlucoBiteInfoFg.radioRxUi();
            wakes = GlucoBiteInfoFg.wakeCount();
            saved = GlucoBiteInfoFg.skipCount();
        } catch (e) {}

        // ⛔ Bez reference se nedá spočítat nic. Nastane jen do prvního
        // background cyklu po instalaci — a musí být vidět, že to není závada.
        if (!(since instanceof Lang.Number)) {
            return _meterWaiting(dc, y);
        }

        var sinceN = since as Lang.Number;
        var elapsed = now - sinceN;
        if (elapsed < 0) { elapsed = 0; }

        // ── Baterie a úbytek ────────────────────────────────────────────────
        // ⚠️ Úbytek se přepočítává na 24 h, ⛔ neukazuje se syrový rozdíl.
        // „−4 %" po třech hodinách a „−4 %" po dvaceti jsou úplně jiné zprávy
        // a vedle sebe by se nedaly porovnat.
        // ⛔ Pod hodinu se přepočet NEDĚLÁ: z patnácti minut vyjde nesmyslně
        // přesně vypadající číslo, kterému by se dalo věřit.
        // ⚠️ Lokální NE-NULL kopie s castem, ⛔ ne počítání přímo s nullable —
        // ověřená past typového kontroleru SDK.
        var batText = "?";
        var batColor = GlucoBiteDraw.C_MUTED;
        if (nowPct instanceof Lang.Number) {
            var nowN = nowPct as Lang.Number;
            batText = nowN.toString() + " %";
            if (refPct instanceof Lang.Number && elapsed >= 3600) {
                var refN = refPct as Lang.Number;
                var drop = refN - nowN;
                if (drop > 0) {
                    var perDay = (drop * 86400) / elapsed;
                    batText = batText + " (-" + perDay.toString() + " %/den)";
                    batColor = GlucoBiteDraw.C_TEXT;
                }
            }
        }
        rows.add(["Baterie", batText, batColor]);

        rows.add(["Merim", GlucoBiteInfo.fmtAgoShort(elapsed),
            GlucoBiteDraw.C_MUTED]);

        // ── Rádio ───────────────────────────────────────────────────────────
        // ⭐ Číslo v závorce je RYCHLOST (za hodinu) — to jediné jde porovnat
        // mezi dvěma různě dlouhými měřeními, a tedy „před" a „po".
        var txN = (tx instanceof Lang.Number) ? (tx as Lang.Number) : 0;
        var rxN = (rx instanceof Lang.Number) ? (rx as Lang.Number) : 0;
        var uiN = (rxUi instanceof Lang.Number) ? (rxUi as Lang.Number) : 0;
        // ⚠️ Do součtu patří VŠECHNA tři počítadla — rádio se probudilo pokaždé.
        // ⛔ `Prilozeno` do součtu NEPATŘÍ: to je okno, které NEVZNIKLO.
        // ⭐ Rozpad téhle sumy je na další stránce („Radio") — tenhle řádek
        // je kotva, podle které se dá zkontrolovat, že rozpad sedí.
        rows.add(["Radio celkem", _perHour(txN + rxN + uiN, elapsed),
            GlucoBiteDraw.C_TEXT]);

        // ── Probuzení a úspora ──────────────────────────────────────────────
        var wN = (wakes instanceof Lang.Number) ? (wakes as Lang.Number) : 0;
        var sN = (saved instanceof Lang.Number) ? (saved as Lang.Number) : 0;
        var wakeText = wN.toString();
        if (sN > 0) { wakeText = wakeText + ", uspor " + sN.toString(); }
        rows.add(["Probuzeni", wakeText, GlucoBiteDraw.C_MUTED]);

        return drawRows(dc, y, footerY, rows);
    }

    // ═══ ⭐⭐ Stránka 19/19 — RÁDIO (rozpad spotřeby) ════════════════════════

    //! Za co se rádiová okna utratila — a kolik se jich UŠETŘILO.
    //!
    //! ⭐ PROČ VLASTNÍ STRÁNKA (W37): tyhle čtyři řádky se na „Spotrebe"
    //! schovaly pod `+ 3 dalsi`, takže po opravě W35 ⛔ NEBYLO VIDĚT, jestli
    //! zabrala — a přesně kvůli tomu měření vzniklo.
    //!
    //! Nejvíc řádků: **4 + legenda = 5** (rozpočet 6). ⚠️ `- z glance` se
    //! kreslí, jen když se opravdu stahovalo z UI (nulový řádek je šum).
    function drawRadio(dc as Graphics.Dc, y as Lang.Number,
                       footerY as Lang.Number) as Lang.Number {
        var now = Time.now().value();
        var rows = [];

        var since = null;
        var tx = null;
        var rx = null;
        var rxUi = null;
        var attached = null;
        try {
            since = GlucoBiteInfoFg.meterSince();
            tx = GlucoBiteInfoFg.radioTx();
            rx = GlucoBiteInfoFg.radioRx();
            rxUi = GlucoBiteInfoFg.radioRxUi();
            attached = GlucoBiteInfoFg.attachedCount();
        } catch (e) {}

        if (!(since instanceof Lang.Number)) {
            return _meterWaiting(dc, y);
        }

        var sinceN = since as Lang.Number;
        var elapsed = now - sinceN;
        if (elapsed < 0) { elapsed = 0; }

        var txN = (tx instanceof Lang.Number) ? (tx as Lang.Number) : 0;
        var rxN = (rx instanceof Lang.Number) ? (rx as Lang.Number) : 0;
        var uiN = (rxUi instanceof Lang.Number) ? (rxUi as Lang.Number) : 0;
        var attN = (attached instanceof Lang.Number)
            ? (attached as Lang.Number) : 0;

        rows.add([" - odeslano", _perHour(txN, elapsed), GlucoBiteDraw.C_MUTED]);
        // ⭐⭐ TENHLE ŘÁDEK JE OD W35 KONTROLNÍ OTÁZKA CELÉ STRÁNKY.
        // Je to `/current` **z pozadí** — tedy přesně to, co má přiložená
        // glykémie (W34) zrušit. ⛔ Stažení z glance a z otevřeného widgetu
        // se sem od W35 už NEPOČÍTAJÍ (mají řádek níž), protože se nedají
        // řídit kódem a mísily se s tím, co se řídit dá.
        //   `0–1/h`   → ⭐ přiložená glykémie funguje; ty zbylé jsou cykly,
        //               ve kterých dávka neprošla,
        //   `≈ jako odeslano` → ⛔ NEFUNGUJE (starý server, `current` = null)
        //               — a pak musí být `Prilozeno` na nule.
        rows.add([" - stazeno", _perHour(rxN, elapsed), GlucoBiteDraw.C_MUTED]);
        // ⚠️ Kreslí se, jen když se opravdu stahovalo z UI — nulový řádek je
        // šum a bere místo tomu, co informace je.
        if (uiN > 0) {
            rows.add([" - z glance", _perHour(uiN, elapsed),
                GlucoBiteDraw.C_MUTED]);
        }
        // ⭐⭐ UŠETŘENÁ OKNA: kolikrát přišla glykémie rovnou s dávkou.
        // ⛔ Není to rádiové okno, proto je bez odrážky a mimo součet
        // („Radio celkem" na předchozí stránce).
        rows.add(["Prilozeno", _perHour(attN, elapsed),
            attN > 0 ? GlucoBiteDraw.C_IN : GlucoBiteDraw.C_MUTED]);

        y = drawRows(dc, y, footerY, rows);
        // ⚠️ Bez tohohle řádku není u čísel poznat, za jak dlouhou dobu jsou —
        // a „175 (7/h)" se pak nedá s ničím porovnat. Doba měření samotná
        // („Merim") je na předchozí stránce.
        return _legend(dc, y, footerY, "za dobu mereni");
    }

    //! ⛔ Bez reference se nedá spočítat nic — a musí být vidět, že to NENÍ
    //! závada. Nastane jen do prvního background cyklu po instalaci
    //! (nebo po ručním „mer znovu").
    //! ⚠️ Sdílí obě stránky měření, aby se texty nemohly rozejít.
    function _meterWaiting(dc as Graphics.Dc, y as Lang.Number) as Lang.Number {
        var tinyH = dc.getFontHeight(Graphics.FONT_XTINY);
        GlucoBiteDrawFg.centeredParagraph(dc, dc.getWidth() / 2, y,
            "Merim od prvniho background cyklu. Pockej par minut.",
            Graphics.FONT_XTINY,
            dc.getWidth() - 2 * GlucoBiteDrawFg.basePad(dc),
            GlucoBiteDraw.C_MUTED);
        return y + tinyH * 2;
    }

    //! „512 (24/h)". ⚠️ Rychlost se počítá až od hodiny měření — z pěti minut
    //! by vyšlo číslo, které vypadá přesně a přesné není.
    function _perHour(count as Lang.Number, elapsed as Lang.Number) as Lang.String {
        if (elapsed < 3600) { return count.toString(); }
        var rate = (count * 3600) / elapsed;
        return count.toString() + " (" + rate.toString() + "/h)";
    }

    //! ⭐ Ruční „měř znovu". Volají stránky 18/19 a 19/19
    //! (`GlucoBiteWidgetView.activate`) — ⚠️ OBĚ, měření je jedno společné.
    //! ⛔ Nemaže žádná data — jen počítadla spotřeby a referenci baterie.
    function resetMeters() as Void {
        try {
            var pct = 0;
            var stats = System.getSystemStats();
            if (stats != null && stats has :battery) {
                var raw = stats.battery;
                if (raw instanceof Lang.Float) {
                    pct = (raw as Lang.Float).toNumber();
                } else if (raw instanceof Lang.Number) {
                    pct = raw as Lang.Number;
                } else if (raw instanceof Lang.Double) {
                    pct = (raw as Lang.Double).toNumber();
                }
            }
            GlucoBiteCurrent.resetMeters(pct, Time.now().value());
        } catch (e) {}
    }

    //! „320x360 hranaty" — s tvarem, protože na kulatém displeji se rozpočet
    //! šířky řádku počítá jinak (viz `GlucoBiteDrawFg.inset`).
    //!
    //! ⭐⭐ W40: TVAR SE ⛔ NEZJIŠŤUJE TADY. Bere se z `GlucoBiteDrawFg.shapeName()`,
    //! tedy z **téhož** rozhodnutí, podle kterého se doopravdy kreslí.
    //! 🪤 Do 1.15.0 tu byla vlastní kopie testu, která znala jen
    //! `SCREEN_SHAPE_ROUND` — po opravě `_isRound()` (semi-round a
    //! semi-octagon se nově počítají jako kulaté) by se ty dvě odpovědi
    //! **rozešly**: rozvržení by počítalo tětivu a diagnostika by psala
    //! „hranaty".
    //! ⚠️ Na zařízení, které nikdo z nás nemá v ruce, je fotka téhle stránky
    //! JEDINÝ důkaz o tom, co widget dělá. ⛔ Nesmí lhát ani o kus.
    //!
    //! ⚠️ Rozměr se čte z `dc` NA MÍSTĚ — ⛔ nikde v projektu není rozlišení
    //! natvrdo a nemá tu být (viz hlavička `GlucoBiteDraw`).
    function displayInfo(dc as Graphics.Dc) as Lang.String {
        var shape = "hranaty";
        try { shape = GlucoBiteDrawFg.shapeName(); } catch (e) {}
        return dc.getWidth().toString() + "x" + dc.getHeight().toString()
            + " " + shape;
    }

    //! ⭐⭐ W40: „dotyk+5tl" / „jen tlacitka" / „jen dotyk" — stránka 16/19.
    //!
    //! ⚠️⚠️ ODPOVÍDÁ NA OTÁZKU, KTEROU DOKUMENTACE ZODPOVĚDĚT NEUMÍ.
    //! Device Reference říká, že fēnix 8 dotyk **má**. `isTouchScreen` je ale
    //! podle API dokumentace *„true if the device has a touch screen **and it
    //! is enabled in settings**"* — ⭐ tedy stav NASTAVENÍ, ⛔ ne vlastnost
    //! železa. Uživatel sportovních hodinek si dotyk běžně vypíná.
    //! ⛔ Proto se to nesmí číst z tabulky, ⭐ musí se to zeptat zařízení.
    //!
    //! ⚠️ Počet tlačítek se čte z `inputButtons` — bitmaska `BUTTON_INPUT_*`
    //! (API 1.2.0). Počítají se JEDNIČKOVÉ BITY, ⛔ ne hodnota masky:
    //! u fēnixu 8 se čeká 5, u Venu Sq 2 tři (enter, esc, menu).
    //!
    //! ⛔ FAIL-SAFE JE „NEVÍM", ⛔ ne „dotyk". Kdyby se cokoli nepodařilo
    //! přečíst, napíše se otazník — ⛔ vymyšlená odpověď na téhle stránce je
    //! horší než žádná, protože právě podle ní se řídí ladění na dálku.
    function inputInfo() as Lang.String {
        var touch = null;
        var buttons = 0;
        var known = false;
        try {
            var ds = System.getDeviceSettings();
            if (ds != null) {
                if (ds has :isTouchScreen) {
                    var t = ds.isTouchScreen;
                    // ⚠️ Ověřený vzor projektu: netypovaná vlastnost →
                    // porovnání `== true`, ⛔ ne přetypování na `Lang.Boolean`.
                    if (t != null) { touch = (t == true); }
                }
                if (ds has :inputButtons) {
                    var b = ds.inputButtons;
                    if (b instanceof Lang.Number) {
                        var mask = b as Lang.Number;
                        // Spočítej jedničkové bity. ⚠️ Strop 24 bitů —
                        // `BUTTON_INPUT_ZOUT` je 0x400000, tedy bit 22.
                        // 🪤 ZÁVORKY KOLEM `&` JSOU POVINNÉ. V céčkové
                        // prioritě (kterou Monkey C přebírá) se `==` váže
                        // TĚSNĚJI než `&`, takže `mask >> i & 1 == 1` by se
                        // četlo jako `(mask >> i) & (1 == 1)` — ⛔ `Number &
                        // Boolean`, tedy buď chyba překladu, nebo tiše
                        // špatný počet tlačítek.
                        for (var i = 0; i < 24; i += 1) {
                            if (((mask >> i) & 1) == 1) { buttons += 1; }
                        }
                        known = true;
                    }
                }
            }
        } catch (e) {
            return "?";
        }

        if (touch == null && !known) { return "?"; }

        var btnText = known ? (buttons.toString() + "tl") : "?tl";
        // ⚠️ ZÁVORKY U TERNÁRNÍCH VÝRAZŮ JSOU ZÁMĚR. Typový kontrolor SDK
        // v tomhle projektu opakovaně padal na výrazech, kde se míchá
        // logika s ternárním operátorem (viz `drawRecent`: „zúžení typu
        // po `x == null ? … : …` překladač NEMUSÍ uznat"). ⛔ Nezjednodušovat.
        var hasBtns = (known && (buttons > 0));
        if (touch == null) { return btnText; }
        if (touch == true) {
            // ⚠️ Bez diakritiky (pravidlo z NAVRH-UI-WIDGET-V2) a krátce —
            // vejde se to do poloviny řádku vedle popisku „Ovladani".
            return hasBtns ? ("dotyk+" + btnText) : "jen dotyk";
        }
        return hasBtns ? ("jen " + btnText) : "bez dotyku";
    }

    function connectIqVersion() as Lang.String {
        try {
            var ds = System.getDeviceSettings();
            if (ds == null) { return ""; }
            var mv = ds.monkeyVersion;
            if (mv instanceof Lang.Array && mv.size() >= 3) {
                return (mv[0] as Lang.Number).toString() + "."
                    + (mv[1] as Lang.Number).toString() + "."
                    + (mv[2] as Lang.Number).toString();
            }
        } catch (e) {}
        return "";
    }

    // ═══ ⭐ ODPÁROVÁNÍ ══════════════════════════════════════════════════════

    //! Uvede widget do stavu ČERSTVÉ INSTALACE.
    //!
    //! ⭐ PROČ TAHLE AKCE VŮBEC EXISTUJE
    //! `Application.Storage` **přežije přehrání aplikace**. Na hodinkách proto
    //! leží token ze starší verze widgetu, widget se s ním rovnou napojí,
    //! párování celé obejde — a nedá se ověřit, jestli párování vůbec funguje
    //! pro NOVÉHO uživatele. Je to přesně ta past „vypadá to zdravě, protože
    //! to jede na starém stavu", kvůli které tenhle projekt vede seznam gotchas.
    //!
    //! ⚠️ Volá se JEN po potvrzení (`WatchUi.Confirmation`) — viz
    //! `GlucoBiteUnpairDelegate`. Omylem spuštěné odpárování by znamenalo
    //! ztrátu neodeslané fronty.
    //!
    //! ⚠️ Klíče fronty, kurzorů a aktivit se ZÁMĚRNĚ mažou přes veřejné funkce
    //! těch modulů (`clear` / `reset`), ne ručně po jménech. Kdyby si tam
    //! někdo přidal další klíč, tudy se smaže taky.
    //!
    //! ═══ ⭐⭐ ODPÁROVÁNÍ PLATÍ I NA SERVERU (2026-08-27) ═══
    //! Do téhle chvíle bylo odpárování ČISTĚ LOKÁLNÍ: smazal se `jwt_token`
    //! a tím to skončilo. Token přitom na serveru zůstal platný **365 dní**.
    //! Uživatel, který si hodinky odpojil — typicky právě proto, že je někomu
    //! dává nebo prodává — byl přesvědčený, že přístup zrušil, a nezrušil nic.
    //! Nově se ještě zavolá `POST /garmin-ciq/unpair` (viz konec funkce).
    //!
    //! ⛔⛔ **SERVEROVÉ ODVOLÁNÍ JE BONUS, NE PODMÍNKA.** Uživatel dal
    //! „Odparovat" → widget se odpáruje, tečka. Lokální úklid proto proběhne
    //! celý PŘED requestem a na jeho výsledku ⛔ nijak nezávisí: bez telefonu,
    //! bez internetu i s vypnutým serverem dopadne odpárování na hodinkách
    //! úplně stejně. Kdyby to bylo naopak, uživatel by zůstal spárovaný právě
    //! ve chvíli, kdy se odpojit nejvíc potřebuje.
    function unpair() as Void {
        // ⭐⭐ GENERACE JAKO ÚPLNĚ PRVNÍ KROK (1.17.0, bod 8 rozboru).
        // ⛔ MUSÍ být před `deleteKeys` níž: mezi úklidem a zvednutím generace
        // by existovalo okno, ve kterém je cache smazaná, ale rozpracovaná
        // odpověď PŘEDCHOZÍHO účtu ji ještě smí naplnit. Přesně tuhle mezeru
        // rozbor pojmenoval — a samotné zrušení requestu ⛔ nestačí, odpověď
        // už může být připravená k doručení.
        try { GlucoBitePairingFg.bumpGeneration(); } catch (e) {}

        // ⭐ TOKEN SI OPIŠ DŘÍV, NEŽ HO SMAŽEŠ — je to jediné, čím se dá
        // odvolání na serveru autentizovat, a za okamžik nebude existovat.
        // ⛔ Zůstává jen v téhle lokální proměnné (a v hlavičce requestu),
        // nikam se neukládá a nikam nevypisuje.
        var token = null;
        try { token = Application.Storage.getValue("jwt_token"); } catch (e) {}

        // Přístup a identita.
        deleteKeys([
            "jwt_token",        // vlastní přístup k datům
            "device_id",        // čerstvá instalace se serveru hlásí jako nová
            "needs_pairing",
            "pair_hint", "pair_at", "pair_msg", "pair_msgat",
            "pair_cool", "pair_busy",
            "pair_code", "pair_code_exp",
            // ⛔⛔ ODLOŽENÝ, NEPOTVRZENÝ TOKEN. Kdyby tu chyběl, odpárování by
            // ho nechalo ležet — a widget by se hned po něm zeptal „Sparovat
            // s …?" na účet, od kterého se uživatel právě odpojil. To je přesně
            // ten druh zbytku starého stavu, kvůli kterému tohle tlačítko je.
            "pair_pending_token", "pair_pending_hint", "pair_pending_at",
            // ⭐ 1.17.0: razítko odmítnutí tokenu (`GlucoBitePairing
            // .K_REJECT_AT`). ⛔ MUSÍ pryč spolu s `needs_pairing` o pár řádků
            // výš — kdyby zůstalo samo, nové spárování by zdědilo „ověřovat
            // za 6 h" po účtu, který na hodinkách už není.
            // ⛔⛔ `pair_gen` se tu ZÁMĚRNĚ ⛔ NEMAŽE. Je to čítač života
            // ZAŘÍZENÍ, ⛔ ne účtu: kdyby se vrátil na 0, stará odpověď
            // z generace 0 by po přeinstalaci zase prošla.
            "pair_rej_at",
            // ⚠️ `user_hint` je jméno pole v ODPOVĚDI serveru; starší verze
            // widgetu ho pod tímhle jménem ukládaly. Smazat pro jistotu —
            // právě zbytky ze starších verzí jsou důvod, proč tohle tlačítko je.
            "user_hint"
        ]);

        // Provozní stopa (aby diagnostika nehlásila stav cizího účtu).
        deleteKeys([
            "last_sync", "last_bg_run", "q_dropped", "s_trunc",
            // ⭐ 1.17.0: počítadlo metrik, které ⛔ nešlo ani otevřít
            // (`GlucoBiteSamples.ITER_FAIL_KEY` + jméno té poslední).
            // ⚠️ Musí pryč se `s_trunc` — obojí kreslí stránka „Ztraty"
            // a jedno bez druhého by hlásilo stav cizí instalace.
            "s_iter_n", "s_iter_m",
            // ⭐⭐ 1.20.0: počítadla SBĚRU a selhaného zařazení do fronty.
            // ⚠️ Musí pryč se `s_trunc`/`s_iter_n` ze stejného důvodu:
            // „Sebrano: pred 3 min (12)" po odpárování by byl údaj o CIZÍ
            // instalaci — a je to údaj, podle kterého se rozhoduje, jestli
            // hodinky vůbec fungují. ⛔ Cizí pravda je horší než žádná.
            // ⭐ 1.20.0: razítko stažení Z POZADÍ (`cg_bg_at`). Kreslí ho
            // stránka „Spojeni" jako důkaz živého spojení — po odpárování
            // by tvrdilo „Pripojeno" nad nespárovanými hodinkami.
            "cg_bg_at",
            // ⚠️ 1.28.1: klíč už nikdo nepíše (fallback `/data` smazán); úklid
            // případného zbytku ze starší verze zůstává.
            "batch_unsupported",
            // ⭐ Stav cesty ODESÍLÁNÍ — ⛔ všechny TŘI klíče pohromadě
            // (W29, 2026-08-27). Kdyby tu zůstal `last_send_ok` po starém účtu,
            // nový by chybu odesílání ⛔ považoval za dávno vyřešenou a
            // NEUKÁZAL by ji. Kdyby zůstalo `last_error` bez razítka, ukázala
            // by se chyba cizí instalace. Jeden bez druhých = nová tichá lež.
            "last_error", "last_error_at", "last_send_ok",
            "act_reg_ok", "act_ev", "act_ev_n", "act_seen_n", "act_dist_drop",
            // ⭐ `act_skip_n` doplněno 2026-08-27 (W27) — počítadlo aktivit
            // zahozených kvůli chybějícímu povinnému poli. Kdyby tu chybělo,
            // diagnostika nového účtu by hlásila „neúplné aktivity" po tom
            // starém.
            "act_q_drop", "act_skip_n",
            // ⭐ W30 (2026-08-28) — rozpad důvodů zahození + stav posledního
            // skenu historie. ⚠️ Musí se mazat SPOLU s `act_skip_n`: kdyby tu
            // zůstal jen rozpad, hlásila by diagnostika nového účtu „Bez
            // trvani 103" po tom starém a hledal by se problém, který není.
            "act_sk_st", "act_sk_du", "act_sk_len", "act_sk_dv", "act_sport0",
            // ⚠️ `act_short_n` (W31) MUSÍ pryč spolu s `act_new_n`/`act_ok_n`.
            // Čtou se výhradně jako trojice — kdyby tu zůstalo jen ono, čerstvě
            // spárovaný účet by dostal šedé „kratke" nad cizími čísly.
            "act_q_defer", "act_scan_n", "act_new_n", "act_ok_n", "act_short_n",
            // ⭐ W38 (2026-09-02) — ⛔ MUSÍ pryč se stejnou trojicí výš.
            // `act_old_n` a `act_st_n` jsou stav POSLEDNÍHO SKENU a čtou se
            // vždycky VEDLE `act_scan_n` / `act_sk_st`. Kdyby tu zůstaly,
            // hlásil by čerstvě spárovaný účet „Prohledano 0, 2 hotovo"
            // (⛔ nesmysl: nula prohledaných a dvě hotové) nebo „(ted 2)"
            // nad vynulovaným počítadlem — obojí je lež o novém stavu.
            // `act_st_run` je jen řídicí série zrychleného skenu.
            "act_old_n", "act_st_n", "act_st_run",
            // ⭐ Stopa po PŘEDCHOZÍM odvolání tokenu (`GlucoBitePairing
            // .K_UNPAIR_RC` / `K_UNPAIR_AT`). Maže se TADY, aby záznam vždycky
            // patřil právě probíhajícímu odpárování — odpověď serveru dorazí
            // až za chvíli a přepíše ho.
            // ⚠️ Jména jsou ZÁMĚRNĚ vypsaná ručně: `GlucoBitePairing` je
            // `(:background)` modul a `GlucoBiteDiag` z něj čte jen veřejné
            // funkce. Kdo je tam přejmenuje, ať je přejmenuje i tady.
            "pair_unp_rc", "pair_unp_at",
            // ⭐ W37: záznam pojistky „vejde se to na stránku?" (`_noteOverflow`).
            // ⚠️ Maže se spolu se zbytkem provozní stopy — po odpárování má
            // stránka „Zdravi" odpovídat na TENHLE běh, ⛔ ne hlásit oříznutí,
            // které se stalo někomu jinému a v jiné verzi.
            // ⭐ 1.17.0: a k tomu záznam o ŠÍŘCE (`K_WOVER_P`) — mažou se
            // společně, jinak by „Vejde se" po odpárování hlásilo půl pravdy.
            K_OVER_P, K_OVER_N, K_WOVER_P
        ]);
        // ⚠️ Paměť procesu musí jít dolů TAKY — jinak by `_loadOverflow` dál
        // vracela smazanou hodnotu až do zavření widgetu.
        _overPage = 0;
        _overRows = 0;
        _wovPage = 0;
        _overLoaded = true;

        // ⛔ `batch_limit`, `batch_floor_hit` ani `batch_floor_n` se ZÁMĚRNĚ
        // NEMAŽOU. Je to vlastnost HODINEK a jejich BLE stacku (jak velký
        // request projde), ne uživatele — rozhodnutí z W12, viz
        // `docs/CHANGELOG-GARMIN.md`. Po odpárování by se limit zbytečně
        // nastavil na výchozí hodnotu a znovu se propracovával dolů přes
        // sérii selhaných dávek.

        // Data — přes veřejné funkce vlastníků klíčů.
        try { GlucoBiteInfoFg.clearQueue(); } catch (e) {}
        try { GlucoBiteInfoFg.resetCursors(); } catch (e) {}
        try { GlucoBiteInfoFg.resetActivities(); } catch (e) {}
        try { GlucoBiteInfoFg.resetCurrent(); } catch (e) {}

        // ⭐ 1.28.1: `GlucoBitePairing.clearCodeField()` (kód v App Settings)
        // smazáno se starou cestou párování — App Settings widget už nemá.

        // ═══ ⭐⭐ AŽ ÚPLNĚ NAKONEC: ODVOLEJ TOKEN NA SERVERU ═══════════════
        //
        // ⛔ POŘADÍ NENÍ NÁHODNÉ. Request si drží zámek `pair_busy` (aby vedle
        // něj nevyrazil `/pair-init` z tikajícího `GlucoBitePairPoll` — dva
        // souběžné requesty umí na Venu Sq 2 odpojit BLE), a `deleteKeys`
        // výš `pair_busy` **mezi jinými maže**. Kdyby se posílalo dřív, úklid
        // by rozdělanému requestu zámek pod rukama smazal.
        //
        // ⛔ FIRE-AND-FORGET: nečeká se na odpověď a návratová hodnota se
        // ZÁMĚRNĚ ignoruje. `false` znamená „neodešlo" (není spojení, běžel
        // jiný request) — a to na výsledku odpárování nic nemění, všechno
        // lokální je už smazané. Jak to dopadlo, si `GlucoBitePairing` tiše
        // zapíše do `pair_unp_rc`.
        //
        // ⚠️ Lokální NE-NULL kopie a `as Lang.String`: `Storage` vrací
        // `Object or Null` a předat `Null` do parametru typovaného `String`
        // umí typový kontroler SDK odmítnout (v projektu ověřená past).
        if (token instanceof Lang.String && !token.equals("")) {
            try {
                GlucoBitePairingFg.revokeToken(token as Lang.String);
            } catch (e) {
                // ⛔ Ani výjimka odsud nesmí odpárování „zneplatnit" — to je
                // v tuhle chvíli dávno hotové.
            }
        }
    }

    function deleteKeys(keys as Lang.Array) as Void {
        for (var i = 0; i < keys.size(); i += 1) {
            try {
                Application.Storage.deleteValue(keys[i] as Lang.String);
            } catch (e) {
                // Jeden nepovedený klíč nesmí zabránit smazání ostatních —
                // půlka smazaného stavu je horší než celý.
            }
        }
    }

    // ═══ Společné kreslení ══════════════════════════════════════════════════

    //! Vykreslí seznam řádků `[popisek, hodnota, barva]` a vrátí y pod nimi.
    //!
    //! ⚠️ Šířka řádku se počítá PRO KAŽDÝ ŘÁDEK ZVLÁŠŤ (`GlucoBiteDrawFg.inset`).
    //! Na hranatém displeji je to konstanta, na kulatém se u horního a dolního
    //! okraje pruh zužuje — bez toho by text u okraje utekl mimo displej.
    //!
    //! ⚠️ Když se řádky nevejdou, POSLEDNÍ SLOT SE PŘEDEM REZERVUJE na hlášku
    //! o zbytku. Tiché oříznutí by vypadalo, jako že žádné další nejsou — a to
    //! je přesně ten druh tichého stavu, kterému se v tomhle projektu vyhýbáme.
    //!
    //! ═══ ⭐⭐ OŘÍZNUTÍ JE ZÁVADA, NE VÝCHOZÍ STAV (W37, 2026-08-31) ═══
    //! Do W37 se zbytek hlásil nenápadným šedým „+ 2 dalsi", které se dalo
    //! přečíst jako „a ještě něco tam je" — jako prvek návrhu. ⛔ Není:
    //! znamená to, že se na stránku nevešla data, tedy TICHOU ZTRÁTU
    //! informace. Nově je to ČERVENĚ a začíná vykřičníkem, a hlavně se to
    //! ZAPÍŠE (`_noteOverflow`) — stránka „Zdravi" pak řekne, kde se to stalo,
    //! ⛔ aniž by se muselo procházet devatenáct stránek s lupou.
    //! ⛔ Správná reakce ⛔ NENÍ menší písmo ani rolování — rozdělit stránku.
    function drawRows(dc as Graphics.Dc, y as Lang.Number,
                      footerY as Lang.Number, rows as Lang.Array) as Lang.Number {
        var w = dc.getWidth();
        var font = Graphics.FONT_XTINY;
        var lh = dc.getFontHeight(font);
        var bpad = GlucoBiteDrawFg.basePad(dc);

        var slot = lh + 2;
        var capacity = (footerY - y) / slot;
        if (capacity < 1) {
            // ⛔ Ani „nevešlo se vůbec nic" nesmí být ticho — jinak by prázdná
            // stránka vypadala jako „žádná data".
            if (rows.size() > 0) { _noteOverflow(rows.size()); }
            return y;
        }

        var limit = rows.size();
        if (limit > capacity) {
            // Jeden slot si nechá hláška o zbytku.
            limit = capacity - 1;
            if (limit < 0) { limit = 0; }
        }

        var drawn = 0;
        for (var i = 0; i < limit; i += 1) {
            // Pojistka navíc: `labelValue` může na dlouhou hodnotu spotřebovat
            // dva řádky, takže odhad kapacity nemusí sedět.
            if (y + lh > footerY) { break; }
            var r = rows[i] as Lang.Array;
            var pad = GlucoBiteDrawFg.inset(dc, y, lh, bpad);
            y = GlucoBiteDrawFg.labelValue(dc, pad, w - 2 * pad, y, font,
                r[0] as Lang.String, r[1] as Lang.String,
                GlucoBiteDraw.C_MUTED, r[2] as Lang.Number);
            y += 2;
            drawn += 1;
        }

        var rest = rows.size() - drawn;
        if (rest > 0) {
            // ⚠️ Zapisuje se VŽDYCKY, i když se hláška sama už nevejde —
            // právě ten případ je nejhorší a nejtišší.
            _noteOverflow(rest);
            if (y + lh <= footerY) {
                // ⛔ ČERVENĚ a s vykřičníkem: tohle není prvek návrhu, je to
                // ztracená informace. Text je krátký schválně, ať se vejde
                // i na nejužší řádek kulatého displeje.
                //
                // ⭐⭐ W40: ŠÍŘKA Z TĚTIVY, ⛔ ne z konstantního okraje.
                // 🔴 Tahle hláška se ze všech řádků kreslí ⛔ ÚPLNĚ NEJNÍŽ —
                // je to poslední slot těsně nad patičkou, tedy přesně tam,
                // kde je kruh nejužší (u 260px fēnixu 8 Solar ~128 px proti
                // 204 px, se kterými se tu počítalo). `fitText` dostával
                // ⛔ lživou šířku, takže by ⛔ neořezal a text by přetekl
                // mimo displej.
                // ⚠️⚠️ A je to hláška o ZÁVADĚ. Kdyby se rozbila právě ona,
                // widget by ⛔ tiše ztratil data a ⛔ zároveň ztratil jedinou
                // zprávu o tom, že se to stalo — přesně ten stav, kvůli
                // kterému `_noteOverflow` a stránka „Zdravi" vznikly.
                var restPad = GlucoBiteDrawFg.inset(dc, y, lh, bpad);
                dc.setColor(GlucoBiteDraw.C_LOW, Graphics.COLOR_TRANSPARENT);
                dc.drawText(w / 2, y, font,
                    GlucoBiteDraw.fitText(dc, "! chybi " + rest + " radku",
                        font, w - 2 * restPad),
                    Graphics.TEXT_JUSTIFY_CENTER);
                y += lh;
            }
        }
        return y;
    }

    // ── Čtení ze Storage ─────────────────────────────────────────────────────
    // ⚠️ Všechno může chybět i mít jiný typ (čerstvá instalace, starší verze).
    // ⚠️ Klíče cizích modulů (`q_*`, `cur_*`, `act_*`, `batch_*`) se tu jen
    //    ČTOU — vlastní je jiný soubor a mění je jenom on.

    function num(key as Lang.String) as Lang.Number or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.Number) { return v; }
        return null;
    }

    function str(key as Lang.String) as Lang.String or Null {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return null; }
        if (v instanceof Lang.String && !v.equals("")) { return v; }
        return null;
    }

    //! Je klíč vůbec nastavený? (Bez ohledu na typ hodnoty.)
    //! ⚠️ Pro klíče cizích modulů, u kterých nechceme domýšlet, co v nich je.
    function isSet(key as Lang.String) as Lang.Boolean {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return false; }
        return v != null;
    }

    function flag(key as Lang.String) as Lang.Boolean {
        var v = null;
        try { v = Application.Storage.getValue(key); } catch (e) { return false; }
        return v != null && v == true;
    }

    //! Má widget vůbec přístup k datům? (Jestli token PLATÍ, se pozná až
    //! z odpovědi serveru — to hlídá `needs_pairing`.)
    function hasToken() as Lang.Boolean {
        var v = null;
        try { v = Application.Storage.getValue("jwt_token"); } catch (e) { return false; }
        return v instanceof Lang.String && !v.equals("");
    }

    //! S kým je widget spárovaný — `user_hint` ze serveru („l***@…").
    //! ⛔ Nikdy celý e-mail, nikdy párovací kód.
    function pairHint() as Lang.String or Null {
        try {
            var s = GlucoBiteInfo.pairStatus();
            var v = s["hint"];
            if (v instanceof Lang.String && !v.equals("")) { return v; }
        } catch (e) {}
        return null;
    }

    //! Poslední hláška párování, nebo `null`. Modul ji sám po půl hodině
    //! přestane vracet — stará hláška už nic nevysvětluje, jen mate.
    //! ⛔ Nikdy neobsahuje kód ani HTTP číslo.
    function pairMsg() as Lang.String or Null {
        try {
            var s = GlucoBiteInfo.pairStatus();
            var v = s["msg"];
            if (v instanceof Lang.String && !v.equals("")) { return v; }
        } catch (e) {}
        return null;
    }
}
