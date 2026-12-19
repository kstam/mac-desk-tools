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
    if (installed === owner && installed === receipt) return true;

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
