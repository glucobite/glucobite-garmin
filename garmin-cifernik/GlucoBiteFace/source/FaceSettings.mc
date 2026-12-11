import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! ⭐ NASTAVENÍ V HODINKÁCH (majitel 23. 10. 2026: „abychom si mohli sami zvolit").
//!
//! `AppBase.getSettingsView()` (API 3.2, Venu Sq 2 i fēnix 8 — ověřeno v simulátoru,
//! W-CIF krok 0). Na hodinkách: systémové menu ciferníku. V simulátoru:
//! Settings → Trigger App Settings. ⛔ App Settings v Garmin Connect u sideloadu nejsou.
//!
//! Volí se jen 3 pole a délka grafu. ⛔ Glykémie, IOB, stáří a graf vypnout NEJDOU.
//! Texty ASCII (fonty hodinek, stejně jako widget).
module FaceSettings {

    enum { F_HR, F_STEPS, F_BB, F_BATT, F_NOTIF, F_NONE }

    const KEYS = ["f1", "f2", "f3", "gl"];
    const TITLES = ["Pole 1", "Pole 2", "Pole 3", "Delka grafu"];
    const FIELD_OPTS = ["Tep", "Kroky", "Body Battery", "Baterie", "Notifikace", "Prazdne"];
    //! Majitel O2: 1 h a 3 h (6 h až po změření paměti widgetu).
    const GRAPH_OPTS = ["1 h", "3 h"];
    const GRAPH_S = [3600, 10800];
    //! Výchozí: tep, kroky, baterie, 3 h (= návrh C2).
    //! ⚠️ Body Battery ⛔ ne výchozí — v simulátoru widgetu
    //! `getBodyBatteryHistory` padala nezachytitelně (`Invalid Value`, 2. 10.).
    const DEFAULTS = [F_HR, F_STEPS, F_BATT, 1];

    function opts(i as Number) as Array {
        return i == 3 ? GRAPH_OPTS : FIELD_OPTS;
    }

    function get(i as Number) as Number {
        try {
            var v = Application.Storage.getValue(KEYS[i] as String);
            if (v instanceof Lang.Number && (v as Number) >= 0 && (v as Number) < opts(i).size()) {
                return v as Number;
            }
        } catch (e) {}
        return DEFAULTS[i] as Number;
    }

    function label(i as Number) as String {
        return opts(i)[get(i)] as String;
    }

    function next(i as Number) as Void {
        try {
            Application.Storage.setValue(KEYS[i] as String, (get(i) + 1) % opts(i).size());
        } catch (e) {}
    }

    function graphSeconds() as Number {
        return GRAPH_S[get(3)] as Number;
    }
}

class FaceSettingsMenu extends WatchUi.Menu2 {
    function initialize() {
        Menu2.initialize({ :title => "GlucoBite Face" });
        for (var i = 0; i < FaceSettings.KEYS.size(); i++) {
            addItem(new WatchUi.MenuItem(FaceSettings.TITLES[i] as String, FaceSettings.label(i), i, {}));
        }
    }
}

//! Výběr = cyklus voleb (tlačítko i dotyk; jako widget ⛔ žádné swipe gesto).
class FaceSettingsDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var i = item.getId() as Number;
        FaceSettings.next(i);
        item.setSubLabel(FaceSettings.label(i));
        WatchUi.requestUpdate();
    }

    function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}
