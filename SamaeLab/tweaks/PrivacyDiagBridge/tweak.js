/*
 * PrivacyDiag Lab Bridge: read-only, diagnostic-app-only compatibility checks.
 * No global method replacement, profile spoofing, storage interception,
 * persistent writes, or arbitrary target selection.
 */
(function () {
  const TARGET = "com.privacytoolkit.diagnostic";
  const TAG = "[PrivacyDiag Lab]";
  let enabled = true;
  function line(message) { log(TAG + " " + message); }
  function safe(label, fn) {
    try { return fn(); }
    catch (_) { line(label + ": unavailable"); return null; }
  }
  function prefValue(key, fallback) {
    const value = pref(key);
    return value == null ? fallback : value;
  }
  function finite(value) {
    if (typeof value !== "number" || !Number.isFinite(value)) return null;
    return value;
  }
  function rect(value) {
    if (!Array.isArray(value) || value.length !== 4) return null;
    const numbers = value.map(finite);
    return numbers.every(v => v !== null) ? numbers : null;
  }
  function text(value) {
    return typeof value === "string" && value.length && value.length <= 96 ? value : null;
  }
  function out(name, value) {
    if (value !== null && value !== undefined) line(name + ": " + value);
  }
  function compareNumber(name, actual, setting) {
    const expected = String(prefValue(setting, "")).trim();
    if (!expected) return;
    const n = Number(expected);
    if (!Number.isFinite(n) || n <= 0) { line(name + " expectation: invalid"); return; }
    if (actual === null) { line(name + " expectation: unavailable"); return; }
    line(name + " expectation: " + (Math.abs(actual - n) < 0.001 ? "PASS" : "DIFFERENT"));
  }
  function compareText(name, actual, setting) {
    const expected = String(prefValue(setting, "")).trim();
    if (!expected) return;
    line(name + " expectation: " + (actual === null ? "unavailable" : actual === expected ? "PASS" : "DIFFERENT"));
  }
  function inLab() {
    return safe("App verification", () => {
      const Bundle = cls("NSBundle");
      if (!Bundle || Bundle.mainBundle().bundleIdentifier() !== TARGET) return false;
      return !!cls("PDDashboardViewController") && !!cls("PDCollector");
    }) === true;
  }
  function report() {
    if (!enabled) return;
    if (!inLab()) { line("Stopped: target is not the verified PrivacyDiag lab app."); return; }
    line("Bridge verified; read-only checks started.");
    const system = safe("iOS", () => text(cls("UIDevice").currentDevice().systemVersion()));
    out("iOS", system);
    compareText("iOS", system, "expectedSystem");
    if (prefValue("display", true)) {
      const screen = safe("Screen", () => cls("UIScreen").mainScreen());
      if (screen) {
        const bounds = safe("Logical bounds", () => rect(screen.bounds()));
        const pixels = safe("Native bounds", () => rect(screen.nativeBounds()));
        const scale = safe("Scale", () => finite(screen.scale()));
        const hz = safe("Maximum FPS", () => finite(screen.maximumFramesPerSecond()));
        if (bounds) out("Logical screen", bounds[2] + " x " + bounds[3] + " pt");
        if (pixels) out("Native screen", pixels[2] + " x " + pixels[3] + " px");
        out("Scale", scale);
        out("Maximum FPS", hz);
        compareNumber("Width", bounds ? bounds[2] : null, "expectedWidth");
        compareNumber("Height", bounds ? bounds[3] : null, "expectedHeight");
        compareNumber("Scale", scale, "expectedScale");
      }
    }
    if (prefValue("locale", true)) {
      const region = safe("Locale", () => text(cls("NSLocale").currentLocale().localeIdentifier()));
      const zone = safe("Time zone", () => text(cls("NSTimeZone").localTimeZone().name()));
      out("Locale", region);
      out("Time zone", zone);
      compareText("Locale", region, "expectedLocale");
    }
    if (prefValue("baseline", true)) {
      const exists = safe("Baseline", () => {
        const Snapshot = cls("PDSnapshot");
        if (!Snapshot) return null;
        return !!Snapshot.loadSavedBaseline();
      });
      if (exists !== null) line("Saved PrivacyDiag baseline: " + (exists ? "present" : "not saved"));
    }
    line("Read-only checks finished.");
  }
  report();
  onPrefs(report);
  onSwitch(on => { enabled = !!on; if (enabled) report(); });
})();
