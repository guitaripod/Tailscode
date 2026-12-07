import CodingAgentKit
import TailscodeCore
import UIKit

extension SessionListViewController {
    /// The card of what shipped, between the list's status and its rows: it takes no room until
    /// typed words find a commit.
    func configureShippedPeek() {
        shippedPeek.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(shippedPeek)
        NSLayoutConstraint.activate([
            shippedPeek.topAnchor.constraint(equalTo: unreachableLabel.bottomAnchor),
            shippedPeek.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            shippedPeek.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        shippedPeek.onShownChange = { [weak self] _ in self?.reconsiderEmptyState() }
        shippedPeek.onOpen = { [weak self] profileID, sessionID in
            self?.openShipped(profileID: profileID, sessionID: sessionID)
        }
        shippedPeek.onMore = { [weak self] in
            guard let self else { return }
            self.searchBarSearchButtonClicked(self.searchController.searchBar)
        }
        shippedPeek.onOffer = { [weak self] yes in
            if yes { self?.shippedLive?.accept() } else { self?.shippedLive?.decline() }
        }
        shippedPeek.onInvite = { [weak self] yes in
            if yes { YourModelSetupViewController.present() } else { self?.shippedLive?.declineInvite() }
        }
    }

    func makeShippedLive() -> ShippedLive {
        let sources = viewModel.servers.compactMap { profile in
            viewModel.backend(forProfileID: profile.id).map {
                ShippedSearch.Source(
                    profileID: profile.id,
                    name: ServerLabel.display(name: profile.name, backend: profile.backend), backend: $0)
            }
        }
        let places = YourModelSurvey.places(
            profiles: ConnectionController.shared.profiles, painting: ImageGenDoor.current().endpoint,
            thisDevice: false)
        return ShippedLive(
            sources: { sources }, places: { places },
            deliver: { [weak self] face in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.showShippedFace(face) } }
            })
    }

    /// The words in the search field changed: the card follows them, unless the calendar or the
    /// archive is what the list is showing. The servers and the places to look for a model are
    /// read when the field is entered, so a keystroke reads nothing of the list's.
    func followShipped(_ text: String) {
        guard calendarFocus == nil, searchController.isActive else {
            shippedLive?.stop()
            return
        }
        if shippedLive == nil { shippedLive = makeShippedLive() }
        shippedLive?.type(text)
    }

    func leaveShipped() {
        shippedLive?.stop()
        shippedLive = nil
        shippedPeek.hide()
    }

    private func showShippedFace(_ face: ShippedLive.Face) {
        guard let shippedLive, shippedLive.isCurrent(face), searchController.isActive else { return }
        shippedPeek.show(face, namesServer: Set(viewModel.servers.map(\.id)).count > 1)
    }

    /// A commit's chat, opened from the card: the search is let go, as a chosen result lets go
    /// of it everywhere else, and the chat opens as a row's would.
    private func openShipped(profileID: String, sessionID: String) {
        guard let entry = viewModel.entries.first(where: {
            $0.profileID == profileID && $0.session.id == sessionID
        }) else {
            openSearchResult(profileID: profileID, sessionID: sessionID)
            return
        }
        searchController.isActive = false
        SessionSeenStore.markSeen(entry.session.id)
        openChat(for: entry)
    }

    /// One state of the card drawn with nothing real in it, for a picture and a check.
    func stageShippedPeek(_ state: ShippedDemo.State) {
        searchController.isActive = true
        searchController.searchBar.text = ShippedDemo.query
        shippedLive?.stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated {
                self?.shippedPeek.show(ShippedDemo.face(state), namesServer: true)
            }
        }
    }
}
