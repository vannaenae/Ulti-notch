// CI only: announces a six-second download the way browsers do.
import Foundation
let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/holiday-photos.zip")
let progress = Progress(parent: nil, userInfo: [.fileOperationKindKey: Progress.FileOperationKind.downloading, .fileURLKey: url])
progress.kind = .file
progress.totalUnitCount = 60
progress.publish()
for step in 1...60 {
    progress.completedUnitCount = Int64(step)
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
}
progress.unpublish()
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
