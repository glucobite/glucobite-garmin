import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

//! Stažení aktuální glykémie a IOB z `GET /garmin-ciq/current` (widget v2).
//!
//! ⛔ TOHLE NIKDY NEVOLÁ GLANCE — ⚠️ ale důvod se W31 (2026-08-28) ZMĚNIL.
//! ⛔ NENÍ to tím, že by glance na síť nesměla; ⭐ **smí** (doloženo v hlavičce
//! `GlucoBiteGlanceView`). Je to tím, že tahle třída ⛔ NENÍ `(:glance)` —
//! nahrát ji do glance rozsahu by z 32 kB ukrojilo víc než celý
//! `GlucoBiteGlanceNet`, který si glance od W31 vozí vlastní.
//! ⭐ Obojí ukládá přes `GlucoBiteCurrent.store()`, tedy do týchž klíčů `cg_*`.
//!
//! ⚠️ Jedna instance na celý widget. Hlavní obrazovka i diagnostika sdílejí
//! tutéž — dvě by si na Venu SQ 2 mohly šlapat po BLE spojení (známý problém
//! z v1: příliš časté requesty umí odpojit Bluetooth).
class GlucoBiteFetcher {

    // ⭐ 1.31.0 (Q6): adresa ⛔ už není tady — `GlucoBitePairing.URL_CURRENT`
    // z vygenerovaného `GlucoBiteServer.mc` (build-widget.ps1).

    //! Minimální rozestup automatických obnovení. Ruční (stisk) ho obchází,
    //! ale i tak platí `MIN_MANUAL_S`, aby se z tlačítka nedal udělat flood.
    const MIN_AUTO_S = 60;
    const MIN_MANUAL_S = 10;

    private var _busy as Lang.Boolean;
    private var _lastAttempt as Lang.Number or Null;
    // ⭐ 2026-09-08: `_lastCode` + `lastCode()` odstraněny — mrtvý kód. Skript
    // přes všechny `.mc` nenašel jediné volání; patička 1/19 čte stav přes
    // `GlucoBiteInfo.lastError()` (Storage), ⛔ ne z téhle instance.

    //! ⭐ GENERACE SPÁROVÁNÍ zachycená PŘED odesláním (bod 8 rozboru, 1.17.0).
    //! ⛔ Odpověď, která dorazí po odpárování, ⛔ nesmí naplnit smazanou cache.
    private var _gen as Lang.Number or Null;

    function initialize() {
        _busy = false;
        _lastAttempt = null;
        _gen = null;
    }

    function isBusy() as Lang.Boolean {
        return _busy;
    }

    //! Zkus stáhnout čerstvá data.
    //!
    //! `manual = true` → uživatel stiskl „obnovit"; jinak automatika při otevření.
    //! Vrací `true`, když request opravdu odešel.
    function refresh(manual as Lang.Boolean) as Lang.Boolean {
        if (_busy) { return false; }

        var now = Time.now().value();
        var minGap = manual ? MIN_MANUAL_S : MIN_AUTO_S;
        if (_lastAttempt != null && (now - _lastAttempt) < minGap) {
            return false;
        }

        // ⚠️ Všechno ze Storage může chybět — čerstvá instalace, nespárováno.
        var token = null;
        try { token = Application.Storage.getValue("jwt_token"); } catch (e) {}
        if (!(token instanceof Lang.String) || token.equals("")) {
            return false;
        }

        // ═══ ⛔⛔ ODMÍTNUTÝ TOKEN SE ⛔ NEZKOUŠÍ (bod 5 rozboru, 1.17.0) ══════
        // 🔴 Do 1.16.0 stačilo, že token EXISTUJE. Server ho přitom mohl už
        // dávno odmítnout (401 → `needs_pairing`) a widget ho posílal dál —
        // při každém otevření, každém cyklu, dokola. ⭐ Nově je „čeká na nové
        // spárování" STAV, který běžné požadavky ⛔ nepovolí.
        // ⚠️ ⛔ NEJDE to obejít ani ručním „obnovit": `manual` obchází jen
        // brzdu, ⛔ ne autorizaci. Uživatel v tomhle stavu vidí výzvu
        // „Sparovat znovu" a ta je jediná cesta ven.
        // ⭐ Párovací requesty tím dotčené ⛔ NEJSOU — jdou přes
        // `GlucoBitePairing`, ⛔ ne tudy.
        if (GlucoBitePairing.awaitingRepair()) { return false; }

        _busy = true;
        _lastAttempt = now;
        // ⭐ Generace se zachytí TĚSNĚ PŘED requestem.
        _gen = GlucoBiteCurrent.generation();

        try {
            // ⭐ W33: měřidlo rádiových oken. Počítá se PŘED odesláním —
            // rádio se probudilo, ať odpověď dorazí, nebo ne.
            // ⚠️ W35: ⛔ `noteRadioUi()`, ⛔ NE `noteRadio(false)`. Tenhle
            // request si vyžádal UŽIVATEL otevřením widgetu — smíchat ho
            // s pozadím znamená, že z řádku „- stazeno" ⛔ nejde poznat, jestli
            // přiložená glykémie funguje. Rozbor u `GlucoBiteCurrent.K_RF_RX`.
            try { GlucoBiteCurrent.noteRadioUi(); } catch (e) {}
            Communications.makeWebRequest(
                GlucoBitePairing.URL_CURRENT,
                null,
                {
                    :method => Communications.HTTP_REQUEST_METHOD_GET,
                    :headers => {
                        "Authorization" => "Bearer " + token
                    },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onResponse)
            );
        } catch (ex) {
            _busy = false;
            return false;
        }
        return true;
    }

    //! Odpověď serveru. Uloží se přes `GlucoBiteCurrent.store`, ať je logika
    //! ukládání na JEDNOM místě a background může použít tutéž.
    function onResponse(responseCode as Lang.Number,
            data as Lang.Dictionary or Lang.String or Null) as Void {
        _busy = false;
        // ⛔⛔ Z JINÉHO SPÁROVÁNÍ ⇒ ⛔ nic se nezapisuje — stav cizího účtu
        // je lež. ⭐ `_busy` se pustit MUSÍ — jinak by zůstalo viset navždy.
        if (!GlucoBiteCurrent.genOk(_gen)) {
            WatchUi.requestUpdate();
            return;
        }
        GlucoBiteCurrent.store(_gen, responseCode, data, Time.now().value());
        WatchUi.requestUpdate();
    }

    //! Lidský popis chyby. ⛔ Ne holý kód — 25. 8. 2026 widget hlásil jen
    //! „Chyba: 401" a nebylo poznat, že stačí znovu spárovat.
    function errorText(code as Lang.Number or Null) as Lang.String {
        if (code == null) { return ""; }
        if (code == 200 || code == 204) { return ""; }
        // ⭐ 1.17.0: ⛔ NENÍ to kód ze sítě. Znamená „odpověď dorazila, ale
        // nepovedlo se ji uložit" (`GlucoBiteCurrent.ERR_STORE`) — typicky
        // zaplněná flash. ⭐ Bez tohohle řádku by se to na displeji ukázalo
        // jako nesmyslné „Chyba 1".
        if (code == GlucoBiteCurrent.ERR_STORE) { return "Neulozeno do pameti"; }
        if (code == 401) { return "Token neplati"; }
        if (code == 403) { return "Pristup odepren"; }
        if (code == 404) { return "Server tuhle funkci nema"; }
        if (code == 429) { return "Prilis casto, zkusim pozdeji"; }
        if (code >= 500) { return "Server ma problem"; }
        if (code == -104) { return "Neni BLE spojeni s telefonem"; }
        if (code == -300) { return "Telefon nema internet"; }
        // 🪤 1.19.0: tady stálo „Server odpovedel necekane" — ⛔ VĚCNĚ ŠPATNĚ.
        // `-101` je `BLE_QUEUE_FULL`, tedy zaplněná fronta požadavků na
        // telefonu; ⛔ se serverem to nemá nic společného. Projekt si to
        // ⛔ protiřečil sám se sebou: `GlucoBiteBackground` má u téhož kódu
        // komentář „−101 BLE_QUEUE_FULL — do fronty BLE se to nevešlo".
        // ⇒ Jedno z těch dvou míst lhalo a bylo to tohle, protože právě ono
        // se ukazuje na displeji.
        if (code == -101) { return "Fronta telefonu je plna"; }
        if (code == -400) { return "Neplatna odpoved serveru"; }
        if (code < 0) { return "Sit: " + code; }
        return "Chyba " + code;
    }
}
