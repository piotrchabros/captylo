import Foundation
import Testing
@testable import CaptyloMobile

struct StyleServiceTests {
    @Test func sendsOnlyTheTextAndTheInstructions() throws {
        let request = StyleService.request(text: "daj umowę", instructions: "Make it formal.", key: "k-1")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.scheme == "https")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k-1")
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(body.keys) == ["model", "messages", "temperature", "max_tokens", "reasoning", "provider"])
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages == [["role": "system", "content": "Make it formal."], ["role": "user", "content": "daj umowę"]])
        #expect((body["provider"] as? [String: String])?["data_collection"] == "deny")
    }

    @Test func theKeyCheckSendsNoText() {
        let request = StyleService.keyCheck(key: "k-1")
        #expect(request.httpBody == nil)
        #expect(request.httpMethod == "GET")
    }

    @Test func aManagementKeyIsNoAIKey() throws {
        #expect(throws: StyleService.Failure.managementKey) {
            try StyleService.readKeyCheck(Data(#"{"data":{"is_management_key":true}}"#.utf8), status: 200)
        }
        #expect(throws: StyleService.Failure.badKey) { try StyleService.readKeyCheck(Data(), status: 401) }
        try StyleService.readKeyCheck(Data(#"{"data":{"is_management_key":false}}"#.utf8), status: 200)
        try StyleService.readKeyCheck(Data(#"{"data":{}}"#.utf8), status: 200)
    }

    @Test func readsTheAnswer() throws {
        let data = Data(#"{"choices":[{"message":{"content":"Proszę o umowę."},"finish_reason":"stop"}]}"#.utf8)
        #expect(try StyleService.answer(data, status: 200) == "Proszę o umowę.")
    }

    @Test func refusesACutOrEmptyAnswer() {
        let cut = Data(#"{"choices":[{"message":{"content":"Proszę o"},"finish_reason":"length"}]}"#.utf8)
        #expect(throws: StyleService.Failure.rejected) { try StyleService.answer(cut, status: 200) }
        #expect(throws: StyleService.Failure.rejected) { try StyleService.answer(Data(#"{"choices":[]}"#.utf8), status: 200) }
        #expect(throws: StyleService.Failure.server(200)) { try StyleService.answer(Data("<html>".utf8), status: 200) }
    }

    @Test func tellsTheErrorsApart() {
        #expect(throws: StyleService.Failure.badKey) { try StyleService.answer(Data(), status: 401) }
        #expect(throws: StyleService.Failure.noCredit) { try StyleService.answer(Data(), status: 402) }
        #expect(throws: StyleService.Failure.busy) { try StyleService.answer(Data(#"{"error":{"code":429}}"#.utf8), status: 200) }
        #expect(StyleService.Failure(URLError(.notConnectedToInternet)) == .offline)
        #expect(StyleService.Failure(URLError(.timedOut)) == .timedOut)
    }

    @Test func cleansAPastedKey() {
        #expect(AIKey.cleaned("  k-abc\n") == "k-abc")
        #expect(AIKey.cleaned(" \n") == nil)
        #expect(AIKey.cleaned("k-abc k-def") == nil)
        #expect(AIKey.cleaned("klucz-ą") == nil)
    }
}
