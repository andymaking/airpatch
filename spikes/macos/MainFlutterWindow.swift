import Cocoa
import FlutterMacOS

// Spike only: no signature or hash verification.
let spikeSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
let spikePatch = spikeSupport.appendingPathComponent("patch/App.framework")

func spikeLog(_ s: String) { fputs("SPIKE \(s)\n", stderr) }

/// Downloads every file listed in files.txt from localhost, written by the app itself.
func spikeFetch(_ base: String) {
  let fm = FileManager.default
  try? fm.removeItem(at: spikePatch)
  do {
    let list = try String(contentsOf: URL(string: "\(base)/files.txt")!, encoding: .utf8)
    for rel in list.split(separator: "\n").map(String.init) {
      let dest = spikePatch.appendingPathComponent("Versions/A/\(rel)")
      try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(contentsOf: URL(string: "\(base)/A/\(rel)")!).write(to: dest)
    }
    let links = [("Versions/Current", "A"), ("App", "Versions/Current/App"), ("Resources", "Versions/Current/Resources")]
    for (name, target) in links {
      try fm.createSymbolicLink(atPath: spikePatch.appendingPathComponent(name).path, withDestinationPath: target)
    }
    let bin = spikePatch.appendingPathComponent("Versions/A/App").path
    spikeLog("fetched quarantined=\(getxattr(bin, "com.apple.quarantine", nil, 0, 0, 0) >= 0)")
  } catch { spikeLog("fetch failed: \(error)") }
}

func spikeController() -> FlutterViewController {
  if let base = ProcessInfo.processInfo.environment["SPIKE_FETCH"] { spikeFetch(base) }
  guard FileManager.default.fileExists(atPath: spikePatch.path), let bundle = Bundle(url: spikePatch) else {
    spikeLog("no patch, using shipped snapshot")
    return FlutterViewController()
  }
  spikeLog("using patch bundle")
  return FlutterViewController(project: FlutterDartProject(precompiledDartBundle: bundle))
}

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = spikeController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
