const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const js = fs.readFileSync(path.join(__dirname, "tweaks/PrivacyDiagBridge/tweak.js"), "utf8");
const manifest = JSON.parse(fs.readFileSync(path.join(__dirname, "repo.json"), "utf8"));
assert.equal(manifest.packages.length, 1);
assert.equal(manifest.packages[0].app, "com.privacytoolkit.diagnostic");
assert.equal(manifest.packages[0].script, js);
function run(opts = {}) {
  const lines = [], requests = [];
  let onprefs, onswitch;
  const classes = {
    NSBundle: { mainBundle: () => ({ bundleIdentifier: () => opts.bundle ?? "com.privacytoolkit.diagnostic" }) },
    PDDashboardViewController: opts.missingDashboard ? null : {},
    PDCollector: {},
    UIDevice: {currentDevice: () => ({systemVersion: () => "27.2.1"})},
    UIScreen: {mainScreen: () => ({bounds: () => [0,0,440,956],nativeBounds: () => [0,0,1320,2868],scale: () => 3,maximumFramesPerSecond: () => 120})},
    NSLocale: {currentLocale: () => ({localeIdentifier: () => "en_US"})},
    NSTimeZone: {localTimeZone: () => ({name: () => "Europe/Warsaw"})},
    PDSnapshot: {loadSavedBaseline: () => opts.baseline === false ? null : {}}
  };
  vm.runInNewContext(js, {
    cls: name => { requests.push(name); return classes[name] ?? null; },
    log: line => lines.push(line),
    pref: key => opts.prefs?.[key],
    onPrefs: fn => onprefs = fn,
    onSwitch: fn => onswitch = fn
  });
  return { lines, requests, onprefs, onswitch };
}
let x = run({prefs:{expectedWidth:"440",expectedHeight:"123",expectedScale:"no",expectedSystem:"27.2.1",expectedLocale:"en_US"}});
assert(x.lines.some(s => s.includes("Bridge verified")));
assert(x.lines.some(s => s.includes("Width expectation: PASS")));
assert(x.lines.some(s => s.includes("Height expectation: DIFFERENT")));
assert(x.lines.some(s => s.includes("Scale expectation: invalid")));
assert(x.lines.some(s => s.includes("Locale expectation: PASS")));
assert(x.lines.some(s => s.includes("baseline: present")));
let n = x.lines.length;
x.onswitch(false); x.onprefs();
assert.equal(x.lines.length, n);
x.onswitch(true);
assert(x.lines.length > n);
x = run({bundle:"com.example.other"});
assert.deepEqual(x.requests, ["NSBundle"]);
assert(x.lines.some(s => s.includes("Stopped")));
x = run({missingDashboard:true});
assert(!x.requests.includes("UIScreen"));
x = run({baseline:false});
assert(x.lines.some(s => s.includes("baseline: not saved")));
x = run({prefs:{display:false,locale:false,baseline:false}});
assert(!x.requests.includes("UIScreen"));
assert(!x.requests.includes("NSLocale"));
assert(!x.requests.includes("PDSnapshot"));
console.log("7 compatibility checks passed (mock bridge; no device execution).");
