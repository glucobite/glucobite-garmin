import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! GLANCE — karta v seznamu, který se objeví přejetím z ciferníku
//! (widget v2, 2026-08-26).
//!
//! Tohle je to, co majitel popsal: řádek mezi kroky, spánkem a počasím.
//! Ukazuje glykémii velkým písmem, šipku trendu a IOB. Klik ji otevře
//! na celou obrazovku (`GlucoBiteWidgetView`).
//!
//! ═══ OMEZENÍ GLANCE — DODRŽOVAT ═══
//! ⚠️ GlanceView NEPODPORUJE `WatchUi.Layer` ani `View.addLayer()`. Kreslí se
//!    přímo do `Dc`, nic jiného nefunguje.
//! ⚠️ Glance běží ČASTO a KRÁTCE — kreslení musí být levné a nesmí nic počítat.
//! ⭐ SÍŤ Z GLANCE **SMÍ** (od W31, 2026-08-28) — ale JEN přes
//!    `GlucoBiteGlanceNet` na konci tohohle souboru, s brzdou a zámky.
//!    Vykreslení samo se na odpověď ⛔ NIKDY nečeká: kreslí se to, co je
//!    v `Application.Storage` TEĎ. Doložení, proč to smí, je níž.
//! ⛔ Nikdy nealarmuje. Widget je displej, ne budík — alarmy zůstávají
//!    výhradně na telefonu.
//!
//! ⛔ ZASTARALÁ HODNOTA SE NESMÍ TVÁŘIT JAKO ČERSTVÁ.
//!    do 15 min → barva podle rozmezí
//!    nad 15 min → šedá + viditelné „pred 23 min"
//!    nad 1 h    → číslo se NEUKÁŽE vůbec, jen pomlčka a „bez dat"
//!
//! ═══⭐⭐ ANOTACE `(:glance)` — NESMAZAT (oprava W22, 2026-08-27) ═══
//! Glance běží ve VLASTNÍM procesu s vlastním, MNOHEM MENŠÍM paměťovým
//! rozpočtem než otevřený widget. Do toho procesu se nahraje:
//!     `AppBase` (vždy) + všechno `(:background)` (vždy) + všechno `(:glance)`.
//! Dokud v projektu nebyla ANI JEDNA anotace `(:glance)`, překladač do glance
//! nacpal **CELOU aplikaci** — všech devět diagnostických stránek, párovací
//! obrazovky, sondu metrik, fronty. Do verze 1.1.0 se to (těsně) vešlo;
//! po W17–W21 aplikace povyrostla, rozpočet praskl a **systém začal místo
//! téhle karty kreslit výchozí glance = jen ikonu a jméno „GlucoBite"**.
//! ⛔ Kdo tuhle anotaci smaže nebo přidá glanci závislost na neanotovaném
//! modulu, zopakuje přesně tuhle vadu — a zase TIŠE.
//! Co glance smí volat: `GlucoBiteCurrent` a `GlucoBitePairing` (obojí
//! `(:background)`) a `GlucoBiteDraw` + `GlucoBiteInfo` (obojí `(:glance)`).
//! ⛔ NIC JINÉHO. (`GlucoBiteInfo` = čtecí/formátovací půlka bývalého
//! `GlucoBiteCurrent`, oddělená 2026-09-08 kvůli 32 kB pozadí — viz tam.)
//!
//! ═══ 🔴 „GLANCE JE O HODNOTU POZADU" — DOŘEŠENO 2026-08-28 (W31) ═══════════
//!
//! Hlášení z provozu (Venu Sq 2, jeden okamžik, foceno):
//!   glance   `5,4 ▼ mmol/L · 9 min`
//!   widget 1/19 `5,5 ▼ · pred 4 min`
//!   widget 5/19 `Odeslano 4 min · Sluzba 4 min · Glykemie: ted`
//!   widget 17/19 `Zdravi: Glance pred 1 min`
//!
//! ⭐ TŘI VĚCI, KTERÉ SE MUSÍ ROZLIŠIT — DVĚ PŘEDCHOZÍ VYSVĚTLENÍ TO NESVEDLA:
//!
//! ① `Glykemie: ted` na stránce 5/19 ⛔ NEBYLO stáří hodnoty. Byl to
//!    `now − cg_at`, tedy **jak dávno se naposledy něco stáhlo** — a stáhl to
//!    ten samý widget vteřinu předtím (`onShow` → `GlucoBiteFetcher.refresh`).
//!    S „9 min" na glance si to neodporovalo, protože to bylo **jiné číslo
//!    o jiné veličině**. Řádek se od W31 jmenuje **`Stazeno`**.
//!    Stáří hodnoty je `measured_ago_s + (now − cg_at)` a kreslí ho stránka
//!    1/19 („pred 4 min") a glance („9 min") — obojí ze **stejného** vzorce
//!    (`GlucoBiteInfo.snapshot()`), takže tyhle dvě se shodnout MUSÍ.
//!
//! ② Klíče se ⛔ NEROZCHÁZEJÍ. `GlucoBiteFetcher.onResponse` (popředí)
//!    i `GlucoBiteBackground.onCurrentReceive` (pozadí) volají tutéž
//!    `GlucoBiteCurrent.store()` a píšou do týchž `cg_*`. Glance tedy vidí
//!    i to, co stáhl otevřený widget. Ověřeno čtením kódu, ⛔ ne dojmem.
//!
//! ③ ⭐ PROČ TEDY BYLA GLANCE STARŠÍ: v okamžiku, kdy KRESLILA, bylo v Storage
//!    jen to, co stáhl poslední **background cyklus** (5 min, kratší interval
//!    `Background.registerForTemporalEvent` nepovolí). Widget si vteřinu po
//!    ní stáhl vlastní, čerstvější. Fáze bg cyklu a CGM (~5 min) se rozchází
//!    → glance byla průměrně o půl a v nejhorším o celé měření pozadu.
//!
//! ⭐⭐ A DRUHÁ, HORŠÍ POLOVINA (nikdo ji dosud nezmínil):
//! **Na zařízeních s málo pamětí se glance ⛔ NEPŘEKRESLUJE ŽIVĚ.**
//! Garmin, *Core Topics → Glances → Glance Lifecycle*
//! (https://developer.garmin.com/connect-iq/core-topics/glances/) rozlišuje:
//!   * **Live UI Update** — „devices that have ample resources" (poznámka pod
//!     čarou 1: *„Music-capable wearables never skip leg day"*) drží widget
//!     v glance režimu naživu a `WatchUi.requestUpdate()` funguje;
//!   * **Background UI Update** — ostatní (pozn. 2: *„Non-music wearables are
//!     on RAM keto"*, tedy i **`venusq2`**, což je nehudební model) spustí celý
//!     životní cyklus, vykreslí, aplikaci ukončí — a: *„All content that is
//!     rendered to the Graphics.Dc … will be cached on the filesystem and used
//!     to display until the next time the system decides to do an update"*.
//!     ⛔ `WatchUi.requestUpdate()` tam **nemá žádný efekt**.
//! To znamená, že karta, na kterou se uživatel dívá, může být **obrázek
//! z minula** — starší i než `Storage`. Tohle žádné sjednocení klíčů nespraví.
//!
//! ═══ 🪤 W32 (2026-08-28): PŮLKA TÉHLE VĚTY SE ČETLA ŠPATNĚ ════════════════
//!
//! Z provozu přišlo pozorování, které vypadalo jako protidůkaz: konkurenční
//! widget z obchodu (`apps.garmin.com/…/034a3784-…`) na **témže Venu Sq 2**
//! *„vždycky když potáhnu prstem a tu kartu zobrazím, tak nejprve ukáže
//! ,loading' a pak teprve ukáže hodnotu"*. Tedy karta se během **jednoho**
//! zobrazení překreslí — ačkoli `requestUpdate()` prý „nemá žádný efekt".
//!
//! ⭐ DOKUMENTACE SE ZNOVU DOHLEDALA (2026-08-28) A ⛔ NEODPORUJE SI.
//! Věta, kterou W31 ocitoval jen do poloviny, pokračuje takhle:
//!     *„Such a device could update their glance view **when it becomes
//!     visible (activated)** and at least 30 seconds since last update."*
//! ⭐⭐ To je celé vysvětlení. Na „Background UI Update" zařízení je
//! **přejetí na kartu SAMO O SOBĚ spouštěč překreslení.** Co uživatel vidí:
//!   1. v okamžiku přejetí se ukáže **obrázek z minula** (cache na filesystem),
//!   2. systém hned nato spustí celý cyklus a **nakreslí nový snímek**,
//!   3. ten nový snímek nahradí ten cachovaný — před očima, „živě".
//! Konkurenční widget má v cachovaném snímku napsáno „loading" proto, že
//! ⭐ **si to tam sám napsal na konci minulého vykreslení** (když posílal
//! request). Nová hodnota je pak v tom druhém snímku.
//! ⛔ Není to důkaz, že `requestUpdate()` funguje. Je to důkaz, že
//! „hodnota se projeví až příště" znamená ve skutečnosti „hodnota se
//! projeví, jakmile se na kartu podíváš" — což je z pohledu uživatele
//! ROZDÍL MEZI NEPOUŽITELNÝM A POUŽITELNÝM, a W31 to podcenil.
//!
//! ⭐ DŮSLEDEK PRO NÁS — a proto vznikl stav „nacitam" (W32):
//! Ten viditelný přechod „nacitam → hodnota" ⛔ NENÍ kosmetika. Je to jediný
//! způsob, jak se čerstvá hodnota na tomhle typu zařízení vůbec projeví.
//! Bez něj by cachovaný snímek nesl **starou hodnotu bez jakéhokoli náznaku**,
//! že se na pozadí něco děje — a přesně to byl stav 1.9.0.
//!
//! ⛔⛔ ALE: „nacitam" NESMÍ PŘEBÍT STARÉ ČÍSLO. U diabetika je hodnota
//! s poctivým „pred 12 min" pořád užitečná; prázdná karta je k ničemu.
//! Proto je „nacitam" jen **náhrada za jednotku v levém rohu spodního řádku**
//! (nejméně nosný údaj na kartě, `mmol/L` uživatel zná). Číslo, šipka, IOB
//! ani stáří vpravo se ⛔ NIKDY nesahá. Když stahování selže, zmizí jen slovo
//! „nacitam" a karta je přesně jako předtím.
//!
//! 🔍 CO SE OVĚŘIT NEDALO: jestli `venusq2` má v SDK
//! (`Devices/venusq2/simulator.json`) `"liveUpdates": true`, nebo `false`.
//! To je jediná autoritativní odpověď na „funguje na tomhle kusu
//! `requestUpdate()`?" a bez nainstalovaného SDK se přečíst nedá. ⭐ Na
//! výsledné chování to ale nemá vliv: obě větve dopadnou dobře (viz
//! `onResponse` níž).
//!
//! ═══ ⭐ SMÍ GLANCE NA SÍŤ? ANO — A JE TO DOLOŽENO ══════════════════════════
//! Tentýž dokument, sekce *Best Practices*: „Most functionality supported in
//! Widget is still supported when running as a Glance, such as accessing
//! application storage and **making web requests**."
//! ⛔ Pravidlo „glance nesmí na síť" bylo tedy NAŠE OPATRNOST, ne omezení
//! Connect IQ. (Konkurenční widget z obchodu má na glance 4minutovou hodnotu
//! ve chvíli, kdy my 9minutovou — a tohle je ten rozdíl.)
//!
//! ⚠️ CENA A MANTINELY — proto to není „prostě stáhni při každém vykreslení":
//!   * paměť: glance režim má **32 kB na většině zařízení** (tentýž dokument,
//!     „limited memory allocated (32KB for most devices)"). Do glance se
//!     nahrává `AppBase` + všechno `(:background)` + všechno `(:glance)`,
//!     což je u nás už dnes hodně. ⭐ Proto je nový kód JEDNA MALÁ TŘÍDA a ⛔
//!     netahá do glance ani jeden nový modul: `Toybox.Communications` už
//!     v glance rozsahu je (používá ho `GlucoBiteBackground`
//!     i `GlucoBitePairing`, obojí `(:background)`).
//!   * baterie a rádio: brzda `GlucoBiteGlanceNet.MIN_GAP_S` a zámky
//!     `is_sending` / `pair_busy` — ⛔ nikdy dva requesty vedle sebe
//!     (Venu Sq 2 při tom umí odpojit BLE, známý problém z v1).
//!   * na „Background UI Update" zařízení odpověď nejspíš dorazí až po
//!     ukončení procesu → hodnota se objeví **až na příštím vykreslení**.
//!     ⭐ A to „příště" je BLÍŽ, než to zní: příští vykreslení systém spustí
//!     v okamžiku, kdy uživatel na kartu přejede (W32). Z pohledu uživatele
//!     to tedy není „za pět minut", ale „hned, jak se na to podívám".
//!     A jestli odpověď stihne dorazit ještě za života procesu, ⭐ řekne
//!     řádek **`Glance sit`** na stránce 17/19 (`bez odpovedi` = proces umřel
//!     dřív — ⛔ to není závada, jen ta pomalejší z obou cest;
//!     `ok` = odpověď stihla dorazit).
//!
//! ⛔⛔ KDYBY SE GLANCE PO TÉHLE ZMĚNĚ PŘESTALA KRESLIT (karta = jen ikona
//! a jméno, stránka 17/19 hlásí `Glance: NIKDY`), je to **paměť** — vrať
//! `GlucoBiteGlanceNet.ENABLED` na `false`. Je to jediná věc, kterou je pak
//! potřeba změnit, a widget se vrátí přesně do chování 1.8.0.
(:glance)
class GlucoBiteGlanceView extends WatchUi.GlanceView {

    //! ⭐ Držák běžícího requestu z glance.
    //! ⚠️ Bez téhle reference není jisté, že instanci nesebere GC dřív, než
    //! dorazí callback — ověřený vzor, viz `GlucoBitePairing._req`.
    //! ⚠️ ZÁMĚRNĚ BEZ TYPOVÉ ANOTACE (`GlucoBiteGlanceNet or Null`): typový
    //! kontrolor SDK bývá u vlastních tříd v anotacích členů křehký a tady
    //! nehlídá nic, co by šlo rozbít.
    private var _net;

    function initialize() {
        GlanceView.initialize();
        _net = null;
    }

    function onLayout(dc as Graphics.Dc) as Void {
    }

    //! ⭐⭐ POJISTKA: karta NIKDY nesmí zůstat prázdná (jen jméno aplikace).
    //!
    //! Přesně tenhle stav se 27. 8. 2026 objevil a nikdo z něj nepoznal, že je
    //! něco rozbité — vypadá totiž úplně stejně jako „aplikace glance nemá".
    //! Proto je vlastní kreslení v `try` a když cokoli vyhodí výjimku, nakreslí
    //! se náhradní karta, která **řekne, co dělat** (viz `_drawFallback`).
    //!
    //! ⚠️ Co tohle NEUHLÍDÁ: pád na PAMĚŤ. Ten zabije celý glance proces dřív,
    //! než se sem program dostane, a žádný `try` ho nechytí. Od toho je druhá
    //! polovina pojistky — `GlucoBiteInfo.noteGlanceDrawn()` níž zapíše
    //! „glance kreslila", a stránka 17/19 v otevřeném widgetu ukazuje, kdy to
    //! bylo naposledy. „Glance: NIKDY" tam je jediný způsob, jak se o téhle
    //! vadě dozvědět z hodinek.
    function onUpdate(dc as Graphics.Dc) as Void {
        var now = Time.now().value();

        // ── ⭐ W32: ROZHODNUTÍ „budu stahovat?" JEŠTĚ PŘED KRESLENÍM ─────────
        //
        // ⚠️ TOHLE VYPADÁ, ŽE TO PORUŠUJE PRAVIDLO „síť je poslední věc".
        // Neporušuje. Rozdělilo se na dvě části:
        //   * `shouldFetch()` = ⛔ JEN ČTENÍ (Storage, zámky). Žádný request,
        //     žádný zápis, žádné čekání — tedy nic, co by mohlo kreslení
        //     zdržet. Musí být nahoře, protože karta má **říct**, že stahuje,
        //     a to se bez téhle odpovědi napsat nedá.
        //   * `send()` = razítko + `makeWebRequest`. Zůstává ⛔ ÚPLNĚ DOLE,
        //     až je karta hotová. Přesně jako v 1.9.0.
        //
        // ⚠️ Vlastní `try`: kdyby čtení Storage vyhodilo, kreslí se dál, jen
        // bez značky „nacitam". ⛔ Diagnostika stavu ⛔ nesmí shodit kartu.
        var fetching = false;
        try {
            if (_net == null) { _net = new GlucoBiteGlanceNet(); }
            // ⚠️ LOKÁLNÍ NE-NULL KOPIE S CASTEM, ⛔ ne `_net.shouldFetch(now)`.
            // Člen je bez typové anotace (viz jeho deklarace) a volání metody
            // nad netypovaným `null`-able členem je přesně to, co typový
            // kontrolor SDK umí odmítnout. Cast je za běhu nulový.
            var probe = _net as GlucoBiteGlanceNet;
            fetching = probe.shouldFetch(now);
        } catch (e) {
            fetching = false;
        }

        var ok = false;
        try {
            _draw(dc, fetching);
            ok = true;
        } catch (e) {
            ok = false;
        }
        if (!ok) {
            try { _drawFallback(dc); } catch (e) {}
        }
        // ⚠️ Zapisuje se i po neúspěchu: znamená to „glance proces žije
        // a dosáhne na Storage", což je právě ta informace, kterou stránka
        // 17/19 potřebuje odlišit od „glance vůbec nenaběhla".
        // Tři rozlišitelné stavy — a to je celý smysl téhle pojistky:
        //   karta ukazuje glykémii            → v pořádku,
        //   karta „! otevri widget" + `ok=0`  → glance běží, kreslení padá
        //                                       (nejspíš chybí `(:glance)`
        //                                       u něčeho, co glance volá),
        //   karta = jen jméno + `Glance: NIKDY` → glance vůbec nenaběhla
        //                                       (paměťový limit procesu).
        try {
            GlucoBiteInfo.noteGlanceDrawn(now, ok);
        } catch (e) {}

        // ⭐ AŽ TEĎ SÍŤ — ⛔ ZÁMĚRNĚ POSLEDNÍ VĚC A ⛔ ZÁMĚRNĚ MIMO KRESLENÍ.
        //
        // 1. Karta je v tuhle chvíli **hotová** — a je na ní napsáno
        //    „nacitam", protože `fetching` se rozhodlo nahoře. ⭐ Tenhle
        //    snímek si systém uloží na filesystem a ukáže ho v okamžiku,
        //    kdy uživatel na kartu příště přejede; teprve pak ho přepíše
        //    novým snímkem, který už nese staženou hodnotu. Viz W32
        //    v hlavičce souboru — to je celý mechanismus „loading → hodnota".
        // 2. Kdyby stahování cokoli zdrželo nebo vyhodilo, na vykreslení už
        //    to nemá vliv — a přesně to je důvod, proč to není nahoře.
        // 3. ⛔ Na odpověď se NEČEKÁ.
        // 4. Vlastní `try`: selhání sítě ⛔ nesmí přepsat `ok` z kreslení.
        //    Ta dvě „funguje to?" jsou nezávislá a diagnostika je taky
        //    rozlišuje (`Glance` vs. `Glance sit` na stránce 17/19).
        //
        // ⚠️ `_net` je tu už zaručeně vytvořené (nahoře), ale test na `null`
        // zůstává — kdyby konstruktor nahoře vyhodil, `_net` je pořád `null`
        // a bez téhle podmínky by tu spadlo volání metody nad `null`.
        if (fetching) {
            try {
                if (_net != null) {
                    var net = _net as GlucoBiteGlanceNet;
                    net.send(now);
                }
            } catch (e) {}
        }
    }

    //! Náhradní karta. ⛔ ZÁMĚRNĚ NEVOLÁ ŽÁDNÝ JINÝ MODUL PROJEKTU —
    //! kdyby selhalo právě to, co glance normálně používá, musí tahle cesta
    //! projít i tak. Proto literální barvy místo `GlucoBiteDraw.C_*`.
    function _drawFallback(dc as Graphics.Dc) as Void {
        // Půlka karty už může být počmáraná z pokusu, který spadl uprostřed —
        // tady se tedy uklízí, i když normální cesta `clear()` nevolá.
        try {
            dc.setColor(Graphics.COLOR_TRANSPARENT, 0x000000);
            dc.clear();
        } catch (e) {}
        dc.setColor(0xFFAA00, Graphics.COLOR_TRANSPARENT);
        dc.drawText(4, dc.getHeight() / 2, Graphics.FONT_XTINY,
            "! otevri widget",
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! `fetching` = „právě teď se odesílá `/current`". ⭐ Projeví se JEN
    //! v levém rohu spodního řádku — viz W32 v hlavičce a `_bottomRow` níž.
    function _draw(dc as Graphics.Dc, fetching as Lang.Boolean) as Void {
        // Pozadí kreslí systém. Kdyby na displeji zůstávaly zbytky předchozího
        // vykreslení, odkomentovat:
        // dc.setColor(Graphics.COLOR_TRANSPARENT, GlucoBiteDraw.C_BG);
        // dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var pad = (w * 0.05).toNumber();
        if (pad < 3) { pad = 3; }
        // ═══ ⭐ #15 (1.31.0, 2026-10-27): PRAVÝ OKRAJ NA KULATÉM DISPLEJI ═════
        // 🔴 Simulátor SDK 9.2.0, všech 60+ kulatých modelů: karta sahá až
        // k okraji kruhu (`simulator.json` → `contentArea`, např. fēnix 8 47 mm
        // x 82 + w 349 z 454) ⇒ „IOB 1,5 j" vpravo useknuté obloukem
        // (vívoactive 6 „j", epix Pro 51 mm půlka textu). Titulek „GlucoBite"
        // vlevo nahoře na vysokých kartách (fēnix 8/9) taky.
        // ⭐ OPRAVA: na kulatém displeji pravý okraj (IOB, stáří) a začátek
        // titulku 18 % šířky karty místo 5 % (karta užší než 200 px: 16 %).
        // Potřebný okraj spočítaný z `contentArea` všech kulatých modelů: 3–20 %.
        // ⚠️ G-2 (27. 10.): úzké karty měly do teď 9 % — simulátor s „IOB 12,5 j"
        // na fēnix 7S ukázal „IOB 12,." (useknutá číslice 5 = lež). Oblouk
        // v místě HORNÍ hrany písma IOB (střed karty − ~10 px) chce u fēnix 7 /
        // 7S / 7X / 8 Solar 47 mm 20–32 px = 13–16 % ⇒ 16 %.
        // ⭐ G-2 (audit 27. 10.): když se IOB nevejde, zkusí se ⛔ NE původních
        // 5 % (ta poloha je za obloukem — useknutý konec čísla), ale stejný
        // okraj BEZ JEDNOTKY („IOB 1,5"); a když ani to, IOB jde dolů vlevo
        // místo jednotky (G-6 níž) ⇒ IOB ⛔ nikdy nezmizí potichu.
        // ⛔ Hranatý displej (Venu Sq 2, Venu X1) beze změny. ⛔ Glykémie vlevo
        // beze změny (ta má přednost). ⚠️ Kolik ořezu zbývá, je model od modelu
        // (poloha karty na kruhu) — výsledek: `docs/MATICE-HODINEK-GARMIN.md`.
        var ds = Toybox.System.getDeviceSettings();
        var padR = pad;
        if (ds.screenShape == Toybox.System.SCREEN_SHAPE_ROUND) {
            padR = (w * (w >= 200 ? 0.18 : 0.16)).toNumber();
        }
        // ═══ ⭐ G-6 (1.31.0, 2026-10-27): OKÉNKO INSTINCT 3 AMOLED ═══════════
        // 🔴 Simulátor SDK 9.2.0: kruhové okénko (`glance.subscreen`,
        // `dDial_window.png`) leží přes pravou třetinu karty (45 mm od x 213
        // z 320, 50 mm od x 229 z 346, celá výška) ⇒ IOB ⛔ i stáří vpravo
        // zakryté. ⭐ Pravý konec karty (`padE`) = 40 % šířky ⇒ před okénkem.
        // ⚠️ `WatchUi.getSubscreen()` tu ⛔ nejde: Instinct 3 AMOLED to API
        // nemá (`api.debug.xml`, ověřeno `has` = false) ⇒ podle čísla dílu
        // (`compiler.json`: 006-B4586 = 45 mm, 006-B4587 = 50 mm).
        // ⛔ Ostatní modely: `padE == padR`, beze změny.
        // ⚠️ `padR` zůstává i levým okrajem titulku ⇒ okénko ho neposune.
        var padE = padR;
        var pn = ds.partNumber;
        if (pn != null && (pn.find("B4586") != null || pn.find("B4587") != null)) {
            padE = (w * 0.4).toNumber();
        }

        var snap = GlucoBiteInfo.snapshot(Time.now().value());

        // ⚠️ Lokální ne-null kopie, ne `snap["state"] as Lang.String`.
        // Kdyby ve `Storage` zůstal záznam ze starší verze widgetu (jiný typ,
        // chybějící klíč), `.equals()` nad `null` by glanci shodilo — a spadlý
        // glance vypadá jako „aplikace glance nemá". Neznámý stav = „never",
        // tedy „Cekam na data", ⛔ nikdy prázdno.
        var state = "never";
        var stateRaw = snap["state"];
        if (stateRaw instanceof Lang.String) { state = stateRaw as Lang.String; }

        var smallFont = Graphics.FONT_XTINY;
        var lineH = dc.getFontHeight(smallFont);

        // ═══ ⭐ #18 (1.31.0, 2026-10-26): SVISLÝ OKRAJ NA VYSOKÉ GLANCE ═══════
        // 🔴 vívoactive 6 (majitel s fotkou 26. 10.): spodní řádek
        // („mmol/L … 2 min") useknutý dolním okrajem. Hlavní strana OK.
        // PROČ: SDK 9.2.0 `Devices/vivoactive6/simulator.json` — `contentArea`
        // 274×146 = celá plocha motivu karty, ale viditelná „pilulka"
        // (`dglance_white.png`) je v ní plná jen na řádcích ~9–136. Do 1.30.1
        // se spodní řádek kreslil až k `h` = 146 ⇒ ~10 px pod okrajem pilulky.
        // ⭐ OPRAVA: na vysoké glance (h ≥ 140) okraj h/12 (146 ⇒ 12 px) nahoře
        // i dole. ⛔ Nižší glance beze změny ⇒ Venu Sq 2 (114), fēnix 8 47 mm
        // (130, okraj už má `contentArea` sama) a Solar (81/88) kreslí přesně
        // jako dřív. ⚠️ Číslo 140 je práh podle výšky, ⛔ ne seznam modelů —
        // nové modely (#15) ověřit v simulátoru.
        var inset = 0;
        if (h >= 140) { inset = h / 12; }

        // Titulek se vejde jen na vyšší glance. Na nižších má přednost číslo.
        var showTitle = (h - 2 * inset) >= (lineH * 3 + 8);
        var top = inset;
        if (showTitle) {
            dc.setColor(GlucoBiteDraw.C_MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(padR, inset, smallFont, "GlucoBite", Graphics.TEXT_JUSTIFY_LEFT);
            top = inset + lineH;
        }

        var bottomY = h - inset - lineH;
        var mainH = bottomY - top;
        if (mainH < 8) { mainH = 8; }
        var midY = top + mainH / 2;

        if (state.equals("notoken") || state.equals("pairing")) {
            _drawPairing(dc, w, pad, padR, midY, bottomY, smallFont, state);
            return;
        }

        // ⚠️ Stejný důvod jako u `state` — proto ne-null kopie a ověřený vzor
        // `(x != null) && (x == true)` místo přetypování na `Lang.Boolean`.
        var unit = "mmol/L";
        var unitRaw = snap["unit"];
        if (unitRaw instanceof Lang.String) { unit = unitRaw as Lang.String; }

        var hideRaw = snap["hide"];
        var hide = (hideRaw != null) && (hideRaw == true);
        var freshRaw = snap["fresh"];
        var fresh = (freshRaw != null) && (freshRaw == true);
        var hasValue = state.equals("ok") && !hide;

        // ── Velké číslo ──────────────────────────────────────────────────────
        var valueText = "--";
        var color = GlucoBiteDraw.C_MUTED;
        if (hasValue) {
            var g = snap["glucose"] as Lang.Float;
            valueText = GlucoBiteInfo.fmtGlucose(g, unit);
            color = GlucoBiteDraw.glucoseColor(
                g, GlucoBiteInfo.lowThreshold(unit),
                GlucoBiteInfo.highThreshold(unit), fresh);
        }

        // ── Velké číslo + šipka ──────────────────────────────────────────────
        // ⚠️ `GlucoBiteDraw.bigNumber` kvůli desetinné čárce — číslicové fonty
        // ji nemají a na hlavní obrazovce z „6,7" vycházelo „6 7". Glance sice
        // většinou vybere textový font, kde čárka je, ale na vyšších glance
        // (fēnix) padne volba na číslicový a byla by tu tatáž chyba.
        //
        // ⭐ 1.18.0: POŘADÍ SE OTOČILO. Do 1.17.0 se nejdřív měřilo IOB a pak
        // číslo. ⛔ Nedávalo to smysl: číslo se IOB stejně NEVYHÝBALO —
        // při konfliktu prostě IOB celé zmizelo. ⇒ Teď se nejdřív spočítá,
        // kolik místa si vezme glykémie (⭐ ta má přednost, kvůli ní se člověk
        // na kartu dívá), a IOB dostane zbytek.
        var bigFont = GlucoBiteDraw.bigNumberFont(dc, mainH);
        var valueW = GlucoBiteDraw.bigNumberWidth(dc, bigFont, valueText);
        var arrowR = (mainH * 0.26).toNumber();
        if (arrowR < 5) { arrowR = 5; }
        var showArrow = hasValue && fresh;
        var needW = valueW + (showArrow ? (2 * arrowR + 6) : 0);

        // ── IOB vpravo ───────────────────────────────────────────────────────
        // ⛔ Informativní. Na hodinkách se z něj NIKDY nepočítá dávka.
        //
        // ═══ 🔴⭐⭐ IOB SE ŘÍDÍ STÁŘÍM (1.17.0, 2026-09-07) ══════════════════
        // 🔴 Do 1.16.0 se tu barva vybírala ⛔ jen podle „je hodnota?"
        // (`iob == null ? C_DIM : C_TEXT`) — tedy zastaralé IOB vypadalo
        // úplně stejně jako čerstvé. Rozbor v `GlucoBiteWidgetView`.
        // ⭐ Pravidlo je společné pro obě obrazovky: `GlucoBiteInfo.iobLine`.
        // ⚠️⚠️ `withAge = FALSE` je ZÁMĚR: na kartě není na stáří místo
        // a zastaralé IOB je tu poznat barvou (a stav „neplatné" textem `IOB ?`).
        //
        // ═══ ⭐⭐ 1.18.0 — DVĚ ZMĚNY, OBĚ NA VÝSLOVNÉ PŘÁNÍ MAJITELE ════════
        //
        // 1) `IOB 0,0 j` se na GLANCE ⛔ NEKRESLÍ. Nula tam nenese informaci
        //    a bere místo. ⚠️ Skrývá se ⛔ JEN potvrzená nula —
        //    `iobIsConfirmedZero` vrací `false` pro zastaralé i chybějící IOB,
        //    takže varování `IOB ?` na kartě ⭐ ZŮSTÁVÁ. „Nula" a „nevím"
        //    ⛔ nesmí splynout.
        //    ⭐ V4-I (INT05, 2026-09-26): skrývá se jen ČERSTVÁ nula
        //    (≤ `IOB_STALE_AFTER_S`, 15 min). Nula stará 15–60 min se tu
        //    nově kreslí výstražně (`IOB 0,0 j`, level 2) — do 1.26.0
        //    z karty mizela a prázdné místo tvrdilo „nemáš inzulín".
        //    ⛔ Na stránce 1/19 se ⛔ NESKRÝVÁ NIC — tam `IOB 0,0 j` zůstává.
        //
        // 2) 🪤 IOB se na Venu Sq 2 ⛔ NEKRESLILO VŮBEC — ani při hodnotě > 0.
        //    Kód ho kreslil, ale podmínka `showIob` ho zahazovala: font byl
        //    napevno `0.6 × mainH` a `IOB 2,1 j` se v něm do zbylé šířky
        //    ⛔ nevešlo. ⇒ Majitel ho na kartě nikdy neviděl.
        //    ⭐ Nově se font VYBÍRÁ PODLE ZBÝVAJÍCÍHO MÍSTA (`fitFont` měří
        //    šířku i výšku, existuje od W27) — IOB se tedy zmenší, místo aby
        //    zmizelo. ⛔ Zmizí až kdyby se nevešlo ani nejmenším fontem;
        //    slepené texty („6,7IOB 2,1 j") jsou pořád horší než chybějící
        //    doplněk.
        //    ⛔ Glykémie ani šipka se ⛔ NEZMENŠUJÍ. Ustupuje jen IOB.
        var iobText = null;
        var iobColor = GlucoBiteDraw.C_MUTED;
        var iobFont = null;
        var showIob = false;
        var iobShort = null;
        if (!GlucoBiteInfo.iobIsConfirmedZero(snap)) {
            // ⚠️ Lokálka se ZÁMĚRNĚ nejmenuje `iobLine` — stejné jméno jako
            // funkce modulu je v tomhle projektu ověřená past (viz `hasToken`
            // v `GlucoBiteDiag.drawStatus`).
            var iobRow = GlucoBiteInfo.iobLine(snap, false);
            iobText = iobRow[0] as Lang.String;
            iobColor = GlucoBiteDraw.levelColor(iobRow[1] as Lang.Number);
            // „IOB 1,5 j" ⇒ „IOB 1,5". `IOB ?` / `IOB --` jednotku nemají.
            iobShort = iobText;
            var jIdx = (iobText as Lang.String).find(" j");
            if (jIdx != null) {
                iobShort = (iobText as Lang.String).substring(0, jIdx as Lang.Number) as Lang.String;
            }

            // ⭐ G-2 (audit 27. 10.): oba pokusy se STEJNÝM pravým okrajem
            // `padE` (⛔ nikdy `w - pad` na kulatém — tam oblouk usekne konec
            // čísla, při IOB ≥ 10 j i číslici). 1. pokus „IOB 1,5 j",
            // 2. pokus bez jednotky „IOB 1,5". Nevejde-li se ani to ⇒ G-6.
            for (var t = 0; t < 2 && !showIob; t++) {
                var txt = (t == 0 ? iobText : iobShort) as Lang.String;
                var avail = (w - padE) - (pad + needW + GlucoBiteDraw.ROW_GAP);
                if (avail > 0) {
                    iobFont = GlucoBiteDraw.fitFont(
                        dc, txt, avail, (mainH * 0.6).toNumber());
                    // ⛔ `fitFont` v nouzi vrátí XTINY i když se nevejde ani ten —
                    // proto se šířka MĚŘÍ ZNOVU a rozhoduje ⛔ ona, ne návrat fontu.
                    showIob = (dc.getTextWidthInPixels(
                        txt, iobFont as Graphics.FontType) <= avail);
                    if (showIob) { iobText = txt; }
                }
            }
        }

        GlucoBiteDraw.bigNumber(dc, pad, midY, bigFont, valueText, color);
        if (showArrow) {
            // Šipka jen u čerstvé hodnoty. U staré by tvrdila něco o vývoji,
            // který dávno neplatí.
            GlucoBiteDraw.trendArrow(dc, pad + valueW + 6 + arrowR, midY,
                arrowR, color, snap["trend"] as Lang.String);
        }
        if (showIob && iobText != null && iobFont != null) {
            dc.setColor(iobColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w - padE, midY, iobFont as Graphics.FontType,
                iobText as Lang.String,
                Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
        }

        // ── Spodní řádek: jednotka vlevo, stáří vpravo ───────────────────────
        // ⚠️ Kreslí se přes `rowEnds`, který šířku MĚŘÍ. Dřív to byly dvě pevné
        // pozice a na užší glance z toho bylo „mmol/pred 2 min".
        // ⚠️ Stáří v KRÁTKÉM tvaru („2 min"), na glance není místo na „pred".
        //
        // ⛔⛔ PRAVÁ STRANA JE NEDOTKNUTELNÁ. Nese buď stáří hodnoty, nebo
        // důvod, proč hodnota chybí — a to je jediná pojistka proti tomu, aby
        // se stará glykémie tvářila jako čerstvá. Stav „nacitam" se proto
        // vpravo ⛔ NIKDY nepromítne (viz W32 v hlavičce souboru).
        var right = "";
        var rightColor = GlucoBiteDraw.C_MUTED;
        if (state.equals("nodata")) {
            right = "zadna CGM data";
        } else if (state.equals("never")) {
            right = "ceka na data";
        } else if (hide) {
            // ⛔ Číslo schované — musí být vidět PROČ.
            right = "bez dat " + GlucoBiteInfo.fmtAgoShort(snap["age"] as Lang.Number);
            rightColor = GlucoBiteDraw.C_LOW;
        } else if (snap["age"] == null) {
            // ⭐ 1.17.0: stáří vzorku neznáme (server ho neposlal nebo poslal
            // nesmysl). ⛔ Do 1.16.0 se za něj dosazoval čas od stažení, takže
            // se to na kartě tvářilo jako čerstvé. ⚠️ Text je krátký schválně —
            // pravá strana spodního řádku je nejužší místo karty.
            right = "stari ?";
            rightColor = GlucoBiteDraw.C_LOW;
        } else if (!fresh) {
            right = GlucoBiteInfo.fmtAgoShort(snap["age"] as Lang.Number);
            rightColor = GlucoBiteDraw.C_HIGH;
        } else {
            right = GlucoBiteInfo.fmtAgoShort(snap["age"] as Lang.Number);
        }

        // ── ⭐ W32: STAV „NACITAM" — VLEVO, MÍSTO JEDNOTKY ───────────────────
        //
        // ⭐ PROČ PRÁVĚ SEM a ne někam vedle čísla:
        //   * Levý konec spodního řádku je na kartě **nejméně nosný údaj**.
        //     Je v něm `mmol/L` (konstanta, kterou uživatel zná nazpaměť),
        //     nebo `GlucoBite` (jméno aplikace, které je i v seznamu glancí).
        //   * `rowEnds` má stejné pořadí ústupků zadrátované už od W27:
        //     „Když se oba nevejdou, ustoupí LEVÝ text." ⭐ Tohle rozhodnutí
        //     tedy nezavádí novou prioritu, jen používá tu existující.
        //   * ⛔ Žádná nová geometrie, žádné nové měření, žádný nový font,
        //     žádný kreslený tvar — tedy ⛔ nulové riziko, že se na jiném
        //     modelu něco překryje nebo přeteče.
        //
        // ⛔ CO SE TÍM NESMÍ ZTRATIT (a neztrácí): číslo, šipka, IOB ani stáří
        // vpravo se ⛔ NESAHAJÍ. Když stažení selže, na příštím snímku prostě
        // zmizí slovo „nacitam" a karta vypadá přesně jako ve verzi 1.9.0 —
        // včetně poslední známé hodnoty a jejího poctivého stáří.
        //
        // ⚠️ „nacitam" ⛔ BEZ DIAKRITIKY a bez znaku „…" — pravidlo 2
        // v `GlucoBiteDraw`: znak, který ve fontu chybí, se vykreslí jako
        // prázdno nebo obdélníček. Tři obyčejné tečky jsou jistota.
        var left = state.equals("ok") ? unit : "GlucoBite";
        var leftColor = GlucoBiteDraw.C_MUTED;
        if (fetching) {
            left = "nacitam...";
            leftColor = GlucoBiteDraw.C_INFO;
        }
        var rowW = w - pad - padE;
        // ═══ ⭐ G-6 (1.31.0, 2026-10-27): IOB, KTERÉ SE NEVEŠLO VPRAVO ═══════
        // 🔴 FR 255S (karta 140 px) a Instinct 3 AMOLED (okénko): IOB se
        // nevešlo nikam a ⛔ nesvítilo ani `IOB ?` ⇒ prázdné místo „tvrdilo"
        // nulu (V4-I, DK11). ⭐ Teď jde krátké „IOB 1,5" na levý konec
        // spodního řádku — místo jednotky (konstanta) i místo „nacitam..."
        // (přechodné). ⛔ Pravá strana (stáří) beze změny.
        // ⛔ Useknuté číslo („IOB 1.") by lhalo ⇒ když se celé nevejde,
        // jen „IOB" (= „je tu, otevři widget"), ⛔ nikdy useknutá hodnota.
        if (!showIob && iobShort != null) {
            left = iobShort as Lang.String;
            leftColor = iobColor;
            if (dc.getTextWidthInPixels(left, smallFont)
                    + GlucoBiteDraw.ROW_GAP
                    + dc.getTextWidthInPixels(right, smallFont) > rowW) {
                left = "IOB";
            }
        }

        GlucoBiteDraw.rowEnds(dc, pad, rowW, bottomY, smallFont,
            left, right, leftColor, rightColor);
    }

    //! Nespárováno / token neplatí. ⛔ Ne chybový kód — uživatel musí vidět,
    //! co s tím. Detailní návod je po otevření widgetu.
    //!
    //! ⛔ ŽÁDNÁ GLYKÉMIE. `onUpdate` sem odbočí dřív, než se vykreslí číslo —
    //! hodnota z doby, kdy hodinky ještě přístup měly, by se tvářila jako
    //! platná. Radši výzva k akci než staré číslo.
    function _drawPairing(dc as Graphics.Dc, w as Lang.Number, pad as Lang.Number,
                          padR as Lang.Number,
                          midY as Lang.Number, bottomY as Lang.Number,
                          smallFont as Graphics.FontType,
                          state as Lang.String) as Void {
        var busy = false;
        var pending = false;
        try {
            var pair = GlucoBiteInfo.pairStatus();
            busy = pair.hasKey("busy") && pair["busy"] == true;
            pending = pair.hasKey("pending") && pair["pending"] == true;
        } catch (e) {}

        // ⚠️ Krátké texty jsou záměr — glance je úzký řádek. „Zadejte parovaci
        // kod" se sem v tomhle písmu nevejde, celý návod je po otevření.
        var text = "Zadejte kod";
        var color = GlucoBiteDraw.C_HIGH;
        if (pending) {
            // ⭐⭐ Dorazil token, ale bez potvrzení na hodinkách se nepoužije.
            // ⛔ Z glance se potvrdit NEDÁ (dialog patří do plné obrazovky),
            // proto je text výzva k otevření — ne tichý stav „Zadejte kod",
            // kvůli kterému by uživatel marně čekal na kód, co nepřijde.
            text = "Potvrd ucet";
            color = GlucoBiteDraw.C_HIGH;
        } else if (busy) {
            text = "Paruji...";
            color = GlucoBiteDraw.C_INFO;
        } else if (state.equals("pairing")) {
            text = "Sparovat znovu";
        }

        // ⚠️ Font se vybírá podle VÝŠKY I ŠÍŘKY. Samotná výška nestačí —
        // „Sparovat znovu" se do glance na šířku nevejde a přeteklo by.
        var font = GlucoBiteDraw.fitFont(dc, text, w - pad - padR,
            (bottomY - midY) * 2);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(pad, midY, font, text,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // ⚠️ Spodní řádek přes `rowEnds` — měří se, takže se texty nepřekryjí.
        var right = "otevri pro navod";
        if (busy) { right = ""; }
        if (pending) { right = "otevri a potvrd"; }
        GlucoBiteDraw.rowEnds(dc, pad, w - pad - padR, bottomY, smallFont,
            "GlucoBite", right,
            GlucoBiteDraw.C_MUTED, GlucoBiteDraw.C_MUTED);
    }
}

//! ⭐⭐ STAŽENÍ `/current` PŘÍMO Z GLANCE (W31, 2026-08-28).
//!
//! PROČ TO SMÍ EXISTOVAT: Garmin, *Core Topics → Glances → Best Practices*:
//! „Most functionality supported in Widget is still supported when running as
//! a Glance, such as accessing application storage and **making web
//! requests**." (https://developer.garmin.com/connect-iq/core-topics/glances/)
//! ⛔ Dosavadní pravidlo „glance nesmí na síť" bylo naše opatrnost, ne
//! omezení platformy. Rozbor celého případu je v hlavičce tohohle souboru.
//!
//! ⚠️ PROČ TŘÍDA A NE FUNKCE V MODULU: `makeWebRequest` chce `Lang.Method`
//! jako callback a vzor `method(:onResponse)` je v tomhle projektu ověřený
//! ⛔ jen uvnitř TŘÍDY (viz `GlucoBitePairRequest`, `GlucoBiteBackground`).
//!
//! ⚠️ ANOTACE `(:glance)` — ⛔ NESMAZAT. Bez ní tahle třída v glance rozsahu
//! nebude a `_net = new GlucoBiteGlanceNet()` v `onUpdate` shodí kreslení do
//! náhradní karty („! otevri widget"). Anotace ⛔ NEVYŘAZUJE třídu z otevřeného
//! widgetu — jen ji přidává do glance rozsahu.
//!
//! ⚠️ ⛔ NEPŘIDÁVAT SEM NIC DALŠÍHO. Do glance rozsahu se nahrává `AppBase`
//! + všechno `(:background)` + všechno `(:glance)`. Tahle třída se vejde jen
//! proto, že `Communications` v glance rozsahu už dávno je
//! (`GlucoBiteBackground`, `GlucoBitePairing`).
//!
//! ═══ ⭐ KOLIK TOHO GLANCE DOOPRAVDY MÁ (upřesněno W40, 2026-09-03) ═══
//! 🪤 Do 1.15.0 tu (a v příručce) stálo natvrdo **32 kB**. Je to ⭐ správné
//! číslo pro PLÁNOVÁNÍ, ⛔ ale ne to, co mají naše zařízení:
//!   * Core Topics → Glances: *„limited memory allocated (**32KB for most
//!     devices**)"* — https://developer.garmin.com/connect-iq/core-topics/glances/
//!     ⚠️ „for most devices", ⛔ tedy ne univerzální konstanta.
//!   * Device Reference (staženo 3. 9. 2026) uvádí u **všech šesti** našich
//!     cílů (`venusq2` i všechny fēnix 8) řádek **Glance = 65 536 B**, tedy
//!     **64 kB** — https://developer.garmin.com/connect-iq/device-reference/
//!
//! ⛔⛔ A PŘESTO SE TU DÁL PLÁNUJE S 32 kB. Záměrně:
//!   1. Jediné ZMĚŘENÉ číslo, které máme, je **~25,7 kB** po opravě W22 —
//!      a to je měřeno na Venu Sq 2, ⛔ ne na fēnixu 8.
//!   2. Pád na paměť glance ⛔ NEJDE chytit `try/catch` a ⛔ neohlásí se:
//!      systém místo karty nakreslí výchozí kartu (jen ikona + jméno) —
//!      W22 to týden nikdo nepoznal. ⭐ Cena za omyl je nepoměrná.
//!   3. `venusq2` je jediné fyzicky ověřené zařízení a ⭐ 25,7 kB se vejde
//!      do 32 kB i do 64 kB. Držet se nižšího čísla ⛔ nic nestojí.
//! ⭐ Že je limit ve skutečnosti dvojnásobný, je tedy **rezerva**, ⛔ ne
//! povolení něco sem přidat.
//!
//! ⭐ W32 (2026-08-28): `maybeFetch()` se rozdělila na `shouldFetch()`
//! (⛔ jen čte — smí se volat PŘED kreslením) a `send()` (⛔ zapisuje a posílá —
//! volá se AŽ PO kreslení). Důvod: karta má napsat „nacitam" ve chvíli, kdy
//! request odchází, a to bez předem známé odpovědi nejde.
//! ⚠️ PAMĚŤ: ⛔ žádná nová třída, ⛔ žádný nový modul, ⛔ žádný nový import —
//! jedna funkce se rozdělila na dvě a přibyl jeden krátký řetězec
//! („nacitam..."). Vůči 32 kB je to šum, ⛔ ale to neznamená, že sem smí přijít
//! další. Rozpočet zabíjí NAHRANÝ MODUL, ne pár bajtů textu.
(:glance)
class GlucoBiteGlanceNet {

    //! ⛔ HLAVNÍ VYPÍNAČ. `false` = přesně chování widgetu 1.8.0.
    //! ⭐ Kdyby se po nasazení glance přestala kreslit (karta jen s ikonou
    //! a jménem, stránka 17/19 hlásí `Glance: NIKDY`), je to paměť glance
    //! procesu — ⛔ pád na paměť se zevnitř nedá chytit ani `try/catch`.
    //! Tohle je pak JEDINÁ věc, kterou je potřeba změnit.
    const ENABLED = true;

    //! ⭐ 1.31.0 (Q6): adresa ⛔ už není tady — `GlucoBitePairing.URL_CURRENT`
    //! z vygenerovaného `GlucoBiteServer.mc` (build-widget.ps1 z
    //! `glucobite.config.json`). ⛔ Žádný nový modul: konstanty se doplňují
    //! do `GlucoBitePairing`, který je `(:background)`, a tedy v glance
    //! rozsahu VŽDY — glance tím nic nového nenahrává.

    //! ⭐ BRZDA. Nejkratší rozestup dvou pokusů z glance.
    //!
    //! ⚠️ Číslo je kompromis, ne odhad:
    //!   * CGM dodává hodnotu po ~5 minutách → častěji než jednou za 2 minuty
    //!     nemá co přijít nového,
    //!   * request z glance jde jen tehdy, když se uživatel na kartu DÍVÁ,
    //!     takže tohle ⛔ není 720 requestů denně, ale řádově desítky,
    //!   * background cyklus jede dál po 5 minutách a data si stahuje sám;
    //!     tohle je jen zkrácení té mezery ve chvíli, kdy na ni někdo kouká.
    const MIN_GAP_S = 120;

    //! ⭐ A DRUHÁ BRZDA — ⛔ důležitější než ta první.
    //! Když jsou data mladší než tohle, ⛔ NESTAHUJE SE VŮBEC. Bez toho by
    //! každé druhé přejetí přes kartu vyrobilo request, přestože na displeji
    //! je čerstvé číslo. Pod 2 minuty je hodnota z pohledu CGM „ta samá".
    const FRESH_ENOUGH_S = 120;

    //! ⭐ GENERACE SPÁROVÁNÍ zachycená PŘED odesláním (bod 8 rozboru, 1.17.0).
    //! ⛔ Bez ní by odpověď, která dorazí po odpárování nebo po přepnutí účtu,
    //! naplnila právě smazanou cache daty PŘEDCHOZÍHO účtu. Zrušit request
    //! ⛔ nestačí — odpověď už může být připravená k doručení.
    private var _gen as Lang.Number or Null;

    function initialize() {
        _gen = null;
    }

    //! ⭐ Smí se teď stahovat? ⛔ POUZE SE PTÁ — žádný zápis, žádný request,
    //! žádný vedlejší účinek. Volá se v `onUpdate` **před kreslením**, aby
    //! karta mohla napsat „nacitam" (W32). Vlastní odeslání dělá `send()`.
    //!
    //! ⛔ NEPŘIDÁVAT SEM ZÁPIS. Kdyby se tady zapsalo razítko
    //! `noteGlanceFetchTry`, brzdilo by i pokus, který se pak vůbec neodeslal
    //! (třeba proto, že kreslení mezitím spadlo) — a diagnostika 17/19 by
    //! hlásila „bez odpovedi" na request, který nikdy neexistoval.
    //!
    //! ⛔ POŘADÍ KONTROL JE ZÁMĚRNÉ: napřed to, co je zadarmo (vypínač,
    //! brzda), teprve pak sáhnutí do `Storage`.
    function shouldFetch(now as Lang.Number) as Lang.Boolean {
        if (!ENABLED) { return false; }

        // ── 1) Brzda — kdy jsme to zkoušeli naposledy ──────────────────────
        // ⚠️ Razítko se zapisuje při ODESLÁNÍ (`noteGlanceFetchTry`), takže
        // brzdí i pokus, který skončil chybou. Jinak by se neúspěch opakoval
        // při každém vykreslení a rádio by jelo naprázdno.
        var lastTry = GlucoBiteInfo.lastGlanceFetch();
        if (lastTry != null) {
            var sinceTry = now - (lastTry as Lang.Number);
            // `sinceTry < 0` = přehozené hodiny hodinek → brzdu pustit.
            if (sinceTry >= 0 && sinceTry < MIN_GAP_S) { return false; }
        }

        // ── 2) Máme čerstvá data? Pak není co řešit ────────────────────────
        // ⚠️ Poměřuje se `cg_at` (kdy DORAZILA odpověď), ⛔ ne stáří hodnoty.
        // Stará hodnota z čerstvého stažení znamená, že server nic novějšího
        // nemá — a druhý request by přinesl přesně totéž.
        var fetched = GlucoBiteInfo.lastFetch();
        if (fetched != null) {
            var sinceFetch = now - (fetched as Lang.Number);
            if (sinceFetch >= 0 && sinceFetch < FRESH_ENOUGH_S) { return false; }
        }

        // ── 3) Token ───────────────────────────────────────────────────────
        var token = null;
        try { token = Application.Storage.getValue("jwt_token"); } catch (e) {}
        if (!(token instanceof Lang.String) || token.equals("")) { return false; }

        // ⛔ Server už jednou řekl, že token neplatí. Další request by dostal
        // totéž — a glance stejně kreslí výzvu „Sparovat znovu".
        var needsPairing = null;
        try {
            needsPairing = Application.Storage.getValue("needs_pairing");
        } catch (e) {}
        if (needsPairing != null && needsPairing == true) { return false; }

        // ── 4) ⛔ NIKDY DVA REQUESTY VEDLE SEBE ────────────────────────────
        // Venu Sq 2 umí při dvou souběžných requestech odpojit BLE (známý
        // problém z v1 a důvod, proč `GlucoBiteBackground` posílá sériově).
        // ⚠️ Oba zámky jsou ve `Storage`, tedy platí NAPŘÍČ PROCESY — jen tak
        // může glance vědět, že zrovna běží background cyklus nebo párování.
        var sending = null;
        try { sending = Application.Storage.getValue("is_sending"); } catch (e) {}
        if (sending != null && sending == true) { return false; }

        var pairBusy = false;
        try { pairBusy = GlucoBitePairing.isBusy(); } catch (e) {}
        if (pairBusy) { return false; }

        return true;
    }

    //! ⭐ Odeslat. ⛔ Volat JEN když `shouldFetch()` řekla `true` a ⛔ AŽ JE
    //! KARTA VYKRESLENÁ — tohle je poslední věc, kterou glance dělá.
    //!
    //! ⚠️ Token se čte ZNOVU, i když ho `shouldFetch` už jednou četla.
    //! ⛔ Záměrně: alternativa je držet ho mezi voláními v členské proměnné,
    //! tedy nechat JWT ležet v paměti glance procesu déle, než je nutné —
    //! a ušetřilo by to jedno čtení `Storage`. Nestojí to za to.
    function send(now as Lang.Number) as Lang.Boolean {
        var token = null;
        try { token = Application.Storage.getValue("jwt_token"); } catch (e) {}
        if (!(token instanceof Lang.String) || token.equals("")) { return false; }

        // ⭐ Generace se zachytí TĚSNĚ PŘED odesláním, ⛔ ne v `initialize()`:
        // mezi vytvořením objektu a requestem se dá stihnout odpárovat.
        _gen = GlucoBiteCurrent.generation();

        // ⚠️ Razítko PŘED requestem, ne po něm — viz brzda v `shouldFetch`.
        GlucoBiteInfo.noteGlanceFetchTry(now);
        // ⭐ W33: rádiové okno z glance se počítá — jinak by stránka „Spotreba"
        // ukazovala míň requestů, než hodinky doopravdy dělají.
        // ⚠️⚠️ W35: do VLASTNÍHO počítadla (`noteRadioUi`), ⛔ ne do toho, kam
        // píše background. Do 1.10.0 tekly obě cesty do jednoho čísla a řádek
        // „- stazeno" tím přestal odpovídat na otázku, kvůli které vznikl
        // („zrušila přiložená glykémie druhý request z pozadí?"). Stažení
        // z glance ⛔ nejde řídit kódem — roste tím, jak často se majitel dívá.
        try { GlucoBiteCurrent.noteRadioUi(); } catch (e) {}
        try {
            Communications.makeWebRequest(
                GlucoBitePairing.URL_CURRENT,
                null,
                {
                    :method => Communications.HTTP_REQUEST_METHOD_GET,
                    :headers => { "Authorization" => "Bearer " + token },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onResponse)
            );
            return true;
        } catch (ex) {
            // ⚠️ `-1` = „ani neodešlo". ⛔ Ne `0` — ta nula znamená „odešlo,
            // odpověď nedorazila" a to je úplně jiná diagnóza.
            GlucoBiteInfo.noteGlanceFetchResult(-1);
            return false;
        }
    }

    //! Odpověď. Ukládá se přes `GlucoBiteCurrent.store()`, tedy do **týchž**
    //! klíčů `cg_*` jako popředí i background — ⛔ nikdy vlastní kopie dat.
    //! Právě proto se glance a otevřený widget nemůžou rozejít v čísle.
    function onResponse(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        // ⛔⛔ ODPOVĚĎ Z JINÉHO SPÁROVÁNÍ SE ZAHODÍ CELÁ — ⛔ včetně stopy
        // v diagnostice. „Jak dopadl poslední glance request?" je vlastnost
        // ÚČTU (proto ji `GlucoBiteInfoFg.resetCurrent()` maže) a odpověď na účet,
        // který na hodinkách už není, není odpověď.
        if (!GlucoBiteCurrent.genOk(_gen)) { return; }
        try {
            GlucoBiteInfo.noteGlanceFetchResult(responseCode);
        } catch (e) {}
        try {
            GlucoBiteCurrent.store(_gen, responseCode, data, Time.now().value());
        } catch (e) {}
        // ── ⭐ PŘEKRESLIT KARTU — DVĚ VĚTVE, OBĚ DOBŘE (W32) ────────────────
        //
        // (a) **Live UI Update** (hudební modely, fēnix 8): karta se překreslí
        //     OKAMŽITĚ a čerstvá hodnota je vidět ve stejném okamžiku.
        // (b) **Background UI Update** (`venusq2` a spol.): Garmin říká
        //     výslovně *„calls to WatchUi.requestUpdate() will have no
        //     effect"* — tohle volání tam tedy ⛔ neudělá nic.
        //     ⭐ A nevadí to: `store()` o řádek výš už hodnotu uložil a systém
        //     kartu překreslí sám, jakmile na ni uživatel přejede (*„could
        //     update their glance view when it becomes visible (activated)"*).
        //     Zbytek je pak na spodním řádku vidět jako přechod
        //     „nacitam… → hodnota" — viz rozbor W32 v hlavičce souboru.
        //
        // ⛔ FAIL-SAFE: `try` je proto, že tohle ⛔ NESMÍ NIC SHODIT. Kdyby
        // `requestUpdate()` z glance kontextu na kterémkoli modelu vyhodilo
        // výjimku (API dokumentace `WatchUi.requestUpdate()` u něj žádnou
        // neuvádí, ale ⛔ neověřeno na zařízení), spolkne se — hodnota už je
        // v `Storage` a chování zůstane přesně jako v 1.9.0.
        try { WatchUi.requestUpdate(); } catch (e) {}
    }
}
