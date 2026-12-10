//
//  TokenLibrary.swift
//  Authenticator
//
//  Copyright (c) 2026 Yasusora Technologies AB
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Foundation

struct TokenTag: Codable, Equatable {
    let id: UUID
    var name: String
    /// A `TagPalette` key. Tags saved before colors existed have none and use `TagPalette.automaticKey(for:)`.
    var color: String?

    /// The palette key used to draw this tag.
    var colorKey: String {
        if let color, TagPalette.keys.contains(color) {
            return color
        }
        return TagPalette.automaticKey(for: name)
    }
}

/// The colors a tag can have. Stored by key so unknown future keys fall back safely.
enum TagPalette {
    static let keys = ["indigo", "green", "orange", "pink", "blue", "gold", "red", "slate"]

    static func displayName(for key: String) -> String {
        key == "slate" ? "Gray" : key.capitalized
    }

    /// A stable color for a tag that has not been given one.
    static func automaticKey(for name: String) -> String {
        let sum = name.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return keys[sum % keys.count]
    }
}

struct SavedTokenFilter: Codable, Equatable {
    struct Term: Codable, Equatable {
        let tagID: UUID
        let isNegated: Bool
    }

    let id: UUID
    var name: String
    /// A token matches when it satisfies every term in at least one group: terms in a group are
    /// combined with "and", and groups are combined with "or".
    var groups: [[Term]]

    /// Every term in every group.
    var allTerms: [Term] { groups.flatMap { $0 } }

    init(id: UUID, name: String, groups: [[Term]]) {
        self.id = id
        self.name = name
        self.groups = groups
    }

    init(id: UUID, name: String, terms: [Term]) {
        self.init(id: id, name: name, groups: [terms])
    }

    func matches(_ tags: Set<UUID>) -> Bool {
        groups.contains { group in
            !group.isEmpty && group.allSatisfy { tags.contains($0.tagID) != $0.isNegated }
        }
    }

    // Filters saved before groups existed have only `terms`, which becomes the single group.
    // `terms` is still written (as the first group) so older versions can read new data.
    private enum CodingKeys: String, CodingKey {
        case id, name, terms, groups
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        if let decoded = try container.decodeIfPresent([[Term]].self, forKey: .groups) {
            groups = decoded
        } else {
            groups = [try container.decode([Term].self, forKey: .terms)]
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(groups.first ?? [], forKey: .terms)
        try container.encode(groups, forKey: .groups)
    }
}

enum TokenSelection: Codable, Equatable {
    case all
    case tag(UUID)
    case filter(UUID)
}

struct TokenTagDraft {
    var selected: Set<UUID> = []
    var newNames: [String] = []
    /// Colors chosen for `newNames`, keyed by the lowercased name.
    var newColors: [String: String] = [:]

    func names(in tags: [TokenTag]) -> [String] {
        tags.filter { selected.contains($0.id) }.map(\.name) + newNames
    }
}

struct TokenLibrary: Codable, Equatable {
    var tags: [TokenTag] = []
    var filters: [SavedTokenFilter] = []
    var assignments: [Data: Set<UUID>] = [:]
    var defaultSelection: TokenSelection?
    // Optional so libraries saved before this setting existed decode; `nil` means tags are shown.
    // swiftlint:disable:next discouraged_optional_boolean
    var showsTags: Bool?

    var startingView: TokenSelection {
        let selection = defaultSelection ?? .all
        return hasView(selection) ? selection : .all
    }

    var views: [(title: String, selection: TokenSelection)] {
        [("All", .all)] + tags.map { ($0.name, .tag($0.id)) } + filters.map { ($0.name, .filter($0.id)) }
    }

    func hasView(_ selection: TokenSelection) -> Bool {
        switch selection {
        case .all:
            return true
        case .tag(let id):
            return tags.contains { $0.id == id }
        case .filter(let id):
            return filters.contains { $0.id == id }
        }
    }

    mutating func resolveTags(_ draft: TokenTagDraft) throws -> Set<UUID> {
        var ids = draft.selected
        for name in draft.newNames {
            if let tag = tags.first(where: { Self.sameName($0.name, name) }) {
                ids.insert(tag.id)
            } else {
                ids.insert(try saveTag(name: name, id: nil, color: draft.newColors[name.lowercased()]))
            }
        }
        return ids
    }

    enum Error: LocalizedError {
        case emptyName, duplicateName, reservedName, invalidFilter, unknownTag

        var errorDescription: String? {
            switch self {
            case .emptyName:
                return "Enter a name."
            case .duplicateName:
                return "That name is already in use."
            case .reservedName:
                return "All is a built-in view. Choose a different name."
            case .invalidFilter:
                return "Choose at least one tag rule."
            case .unknownTag:
                return "The filter refers to a tag that does not exist."
            }
        }
    }

    func tagIDs(for identifier: Data) -> Set<UUID> {
        assignments[identifier] ?? []
    }

    mutating func setTags(_ ids: Set<UUID>, for identifier: Data) {
        let known = ids.intersection(tags.map(\.id))
        assignments[identifier] = known.isEmpty ? nil : known
    }

    func includes(_ identifier: Data, in selection: TokenSelection) -> Bool {
        let ids = tagIDs(for: identifier)
        switch selection {
        case .all:
            return true
        case .tag(let id):
            return ids.contains(id)
        case .filter(let id):
            return filters.first { $0.id == id }?.matches(ids) ?? false
        }
    }

    @discardableResult
    mutating func saveTag(name: String, id: UUID?, color: String?) throws -> UUID {
        let validName = try Self.validName(name)
        if tags.contains(where: { $0.id != id && Self.sameName($0.name, validName) }) {
            throw Error.duplicateName
        }
        if let index = tags.firstIndex(where: { $0.id == id }) {
            tags[index].name = validName
            if let color { tags[index].color = color }
            return tags[index].id
        }
        let tag = TokenTag(id: UUID(), name: validName, color: color)
        tags.append(tag)
        return tag.id
    }

    mutating func removeTag(_ id: UUID) {
        tags.removeAll { $0.id == id }
        filters.removeAll { filter in filter.allTerms.contains { $0.tagID == id } }
        for identifier in Array(assignments.keys) {
            setTags(tagIDs(for: identifier).subtracting([id]), for: identifier)
        }
    }

    /// Saves a filter written as tag names joined by `&` (and), with groups separated by `|` (or).
    /// A leading `!` excludes a tag; names containing these characters are written as JSON strings.
    mutating func saveFilter(name: String, expression: String, id: UUID?) throws {
        let groups = try Self.split(expression, on: "|").map { group in try parseGroup(group) }
        try saveFilter(name: name, groups: groups, id: id)
    }

    private func parseGroup(_ expression: String) throws -> [SavedTokenFilter.Term] {
        try Self.split(expression, on: "&").map { term in
            var name = term.trimmingCharacters(in: .whitespacesAndNewlines)
            let negated = name.hasPrefix("!")
            if negated { name = name.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines) }
            if name.hasPrefix("\"") {
                guard let decoded = try? JSONDecoder().decode(String.self, from: Data(name.utf8)) else {
                    throw Error.invalidFilter
                }
                name = decoded
            }
            guard !name.isEmpty else { throw Error.invalidFilter }
            guard let tag = tags.first(where: { Self.sameName($0.name, name) }) else { throw Error.unknownTag }
            return SavedTokenFilter.Term(tagID: tag.id, isNegated: negated)
        }
    }

    mutating func saveFilter(name: String, terms: [SavedTokenFilter.Term], id: UUID?) throws {
        try saveFilter(name: name, groups: [terms], id: id)
    }

    mutating func saveFilter(name: String, groups: [[SavedTokenFilter.Term]], id: UUID?) throws {
        let nonEmptyGroups = groups.filter { !$0.isEmpty }
        let validName = try Self.validName(name)
        if filters.contains(where: { $0.id != id && Self.sameName($0.name, validName) }) {
            throw Error.duplicateName
        }
        if Self.sameName(validName, "All"), !filters.contains(where: { $0.id == id && Self.sameName($0.name, validName) }) {
            throw Error.reservedName
        }
        guard !nonEmptyGroups.isEmpty else { throw Error.invalidFilter }
        let knownIDs = Set(tags.map(\.id))
        guard nonEmptyGroups.joined().allSatisfy({ knownIDs.contains($0.tagID) }) else { throw Error.unknownTag }
        let filter = SavedTokenFilter(id: id ?? UUID(), name: validName, groups: nonEmptyGroups)
        if let index = filters.firstIndex(where: { $0.id == id }) {
            filters[index] = filter
        } else {
            filters.append(filter)
        }
    }

    func expression(for filter: SavedTokenFilter) -> String {
        filter.groups.map { group in
            group.compactMap { term -> String? in
                guard let name = tags.first(where: { $0.id == term.tagID })?.name else {
                    return nil
                }
                let quoted = name.contains("&") || name.contains("|") || name.contains("\"") || name.hasPrefix("!")
                let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                return (term.isNegated ? "!" : "") + (quoted ? "\"\(escaped)\"" : name)
            }
            .joined(separator: " & ")
        }
        .joined(separator: " | ")
    }

    func ruleDescription(for filter: SavedTokenFilter) -> String {
        filter.groups.map { group in
            func names(negated: Bool) -> [String] {
                group.filter { $0.isNegated == negated }.compactMap { term in tags.first { $0.id == term.tagID }?.name }
            }
            let included = names(negated: false)
            let excluded = names(negated: true)
            let parts = [
                included.isEmpty ? nil : "Include " + included.joined(separator: ", "),
                excluded.isEmpty ? nil : "Exclude " + excluded.joined(separator: ", "),
            ]
            return parts.compactMap { $0 }.joined(separator: " · ")
        }
        .joined(separator: "  or  ")
    }

    static func sameName(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private static func validName(_ text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Error.emptyName }
        return name
    }

    private static func split(_ expression: String, on separator: Character) throws -> [String] {
        var terms: [String] = []
        var term = ""
        var quoted = false
        var escaped = false
        for character in expression {
            if character == separator, !quoted {
                terms.append(term)
                term = ""
                continue
            }
            term.append(character)
            if escaped {
                escaped = false
            } else if character == "\\", quoted {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
            }
        }
        guard !quoted else { throw Error.invalidFilter }
        terms.append(term)
        return terms
    }
}
