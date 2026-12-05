import Foundation

// `swift run ReadmeDemo OUT.svg`: draws the README animation (see scripts/readme_media.sh).
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 1, let path = arguments.first else {
    FileHandle.standardError.write(Data("usage: ReadmeDemo OUT.svg\n".utf8))
    exit(2)
}
let svg = Animation.svg(Story.readme().frames)
do {
    try svg.write(toFile: path, atomically: true, encoding: .utf8)
} catch {
    FileHandle.standardError.write(Data("ReadmeDemo: \(error.localizedDescription)\n".utf8))
    exit(1)
}
