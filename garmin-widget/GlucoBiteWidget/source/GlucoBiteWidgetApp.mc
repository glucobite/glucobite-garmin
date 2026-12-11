import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;
import Toybox.System;

//! W06: App entry — registers background sync + returns View + Delegate.
class GlucoBiteWidgetApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }


    function onStart(state as Dictionary?) as Void {
        // ═══ NOUZOVKA — ⛔ ZA BĚŽNÉHO PROVOZU NEPOUŽÍVAT ═══════════════════
        // Ruční vložení device tokenu do zdrojáku. Nechává se tu jen jako
        // poslední záchrana, kdyby serverové párování vypadlo (např. při
        // migraci backendu) a bylo potřeba hodinky rozchodit hned.
        //
        // ⛔ PROČ SE TO NESMÍ POUŽÍVAT:
        //   1. Nález **AUD8-M7-008 / M146** — token ve zdrojáku je blokátor
        //      publikace v obchodě. Tester tudy neprojde: nemá jak si token
        //      obstarat a musel by kvůli tomu překládat appku.
        //   2. **Každá rotace `JWT_SECRET_KEY` na serveru zabije hodinky.**
        //      Stalo se 25. 8. 2026 — widget dostával 401, tiše selhával
        //      dokola a na zápěstí nebylo poznat proč. S párovacím kódem si
        //      uživatel pomůže sám, s tokenem ve zdrojáku potřebuje SDK.
        //   3. Token by se dostal do gitu.
        //
        // ✅ SPRÁVNÁ CESTA (od 27. 8. 2026): hodinky si samy vyžádají kód,
        //    ukážou ho na displeji a uživatel ho opíše v mobilní appce.
        //    Viz `GlucoBitePairing`.
        //Application.Storage.setValue("jwt_token", "TOKEN_SEM");

        // ⭐ PÁROVÁNÍ (2026-08-26) — tady se jen připraví návrat.
        //
        // ⛔ ZÁMĚRNĚ SE TU NEPÁRUJE. `onStart` běží i tehdy, když se aplikace
        // spustí jako GLANCE. Samotná výměna kódu se proto spouští až
        // z `GlucoBiteWidgetView.onShow()` — tedy z PLNÉ obrazovky widgetu —
        // a z background service. Viz `GlucoBitePairing._fgAllowed`.
        //
        // ⚠️ W31: důvod ⛔ NENÍ „glance nesmí na síť" (smí — viz hlavička
        // `GlucoBiteGlanceView`). Důvody jsou dva a oba platí dál:
        //   1. párování se musí **potvrdit na plné obrazovce** (s jakým účtem),
        //      takže z karty se stejně nedá dokončit;
        //   2. `GlucoBitePairing` je ⛔ mnohem těžší než jedno `GET /current`
        //      a v 32 kB glance rozpočtu se s ním nehazarduje.
        try {
            GlucoBitePairing.setDoneCallback(method(:onPairingDone));
        } catch (e) {
            // Párování nikdy nesmí zabránit startu widgetu.
        }

        // ⚠️ Registruje timer i tehdy, když token ještě není, ale párování
        // běží — jinak by se na čerstvé instalaci background service nikdy
        // nespustil a párování by záviselo jen na tom, jestli uživatel widget
        // otevře.
        _ensureTimerRegistered();
    }

    // ⭐ 1.28.1 (30. 9. 2026): `onSettingsChanged()` SMAZÁNO — spolu se starou
    // cestou párování (kód z App Settings → `/pair`, `GlucoBitePairing
    // .tryLegacyNow`) a s `resources/properties.xml` + `settings/settings.xml`.
    // Widget je sideloadovaný ⇒ v Garmin Connect App Settings vůbec nemá, obě
    // hodinky v provozu jsou 1.27.0 a server má `/pair-init` + `/pair-poll` od
    // 27. 8. 2026. Bez nastavení systém `onSettingsChanged` nevolá; výchozí
    // implementace `AppBase` zůstává. Záznam: `docs/tester1/zaznamy/W1281.md`.

    //! Párování v POPŘEDÍ doběhlo (úspěšně i neúspěšně) → překreslit.
    //! ⛔ Z background service se tohle NIKDY nevolá — tam žádné UI není.
    //!
    //! ⚠️ Registrace timeru se tu opakuje ZÁMĚRNĚ: na čerstvé instalaci je
    //! `onStart` ještě dřív, než párování začne (žádný token, žádný kód), takže
    //! podmínka „je co dělat?" tehdy neplatí. Tohle je první okamžik, kdy platí.
    function onPairingDone() as Void {
        _ensureTimerRegistered();
        try { WatchUi.requestUpdate(); } catch (e) {}
    }

    function onStop(state as Dictionary?) as Void {
        // Background continues running after widget closes
    }

    //! Return view + delegate for user interaction.
    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var view = new GlucoBiteWidgetView();
        var delegate = new GlucoBiteDelegate(view);
        return [view, delegate];
    }

    //! GLANCE — karta v seznamu, který se objeví přejetím z ciferníku.
    //!
    //! Tohle je to, co majitel popsal: řádek vedle kroků, spánku a počasí,
    //! na kterém je hned vidět glykémie a IOB. Klik ho otevře na celou
    //! obrazovku (`getInitialView`).
    //!
    //! ⚠️ Vyžaduje Connect IQ 3.1.3+ (`minApiLevel` je 3.2.0, sedí)
    //! a zařízení, které glance podporuje. Venu Sq 2 ano.
    //! ⚠️ Glance nic nepočítá a nealarmuje; kreslí to, co je v `Storage`.
    //! ⭐ W31: síť z glance ⛔ NENÍ zakázaná (doloženo dokumentací Garminu) —
    //! stahuje se přes `GlucoBiteGlanceNet` a **až po vykreslení karty**.
    //! Viz hlavička `GlucoBiteGlanceView`.
    //! ⚠️ BEZ TYPOVÉ ANOTACE (oprava 2026-08-26).
    //! `[WatchUi.GlanceView] or Null` překladač odmítl:
    //!   „Cannot override 'AppBase.getGlanceView' with a different return type."
    //! Základní třída ho deklaruje šířeji (glance view i delegát). Vypsat ten
    //! typ přesně je křehké napříč verzemi SDK — a nic tím nezískáme, protože
    //! návratovou hodnotu konzumuje jen systém.
    function getGlanceView() {
        return [new GlucoBiteGlanceView()];
    }

    //! W06: Provide background service delegate.
    //! Called by OS after reboot — ensures timer is always registered.
    function getServiceDelegate() as [System.ServiceDelegate] {
        _ensureTimerRegistered();
        return [new GlucoBiteBackground()];
    }

    //! Register temporal event if there is anything to do.
    //! Safe to call multiple times — Garmin SDK deduplicates registration.
    //!
    //! ⭐ ZMĚNA 2026-08-26: registruje se i tehdy, když token JEŠTĚ NENÍ.
    //!
    //! PROČ: podmínka byla „mám token?", což je chycená past sama o sobě —
    //! bez tokenu se neregistroval timer, takže background nikdy neběžel,
    //! takže se nikdy nespároval, takže nikdy nebyl token. Podmínka se ptá
    //! „je co dělat?" (pozitivní detekce stavu, viz KB).
    //!
    //! ⭐ ZMĚNA 2026-08-27: „je co dělat?" se už NEPTÁ na kód v App Settings.
    //! Po otočení směru párování je vyplněné pole jen jedna z možností (a ta
    //! vzácnější). Správná otázka je **„mám token, NEBO běží párování?"** —
    //! a na to odpovídá `GlucoBitePairing.isPairing()`: pokrývá kód na displeji
    //! z nové cesty, běžící request, odložený token i stav `needs_pairing`
    //! (server token odmítl). (Kód v App Settings do 1.28.0; smazán v 1.28.1.)
    //!
    //! ⚠️ Timer se ZÁMĚRNĚ nikdy neruší. `Background.deleteTemporalEvent()`
    //! by při jednom přechodném selhání čtení Storage zrušil fungující sběr
    //! dat — cena za pár prázdných probuzení navíc je nesrovnatelně nižší.
    //!
    //! ═══ ⭐⭐ W36 (2026-08-31): REGISTRUJE SE, JEN KDYŽ JE POTŘEBA ══════════
    //! 🔴 CO BYLO ŠPATNĚ. Registrace se volala při KAŽDÉM `onStart` — a ten
    //! běží i při **vykreslení glance karty**. Dokumentace Garminu
    //! (*Core Topics → Glances → Glance Lifecycle*, „Background UI Update"):
    //!   „During a background update, the Widget and its GlanceView will run
    //!    through a complete life cycle. … `AppBase.onStart()`,
    //!    `AppBase.getGlanceView()` will be called …"
    //! Venu Sq 2 do téhle kategorie patří (nehudební model).
    //!
    //! A `registerForTemporalEvent` registraci ⛔ nenechá být:
    //!   „Only one temporal event may be registered at a time. Calling
    //!    `registerForTemporalEvent` will overwrite any previously registered
    //!    temporal events." (API docs, Toybox.Background)
    //! → přepis intervalem odpočet **rozjede znovu od téhle chvíle**.
    //!
    //! ⭐ PROČ TO VADÍ PRÁVĚ TADY. Majitel: *„občas na hodinky koukám právě
    //! v noci, abych věděl, jak na tom jsem, když se probudím."* Každý noční
    //! pohled na kartu posunul nejbližší cyklus o celých pět minut → díra ve
    //! sběru. ⛔ Glykémie, kterou VIDÍ, tím netrpí (od W31 si ji karta stahuje
    //! sama); trpí jen kompletnost dat a rovnoměrnost cyklu.
    //!
    //! ⛔⛔ FAIL-SAFE SMĚR JE JEDNOZNAČNÝ: **při nejistotě REGISTROVAT.**
    //! Posunutý cyklus stojí jednu pětiminutovou mezeru; neregistrovaný timer
    //! znamená ⛔ ŽÁDNÝ SBĚR DAT VŮBEC. Proto `_timerNeedsRegister()` vrací
    //! `false` (= „neregistruj") **jedinou cestou**: systém sám potvrdí, že má
    //! naplánovaný přesně pětiminutový interval. Cokoli jiného — `null`,
    //! výjimka, jiná hodnota, nečitelný typ, staré SDK — vede k registraci.
    const TIMER_INTERVAL_S = 5 * 60;

    //! ⭐ Druhá pojistka, a ta důležitější: **ptá se na STAV sběru, ne na API.**
    //!
    //! Kdyby `getTemporalEventRegisteredTime()` na nějakém firmwaru lhalo
    //! (hlásilo registraci, která ve skutečnosti nikam neplánuje), spoléhat se
    //! jen na něj by znamenalo widget, který ⛔ navždy mlčí a nikdo neví proč.
    //! Proto se dřív než API čte `last_bg_run` — razítko, které si zapisuje
    //! `GlucoBiteBackground.onTemporalEvent()` na začátku KAŽDÉHO cyklu.
    //! Když je starší než tohle, timer se přeregistruje bez ohledu na API.
    //!
    //! ⚠️ 30 minut = 6 zahozených cyklů. ⛔ Ne kratší: background události se
    //! během nahrávané aktivity běžně nedoručují a po dvouhodinovém běhu by
    //! kratší práh oživil přesně to přeplánovávání, které se tu opravuje.
    //! ⛔ Ne delší: půl hodiny mlčení je nejdelší mezera, kterou je ještě
    //! únosné dohnat.
    const TIMER_WATCHDOG_S = 30 * 60;

    function _ensureTimerRegistered() as Void {
        var hasToken = false;
        var token = Application.Storage.getValue("jwt_token");
        if (token != null && token instanceof Lang.String && !token.equals("")) {
            hasToken = true;
        }

        var pairing = false;
        try { pairing = GlucoBitePairing.isPairing(); } catch (e) {}

        if (hasToken || pairing) {
            if (_timerNeedsRegister()) {
                // ⚠️ Nově v `try`. Do W36 tu bylo holé volání a výjimka
                // (`InvalidBackgroundTimeException` — událost dřív než 5 min po
                // té poslední) by shodila `onStart`, tedy i vykreslení glance.
                // ⛔ Riziko se změnou KLESÁ, protože se volá řádově méně často.
                try {
                    Background.registerForTemporalEvent(
                        new Time.Duration(TIMER_INTERVAL_S)
                    );
                    // ⛔ ZÁMĚRNĚ AŽ ZA registrací: razítko znamená „povedlo se",
                    // ⛔ ne „zkusilo se". Když volání spadne, razítko zůstane
                    // staré a diagnostika (stránka „Zarizeni", řádek `Timer`)
                    // ukáže NEPLANOVAN — a příští start to zkusí znovu.
                    GlucoBiteCurrent.noteTimerRegistered(Time.now().value());
                } catch (e) {
                }
            }
            _ensureActivityEventRegistered();
        }
    }

    //! Má se timer (pře)registrovat? ⛔ `false` jen při POZITIVNÍM potvrzení.
    //!
    //! ⚠️ Pořadí kroků je schválně: nejdřív se ptáme, jestli sběr **opravdu
    //! běží** (razítko z background cyklu), a teprve pak, co o tom tvrdí API.
    //! Kdyby API lhalo, krok ① ho přebije; kdyby lhalo razítko, krok ② jen
    //! povolí registraci navíc. Obě chyby tedy padají na tu neškodnou stranu.
    function _timerNeedsRegister() as Lang.Boolean {
        // ── ① Běží sběr dat? ────────────────────────────────────────────────
        try {
            var now = Time.now().value();
            var ref = null;
            // Razítko background cyklu — píše `GlucoBiteBackground`.
            // ⚠️ Klíč je tu schválně jako literál: je to CIZÍ klíč a přejmenovat
            // ho na jednom místě, aniž by to tady spadlo, ⛔ nejde uhlídat jinak
            // než tímhle komentářem.
            var raw = Application.Storage.getValue("last_bg_run");
            if (raw instanceof Lang.Number) {
                ref = raw as Lang.Number;
            } else {
                // ⭐ Čerstvá instalace: cyklus ještě ani jednou neproběhl, takže
                // „jak dlouho je ticho" se počítá od NAŠÍ poslední registrace.
                // Bez tohohle by se po instalaci registrovalo při každém pohledu
                // na kartu — tedy přesně ta vada, která se opravuje.
                var stamp = GlucoBiteCurrent.lastTimerRegister();
                if (stamp instanceof Lang.Number) { ref = stamp as Lang.Number; }
            }
            // Nikdy nic → nikdy se neregistrovalo ani neběželo → REGISTRUJ.
            if (ref == null) { return true; }
            // ⚠️ Lokální ne-null kopie — zúžení typu po `== null` větvi
            // překladač uznat NEMUSÍ (past ověřená v tomhle projektu).
            var refN = ref as Lang.Number;
            // `now < refN` = přehozené hodiny hodinek → nevíme nic → REGISTRUJ.
            if (now < refN) { return true; }
            if ((now - refN) > TIMER_WATCHDOG_S) { return true; }
        } catch (e) {
            return true;
        }

        // ── ② Co o tom tvrdí systém? ────────────────────────────────────────
        // `Background.getTemporalEventRegisteredTime()` — ⭐ API Level **3.0.0**,
        // `minApiLevel` widgetu je 5.0.0, takže je k dispozici všude, kde se
        // widget vůbec nainstaluje. Vrací `Time.Duration` (interval, náš případ),
        // `Time.Moment` (konkrétní okamžik) nebo `null` (nic naplánováno).
        //
        // ⚠️ Hodnota se čte tolerantně přes `GlucoBiteCurrent.secondsOf()`,
        // ⛔ ne přes `instanceof Time.Duration`. Důvod je stejný jako
        // u `GlucoBiteActivities._readSeconds`: v tomhle prostředí se nedá
        // přeložit ani odladit, takže „co když to vrátí něco jiného" musí
        // vyřešit kód, ne předpoklad. Okamžik (`Moment`) dá unixové razítko
        // v miliardách, interval dá 300 — splést se to nemůže.
        try {
            var secs = GlucoBiteCurrent.secondsOf(
                Background.getTemporalEventRegisteredTime());
            if (secs == null) { return true; }
            // ⚠️ Lokální ne-null kopie s castem — viz past o pár řádků výš.
            var secsN = secs as Lang.Number;
            if (secsN == TIMER_INTERVAL_S) {
                // ⭐ JEDINÁ CESTA K „NEREGISTROVAT".
                return false;
            }
        } catch (e) {
            return true;
        }
        return true;
    }

    //! ⭐ Probuzení na KONCI AKTIVITY (API 3.0.10, 2026-08-26).
    //!
    //! Je to **samostatná registrace** — s pětiminutovým limitem
    //! `registerForTemporalEvent` se netluče a nenahrazuje ho.
    //!
    //! 🪤 ZÁMĚRNĚ BEZ `Background has :registerForActivityCompletedEvent`.
    //! `has` na neexistující metodu vrátí `false` **tiše** — přesně tak nám
    //! měsíc nechodila respirace (`SensorHistory has :getRespirationRateHistory`
    //! na funkci, která vůbec neexistuje). Kdyby se to samé stalo tady,
    //! aktivity by prostě nikdy nechodily a nic by to neohlásilo.
    //!
    //! Místo toho: zavolat přímo v try/catch a **zapsat ÚSPĚCH** do
    //! `Application.Storage` (`act_reg_ok`). Diagnostika pak ukazuje STAV
    //! („registrace platí od …"), ne příznak selhání — pravidlo pozitivní
    //! detekce z KB.
    //!
    //! ⚠️ Když registrace selže, aktivity se tím NEZTRATÍ: přijdou o `subSport`,
    //! ale interval a sport dožene čtení historie v každém temporal cyklu.
    //!
    //! ═══ ⭐ W33 (2026-08-28): RAZÍTKO SE PŘEPISUJE JEN JEDNOU ZA DEN ════════
    //! 🔴 Do W33 se `act_reg_ok` zapisovalo při KAŽDÉM volání téhle funkce —
    //! tedy při každém `onStart` (což je i **každé vykreslení glance karty**,
    //! protože na „Background UI Update" zařízeních systém pro glance spustí
    //! celý životní cyklus aplikace), při každém background cyklu
    //! (`getServiceDelegate`) a při každé změně nastavení.
    //! To je zápis do flash **stovky až tisíce × denně** za informaci, která
    //! se nemění: „registrace platí".
    //!
    //! ⭐ Nová registrace se volá ZE STEJNÝCH MÍST A STEJNĚ ČASTO (je to
    //! systémové volání, ⛔ ne zápis do flash) — šetří se výhradně to razítko.
    //! ⛔ Pojistka tím nepřestává hlídat STAV: když registrace začne padat,
    //! klíč se smaže OKAMŽITĚ, protože `catch` mazání nepodmiňuje.
    //!
    //! ⚠️ Den je schválně: diagnostika ukazuje „registrace platí od …" a den
    //! staré razítko odpovídá na tutéž otázku stejně dobře jako pětiminutové.
    const REG_NOTE_MIN_S = 24 * 60 * 60;

    function _ensureActivityEventRegistered() as Void {
        try {
            Background.registerForActivityCompletedEvent();
            var now = Time.now().value();
            var last = Application.Storage.getValue("act_reg_ok");
            if (last instanceof Lang.Number) {
                var lastN = last as Lang.Number;
                // `now < lastN` = přehozené hodiny → přepsat.
                if (now >= lastN && (now - lastN) < REG_NOTE_MIN_S) { return; }
            }
            Application.Storage.setValue("act_reg_ok", now);
        } catch (e) {
            // ⛔ ZDE BEZ PODMÍNKY: selhání registrace musí být vidět HNED.
            Application.Storage.deleteValue("act_reg_ok");
        }
    }
}

// ⭐ 2026-09-08: globální `getApp()` ze šablony SDK odstraněno — nikdo ho nevolal
// a jako globální symbol se nahrával do VŠECH tří rozsahů (pozadí, glance, app).
