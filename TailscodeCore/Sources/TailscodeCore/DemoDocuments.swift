import Foundation

/// The documents the demo world's machines hold, so the reader has something to open there.
enum DemoDocuments {
    static let notesPath = "/home/demo/dev/acme-api/docs/releases/v2.3.md"

    static let homelab = [
        notesPath: releaseNotes, "/home/demo/notes.md": notes, "/home/demo/dev/acme-api/README.md": readme("acme-api", "Go"),
    ]

    static let studio = ["/Users/demo/notes.md": notes, "/Users/demo/dev/pulse-server/README.md": readme("pulse-server", "Swift")]

    private static let releaseNotes = """
        # v2.3: faster feeds, calmer nights

        The feed opens **2.1× faster** on a cold start, and nobody is woken by a push at 3 am in another time zone.

        > [!TIP]
        > Ship the API first. The apps read the new fields and ignore them when they are missing.

        ## Highlights

        | Change | Pull request | Who sees it |
        |---|---:|---|
        | Query batching on the feed | #482 | Everyone |
        | Quiet hours across time zones | #476 | Push users |
        | CSV export | #469 | Workspace admins |

        ## Fixes

        - Avatar cache no longer grows unbounded (#488)
        - Deep links open the right tab after a cold launch (#471)

        ## Before the release

        - [x] Migration rehearsed on a copy of production
        - [x] Feed latency compared with v2.2
        - [ ] Status page note scheduled

        ## Rolling back

        1. Turn batching off. It is a flag, so no deploy is needed.

           ```sh
           acmectl flags set feed.batching off
           ```

        2. Deploy the previous tag.

           ```sh
           acmectl deploy v2.2.4 --wait
           ```

        3. Leave the migration in place. v2.2 ignores the new column.
        """

    private static let notes = """
        # Notes

        - [ ] Renew the domain before the 14th
        - [ ] Ask about the desk lamp
        - [x] Back up the photo drive

        ## Ideas

        A weekly page that says what the agents did while I slept.
        """

    private static func readme(_ name: String, _ language: String) -> String {
        """
        # \(name)

        The \(language) service behind the app.

        ## Run it

        ```sh
        make run
        ```

        ## Test it

        ```sh
        make test
        ```

        The tests need no network and finish in under a minute.
        """
    }
}
