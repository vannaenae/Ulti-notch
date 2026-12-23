/// Which of the two builds this is. The App Store one runs in Apple's sandbox and leaves out
/// everything that needs private API or control of other apps. See docs/APP_STORE.md.
public enum Edition {
    #if APP_STORE
    public static let isAppStore = true
    #else
    public static let isAppStore = false
    #endif
}
