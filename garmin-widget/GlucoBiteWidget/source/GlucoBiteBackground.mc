import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;
import Toybox.System;

//! Background service — sbírá vzorky a posílá je v dávkách (widget v2, 2026-08-26).
//!
//! ═══ CO SE ZMĚNILO PROTI v1 ═══
//! v1 posílal JEDNU aktuální hodnotu každých 5 minut a při výpadku ji ztratil.
//! Čtení bylo `SensorHistory(:period => 1)`, takže se zahazovala celá historie,
//! kterou Garmin mezitím naměřil.
//!
//! v2:
//!   1. `GlucoBiteSamples.collect`  — přečti VŠE od kurzoru
//!   2. `GlucoBiteQueue.enqueue`    — ulož do fronty (přežije výpadek)
//!                                    + posuň LOKÁLNÍ kurzor
//!   3. `GlucoBiteQueue.snapshot`   — vezmi dávku (velikost = `batch_limit`)
//!   4. odešli
//!   5. AŽ PO POTVRZENÍ → `clearSent` + `applyServerCursor` (= SERVEROVÝ kurzor)
//!
//! ⭐ Krok 5 se NIKDY nedělá dřív. Kdyby se fronta smazala hned po odeslání,
//! neúspěšný request by data ztratil natrvalo — a hodinky by si myslely,
//! že je poslaly.
//!
//! ═══ ADAPTIVNÍ DÁVKA + DVA KURZORY (oprava 2026-08-27) ═══
//! Na Venu Sq 2 se sešly dvě chyby, které se navzájem krmily:
//!   ① dávka 200 vzorků (~12 kB) přesáhla nedokumentovaný limit velikosti
//!      BLE requestu → `-102 BLE_REQUEST_TOO_LARGE`, neodešlo NIC;
//!   ② kurzor se posouval až po potvrzení, ale `collect` četl od kurzoru →
//!      každý neúspěch znamenal, že se tytéž vzorky zařadily do fronty znovu.
//! Fronta rostla → dávka rostla → selhávala spolehlivěji. Jednosměrná past.
//! Řešení: `batch_limit` se učí za běhu (`grow`/`shrink`) a kurzory jsou dva
//! (lokální „přečteno" vs. serverový „potvrzeno"). Detail v `GlucoBiteCursors`.
//!
//! ═══ ZPĚTNÁ KOMPATIBILITA ═══
//! ~~404 na `/batch` → automatický fallback na starý `/data` (`batch_unsupported`,
//! po 24 h znovu ověřit).~~
//! ⭐ **1.28.1 (30. 9. 2026): fallback SMAZÁN** (`_sendLegacy`, `onLegacyReceive`,
//! `_batchSupported`, `BATCH_RECHECK_S`). Byl to most pro widget, který dorazí
//! na hodinky dřív než `/batch` na server — `/batch` je na serveru od
//! 26. 8. 2026 (backend 1.4.0) a obě hodinky v provozu jsou 1.27.0. Stál
//! ~730 B kódu v 32 kB pozadí, které 1.28.0 přeteklo (OOM). ⇒ 404 na `/batch`
//! je teď chyba jako každá jiná (`_handleError`: `last_error`, fronta ⛔ zůstává,
//! `/current` jede dál). Klíč `batch_unsupported` už nikdo nepíše.
//! Záznam: `docs/tester1/zaznamy/W1281.md`.
//!
//! Known issue z v1 (platí dál): Venu SQ 2 umí odpojit BLE při příliš častých
//! requestech. Interval 5 minut zůstává.
//!
//! ═══ 🔴 `/current` JEDE KAŽDÝ CYKLUS (oprava 2026-08-27) ═══
//! Do téhle chvíle se `/current` (glykémie + IOB pro glance) volalo **jen
//! z `onBatchReceive` při 200/201**. Tím se „ukázat aktuální glykémii" stalo
//! **rukojmím** „nahrát vzorky z hodinek": stačilo, aby dávka neprošla
//! (`-102`, `-104`, 5xx) nebo aby nebylo co poslat, a glykémie se nestáhla
//! VŮBEC. Na glance pak stárla (naměřeno 8 minut) a vypadalo to jako výpadek
//! CGM, i když server měl čerstvá data.
//!
//! ⛔ **Není to totéž jako „posílat víc requestů".** Počet requestů za cyklus
//! se nezvýšil — jen se `/current` přesunulo z jedné šťastné větve na
//! **jediný společný konec cyklu**. Sériově, nikdy souběžně (Venu Sq 2 umí při
//! dvou paralelních requestech odpojit BLE — viz `_fetchCurrent`).
//!
//! **KDY SE `/current` STAHUJE (vyjmenované stavy):**
//!   ✅ dávka prošla (200/201)
//!   ✅ dávka selhala (`-102`, 4xx, 5xx, 404…) — hodnota na
//!      zápěstí s odesíláním vzorků nesouvisí
//!   ✅ nebylo co poslat (prázdná fronta i fronta aktivit)
//!   ✅ ⭐ dávka se ZÁMĚRNĚ odložila (spořicí kadence W33, `_canDefer`) —
//!      ⛔ na čerstvost glykémie to nesmí mít vliv, a nemá
//!   ⛔ ⭐ **`-104` / `-300` / `-101` z dávky** — telefon není v dosahu /
//!      timeout / ⭐ 1.25.0: plná fronta požadavků na telefonu (nález #4).
//!      Není kudy; další request by byl jen rádio navíc. Rozbor v `_handleError`.
//!   ~~✅ stará cesta `/data`~~ (smazána v 1.28.1; 404 = „dávka selhala")
//!   ⛔ **párování běží** (vlastní i cizí zámek `pair_busy`) — token ještě
//!      není, request by šel naprázdno a tloukl by se s párovacím requestem
//!   ⛔ **žádný token** — nemáme čím se autentizovat
//!   ⛔ **401 z dávky** — server právě řekl, že token neplatí; `/current` by
//!      dostalo totéž. Uživatel to vidí jako „Sparuj znovu".
//!   ⛔ ⭐ **čeká se na nové spárování** (1.17.0, bod 5 rozboru) — token je
//!      odmítnutý, takže ⛔ neodejde ani dávka, ani `/current`. ⭐ Sběr vzorků
//!      a aktivit ale běží dál a fronta se plní; ⛔ jediné, co stojí, je síť.
//!      ⚠️ Výjimka: jednou za `GlucoBitePairing.RECHECK_AFTER_S` (6 h) se
//!      pošle drobný `/current` jako OVĚŘENÍ — ⛔ nikdy dávka. Bez toho by
//!      jediný přechodný 401 umlčel hodinky natrvalo.
//!   ⛔ **`is_sending` drží jiný cyklus** — mohl by běžet request na pozadí
//!
//! ⛔⛔ `Background.exit()` SE SMÍ ZAVOLAT **JEDNOU**. Od téhle změny vede
//! k závěru cyklu víc cest, než se dá uhlídat okem, proto je **jediný východ**
//! `_endCycle()` → `_fetchCurrent()` → `_exit()`, a `_exit()` má tvrdou
//! pojistku `_exited`. ⛔ Kdo přidá nové `Background.exit(...)` mimo `_exit()`,
//! riskuje dvojí ukončení a Garmin službu zabije.
//!
//! ═══ 🔴 CHYBA ODESÍLÁNÍ JE STAV, NE ZÁZNAM V KRONICE (oprava 2026-08-27) ═══
//! Do téhle chvíle se `last_error` mazalo **jediným způsobem**: úspěšnou
//! dávkou (`onBatchReceive` / `onLegacyReceive` při 200/201). Když se spojení
//! obnovilo ve chvíli, kdy **nebylo co poslat** (prázdná fronta vzorků
//! i aktivit), žádný request neodešel — a chyba na stránce „Chyby" trčela
//! **navždy**. Majitel to nahlásil přesně takhle: *„ta chyba reálně chvilku
//! byla, ale už spojení je a aktualizace probíhají… mažou se chyby, které
//! jsou vyřešené?"*
//!
//! ⛔ Stránka diagnostiky tím ukazovala **historii vydávanou za současnost** —
//! porušení pravidla, na kterém tenhle projekt stojí: *pojistka hlásí STAV
//! („funguje to TEĎ?"), ne příznak („někdy selhalo")*.
//!
//! **Jak to funguje nově — tři klíče, jedno pravidlo:**
//!   * `last_error`    — kód POSLEDNÍHO neúspěšného pokusu (⛔ už se nemaže,
//!                       drží se kvůli řádku „Drive odesilani"),
//!   * `last_error_at` — kdy k němu došlo,
//!   * `last_send_ok`  — kdy byla cesta odesílání naposledy **prokazatelně
//!                       v pořádku**.
//! Chyba je AKTUÁLNÍ, jen když `last_error_at > last_send_ok`. Jinak je to
//! historie a diagnostika ji ukáže šedě jako „pred 20 min", ⛔ ne jako
//! současný stav (`GlucoBiteDiag.drawErrors`).
//!
//! ⚠️ `last_send_ok` je ZÁMĚRNĚ jiný klíč než `last_sync`. `last_sync` znamená
//! „kdy naposledy něco ODEŠLO" a kreslí se z něj stav „Pripojeno" na stránce
//! 3/9; kdyby ho nastavil i prázdný cyklus, hlásily by hodinky „Pripojeno"
//! bez jediného úspěšného requestu. To by byla druhá lež místo první.
//!
//! Viz `docs/API-KONTRAKT-WIDGET-V2.md`.
(:background)
class GlucoBiteBackground extends System.ServiceDelegate {

    // ⭐ 1.31.0 (Q6): adresa serveru ⛔ už není tady — `GlucoBitePairing.URL_API`
    // z vygenerovaného `GlucoBiteServer.mc` (build-widget.ps1 z
    // `glucobite.config.json`). Pozadí tím nenarostlo (G6 29 816 B).

    //! Kolik historie vzít při úplně prvním běhu (nebo po přeinstalaci).
    //! ⚠️ NE celou dostupnou historii — první dávka by přetekla limit a přes
    //! BLE (400–800 B/s) by se přenášela nesmyslně dlouho.
    const FIRST_RUN_WINDOW_S = 2 * 60 * 60;

    // ⭐ 1.28.1: `BATCH_RECHECK_S` (fallback na `/data`) smazán — viz hlavička.

    // ═══ ⭐⭐⭐ W33 (2026-08-28): SPOŘICÍ KADENCE ODESÍLÁNÍ ═══════════════════
    //
    // 🔴 ODKUD SE BERE SPOTŘEBA. Widget v1 otevíral **jedno** rádiové okno za
    // cyklus (POST `/data`) = 288 denně. v2 otevírá **dvě** (POST `/batch` +
    // GET `/current`) = 576 denně. ⭐ To je ta největší jednotlivá změna proti
    // v1 a rádio je nejdražší věc, kterou hodinky umí — dražší než čtení
    // senzorů i než zápis do flash, o řád.
    //
    // ⭐ CO SE S TÍM DÁ DĚLAT, ANIŽ SE COKOLI ZTRATÍ:
    //   ⛔ `/current` zředit NEJDE — je to čerstvost glykémie, priorita č. 1.
    //   ✅ Dávku vzorků ZŘEDIT JDE. Vzorky leží ve frontě, fronta je drží přes
    //      výpadky (strop 500, od 1.28.0 150 a podle paměti; přírůstek ~10–15 za cyklus) a serveru je jedno,
    //      jestli dorazí za 5 nebo za 10 minut — ⛔ nic z nich se nezobrazuje
    //      na displeji a ⛔ nic z nich nealarmuje.
    //   → 288 + 144 = **432 oken denně místo 576, tedy −25 %.**
    //
    // ⚠️⚠️ **TENHLE VÝPOČET UŽ NEPLATÍ (W35, 2026-08-31).** Platil ve světě,
    // kde se glykémie stahovala vždy zvlášť. Od chvíle, kdy ji server přikládá
    // k odpovědi na dávku (W34), je odkládání dávky ⛔ K NIČEMU: samo o sobě
    // dá 432 oken, přiložení dá 288, a obojí dohromady taky 288. Změřeno na
    // zařízení, rozbor u `PIGGYBACK_TRUST_S` a v `_canDefer` (bod ⑤).
    // ⛔ Kód níž se NERUŠÍ — je to fail-safe pro server, který `current`
    // nepřikládá (starší verze, výpadek výpočtu). Jen se za normálního
    // provozu ⛔ neuplatní.
    //
    // ⛔⛔ ČTYŘI POJISTKY, BEZ KTERÝCH BY TO BYLO NEBEZPEČNÉ (viz `_canDefer`):
    //   ① nikdy se nevynechají dva cykly za sebou (rozestup < 2 × cyklus),
    //   ② ⛔ NIKDY, když čeká AKTIVITA — ta je nenahraditelná a vzácná,
    //   ③ ⛔ NIKDY, když je fronta velká (doháněcí vlna po výpadku),
    //   ④ ⛔ NIKDY, když odesílání zrovna NEFUNGUJE — jinak by se zdvojnásobil
    //      i čas do zotavení z chyby.
    //
    //! Nejkratší rozestup dvou POKUSŮ o dávku. ⚠️ 540 s a cyklus 300 s dává
    //! přesně „každý druhý cyklus": 300 < 540 (vynechat), 600 ≥ 540 (poslat).
    //! ⛔ Nedávat sem přesně 600 — cykly nechodí na sekundu a rozestup 599 s by
    //! vynechal i ten druhý, tedy 15 minut místo 10.
    const SEND_MIN_GAP_S = 540;

    // ═══ ⭐⭐⭐ W35 (2026-08-31): SPOŘICÍ KADENCE USTUPUJE PŘILOŽENÉ GLYKÉMII ══
    //
    // 🔴 CO SE ZMĚŘILO NA REÁLNÉM ZAŘÍZENÍ (Venu Sq 2, okno 11 h):
    //     Probuz. 141, uspor 71 · odeslano 71 · stazeno 78
    // Čekalo se `stazeno ≈ 0` (přiložená glykémie z W34 měla druhý request
    // zrušit). ⭐ **A ona funguje** — 141 probuzení − 71 úspor = 70 dávek,
    // a k nim ⛔ ANI JEDNO stažení navíc. Těch 78 stažení je ⭐ z těch
    // 71 ÚSPORNÝCH cyklů (+ pár z glance): cyklus, který dávku ⛔ neposlal,
    // nemá k čemu glykémii přiložit, takže si ji musí dotáhnout sám.
    //
    // ⭐⭐ TEDY: **W33 (odkládání dávky) a W34 (přiložená glykémie) se ruší.**
    // Spočítáno na dva cykly:
    //     ani jedno    → 2 dávky + 2 stažení = 4 rádiová okna
    //     jen W33      → 1 dávka  + 2 stažení = 3
    //     jen W34      → 2 dávky (glykémie uvnitř) = **2**
    //     obojí        → 1 dávka + 1 stažení = **2**
    // ⛔ Odkládání tedy dnes nešetří ANI JEDNO okno. Zato stojí:
    //   • vzorky dorazí na server o 5 minut později,
    //   • `- stazeno` na stránce 12/12 zůstane vysoko, takže se z něj ⛔ nedá
    //     poznat, jestli přiložená glykémie funguje (to je celý smysl
    //     toho čísla),
    //   • dvojnásobná dávka = delší rádiové okno na jeden request, tedy blíž
    //     k `-102`, kvůli kterému se dělal adaptivní `batch_limit`.
    //
    //! ⭐ Jak dlouho věřit tomu, že server glykémii přikládá. Když je poslední
    //! doklad čerstvější než tohle, dávka se ⛔ NEODKLÁDÁ (posílá se každý
    //! cyklus a glykémie jezdí s ní).
    //!
    //! ⛔⛔ FAIL-SAFE SMĚREM KE STARÉMU CHOVÁNÍ. Když klíč chybí (starší server,
    //! `current` spadlo, čerstvá instalace) nebo je starý, vrátí se přesně
    //! kadence z W33 — tedy stav, který na zařízení běží a funguje.
    //! ⚠️ 20 minut = tři zmeškané cykly. Kratší práh by kadenci přepínal při
    //! každém výpadku spojení, delší by ji nechal viset po změně na serveru.
    const PIGGYBACK_TRUST_S = 20 * 60;

    //! ⚠️ „Velká fronta" se ZÁMĚRNĚ neměří absolutním číslem, ale proti
    //! `GlucoBiteQueue.batchLimit()`: když je k dispozici PLNÁ dávka, jsme
    //! pozadu a šetřit se nesmí. Je to samoregulační — při běžném přírůstku
    //! (~10–15 vzorků za cyklus) se plná dávka (40+) nenastřádá, po výpadku
    //! ano a fronta se pak vyprazdňuje každý cyklus jako dřív.
    //! ⛔ Pevný práh by se rozešel s adaptivní dávkou (40 → 120) a při malém
    //! `batch_limit` by fronta rostla, aniž by to kdokoli poznal.

    // ═══ Stav JEDNOHO probuzení ══════════════════════════════════════════════
    // ⚠️ Tři příznaky, které dohromady zaručují „právě jednou".
    // ⛔ NEČÍST je jako obecný stav aplikace — platí výhradně pro běžící cyklus
    //    a resetují se na jeho začátku (viz `_beginCycle`).

    //! Už proběhl `Background.exit()`? ⛔ Druhé volání = Garmin zabije službu.
    private var _exited as Lang.Boolean;

    //! Už jsme v tomhle cyklu zkusili `/current`? (Zkusili — ne „povedlo se".
    //! Opakovat neúspěšný pokus by znamenalo druhý request navíc.)
    private var _currentTried as Lang.Boolean;

    //! S čím se má cyklus ukončit, až `/current` doběhne.
    //! ⚠️ Nese se v členské proměnné, protože mezi rozhodnutím „končíme"
    //! a skutečným `exit()` je asynchronní request.
    private var _exitStatus as Lang.Dictionary or Null;

    //! ⭐ Generace spárování zachycená PŘED odesláním (bod 8 rozboru, 1.17.0).
    //! ⛔ Odpověď z jiného spárování ⛔ nesmí naplnit cache ani posunout kurzory.
    private var _gen as Lang.Number or Null;

    //! ⭐ Běží tenhle cyklus VÝHRADNĚ kvůli ověření odmítnutého tokenu?
    //! (bod 5 rozboru — `GlucoBitePairing.shouldRecheckToken`). ⛔ Jen tehdy
    //! smí `_fetchCurrent` odeslat request, i když se čeká na nové spárování.
    private var _recheck as Lang.Boolean;

    //! ⭐ 1.28.0: zapsal tenhle cyklus razítko fáze (`GlucoBiteQueue.STAGE_KEY`)?
    //! Pak ho `_unstage` smaže — ⛔ jen tehdy, ať se nesahá do Storage zbytečně.
    private var _staged as Lang.Boolean;

    function initialize() {
        System.ServiceDelegate.initialize();
        _exited = false;
        _currentTried = false;
        _exitStatus = null;
        _gen = null;
        _recheck = false;
        _staged = false;
    }

    //! ⚠️ Reset příznaků na ZAČÁTKU každého probuzení, ne jen v `initialize()`.
    //! Kdyby systém instanci delegáta mezi cykly recykloval (dokumentace to
    //! nezakazuje), zůstalo by `_exited = true` a služba by se **už nikdy
    //! neukončila** — tedy přesně to, čemu se tahle pojistka snaží zabránit.
    function _beginCycle() as Void {
        _exited = false;
        _currentTried = false;
        _exitStatus = null;
        _gen = null;
        _recheck = false;
        _staged = false;
    }

    function onTemporalEvent() as Void {
        _beginCycle();
        var now = Time.now().value();
        Application.Storage.setValue("last_bg_run", now);

        // ⭐ MĚŘIDLA SPOTŘEBY (W33) — ⛔ nesmí nic shodit, proto vlastní catch.
        // Bez čísel je „zdá se mi, že se to vybíjí rychleji" nevyvratitelné
        // i nepotvrditelné. Detail u `GlucoBiteCurrent.K_RF_TX`.
        try { GlucoBiteCurrent.noteWake(); } catch (e) {}
        _sampleBattery(now);

        // ═══ ⭐⭐⭐ 1.20.1 — SBĚR JE PRVNÍ. ⛔ PŘED PÁROVACÍ BRÁNOU. ═══════════
        //
        // 🔴🔴 CO SE STALO 8. 9. 2026 (celé odpoledne hledání).
        // Hodinky přestaly posílat data. Diagnostika hlásila:
        //   `Sluzba 2 min` ✅ · `Odeslano 1 h` ⛔ · `Fronta 0` ⛔ ·
        //   `Sebrano nikdy` ⛔ · **žádná chyba** · server **17× 200 OK**.
        // ⇒ Cyklus se budil — ⛔ a přesto se nic nesbíralo.
        //
        // ⭐⭐ PROČ: `collect()` stál AŽ ZA touhle bránou:
        //     `if (pairing) { return; }`  ·  `if (pairBusy) { _exit(); }`
        // `GlucoBitePairing.isPairing()` je pravda při **pěti** různých
        // stavech (`hasPendingToken`, `isBusy`, `hasPendingCode`,
        // `needsPairing`, `liveCode`). ⛔ Stačí, aby JEDEN z nich uvízl —
        // třeba zapomenutý kód v App Settings nebo expirace kódu z budoucnosti
        // po restartu hodinek — a cyklus se od té chvíle otočil na patě
        // **při každém probuzení, navždy**.
        // ⛔⛔ A ⛔ ani jedna z devatenácti stránek to neuměla ukázat, protože
        // `last_bg_run` se zapisuje **nad** tou bránou. ⇒ `Sluzba` svítila
        // zeleně nad cyklem, který ⛔ nic neudělal.
        //
        // ⭐⭐⭐ OPRAVA: **sbírat se dá VŽDYCKY.** Čtení `SensorHistory` do
        // lokální fronty ⛔ nepotřebuje síť, ⛔ token ani ⛔ spárování.
        // ⇒ ⛔ Není JEDINÝ důvod, proč by ho měl blokovat stav párování.
        //
        // ⭐ Projekt tohle pravidlo UŽ ZNAL a použil ho o pár desítek řádků níž
        // u `awaitingRepair()`:
        //     *„VŠIMNI SI, KDE TA PODMÍNKA STOJÍ: AŽ ZA SBĚREM. Sběr dat
        //       a síťová autorizace jsou dvě různé věci a ⛔ jedna nesmí rušit
        //       druhou."*
        // ⛔ Jen se zapomnělo použít i na párování. Teď platí pro obojí.
        //
        // ⚠️ ⛔ NIC SE TÍM NEODESÍLÁ. Data jen doputují do fronty a počkají si
        // na cyklus, ve kterém je kam poslat — přesně jako při výpadku sítě.
        // ⇒ Fail-safe směr: vzorek ve frontě je vratný, ⛔ nesebraný je pryč.
        //
        // ═══ ⭐⭐⭐ 1.28.0 — NEJDŘÍV SE ZEPTEJ, JESTLI MINULÝ CYKLUS NEUMŘEL ═══
        // 🔴 29.–30. 9. 2026: po výpadku BLE padal tenhle cyklus KAŽDÝCH 300 s
        // na `Out Of Memory` v `GlucoBiteQueue._save` — a protože je sběr
        // PRVNÍ krok, umřelo s ním i `/current` (glance se obnovila jen při
        // pohledu). OOM nejde chytit; pozná se až DODATEČNĚ podle razítka
        // fáze, které po sobě mrtvý cyklus nechal. Rozbor u
        // `GlucoBiteQueue.STAGE_KEY`. ⇒ Zaseknutí max. 1–2 cykly, ⛔ ne navždy.
        // ⚠️ Po nápravě fronty se v TOMHLE cyklu nesbírá (`crash == 1`), ať
        // projde `/current` i dávka. Nesebrané se přečte příště (kurzor stojí).
        var crash = 0;
        try { crash = GlucoBiteQueue.crashCheck(now); } catch (e) {}
        _collectIntoQueue(now, crash);

        // ⭐ PÁROVÁNÍ MÁ PŘEDNOST PŘED VŠÍM (2026-08-26).
        //
        // Když na displeji svítí platný kód, doptej se TEĎ (`/pair-poll`) a v
        // tomhle cyklu už nic jiného nedělej — uživatel ho mohl opsat v appce
        // a widget pak zavřít. (Do 1.28.0 tu byla i stará cesta: kód z App
        // Settings → `/pair`; smazána v 1.28.1, viz `GlucoBitePairing`.)
        //
        // ⛔ ZÁMĚRNĚ „MÍSTO" DÁVKY, NE „VEDLE" NÍ. Venu Sq 2 umí při dvou
        // souběžných requestech odpojit BLE (známý problém z v1). Odložení
        // dávky o jeden pětiminutový cyklus nic nestojí — data zůstávají
        // ve frontě.
        //
        // ⚠️ `Background.exit()` se tu NEVOLÁ. Zavolá ho až callback párování;
        // kdyby se služba ukončila teď, odpověď by nikdy nedorazila.
        var pairing = false;
        var pairBusy = false;
        try {
            // ⚠️ Zámek platí NAPŘÍČ PROCESY (je ve Storage). Když párování
            // rozjel otevřený widget, tenhle cyklus musí uhnout — jinak by
            // vedle běžícího `/pair` odešla ještě dávka.
            pairBusy = GlucoBitePairing.isBusy();
            if (!pairBusy && GlucoBitePairing.shouldPair()) {
                pairing = GlucoBitePairing.tryPair(true);
                pairBusy = pairing;
            }
        } catch (e) {
            pairing = false;
            pairBusy = false;
        }
        // ⭐⭐ 1.20.1: KDYŽ CYKLUS UHNE, MUSÍ TO BÝT VIDĚT.
        // ⛔ Do 1.20.0 se tudy odcházelo **beze stopy** — a `Sluzba` na 5/19
        // přitom svítila zeleně, protože `last_bg_run` se zapisuje nad touhle
        // bránou. ⇒ Obrazovka tvrdila „služba běží" nad cyklem, který
        // ⛔ neudělal vůbec nic. ⭐ Sběr už proběhl výš, ⛔ ale odeslání ne.
        if (pairing) {
            // ⭐ 1.28.0: `_exit` tu nevolá NÁŠ kód (callback párování), takže
            // razítko fáze se musí smazat tady — jinak by příští cyklus hlásil
            // pád, který nebyl.
            _unstage();
            return;
        }
        if (pairBusy) {
            // Páruje někdo jiný. Nic se neztrácí — fronta zůstává a odejde
            // v příštím cyklu (za 5 min), zámek se sám pustí po 2 minutách.
            // ⛔ ANI `/current`: byl by to druhý souběžný request vedle
            // běžícího `/pair-*`, což na Venu Sq 2 odpojuje BLE.
            _exit(null);
            return;
        }

        var token = Application.Storage.getValue("jwt_token");
        if (token == null || (token instanceof Lang.String && token.equals(""))) {
            // ⛔ Bez tokenu se `/current` volat nedá (a nemá co ukazovat —
            // nespárovaný widget glykémii nezobrazuje vůbec).
            // ⭐ 1.28.0: ciferník dostane `--` (jednou) — ⛔ ne staré IOB.
            GlucoBiteComplication.unknown();
            _exit(null);
            return;
        }

        // ── Mutex (převzato z v1, chování beze změny) ──────────────────────
        // Bezpodmínečný reset, když je poslední úspěch starší než 4 min:
        // pokrývá případ, kdy onReceive proběhlo, ale příznak zůstal viset.
        var lastSuccess = Application.Storage.getValue("last_sync");
        if (lastSuccess != null && (now - lastSuccess) > 240) {
            Application.Storage.setValue("is_sending", false);
        }
        // Deadlock guard: pád před onReceive by jinak zablokoval odesílání navždy.
        //
        // ═══ 🟡 300 → 240 s (W30, 2026-08-28) — PROČ TO NENÍ KOSMETIKA ═══
        // Cyklus jede po **300 s**, takže `now - lastAttempt` vyjde typicky
        // 295–305 — tedy někdy TĚSNĚ POD prahem. Když se ztratil callback
        // (odpojené BLE uprostřed requestu), `is_sending` zůstalo viset,
        // guard nezabral a cyklus se o pár řádků níž ukončil `_exit(null)`.
        // ⛔ To znamená, že se **nestáhlo ani `/current`** — glykémie na glance
        // zestárla o dalších pět minut a vypadalo to jako výpadek CGM.
        // 240 s zaručí, že zaseknutý příznak uvolní VŽDY nejbližší cyklus.
        // ⚠️ Kratší práh nic neriskuje: `makeWebRequest` má vlastní timeout
        // hluboko pod minutou a shodná mez 240 s je o dva řádky výš u
        // `last_sync`.
        var lastAttempt = Application.Storage.getValue("last_send_attempt");
        if (lastAttempt != null && (now - lastAttempt) >= 240) {
            Application.Storage.setValue("is_sending", false);
        }
        var isSending = Application.Storage.getValue("is_sending");
        if (isSending != null && isSending == true) {
            // ⛔ ANI `/current`: příznak znamená, že někde ještě může viset
            // rozdělaný request na dávku. Druhý souběžný = riziko odpojení BLE.
            // Guardy výš ho po 4–5 minutách uvolní, takže se to samo srovná.
            _exit(null);
            return;
        }

        // ── 1+2: přečti nové vzorky a zařaď je ────────────────────────────
        // Sběr běží I KDYŽ se pak nepodaří odeslat — data se nesmí ztratit jen
        // proto, že zrovna není spojení. To je celý smysl fronty.
        // ═══ ⭐ 1.20.1: SBĚR SE PŘESUNUL NAHORU, ⛔ PŘED PÁROVACÍ BRÁNU ═══════
        //
        // ⛔⛔ A ZÁMĚRNĚ TU ⛔ NENÍ DRUHÉ VOLÁNÍ „pro jistotu".
        // Nejdřív tu jedno bylo — jako pojistka, kdyby někdo to horní odstranil.
        // ⛔ Jenže `_collectIntoQueue()` přepisuje `s_coll_n` (počet vzorků
        // z posledního sběru) a druhý běh by našel **nulu** (kurzor už je
        // posunutý) ⇒ řádek `Sebrano` na 5/19 by hlásil `bezvysledku (0)`
        // ⛔ i nad zdravým sběrem.
        // ⇒ ⭐⭐ Pojistka by rozbila přesně to měřidlo, kvůli kterému vznikla.
        //    **Měření se nesmí měřit dvakrát.**
        //
        // ⭐ Aktivity se sbírají uvnitř `_collectIntoQueue()` — i s vlastním
        // `try` a s brzdou `shouldScan` uvnitř `collect`.

        // ═══ ⛔⛔ ODMÍTNUTÝ TOKEN → ⛔ ŽÁDNÝ BĚŽNÝ POŽADAVEK (bod 5, 1.17.0) ══
        //
        // 🔴 Do 1.16.0 se po `401` nastavil `needs_pairing`, ⛔ **ale token
        // zůstal** — a tahle funkce o pár řádků níž poslala dávku znovu.
        // A za pět minut zase. Rozbor je v `GlucoBitePairing.awaitingRepair`.
        //
        // ⭐⭐ VŠIMNI SI, KDE TA PODMÍNKA STOJÍ: **AŽ ZA SBĚREM.** Sběr dat
        // a síťová autorizace jsou dvě různé věci a ⛔ jedna nesmí rušit
        // druhou. Vzorky i aktivity se přečtou a uloží do fronty jako vždycky;
        // ⭐ odejdou po novém spárování. ⛔ Přijít o tep jen proto, že neplatí
        // přihlášení, ⛔ nedává smysl.
        //
        // ⚠️ Jediná výjimka je řídké OVĚŘENÍ (jednou za 6 h) — a i to je
        // ⭐ drobný `GET /current`, ⛔ **nikdy odeslání dávky**. Proč vůbec
        // existuje, je u `GlucoBitePairing.RECHECK_AFTER_S`.
        if (GlucoBitePairing.awaitingRepair()) {
            var recheck = false;
            try {
                recheck = GlucoBitePairing.shouldRecheckToken(now);
            } catch (e) {
                recheck = false;
            }
            if (recheck) {
                try { GlucoBitePairing.noteTokenRecheck(now); } catch (e) {}
                _recheck = true;
                // ⛔ ZÁMĚRNĚ přes `_endCycle`, ⛔ ne `_fetchCurrent` napřímo:
                // jediný východ ze služby je `_exit()` a `_endCycle` je jediná
                // cesta k němu, která `/current` umí (viz hlavička souboru).
                _endCycle(null);
                return;
            }
            _exit(null);
            return;
        }

        // ── 3: dávka ──────────────────────────────────────────────────────
        //
        // ═══ ⭐⭐⭐ 1.25.0 — ROZPOČET PRO CELOU DÁVKU (nález #3, uzavřen) ═════
        //
        // 🪤 CO BYLO ŠPATNĚ: vzorky měly adaptivní limit (10–120, po `-102`
        // se půlí), aktivity **pevných 20 kusů**, na které `shrink()`
        // ⛔ nedosáhl. Když request přetekl kvůli aktivitám, půlení vzorků
        // ⛔ nepomohlo a stav se sám nespravil; fronta vzorků (strop 500, od 1.28.0 150)
        // pak začala zahazovat nejstarší (`q_dropped`), ⛔ nenávratně.
        //
        // ⭐ NOVĚ je `batch_limit` rozpočet CELÉHO requestu: aktivity se berou
        // PRVNÍ (jsou vzácné a nenahraditelné) v počtu `actBudget()` = nejvýš
        // půlka rozpočtu, a vzorky dostanou zbytek (`snapshot(actCount)`).
        // Půlení limitu tak zmenší OBA bloky. Rozbor u `GlucoBiteQueue.ACT_WEIGHT`.
        // ⛔ Kadence se NEMĚNÍ, počet requestů se NEMĚNÍ — jen obsah jednoho.
        //
        // ⭐ VENTIL z 1.19.0 ZŮSTÁVÁ jako poslední pojistka POD rozpočtem:
        // když neprojde ani dávka na podlaze (`batch_floor_hit` = 1 aktivita
        // + 4 vzorky), příčina prokazatelně není velikost a aktivity se odloží
        // celé (`Odlozeno` na 15/19). ⛔ Nemažou se, čekají ve frontě.
        //
        // ⚠️ POŘADÍ: aktivity PŘED vzorky — vzorky potřebují vědět, kolik
        // místa aktivity zabraly. Do 1.24.0 to bylo naopak a nezáleželo na tom.
        // ⭐ 1.28.0: fáze „odeslání" (snapshot, request, callback, `clearSent`).
        // Razítko smaže `_endCycle`/`_exit`; když visí, umřelo odeslání
        // a příští cyklus zmenší dávku (`GlucoBiteQueue.crashCheck`).
        // ⚠️ 1.28.1: `_staged = true` tu už není — nastavuje ho VŽDY
        // `_collectIntoQueue` (volá se bezpodmínečně výš, revize W128 R-2).
        Application.Storage.setValue(GlucoBiteQueue.STAGE_KEY, GlucoBiteQueue.STAGE_SEND);
        var acts = null;
        var actN = 0;
        if (GlucoBiteQueue.floorHit()) {
            try { GlucoBiteActivities.noteDeferredByFloor(); } catch (e) {}
        } else {
            acts = GlucoBiteActivities.snapshot(GlucoBiteQueue.actBudget());
            if (acts != null) {
                // ⚠️ Zúžení typu přes lokálku + `instanceof` — ověřený vzor
                // (viz `_canDefer`), ⛔ ne `acts["count"] as Lang.Number` napřímo.
                var ac = acts["count"];
                if (ac instanceof Lang.Number) { actN = ac as Lang.Number; }
            }
        }
        var batch = GlucoBiteQueue.snapshot(actN);
        // ⚠️ Dřív se tu končilo, když nebyly vzorky. Aktivita by tím uvízla ve
        // frontě do nejbližšího cyklu, ve kterém něco naměříme — a při vypnutém
        // měření tepu klidně navždy.
        if (batch == null && acts == null) {
            // 🔴 ⭐ NENÍ CO POSLAT ≠ NENÍ CO STÁHNOUT (oprava 2026-08-27).
            // Tohle je nejčastější tichý případ, kvůli kterému glykémie
            // stárla: fronta prázdná → cyklus dřív skončil, aniž by se
            // `/current` vůbec dotklo.
            //
            // 🔴 ⭐⭐ A TOHLE JE TA VĚTEV, VE KTERÉ CHYBA ZŮSTÁVALA VISET.
            // „Nebylo co poslat" = **obě fronty jsou prázdné** = všechno, co
            // se kdy zařadilo, server potvrdil (`clearSent` běží VÝHRADNĚ po
            // 200/201). Na cestě odesílání tedy nic nevázne — a to je STAV,
            // který se musí zapsat, i když neodešel jediný request.
            //
            // ⚠️ NENÍ to „umlčení chyby". Kdyby zrovna nebylo spojení, ukáže
            // to nezávisle **stahování**: `/current` jede o pár řádků níž
            // každý cyklus a `-104` si zapíše samo (`cg_err`, řádek
            // „Stahovani"). Odesílání a stahování jsou dvě cesty a mají mít
            // vlastní stav — jedna nesmí přebít druhou ani jedním směrem.
            _noteSendOk(now);
            _endCycle(null);
            return;
        }

        // ── ⭐⭐ SPOŘICÍ KADENCE (W33) ─────────────────────────────────────
        // Je co poslat, ale nespěchá to a před chvílí jsme posílali → ⛔ rádio
        // se v tomhle cyklu neotevře kvůli DÁVCE. `/current` jede dál (o řádek
        // níž přes `_endCycle`), takže se glykémie ⛔ nezdrží ani o vteřinu.
        // Rozbor a čtyři pojistky jsou u `SEND_MIN_GAP_S` a v `_canDefer`.
        if (_canDefer(now, batch, acts)) {
            try { GlucoBiteCurrent.noteSendSkipped(); } catch (e) {}
            // ⛔ ZÁMĚRNĚ SE NESAHÁ na `is_sending`, `last_send_attempt`,
            // `pending_count` ani na stav odesílání (`_noteSendOk`).
            // Nic se neodeslalo → není co tvrdit. Kdyby se tu zapsal úspěch,
            // umlčelo by to chybu, která možná pořád platí.
            _endCycle(null);
            return;
        }

        Application.Storage.setValue("last_send_attempt", now);
        Application.Storage.setValue("is_sending", true);
        Application.Storage.setValue("pending_count", batch == null ? 0 : batch["count"]);
        Application.Storage.setValue("pending_act_count", acts == null ? 0 : acts["count"]);

        // ── 4: odešli ─────────────────────────────────────────────────────
        // ⭐ 1.28.1: vždy `/batch` (fallback na `/data` smazán, viz hlavička).
        _sendBatch(token, batch, acts);
    }

    //! ⭐⭐ 1.20.1 — SBĚR VZORKŮ DO LOKÁLNÍ FRONTY.
    //!
    //! ⛔ NEPOTŘEBUJE síť, token ani spárování — proto se volá jako **první
    //! věc cyklu**, ⛔ ještě před párovací bránou. Rozbor je u toho volání.
    //!
    //! ⚠️ Vzorky a aktivity mají ZÁMĚRNĚ oddělený `try`: výjimka z
    //! `UserProfile` (chybějící oprávnění, nepodporovaný model) ⛔ nesmí
    //! shodit sběr metrik. Železné pravidlo zadání č. 3.
    //!
    //! ⛔ Nikdy nevyhazuje.
    //!
    //! ⭐ 1.28.0: `skip` z `GlucoBiteQueue.crashCheck` — 1 = nesbírat nic,
    //! 2 = nesbírat aktivity (minule umřel sken historie aktivit).
    //! Razítko fáze: `enqueue` zapíše `STAGE_LOAD` a pak velikost fronty,
    //! sken aktivit `STAGE_ACT`; smaže ho `_unstage` na konci cyklu.
    function _collectIntoQueue(now as Lang.Number, skip as Lang.Number) as Void {
        // ⚠️ REVIZE W128: `_staged` ⛔ PŘED `skip == 1`. Když náprava
        // (`recover`) vyhodí běžnou výjimku po zápisu `STAGE_FIX`, razítko by
        // jinak přežilo cyklus bez odeslání (bez tokenu, `pairBusy`, …) a příští
        // cyklus by hlásil falešný pád a smazal celou frontu.
        _staged = true;
        if (skip == 1) { return; }
        try {
            var collected = GlucoBiteSamples.collect(now, FIRST_RUN_WINDOW_S);
            GlucoBiteQueue.enqueue(collected);
        } catch (e) {
            // Sběr nesmí zabránit odeslání toho, co už ve frontě je.
        }
        if (skip == 2) { return; }

        // 📌 Běží NEZÁVISLE na `onActivityCompleted` — pozitivní detekce:
        // neptáme se „selhala událost?", ptáme se „je v historii něco, co
        // ještě nemám?". Viz `GlucoBiteActivities`.
        // ⚠️ `collect` si sám hlídá brzdu (`shouldScan`) — ⛔ neobalovat
        // vlastní podmínkou, brzda patří na jedno místo, uvnitř `collect`.
        // ⭐ 1.28.0: razítko `STAGE_ACT` si zapisuje `GlucoBiteActivities.collect`
        // SAMO, jen když opravdu skenuje (à 30 min) — ⛔ ne každý cyklus.
        try {
            GlucoBiteActivities.collect(now);
        } catch (e) {}
    }

    //! ⭐ 1.28.0: cyklus prošel rizikovými fázemi ⇒ smaž razítko.
    //! Volá se ze `_endCycle` a `_exit` (oba konce cyklu) a z párovací brány.
    function _unstage() as Void {
        if (!_staged) { return; }
        _staged = false;
        try { Application.Storage.deleteValue(GlucoBiteQueue.STAGE_KEY); } catch (e) {}
    }

    //! ⭐ Aktivita na hodinkách skončila (API 3.0.10).
    //!
    //! ⚠️ Událost předává **výhradně** `{ :sport, :subSport }` — žádný čas,
    //! žádné trvání. Sama o sobě je k ničemu; smysl má až ve spojení s historií
    //! (`UserProfile.getUserActivityHistory`), která naopak nemá `subSport`.
    //! Viz `GlucoBiteActivities`.
    //!
    //! ⛔ TADY SE NESMÍ SÍŤOVAT. Je to zvláštní probuzení mimo pětiminutový
    //! cyklus; odeslání by se tlouklo s běžící dávkou a Venu Sq 2 umí při dvou
    //! souběžných requestech odpojit BLE. Jen se zapíše do Storage a skončí —
    //! odešle se to v nejbližším řádném cyklu.
    //! ⚠️ PARAMETR BEZ TYPOVÉ ANOTACE (oprava 2026-08-26).
    //! `Lang.Dictionary or Null` překladač odmítl:
    //!   „Cannot override parameter 1 of 'ServiceDelegate.onActivityCompleted'"
    //! Základní třída ho deklaruje jinak a přesné vypsání je křehké napříč
    //! verzemi SDK. Obsah si stejně ověřuje `GlucoBiteActivities.noteCompleted`,
    //! takže typová anotace tu nic nehlídá — jen brání překladu.
    function onActivityCompleted(activity) as Void {
        // ⚠️ Vlastní probuzení = vlastní „právě jednou". `_beginCycle` tu je
        // proto, aby se příznaky nepřenesly z předchozího cyklu, kdyby systém
        // instanci delegáta recykloval.
        _beginCycle();
        try {
            GlucoBiteActivities.noteCompleted(activity);
        } catch (e) {}
        // ⛔ ŽÁDNÉ `/current`: tohle je zvláštní probuzení mimo pětiminutový
        // cyklus a síťování odsud je zakázané (viz komentář nahoře).
        _exit(null);
    }

    // ⭐ 1.28.1: `_batchSupported` (24h paměť „server `/batch` neumí") smazáno.

    // ═══════════════════════════════════════════════════════════════════════
    //  ⭐⭐ W33 — SMÍ SE DÁVKA V TOMHLE CYKLU ODLOŽIT?
    // ═══════════════════════════════════════════════════════════════════════

    //! `true` = ⛔ rádio se kvůli dávce neotevře; vzorky počkají ve frontě
    //! na příští cyklus (5 minut).
    //!
    //! ⛔⛔ VŠECHNY NÁVRATY JSOU FAIL-SAFE SMĚREM K ODESLÁNÍ. Cokoli, čemu
    //! nerozumíme (chybějící klíč, výjimka, přehozené hodiny), znamená
    //! „pošli" — úspora ⛔ NIKDY nesmí vyhrát nad daty. Proto je i `catch`
    //! na konci `return false`.
    //!
    //! ČTYŘI DŮVODY, PROČ NEODKLÁDAT — a proč zrovna tyhle:
    //!  ② **Čeká aktivita.** Vzorek tepu se za pět minut naměří nový, včerejší
    //!     běh už ne. Aktivity jsou vzácné (jednotky týdně), takže je tahle
    //!     výjimka ⛔ prakticky zadarmo.
    //!  ③ **Je k dispozici plná dávka** → jsme pozadu (doháněcí vlna po
    //!     výpadku). Šetřit teď by znamenalo nechat frontu růst ke stropu 500,
    //!     kde se začne zahazovat (`q_dropped`).
    //!  ① **Poslali jsme dávno.** Bez tohohle by se odkládalo pořád dokola.
    //!  ④ **Odesílání zrovna NEFUNGUJE** (poslední chyba je novější než
    //!     poslední úspěch). ⛔ Zdvojnásobit v takové chvíli interval by
    //!     zdvojnásobilo i dobu, než se spojení obnoví — a přesně tenhle stav
    //!     uživatel vidí na stránce „Chyby".
    //!  ⑤ ⭐⭐ **Dávka vozí glykémii s sebou** (W35). Server přikládá klíč
    //!     `current`, takže odeslání vzorků nestojí ⛔ ani jedno rádiové okno
    //!     navíc — okno se otevře tak jako tak, jen se do něj vejde obojí.
    //!     Odkládat tedy nemá co ušetřit; ⛔ jen by to vzorky zdrželo o 5 minut
    //!     a zdvojnásobilo velikost dávky. ⭐ Změřeno na zařízení (W35),
    //!     rozbor u `PIGGYBACK_TRUST_S`.
    function _canDefer(now as Lang.Number, batch as Lang.Dictionary or Null,
            acts as Lang.Dictionary or Null) as Lang.Boolean {
        try {
            // ② aktivita čeká → ⛔ neodkládat
            if (acts != null) { return false; }
            // Není co odložit (sem se ale normálně nedostaneme).
            if (batch == null) { return false; }

            // ⑤ ⭐⭐ SERVER PŘIKLÁDÁ GLYKÉMII K DÁVCE (W35) → ⛔ NEODKLÁDAT.
            // Rádiové okno se v tomhle cyklu otevře tak jako tak (glykémie se
            // musí stáhnout vždycky). Když ji přinese dávka, je odeslání
            // vzorků ⭐ ZADARMO — odložit ho by ušetřilo přesně nic a data by
            // dorazila o pět minut později. Celý rozbor je u `PIGGYBACK_TRUST_S`.
            //
            // ⚠️ Pozitivní detekce: ptáme se „přinesla poslední dávka
            // glykémii?", ⛔ ne „je zapnutá optimalizace?". Když server přestane
            // klíč `current` posílat, razítko zestárne a kadence se sama vrátí
            // k W33 — bez zásahu a bez toho, aby si toho někdo musel všimnout.
            var attAt = null;
            try { attAt = GlucoBiteCurrent.lastAttachedAt(); } catch (e) {}
            if (attAt instanceof Lang.Number) {
                // ⚠️ Lokální NE-NULL kopie s castem — ověřená past typového
                // kontroleru SDK (viz ④ níž).
                var attN = attAt as Lang.Number;
                if (now >= attN && (now - attN) <= PIGGYBACK_TRUST_S) {
                    return false;
                }
            }

            // ③ plná dávka = jsme pozadu
            var cnt = batch["count"];
            if (!(cnt instanceof Lang.Number)) { return false; }
            var limit = GlucoBiteQueue.batchLimit();
            if ((cnt as Lang.Number) >= limit) { return false; }

            // ① rozestup od posledního POKUSU
            var lastAttempt = Application.Storage.getValue("last_send_attempt");
            if (!(lastAttempt instanceof Lang.Number)) { return false; }
            var la = lastAttempt as Lang.Number;
            if (now < la) { return false; }            // přehozené hodiny
            if ((now - la) >= SEND_MIN_GAP_S) { return false; }

            // ④ je cesta odesílání prokazatelně v pořádku?
            // ⚠️ Stejná dvojice razítek, ze které čte diagnostika
            // (`last_send_ok` vs. `last_error_at`) — ⛔ jedno místo pravdy,
            // ať se „funguje to?" nezačne odpovídat dvěma způsoby.
            var okAt = Application.Storage.getValue("last_send_ok");
            if (!(okAt instanceof Lang.Number)) { return false; }
            // ⚠️ Lokální NE-NULL kopie s castem — typový kontrolor SDK si
            // hodnotu po brzkém návratu ⛔ nemusí zúžit (ověřená past).
            var okN = okAt as Lang.Number;
            var errAt = Application.Storage.getValue("last_error_at");
            if (errAt instanceof Lang.Number) {
                var errN = errAt as Lang.Number;
                if (errN > okN) { return false; }
            }
            return true;
        } catch (e) {
            return false;
        }
    }

    //! ⭐ Odečti stav baterie pro stránku „Baterie" (W33).
    //!
    //! ⛔ Nic z toho neovlivňuje chování widgetu — je to VÝHRADNĚ měřidlo,
    //! aby šlo porovnat spotřebu před opravou a po ní. Proto taky celé
    //! v try/catch a bez jediného návratu, na kterém by něco viselo.
    //!
    //! ⚠️ `System.getSystemStats().battery` je Float v procentech.
    //! Ukládá se jako celé číslo — desetiny by v porovnání „kolik za den"
    //! jen předstíraly přesnost, kterou ta hodnota nemá.
    function _sampleBattery(now as Lang.Number) as Void {
        try {
            var stats = System.getSystemStats();
            if (stats == null) { return; }
            if (!(stats has :battery)) { return; }
            var raw = stats.battery;
            var pct = null;
            if (raw instanceof Lang.Float) {
                pct = (raw as Lang.Float).toNumber();
            } else if (raw instanceof Lang.Number) {
                pct = raw as Lang.Number;
            } else if (raw instanceof Lang.Double) {
                pct = (raw as Lang.Double).toNumber();
            }
            if (pct == null) { return; }
            GlucoBiteCurrent.noteBattery(pct as Lang.Number, now);
        } catch (e) {}
    }

    function _sendBatch(token as Lang.String, batch as Lang.Dictionary or Null,
            acts as Lang.Dictionary or Null) as Void {
        var body = {
            "device_id" => _deviceId(),
            // ═══ ⭐⭐ WIDGET HLÁSÍ SVOJI VERZI (bod H, 1.17.0, 2026-09-07) ═══
            //
            // 🔴 PROČ. Verzi widgetu ⛔ **nešlo zjistit na dálku** — jediné
            // místo byla stránka 16/19 na zápěstí. Widget je přitom jediná ze
            // čtyř součástí projektu, u které se to takhle mělo. Dohled proto
            // u „⌚ Garmin widget" psal vždycky „❔ nevíme".
            //
            // ⭐ PROČ ZROVNA `/batch`: je to jediný request, který hodinky
            // posílají KAŽDÝ cyklus a který už dnes nese `device_id`.
            // ⛔ `/current` je GET — verze by musela jít query parametrem
            // (a tím do access logu nginxu) nebo hlavičkou.
            // 📌 Návrh i důkaz kompatibility:
            // `docs/prirucka/40-VERZE-A-KOMPATIBILITA.md`, kapitola 7.
            //
            // ⭐⭐ TOHLE JDE NASADIT DŘÍV NEŽ SERVEROVÁ ČÁST — a je to záměr.
            // `BatchRequest` je Pydantic v2 **bez** `extra="forbid"`, takže
            // výchozí chování je `extra='ignore'`: ⭐ **starý backend pole tiše
            // zahodí a dávka projde normálně** (ověřeno v
            // `backend/routers/garmin_ciq.py`). ⇒ ⛔ hodinky se ⛔ nemusí
            // přehrávat dvakrát: nejdřív widget, migrace 0080 a dohled potom.
            //
            // ⚠️ Cena je ~25 bajtů na cyklus v dávce, která nese desítky
            // vzorků. V šumu — ⛔ ale ⛔ nepřidávat sem další „drobnosti",
            // BLE okno je nejdražší věc, kterou hodinky dělají.
            // ⚠️ Konstanta je v `GlucoBiteCurrent`, ⛔ ne v `GlucoBiteDiagView`:
            // ten je NEANOTOVANÝ a background service ho ⛔ nevidí.
            "widget_version" => GlucoBiteCurrent.WIDGET_VERSION,
            "metrics" => batch == null ? {} : batch["metrics"]
        };
        // Prázdný blok se ZÁMĚRNĚ nepřikládá — přes BLE (400–800 B/s) se platí
        // za každý bajt a server chybějící klíč čte jako „nic nového".
        if (acts != null) {
            body["activities"] = acts["activities"];
        }
        try {
            // ⭐ Generace se zachytí TĚSNĚ PŘED requestem (bod 8 rozboru).
            _gen = GlucoBiteCurrent.generation();
            // ⭐ Měřidlo — PŘED requestem, ať se počítá i ten, na který
            // nepřijde odpověď. Rádio se probudilo tak jako tak.
            try { GlucoBiteCurrent.noteRadio(true); } catch (e) {}
            Communications.makeWebRequest(
                GlucoBitePairing.URL_API + "/batch",
                body,
                {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    :headers => {
                        "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                        "Authorization" => "Bearer " + token
                    },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onBatchReceive)
            );
        } catch (ex) {
            // Request vůbec neodešel → žádný běží → `/current` je bezpečné.
            Application.Storage.setValue("is_sending", false);
            _endCycle(null);
        }
    }

    // ⭐ 1.28.1: `_sendLegacy` (záložní POST `/data`, jen poslední hodnota
    // čtyř metrik) smazáno — `/batch` je na serveru od 26. 8. 2026.

    //! ── 5: potvrzení dávky ────────────────────────────────────────────────
    function onBatchReceive(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        Application.Storage.setValue("is_sending", false);

        // ⛔⛔ ODPOVĚĎ Z JINÉHO SPÁROVÁNÍ (bod 8 rozboru, 1.17.0).
        // ⚠️ Tady jde o víc než o cache: úspěšná větev níž ⛔ **maže frontu
        // a posouvá serverové kurzory**. `GlucoBitePairing._activate` přitom
        // frontu i kurzory nového účtu právě vynuloval — potvrzení dávky
        // PŘEDCHOZÍHO účtu by je posunulo dopředu a nový účet by o ta data
        // ⛔ nenávratně přišel.
        // ⭐ `is_sending` se pouští VŽDY (řádek výš), jinak by zůstalo viset.
        if (!GlucoBiteCurrent.genOk(_gen)) {
            _exit(null);
            return;
        }

        if (responseCode == 200 || responseCode == 201) {
            // TEPRVE TEĎ smíme frontu i SERVEROVÝ kurzor posunout.
            // (Lokální kurzor je posunutý už od `enqueue` — viz `GlucoBiteCursors`.)
            var count = Application.Storage.getValue("pending_count");
            if (count instanceof Lang.Number) {
                GlucoBiteQueue.clearSent(count);
            }

            // ⭐ Dávka téhle velikosti PROŠLA → příště smíme zkusit o kousek
            // větší. Skutečný limit velikosti requestu Garmin nedokumentuje
            // a liší se podle modelu, takže se hledá takhle, opatrně zdola.
            try { GlucoBiteQueue.grow(); } catch (e) {}

            // Aktivity mají vlastní frontu i vlastní kurzor (viz
            // `GlucoBiteActivities` — odůvodnění, proč nejsou ve frontě vzorků).
            var actCount = Application.Storage.getValue("pending_act_count");
            if (actCount instanceof Lang.Number) {
                GlucoBiteActivities.clearSent(actCount);
            }
            Application.Storage.setValue("pending_act_count", 0);

            // ═══ ⭐⭐ 1.19.0 — HTTP 200 ⛔ NENÍ POTVRZENÍ KAŽDÉ POLOŽKY ═══════
            //
            // 🪤 CO TU BYLO ŠPATNĚ (nález #7 rozboru):
            // Server v odpovědi na `/batch` posílá `rejected` — rozpad
            // odmítnutých vzorků podle důvodu (`backend/routers/garmin_ciq.py`).
            // Widget ho ⛔ **vůbec nečetl** a při 200 smazal z fronty
            // **všechno**, včetně toho, co server nepřijal.
            //
            // ⛔⛔ A stránka 7/19 „Ztraty" na to tvrdila:
            //     „Zadny vzorek se od instalace neztratil."
            // ⇒ Věta, která ⛔ **nemusela být pravda** — a nikdo neměl jak to
            // zjistit. To je přesně ta „falešná zelená", kterou má tenhle
            // projekt zakázanou.
            //
            // ⭐ Nově se odmítnuté SEČTOU do `s_rejected` a jsou vidět.
            // ⛔ Nic se kvůli tomu neposílá znovu: server ty položky odmítl
            // z důvodu, který se opakováním nezmění (špatný tvar, mimo okno).
            // ⭐ Cílem je VĚDĚT o tom, ⛔ ne to skrýt ani zacyklit.
            if (data instanceof Lang.Dictionary && data.hasKey("rejected")) {
                try {
                    var rej = data["rejected"];
                    if (rej instanceof Lang.Dictionary) {
                        var sum = 0;
                        var keys = rej.keys();
                        for (var i = 0; i < keys.size(); i += 1) {
                            var v = rej[keys[i]];
                            if (v instanceof Lang.Number) { sum += v; }
                        }
                        if (sum > 0) {
                            var had = Application.Storage.getValue("s_rejected");
                            Application.Storage.setValue("s_rejected",
                                (had instanceof Lang.Number) ? had + sum : sum);
                        }
                    }
                } catch (e) {}
            }
            if (data instanceof Lang.Dictionary && data.hasKey("cursor")) {
                GlucoBiteCursors.applyServerCursor(data["cursor"]);
                GlucoBiteActivities.applyServerCursor(data["cursor"]);
            }
            var okNow = Time.now().value();
            Application.Storage.setValue("last_sync", okNow);

            // ═══ ⭐⭐⭐ W33: GLYKÉMIE PŘILOŽENÁ K ODPOVĚDI NA DÁVKU ══════════
            //
            // ⭐ TOHLE JE TA JEDINÁ ZMĚNA, KTERÁ UMÍ POČET RÁDIOVÝCH OKEN
            // OPRAVDU **PŮLIT** (576 → 288 denně): když server přiloží obsah
            // `/current` rovnou do odpovědi na `/batch`, druhý request v tomhle
            // cyklu ⛔ vůbec nemusí vzniknout. Rádio je nejdražší věc, kterou
            // hodinky dělají, a tohle je jedno probuzení místo dvou.
            //
            // ⚠️ **SERVER TO ZATÍM NEPOSÍLÁ.** Dokud klíč `current` v odpovědi
            // není, tahle větev se ⛔ nikdy nespustí a chování je přesně jako
            // v 1.9.1 — proto se to smí nasadit dřív než serverová část.
            // ⭐ Serverovi stačí do odpovědi `/batch` přidat pod klíčem
            // `current` PŘESNĚ TO, co vrací `GET /garmin-ciq/current`
            // (stejný tvar, stejná pole, včetně `stats` a `series`).
            //
            // ⛔ ŽÁDNÝ ZVLÁŠTNÍ ROZBOR ODPOVĚDI. Používá se tatáž
            // `GlucoBiteCurrent.store()` jako u opravdového `/current` —
            // jedno místo pravdy, ať se přiložená a stažená hodnota ⛔ nemůžou
            // rozejít. Kdyby server poslal nesmysl, `store()` si typy hlídá sám.
            //
            // ⚠️ `_currentTried` se nastaví AŽ po úspěšném uložení. Kdyby klíč
            // chyběl nebo měl jiný typ, cyklus dotáhne `/current` normálně —
            // ⛔ glykémie se kvůli optimalizaci nesmí ztratit ani jednou.
            if (data instanceof Lang.Dictionary && data.hasKey("current")) {
                var cur = data["current"];
                if (cur instanceof Lang.Dictionary) {
                    try {
                        GlucoBiteCurrent.store(_gen, 200, cur, okNow);
                        // ⭐ 1.28.0: complication „GB IOB" — ⛔ jen když se
                        // uložení povedlo (rozhoduje `publish` sám podle `cg_at`).
                        GlucoBiteComplication.publish(okNow);
                        // ⭐⭐ 1.20.0: razítko, na které POPŘEDÍ NESAHÁ.
                        // ⛔ `cg_at` uvnitř `store()` přepisuje i otevřený
                        // widget, takže z něj ⛔ nejde poznat, jestli
                        // stahování funguje BEZ uživatele. Tohle jde.
                        // ⭐ Přiložená glykémie je od W34 hlavní cesta (99 %),
                        // takže tenhle řádek je pro měření ten podstatný.
                        try {
                            GlucoBiteCurrent.noteBackgroundFetch(okNow);
                        } catch (e2) {}
                        _currentTried = true;
                        // ⭐⭐ W35: DOKLAD, že přiložená glykémie funguje.
                        // Má dvě role a obě jsou důležité:
                        //   1. stránka 12/12 ukáže `Prilozeno` = kolik
                        //      rádiových oken se tím ušetřilo,
                        //   2. ⛔ `_canDefer` podle razítka VYPNE odkládání
                        //      dávky — když glykémii přiveze dávka, nemá odklad
                        //      co ušetřit (rozbor u `PIGGYBACK_TRUST_S`).
                        // ⚠️ AŽ ZA `store()`: dokladem je uložená hodnota na
                        // hodinkách, ⛔ ne to, že server něco poslal.
                        try {
                            GlucoBiteCurrent.noteCurrentAttached(okNow);
                        } catch (e2) {}
                    } catch (e) {}
                }
            }
            // ⭐ Cesta odesílání prokazatelně funguje → případná starší chyba
            // je od téhle chvíle historie. ⛔ `last_error` se ZÁMĚRNĚ nemaže —
            // razítka rozhodnou samy (viz hlavička souboru).
            _noteSendOk(okNow);

            // ⭐ Stažení glykémie a IOB pro GLANCE dělá společný konec cyklu
            // (`_endCycle` → `_fetchCurrent`). ⚠️ Od 27. 8. 2026 to už NENÍ
            // odměna za úspěšnou dávku — jede to i po neúspěchu a i tehdy,
            // když nebylo co poslat. Viz hlavička souboru.
            //
            // ⛔ A PROČ SE TU NEPOSÍLÁ ROVNOU DALŠÍ DÁVKA, i když ve frontě
            // pořád něco zbylo (2026-08-27):
            //   1. Je to VĚDOMÉ ROZHODNUTÍ, ne opomenutí. Background proces má
            //      omezený čas na probuzení a druhý souběžný/navazující request
            //      je přesně to, co na Venu Sq 2 odpojuje BLE — tedy bychom
            //      dorovnáváním fronty rozbili i to, co funguje.
            //   2. Nic se neztrácí: zbytek leží ve frontě a odejde za 5 minut.
            //
            // 📌 JAK DLOUHO TO TEDY TRVÁ (ať to nevypadá zaseknutě):
            //   fronta 194 vzorků, dávka 40, cyklus 5 min
            //     → 194 / 40 = 5 dávek = **~25 minut** (hrubý odhad)
            //   s růstem dávky (40 → 48 → 56 → 64) odejde 208 vzorků za
            //     4 cykly = ~20 minut
            //   ⚠️ ale mezitím přibývají nové vzorky (~15 za cyklus), takže
            //     čistý úbytek je ~25 za cyklus → reálně **~40 minut**.
            //   Když se to za hodinu nevyprázdní, NENÍ to pomalost dávky —
            //   hledej `batch_floor_hit` a `q_dropped`.
            _endCycle({"status" => "ok"});
            return;
        }

        // ⭐ 1.28.1: ⛔ ŽÁDNÁ zvláštní větev pro 404 (dřív přepnutí na `/data`).
        // 404 jde do `_handleError` jako každá jiná chyba dávky: `last_error`
        // + razítko (8/19), ⛔ fronta ZŮSTÁVÁ (maže ji jen 200/201 výš),
        // ⛔ dávka se nezmenšuje (jen −102) a `/current` se stáhne dál
        // (`_endCycle`). Nic se neztratí — odejde, až `/batch` zase odpoví.
        _handleError(responseCode);
    }

    // ⭐ 1.28.1: `onLegacyReceive` (odpověď `/data`) smazáno spolu s `_sendLegacy`.

    // ═══════════════════════════════════════════════════════════════════════
    //  🔴 SPOLEČNÝ KONEC CYKLU — `/current` a právě jeden `Background.exit()`
    // ═══════════════════════════════════════════════════════════════════════

    //! Ukonči cyklus — ale nejdřív si stáhni čerstvou glykémii.
    //!
    //! ⭐ TOHLE JE **JEDINÝ** ZPŮSOB, JAK MÁ CYKLUS SKONČIT, když máme token
    //! a nepáruje se. Volá se ze VŠECH konců odesílání (úspěch, chyba, prázdná
    //! fronta, stará cesta) — právě proto, aby „ukázat glykémii" nebylo
    //! rukojmím „nahrát vzorky". Detail v hlavičce souboru.
    //!
    //! ⚠️ SÉRIOVĚ: volá se výhradně z callbacku dokončeného requestu (nebo
    //! z místa, kde žádný nezačal). Žádné dva requesty vedle sebe.
    //!
    //! `status` se doručí do `onBackgroundData`; nese se v `_exitStatus`,
    //! protože mezi tímhle rozhodnutím a skutečným `exit()` je asynchronní
    //! request.
    function _endCycle(status as Lang.Dictionary or Null) as Void {
        _unstage();
        if (_exited) { return; }
        _exitStatus = status;
        // ⚠️ Druhý pokus o `/current` v jednom cyklu by byl request navíc —
        // tohle je pojistka pro případ, že by `_endCycle` zavolaly dvě cesty.
        if (_currentTried) {
            _exit(status);
            return;
        }
        _currentTried = true;
        _fetchCurrent();
    }

    //! Ukonči cyklus BEZ stahování glykémie. ⛔ Jen pro stavy, kde `/current`
    //! nedává smysl nebo je nebezpečné (párování, chybějící token, 401,
    //! `is_sending`) — vyjmenované v hlavičce souboru.
    //!
    //! ⛔⛔ **JEDINÉ MÍSTO V SOUBORU, KTERÉ SMÍ VOLAT `Background.exit()`.**
    //! Druhé volání za jedno probuzení Garmin trestá ukončením služby, takže
    //! se to nesmí nechat na tom, jestli si to někdo v hlavě uhlídá.
    function _exit(status as Lang.Dictionary or Null) as Void {
        _unstage();
        if (_exited) { return; }
        _exited = true;
        try {
            Background.exit(status);
        } catch (e) {
            // Nemá se stát; pojistka proti tomu, aby výjimka odsud shodila
            // callback, ve kterém zrovna jsme.
        }
    }

    //! Stáhne aktuální glykémii + IOB pro glance a hlavní obrazovku.
    //!
    //! PROČ TO DĚLÁ BACKGROUND: kdyby data tahal jen otevřený widget, karta
    //! v seznamu glancí by ukazovala hodnotu od posledního otevření — což je
    //! přesně naopak, než jak se glance používá.
    //!
    //! ⚠️ W31 (2026-08-28): glance si od téhle verze umí stáhnout data
    //! i sama (`GlucoBiteGlanceNet`) — ⭐ Garmin to výslovně povoluje, dřívější
    //! věta „glance ⛔ NESMÍ na síť" tady byla naše opatrnost, ne pravidlo
    //! platformy. ⛔ Background cyklus to ale **nenahrazuje ani neruší**:
    //! glance stahuje jen tehdy, když se na ni někdo dívá, a jen jednou za
    //! `MIN_GAP_S`. Když widget nikdo neotevře, je tenhle cyklus pořád jediný,
    //! co drží data čerstvá. ⛔ Nerušit.
    //!
    //! ⚠️ NIKDY SOUBĚŽNĚ S JINÝM REQUESTEM. Venu Sq 2 umí při dvou paralelních
    //! requestech odpojit BLE (známý problém z v1). Proto se volá výhradně
    //! z `_endCycle`, tedy až je předchozí request dokončený.
    //!
    //! ⛔ Selhání tady NESMÍ zneplatnit úspěšně odeslanou dávku — ta už je
    //! potvrzená a fronta vyčištěná. Proto se při chybě jen ukončí cyklus.
    function _fetchCurrent() as Void {
        // ⛔ Mezitím se mohlo rozjet párování (otevřený widget, jiný proces).
        // Zámek platí NAPŘÍČ PROCESY — a dva souběžné requesty jsou přesně to,
        // čemu se tu celou dobu vyhýbáme.
        var pairBusy = false;
        try { pairBusy = GlucoBitePairing.isBusy(); } catch (e) {}
        if (pairBusy) {
            _exit(_exitStatus);
            return;
        }

        var token = Application.Storage.getValue("jwt_token");
        if (!(token instanceof Lang.String) || token.equals("")) {
            _exit(_exitStatus);
            return;
        }

        // ⛔⛔ ODMÍTNUTÝ TOKEN (bod 5 rozboru, 1.17.0). Server právě řekl, že
        // token neplatí — `/current` by dostalo přesně totéž, jen o jedno
        // rádiové okno dráž. ⭐ Jedinou výjimkou je řídké OVĚŘENÍ (`_recheck`),
        // které si `onTemporalEvent` odsouhlasilo přes
        // `GlucoBitePairing.shouldRecheckToken` — rozbor je tam.
        // ⚠️ Ptát se tady ZNOVU (a ne se spolehnout na kontrolu v
        // `onTemporalEvent`) je záměr: `_endCycle` sem vede z osmi míst
        // a `needs_pairing` mohl mezitím nastavit jiný proces nebo 401 z dávky.
        var rejected = false;
        try { rejected = GlucoBitePairing.awaitingRepair(); } catch (e) {}
        if (rejected && !_recheck) {
            _exit(_exitStatus);
            return;
        }

        try {
            // ⭐ Generace se zachytí TĚSNĚ PŘED requestem (bod 8 rozboru).
            _gen = GlucoBiteCurrent.generation();
            try { GlucoBiteCurrent.noteRadio(false); } catch (e) {}
            Communications.makeWebRequest(
                GlucoBitePairing.URL_API + "/current",
                {},
                {
                    :method => Communications.HTTP_REQUEST_METHOD_GET,
                    :headers => { "Authorization" => "Bearer " + token },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onCurrentReceive)
            );
        } catch (ex) {
            _exit(_exitStatus);
        }
    }

    //! Ulož aktuální hodnoty pro zobrazení.
    //!
    //! Veškerou logiku (200 / 204 / 401 / chyby BLE) řeší `GlucoBiteCurrent.store`
    //! — jedno místo pravdy sdílené s cestou z popředí (`GlucoBiteFetcher`),
    //! ať se glance a otevřený widget nemůžou rozejít.
    //! `now` se předává, aby šlo stáří dopočítat při každém vykreslení.
    function onCurrentReceive(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        var ted = Time.now().value();
        try {
            GlucoBiteCurrent.store(_gen, responseCode, data, ted);
        } catch (e) {}
        // ⭐⭐ 1.20.0: razítko pozadí — ⛔ JEN při úspěchu.
        // ⚠️ `200` i `204`: obojí znamená „server odpověděl a stahování
        // funguje". ⛔ 204 (zatím žádná hodnota) ⛔ NENÍ porucha spojení,
        // a kdyby razítko nezapsalo, vypadalo by to jako mrtvé pozadí.
        if (responseCode == 200 || responseCode == 204) {
            try { GlucoBiteCurrent.noteBackgroundFetch(ted); } catch (e) {}
            // ⭐ 1.28.0: complication „GB IOB" (⛔ z popředí volat NESMÍ —
            // proto tady, ⛔ ne ve sdíleném `GlucoBiteCurrent.store`).
            GlucoBiteComplication.publish(ted);
        }
        // ⚠️ Výsledek dávky se tímhle NEPŘEPISUJE — `_exitStatus` je to, co
        // rozhodla cesta odesílání. Chyba `/current` se hlásí zvlášť
        // (`cg_err`, řádek „Stahovani" v diagnostice).
        _exit(_exitStatus);
    }

    function _handleError(responseCode as Lang.Number) as Void {
        _noteSendErr(responseCode, Time.now().value());

        // ⭐ ADAPTIVNÍ DÁVKA — zmenšuj JEN u chyby, která opravdu znamená
        // „request je moc velký". Záporné kódy jsou z Connect IQ, ne z HTTP:
        //   −102 `BLE_REQUEST_TOO_LARGE` — přesně tenhle případ (Venu Sq 2
        //        takhle odmítala ~12 kB dávku a NEODEŠLO NIC, ani ta část,
        //        která by se vešla). ⭐ Jediný kód, po kterém se půlí.
        //
        // ═══ ⭐⭐ 1.25.0 — `−101` UŽ NEPŮLÍ (nález #4, uzavřen) ═══════════════
        //   −101 `BLE_QUEUE_FULL` = fronta požadavků na telefonu je plná a
        //        ⛔ **nepřijme další request** (definice kódu v dokumentaci
        //        Garminu, ⛔ ne odhad). S velikostí těla to nemá nic
        //        společného. Do 1.24.0 se po něm půlilo — 🪤 tři `−101` za
        //        sebou (zaseknutý request, telefon v zátěži) srazily dávku
        //        40 → 20 → 10 na podlahu, `batch_floor_hit` odložil aktivity
        //        a 6/19 hlásilo „Mensi davka uz nepomaha" — všechno kvůli
        //        chybě, která velikost nikdy neměřila. ⭐ Správná reakce je
        //        POČKAT: data leží ve frontě, příští cyklus (5 min) to zkusí
        //        znovu — a ⛔ ani `/current` se nezkouší, viz níž.
        //        ⚠️ Co se tím NEROZHODUJE: jestli by MENŠÍ dávka přes plnou
        //        frontu prošla dřív. Ze zdrojáku to nejde zjistit; jisté je
        //        jen to, že půlení bylo špatná odpověď na špatnou otázku.
        //
        // ⛔ NIKDY u −104 (`BLE_CONNECTION_UNAVAILABLE`, telefon není v dosahu),
        // −300 (timeout), 401 ani 5xx. S velikostí nemají nic společného
        // a zmenšování by při každém výpadku spojení degradovalo
        // propustnost — dávka by se propadla na podlahu a lezla zpátky po
        // osmi vzorcích za cyklus, i když je všechno v pořádku.
        //
        // ⚠️ Kódy se schválně píšou číslem, ne `Communications.BLE_*`. Jsou
        // stabilní, jsou vidět v diagnostice na hodinkách jako `Sit: -102`
        // a Monkey C se v sandboxu nepřekládá — symbol, který by se jmenoval
        // jinak, by se poznal až pádem buildu.
        //
        // 📌 ~~`_handleError` sdílí i stará cesta `/data`~~ — smazána v 1.28.1;
        // teď sem vede jen `/batch` (včetně 404, viz `onBatchReceive`).
        if (responseCode == -102) {
            try { GlucoBiteQueue.shrink(); } catch (e) {}
        }

        // ⚠️ 401 = token neplatí (typicky po rotaci JWT_SECRET_KEY na serveru).
        // v1 v tomhle stavu jen tiše selhával dokola a na hodinkách nebylo
        // poznat proč — stalo se 25. 8. 2026. Nově je to vidět jako stav,
        // na který uživatel může zareagovat (znovu spárovat).
        if (responseCode == 401) {
            Application.Storage.setValue("needs_pairing", true);
            // ⭐ 1.17.0 (bod 5): razítko JDE S PŘÍZNAKEM. Od téhle chvíle
            // se s tímhle tokenem ⛔ nic běžného neposílá a nejbližší
            // ověření je za `GlucoBitePairing.RECHECK_AFTER_S`.
            // ⛔ Příznak bez razítka by znamenal ověřování hned v příštím
            // cyklu — tedy přesně to opakování, které se tímhle ruší.
            try {
                Application.Storage.setValue(GlucoBitePairing.K_REJECT_AT,
                    Time.now().value());
            } catch (e) {}
            // ⛔ TADY SE `/current` NEZKOUŠÍ. Server právě řekl, že token
            // neplatí — `/current` by dostalo přesně totéž, jen o request
            // a jedno rádiové okno dráž. Uživatel vidí „Sparuj znovu".
            _exit({"status" => "error", "code" => responseCode});
            return;
        }

        // ═══ ⭐⭐ W33: KÓDY, U KTERÝCH JE `/current` ZARUČENĚ ZBYTEČNÉ ═════════
        //
        // ⚠️ TOHLE JE VÝJIMKA Z PRAVIDLA O ŘÁDEK NÍŽ A ⛔ MUSÍ ZŮSTAT ÚZKÁ.
        // Pravidlo „glykémie není rukojmí uploadu" (W19) platí dál pro
        // VŠECHNY chyby, které se týkají DÁVKY — `-102` (moc velká), 4xx,
        // 5xx. Tam má `/current` reálnou šanci uspět, protože je to jiný,
        // drobný request.
        //
        // ⛔ Tyhle tři ale neříkají nic o dávce — říkají, že **není kudy**:
        //   `-104 BLE_CONNECTION_UNAVAILABLE` — telefon není v dosahu,
        //   `-300` — vypršel časový limit požadavku,
        //   ⭐ `-101 BLE_QUEUE_FULL` (1.25.0, nález #4) — fronta požadavků
        //         ⛔ **nepřijme další**. Do 1.24.0 se `/current` po `-101`
        //         zkoušelo (bylo v seznamu „dávka selhala"). 🪤 Jenže GET do
        //         plné fronty je z definice další odmítnutý request — a
        //         Venu Sq 2 při nahromaděných requestech umí odpojit BLE
        //         (hlavička souboru). Počkat 5 minut je levnější než to.
        //         ⚠️ Cena, poctivě: kdyby fronta mezitím povolila, glance má
        //         glykémii o 5 min starší. Je to JEDEN řádek níž; kdyby
        //         měření na zařízení ukázalo, že GET po `-101` prochází,
        //         stačí `-101` z podmínky vyndat.
        //
        // ⚠️⚠️ OPRAVENO 1.19.0 — CHOVÁNÍ ZŮSTÁVÁ, ZDŮVODNĚNÍ BYLO ŠPATNĚ.
        // Do 1.18.0 tu stálo, že `-300` znamená „telefon nemá internet"
        // a že `/current` ⛔ „NEMŮŽE uspět". ⭐ Ani jedno není pravda:
        // `-300` je **timeout**, a pomalý velký POST `/batch` může vypršet
        // ve chvíli, kdy by drobný GET `/current` ⭐ klidně prošel.
        //
        // ⭐ Rozhodnutí `/current` nezkoušet ZŮSTÁVÁ, ale z jiného důvodu:
        // background service má omezený čas i rádiový rozpočet, a po timeoutu
        // je šance na úspěch malá. ⭐ Je to **vědomý kompromis**, ⛔ ne
        // logická nutnost — a takhle to má být napsané, protože podle
        // komentářů se v tomhle projektu rozhoduje.
        // 📌 Jestli by `/current` po timeoutu prošlo, se ⛔ nedá zjistit ze
        // zdrojáku — chce to měření na pomalé síti. ⭐ 1.25.0 (nález #4):
        // `-300` se ZÁMĚRNĚ NEMĚNÍ — ani půlení (timeout přijde i bez
        // internetu, kde by půlení jen škodilo), ani `/current`. Zůstává
        // to vědomý kompromis do doby, než se změří na pomalé síti.
        //
        // ⭐ NIC SE TÍM NEZDRŽÍ: request, který by stejně selhal, nepřinese
        // hodnotu ani o vteřinu dřív. Až se spojení vrátí, nejbližší cyklus
        // (5 min) stáhne všechno normálně — přesně jako by ten neúspěšný
        // pokus proběhl.
        // ⚠️ Kódy číslem, ⛔ ne `Communications.BLE_*` — stejný důvod jako
        // u `shrink()` výš (v sandboxu se to nepřeloží a špatný symbol by
        // se poznal až pádem buildu).
        if (responseCode == -104 || responseCode == -300 || responseCode == -101) {
            _exit({"status" => "error", "code" => responseCode});
            return;
        }

        // 🔴 Fronta zůstává — data se pošlou při dalším pokusu. A glykémie se
        // stáhne PŘESTO: že se nepodařilo NAHRÁT vzorky z hodinek (typicky
        // `-102` velká dávka), neříká nic o tom, jestli má server pro hodinky
        // čerstvou hodnotu. Přesně tohle spojení dělalo z glykémie rukojmí
        // uploadu.
        _endCycle({"status" => "error", "code" => responseCode});
    }

    // ═══════════════════════════════════════════════════════════════════════
    //  🔴 STAV CESTY ODESÍLÁNÍ — „funguje to TEĎ?", ne „selhalo to někdy?"
    // ═══════════════════════════════════════════════════════════════════════
    //
    // ⛔ TOHLE JSOU JEDINÁ DVĚ MÍSTA, KTERÁ SMÍ SÁHNOUT NA `last_error`,
    // `last_error_at` a `last_send_ok` (kromě úklidu při odpárování a při
    // spárování — `GlucoBiteDiag.unpair` a `GlucoBitePairing._activate`).
    // Kdo si příznak nastaví bokem, obejde tím razítko a vrátí přesně tu vadu,
    // kvůli které tahle dvojice vznikla: chybu, kterou nic nikdy nezruší.

    //! ⭐ Cesta odesílání je prokazatelně v pořádku.
    //!
    //! Volá se ze VŠECH důkazů, že vzorky mají kudy odejít:
    //!   ✅ `/batch` vrátil 200/201,
    //!   ~~✅ stará cesta `/data` vrátila 200/201~~ (smazána v 1.28.1),
    //!   ✅ ⭐ **nebylo co poslat** — obě fronty prázdné, tedy všechno
    //!      zařazené je potvrzené. Tuhle větev sem 27. 8. 2026 přibyla a
    //!      právě její absence nechávala chybu viset navždy.
    //!
    //! ⛔ Nevolat tam, kde se ⛔ nic neodeslalo A ZÁROVEŇ něco čeká (dřív
    //! `ok_legacy_noop` staré cesty, smazané v 1.28.1) — cesta tedy
    //! prokazatelně v pořádku NENÍ a případná chyba má zůstat vidět.
    function _noteSendOk(now as Lang.Number) as Void {
        try {
            Application.Storage.setValue("last_send_ok", now);
        } catch (e) {
            // Zápis stavu nesmí shodit cyklus. Nejhorší následek je, že
            // vyřešená chyba zůstane o pět minut déle na displeji.
        }
    }

    //! Doručení selhalo. ⚠️ Razítko je povinné — chyba bez času se nedá
    //! porovnat s posledním úspěchem, a diagnostika ji proto ⛔ NEUKÁŽE
    //! (viz `GlucoBiteDiag.drawErrors`). Zápis obou klíčů drží pohromadě
    //! právě proto, aby nešlo zapsat jeden bez druhého.
    function _noteSendErr(code as Lang.Number, now as Lang.Number) as Void {
        try {
            Application.Storage.setValue("last_error", code);
            Application.Storage.setValue("last_error_at", now);
        } catch (e) {}
    }

    //! Identifikátor instalace. ⛔ ZÁMĚRNĚ NE sériové číslo hodinek — to je
    //! identifikátor zařízení a na server nepatří. Náhodný řetězec při prvním
    //! spuštění stačí k rozlišení dvou hodinek jednoho uživatele.
    //!
    //! ⚠️ ZMĚNA 2026-08-26: deleguje na `GlucoBitePairing.deviceId()`.
    //! Párování posílá `device_id` v `/pair`, dávka v `/batch` — kdyby si
    //! každá cesta generovala vlastní, server by po spárování viděl DVOJE
    //! hodinky a kurzory metrik by se rozešly. Logika i klíč ve Storage
    //! zůstávají stejné, jen na jednom místě.
    function _deviceId() as Lang.String {
        return GlucoBitePairing.deviceId();
    }
}
