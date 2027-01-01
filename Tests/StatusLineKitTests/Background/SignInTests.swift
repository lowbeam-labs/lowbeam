import Testing

@testable import StatusLineKit

struct SignInTests {
    @Test(
        "With a key, a token, a cloud or a helper, a session does not go by a login, and only that has limits",
        arguments: [
            ([:], [], [], true),
            (
                ["ANTHROPIC_BASE_URL": "https://a", "CLAUDE_CODE_OAUTH_TOKEN": "secret"], [],
                ["ANTHROPIC_BASE_URL", "CLAUDE_CODE_OAUTH_TOKEN"], true
            ),
            (["ANTHROPIC_API_KEY": "secret"], [], ["ANTHROPIC_API_KEY"], false),
            (["ANTHROPIC_AUTH_TOKEN": "secret"], [], ["ANTHROPIC_AUTH_TOKEN"], false),
            (["ANTHROPIC_PROFILE": "work"], [], ["ANTHROPIC_PROFILE"], false),
            (["ANTHROPIC_FEDERATION_RULE_ID": "a"], [], ["ANTHROPIC_FEDERATION_RULE_ID"], false),
            (
                ["CLAUDE_CODE_USE_BEDROCK": "1", "ANTHROPIC_BASE_URL": "https://a"], ["awsCredentialExport"],
                ["ANTHROPIC_BASE_URL", "CLAUDE_CODE_USE_BEDROCK"], false
            ),
            (["CLAUDE_CODE_USE_VERTEX": "true"], [], ["CLAUDE_CODE_USE_VERTEX"], false),
            (["CLAUDE_CODE_USE_FOUNDRY": "yes"], [], ["CLAUDE_CODE_USE_FOUNDRY"], false),
            (["CLAUDE_CODE_USE_MANTLE": "on"], [], ["CLAUDE_CODE_USE_MANTLE"], false),
            (["CLAUDE_CODE_USE_ANTHROPIC_AWS": "1"], [], ["CLAUDE_CODE_USE_ANTHROPIC_AWS"], false),
            (["CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD": "1"], [], ["CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD"], false),
            ([:], ["apiKeyHelper"], ["apiKeyHelper"], false),
        ] as [([String: String], [String], [String], Bool)])
    func ways(environment: [String: String], helpers: [String], names: [String], canBeLogin: Bool) {
        let signIn = SignIn(environment: environment, helpers: helpers)
        #expect(signIn.names == names)
        #expect(signIn.canBeLogin == canBeLogin)
    }

    @Test("What is turned off, or says nothing about that, makes no other account")
    func others() {
        let variables = [
            "CLAUDE_CODE_USE_BEDROCK": "0", "CLAUDE_CODE_USE_VERTEX": "False", "CLAUDE_CODE_USE_MANTLE": "no",
            "CLAUDE_CODE_USE_FOUNDRY": "off", "ANTHROPIC_API_KEY": "", "ANTHROPIC_MODEL": "opus",
            "ANTHROPIC_DEFAULT_OPUS_MODEL": "a", "ANTHROPIC_BETAS": "b", "CLAUDE_CODE_USE_POWERSHELL_TOOL": "1",
            "CLAUDE_CODE_ENTRYPOINT": "cli", "HOME": "/Users/a",
        ]
        #expect(
            SignIn(environment: variables, helpers: ["awsCredentialExport"]) == SignIn(environment: [:], helpers: []))
    }
}
