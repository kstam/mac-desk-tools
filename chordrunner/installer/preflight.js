// Installer displays this check before requesting authorization. The privileged
// preinstall hook still verifies ownership, signatures, receipts and retries.
function checkChordRunner() {
    var app = "/Applications/ChordRunner.app";
    var base = "/private/var/db/local.chordrunner.";
    var installed = system.files.fileExistsAtPath(app);
    var owner = system.files.fileExistsAtPath(base + "owner");
    var receipt = system.files.fileExistsAtPath(base + "receipt");
    if (system.files.fileExistsAtPath(base + "receipt.pending")) {
        // A previous postinstall can be resumed by its original package.
        return true;
    }
    if (!installed && !owner && !receipt) return true;
    if (installed && owner && receipt) {
        var info = system.files.plistAtPath(app + "/Contents/Info.plist");
        var seal = system.files.plistAtPath(app + "/Contents/_CodeSignature/CodeResources");
        var build = info && Number(info.CFBundleVersion);
        var files = seal && seal.files2;
        var changed = false;
        function invalid() {
            my.result.type = "Fatal";
            my.result.title = "Could not check the installed ChordRunner";
            my.result.message = "Keep the installed app and its records. Ask your administrator to review this installation.";
            return false;
        }
        if (!files || !(build > 0)) return invalid();
        for (var name in candidate.requirements) {
            if (!files[name] || !files[name].requirement) return invalid();
            if (files[name].requirement !== candidate.requirements[name]) changed = true;
            // All three binaries use the same signing mode. An ad hoc main
            // app seals Info.plist, so a build bump changes its requirement
            // even if both nested binaries stayed byte-for-byte identical.
            if (build !== candidate.build && /^cdhash\s/.test(files[name].requirement)) changed = true;
        }
        if (build > candidate.build) {
            my.result.type = "Fatal";
            my.result.title = "Use a newer ChordRunner build";
            my.result.message = "This package is older than the installed app.";
            return false;
        }
        if (!changed) return true;
        my.result.type = "Fatal";
        my.result.title = "ChordRunner’s signing identity has changed";
        var remove = build < 15 ?
            "Find Remove ChordRunner.pkg from the installed build first. Quit ChordRunner. In Terminal run /Applications/ChordRunner.app/Contents/Resources/chordrunner uninstall, then open that removal package." :
            "Open ChordRunner in Applications. Choose ChordRunner → Uninstall ChordRunner… → Open Installer and approve removal.";
        my.result.message = "Close Installer and check whether you can use the original signing identity. If you intend to change it, follow these steps. " +
            remove + " After removal, reopen this install package. Your shortcut and script are kept. You may need to approve permissions again.";
        return false;
    }

    my.result.type = "Fatal";
    my.result.title = "Check the previous ChordRunner installation";
    if (installed && !owner && !receipt) {
        my.result.message = app + " exists without an owner record or installation receipt. " +
            "Installer cannot verify this copy. If this is your own unfinished copy and no services were registered, " +
            "quit ChordRunner, move the app aside in Finder, then reopen this installer. " +
            "Your settings and scripts stay in place. On a managed Mac or if unsure, ask your administrator first.";
    } else {
        my.result.message = app + " and its protected installation records do not match. " +
            "Ask your administrator to review the previous installation. Do not delete the records. " +
            "Your settings and scripts have not been changed.";
    }
    return false;
}
