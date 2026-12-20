import Foundation

/// A link to one of Eventernote's own pages — an event, a performer, a hall —
/// pasted into Search, which opens what it points at rather than searching
/// the site for the address as words.
///
/// Read off the path alone, so the event's guest list, a performer's listing
/// or a hall's are each taken for the page they hang off. The site's other
/// pages — its directories, a member's page — are not one of these, and are
/// searched for as anything typed is.
nonisolated enum EventernoteLink: Hashable, Sendable {
    /// `/events/{id}`.
    case event(Event.ID)
    /// `/actors/{slug}/{id}`, the slug kept escaped as the site escaped it —
    /// see ``EventernoteClient/events(forPerformer:page:)``.
    case performer(slug: String, id: Int)
    /// `/places/{id}`.
    case venue(id: Int)

    /// The link in what was typed or pasted: the whole of it, or the word in
    /// it that is an Eventernote address — a post shared from elsewhere
    /// carries its title in front. With or without `https://` and `www.`.
    ///
    /// The address is read from where it starts within its word, since
    /// Japanese runs on without a space (参加します！https://…), and its id
    /// up to whatever closes the sentence after it (…/events/478884」).
    init?(in text: String) {
        for word in text.split(whereSeparator: \.isWhitespace) {
            guard var address = Self.address(in: word) else { continue }
            if !address.localizedCaseInsensitiveContains("://") { address = "https://" + address }
            guard let components = URLComponents(string: address),
                  let host = components.host?.lowercased(),
                  host == "eventernote.com" || host == "www.eventernote.com",
                  let link = Self(path: components.percentEncodedPath.split(separator: "/").map(String.init))
            else { continue }
            self = link
            return
        }
        return nil
    }

    /// Where in `word` an Eventernote address starts — its scheme, its
    /// `www.` or its host, whichever comes first — and the rest of the word
    /// from there. Nil where the word holds none, or where the host runs on
    /// from another name (`noteventernote.com`), which is another site.
    private static func address(in word: Substring) -> String? {
        guard let host = word.range(of: "eventernote.com/", options: .caseInsensitive) else { return nil }
        var start = host.lowerBound
        if word[..<start].lowercased().hasSuffix("www.") {
            start = word.index(start, offsetBy: -4)
        }
        let before = word[..<start]
        if before.hasSuffix("://") {
            var scheme = word.index(start, offsetBy: -3)
            while scheme > word.startIndex, word[word.index(before: scheme)].isASCII,
                  word[word.index(before: scheme)].isLetter {
                scheme = word.index(before: scheme)
            }
            start = scheme
        } else if let last = before.last, last.isASCII, last.isLetter || last.isNumber || last == "-" || last == "." {
            return nil
        }
        return String(word[start...])
    }

    private init?(path: [String]) {
        guard path.count >= 2 else { return nil }
        switch path[0] {
        case "events":
            guard let id = Self.leadingNumber(path[1]) else { return nil }
            self = .event(id)
        case "actors":
            guard path.count >= 3, let id = Self.leadingNumber(path[2]).flatMap({ Int($0) }), id > 0 else {
                return nil
            }
            self = .performer(slug: path[1], id: id)
        case "places":
            guard let id = Self.leadingNumber(path[1]).flatMap({ Int($0) }), id > 0 else { return nil }
            self = .venue(id: id)
        default:
            return nil
        }
    }

    /// The figures a part of the path opens with, where nothing but
    /// punctuation follows them — a bracket or a full stop closing the
    /// sentence the link was pasted in, escaped or not. Nil where it opens
    /// with none, or runs on into a word (`12ab`), which is no page's id.
    private static func leadingNumber(_ part: String) -> String? {
        let figures = part.prefix { $0.isASCII && $0.isNumber }
        guard !figures.isEmpty else { return nil }
        if let next = part.dropFirst(figures.count).first, next.isLetter || next.isNumber || next == "_" {
            return nil
        }
        return String(figures)
    }
}
