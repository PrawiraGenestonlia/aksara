import Foundation
import Testing

@testable import AksaraKit
@testable import AksaraServices

private func page(_ body: String, _ category: Shelf = .songs, parent: Release? = nil) throws
  -> LibraryPage
{
  try LibraryPage(
    data: Data(
      """
      {"items":[\(body)],"offset":0,"next":"https://example.org/ignore"}
      """.utf8), shelf: category, parent: parent)
}

@Test func librarySelectionAndPaging() throws {
  let album = try #require(
    page(
      #"{"album":{"id":"alb","name":"Dream","type":"album","artists":[{"name":"Eva"}],"images":[{"url":"https://i.scdn.co/image/cover"}]}}"#,
      .albums
    ).entries.first)
  #expect(album.detail == "Eva")
  let list = try #require(
    page(
      #"{"name":"Road","id":"abc","type":"playlist","owner":{"display_name":"Kai"}}"#, .playlists
    ).entries.first)
  #expect(list.detail == "Kai")
  let tracks = try page(
    #"{"item":{"name":"Rain","type":"track","id":"song"}},null,{"item":null},{"item":{"type":"episode","id":"e","name":"no"}},{"track":{"id":"other","name":"Sun"}}"#,
    parent: list)
  #expect(tracks.entries.map(\.id) == ["song", "other"])
  #expect(tracks.next == 5)
  #expect(
    LibraryPage.request(.songs, parent: list, offset: 5).url?.absoluteString
      == "https://api.spotify.com/v1/playlists/abc/items?limit=30&offset=5")
  let single = try #require(
    page(#"{"type":"track","name":"Rain","id":"song"}"#, parent: album).entries.first)
  #expect(single.cover == album.cover)
  #expect(
    LibraryPage.request(.songs, parent: album, offset: 0).url?.path == "/v1/albums/alb/tracks")
  let request = try single.play(device: "TV", parent: list)
  #expect(request.httpMethod == "PUT")
  #expect(request.url?.absoluteString == "https://api.spotify.com/v1/me/player/play?device_id=TV")
  let context = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? [String: Any]
  #expect(context?["context_uri"] as? String == "spotify:playlist:abc")
  #expect((context?["offset"] as? [String: String])?["uri"] == "spotify:track:song")
  #expect(throws: FormatError.self) { try single.play(device: "") }
  let saved = try single.play(device: "phone")
  let body = try JSONSerialization.jsonObject(with: #require(saved.httpBody)) as? [String: [String]]
  #expect(body?["uris"] == ["spotify:track:song"])
}

@Test func independentPlayers() throws {
  let json = """
      [{"id":"M","name":"Mac","type":"Computer","is_restricted":false,"is_private_session":false},
      {"id":"T","name":"Living Room","type":"TV","is_restricted":false,"is_private_session":false},
      {"id":"P","name":"Mobile","type":"Smartphone","is_restricted":false,"is_private_session":false}]
    """
  let players = try JSONDecoder().decode([Endpoint].self, from: Data(json.utf8))
  #expect(Endpoint.select(players, platform: .mac, pinned: "")?.id == "M")
  #expect(Endpoint.select(players, platform: .tv, pinned: "")?.id == "T")
  #expect(Endpoint.select(players, platform: .phone, pinned: "")?.id == "P")
  #expect(Endpoint.select(players + players, platform: .phone, pinned: "") == nil)
  #expect(Endpoint.select(players, platform: .phone, pinned: "gone") == nil)
  #expect(Endpoint.select(players, platform: .tv, pinned: "P")?.id == "P")
  #expect(SessionLogin.hasAccess(SessionLogin.requiredScopes.reversed().joined(separator: " ")))
  #expect(!SessionLogin.hasAccess("user-read-playback-state user-modify-playback-state"))
}
