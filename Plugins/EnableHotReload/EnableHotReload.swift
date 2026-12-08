import Foundation
import PackagePlugin

@main
struct EnableHotReload: CommandPlugin {
    func performCommand(context: PluginContext, arguments: [String]) throws {
        try install(
            directory: context.package.directoryURL,
            cache: context.pluginWorkDirectoryURL,
            arguments: arguments
        )
    }

    private func install(directory: URL, cache: URL, arguments: [String]) throws {
        let checkout = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [
            checkout.appendingPathComponent("hotreloadkit").path,
            "xcode-install", "--tool-cache", cache.path
        ] + arguments
        process.currentDirectoryURL = directory
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw InstallError(message: "HotReloadKit setup failed. Check the plugin output for details.")
        }
    }
}

private struct InstallError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension EnableHotReload: XcodeCommandPlugin {
    func performCommand(context: XcodePluginContext, arguments: [String]) throws {
        var options = ArgumentExtractor(arguments)
        let selectedNames = options.extractOption(named: "target")
        let projects = options.extractOption(named: "project")
        let sources = options.extractOption(named: "source")
        let configurations = options.extractOption(named: "configuration")
        guard options.remainingArguments.isEmpty, projects.count <= 1, configurations.count <= 1 else {
            throw InstallError(message: "Use --target to select an app, --project for its .xcodeproj, --configuration for its build configuration, or --source for each Swift source folder.")
        }

        let project = context.xcodeProject
        let candidates = project.targets.filter { target in
            guard let product = target.product, case .application = product.kind else { return false }
            return selectedNames.isEmpty || selectedNames.contains(target.displayName)
        }
        guard candidates.count == 1, let target = candidates.first else {
            throw InstallError(message: "Select one app target in Xcode or enter --target followed by its name.")
        }

        let directory = project.directoryURL
        let projectURL: URL
        if let path = projects.first {
            projectURL = URL(fileURLWithPath: path, relativeTo: directory)
        } else if directory.pathExtension == "xcodeproj" {
            projectURL = directory
        } else {
            let name = project.displayName.hasSuffix(".xcodeproj")
                ? project.displayName : project.displayName + ".xcodeproj"
            let namedProject = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: namedProject.path) {
                projectURL = namedProject
            } else {
                let files = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
                )
                let projects = files.filter { $0.pathExtension == "xcodeproj" }
                guard projects.count == 1, let project = projects.first else {
                    throw InstallError(message: "Enter --project followed by the path to your .xcodeproj.")
                }
                projectURL = project
            }
        }
        let sourceArgs = sources.flatMap { source in
            ["--source", URL(fileURLWithPath: source, relativeTo: projectURL.deletingLastPathComponent()).path]
        }
        let configurationArgs = configurations.first.map { ["--configuration", $0] } ?? []
        try install(
            directory: projectURL.deletingLastPathComponent(),
            cache: context.pluginWorkDirectoryURL,
            arguments: ["--project", projectURL.path, "--target", target.displayName]
                + configurationArgs
                + sourceArgs
        )
    }
}
#endif
