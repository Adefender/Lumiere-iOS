import QuartzCore

/// The layer mpv draws into, with two workarounds that MPVKit's demo app documents.
final class VideoLayer: CAMetalLayer {
    // MoltenVK sets 1x1 for a moment to finish a frame, which flickers and can stay (mpv pull request 13651).
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } }
    }

    // The screen's HDR mode only changes from the main thread.
    override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread { super.wantsExtendedDynamicRangeContent = newValue }
            else { DispatchQueue.main.async { super.wantsExtendedDynamicRangeContent = newValue } }
        }
    }
}
