//
//  TableDiff.swift
//  Authenticator
//
//  Copyright (c) 2015-2026 Authenticator authors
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

protocol Identifiable {
    func hasSameIdentity(as other: Self) -> Bool
}

enum Change<Index> {
    case insert(index: Index)
    case update(oldIndex: Index, newIndex: Index)
    case delete(index: Index)

    func map<Other>(_ transform: (Index) -> Other) -> Change<Other> {
        switch self {
        case let .insert(index):
            return .insert(index: transform(index))
        case let .update(oldIndex, newIndex):
            return .update(oldIndex: transform(oldIndex), newIndex: transform(newIndex))
        case let .delete(index):
            return .delete(index: transform(index))
        }
    }
}

func changesFrom<T: Identifiable>(_ oldItems: [T], to newItems: [T]) -> [Change<Int>] {
    return changes(
        from: oldItems,
        to: newItems,
        hasSameIdentity: { $0.hasSameIdentity(as: $1) },
        isEqual: { (_, _) in false }
    )
}

func changesFrom<T: Identifiable>(_ oldItems: [T], to newItems: [T]) -> [Change<Int>] where T: Equatable {
    return changes(
        from: oldItems,
        to: newItems,
        hasSameIdentity: { $0.hasSameIdentity(as: $1) },
        isEqual: ==
    )
}

// Diff algorithm from the Eugene Myers' paper "An O(ND) Difference Algorithm and Its Variations"
/// One change in an edit path. Paths share their earlier steps, so extending a path doesn't copy it.
private final class ChangePath {
    let change: Change<Int>
    let previous: ChangePath?

    init(_ change: Change<Int>, after previous: ChangePath?) {
        self.change = change
        self.previous = previous
    }

    static func changes(endingWith path: ChangePath?) -> [Change<Int>] {
        var changes: [Change<Int>] = []
        var step = path
        while let current = step {
            changes.append(current.change)
            step = current.previous
        }
        return changes.reversed()
    }
}

private func changes<T>(from oldItems: [T], to newItems: [T], hasSameIdentity: (T, T) -> Bool, isEqual: (T, T) -> Bool) -> [Change<Int>] {
    let MAX = oldItems.count + newItems.count
    guard MAX > 0 else {
        return []
    }
    let numDiagonals = (2 * MAX) + 1
    var V: [Int] = Array(repeating: 0, count: numDiagonals)
    // The furthest-reaching path on each diagonal. Each step links to its predecessor instead of copying an array of
    // all previous changes, which keeps the diff at O((N+M)D) instead of O((N+M)D²).
    var pathInDiagonal: [ChangePath?] = Array(repeating: nil, count: numDiagonals)
    for D in 0...MAX {
        for k in stride(from: -D, through: D, by: 2) {
            var x: Int
            var path: ChangePath?
            if D == 0 {
                x = 0
                path = nil
            } else
            if k == -D || (k != D && V[(k - 1) + MAX] < V[(k + 1) + MAX]) {
                x = V[(k + 1) + MAX]
                path = ChangePath(.insert(index: (x - k) - 1), after: pathInDiagonal[(k + 1) + MAX])
            } else {
                x = V[(k - 1) + MAX] + 1
                path = ChangePath(.delete(index: x - 1), after: pathInDiagonal[(k - 1) + MAX])
            }
            var y = x - k
            while x < oldItems.count && y < newItems.count
                && hasSameIdentity(oldItems[x], newItems[y]) {
                    if !isEqual(oldItems[x], newItems[y]) {
                        path = ChangePath(.update(oldIndex: x, newIndex: y), after: path)
                    }
                    (x, y) = (x + 1, y + 1)
            }
            V[k + MAX] = x
            pathInDiagonal[k + MAX] = path
            if x >= oldItems.count && y >= newItems.count {
                return ChangePath.changes(endingWith: path)
            }
        }
    }
    // With MAX = oldItems.count + newItems.count, a solution must be found by the above algorithm
    // but here's a delete-and-insert-everything fallback, just in case.
    return oldItems.indices.map({ .delete(index: $0) })
        + newItems.indices.map({ .insert(index: $0) })
}
