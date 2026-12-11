import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.SensorHistory;
import Toybox.System;

//! Údaje HODINEK pro volitelná pole (tep, kroky, Body Battery, baterie, notifikace).
//! ⛔ Nic z GlucoBite — jen nativní API. Neznámá hodnota = `null` ⇒ kreslí se `--`
//! (⛔ nikdy 0 za neznámou, DK11). Vše v `try` — pole nesmí shodit ciferník.
module FaceFields {

    function value(kind as Number) as String or Null {
        try {
            if (kind == FaceSettings.F_HR) {
                var a = Activity.getActivityInfo();
                if (a != null && a.currentHeartRate != null) { return a.currentHeartRate.toString(); }
                var s = ActivityMonitor.getHeartRateHistory(1, true).next();
                if (s != null && s.heartRate != null && s.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                    return s.heartRate.toString();
                }
            } else if (kind == FaceSettings.F_STEPS) {
                var st = ActivityMonitor.getInfo().steps;
                if (st != null) { return st.toString(); }
            } else if (kind == FaceSettings.F_BB) {
                if ((Toybox has :SensorHistory) && (SensorHistory has :getBodyBatteryHistory)) {
                    var b = SensorHistory.getBodyBatteryHistory({ :period => 1 }).next();
                    if (b != null && b.data != null) { return b.data.toNumber().toString(); }
                }
            } else if (kind == FaceSettings.F_BATT) {
                return System.getSystemStats().battery.toNumber() + "%";
            } else if (kind == FaceSettings.F_NOTIF) {
                return System.getDeviceSettings().notificationCount.toString();
            }
        } catch (e) {}
        return null;
    }
}
