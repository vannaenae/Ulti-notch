// CI only: a tiny app that plays silence and publishes a song, like a browser tab does.
// Prints each remote command it receives, so the test can check controls too.
import AppKit
import AVFoundation
import MediaPlayer

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let engine = AVAudioEngine()
let source = AVAudioSourceNode { _, _, _, buffers in
    for buffer in UnsafeMutableAudioBufferListPointer(buffers) { memset(buffer.mData, 0, Int(buffer.mDataByteSize)) }
    return noErr
}
engine.attach(source)
engine.connect(source, to: engine.mainMixerNode, format: nil)
try? engine.start()

let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
    NSGradient(colors: [.systemTeal, .systemBlue, .systemIndigo])?.draw(in: rect, angle: 70)
    return true
}
let center = MPNowPlayingInfoCenter.default()
let commands = MPRemoteCommandCenter.shared()
func say(_ s: String) { print(s); fflush(stdout) }
for (name, command) in [("toggle", commands.togglePlayPauseCommand), ("play", commands.playCommand), ("pause", commands.pauseCommand), ("next", commands.nextTrackCommand)] {
    command.addTarget { _ in say("command \(name)"); return .success }
}
// Optional: title, artist, length, position.
let args = CommandLine.arguments
center.nowPlayingInfo = [
    MPMediaItemPropertyTitle: args.count > 4 ? args[1] : "Bridge Test Song", MPMediaItemPropertyArtist: args.count > 4 ? args[2] : "CI Orchestra",
    MPMediaItemPropertyPlaybackDuration: args.count > 4 ? Double(args[3])! : 240.0,
    MPNowPlayingInfoPropertyElapsedPlaybackTime: args.count > 4 ? Double(args[4])! : 60.0, MPNowPlayingInfoPropertyPlaybackRate: 1.0,
    MPMediaItemPropertyArtwork: MPMediaItemArtwork(boundsSize: art.size) { _ in art },
]
center.playbackState = .playing
say("published, engine running: \(engine.isRunning)")
app.run()
