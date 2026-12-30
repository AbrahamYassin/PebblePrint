import Foundation
import PebbleProtocol

func usage() {
    print("""
    pebble-cli (offline protocol tools)

    Usage:
      pebble-cli protocol-demo <output.bin>
      pebble-cli simulate <input.bin>

    These commands never open USB and never print a card.
    """)
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count == 2 else {
        usage()
        exit(64)
    }

    let operation = arguments[0]
    let path = URL(fileURLWithPath: arguments[1])

    switch operation {
    case "protocol-demo":
        let blankFrame = try PebbleMonochromeFrame(
            bytes: Data(repeating: 0, count: PebbleMonochromeFrame.byteCount)
        )
        let job = PebbleJob.monochrome(frame: blankFrame)
        try job.data.write(to: path, options: .atomic)
        print("[OFFLINE] Wrote \(job.data.count) bytes to \(path.path)")
        print("[OFFLINE] No USB device was opened; no card was printed.")

    case "simulate":
        let stream = try Data(contentsOf: path)
        let summary = try PebbleOfflineSimulator.inspectMonochromeJob(stream)
        print("[SIMULATOR] Valid single-sided K-panel job")
        print("[SIMULATOR] Bitmap: \(summary.bitmapBytes) bytes (\(PebbleMonochromeFrame.width)x\(PebbleMonochromeFrame.height))")
        print("[SIMULATOR] Trailing padding: \(summary.trailingPaddingBytes) bytes")
        print("[SIMULATOR] No USB device was opened; no card was printed.")

    default:
        usage()
        exit(64)
    }
} catch {
    fputs("pebble-cli: \(error.localizedDescription)\n", stderr)
    exit(1)
}
