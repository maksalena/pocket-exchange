import Foundation

/// App facts shown to the user. The display name comes from `CFBundleDisplayName`, so renaming
/// the app is a one-line change in project.yml.
public enum AppInfo {
    public static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "PocketExchange"
    }
}
