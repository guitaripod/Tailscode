import UIKit

/// Where a picture goes from the viewer: another app, the photo library or the pasteboard.
extension ImageViewerViewController {
    func share() {
        guard let payload = currentPayload else { return }
        let item: Any = ImageExport.temporaryFile(payload) ?? payload.image
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = bottomBar
        sheet.popoverPresentationController?.sourceRect = bottomBar.bounds
        present(sheet, animated: true)
    }

    func save() {
        guard let payload = currentPayload else { return }
        Theme.Haptics.tap()
        Task { [weak self] in
            let outcome = await ImageExport.saveToPhotos(payload)
            guard let self else { return }
            switch outcome {
            case .saved:
                Theme.Haptics.success()
                self.flashSaved()
                self.toast(String(localized: "Saved to Photos"))
            case .denied:
                Theme.Haptics.warning()
                self.presentPhotoAccessAlert()
            case .failed:
                Theme.Haptics.error()
                self.toast(String(localized: "Couldn't save to Photos"))
            }
        }
    }

    func copyImage() {
        guard let payload = currentPayload else { return }
        ImageExport.copy(payload)
        Theme.Haptics.success()
        toast(String(localized: "Copied"))
    }

    /// The save button becomes the outcome for a moment: a checkmark says the
    /// picture landed without a banner having to say it.
    private func flashSaved() {
        saveButton.setImage(Self.symbol("checkmark"), for: .normal)
        saveButton.tintColor = Theme.Color.success
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard let self else { return }
            self.saveButton.setImage(Self.symbol("arrow.down.to.line"), for: .normal)
            self.saveButton.tintColor = .white
        }
    }

    private func presentPhotoAccessAlert() {
        let alert = UIAlertController(
            title: String(localized: "Photos access is off"),
            message: String(
                localized: "Tailscode needs permission to add pictures to your photo library."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Not Now"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: String(localized: "Open Settings"), style: .default) { _ in
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            })
        present(alert, animated: true)
    }
}
