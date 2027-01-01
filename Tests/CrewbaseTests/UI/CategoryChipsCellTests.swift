import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct CategoryChipsCellTests {
    @Test func showsEveryCategoryInAHorizontalScrollViewWithoutTruncation() throws {
        let categories = ["Outdoor", "Photography", "Social", "Narrative"]
        let cell = CategoryChipsCell(categories: categories)
        let scrollView = try cell.inspect().find(ViewType.ScrollView.self)

        #expect(try scrollView.axes() == .horizontal)
        #expect(try scrollView.showsIndicators() == false)
        let texts = try scrollView.findAll(ViewType.Text.self).map { try $0.string() }
        #expect(texts == categories)
        #expect(try cell.inspect().findAll(where: {
            try $0.accessibilityIdentifier() == "categoryOverflowChevron"
        }).isEmpty)
    }

    @Test func showsATrailingChevronWhenCategoriesOverflow() throws {
        let cell = CategoryChipsCell(categories: ["Outdoor", "Photography", "Social"], overflowOverride: true)

        #expect(try !cell.inspect().findAll(where: {
            try $0.accessibilityIdentifier() == "categoryOverflowChevron"
        }).isEmpty)
    }

    @Test func hidesTheChevronWhenAllCategoriesFit() throws {
        let cell = CategoryChipsCell(categories: ["Outdoor"], overflowOverride: false)

        #expect(try cell.inspect().findAll(where: {
            try $0.accessibilityIdentifier() == "categoryOverflowChevron"
        }).isEmpty)
    }

    @Test func hidesTheChevronWhenTheTrailingEndIsRevealed() throws {
        let cell = CategoryChipsCell(
            categories: ["Outdoor", "Photography", "Social"],
            overflowOverride: true,
            trailingOverflowOverride: false
        )

        #expect(try cell.inspect().findAll(where: {
            try $0.accessibilityIdentifier() == "categoryOverflowChevron"
        }).isEmpty)
    }

    @Test func trailingOverflowTracksWhetherTheLastCategoryIsVisible() {
        #expect(!CategoryChipsCell.trailingEndRevealed(
            contentOffsetX: 0,
            viewportWidth: 120,
            contentWidth: 300
        ))
        #expect(!CategoryChipsCell.trailingEndRevealed(
            contentOffsetX: 179,
            viewportWidth: 120,
            contentWidth: 300
        ))
        #expect(CategoryChipsCell.trailingEndRevealed(
            contentOffsetX: 180,
            viewportWidth: 120,
            contentWidth: 300
        ))
        #expect(CategoryChipsCell.trailingEndRevealed(
            contentOffsetX: 200,
            viewportWidth: 120,
            contentWidth: 300
        ))
    }

    @Test func emptyCategoriesShowAPlaceholder() throws {
        let cell = CategoryChipsCell(categories: [])

        #expect(try cell.inspect().find(ViewType.Text.self).string() == "—")
    }

    @Test func emptyStyleChipsAlsoShowAPlaceholder() throws {
        #expect(try StyleChipsView(styles: []).inspect().find(ViewType.Text.self).string() == "—")
    }
}
