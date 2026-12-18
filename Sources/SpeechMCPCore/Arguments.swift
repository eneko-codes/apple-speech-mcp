import Foundation

public final class Arguments {
    private let values: [String: Value]

    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?) {
        self.values = values ?? [:]
    }

    public func allowOnly(_ allowed: [String]) throws {
        guard let unknown = values.keys.sorted().first(where: { !allowed.contains($0) }) else {
            return
        }
        throw ToolError.badArgument(
            name: ToolStandard.echo(unknown),
            reason: allowed.isEmpty
                ? "this tool takes no arguments"
                : "this tool has no such argument. Allowed: " + allowed.sorted().joined(separator: ", "))
    }

    public func has(_ name: String) -> Bool {
        given(name) != nil
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    private func wholeNumber(_ name: String) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return number
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: name, reason: "it is empty")
        }
        return trimmed
    }

    public func requiredString(_ name: String) throws -> String {
        guard let text = try optionalString(name) else { throw ToolError.missingArgument(name) }
        return text
    }

    public func expectedName() throws -> String {
        guard let raw = given("expected_name") else { throw ToolError.missingArgument("expected_name") }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: "expected_name", reason: "text was expected")
        }
        return text
    }

    public func requireConfirmation(effect: String) throws {
        guard try bool("confirm", default: false) else {
            throw ToolError.confirmationRequired(effect: effect)
        }
    }

    public func bool(_ name: String, default fallback: Bool) throws -> Bool {
        guard let raw = given(name) else { return fallback }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    public func choice(_ name: String, among allowed: [String]) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue, allowed.contains(text) else {
            throw ToolError.badArgument(
                name: name, reason: "one of " + allowed.joined(separator: ", ") + " was expected")
        }
        return text
    }

    public func requiredChoice(_ name: String, among allowed: [String]) throws -> String {
        guard let text = try choice(name, among: allowed) else { throw ToolError.missingArgument(name) }
        return text
    }

    public func choices(_ name: String, among allowed: [String]) throws -> [String] {
        guard let raw = given(name) else { return [] }
        guard let entries = raw.arrayValue else {
            throw ToolError.badArgument(
                name: name, reason: "an array with entries among " + allowed.joined(separator: ", ") + " was expected")
        }
        var chosen: [String] = []
        for entry in entries {
            guard let text = entry.stringValue, allowed.contains(text) else {
                throw ToolError.badArgument(
                    name: name, reason: "entries must be among " + allowed.joined(separator: ", "))
            }
            if !chosen.contains(text) { chosen.append(text) }
        }
        return chosen
    }

    public func stringArray(_ name: String, longest: Int) throws -> [String] {
        guard let raw = given(name) else { return [] }
        guard let entries = raw.arrayValue else {
            throw ToolError.badArgument(name: name, reason: "an array of strings was expected")
        }
        let strings = try entries.map { entry -> String in
            guard let text = entry.stringValue else {
                throw ToolError.badArgument(name: name, reason: "an array of strings was expected")
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard strings.count <= longest else {
            throw ToolError.badArgument(
                name: name, reason: "it holds \(strings.count) entries and at most \(longest) are accepted")
        }
        return strings
    }

    public func objectArray(_ name: String, longest: Int) throws -> [[String: Value]] {
        guard let raw = given(name) else { return [] }
        guard let entries = raw.arrayValue else {
            throw ToolError.badArgument(name: name, reason: "an array of objects was expected")
        }
        guard entries.count <= longest else {
            throw ToolError.badArgument(
                name: name, reason: "it holds \(entries.count) entries and at most \(longest) are accepted")
        }
        return try entries.map { entry in
            guard let object = entry.objectValue else {
                throw ToolError.badArgument(name: name, reason: "an array of objects was expected")
            }
            return object
        }
    }

    public func stringArrayMap(_ name: String, longest: Int, longestList: Int) throws -> [String: [String]] {
        guard let raw = given(name) else { return [:] }
        guard let object = raw.objectValue else {
            throw ToolError.badArgument(name: name, reason: "an object of string arrays was expected")
        }
        guard object.count <= longest else {
            throw ToolError.badArgument(
                name: name, reason: "it holds \(object.count) entries and at most \(longest) are accepted")
        }
        var map: [String: [String]] = [:]
        for (key, value) in object {
            guard let list = value.arrayValue, list.count <= longestList else {
                throw ToolError.badArgument(
                    name: name, reason: "'\(ToolStandard.echo(key))' must be an array of at most \(longestList) strings")
            }
            map[key] = try list.map { entry in
                guard let text = entry.stringValue else {
                    throw ToolError.badArgument(
                        name: name, reason: "'\(ToolStandard.echo(key))' must be an array of strings")
                }
                return text
            }
        }
        return map
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let number = try wholeNumber(name) else { return fallback }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func clamped(_ value: Int, to range: ClosedRange<Int>, argument: String) -> Int {
        ToolStandard.clamp(value, to: range, argument: argument, notices: &notices)
    }

    public func clampedEach(_ values: [Int], to range: ClosedRange<Int>, argument: String) -> [Int] {
        var moved = 0
        var first: (asked: Int, used: Int)?
        let used = values.map { value -> Int in
            let kept = Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
            if kept != value {
                moved += 1
                if first == nil { first = (value, kept) }
            }
            return kept
        }
        if let first {
            var notice = Notice.adjusted(argument: argument, asked: first.asked, range: range, used: first.used)
            if moved > 1 { notice += " \(moved - 1) more were moved the same way." }
            notices.append(notice)
        }
        return used
    }

    public func double(_ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.doubleValue, number.isFinite else {
            throw ToolError.badArgument(name: name, reason: "a number was expected")
        }
        let used = Swift.min(Swift.max(number, range.lowerBound), range.upperBound)
        if used != number {
            notices.append(Notice.adjusted(argument: name, asked: number, range: range, used: used))
        }
        return used
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: ToolCatalog.offsetRange)
        )
    }
}
