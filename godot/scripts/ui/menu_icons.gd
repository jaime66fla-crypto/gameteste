extends RefCounted
## Mesma espessura de traço para todos os ícones do menu.
const PATHS := {
    "MultiplayerButton": '<path d="M8 5l12 7-12 7z" fill="currentColor" stroke="none"/>',
    "LoginButton": '<path d="M14 4h6v16h-6M3 12h12m-4-4l4 4-4 4"/>',
    "StartButton": '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3"/><path d="M12 1v4m0 14v4M1 12h4m14 0h4"/>',
    "FriendsButton": '<circle cx="9" cy="7" r="3"/><path d="M2 21v-3a7 7 0 0114 0v3M17 4a3 3 0 010 6m2 4a5 5 0 013 4v3"/>',
    "CharactersButton": '<path d="M3 8h18v13H3zM2 8l4-5h12l4 5M9 9v5h6V9"/>',
    "StoreButton": '<path d="M2 3h3l3 13h11l3-10H6"/><circle cx="9" cy="21" r="1"/><circle cx="19" cy="21" r="1"/>',
    "ConfigButton": '<path d="M9 3h6l1 3 3 1 2 5-2 5-3 1-1 3H9l-1-3-3-1-2-5 2-5 3-1z"/><circle cx="12" cy="12" r="3"/>'
}
static var _cache := {}

static func icon(action: String, primary: bool = false) -> Texture2D:
    var key := action + str(primary)
    if _cache.has(key):
        return _cache[key]
    var ink := "#21170a" if primary else "#eee9df"
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24"><g fill="none" stroke="%s" color="%s" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [ink, ink, PATHS.get(action, "")]
    var image := Image.new()
    image.load_svg_from_string(svg)
    var texture := ImageTexture.create_from_image(image)
    _cache[key] = texture
    return texture
