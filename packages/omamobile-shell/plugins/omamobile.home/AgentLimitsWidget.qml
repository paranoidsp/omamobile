// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "AgentLimits.js" as AgentLimits

// The session (5-hour) and weekly limits of the coding agents signed in on
// this phone, drawn like Omarchy's Agents panel and in its words
// (shell/plugins/agents/Panel.qml, MIT, Copyright (c) David Heinemeier
// Hansson). Off until turned on in its settings. While someone can see it,
// it asks Omarchy's collectors at most every five minutes (AgentUsage.qml).
// Old numbers always carry their age and what to do about it.
Item {
  id: widget

  property var home: null
  property var entry: null
  property bool editing: false
  // Someone can see it (set by Home.qml): nothing is asked while not.
  property bool shown: true

  readonly property bool configured: !!entry && !!entry.config && entry.config.enabled === true
  readonly property var usage: home && home.agentUsage ? home.agentUsage : null
  readonly property var agents: usage ? AgentLimits.COLLECTORS.map(function(c) { return AgentLimits.best(usage.agents[c.id], usage.others[c.id]) }).filter(AgentLimits.visible) : []
  readonly property color fg: home ? home.foreground : "white"
  readonly property color dim: home ? home.dimForeground : "white"
  readonly property bool lightCard: Commons.Color.menu.background.hslLightness >= 0.5
  property real now: Date.now()
  // A tap shows the age of current numbers too, for a moment.
  property bool tapped: false

  function look() {
    now = Date.now()
    if (configured && shown && !editing && usage) usage.ask()
  }
  onShownChanged: look()
  onConfiguredChanged: look()
  onUsageChanged: look()
  Component.onCompleted: look()
  Timer { interval: 30000; repeat: true; running: widget.configured && widget.shown; onTriggered: widget.look() }
  Timer { id: tapTimer; interval: 6000; onTriggered: widget.tapped = false }
  Connections {
    target: widget.usage
    function onAgentsChanged() { widget.now = Date.now() }
    function onOthersChanged() { widget.now = Date.now() }
  }

  function duration(ms) {
    var d = AgentLimits.duration(ms)
    return d.values.reduce(function(text, value) { return text.arg(Commons.I18n.formatNumber(value)) }, Commons.I18n.t(d.key, d.text))
  }
  function windowName(title) {
    return title === "Session" ? Commons.I18n.t("agents.windowSession", title)
      : title === "Weekly" ? Commons.I18n.t("agents.windowWeekly", title)
      : title === "Monthly" ? Commons.I18n.t("agents.windowMonthly", title) : title
  }
  function age(agent) {
    if (agent.from) return "from " + agent.from + ", " + (now - agent.measuredAt < 60000 ? "just now" : duration(now - agent.measuredAt) + " ago")
    if (!(agent.measuredAt > 0)) return Commons.I18n.t("agents.lastUpdatedUnknown", "Last updated time unavailable")
    if (now - agent.measuredAt < 60000) return Commons.I18n.t("agents.lastUpdatedJustNow", "Last updated less than a minute ago")
    return Commons.I18n.t("agents.lastUpdatedAgo", "Last updated %1 ago").arg(duration(now - agent.measuredAt))
  }
  // Why the numbers aren't current and what to do, in one line.
  function help(agent) {
    if (agent.status === "Limits paused")
      return Commons.I18n.t("agents.helpStartToSeeLimits", "Start %1 to see its limits; signing in again is not needed.").arg(agent.app)
    if (agent.status === "Sign-in expired")
      return Commons.I18n.t("agents.helpSignInExpired", "%1's saved sign-in expired. Start %1 to refresh it.").arg(agent.app)
    return agent.help || agent.status
  }

  Text {
    anchors.centerIn: parent
    width: parent.width - Style.spacing.xxl * 2
    visible: !widget.configured || widget.agents.length === 0
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: !widget.configured ? "󰚩  Agent limits are off\nTap to turn them on."
      : !widget.usage || !widget.usage.answered ? "…"
      : "No agent is signed in here.\nStart Claude Code or Codex once."
    color: widget.fg
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  Column {
    id: content
    anchors.verticalCenter: parent.verticalCenter
    x: Style.spacing.xl
    width: parent.width - x * 2
    visible: widget.configured
    // Too much for the height: the help goes first, then the text gets
    // smaller. The age always stays.
    readonly property real needed: widget.agents.length * Style.space(66)
    readonly property bool tight: widget.height < needed
    readonly property bool roomForHelp: widget.height >= needed + Style.space(20) * widget.agents.filter(function(a) { return widget.help(a) !== "" }).length
    readonly property int small: tight ? Style.font.bodySmall : Style.font.body
    spacing: tight ? Style.spacing.md : Style.spacing.xl

    Repeater {
      model: widget.configured ? widget.agents : []

      delegate: Column {
        id: section
        required property var modelData
        readonly property bool old: AgentLimits.old(modelData, widget.now)
        width: content.width
        spacing: content.tight ? Style.spacing.xxs : Style.spacing.sm

        Item {
          width: parent.width
          height: name.implicitHeight

          Image {
            id: mark
            readonly property string base: widget.usage ? "file://" + widget.usage.omarchy + "/shell/plugins/agents/assets/" + section.modelData.id : ""
            readonly property bool plain: section.modelData.id === "claude" || !widget.lightCard
            anchors.verticalCenter: parent.verticalCenter
            width: status === Image.Ready ? name.implicitHeight : 0
            height: name.implicitHeight
            sourceSize: Qt.size(64, 64)
            fillMode: Image.PreserveAspectFit
            source: base ? base + (plain ? ".svg" : "-light.svg") : ""
          }
          Text {
            id: name
            anchors.left: mark.right
            anchors.leftMargin: mark.width > 0 ? Style.spacing.sm : 0
            textFormat: Text.PlainText
            text: section.modelData.name
            color: widget.fg
            font.family: Style.font.family
            font.pixelSize: content.tight ? Style.font.body : Style.font.title
            font.bold: true
          }
          Text {
            anchors.left: name.right
            anchors.leftMargin: Style.spacing.md
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: section.modelData.limits.length === 0
              ? (section.modelData.status === "Limits paused" ? Commons.I18n.t("agents.limitsPaused", "Limits paused")
                : section.modelData.status === "Sign-in expired" ? Commons.I18n.t("agents.signInExpired", "Sign-in expired") : section.modelData.status)
              : section.old || widget.tapped || section.modelData.from ? widget.age(section.modelData) : ""
            color: widget.dim
            font.family: Style.font.family
            font.pixelSize: content.small
            elide: Text.ElideRight
          }
        }

        Repeater {
          model: AgentLimits.rows(section.modelData, widget.now)

          delegate: Item {
            id: row
            required property var modelData
            readonly property bool alarming: modelData.percent >= 0.9
            readonly property color ink: alarming ? Commons.Color.urgent : widget.fg
            width: section.width
            height: title.implicitHeight
            // Old numbers are drawn fainter, so they never pass for current.
            opacity: section.old ? 0.6 : 1

            Text {
              id: title
              width: parent.width * 0.24
              textFormat: Text.PlainText
              text: widget.windowName(row.modelData.title)
              color: widget.fg
              font.family: Style.font.family
              font.pixelSize: content.small
              elide: Text.ElideRight
            }
            Rectangle {
              id: track
              anchors.left: title.right
              anchors.right: percent.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
              radius: height / 2
              color: Util.alpha(widget.fg, 0.2)

              Rectangle {
                width: parent.width * Math.max(0, row.modelData.percent)
                height: parent.height
                radius: parent.radius
                color: row.ink
              }
              // A model's own allowance on the same clock.
              Repeater {
                model: row.modelData.scoped
                delegate: Rectangle {
                  required property var modelData
                  width: Math.max(2, Math.round(track.height * 0.5))
                  height: track.height * 2.5
                  radius: width / 2
                  anchors.verticalCenter: parent.verticalCenter
                  x: Math.max(0, (track.width - width) * modelData.percent)
                  color: modelData.percent >= 0.9 ? Commons.Color.urgent : widget.fg
                }
              }
            }
            TextMetrics { id: percentSize; font: percent.font; text: "100%" }
            TextMetrics { id: leftSize; font: left.font; text: "00h 00m" }
            Text {
              id: percent
              anchors.right: left.left
              width: Math.ceil(percentSize.advanceWidth)
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: row.modelData.percent < 0 ? "–" : Commons.I18n.formatNumber(Math.round(row.modelData.percent * 100)) + "%"
              color: row.ink
              font.family: Style.font.family
              font.pixelSize: content.small
            }
            Text {
              id: left
              anchors.right: parent.right
              width: Math.ceil(leftSize.advanceWidth) + Style.spacing.md
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: row.modelData.left > 0 ? widget.duration(row.modelData.left) : ""
              color: widget.dim
              font.family: Style.font.family
              font.pixelSize: content.small
            }
          }
        }

        Text {
          width: parent.width
          visible: text !== "" && (content.roomForHelp || section.modelData.limits.length === 0)
          textFormat: Text.PlainText
          text: widget.help(section.modelData)
          color: widget.dim
          font.family: Style.font.family
          font.pixelSize: content.small
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: !widget.editing
    onClicked: {
      if (!widget.configured) { if (widget.home) widget.home.openSettings(widget.entry.id); return }
      widget.tapped = true
      tapTimer.restart()
      widget.look()
    }
  }
}
