import Testing
@testable import CmdThatCore

@Suite struct IconRuleTests {
    @Test func parseSkipsIncompleteEntries() {
        let rules = IconRule.parse([
            ["match": "Profile 2", "icon": "/a.png"],
            ["match": "", "icon": "/b.png"],
            ["icon": "/c.png"],
            ["match": "x"],
        ])
        #expect(rules == [IconRule(match: "Profile 2", icon: "/a.png")])
        #expect(IconRule.parse("junk").isEmpty)
    }

    @Test func firstMatchingRuleWins() {
        let rules = [IconRule(match: "Profile 2", icon: "/two.png"), IconRule(match: "Profile", icon: "/any.png")]
        let args = ["/Applications/Firefox.app/Contents/MacOS/firefox", "--profile", "/x/jn0x.Profile 2"]
        #expect(IconRule.icon(for: args, rules: rules) == "/two.png")
        #expect(IconRule.icon(for: ["/Applications/Firefox.app/Contents/MacOS/firefox", "-foreground"], rules: rules) == nil)
    }

    @Test func procArgsKeepArgumentsAndEnvironmentButNotExecPath() {
        var data: [UInt8] = [2, 0, 0, 0]
        data += Array("/bin/exec".utf8) + [0, 0, 0]
        data += Array("/bin/app".utf8) + [0] + Array("--profile x".utf8) + [0]
        data += Array("HOME=/u".utf8) + [0]
        #expect(IconRule.strings(fromProcArgs: data) == ["/bin/app", "--profile x", "HOME=/u"])
        #expect(IconRule.strings(fromProcArgs: [1, 0]).isEmpty)
    }
}
