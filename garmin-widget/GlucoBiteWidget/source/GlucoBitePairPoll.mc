import Toybox.Lang;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

//! TIKÁNÍ PÁROVÁNÍ — jen POPŘEDÍ, jen dokud je co dělat (2026-08-27).
//!
//! ═══ PROČ TENHLE SOUBOR VŮBEC EXISTUJE ═══
//! Otočené párování (hodinky ukážou kód → uživatel ho opíše v appce) potřebuje
//! v popředí dvě věci, které se samy nedějí:
//!   1. **doptávat se** `/pair-poll`, dokud uživatel kód nepotvrdí,
//!   2. **překreslovat odpočet** „plati jeste 4:32" na obrazovce s kódem.
//! Widget nemá žádnou periodickou událost — `onUpdate` se volá jen na požádání.
//! Bez timeru by kód na displeji zamrzl a token by dorazil až při nejbližším
//! background cyklu, tedy klidně za pět minut po opsání kódu.
//!
//! ═══ PROČ SAMOSTATNÝ SOUBOR, A NE UVNITŘ `GlucoBitePairing` ═══
//! `GlucoBitePairing` je označený `(:background)`, protože běží i v background
//! service — a tam ⛔ neexistuje `WatchUi` ani nemá smysl `Timer`. Tenhle modul
//! anotaci **záměrně nemá**, takže se do background buildu vůbec nedostane.
//! Závislost vede jen jedním směrem: popředí → `GlucoBitePairing`, nikdy zpět.
//!
//! ⛔ **Z GLANCE SE TOHLE NIKDY NESPUSTÍ.** `start()` volá výhradně
//! `GlucoBiteWidgetView.onShow()`, tedy plná obrazovka widgetu. Glance nesmí na
//! síť a druhou pojistkou je `GlucoBitePairing._fgAllowed`.
module GlucoBitePairPoll {

    //! Tik po sekundě. ⚠️ NENÍ to kadence dotazování serveru!
    //! Sekunda je kvůli **odpočtu na displeji** — s pomalejším tikem by čas
    //! poskakoval. Kdy se skutečně smí na síť, si hlídá
    //! `GlucoBitePairing.tryPair` přes cooldown (`POLL_INTERVAL_S`, 10 s),
    //! takže tenhle tik je z pohledu serveru zadarmo: čte jen `Storage`.
    const TICK_MS = 1000;

    //! Běžící ticker, nebo `null`. ⚠️ Reference musí přežít — bez ní by
    //! instanci i s timerem mohl sebrat GC.
    var _ticker = null;

    //! Widget se otevřel. Tiká se, jen když je co dělat — o zastavení se
    //! postará ticker sám (viz `GlucoBitePairTicker.onTick`).
    function start() as Void {
        if (_ticker != null) { return; }

        var needed = false;
        try {
            // ⛔ ČEKÁME NA POTVRZENÍ ÚČTU → NETIKAT (P0, 2026-08-27).
            // `isPairing()` je v tomhle stavu `true` (párování opravdu běží),
            // ale dělat není co: kód je pryč, na server se nesmí a jediné, co
            // stav pohne, je stisk „Ano"/„Ne" v dialogu. Sekundový tik by jen
            // překresloval obrazovku pod otevřeným dialogem.
            if (GlucoBitePairing.hasPendingToken()) { return; }
            needed = GlucoBitePairing.isPairing() || !GlucoBitePairing.hasToken();
        } catch (e) {
            needed = false;
        }
        if (!needed) { return; }

        try {
            var t = new GlucoBitePairTicker();
            if (t.start()) { _ticker = t; }
        } catch (e) {
            // Timer se nepodařilo založit → párování doběhne z background cyklu
            // (pomaleji, ale doběhne). ⛔ Nikdy kvůli tomu neshodit widget.
        }
    }

    //! Widget se zavřel / schoval. ⚠️ POVINNÉ: běžící timer by držel procesor
    //! a překresloval obrazovku, kterou nikdo nevidí.
    function stop() as Void {
        var t = _ticker;
        _ticker = null;
        if (t == null) { return; }
        try { t.stop(); } catch (e) {}
    }
}

//! Vlastní timer. ⚠️ Třída, ne modul: `Timer.start` chce `Lang.Method`
//! a vzor `method(:onTick)` je v tomhle projektu ověřený jen UVNITŘ TŘÍDY
//! (viz `GlucoBitePairRequest.onResponse`).
class GlucoBitePairTicker {

    private var _timer;

    //! ⭐ W33: kolikátý tik to je. Slouží jen k tomu, aby se obrazovka
    //! nepřekreslovala každou sekundu tam, kde se na ní nic nemění.
    private var _tick;

    //! Jak často překreslit, když ⛔ NENÍ co odpočítávat.
    //!
    //! ═══ PROČ TO VZNIKLO (W33, 2026-08-28) ═══
    //! Sekundový tik je tu kvůli ODPOČTU „plati jeste 4:32" — ten se opravdu
    //! musí překreslovat po sekundě, jinak čas poskakuje. ⛔ Jenže ticker běží
    //! i ve stavech, kde žádný odpočet na displeji NENÍ: „Ziskavam kod...",
    //! „Paruji...", „Sparuj znovu". Tam se každou sekundu překresloval
    //! ⛔ nezměněný obsah — tedy plné vykreslení displeje 60× za minutu za nic.
    //!
    //! ⚠️ Dotazování serveru se tím ⛔ NEMĚNÍ ANI O SEKUNDU: `tryPair` se
    //! volá při KAŽDÉM tiku dál a kadenci si hlídá cooldown
    //! (`GlucoBitePairing.POLL_INTERVAL_S`, 10 s). Token tedy dorazí stejně
    //! rychle jako dřív — jen se mezitím tolikrát nekreslí.
    const IDLE_REDRAW_TICKS = 5;

    function initialize() {
        _timer = null;
        _tick = 0;
    }

    //! Vrací `true`, když timer opravdu běží.
    function start() as Lang.Boolean {
        try {
            var t = new Timer.Timer();
            t.start(method(:onTick), GlucoBitePairPoll.TICK_MS, true);
            _timer = t;
            return true;
        } catch (e) {
            _timer = null;
            return false;
        }
    }

    function stop() as Void {
        var t = _timer;
        _timer = null;
        if (t == null) { return; }
        try { t.stop(); } catch (e) {}
    }

    //! Jeden tik: posuň párování, když smí, a překresli.
    //!
    //! ⚠️ Pořadí je záměrné — nejdřív `tryPair` (může uložit nový kód nebo
    //! token), teprve pak překreslení, ať displej ukazuje aktuální stav.
    //!
    //! ⛔ `tryPair` se volá KAŽDOU SEKUNDU, ale na síť pustí nejvýš jednou za
    //! `POLL_INTERVAL_S` — brzdí ho cooldown ve `Storage`. Jinak by se
    //! z widgetu stal generátor requestů a Venu Sq 2 by na to odpojila BLE.
    function onTick() as Void {
        var pairing = false;
        try {
            // ⛔ Token dorazil a čeká na potvrzení → zastavit se. Dál to
            // posune jedině uživatel v dialogu; `GlucoBiteWidgetView.onShow()`
            // ticker po jeho odpovědi rozjede znovu, pokud bude co dělat.
            if (GlucoBitePairing.hasPendingToken()) {
                GlucoBitePairPoll.stop();
                try { WatchUi.requestUpdate(); } catch (ex) {}
                return;
            }
            pairing = GlucoBitePairing.isPairing() || !GlucoBitePairing.hasToken();
        } catch (e) {
            pairing = false;
        }

        if (!pairing) {
            // ⭐ Hotovo (nebo není co dělat) → zastavit SAMI SEBE. Bez tohohle
            // by widget po spárování překresloval glykémii každou sekundu.
            // Poslední překreslení ještě uděláme — je na něm vidět výsledek.
            GlucoBitePairPoll.stop();
            try { WatchUi.requestUpdate(); } catch (e) {}
            return;
        }

        try { GlucoBitePairing.tryPair(false); } catch (e) {}

        // ── ⭐ W33: překreslovat jen tehdy, když se má co změnit ─────────────
        // ⚠️ Rozhodnutí se dělá AŽ PO `tryPair` — ten mohl právě uložit nový
        // kód, a ten se musí objevit hned, ne za pět sekund.
        //
        // ⛔ FAIL-SAFE SMĚREM K PŘEKRESLENÍ: když se stav nedá přečíst
        // (výjimka), kreslí se. Zamrzlá obrazovka párování je horší vada než
        // pár vykreslení navíc.
        _tick += 1;
        var countdown = true;
        try {
            countdown = GlucoBitePairing.liveCode(Time.now().value()) != null;
        } catch (e) {
            countdown = true;
        }
        if (countdown || (_tick % IDLE_REDRAW_TICKS) == 0) {
            try { WatchUi.requestUpdate(); } catch (e) {}
        }
    }
}
