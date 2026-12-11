import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

//! ⌚ GlucoBite Face 0.1.0 — ciferník (W-CIF, 23. 10. 2026).
//! Návrh: `garmin-widget/docs/NAVRH-CIFERNIK-C2-2026-10-23.md`; vzhled C2 + C3.
//! ⛔ Žádná síť, pozadí ani párování — data jen z complication „GB DATA" widgetu.
class GlucoBiteFaceApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        return [new GlucoBiteFaceView()];
    }

    //! Nastavení polí v hodinkách (viz `FaceSettings`).
    function getSettingsView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] or Null {
        return [new FaceSettingsMenu(), new FaceSettingsDelegate()];
    }
}
