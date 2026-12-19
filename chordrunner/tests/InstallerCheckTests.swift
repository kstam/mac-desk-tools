import Foundation
import JavaScriptCore

@main
enum InstallerCheckTests {
    static func main() throws {
        let source = try String(contentsOfFile: "installer/preflight.js", encoding: .utf8)
        let context = JSContext()!
        context.exceptionHandler = { _, exception in fatalError(String(describing: exception)) }
        context.evaluateScript(source)
        let app = "/Applications/ChordRunner.app"
        let owner = Owner.path
        let receipt = Receipt.path
        let pending = receipt + ".pending"
        for paths in [[], [app], [owner], [receipt], [owner, receipt], [app, receipt],
                      [app, owner], [app, owner, receipt], [app, pending], [app, owner, pending]] {
            let contains: @convention(block) (String) -> Bool = { paths.contains($0) }
            context.setObject(contains, forKeyedSubscript: "exists" as NSString)
            let allowed = context.evaluateScript("""
                var system = {files: {fileExistsAtPath: exists}}, my = {result: {}};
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
        print("Installer recovery checks passed")
    }
}
