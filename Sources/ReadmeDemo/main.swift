import Foundation

// `swift run ReadmeDemo OUTDIR`: writes the README animation's frames as OUTDIR/frame-NN.svg and
// their durations in milliseconds, one per line, as OUTDIR/durations.txt
// (see scripts/readme_media.sh, which turns them into docs/images/demo.webp).
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 1, let dir = arguments.first else {
    FileHandle.standardError.write(Data("usage: ReadmeDemo OUTDIR\n".utf8))
    exit(2)
}
let frames = Story.readme().frames
do {
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (i, svg) in Animation.stills(frames).enumerated() {
        try svg.write(toFile: "\(dir)/frame-\(String(format: "%02d", i)).svg", atomically: true, encoding: .utf8)
    }
    let durations = frames.map { "\($0.milliseconds)\n" }.joined()
    try durations.write(toFile: "\(dir)/durations.txt", atomically: true, encoding: .utf8)
} catch {
    FileHandle.standardError.write(Data("ReadmeDemo: \(error.localizedDescription)\n".utf8))
    exit(1)
}
