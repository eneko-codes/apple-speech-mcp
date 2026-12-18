import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Arguments")
struct ArgumentsTests {

    @Test("An argument the schema does not list is refused with the allowed names")
    func unknown() {
        let arguments = Arguments(["bogus": 1])
        do {
            try arguments.allowOnly(["b", "a"])
            Issue.record("must be refused")
        } catch let error as ToolError {
            #expect(error.message.contains("'bogus'"))
            #expect(error.message.contains("Allowed: a, b"))
        } catch {
            Issue.record("wrong error")
        }
        #expect(throws: Never.self) { try Arguments(["a": 1]).allowOnly(["a"]) }
    }

    @Test("Null means not given")
    func null() throws {
        let arguments = Arguments(["a": nil])
        #expect(try arguments.optionalString("a") == nil)
        #expect(!arguments.has("a"))
    }

    @Test("Strings are trimmed, and empty or mistyped ones refused")
    func strings() throws {
        #expect(try Arguments(["a": "  x "]).requiredString("a") == "x")
        #expect(throws: ToolError.missingArgument("a")) { try Arguments([:]).requiredString("a") }
        #expect(throws: ToolError.self) { try Arguments(["a": "   "]).requiredString("a") }
        #expect(throws: ToolError.self) { try Arguments(["a": 3]).requiredString("a") }
    }

    @Test("A number outside its range is moved and the notice says which value was used")
    func clamping() throws {
        let arguments = Arguments(["limit": 500, "offset": -3])
        let page = try arguments.page(defaultLimit: 10, limits: 1...50)
        #expect(page.limit == 50)
        #expect(page.offset == 0)
        #expect(arguments.notices == [
            "limit=500 is outside 1–50; 50 was used.",
            "offset=-3 is outside 0–\(ToolCatalog.offsetRange.upperBound); 0 was used.",
        ])
    }

    @Test("Each bound is accepted and one past it is moved")
    func edges() throws {
        for value in [1, 50] {
            let arguments = Arguments(["limit": .int(value)])
            #expect(try arguments.int("limit", default: 10, in: 1...50) == value)
            #expect(arguments.notices.isEmpty)
        }
        #expect(try Arguments(["limit": 0]).int("limit", default: 10, in: 1...50) == 1)
        #expect(try Arguments(["limit": 51]).int("limit", default: 10, in: 1...50) == 50)
        #expect(try Arguments([:]).int("limit", default: 10, in: 1...50) == 10)
    }

    @Test("A wrong type for a number is refused")
    func numberType() {
        #expect(throws: ToolError.self) { try Arguments(["limit": "ten"]).int("limit", default: 1, in: 1...5) }
        #expect(throws: ToolError.self) { try Arguments(["limit": 1.5]).int("limit", default: 1, in: 1...5) }
    }

    @Test("A fractional number is moved into its range with a notice")
    func fractional() throws {
        let arguments = Arguments(["weight": 1.5])
        #expect(try arguments.double("weight", in: 0.0...1.0) == 1.0)
        #expect(arguments.notices == ["weight=1.5 is outside 0.0–1.0; 1.0 was used."])
        #expect(try Arguments([:]).double("weight", in: 0.0...1.0) == nil)
        #expect(throws: ToolError.self) { try Arguments(["weight": "x"]).double("weight", in: 0.0...1.0) }
    }

    @Test("Booleans are strict")
    func booleans() throws {
        #expect(try Arguments(["a": true]).bool("a", default: false))
        #expect(try Arguments([:]).bool("a", default: true))
        #expect(throws: ToolError.self) { try Arguments(["a": "true"]).bool("a", default: false) }
    }

    @Test("A choice must be one of the allowed values")
    func choice() throws {
        #expect(try Arguments(["m": "low"]).choice("m", among: ["low", "high"]) == "low")
        #expect(try Arguments([:]).choice("m", among: ["low"]) == nil)
        #expect(throws: ToolError.self) { try Arguments(["m": "max"]).choice("m", among: ["low"]) }
        #expect(throws: ToolError.missingArgument("m")) { try Arguments([:]).requiredChoice("m", among: ["low"]) }
    }

    @Test("A list of choices drops duplicates, keeps order and refuses anything else")
    func choices() throws {
        let arguments = Arguments(["o": ["b", "a", "b"]])
        #expect(try arguments.choices("o", among: ["a", "b"]) == ["b", "a"])
        #expect(throws: ToolError.self) { try Arguments(["o": ["c"]]).choices("o", among: ["a"]) }
        #expect(throws: ToolError.self) { try Arguments(["o": "a"]).choices("o", among: ["a"]) }
        #expect(throws: ToolError.self) { try Arguments(["o": [1]]).choices("o", among: ["a"]) }
    }

    @Test("A string list is bounded, trimmed and stripped of empty entries")
    func stringList() throws {
        #expect(try Arguments(["s": [" a ", "", "b"]]).stringArray("s", longest: 2) == ["a", "b"])
        #expect(throws: ToolError.self) { try Arguments(["s": ["a", "b", "c"]]).stringArray("s", longest: 2) }
        #expect(throws: ToolError.self) { try Arguments(["s": [1]]).stringArray("s", longest: 2) }
        #expect(try Arguments([:]).stringArray("s", longest: 2).isEmpty)
    }

    @Test("Object lists and string-array maps are bounded and typed")
    func objects() throws {
        let objects = Arguments(["o": [["a": 1], ["a": 2]]])
        #expect(try objects.objectArray("o", longest: 2).count == 2)
        #expect(throws: ToolError.self) { try objects.objectArray("o", longest: 1) }
        #expect(throws: ToolError.self) { try Arguments(["o": [1]]).objectArray("o", longest: 2) }

        let map = Arguments(["c": ["x": ["1", "2"]]])
        #expect(try map.stringArrayMap("c", longest: 1, longestList: 2) == ["x": ["1", "2"]])
        #expect(throws: ToolError.self) { try map.stringArrayMap("c", longest: 1, longestList: 1) }
        #expect(throws: ToolError.self) { try Arguments(["c": ["x": [1]]]).stringArrayMap("c", longest: 1, longestList: 2) }
        #expect(throws: ToolError.self) { try Arguments(["c": ["x": "1"]]).stringArrayMap("c", longest: 1, longestList: 2) }
        #expect(throws: ToolError.self) { try Arguments(["c": "x"]).stringArrayMap("c", longest: 1, longestList: 2) }
    }
}
