import EdenCore
import Foundation

extension EngineSuggest {
    /// The fake engine a test run asks instead, if it set one. Never read
    /// outside a test run.
    static var testEndpoint: String? {
        guard Store.testing, let text = Store.settings.string(forKey: "suggest.testURL"), !text.isEmpty else { return nil }
        return text
    }

    static var session: URLSession {
        ProxyNetwork.kept("suggestions") {
            EngineSuggest.session { ProxyNetwork.stamp($0) }
        }
    }
}

/// One question at a time: each new one waits out the pause and cancels
/// the one before, so an answer to "coff" never lands on "coffee".
@MainActor
final class EngineSuggester {
    private var task: Task<Void, Never>?
    /// Which question is the latest, so one that finished late doesn't
    /// forget the one after it.
    private var round = 0
    /// For a test run's `bench suggest`: questions sent, let go of, too slow.
    private(set) var asked = 0
    private(set) var cancelled = 0
    private(set) var tooSlow = 0

    func ask(_ url: URL, words: String, then answer: @escaping @MainActor ([String]) -> Void) {
        stop()
        round += 1
        let mine = round
        task = Task { [weak self] in
            defer { if let self, self.round == mine { self.task = nil } }
            do { try await Task.sleep(for: EngineSuggest.pause) } catch { return }
            self?.asked += 1
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: EngineSuggest.patience)
            request.httpShouldHandleCookies = false
            request.setValue("application/json, text/javascript;q=0.9", forHTTPHeaderField: "Accept")
            do {
                let (data, response) = try await EngineSuggest.session.data(for: request)
                guard !Task.isCancelled, let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
                let words = EngineSuggest.parse(data, asked: words)
                guard !Task.isCancelled else { return }
                answer(words)
            } catch let error as URLError where error.code == .timedOut {
                self?.tooSlow += 1
            } catch {}
        }
    }

    /// Nothing is waiting any more: the field emptied, or went away, or what
    /// is in it isn't to be sent.
    func stop() {
        guard let task else { return }
        task.cancel()
        cancelled += 1
        self.task = nil
    }
}
