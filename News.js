.pragma library

function decodeXml(value) {
  var s = String(value || "")
  s = s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")
  s = s.replace(/&#x([0-9a-fA-F]+);/g, function(_, hex) {
    var cp = parseInt(hex, 16)
    return (cp > 0 && cp <= 0x10ffff) ? String.fromCodePoint(cp) : ""
  })
  s = s.replace(/&#(\d+);/g, function(_, dec) {
    var cp = parseInt(dec, 10)
    return (cp > 0 && cp <= 0x10ffff) ? String.fromCodePoint(cp) : ""
  })
  s = s.replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&")
  // Drop control characters that break line layout.
  s = s.replace(/[\u0000-\u001f\u007f]/g, " ")
  return s.replace(/\s+/g, " ").trim()
}

// Parse an RSS document into at most `limit` { title, source } entries.
// Titles are treated as untrusted text; callers must render them as plain text.
function parseNews(xml, limit) {
  var max = (typeof limit === "number" && limit > 0) ? Math.min(Math.floor(limit), 10) : 3
  var items = []
  var input = String(xml || "")
  if (input.length > 300000) return items
  var re = /<item>([\s\S]*?)<\/item>/g
  var match = re.exec(input)
  while (match && items.length < max) {
    var body = match[1]
    var titleMatch = /<title>([\s\S]*?)<\/title>/.exec(body)
    if (titleMatch) {
      var title = decodeXml(titleMatch[1])
      var source = ""
      var cut = title.lastIndexOf(" - ")
      if (cut > 12) {
        source = title.slice(cut + 3).trim()
        title = title.slice(0, cut).trim()
      }
      if (title.length > 0) {
        items.push({
          title: title.slice(0, 120),
          source: source.slice(0, 40)
        })
      }
    }
    match = re.exec(input)
  }
  return items
}
