import Foundation
import TopographCore

@main
struct TopographCLIMain {
    static func main() async {
        let code = await TopographCLI.run(arguments: CommandLine.arguments)
        exit(code)
    }
}
