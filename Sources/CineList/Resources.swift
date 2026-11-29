import Foundation
import CineCore

enum Resources {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? localized("для разработчиков")
    static let bundle: Bundle = {
        if let base = Bundle.main.resourceURL, let installed = Bundle(url: base.appendingPathComponent("CINELIST_CineList.bundle")) { return installed }
        return Bundle.module
    }()
}
