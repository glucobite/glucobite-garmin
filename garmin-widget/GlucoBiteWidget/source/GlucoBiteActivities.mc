import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.UserProfile;

//! Sběr DOKONČENÝCH AKTIVIT (widget v2, 2026-08-26).
//!
//! PROČ TO EXISTUJE
//! ---------------
//! Cílový uživatel s DM1 sportuje. Aerobní zátěž glykémii typicky sráží
//! (a hypo umí přijít i hodiny po skončení), anaerobní ji naopak zvedá. Z holé
//! CGM křivky se to od sebe oddělit nedá — chybí informace, KDY a JAK se cvičilo.
//! Interval aktivity je nejlevnější data, co z hodinek jdou dostat: ~120 bajtů
//! na aktivitu proti tisícům bajtů za vzorky.
//!
//! ⛔ Z ničeho tady nesmí vzniknout doporučení k dávkování. Sbíráme popis toho,
//!    co se stalo. Nic víc.
//!
//! ═══ DVĚ CESTY, DRUHÁ HLÍDÁ PRVNÍ ═══
//! `ServiceDelegate.onActivityCompleted` předává **výhradně** `{ :sport, :subSport }`
//! — žádný čas, žádné trvání, žádné kalorie. Sám o sobě je tedy k ničemu.
//! `UserProfile.getUserActivityHistory()` naopak dá `startTime`, `duration`,
//! `distance` a `type`, ale **nemá `subSport`** (což je přesně rozdíl mezi
//! „posilovna" a „běh na pásu"). Proto:
//!
//!   ① onActivityCompleted → ulož { sport, subSport, ts } do Storage a skonči
//!   ② KAŽDÝ temporal cyklus → přečti historii, ber co je za kurzorem,
//!      a když ①  časově i sportem sedí, přilep subSport
//!
//! ⭐ Krok ② běží při KAŽDÉM cyklu, ne jen po události — pravidlo POZITIVNÍ
//! DETEKCE z KB. Neptáme se „selhala událost?", ptáme se „je v historii něco,
//! co ještě nemám?". Když se událost ztratí (restart hodinek, update aplikace,
//! vytížený systém), historie to dožene sama a nikdo nemusí nic poznat.
//!
//! ═══ PROČ VLASTNÍ FRONTA A NE `GlucoBiteQueue` ═══
//! Tohle je vědomé rozhodnutí, ne nedopatření:
//!   1. **Aktivita není vzorek.** Fronta vzorků drží ploché `[metrika, čas,
//!      hodnota]`. Aktivita je INTERVAL se sportem, subsportem a vzdáleností —
//!      do trojice se nevejde a rozšířit tvar by znamenalo variantní záznamy
//!      v jedné frontě.
//!   2. **`clearSent(count)` počítá kusy.** Kdyby v jedné frontě ležely dva
//!      různé tvary, počítání odeslaných by přestalo sedět s tím, co server
//!      potvrdil — a to je jediné, o co se posun kurzoru opírá.
//!   3. **Jiný strop a jiná priorita.** Vzorků je 500 a při přetečení se
//!      zahazují. Aktivit jsou jednotky denně a jsou nenahraditelné (vzorek
//!      tepu se za pět minut naměří nový, včerejší běh už ne). Musí mít vlastní,
//!      malý strop a nesmí je vytlačit lavina vzorků po výpadku.
//!   4. **Musí odejít i bez vzorků.** Když je fronta vzorků prázdná, dávka se
//!      dřív vůbec neposílala. Aktivita se ale poslat musí.
//!
//! ⚠️ KAŽDÉ VOLÁNÍ JE V TRY/CATCH. Chyba ve sběru aktivit nesmí shodit sběr
//! metrik ani odeslání dávky (železné pravidlo zadání č. 3).
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md` a
//! `docs/RESEARCH-aktivity-a-maximum-metrik-2026-08-26.md`.
(:background)
module GlucoBiteActivities {

    //! Fronta aktivit čekajících na potvrzení serverem.
    const QUEUE_KEY = "qa_v2";
    //! Kurzor „poslední začátek aktivity, který server POTVRDIL, že má".
    //! ⚠️ ZÁMĚRNĚ mimo `GlucoBiteCursors.METRICS` — ten seznam popisuje metriky
    //! vzorků a `readFrom` na něj pouští 48hodinový strop stáří. Aktivita stará
    //! tři dny je pořád plnohodnotná informace, vzorek tepu ne.
    const CURSOR_KEY = "cur_activity";
    //! Krátkodobá schránka na `{ sport, subSport }` z `onActivityCompleted`.
    const EVENTS_KEY = "act_ev";
    //! Diagnostika: kolikrát nás událost probudila (pozitivní detekce — bez
    //! toho nejde poznat rozdíl mezi „nesportuje se" a „událost nechodí").
    const EVENT_COUNT_KEY = "act_ev_n";
    //! Diagnostika: kolik aktivit jsme kdy zařadili do fronty.
    const SEEN_COUNT_KEY = "act_seen_n";
    //! Diagnostika: kolikrát jsme zahodili nesmyslnou vzdálenost (viz `_distance`).
    const DIST_DROP_KEY = "act_dist_drop";
    //! Diagnostika: kolik aktivit jsme zahodili kvůli stropu fronty.
    //! ⚠️ Doplněno 2026-08-27 — `_trim` do té doby zahazoval TIŠE. U vzorků na
    //! to je `q_dropped`, u aktivit nebylo nic, přitom aktivita je podle
    //! komentáře výš NENAHRADITELNÁ (vzorek tepu se za pět minut naměří nový,
    //! včerejší běh už ne). Mlčící ořez nenahraditelných dat je přesně ta
    //! tichá porucha, kterou tenhle projekt zakazuje.
    //!
    //! ⚠️ Od W30 (2026-08-28) by tohle číslo mělo zůstat na nule navždy —
    //! fronta se ořezává ZEZADU (nejnovější) a ty se příští cyklus přečtou
    //! znovu, viz `QUEUE_DEFER_KEY`. Klíč zůstává kvůli starým instalacím;
    //! kdyby po upgradu ROSTL, je někde další cesta, která zahazuje.
    const QUEUE_DROP_KEY = "act_q_drop";
    //! ⭐ W30: kolik aktivit se NEVEŠLO do fronty, a proto se pošlou později.
    //! ⛔ TOHLE NENÍ ZTRÁTA. Fronta drží NEJSTARŠÍ `MAX_QUEUE` (ty odejdou
    //! první a posunou kurzor), přebytek je vždycky NOVĚJŠÍ než kurzor, takže
    //! ho příští sken historie najde znovu. Během doháněcí vlny (103 aktivit
    //! po opravě) tohle číslo poroste — a je to správně.
    const QUEUE_DEFER_KEY = "act_q_defer";
    //! Diagnostika: kolik položek historie jsme zahodili, protože jim
    //! CHYBĚLO POVINNÉ POLE — viz `_toEntry`.
    //! ⚠️ W30 (2026-08-28): povinná pole jsou už jen **začátek a trvání**;
    //! chybějící sport aktivitu ⛔ NEZAHAZUJE (doplní se `SPORT_GENERIC`).
    //! Tohle je SOUČET; rozpad po polích je v `act_sk_*` níž a na hodinkách
    //! na stránce „Aktivity 2".
    //!
    //! ⚠️ Doplněno 2026-08-27 (W27). Do té doby se aktivita bez sportu nebo
    //! bez trvání zahodila TIŠE a nešlo odlišit „uživatel necvičil" od
    //! „historie nám vrací záznamy, se kterými si neumíme poradit".
    //! ⭐ Pravidlo pozitivní detekce: sledujeme STAV („co jsme zahodili?"),
    //! ne příznak selhání. Roste-li tohle číslo a `act_seen_n` stojí, je
    //! problém ve čtení historie, ne v tom, že se nesportuje.
    //! ⛔ Nezapočítávají se sem aktivity za kurzorem („už poslané") —
    //!    to je normální stav každého cyklu.
    //! ⭐ W30: položka bez `startTime` se naopak počítá **taky** (a zvlášť do
    //!    `act_sk_st`). Do W30 se vracela TIŠE s odůvodněním „bez času se nedá
    //!    říct, jestli ji už nemáme" — jenže to je odůvodnění pro to, proč ji
    //!    nejde ZAŘADIT, ⛔ ne pro to, proč o ní nemá nikdo vědět.
    //!
    //! ⚠️ JAK TO ČÍST: historie se prochází znovu KAŽDÝ cyklus, takže jedna
    //! trvale nečitelná položka přidá +1 při každém průchodu. Číslo je tedy
    //! spíš RYCHLOST než počet — zajímavé je, jestli **roste**, ne jak je
    //! velké. (Stejně se chová i `act_dist_drop`.)
    const SKIP_COUNT_KEY = "act_skip_n";

    // ═══ ⭐⭐ W30 (2026-08-28): ROZPAD „PROČ SE ZAHODILA" ═══════════════════
    //
    // 🔴 PROČ TO PŘIBYLO. Na reálném Venu Sq 2 svítilo `act_skip_n = 103`,
    // `act_seen_n` prázdné a serverová tabulka `garmin_activities` měla NULA
    // řádků. Tedy: **hodinky aktivity v historii mají a widget je všechny
    // zahazuje** — ale z jednoho společného počítadla ⛔ NEŠLO POZNAT, KTERÉ
    // POLE za to může. Diagnostika říkala „něco je špatně", což je přesně to,
    // co tenhle projekt považuje za nedostatečné.
    //
    // ⭐ Každý důvod má teď vlastní počítadlo. Po instalaci stačí jeden pohled
    // na stránku „Aktivity 2" a je jasné, jestli je problém v čase, v trvání,
    // v jednotkách, nebo nikde.
    //
    //! Chybí (nebo nejde přečíst) `startTime`. Bez času není idempotenční klíč.
    //!
    //! ⚠️ W35 (2026-08-31): **⛔ NENÍ TO PORUCHA.** Dokumentace Garminu uvádí
    //! `UserProfile.UserActivity.startTime` jako `Time.Moment or **Null**` —
    //! prázdný čas je tedy legitimní stav záznamu. Zahodit takovou položku je
    //! JEDINÁ správná odpověď (`start_ts` je klíč idempotence i kurzor a
    //! dopočítat ho by znamenalo vymyslet čas tréninku v lékařských datech).
    //! ⭐ Proto se to na stránce „Aktivity 2" kreslí ŠEDĚ, ⛔ ne červeně.
    //! ⚠️ Nálezem to je teprve tehdy, když číslo roste PŘI KAŽDÉM skenu —
    //! to by znamenalo výjimku ze čtení pole, ne jeden pokažený záznam.
    const SKIP_START_KEY = "act_sk_st";
    //! Chybí (nebo nejde přečíst) `duration`.
    const SKIP_DUR_KEY = "act_sk_du";
    //! Trvání se přečetlo, ale je mimo ⟨60, 86 400⟩ s — server takové odmítne
    //! (`activity_bad_duration`), takže se zahodí už tady.
    const SKIP_LEN_KEY = "act_sk_len";
    //! ⭐ POSLEDNÍ NESMYSLNÉ TRVÁNÍ (sekundy). ⚠️ Není to počítadlo, je to
    //! VZOREK — kdyby `duration` chodilo v jiné jednotce (minuty, milisekundy),
    //! pozná se to jediným pohledem: „45" vs. „2 700 000".
    const LAST_BAD_DUR_KEY = "act_sk_dv";
    //! ⭐ Kolikrát u aktivity CHYBĚL SPORT a doplnil se `SPORT_GENERIC`.
    //! ⛔ Aktivitu to už nezahazuje — viz `_toEntry`.
    const SPORT_FALLBACK_KEY = "act_sport0";

    // ═══ ⭐ STAV POSLEDNÍHO CYKLU (⛔ ne počítadla — přepisuje se) ══════════
    //
    // ⭐ Tohle je ta trojice, která na otázku „proč nechodí aktivity?" odpoví
    // sama, bez serveru a bez logů:
    //   `act_scan_n = -1`                 → historii nejde ani OTEVŘÍT
    //                                       (oprávnění / model)
    //   `act_scan_n = 0`                  → historie je prázdná
    //   `act_scan_n > 0, act_new_n = 0`   → všechno je potvrzené, NEBO je
    //                                       špatně kurzor / okno stáří —
    //                                       ⛔ ne čtení polí
    //   `act_new_n > 0, act_ok_n = 0`     → problém je VALIDACE POLÍ; které
    //                                       přesně, řeknou počítadla výš —
    //                                       ⚠️ POKUD to nevysvětlí
    //                                       `act_short_n` (viz níž), pak je
    //                                       to jen „nebylo co poslat"
    //! Kolik položek historie jsme v posledním cyklu prošli.
    const SCAN_COUNT_KEY = "act_scan_n";
    //! Kolik z nich bylo NOVÝCH (za kurzorem a ne z budoucnosti).
    const NEW_COUNT_KEY = "act_new_n";
    //! Kolik z nich prošlo validací a šlo zařadit.
    const OK_COUNT_KEY = "act_ok_n";
    //! ⭐ Kolik z nich se zahodilo z NEŠKODNÉHO důvodu — tedy „nebylo co
    //! poslat", ⛔ ne „něco je rozbité" (W31, 2026-08-28).
    //!
    //! PROČ TO VZNIKLO: v historii hodinek ležela jediná 33sekundová položka.
    //! Validace ji správně zahodila (`MIN_DURATION_S` = 60 s, server by ji
    //! stejně odmítl jako `activity_bad_duration`) — a diagnostika z toho
    //! udělala **červené `Nove/prijato 1/0`**, tedy poplach. ⛔ Jenže tohle
    //! není porucha: hodinky historii čtou, validace funguje a odeslat prostě
    //! není co. Červená patří stavu „vidím tréninky a ani jeden neprojde",
    //! ⛔ ne stavu „ten jediný trénink byla půlminuta".
    //!
    //! ⚠️ Je to stav POSLEDNÍHO CYKLU (přepisuje se), ⛔ ne počítadlo —
    //! stejně jako `act_new_n` a `act_ok_n`, se kterými se čte společně.
    //! Kumulativní protějšek je `act_sk_len` na stránce 10/11.
    const SHORT_COUNT_KEY = "act_short_n";

    // ═══ ⭐⭐⭐ W38 (2026-09-02): „PROHLEDANO 2, NOVE 0/0" NEBYLA ODPOVĚĎ ════
    //
    // 🔴 NÁLEZ Z PROVOZU (1.13.0, Venu Sq 2). Na hodinkách stálo:
    //     Prohledano 2 · Nove/prijato 0/0 · Videno 1 · Bez casu 5
    // a majitel z toho ⛔ NEDOKÁZAL POZNAT, jestli jeho trénink odešel.
    // A neměl jak — protože ⭐ **NEJČASTĚJŠÍ VÝSLEDEK CELÉHO SKENU NEMĚL
    // ŽÁDNÉ ČÍSLO.** Položka, která je za kurzorem (tj. server ji už má),
    // se v `_toEntry` vracela ÚPLNĚ TIŠE: nezvedla `act_new_n`, nezvedla
    // `act_skip_n`, nezvedla nic. Stav „všechno je odeslané" (⭐ v pořádku)
    // a stav „kurzor přeskočil něco neodeslaného" (🔴 ztráta dat) tedy
    // vypadaly na displeji ÚPLNĚ STEJNĚ — `0/0`.
    //
    // ⚠️ Komentář u `SCAN_COUNT_KEY` výš to dokonce PŘIZNÁVAL
    // („`act_scan_n > 0, act_new_n = 0` → všechno je potvrzené, NEBO je
    // špatně kurzor") a nechal to tak. To je přesně ta „diagnostika, která
    // říká *něco je jinak*", kterou tenhle projekt zakazuje.
    //
    //! ⭐ Kolik položek posledního skenu bylo TIŠE PŘESKOČENO, protože je
    //! server podle kurzoru **už má** (`start <= from`).
    //! ⛔ Není to ztráta — je to ten ⭐ POZITIVNÍ DŮKAZ, že se sběr uzavřel:
    //! když `act_old_n == act_scan_n`, je v historii jen to, co je na serveru.
    //! ⚠️ Stav POSLEDNÍHO SKENU (přepisuje se), ⛔ ne počítadlo.
    const OLD_COUNT_KEY = "act_old_n";

    //! ⭐ Kolik položek posledního skenu nemělo čitelný `startTime`.
    //!
    //! 🔴 PROČ TO MUSÍ BÝT ZVLÁŠŤ OD `act_sk_st`. Majitel se nad diagnostikou
    //! ptal doslova: *„to je divný, že 5 nemá čas — aktivity by tam měly být
    //! dvě."* ⭐ Rozpor je zdánlivý: `act_sk_st` je POČÍTADLO OD INSTALACE
    //! a historie se prochází při každém skenu, takže **jedna** položka bez
    //! času přidá +1 pokaždé. „5" tedy nikdy neznamenalo pět aktivit —
    //! znamenalo pět PRŮCHODŮ. ⛔ A z jednoho čísla se to poznat nedalo.
    //!
    //! ⭐ Tenhle klíč na to odpovídá jedním pohledem: `Bez casu 5 (ted 0)`
    //! = „stalo se to pětkrát někdy, ⛔ ale právě teď se to neděje".
    //! `5 (ted 2)` = děje se to TEĎ a jsou to dvě položky.
    //! ⚠️ Stav POSLEDNÍHO SKENU (přepisuje se), ⛔ ne počítadlo.
    const SKIP_START_NOW_KEY = "act_st_n";

    //! ⭐ Kolik skenů PO SOBĚ vidělo položku bez času. Řídí zrychlený sken
    //! níž (`NOTIME_STREAK_MAX`).
    const NOTIME_STREAK_KEY = "act_st_run";

    //! ⭐⭐ Kolikrát nejvýš se kvůli položce bez času skenuje MIMO POŘADÍ.
    //!
    //! PROČ TO EXISTUJE: nejpravděpodobnější důvod prázdného `startTime` je,
    //! že se záznam **právě zapisuje** — sken totiž běží mimo jiné hned po
    //! `onActivityCompleted` (úniková cesta ③ v `shouldScan`), tedy v ten
    //! nejhorší možný okamžik, v sekundě konce tréninku. Bez tohohle by se
    //! na další pokus čekalo celých `SCAN_MIN_GAP_S` = 30 minut.
    //!
    //! ⛔⛔ PROČ JE TO TVRDĚ OMEZENÉ NA TŘI. Kdyby v historii ležela položka
    //! bez času TRVALE, neomezené opakování by vrátilo sken do každého
    //! pětiminutového cyklu — tedy přesně tu spotřebu baterie, kvůli které
    //! W33 vzniklo. Série se počítá, stropuje a při prvním skenu bez takové
    //! položky se ⭐ nuluje. Nejhorší možný dopad je proto **dva skeny navíc
    //! na jednu událost**, ⛔ ne trvalá změna kadence.
    //! ⚠️ Se stropem 3 to jsou konkrétně DVA zrychlené skeny (série 1 a 2),
    //! tedy nový pokus za ~5 a ~10 minut; třetí už zase čeká na 30 minut.
    const NOTIME_STREAK_MAX = 3;

    // ═══ ⭐⭐ W33 (2026-08-28): SKEN HISTORIE UŽ NEBĚŽÍ KAŽDÝ CYKLUS ═════════
    //
    // 🔴 CO SE TÍM OPRAVUJE — a ⛔ CO NE.
    // Majitel hlásil rychlejší vybíjení a hlavním podezřelým byl `MAX_SCAN`
    // = 250. ⭐ **Ten podezřelý je nevinný**, a je to na hodinkách vidět:
    // stránka „Aktivity" ukazuje `Prohledano 1`. `MAX_SCAN` je STROP, ne počet
    // průchodů — iterátor sám skončí po jediné položce a smyčka se protočí
    // jednou. 250 nestojí nic. ⛔ Neměnit ho zpátky: chrání pořadí kurzoru
    // (viz `MAX_SCAN`).
    //
    // ⭐ CO STOJÍ OPRAVDU. Sken sám o sobě: otevřít `getUserActivityHistory()`
    // (čtení z úložiště aktivit) + zápisy do `Application.Storage`, které
    // z něj padají. Na tomhle konkrétním zařízení leží v historii jediná
    // **33sekundová** položka. Kurzor je prázdný (server nikdy nic nepotvrdil),
    // takže spadne do okna 29 dnů, projde jako „nová", pohoří na `MIN_DURATION_S`
    // a zapíše `act_sk_len` + `act_skip_n` + `act_sk_dv`. K tomu čtyři stavové
    // klíče a schránka událostí. **Osm zápisů do flash každých pět minut,
    // 2 300 denně — a všech 2 300 jen o tom, že ta půlminuta je pořád krátká.**
    //
    // ⭐ ŘEŠENÍ: sken jednou za `SCAN_MIN_GAP_S`, s TŘEMI únikovými cestami,
    // aby se nic neopozdilo tam, kde na tom záleží (viz `shouldScan`).
    //
    // ⚠️ CENA: dokončená aktivita může na server dorazit až o půl hodiny
    // později. ⛔ To NENÍ ztráta a ⛔ ani zpoždění, které by někdo poznal:
    // aktivity se stejně posílají v dávkách po dvaceti a čtou se z reportu,
    // ⛔ ne z displeje. Glykémie ani alarmy se tím nedotknou vůbec — ty jedou
    // vlastní cestou (`/current`) každý cyklus.
    //
    //! Jak často nejvýš prohledávat historii aktivit.
    const SCAN_MIN_GAP_S = 30 * 60;

    //! Kdy naposledy sken proběhl (čas hodinek).
    const SCAN_AT_KEY = "act_scan_at";

    //! ⭐ „Poslední sken nestihl všechno" — během doháněcí vlny (100+ aktivit
    //! v historii, fronta bere 20 za cyklus). Dokud je `1`, skenuje se KAŽDÝ
    //! cyklus, aby se backlog nevlekl půl dne.
    //! ⛔ Bez tohohle by úspora zpomalila právě ten případ, kvůli kterému se
    //! `MAX_SCAN` zvedalo na 250.
    const SCAN_MORE_KEY = "act_scan_more";

    //! ⭐ Náhradní sport, když ho historie nedodá. `Activity.SPORT_GENERIC` = 0
    //! a je to LEGITIMNÍ hodnota enumu, ne výplň — server má `sport` NOT NULL
    //! a bere 0–255.
    //! ⚠️ Číslem, ⛔ ne `Activity.SPORT_GENERIC`: import `Toybox.Activity` by
    //! do `(:background)` (a tím i do glance) přitáhl celý modul kvůli jedné
    //! konstantě. Stejné pravidlo jako u záporných BLE kódů v pozadí.
    const SPORT_GENERIC = 0;

    //! Strop fronty. Aktivit jsou jednotky denně — 20 je několik dní bez spojení.
    const MAX_QUEUE = 20;
    //! Kolik aktivit nejvýš odejde v jedné dávce (kontrakt v2).
    //!
    //! ~~⚠️ TOHLE SE PŘIČÍTÁ K VELIKOSTI REQUESTU, na kterou `GlucoBiteQueue`
    //! nedosáhne (2026-08-27).~~ ⭐ 1.25.0 (nález #3): **už dosáhne.** Kolik
    //! aktivit se v cyklu přiloží, říká `GlucoBiteQueue.actBudget()` (aktivita
    //! stojí `ACT_WEIGHT` vzorků z téhož `batch_limit`, nejvýš půlka rozpočtu).
    //! Tohle je od té doby jen HORNÍ STROP z kontraktu — `snapshot(budget)`
    //! bere menší z obou. Při výchozím limitu 40 to jsou 3 aktivity, na
    //! stropu 120 deset; dvacet se reálně nepřiloží nikdy.
    const MAX_BATCH = 20;

    //! Kolik událostí `onActivityCompleted` si pamatujeme, než je spáruje
    //! historie. Víc než pár jich mezi dvěma cykly reálně nevznikne.
    const MAX_EVENTS = 5;
    //! Po téhle době je nespárovaná událost k ničemu — historie ji buď dohnala,
    //! nebo se ta aktivita do historie nikdy nedostala.
    const EVENT_TTL_S = 6 * 60 * 60;

    //! Jak daleko zpět bereme aktivity při PRVNÍM běhu (nebo po přeinstalaci).
    //!
    //! ⭐ W30 (2026-08-28): ze 7 dnů na **29**, tedy na strop, který server
    //! stejně uzná. Původních sedm dnů bylo opatrnictví převzaté od vzorků —
    //! jenže vzorků je 15 za cyklus a aktivit pár týdně. Uživatel, který
    //! widget nainstaluje v neděli, o celý předchozí měsíc tréninků přijít
    //! nemusí a **fronta se stejně posílá po dvaceti kusech za cyklus**, takže
    //! „přeteklá první dávka" tu vzniknout nemůže (viz `MAX_BATCH`).
    //!
    //! ⚠️ ZÁMĚRNĚ 29, ⛔ ne 30. Server odmítá starší než 30 dní
    //! (`MAX_ACTIVITY_AGE`) a mezi zařazením do fronty a doručením uplyne
    //! klidně hodina. Aktivita přesně na hraně by se poslala, dostala
    //! `activity_stale` a **nikdy by neposunula kurzor** — tedy by se zkoušela
    //! posílat pořád dokola a blokovala tím zbytek.
    const FIRST_RUN_WINDOW_S = 29 * 24 * 60 * 60;
    //! Nejstarší aktivita, kterou má smysl posílat. Server starší odmítne.
    //! ⚠️ Stejná bezpečnostní rezerva a stejný důvod jako u okna výš.
    const MAX_AGE_S = 29 * 24 * 60 * 60;

    //! Meze trvání dle kontraktu — pod minutu to není trénink, nad den je to
    //! pokažený záznam.
    const MIN_DURATION_S = 60;
    const MAX_DURATION_S = 86400;

    //! Tolerance při párování události s koncem aktivity z historie.
    //! Načasování `onActivityCompleted` není v dokumentaci definované.
    const MATCH_TOLERANCE_S = 300;

    //! Kolik položek historie nejvýš projdeme v jednom cyklu.
    //!
    //! ═══ ⭐⭐ 30 → 250 (W30, 2026-08-28) — TOHLE NENÍ KOSMETIKA ═══════════
    //! Dokumentace NEŘÍKÁ, v jakém pořadí iterátor chodí. Se stropem 30 to byla
    //! **jednosměrná past**: kdyby historie chodila od nejnovější (což je
    //! pravděpodobné) a v ní leželo 103 tréninků, viděli bychom vždycky jen
    //! nejnovějších 30. Fronta by se z nich naplnila, server by potvrdil
    //! kurzor kdesi uprostřed — a **73 starších by se už nikdy nevešlo za
    //! kurzor**. Kurzor jde totiž JEN DOPŘEDU (a musí, jinak se posílá dokola).
    //!
    //! ⭐ ÚPLNÝ PRŮCHOD ODSTRAŇUJE ZÁVISLOST NA POŘADÍ. Když projdeme celou
    //! historii, je jedno, jak iterátor chodí: nejstarší nepotvrzenou aktivitu
    //! najdeme vždycky. To je ta vlastnost, kvůli které se to zvedlo.
    //!
    //! ⚠️ CENA JE MALÁ, a je spočítaná: položka za kurzorem se odbyde JEDNÍM
    //! čtením `startTime` a porovnáním (viz `_toEntry`), fronta je pořád
    //! stropovaná na `MAX_QUEUE`, takže paměť background procesu (32–64 kB)
    //! neroste s délkou historie. Iterátor sám skončí dřív, když je historie
    //! kratší.
    const MAX_SCAN = 250;

    //! Nejvyšší přijatelná průměrná rychlost (m/s). ~30 m/s = 108 km/h.
    //! Slouží jako JEDNOTKOVÁ POJISTKA, viz `_distance`.
    const MAX_SPEED_MS = 30;


    // ═══════════════════════════════════════════════════════════════════════
    //  ① Událost „aktivita skončila"
    // ═══════════════════════════════════════════════════════════════════════

    //! Zapamatuj si `{ sport, subSport }` z `onActivityCompleted`.
    //!
    //! ⚠️ TADY SE NESMÍ DĚLAT NIC VÍC. Je to zvláštní probuzení background
    //! procesu mimo pětiminutový cyklus; síť ani čtení historie sem nepatří
    //! (podle fóra může `Activity.getActivityInfo()` hned po události vrátit
    //! `null`, protože aktivita už je ukončená).
    function noteCompleted(activity) as Void {
        try {
            var sport = null;
            var subSport = null;
            if (activity instanceof Lang.Dictionary) {
                if (activity.hasKey(:sport)) { sport = activity[:sport]; }
                if (activity.hasKey(:subSport)) { subSport = activity[:subSport]; }
            }
            if (!(sport instanceof Lang.Number)) { return; }

            var now = Time.now().value();
            var events = _loadEvents();
            events.add([sport, (subSport instanceof Lang.Number) ? subSport : null, now]);
            // Nejstarší ven — schránka je krátkodobá.
            while (events.size() > MAX_EVENTS) {
                events = events.slice(1, events.size());
            }
            Application.Storage.setValue(EVENTS_KEY, events);
            _bump(EVENT_COUNT_KEY, 1);
        } catch (e) {
            // Ztráta subSportu je nepříjemná, pád background procesu horší.
        }
    }


    // ═══════════════════════════════════════════════════════════════════════
    //  ② Historie — běží KAŽDÝ cyklus
    // ═══════════════════════════════════════════════════════════════════════

    //! Přečti dokončené aktivity za kurzorem a zařaď je do fronty.
    //!
    //! ⚠️ `UserProfile` vyžaduje oprávnění `UserProfile` v manifestu. Bez něj
    //! volání skončí výjimkou — proto try/catch a proto se úspěch zapisuje do
    //! diagnostiky (`act_seen_n`). Ticho v téhle větvi se jinak nedá odlišit
    //! od „uživatel prostě necvičil".
    //! ⭐ Má se v tomhle cyklu vůbec skenovat? Viz rozbor u `SCAN_MIN_GAP_S`.
    //!
    //! ⛔ ČTYŘI ÚNIKOVÉ CESTY — každá pokrývá případ, kdy by čekání škodilo
    //! (④ přibyla ve W38, viz `NOTIME_STREAK_MAX`):
    //!   ① **ještě jsme neskenovali** (čerstvá instalace, po odpárování) —
    //!      ⭐ ať se po nasazení hned pozná, že sběr funguje,
    //!   ② **doháněcí vlna** (`act_scan_more`) — fronta se plní po dvaceti
    //!      a musí se stíhat vyprazdňovat,
    //!   ③ **právě skončila aktivita** — `onActivityCompleted` uložil událost
    //!      NOVĚJŠÍ, než byl poslední sken. ⭐ Tohle je pozitivní detekce
    //!      v čisté podobě: neptáme se „vypršel timer?", ptáme se „přibylo
    //!      něco, co ještě nemám?".
    //!
    //! ⚠️ Bod ③ je jednorázový ZE SVÉ PODSTATY: sken si zapíše čas, takže
    //! tatáž událost už podruhé nic nespustí. ⛔ Kdyby se místo porovnání času
    //! testovalo jen „jsou tam nějaké události?", nespárovaná událost by
    //! skenovala každý cyklus po celých šest hodin své TTL.
    //!
    //! ⛔ ZÁMĚRNĚ SE NEPTÁ NA `_cursor() == null`. Vypadá to jako rozumná
    //! čtvrtá cesta („server ještě nic nepotvrdil"), ale na reálném zařízení
    //! je kurzor prázdný TRVALE (jediná aktivita v historii je 33 s a nikdy
    //! neprojde) — a bylo by z toho přesně to skenování každých pět minut,
    //! kvůli kterému tahle funkce vznikla.
    function shouldScan(now as Lang.Number) as Lang.Boolean {
        try {
            var last = _num(SCAN_AT_KEY);
            if (last == null) { return true; }
            var lastN = last as Lang.Number;
            // Přehozené hodiny hodinek → radši skenovat.
            if (now < lastN) { return true; }
            if ((now - lastN) >= SCAN_MIN_GAP_S) { return true; }

            var more = _num(SCAN_MORE_KEY);
            if (more != null && (more as Lang.Number) == 1) { return true; }

            // ⭐ ④ (W38) POSLEDNÍ SKEN VIDĚL POLOŽKU BEZ ČASU → zkus to znovu
            // dřív. Záznam se pravděpodobně zrovna dopisoval (sken běží i hned
            // po `onActivityCompleted`, tedy v sekundě konce tréninku).
            // ⛔ TVRDĚ OMEZENO: série se stropuje na `NOTIME_STREAK_MAX`, takže
            // trvale nečitelná položka ⛔ NEMŮŽE vrátit sken do každého cyklu —
            // to by byla zpátky spotřeba, kvůli které vzniklo W33.
            var streak = _num(NOTIME_STREAK_KEY);
            if (streak != null) {
                var streakN = streak as Lang.Number;
                if (streakN > 0 && streakN < NOTIME_STREAK_MAX) { return true; }
            }

            var newest = _newestEventTs();
            if (newest != null && (newest as Lang.Number) > lastN) { return true; }
        } catch (e) {
            // Nejde-li se rozhodnout, skenuj. ⛔ Úspora nikdy nesmí vyhrát
            // nad sběrem dat.
            return true;
        }
        return false;
    }

    //! Čas nejnovější uložené události `onActivityCompleted`, nebo `null`.
    //! ⚠️ Uvnitř se počítá s `-1` místo `null` a teprve návrat se převede.
    //! ⛔ Záměrně: `(best as Lang.Number)` nad proměnnou, která ještě může být
    //! `null`, je přesně ta konstrukce, kterou typový kontrolor SDK v tomhle
    //! projektu ⛔ opakovaně odmítl.
    function _newestEventTs() as Lang.Number or Null {
        var best = -1;
        var events = _loadEvents();
        for (var i = 0; i < events.size(); i += 1) {
            var ev = events[i];
            if (!(ev instanceof Lang.Array) || ev.size() < 3) { continue; }
            var ts = ev[2];
            if (!(ts instanceof Lang.Number)) { continue; }
            var tsN = ts as Lang.Number;
            if (tsN > best) { best = tsN; }
        }
        if (best < 0) { return null; }
        return best;
    }

    function _num(key as Lang.String) as Lang.Number or Null {
        try {
            var v = Application.Storage.getValue(key);
            if (v instanceof Lang.Number) { return v; }
        } catch (e) {}
        return null;
    }

    function collect(now as Lang.Number) as Lang.Number {
        // ⭐ W33: brzda skenu. ⛔ Je uvnitř `collect` schválně — kdyby ji měl
        // hlídat volající, dřív nebo později vznikne druhé volání, které na ni
        // zapomene.
        if (!shouldScan(now)) { return 0; }
        _note(SCAN_AT_KEY, now);
        // ⭐ 1.28.0: razítko fáze — kdyby sken umřel (OOM), příští cyklus ho
        // jednou vynechá (`GlucoBiteQueue.crashCheck`). Jen tady, ⛔ ne každý
        // cyklus: sken běží à 30 min. Smaže `GlucoBiteBackground._unstage`.
        Application.Storage.setValue(GlucoBiteQueue.STAGE_KEY, GlucoBiteQueue.STAGE_ACT);

        var added = 0;
        try {
            var cursor = _cursor();
            var floorTs = now - MAX_AGE_S;
            var from = cursor;
            if (from == null) {
                from = now - FIRST_RUN_WINDOW_S;
            }
            if (from < floorTs) { from = floorTs; }

            var iter = UserProfile.getUserActivityHistory();
            if (iter == null) {
                // ⭐ „Historii nejde ani otevřít" je JINÝ STAV než „historie je
                // prázdná" a musí se dát odlišit — jinak se to zase svede na
                // to, že se nesportuje.
                _note(SCAN_COUNT_KEY, -1);
                return 0;
            }

            var events = _pruneEvents(now);
            var queue = _loadQueue();
            // ⚠️ Pole místo dvou lokálek: Monkey C nemá výstupní parametry
            // a `_toEntry` musí umět nahlásit „tuhle jsem viděl jako novou"
            // i „tuhle jsem přijal". Pole se předává odkazem.
            //   stats[0] = kandidátů za kurzorem, stats[1] = přijatých,
            //   stats[2] = ⭐ zahozených z NEŠKODNÉHO důvodu (krátké trvání),
            //   stats[3] = ⭐ W38: bez čitelného `startTime` (V TOMTO skenu),
            //   stats[4] = ⭐ W38: TIŠE přeskočených, protože je server už má
            var stats = [0, 0, 0, 0, 0];
            var changed = false;
            var scanned = 0;
            var deferred = 0;
            var item = iter.next();
            while (item != null && scanned < MAX_SCAN) {
                scanned += 1;
                var entry = _toEntry(item, from, now, events, stats);
                if (entry != null) {
                    var startTs = entry[0] as Lang.Number;
                    if (!_alreadyQueued(queue, startTs)) {
                        // ⚡ ZKRATKA: fronta je plná a tahle aktivita je
                        // novější než ta nejnovější v ní → stejně by se hned
                        // ořízla. Během doháněcí vlny (100+ aktivit v historii)
                        // to ušetří stovku alokací pole za cyklus, a paměť
                        // background procesu je 32–64 kB.
                        // ⛔ NENÍ to ztráta — položka je novější než kurzor,
                        //    takže ji příští sken najde znovu.
                        if (queue.size() >= MAX_QUEUE
                                && _startOf(queue[queue.size() - 1]) <= startTs) {
                            deferred += 1;
                        } else {
                            // ⭐⭐ VZESTUPNĚ A OŘEZ ZEZADU — viz `_insertAsc`.
                            queue = _insertAsc(queue, entry);
                            if (queue.size() > MAX_QUEUE) {
                                queue = queue.slice(0, MAX_QUEUE);
                                deferred += 1;
                            }
                            changed = true;
                            added += 1;
                        }
                    }
                }
                item = iter.next();
            }

            if (changed) {
                _saveQueue(queue);
                if (added > 0) { _bump(SEEN_COUNT_KEY, added); }
            }
            // ⚠️ MIMO `changed`: odložit se dá i tehdy, když se frontou vůbec
            // nehnulo (plná fronta + samé novější položky). Kdyby to bylo
            // uvnitř, nejčastější případ doháněcí vlny by se ⛔ vůbec nezapsal.
            if (deferred > 0) { _bump(QUEUE_DEFER_KEY, deferred); }
            // ⭐ W33: schránka událostí se zapisuje, ⛔ jen když je co zapsat.
            // Prázdné pole přes prázdné pole je zápis do flash za nic.
            _saveEvents(events);

            // ⭐ W33: „zbylo toho víc, než se vešlo" → příští cyklus skenuj
            // znovu. Viz `SCAN_MORE_KEY`.
            _noteIf(SCAN_MORE_KEY, deferred > 0 ? 1 : 0);

            // ⭐ STAV POSLEDNÍHO SKENU — ⛔ přepisuje se, nesčítá. Právě proto
            // se z něj dá číst „co se děje TEĎ", zatímco počítadla výš říkají
            // „co se kdy stalo".
            // ⚠️ W33: od zavedení brzdy skenu je to stav POSLEDNÍHO SKENU,
            // ⛔ ne posledního cyklu — sken jede řidčeji než cyklus. Na čtení
            // to nic nemění (čísla se stejně mezi skeny neměnila), ale kdo
            // z toho bude vyvozovat „kdy to naposledy běželo", ať se dívá na
            // `act_scan_at`.
            _noteIf(SCAN_COUNT_KEY, scanned);
            _noteIf(NEW_COUNT_KEY, stats[0] as Lang.Number);
            _noteIf(OK_COUNT_KEY, stats[1] as Lang.Number);
            // ⭐ Bez tohohle nejde odlišit „server / validace to zahazuje"
            // od „nebylo co poslat" — viz `SHORT_COUNT_KEY`.
            _noteIf(SHORT_COUNT_KEY, stats[2] as Lang.Number);

            // ⭐⭐ W38: DVĚ ČÍSLA, KTERÁ DOSUD CHYBĚLA.
            //   `act_old_n` = kolik položek server podle kurzoru UŽ MÁ. Když
            //      se rovná `act_scan_n`, je `0/0` ⭐ DŮKAZ, že je hotovo —
            //      ⛔ ne mlčení, ze kterého nejde nic vyčíst.
            //   `act_st_n`  = kolik jich TEĎ nemá čitelný `startTime`. Vedle
            //      kumulativního `act_sk_st` z toho jde poznat „děje se to"
            //      od „stalo se to kdysi" ⛔ bez čekání na druhý odečet.
            _noteIf(OLD_COUNT_KEY, stats[4] as Lang.Number);
            _noteIf(SKIP_START_NOW_KEY, stats[3] as Lang.Number);

            // ⭐ Zrychlený sken po položce bez času — a jeho STROP.
            // ⛔ Série se nuluje při PRVNÍM skenu bez takové položky, takže
            // přechodná nečitelnost stojí nejvýš dva skeny navíc; trvalá
            // nečitelnost se po `NOTIME_STREAK_MAX` sama utne a kadence se
            // vrátí na 30 minut. Viz `NOTIME_STREAK_MAX`.
            // ⚠️ ⛔ ŽÁDNÝ ternární operátor s castem — v tomhle projektu je
            // ověřené, že `x as Lang.Number` projde AŽ ZA null-kontrolou
            // (viz `shouldScan`), zatímco nad ještě-nullable proměnnou to
            // typový kontrolor SDK odmítal.
            var streakN = 0;
            var prevStreak = _num(NOTIME_STREAK_KEY);
            if (prevStreak != null) { streakN = prevStreak as Lang.Number; }
            if ((stats[3] as Lang.Number) > 0) {
                if (streakN < NOTIME_STREAK_MAX) { streakN += 1; }
            } else {
                streakN = 0;
            }
            _noteIf(NOTIME_STREAK_KEY, streakN);
        } catch (e) {
            // Nedostupná historie nesmí zabránit odeslání vzorků.
        }
        return added;
    }

    //! Převede jednu položku historie na plochý záznam fronty, nebo `null`,
    //! když se nemá posílat.
    //!
    //! Tvar: `[start, konec, trvání, sport, subSport, vzdálenost]` — plochý
    //! seznam, ne slovník. Slovník na položku by v `Application.Storage`
    //! zabral násobně víc a paměť background procesu je 32–64 kB.
    //!
    //! ═══ ⭐ JEDNO POLE = JEDEN TRY/CATCH (přepsáno 2026-08-27, W27) ═══
    //! Do W27 byla všechna čtení v JEDNOM `try`. Když výjimku hodilo
    //! kterékoli z nich — třeba `item.distance` na modelu, kde to pole
    //! `UserActivity` nemá — spadl `catch` a **zahodila se CELÁ aktivita**,
    //! včetně času, trvání a sportu, které byly v pořádku.
    //!
    //! ⭐ Vyplnění polí se liší **aktivitu od aktivity**, ne jen model od
    //! modelu: posilovna nemá vzdálenost, ručně zadaná aktivita nemusí mít
    //! subsport, přerušený záznam nemusí mít trvání. Ptáme se tedy na
    //! ZÁZNAM, ne na zařízení, a **posíláme, co je k dispozici**.
    //!
    //! ═══ ⭐⭐⭐ W30 (2026-08-28): SPORT UŽ NENÍ POVINNÝ ═══════════════════
    //! 🔴 NÁLEZ Z REÁLNÉHO ZAŘÍZENÍ: `act_skip_n = 103`, `act_seen_n` prázdné,
    //! `garmin_activities` na serveru NULA řádků. Aktivity v hodinkách byly
    //! celou dobu — a widget je **všechny** zahazoval.
    //!
    //! ⛔ Zahazovat se smí JEN to, co opravdu nejde použít. Majitel to řekl
    //! doslova: *„bereme všechno, a pokud pole nejsou vyplněná, tak se prostě
    //! nevyužijí"*. Tenhle kód to porušoval na třech místech:
    //!   1. `type` může být `null` (dokumentace Garminu to připouští) a brala
    //!      se z toho **smrt celé aktivity**. Nově se doplní `SPORT_GENERIC`
    //!      (0) — legitimní hodnota enumu, kterou server přijme.
    //!   2. `duration` se četlo VÝHRADNĚ jako `Time.Duration` (`.value()`).
    //!      Kdyby zařízení vrátilo holé číslo, `.value()` vyhodí výjimku →
    //!      trénink pryč. Nově se berou obě podoby (`_readSeconds`).
    //!   3. `startTime` totéž.
    //!
    //! ⛔ ZŮSTÁVÁ POVINNÉ JEN TO, BEZ ČEHO TO SERVER NEULOŽÍ:
    //!   * `startTime` — je to klíč idempotence `(user_id, device_id,
    //!                   start_ts)` A ZÁROVEŇ kurzor. Bez něj není co posílat.
    //!   * `duration`  — sloupec je NOT NULL a musí být v ⟨60, 86 400⟩ s;
    //!                   mimo rozsah vrátí server `activity_bad_duration`,
    //!                   takže zahodit to tady je jen dřívější „ne".
    //! ⛔ `type`, `sub_sport` ani `distance_m` povinné NEJSOU — všechno tři je
    //!    v DB nullable (resp. má náhradu) přesně kvůli posilovně a józe.
    //!
    //! ⭐ Každý důvod zahození má vlastní počítadlo (`act_sk_*`), aby se
    //! příště nemuselo hádat, KTERÉ pole zlobí. To je celý rozdíl mezi
    //! „něco je špatně" a „chybí trvání".
    //!
    //! ⚠️ `stats` je pole předávané ODKAZEM: `stats[0]` = viděno za kurzorem,
    //! `stats[1]` = přijato, `stats[2]` = zahozeno z neškodného důvodu
    //! (krátké/nesmyslné trvání), ⭐ `stats[3]` = bez čitelného `startTime`,
    //! ⭐ `stats[4]` = tiše přeskočeno, protože to server podle kurzoru už má
    //! (W38). Monkey C výstupní parametry nemá.
    function _toEntry(item, from as Lang.Number, now as Lang.Number,
                      events as Lang.Array, stats as Lang.Array) as Lang.Array or Null {
        // ── 1) Začátek — nutný ──────────────────────────────────────────────
        // ⚠️ Za kontrolou se hodnota přepisuje do NOVÉ lokální proměnné
        // (`start`), ne aby se počítalo přímo s tou nullable. Monkey C
        // null-narrowing nedělá spolehlivě a `nullableStart + duration` je
        // přesně to, co překladač umí odmítnout až na zařízení.
        var rawStartVal = null;
        try { rawStartVal = item.startTime; } catch (e) {}
        var rawStart = _readSeconds(rawStartVal);
        if (rawStart == null) {
            // ⭐ W30: dřív se tohle vracelo TIŠE. Položka bez času sice nejde
            // zařadit, ale „historie vrací něco, čemu nerozumíme" je informace,
            // kterou nesmí spolknout ticho.
            _bump(SKIP_START_KEY, 1);
            _bump(SKIP_COUNT_KEY, 1);
            // ⭐ W38: a K TOMU stav TOHOHLE skenu. Kumulativní `act_sk_st`
            // roste o 1 při KAŽDÉM průchodu, takže „5" nikdy neznamenalo pět
            // aktivit — a nešlo z něj poznat, jestli se to děje teď.
            stats[3] = (stats[3] as Lang.Number) + 1;
            return null;
        }
        var start = rawStart as Lang.Number;

        // Za kurzorem a ne z budoucnosti. Hodinky mívají posunutý čas
        // a bez téhle kontroly by jediný špatně nastavený záznam poslal
        // kurzor daleko dopředu a utnul tím všechno další.
        //
        // ⚠️ Tyhle dva návraty se ZÁMĚRNĚ nepočítají do `act_skip_n` —
        // „už jsem to poslal" je normální stav každého cyklu, ne ztráta.
        // Kdyby se počítaly, počítadlo by rostlo pořád a nešlo by z něj nic
        // vyčíst. ⭐ Právě proto je vedle nich `NEW_COUNT_KEY`: ten říká,
        // kolik položek tuhle branku PROŠLO — a rozdíl mezi „prohledáno" a
        // „za kurzorem" pak ukáže, jestli je problém tady, nebo níž.
        //
        // ⭐⭐ W38: „už jsem to poslal" UŽ NENÍ TICHO. Do W38 se tahle větev
        // vracela bez jediného zápisu — a protože je to VE ZDRAVÉM STAVU
        // NEJČASTĚJŠÍ VÝSLEDEK CELÉHO SKENU, vypadal na displeji „všechno je
        // na serveru" (⭐ v pořádku) přesně jako „kurzor přeskočil neodeslané"
        // (🔴 ztráta) — obojí `Prohledano N, Nove/prijato 0/0`.
        // ⛔ Do `act_skip_n` se to pořád NEPOČÍTÁ (není to ztráta); je to
        //    vlastní číslo `act_old_n`, viz `OLD_COUNT_KEY`.
        if (start <= from) {
            stats[4] = (stats[4] as Lang.Number) + 1;
            return null;
        }
        // ⚠️ Položka z budoucnosti (rozhozené hodinky) zůstává TICHÁ záměrně:
        // je to stav, který server umí pojmenovat sám (`activity_future`),
        // a vlastní řádek by přetáhl rozpočet stránky „Aktivity 3".
        if (start > now + MATCH_TOLERANCE_S) { return null; }
        stats[0] = (stats[0] as Lang.Number) + 1;

        // ── 2) Trvání — nutné ───────────────────────────────────────────────
        // ⭐ `Time.Duration` I holé číslo — viz `_readSeconds`.
        var rawDurVal = null;
        try { rawDurVal = item.duration; } catch (e) {}
        var rawDuration = _readSeconds(rawDurVal);
        if (rawDuration == null) {
            _bump(SKIP_DUR_KEY, 1);
            _bump(SKIP_COUNT_KEY, 1);
            return null;
        }
        var duration = rawDuration as Lang.Number;
        if (duration < MIN_DURATION_S || duration > MAX_DURATION_S) {
            _bump(SKIP_LEN_KEY, 1);
            _bump(SKIP_COUNT_KEY, 1);
            // ⭐ W31: „půlminutová položka v historii" ⛔ NENÍ porucha.
            // Diagnostika díky tomuhle nehlásí červené `Nove/prijato 1/0`,
            // když je jediný důvod zahození tenhle. Viz `SHORT_COUNT_KEY`.
            stats[2] = (stats[2] as Lang.Number) + 1;
            // ⭐ Uloží se SAMA HODNOTA, ne jen „bylo to divné". Kdyby trvání
            // chodilo v jiné jednotce, „45" nebo „2700000" to prozradí na
            // první pohled — a bez toho by se to hádalo znovu.
            _note(LAST_BAD_DUR_KEY, duration);
            return null;
        }

        // ── 3) Sport — ⭐ VOLITELNÝ, s náhradou ─────────────────────────────
        // ⛔ ⚠️ TENHLE BLOK UŽ NIKDY NESMÍ VRACET `null`. Aktivita bez sportu
        // je pořád interval s časem a trváním — a právě ten je pro korelaci
        // „zátěž ↔ glykémie" to podstatné.
        var rawSport = null;
        try { rawSport = item.type; } catch (e) {}
        var sport = SPORT_GENERIC;
        if (rawSport instanceof Lang.Number) {
            sport = rawSport as Lang.Number;
        } else if (rawSport instanceof Lang.Float) {
            sport = (rawSport as Lang.Float).toNumber();
        } else {
            _bump(SPORT_FALLBACK_KEY, 1);
        }
        // Server bere jen 0–255 (`SmallInteger`). Cokoli mimo je pokažené
        // čtení a „generic" je poctivější než nesmyslné číslo v reportu.
        if (sport < 0 || sport > 255) {
            _bump(SPORT_FALLBACK_KEY, 1);
            sport = SPORT_GENERIC;
        }

        var end = start + duration;

        // ── 4) Volitelná pole — smí chybět, aktivita jde i tak ──────────────
        // ⛔ Ani jedno z nich nesmí vrátit `null` z celé funkce a ani jedno
        //    se nesmí počítat do `act_skip_n` — chybějící vzdálenost NENÍ
        //    ztráta aktivity, je to normální stav posilovny.
        var subSport = null;
        try {
            subSport = _matchSubSport(events, sport, end);
        } catch (e) {}

        var meters = null;
        try {
            meters = _distance(item, duration);
        } catch (e) {}

        stats[1] = (stats[1] as Lang.Number) + 1;
        return [start, end, duration, sport, subSport, meters];
    }

    //! ⭐ Sekundy z hodnoty, která může být `Time.Moment`, `Time.Duration`,
    //! nebo rovnou číslo. Vrací `null`, když se přečíst nedá.
    //!
    //! ═══ PROČ TOHLE VŮBEC EXISTUJE (W30, 2026-08-28) ═══
    //! Do W30 se `startTime` i `duration` četly VÝHRADNĚ přes `.value()`.
    //! Dokumentace to tak slibuje — jenže `.value()` na holém čísle vyhodí
    //! výjimku, ta spadla do `catch`, pole vyšlo jako `null` a **celá aktivita
    //! se zahodila**. Widget se v tomhle prostředí ⛔ nedá přeložit ani
    //! odladit v simulátoru, takže „dokumentace to slibuje" není důkaz.
    //!
    //! ⭐ Tolerance stojí čtyři řádky, netolerance stála 103 tréninků.
    //! ⛔ Nepoužívat `has :value` — `has` na neexistující člen vrací TIŠE
    //!    `false` a tenhle projekt na tom už jednou spálil měsíc dat
    //!    (`SensorHistory has :getRespirationRateHistory`).
    //! ⚠️ Všude `as Lang.…` i po `instanceof`. Typový kontrolor SDK si
    //! netypovaný parametr po testu ⛔ NEMUSÍ zúžit a build spadne na
    //! „Invalid 'Object' passed as return value" — v tomhle projektu ověřená
    //! past. Cast je za běhu nulový.
    function _readSeconds(value) as Lang.Number or Null {
        if (value == null) { return null; }
        if (value instanceof Lang.Number) { return value as Lang.Number; }
        if (value instanceof Lang.Float) {
            return (value as Lang.Float).toNumber();
        }
        if (value instanceof Lang.Double) {
            return (value as Lang.Double).toNumber();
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
        if (inner instanceof Lang.Double) {
            return (inner as Lang.Double).toNumber();
        }
        return null;
    }

    //! Vzdálenost v metrech — nebo `null`, když jí nejde věřit.
    //!
    //! ✅ 2026-08-27: jednotka JE ověřená — dokumentace Garminu u
    //! `UserProfile.UserActivity.distance` říká „Distance covered by the
    //! activity **in meters**". Do té doby tu stálo „NENÍ OVĚŘENÁ": šlo
    //! o záměnu s `ActivityMonitor.Info.distance`, což je **jiná třída**
    //! a opravdu CENTIMETRY.
    //!
    //! 🪤 **Kontrola rychlosti přesto ZŮSTÁVÁ.** Nehlídá jen jednotku:
    //! chytí i poškozenou hodnotu z API a nesmyslně krátké `duration`.
    //! Hodnota projde jen tehdy, když z ní vyjde **fyzicky možná průměrná
    //! rychlost**; jinak `null` (chybějící údaj), ne tichá lež.
    //! Kolikrát k tomu došlo, je vidět v diagnostice (`act_dist_drop`).
    //!
    //! ⚠️ Změna je POUZE KOMENTÁŘ — kód beze změny (widget nejde přeložit
    //! bez Connect IQ SDK, tak se do něj nesahá víc, než je nutné).
    function _distance(item, duration as Lang.Number) as Lang.Number or Null {
        try {
            var d = item.distance;
            if (d == null) { return null; }
            var meters = d.toNumber();
            if (meters == null || meters <= 0) { return null; }
            if (duration > 0 && (meters / duration) > MAX_SPEED_MS) {
                _bump(DIST_DROP_KEY, 1);
                return null;
            }
            return meters;
        } catch (e) {
            return null;
        }
    }

    //! Najdi k aktivitě subSport z uložené události.
    //!
    //! Podmínka je dvojitá — čas i sport. Kdyby stačil čas, dvě aktivity za
    //! sebou by si subSport prohodily; kdyby stačil sport, přilepil by se
    //! subSport z úplně jiného tréninku.
    //! Spárovaná událost se ze schránky odstraní, ať se nepoužije podruhé.
    function _matchSubSport(events as Lang.Array, sport as Lang.Number,
                            end as Lang.Number) as Lang.Number or Null {
        for (var i = 0; i < events.size(); i += 1) {
            var ev = events[i];
            if (ev[0] != sport) { continue; }
            var diff = ev[2] - end;
            if (diff < 0) { diff = -diff; }
            if (diff > MATCH_TOLERANCE_S) { continue; }
            var sub = ev[1];
            events.remove(ev);
            return sub;
        }
        return null;
    }


    // ═══════════════════════════════════════════════════════════════════════
    //  Fronta
    // ═══════════════════════════════════════════════════════════════════════

    //! Aktivity k odeslání ve tvaru pro API, nebo `null`, když není co poslat.
    //!
    //! ⚠️ Fronta se TÍMTO NEMAŽE — až `clearSent` po potvrzení serverem.
    //! Kdyby se mazala hned, neúspěšný request by aktivitu ztratil natrvalo
    //! a hodinky by si myslely, že ji odeslaly.
    //!
    //! ⭐⭐ BERE SE ZAČÁTEK FRONTY = NEJSTARŠÍ AKTIVITY (W30, 2026-08-28).
    //! ⛔ To NENÍ libovolné: kurzor od serveru jde jen dopředu, takže poslat
    //! napřed novější znamená nenávratně přeskočit starší. Detail u
    //! `_insertAsc`.
    //!
    //! ⭐ 1.25.0: `budget` = kolik aktivit smí do TOHOHLE requestu
    //! (`GlucoBiteQueue.actBudget()`, nález #3). Bere se menší z `budget`
    //! a `MAX_BATCH`. ⚠️ Volající ručí za `budget >= 1`; nula by dala
    //! prázdný blok `activities` — neškodné, ale zbytečné bajty přes BLE.
    function snapshot(budget as Lang.Number) as Lang.Dictionary or Null {
        try {
            var q = _loadQueue();
            if (q.size() == 0) { return null; }
            var cap = budget < MAX_BATCH ? budget : MAX_BATCH;
            var take = q.size() < cap ? q.size() : cap;
            var out = [];
            for (var i = 0; i < take; i += 1) {
                var e = q[i];
                var a = {
                    "start_ts" => e[0],
                    "end_ts" => e[1],
                    "duration_s" => e[2],
                    "sport" => e[3],
                    "src" => "history"
                };
                // Prázdné klíče se ZÁMĚRNĚ vynechávají — přes BLE se platí
                // za každý bajt a server chybějící klíč čte jako `null`.
                if (e[4] != null) { a["sub_sport"] = e[4]; }
                if (e[5] != null) { a["distance_m"] = e[5]; }
                out.add(a);
            }
            return { "activities" => out, "count" => take };
        } catch (e) {
            return null;
        }
    }

    //! Zahoď prvních `count` aktivit — VOLAT AŽ PO POTVRZENÍ SERVEREM.
    //! ⭐ 1.19.0: „aktivity se tenhle cyklus vědomě nepřiložily" (ventil #3).
    //!
    //! Volá `GlucoBiteBackground`, když je fronta vzorků na podlaze a dávka
    //! přesto neprošla. ⛔ Aktivity se ve frontě NEMAŽOU — jen se v tomhle
    //! cyklu nepošlou, aby se odblokovaly vzorky.
    //!
    //! ⚠️ Zapisuje se to schválně: ⛔ tichý ústup je v tomhle projektu
    //! zakázaný. Na stránce 15/19 „Aktivity 3" je to vidět jako `Odlozeno`
    //! vedle běžného odkladu kvůli dvacítce — obojí znamená totéž
    //! („čeká ve frontě"), a rozlišovat dva důvody by stálo řádek navíc
    //! na stránce, která už je plná.
    function noteDeferredByFloor() as Void {
        try {
            var n = Application.Storage.getValue(QUEUE_DEFER_KEY);
            Application.Storage.setValue(QUEUE_DEFER_KEY,
                (n instanceof Lang.Number) ? n + 1 : 1);
        } catch (e) {}
    }

    function clearSent(count as Lang.Number) as Void {
        try {
            if (count == null || count <= 0) { return; }
            var q = _loadQueue();
            if (count >= q.size()) {
                Application.Storage.deleteValue(QUEUE_KEY);
                return;
            }
            _saveQueue(q.slice(count, q.size()));
        } catch (e) {}
    }

    //! Zpracuj `cursor.activity` z odpovědi serveru.
    //!
    //! Kurzor se pohybuje JEN DOPŘEDU. Kdyby server vrátil starší hodnotu
    //! (rozhozené hodiny, přehraná odpověď), necháme si svou — jinak bychom
    //! posílali tytéž aktivity dokola.
    function applyServerCursor(cursor as Lang.Dictionary or Null) as Void {
        try {
            if (!(cursor instanceof Lang.Dictionary)) { return; }
            if (!cursor.hasKey("activity")) { return; }
            var ts = cursor["activity"];
            if (!(ts instanceof Lang.Number)) { return; }
            var current = _cursor();
            if (current != null && ts <= current) { return; }
            Application.Storage.setValue(CURSOR_KEY, ts);
        } catch (e) {}
    }


    // ⭐ `pending()` a `reset()` se 2026-09-08 přestěhovaly DOSLOVA do
    // `GlucoBiteInfoFg.activitiesPending()` / `.resetActivities()`: volá je
    // jen otevřený widget (diagnostika, odpárování, potvrzení účtu), ⛔ nikdy
    // pozadí — a v 32 kB pozadí zabíraly ~200 B kódu.

    // ── vnitřní ────────────────────────────────────────────────────────────

    function _cursor() as Lang.Number or Null {
        try {
            var v = Application.Storage.getValue(CURSOR_KEY);
            if (v instanceof Lang.Number) { return v; }
        } catch (e) {}
        return null;
    }

    function _loadQueue() as Lang.Array {
        var v = Application.Storage.getValue(QUEUE_KEY);
        if (v instanceof Lang.Array) { return v; }
        return [];
    }

    function _saveQueue(q as Lang.Array) as Void {
        Application.Storage.setValue(QUEUE_KEY, q);
    }

    // ═══════════════════════════════════════════════════════════════════════
    //  ⭐⭐⭐ POŘADÍ VE FRONTĚ JE POJISTKA, ⛔ NE KOSMETIKA (W30, 2026-08-28)
    // ═══════════════════════════════════════════════════════════════════════
    //
    // 🔴 CO SE STALO. Do W30 se aktivity přidávaly V POŘADÍ ITERÁTORU (nejspíš
    // od nejnovější) a při přetečení se ořezávala **nejstarší** — stejná
    // politika jako u vzorků („čerstvá data mají přednost"). U vzorků je to
    // správně. U aktivit je to **jednosměrná past**, a to ze dvou stran:
    //
    //   ① `snapshot()` posílá PRVNÍCH `MAX_BATCH` položek fronty. Když jsou
    //      seřazené od nejnovější, odejde nejnovějších dvacet.
    //   ② Server na to odpoví kurzorem = **nejvyšší `start_ts`, který má**,
    //      a kurzor jde JEN DOPŘEDU. Tím se za kurzor propadne i všechno,
    //      co jsme ještě neposlali — a `collect` už to nikdy nevezme.
    //
    //   → 103 tréninků v historii = 20 odeslaných a 83 **navždy** ztracených,
    //     tiše, bez jediného chybového hlášení.
    //
    // ⭐ ŘEŠENÍ: fronta je VŽDY VZESTUPNĚ podle začátku a ořezává se ZEZADU.
    //   * odesílá se nejstarší dvacítka → kurzor se posune přesně za ni,
    //   * co se ořízlo, je NOVĚJŠÍ než kurzor → příští sken to najde znovu,
    //   * doháněcí vlna tak odbaví 20 aktivit za cyklus (~5 min) a nic
    //     neztratí.
    //
    // ⛔ KDO TOHLE OTOČÍ ZPÁTKY „ať jsou čerstvá data napřed", zopakuje přesně
    //    tu tichou ztrátu. U aktivit je NEJSTARŠÍ NEPOTVRZENÁ ta nejdůležitější,
    //    protože jen ona umí posunout kurzor, aniž by něco přeskočila.

    //! Vloží záznam do fronty tak, aby zůstala VZESTUPNĚ podle `start`.
    //! ⚠️ Vrací NOVÉ pole — `Lang.Array` neumí vložit doprostřed. Fronta má
    //! strop 20 položek, takže je to zanedbatelné.
    function _insertAsc(q as Lang.Array, entry as Lang.Array) as Lang.Array {
        var startTs = entry[0] as Lang.Number;
        var out = [];
        var placed = false;
        for (var i = 0; i < q.size(); i += 1) {
            var row = q[i];
            if (!placed && _startOf(row) > startTs) {
                out.add(entry);
                placed = true;
            }
            out.add(row);
        }
        if (!placed) { out.add(entry); }
        return out;
    }

    //! Začátek uložené položky. ⚠️ Pokažený řádek (zbytek po starší verzi
    //! widgetu) dostane maximum, takže se propadne na konec fronty a ořez ho
    //! sebere první — fronta se tím sama uzdraví.
    function _startOf(row) as Lang.Number {
        if (row instanceof Lang.Array && row.size() > 0
                && (row[0] instanceof Lang.Number)) {
            return row[0] as Lang.Number;
        }
        return 0x7FFFFFFF;
    }

    //! Je tenhle začátek už ve frontě? Bez téhle kontroly by se aktivita
    //! zařadila znovu při každém cyklu, dokud ji server nepotvrdí — server by
    //! ji sice zahodil jako duplicitu, ale fronta by mezitím přetekla.
    //!
    //! ⭐ 2026-08-27: přesně tohle vzorkům chybělo. Kurzor za potvrzením +
    //! čtení od kurzoru = duplicitní zařazování a rostoucí dávka (`-102`).
    //! Aktivity byly imunní jen díky téhle kontrole. U vzorků se to vyřešilo
    //! lokálním kurzorem (`GlucoBiteCursors.advanceLocal`), protože porovnávat
    //! stovky `[metrika, čas]` v každém cyklu by bylo drahé. Kdo by tuhle
    //! kontrolu odsud odstranil, zopakuje tu past u aktivit.
    //!
    //! ⚠️ W30: čte se přes `_startOf`, takže snese i pokažený řádek (zbytek
    //! po starší verzi widgetu) bez pádu.
    function _alreadyQueued(q as Lang.Array, start as Lang.Number) as Lang.Boolean {
        for (var i = 0; i < q.size(); i += 1) {
            if (_startOf(q[i]) == start) { return true; }
        }
        return false;
    }

    function _loadEvents() as Lang.Array {
        var v = Application.Storage.getValue(EVENTS_KEY);
        if (v instanceof Lang.Array) { return v; }
        return [];
    }

    //! Vyhoď události, které už nemá co spárovat.
    function _pruneEvents(now as Lang.Number) as Lang.Array {
        var out = [];
        var events = _loadEvents();
        for (var i = 0; i < events.size(); i += 1) {
            var ev = events[i];
            if (ev instanceof Lang.Array && ev.size() == 3
                    && ev[2] instanceof Lang.Number
                    && (now - ev[2]) < EVENT_TTL_S) {
                out.add(ev);
            }
        }
        return out;
    }

    function _bump(key as Lang.String, by as Lang.Number) as Void {
        try {
            var v = Application.Storage.getValue(key);
            Application.Storage.setValue(key, (v instanceof Lang.Number) ? v + by : by);
        } catch (e) {}
    }

    //! ⭐ Zapiš STAV (přepiš), ⛔ nepřičítej. Rozdíl proti `_bump` je celý smysl
    //! trojice `act_scan_n` / `act_new_n` / `act_ok_n`: počítadlo odpovídá na
    //! „stalo se to někdy?", tohle na „co se děje TEĎ?".
    function _note(key as Lang.String, value as Lang.Number) as Void {
        try {
            Application.Storage.setValue(key, value);
        } catch (e) {}
    }

    //! ⭐ W33: zapiš stav, ⛔ jen když je jiný než ten uložený.
    //!
    //! ⚠️ Tyhle čtyři stavové klíče se přepisovaly každý cyklus TOUTÉŽ
    //! hodnotou — na zařízení, kde v historii leží jediná krátká položka,
    //! je `1 / 1 / 0 / 1` neměnné celé měsíce. Čtení a porovnání je řádově
    //! levnější než zápis do flash.
    //! ⛔ Chování se tím nemění: uložená hodnota je po volání vždycky ta
    //! předaná.
    function _noteIf(key as Lang.String, value as Lang.Number) as Void {
        try {
            var old = Application.Storage.getValue(key);
            if (old instanceof Lang.Number && (old as Lang.Number) == value) {
                return;
            }
            Application.Storage.setValue(key, value);
        } catch (e) {}
    }

    //! Ulož schránku událostí — ⛔ jen když je co ukládat. Prázdné pole přes
    //! prázdné (nebo chybějící) je zápis do flash za nic, a to je nejčastější
    //! případ: události chodí párkrát týdně, sken jede pořád.
    function _saveEvents(events as Lang.Array) as Void {
        try {
            if (events.size() > 0) {
                Application.Storage.setValue(EVENTS_KEY, events);
                return;
            }
            var old = Application.Storage.getValue(EVENTS_KEY);
            if (!(old instanceof Lang.Array)) { return; }
            if ((old as Lang.Array).size() == 0) { return; }
            Application.Storage.setValue(EVENTS_KEY, events);
        } catch (e) {}
    }
}
