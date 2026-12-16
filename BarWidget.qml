import QtQuick
import QtQml
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.basko23.antarctic-penguins"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  // -1 until the first successful fetch.
  property int liveCount: -1
  // "idle" | "loading" | "ok" | "error"
  property string checkStatus: "idle"
  property var lastChecked: null
  // "idle" | "loading" | "ok" | "error"
  property string newsStatus: "idle"
  // Array of { title, source }, at most 3 entries.
  property var newsItems: []

  readonly property bool busy: checkStatus === "loading" || newsStatus === "loading"
  readonly property string countText: liveCount < 0 ? "…" : Commons.I18n.formatNumber(liveCount)

  // Research-grade penguin (Sphenisciformes) observations south of 60 S,
  // from the public iNaturalist API. One fixed HTTPS URL, no user input.
  readonly property string countUrl: "https://api.inaturalist.org/v1/observations?taxon_id=67564&swlat=-90&swlng=-180&nelat=-60&nelng=180&per_page=0&quality_grade=research"
  // Penguin news follows the Omarchy display language: a Russian feed for
  // Russian, the world English edition otherwise. Both are fixed HTTPS URLs;
  // queries exclude sports teams named "Penguins".
  readonly property string newsLanguage: Commons.I18n.language === "ru" ? "ru" : "en"
  readonly property string newsUrl: newsLanguage === "ru"
    ? "https://news.google.com/rss/search?q=%D0%BF%D0%B8%D0%BD%D0%B3%D0%B2%D0%B8%D0%BD%D1%8B&hl=ru&gl=RU&ceid=RU:ru"
    : "https://news.google.com/rss/search?q=penguins+animal+-hockey+-NHL+-Pittsburgh+-football+-basketball&hl=en-US&gl=US&ceid=US:en"
  // Language the in-flight (or last) news request was started for.
  property string newsRequestLang: ""
  property bool ready: false

  function close() {
    popupOpen = false
  }

  function statusTimeText() {
    if (!lastChecked) return ""
    return lastChecked.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
  }

  function refreshCount() {
    if (root.checkStatus === "loading" || countProc.running) return
    countProc.raw = ""
    countProc.streamDone = false
    countProc.exited = false
    countProc.exitCode = -1
    root.checkStatus = "loading"
    countProc.running = true
  }

  function refreshNews() {
    if (newsProc.running) {
      // A fetch for the previous language is still running; its finish handler
      // starts the new one. A same-language fetch is already in progress.
      return
    }
    newsProc.raw = ""
    newsProc.streamDone = false
    newsProc.exited = false
    newsProc.exitCode = -1
    root.newsRequestLang = root.newsLanguage
    root.newsStatus = "loading"
    newsProc.running = true
  }

  function refreshData() {
    refreshCount()
    refreshNews()
  }

  // Publish a count only after curl has exited successfully and its output
  // stream is complete; a failed or truncated transfer is always an error.
  function finishCount() {
    if (!countProc.streamDone || !countProc.exited) return
    if (countProc.exitCode !== 0) {
      root.checkStatus = "error"
      return
    }
    var raw = String(countProc.raw || "").trim()
    if (raw.length === 0 || raw.length > 65536) {
      root.checkStatus = "error"
      return
    }
    var data = null
    try {
      data = JSON.parse(raw)
    } catch (e) {
      root.checkStatus = "error"
      return
    }
    var total = data ? data.total_results : null
    if (typeof total !== "number" || !isFinite(total) || total < 0 || Math.floor(total) !== total || total > 999999) {
      root.checkStatus = "error"
      return
    }
    root.liveCount = total
    root.lastChecked = new Date()
    root.checkStatus = "ok"
  }

  // Publish news only after a successful, complete transfer in the current
  // language; partial output from a failed curl run is never shown.
  function finishNews() {
    if (!newsProc.streamDone || !newsProc.exited) return
    if (root.newsRequestLang !== root.newsLanguage) {
      // Language changed while this fetch was running: fetch again in the
      // new language now that the old process has finished.
      root.newsStatus = "loading"
      Qt.callLater(root.refreshNews)
      return
    }
    if (newsProc.exitCode !== 0) {
      root.newsStatus = "error"
      return
    }
    var raw = String(newsProc.raw || "")
    if (raw.length === 0 || raw.length > 300000) {
      root.newsStatus = "error"
      return
    }
    var items = []
    try {
      items = root.parseNews(raw, 3)
    } catch (e) {
      root.newsStatus = "error"
      return
    }
    root.newsItems = items
    root.newsStatus = "ok"
  }

  // Decode one XML text fragment from the untrusted RSS feed: CDATA wrappers,
  // numeric and named entities, control characters, and collapsed whitespace.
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
    s = s.replace(/[\u0000-\u001f\u007f]/g, " ")
    return s.replace(/\s+/g, " ").trim()
  }

  // Parse the RSS document into at most `limit` { title, source } entries.
  // Headlines stay plain text and are rendered with Text.PlainText.
  function parseNews(xml, limit) {
    var max = (typeof limit === "number" && limit > 0) ? Math.min(Math.floor(limit), 10) : 3
    var items = []
    var input = String(xml || "")
    if (input.length === 0 || input.length > 300000) return items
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

  onNewsLanguageChanged: {
    if (!root.ready) return
    root.newsItems = []
    root.newsStatus = "loading"
    root.refreshNews()
  }

  Component.onCompleted: {
    root.ready = true
    refreshData()
  }

  // Give the penguin in the popup header a little waddle-and-hop entrance
  // each time the card opens. Start after the card's own grow/fade so the
  // motion is clearly visible instead of finishing under the popup animation.
  onPopupOpenChanged: {
    if (popupOpen) penguinStartDelay.restart()
    else penguinStartDelay.stop()
  }

  Timer {
    id: penguinStartDelay
    interval: Style.duration(140)
    repeat: false
    onTriggered: penguinEntrance.restart()
  }

  Process {
    id: countProc
    // No --compressed: the transfer stays identity-encoded, so --max-filesize
    // bounds the exact bytes read on every curl version, not just 8.20+.
    command: ["curl", "-fs", "--max-time", "12", "--max-filesize", "65536", "-H", "Accept-Encoding: identity", root.countUrl]

    property string raw: ""
    property bool streamDone: false
    property bool exited: false
    property int exitCode: -1

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        countProc.raw = String(text || "")
        countProc.streamDone = true
        root.finishCount()
      }
    }
    onExited: function(exitCode) {
      countProc.exitCode = exitCode
      countProc.exited = true
      root.finishCount()
    }
  }

  Process {
    id: newsProc
    command: ["curl", "-fs", "--max-time", "12", "--max-filesize", "300000", "-H", "Accept-Encoding: identity", root.newsUrl]

    property string raw: ""
    property bool streamDone: false
    property bool exited: false
    property int exitCode: -1

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        newsProc.raw = String(text || "")
        newsProc.streamDone = true
        root.finishNews()
      }
    }
    onExited: function(exitCode) {
      newsProc.exitCode = exitCode
      newsProc.exited = true
      root.finishNews()
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰻀 " + root.countText
    tooltipText: {
      if (root.checkStatus === "loading" && root.liveCount < 0) return strings.t("tooltip.loading")
      if (root.checkStatus === "error") {
        return root.liveCount < 0
          ? strings.t("tooltip.errorUnknown")
          : strings.t("tooltip.error").arg(root.countText)
      }
      return strings.t("tooltip.count").arg(root.countText)
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
        root.refreshData()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Row {
        width: parent.width
        spacing: Style.space(10)

        Text {
          id: penguin
          textFormat: Text.PlainText
          text: "󰻀"
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.displayLarge
          anchors.verticalCenter: parent.verticalCenter
          transformOrigin: Item.Bottom
          scale: 1
          rotation: 0
          opacity: 1

          transform: Translate {
            id: penguinLift
            y: 0
          }

          SequentialAnimation {
            id: penguinEntrance
            running: false

            ParallelAnimation {
              NumberAnimation {
                target: penguin; property: "opacity"
                from: 0; to: 1
                duration: Style.duration(110)
                easing.type: Easing.OutCubic
              }
              NumberAnimation {
                target: penguin; property: "scale"
                from: 0.8; to: 1.12
                duration: Style.duration(130)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
              NumberAnimation {
                target: penguin; property: "rotation"
                from: -26; to: 18
                duration: Style.duration(130)
                easing.type: Easing.OutCubic
              }
              SequentialAnimation {
                NumberAnimation {
                  target: penguinLift; property: "y"
                  from: 0; to: -Style.space(9)
                  duration: Style.duration(100)
                  easing.type: Easing.OutCubic
                }
                NumberAnimation {
                  target: penguinLift; property: "y"
                  to: 0
                  duration: Style.duration(120)
                  easing.type: Easing.OutCubic
                }
              }
            }

            ParallelAnimation {
              NumberAnimation {
                target: penguin; property: "rotation"
                from: 18; to: -12
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
              NumberAnimation {
                target: penguin; property: "scale"
                from: 1.12; to: 0.98
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }

            ParallelAnimation {
              NumberAnimation {
                target: penguin; property: "rotation"
                from: -12; to: 0
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
              NumberAnimation {
                target: penguin; property: "scale"
                from: 0.98; to: 1
                duration: Style.duration(80)
                easing.type: Easing.OutCubic
              }
            }
          }
        }

        Column {
          width: parent.width - Style.space(48)
          spacing: Style.space(2)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            width: parent.width
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            text: root.liveCount < 0
              ? strings.t("count.unknown")
              : strings.tn("count.penguins", root.liveCount).arg(root.countText)
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: root.countText
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge * 2
        font.bold: true
        anchors.horizontalCenter: parent.horizontalCenter
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("fact")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
        width: parent.width
      }

      Button {
        text: root.busy ? strings.t("live.checking") : strings.t("live.check")
        iconText: "󰑐"
        iconSpinning: root.busy
        bordered: true
        onClicked: root.refreshData()
      }

      Text {
        visible: root.checkStatus === "ok" || root.checkStatus === "error"
        textFormat: Text.PlainText
        text: root.checkStatus === "ok"
          ? strings.tn("live.ok", root.liveCount).arg(root.countText).arg(root.statusTimeText())
          : strings.t("live.error")
        color: root.checkStatus === "error" ? Commons.Color.urgent : Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Commons.Color.popups.border
        opacity: 0.45
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("news.title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
        width: parent.width
      }

      Text {
        visible: root.newsStatus === "loading" && root.newsItems.length === 0
        textFormat: Text.PlainText
        text: strings.t("news.loading")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        width: parent.width
      }

      Text {
        visible: root.newsStatus === "error" && root.newsItems.length === 0
        textFormat: Text.PlainText
        text: strings.t("news.error")
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }

      Text {
        visible: root.newsStatus === "ok" && root.newsItems.length === 0
        textFormat: Text.PlainText
        text: strings.t("news.empty")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        width: parent.width
      }

      Column {
        width: parent.width
        spacing: Style.space(8)
        visible: root.newsItems.length > 0

        Repeater {
          model: root.newsItems

          Column {
            width: parent ? parent.width : 0
            spacing: Style.space(1)

            Text {
              textFormat: Text.PlainText
              text: modelData && modelData.title ? String(modelData.title) : ""
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              width: parent.width
            }

            Text {
              visible: text.length > 0
              textFormat: Text.PlainText
              text: modelData && modelData.source ? String(modelData.source) : ""
              color: Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              width: parent.width
              elide: Text.ElideRight
            }
          }
        }
      }

      Text {
        visible: root.newsStatus === "error" && root.newsItems.length > 0
        textFormat: Text.PlainText
        text: strings.t("news.stale")
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("live.note")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
