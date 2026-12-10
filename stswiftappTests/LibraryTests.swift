import Foundation
import SwiftUI
import Testing
@testable import stswiftapp

@MainActor
struct LibraryColorTests {
    @Test func parsesHex() throws {
        let short = try #require(CSSColor(css: "#f80"))
        #expect(short.hex == "#ff8800")
        let long = try #require(CSSColor(css: "#12AB34"))
        #expect(long.hex == "#12ab34")
        let withAlpha = try #require(CSSColor(css: "#11223380"))
        #expect(abs(withAlpha.alpha - 128.0 / 255) < 0.001)
        #expect(withAlpha.hex == "#11223380")
    }

    @Test func parsesRGBFunctions() throws {
        #expect(CSSColor(css: "rgb(255, 0, 128)")?.hex == "#ff0080")
        #expect(CSSColor(css: " RGB(0 0 255) ")?.hex == "#0000ff")
        let rgba = try #require(CSSColor(css: "rgba(10, 20, 30, 0.5)"))
        #expect(rgba.alpha == 0.5)
        #expect(rgba.hex == "#0a141e80")
        #expect(CSSColor(css: "rgba(10, 20, 30, 1)")?.hex == "#0a141e")
    }

    @Test func rejectsInvalid() {
        for text in ["", "  ", "red", "#", "#12", "#12345", "#gggggg", "rgb(1,2)", "rgb(a,b,c)", "hsl(1,2%,3%)", "rgb(1,2,3"] {
            #expect(CSSColor(css: text) == nil, "\(text)")
            #expect(Color(css: text) == nil, "\(text)")
        }
    }

    @Test func colorRoundTrip() throws {
        for hex in ["#000000", "#ffffff", "#336699", "#ff000080", "#12345678"] {
            let color = try #require(Color(css: hex))
            #expect(color.cssHex == hex)
        }
    }

    @Test func darkTextOnLightBackgrounds() throws {
        #expect(try #require(CSSColor(css: "#ffffff")).prefersDarkText)
        #expect(!(try #require(CSSColor(css: "#000080")).prefersDarkText))
    }
}

@MainActor
struct LibraryFilterTests {
    private func make(_ name: String, avatar: String? = nil, fav: Bool = false, creator: String = "",
                      notes: String = "", added: Double? = nil, chatted: Double? = nil, chatSize: Int? = nil) -> STCharacter {
        STCharacter(
            name: name, description: "", personality: "", scenario: "", firstMes: "", mesExample: "",
            creatorNotes: notes, systemPrompt: "", postHistoryInstructions: "", alternateGreetings: [],
            tags: [], creator: creator, characterVersion: "", talkativeness: 0.5, fav: fav, createDate: nil,
            avatar: avatar ?? "\(name).png", dateAdded: added, dateLastChat: chatted, chatSize: chatSize,
            dataSize: nil, spec: nil, specVersion: nil
        )
    }

    private let tags = [STTag(id: "t1", name: "Fantasy"), STTag(id: "t2", name: "Sci-fi"), STTag(id: "t3", name: "Cozy")]

    private func names(_ list: [STCharacter]) -> [String] { list.map(\.name) }

    private func run(_ chars: [STCharacter], map: [String: [String]] = [:], filter: CharacterLibraryFilter = .init(),
                     sort: CharacterSortOption = .nameAscending, favoritesFirst: Bool = false) -> [STCharacter] {
        CharacterLibraryQuery.apply(to: chars, tags: tags, tagMap: map, filter: filter, sort: sort, favoritesFirst: favoritesFirst)
    }

    @Test func sortsByName() {
        let chars = [make("bob"), make("Alice"), make("carl"), make("item 10"), make("item 2")]
        #expect(names(run(chars)) == ["Alice", "bob", "carl", "item 2", "item 10"])
        #expect(names(run(chars, sort: .nameDescending)) == ["item 10", "item 2", "carl", "bob", "Alice"])
    }

    @Test func sortsByDates() {
        let chars = [
            make("A", added: 1, chatted: 30, chatSize: 5), make("B", added: 3, chatted: nil, chatSize: 50),
            make("C", added: 2, chatted: 10, chatSize: nil),
        ]
        #expect(names(run(chars, sort: .newest)) == ["B", "C", "A"])
        #expect(names(run(chars, sort: .oldest)) == ["A", "C", "B"])
        #expect(names(run(chars, sort: .recentlyChatted)) == ["A", "C", "B"])
        #expect(names(run(chars, sort: .mostChatted)) == ["B", "A", "C"])
    }

    @Test func favoritesFirstKeepsOrder() {
        let chars = [make("A"), make("B", fav: true), make("C"), make("D", fav: true)]
        #expect(names(run(chars, favoritesFirst: true)) == ["B", "D", "A", "C"])
        #expect(names(run(chars, sort: .nameDescending, favoritesFirst: true)) == ["D", "B", "C", "A"])
    }

    @Test func favoritesOnly() {
        let chars = [make("A"), make("B", fav: true)]
        var filter = CharacterLibraryFilter()
        filter.favoritesOnly = true
        #expect(names(run(chars, filter: filter)) == ["B"])
    }

    @Test func searchMatchesNameCreatorNotesAndTagNames() {
        let chars = [
            make("Alice", creator: "Zed"), make("Bob", notes: "Loves dragons\nmore"),
            make("Carl"), make("Dana"),
        ]
        let map = ["Carl.png": ["t2"]]
        func search(_ text: String) -> [String] {
            var f = CharacterLibraryFilter(); f.searchText = text
            return names(run(chars, map: map, filter: f))
        }
        #expect(search("ali") == ["Alice"])
        #expect(search("zed") == ["Alice"])
        #expect(search("DRAGON") == ["Bob"])
        #expect(search("sci") == ["Carl"])
        #expect(search("nothing").isEmpty)
        #expect(search("  ") .count == 4)
    }

    @Test func includeExcludeAndUntagged() {
        let chars = [make("A"), make("B"), make("C"), make("D")]
        let map = ["A.png": ["t1"], "B.png": ["t1", "t2"], "C.png": ["t2"]]

        var f = CharacterLibraryFilter()
        f.tagStates = ["t1": .include]
        #expect(names(run(chars, map: map, filter: f)) == ["A", "B"])

        f.tagStates = ["t1": .include, "t2": .include]
        #expect(names(run(chars, map: map, filter: f)) == ["A", "B", "C"])
        f.matchAllTags = true
        #expect(names(run(chars, map: map, filter: f)) == ["B"])

        f = CharacterLibraryFilter()
        f.tagStates = ["t2": .exclude]
        #expect(names(run(chars, map: map, filter: f)) == ["A", "D"])

        f = CharacterLibraryFilter()
        f.tagStates = ["t1": .include, "t2": .exclude]
        #expect(names(run(chars, map: map, filter: f)) == ["A"])

        f = CharacterLibraryFilter()
        f.untaggedOnly = true
        #expect(names(run(chars, map: map, filter: f)) == ["D"])
    }

    @Test func unknownTagIDsAreIgnored() {
        let chars = [make("A")]
        var f = CharacterLibraryFilter()
        f.untaggedOnly = true
        #expect(names(run(chars, map: ["A.png": ["gone"]], filter: f)) == ["A"])
    }

    @Test func tagStateCycle() {
        var f = CharacterLibraryFilter()
        #expect(!f.isActive)
        f.cycle(tag: "t1"); #expect(f.state(of: "t1") == .include); #expect(f.isActive)
        f.cycle(tag: "t1"); #expect(f.state(of: "t1") == .exclude)
        f.cycle(tag: "t1"); #expect(f.state(of: "t1") == nil); #expect(!f.isActive)
    }

    @Test func untaggedAndIncludeAreExclusive() {
        var f = CharacterLibraryFilter()
        f.cycle(tag: "t1")
        f.cycle(tag: "t2"); f.cycle(tag: "t2")   // t2 excluded
        f.toggleUntagged()
        #expect(f.untaggedOnly)
        #expect(f.state(of: "t1") == nil)
        #expect(f.state(of: "t2") == .exclude)
        f.cycle(tag: "t3")
        #expect(!f.untaggedOnly)
    }

    @Test func clearKeepsSearch() {
        var f = CharacterLibraryFilter()
        f.searchText = "x"; f.favoritesOnly = true; f.cycle(tag: "t1"); f.toggleUntagged()
        f.clear()
        #expect(!f.isActive)
        #expect(f.searchText == "x")
    }

    @Test func subtitle() {
        #expect(CharacterLibraryQuery.subtitle(for: make("A", creator: "Me", notes: "\n  First line \nSecond")) == "First line")
        #expect(CharacterLibraryQuery.subtitle(for: make("A", creator: "Me")) == "by Me")
        #expect(CharacterLibraryQuery.subtitle(for: make("A")) == nil)
    }

    @Test func usageCounts() {
        let chars = [make("A"), make("B")]
        let counts = CharacterLibraryQuery.usageCounts(
            characters: chars, tagMap: ["A.png": ["t1", "t2"], "B.png": ["t1"], "Gone.png": ["t1"]]
        )
        #expect(counts["t1"] == 2)
        #expect(counts["t2"] == 1)
        #expect(counts["t3"] == nil)
    }
}
