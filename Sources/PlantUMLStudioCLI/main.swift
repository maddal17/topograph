import Foundation
import PlantUMLStudioCore

@main
struct PlantUMLStudioCLIMain {
    static func main() async {
        let code = await PlantUMLStudioCLI.run(arguments: CommandLine.arguments)
        exit(code)
    }
}
