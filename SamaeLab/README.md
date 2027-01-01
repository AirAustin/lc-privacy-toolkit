# PrivacyDiag Lab Bridge for Samae 3.9.3

This is a read-only compatibility probe for the existing PrivacyDiag diagnostic
application (bundle identifier `com.privacytoolkit.diagnostic`). It is **not**
a port of the PrivacyToolkit dylib's identity modifications or interception
functions. It does not replace system methods, alter identifier results, change
storage, extract protected data, or implement stealth / attestation changes.

The source is self-contained: add the HTTPS URL of this directory's `repo.json`
to Samae Native Runtime's Sources. The package checks both the exact diagnostic
bundle ID and the app-owned dashboard and collector classes before reading.
If signing changes the bundle ID, the package will not match the installed app.

The native log shows whether the diagnostic bridge is usable, the observed
iOS version, optional screen geometry and locale readouts, test expectation
comparisons, and whether a saved PrivacyDiag baseline exists. The comparison
settings are not overrides; the script never changes system API readings.
Existing PrivacyDiag in-app Audit, Before/After and isolation tests remain
unchanged. No personal identifiers or baseline contents are logged.

The original C/Mach/POSIX hooks, identity and attestation modifications,
LiveContainer-specific configuration/guest storage mapping, SDK interception,
and WebKit/Keychain namespace overrides are outside this source's scope.
Samae's documented JavaScript bridge is not a binary dylib loader.

Run `node test.js` for the mock bridge checks. Build `repo.json` from the
source with Samae's source builder using its inline mode. Device testing is
still required; the mock tests do not establish device compatibility.
