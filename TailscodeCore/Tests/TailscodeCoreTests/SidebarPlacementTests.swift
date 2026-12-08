import Foundation
import Testing

@testable import TailscodeCore

@Suite("Sidebar placement")
struct SidebarPlacementTests {
    @Test("A width survives the trip to either edge and back")
    func widthSurvivesEitherEdge() {
        let total: Int32 = 1200
        let handle: Int32 = 1
        for edge in SidebarEdge.allCases {
            let position = SidebarPlacement.position(width: 320, total: total, handle: handle, edge: edge)
            #expect(SidebarPlacement.width(position: position, total: total, handle: handle, edge: edge) == 320)
        }
        #expect(SidebarPlacement.position(width: 320, total: total, handle: handle, edge: .left) == 320)
        #expect(SidebarPlacement.position(width: 320, total: total, handle: handle, edge: .right) == 879)
    }

    @Test("The handle belongs to neither pane")
    func theHandleIsNotPartOfTheWidth() {
        let total: Int32 = 1000
        let handle: Int32 = 9
        let position = SidebarPlacement.position(width: 300, total: total, handle: handle, edge: .right)
        #expect(position == 691)
        #expect(SidebarPlacement.width(position: position, total: total, handle: handle, edge: .right) == 300)
        #expect(position + 300 + handle == total)
    }

    @Test("The chat list and the conversation keep their minimums")
    func minimumsAreHeld() {
        let total: Int32 = 1000
        let handle: Int32 = 1
        #expect(SidebarPlacement.clampedWidth(40, total: total, handle: handle, edge: .left) == 190)
        #expect(SidebarPlacement.clampedWidth(900, total: total, handle: handle, edge: .left) == 800)
        #expect(SidebarPlacement.clampedWidth(900, total: total, handle: handle, edge: .right) == 799)
        #expect(SidebarPlacement.clampedWidth(320, total: 300, handle: handle, edge: .right) == 190)
        #expect(SidebarPlacement.clampedWidth(320, total: 0, handle: handle, edge: .left) == 320)
    }
}
