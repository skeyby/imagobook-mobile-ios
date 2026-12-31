"""Prepare a simulator-only copy of ImagoBook for screenshots."""
import shutil
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
work = Path(sys.argv[1])
work.mkdir()
for name in ("App", "Sources", "Localization", "ImagoBook.xcodeproj"):
    shutil.copytree(root / name, work / name, ignore=shutil.ignore_patterns("xcuserdata", ".DS_Store"))


def replace(path, before, after):
    file = work / path
    text = file.read_text()
    if text.count(before) != 1:
        raise ValueError(f"Update the demo for changes in {path}")
    file.write_text(text.replace(before, after))


bundle = "it.brancatelli.imagobook.mobile"
for name in ("ImagoBook.xcodeproj/project.pbxproj", "App/ImagoBook.xcconfig",
             "App/Info.plist", "App/TV/Info.plist",
             "App/KeychainStore.swift", "Sources/OpenBookCore/OAuth.swift"):
    path = work / name
    text = path.read_text()
    if bundle not in text:
        raise ValueError(f"Check demo bundle identifier in {name}")
    path.write_text(text.replace(bundle, bundle + ".storeproofs"))

replace("App/AppStore.swift", """        do {
            if UserDefaults.standard.bool(forKey: Self.cleanupPending) {
                try clearDeletedCredentials()
            } else {
                credentials = try keychain.load()
            }
        } catch { errorMessage = error.localizedDescription }""", r"""        #if DEBUG && targetEnvironment(simulator)
        let port = ProcessInfo.processInfo.environment["DEMO_PORT"]!
        let data = Data(#"{"access_token":"\#(UUID().uuidString)","token_type":"Bearer","expires_in":3600}"#.utf8)
        let token = try! JSONDecoder().decode(TokenResponse.self, from: data)
        credentials = try! Credentials(instance: Instance("http://127.0.0.1:\(port)"), clientID: "demo", token: token)
        #else
        #error("Screenshot project requires the Debug simulator configuration")
        #endif""")

anchor = "            if store.account.person == nil && store.account.errorMessage == nil { await loadAccount() }"
replace("App/PhotoTimelineView.swift", anchor, """            let args = ProcessInfo.processInfo.arguments
            if args.contains("compose") { composing = true }
            if args.contains("detail") {
                for _ in 0..<50 {
                    if let first = feed.posts.first {
                        openPost(first, 0, nil)
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
""" + anchor)

replace("App/PhotoComposerView.swift", "    @State private var draft: PostComposer?", """    @State private var draft: PostComposer? = {
        let url = Bundle.main.url(forResource: "sample", withExtension: "jpg")!
        let file = try! DraftMediaFile(copying: url, mimeType: "image/jpeg")
        return PostComposer(file: file, api: APIClient(), generator: .init(platform: .iOS, version: nil))
    }()""")
