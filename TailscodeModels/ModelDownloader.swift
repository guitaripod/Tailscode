import BackgroundAssets
import StoreKit

/// What the system runs to fetch the model this device paints with, which Apple hosts beside the app. The pack is on
/// demand, so nothing comes until somebody asks for it in the Studio, and the system's own defaults do the rest.
@main
struct ModelDownloader: StoreDownloaderExtension {}
