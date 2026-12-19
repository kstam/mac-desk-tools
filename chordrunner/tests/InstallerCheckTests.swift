import Foundation
import JavaScriptCore

@main
enum InstallerCheckTests {
    static func main() throws {
        let source = try String(contentsOfFile: "installer/preflight.js", encoding: .utf8)
        let context = JSContext()!
        context.exceptionHandler = { _, exception in fatalError(String(describing: exception)) }
        context.evaluateScript(source)
        context.evaluateScript("""
            var candidate = {build: 16, requirements: {helper: "new", agent: "new"}};
            function installed(path) {
                if (path === "/Applications/ChordRunner.app/Contents/Info.plist") return {CFBundleVersion: version};
                if (path === "/Applications/ChordRunner.app/Contents/_CodeSignature/CodeResources") {
                    return {files2: {helper: {requirement: helper}, agent: {requirement: agent}}};
                }
                throw Error("Unexpected path " + path);
            }
            var version = "15", helper = "new", agent = "new";
            """)
        let app = "/Applications/ChordRunner.app"
        let owner = Owner.path
        let receipt = Receipt.path
        let pending = receipt + ".pending"
        for paths in [[], [app], [owner], [receipt], [owner, receipt], [app, receipt],
                      [app, owner], [app, owner, receipt], [app, pending], [app, owner, pending]] {
            let contains: @convention(block) (String) -> Bool = { paths.contains($0) }
            context.setObject(contains, forKeyedSubscript: "exists" as NSString)
            let allowed = context.evaluateScript("""
                var system = {files: {fileExistsAtPath: exists, plistAtPath: installed}}, my = {result: {}};
                checkChordRunner()
                """)!.toBool()
            precondition(allowed == (paths.isEmpty || paths == [app, owner, receipt] || paths.contains(pending)))
            if !allowed {
                let message = context.evaluateScript("my.result.message")!.toString()!
                precondition(context.evaluateScript("my.result.type")!.toString() == "Fatal")
                precondition(message.contains(app) && message.contains("administrator"))
                precondition(message.contains("Finder") == (paths == [app]))
            }
        }
        for (build, helper, agent, expected) in [
            (14, "old", "new", "Terminal"), (15, "new", "old", "Uninstall ChordRunner"),
            (17, "old", "old", "older"), (16, "new", "new", ""), (15, "new", "new", ""),
            (15, "", "new", "administrator"), (0, "new", "new", "administrator")
        ] {
            let ok = context.evaluateScript("""
                my.result = {};
                system.files.fileExistsAtPath = function(path) { return path !== '\(pending)'; };
                version = "\(build)"; helper = "\(helper)"; agent = "\(agent)";
                checkChordRunner()
                """)!.toBool()
            precondition(ok == expected.isEmpty)
            if !ok {
                precondition(context.evaluateScript("my.result.type")!.toString() == "Fatal")
                precondition(context.evaluateScript("my.result.message")!.toString()!.contains(expected))
            }
        }
        // A UI-only update can leave both ad hoc nested signatures unchanged.
        for build in [15, 16] {
            let ok = context.evaluateScript("""
                my.result = {};
                candidate.requirements.helper = helper = 'cdhash H"aaaa"';
                candidate.requirements.agent = agent = 'cdhash H"bbbb"';
                version = "\(build)";
                checkChordRunner()
                """)!.toBool()
            precondition(ok == (build == 16))
            if !ok {
                precondition(context.evaluateScript("my.result.message")!.toString()!.contains("Uninstall ChordRunner"))
            }
        }
        print("Installer recovery checks passed")
    }
}
