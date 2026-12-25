// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marsel Nenaj
#include "backend.h"
#include "changelog.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDate>
#include <QDir>
#include <QLocale>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>
#include <utility>

Backend::Backend(QObject *parent) : QObject(parent) {
    QFile file(":/catalog.json");
    if (file.open(QIODevice::ReadOnly))
        m_catalog = QJsonDocument::fromJson(file.readAll()).object();
    m_themeFile = QDir::homePath() + "/.local/state/omarchy/current/theme/colors.toml";
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &Backend::reloadTheme);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &Backend::reloadTheme);
    connect(&m_roundingQuery, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        const auto raw = m_roundingQuery.readAllStandardOutput();
        m_roundingQuery.readAllStandardError();
        const auto value = QJsonDocument::fromJson(raw).object()["int"];
        if (code == 0 && status == QProcess::NormalExit && raw.size() <= 4096
            && value.isDouble() && value.toDouble() >= 0 && value.toDouble() == value.toInt()) {
            m_radius = value.toInt();
            emit themeChanged();
        }
    });
    reloadTheme();
    rebuild();
    QTimer::singleShot(0, this, [this] { probe("charge"); });
}
void Backend::probe(const QString &tool) {
    // The same fixed-argument call the page makes (actionrunner.cpp): bash, no startup file, one `get`.
    auto *p = &m_chargeProbe;
    connect(p, &QProcess::finished, this, [this, p, tool](int code, QProcess::ExitStatus status) {
        const auto raw = p->readAllStandardOutput().left(4096);
        p->readAllStandardError();
        const auto obj = QJsonDocument::fromJson(raw).object();
        setToolAvailable(tool, code == 0 && status == QProcess::NormalExit && obj["available"].toBool());
    });
    auto env = QProcessEnvironment::systemEnvironment();
    env.remove("BASH_ENV");
    env.remove("ENV");
    p->setProcessEnvironment(env);
    p->start("/usr/bin/bash", {m_backendDir + "/" + tool + ".sh", "get"});
    p->closeWriteChannel();
    QTimer::singleShot(5000, p, [p] { if (p->state() != QProcess::NotRunning) p->kill(); });
}
void Backend::setToolAvailable(const QString &tool, bool available) {
    if (available == m_availableTools.contains(tool)) return;
    if (available) m_availableTools.insert(tool); else m_availableTools.remove(tool);
    rebuild();
}
bool Backend::shown(const QJsonObject &row) const {
    const auto tool = row["requires"].toString();
    return tool.isEmpty() || m_availableTools.contains(tool);
}
Backend::~Backend() {
    m_chargeProbe.disconnect(this);
    if (m_chargeProbe.state() != QProcess::NotRunning) {
        m_chargeProbe.kill();
        m_chargeProbe.waitForFinished(1000);
    }
    m_roundingQuery.disconnect(this);
    if (m_roundingQuery.state() != QProcess::NotRunning) {
        m_roundingQuery.kill();
        m_roundingQuery.waitForFinished(1000);
    }
}
QString Backend::title() const {
    return searching() ? tr("Search settings") : m_catalog[m_page].toObject()["title"].toString();
}
QString Backend::resolvePage(const QString &name) const {
    if (m_catalog.contains(name)) return name;
    for (const auto &key : m_catalog.keys()) if (key.compare(name, Qt::CaseInsensitive) == 0) return key;
    return {};
}
bool Backend::navigate(const QString &requested) {
    const auto page = resolvePage(requested);
    if (page.isEmpty()) return false;
    // The root is the top level however it was reached (a launch from the
    // home screen while another page is open): nothing is behind it.
    if (page == "root") m_history.clear();
    else if (page != m_page) m_history.append(m_page);
    m_page = page;
    m_query.clear();
    emit pageChanged();
    rebuild();
    return true;
}
bool Backend::Open(const QString &page) {
    if (!navigate(page)) return false;
    emit raiseRequested();
    return true;
}
void Backend::search(const QString &query) {
    m_query = query.trimmed().left(160);
    rebuild();
}
void Backend::showKeyboard() {
    auto call = QDBusMessage::createMethodCall("sm.puri.OSK0", "/sm/puri/OSK0", "sm.puri.OSK0", "SetVisible");
    call << true;
    call.setAutoStartService(false);
    QDBusConnection::sessionBus().send(call);
}
void Backend::back() {
    if (searching()) { search({}); return; }
    if (m_history.isEmpty()) {
        // The top level: Back is phone-wide, so it shows the home screen, as
        // on Android, and Settings stays open in recents. The shell's
        // command does it; without the shell nothing happens.
        emit homeRequested();
        if (!m_homeCommand.isEmpty()) QProcess::startDetached(m_homeCommand.first(), m_homeCommand.mid(1));
        return;
    }
    m_page = m_history.takeLast();
    emit pageChanged();
    rebuild();
}
void Backend::rebuild() {
    m_rows.clear();
    if (!searching()) {
        for (const auto &row : m_catalog[m_page].toObject()["rows"].toArray())
            if (shown(row.toObject())) m_rows.append(row.toObject().toVariantMap());
    } else {
        for (const auto &page : m_catalog) {
            for (const auto &value : page.toObject()["rows"].toArray()) {
                const auto row = value.toObject();
                if (shown(row) && (row["title"].toString() + " " + row["detail"].toString()).contains(m_query, Qt::CaseInsensitive))
                    m_rows.append(row.toVariantMap());
            }
        }
    }
    emit rowsChanged();
}
void Backend::activate(const QString &id) {
    // IDs resolve only through the currently displayed, source-owned catalog.
    for (const auto &value : std::as_const(m_rows)) {
        const auto row = value.toMap();
        if (row["id"].toString() == id) { navigate(row["page"].toString()); return; }
    }
}
QVariantList Backend::parseCredits(const QByteArray &json, QString *problem) {
    const auto fail = [problem](const QString &why) { if (problem) *problem = why; return QVariantList(); };
    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(json, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) return fail("not a JSON object");
    const auto people = doc.object()["people"];
    if (!people.isArray() || people.toArray().isEmpty()) return fail("people must be a non-empty array");
    static const QRegularExpression loginPattern("^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$");
    QVariantList out;
    QSet<QString> seen;
    for (const auto &value : people.toArray()) {
        const auto person = value.toObject();
        for (auto key = person.begin(); key != person.end(); ++key)
            if (key.key() != "login") return fail("unknown key " + key.key());
        const auto login = person["login"].toString();
        if (!loginPattern.match(login).hasMatch()) return fail("bad login");
        if (seen.contains(login.toLower())) return fail("duplicate login");
        seen.insert(login.toLower());
        out.append(QVariantMap{{"login", login}});
    }
    return out;
}
QVariantList Backend::credits() const {
    QFile file(":/credits.json");
    if (!file.open(QIODevice::ReadOnly)) return {};
    return parseCredits(file.read(1 << 20));
}
QVariantList Backend::changelogs() const {
    const QDir dir(qEnvironmentVariable("OMAMOBILE_CHANGES", QStringLiteral("/usr/share/omamobile/changes")));
    const QDir db(qEnvironmentVariable("OMAMOBILE_PACMAN_LOCAL", QStringLiteral("/var/lib/pacman/local")));
    QFile pacman(qEnvironmentVariable("OMAMOBILE_PACMAN_LOG", QStringLiteral("/var/log/pacman.log")));
    QString log;
    if (pacman.open(QIODevice::ReadOnly)) { pacman.seek(qMax(0, pacman.size() - (1 << 21))); log = QString::fromUtf8(pacman.readAll()); }
    QVariantList all;
    const auto add = [&](const QString &path, const QString &package, const QString &title) {
        QFile f(path);
        // pacman keeps a folder NAME-VERSION-RELEASE for each package
        const auto found = db.entryList({package + "-[0-9]*"}, QDir::Dirs);
        if (found.isEmpty() || !f.open(QIODevice::ReadOnly)) return;
        const auto text = QString::fromUtf8(f.read(1 << 20));
        // "# Changelog: phone shell (whose it is)"
        auto name = title.isEmpty() ? text.section('\n', 0, 0).section(':', 1).section(" (", 0, 0).trimmed() : title;
        if (name.isEmpty()) name = package;
        name[0] = name[0].toUpper();
        const auto changes = parseChangelog(text);
        const auto version = found.first().mid(package.size() + 1);
        const auto update = lastUpdate(log, package, version);
        const auto day = QDate::fromString(update["day"].toString(), Qt::ISODate);
        if (!changes.isEmpty()) all.append(QVariantMap{{"title", name}, {"version", version}, {"updated", day.isValid() ? QLocale().toString(day, "d MMMM") : QString()},
            {"changes", update.isEmpty() ? changes : markNew(changes, update["from"].toString(), version)}});
    };
    for (const auto &file : dir.entryInfoList({"*.md"}, QDir::Files, QDir::Name)) add(file.filePath(), file.completeBaseName(), {});
    add(qEnvironmentVariable("OMAMOBILE_KEYBOARD_CHANGES", QStringLiteral("/usr/share/omamobile/keyboard-changelog.md")), "squeekboard-omamobile", tr("Keyboard"));
    return all;
}
QStringList Backend::catalogProblems() const {
    QStringList problems;
    if (!m_catalog.contains("root")) problems.append("Missing root page");
    for (auto page = m_catalog.begin(); page != m_catalog.end(); ++page) {
        QSet<QString> ids;
        for (const auto &value : page.value().toObject()["rows"].toArray()) {
            const auto row = value.toObject();
            const auto id = row["id"].toString();
            if (id.isEmpty() || ids.contains(id)) problems.append("Duplicate or empty row ID");
            ids.insert(id);
            if (row.contains("command") || row.contains("notice") || !m_catalog.contains(row["page"].toString()))
                problems.append("Unsupported route");
        }
    }
    return problems;
}
void Backend::reloadTheme() {
    QFile file(m_themeFile);
    if (file.open(QIODevice::ReadOnly)) {
        QFile shell(QFileInfo(m_themeFile).absolutePath() + "/shell.toml");
        QByteArray shellBytes;
        if (shell.open(QIODevice::ReadOnly)) shellBytes = shell.read(262145);
        // the person's own file goes over the theme's, as in Omarchy's shell: the font size is in it
        QFile own(QDir::homePath() + "/.config/omarchy/shell.toml");
        if (own.open(QIODevice::ReadOnly)) shellBytes += "\n" + own.read(262144 - shellBytes.size());
        QString family = qEnvironmentVariable("OMARCHY_MENU_FONT").trimmed();
        if (family.isEmpty()) family = "monospace";
        m_themeTokens = SettingsTheme::tokens(file.read(262145), shellBytes, family, m_themeTokens);
        m_background = m_themeTokens["background"].value<QColor>();
        m_foreground = m_themeTokens["foreground"].value<QColor>();
        m_accent = m_themeTokens["accent"].value<QColor>();
        m_muted = m_themeTokens["muted"].value<QColor>();
    }
    const auto existing = m_watcher.files() + m_watcher.directories();
    for (const auto &path : {m_themeFile, QFileInfo(m_themeFile).absolutePath()+"/shell.toml", QFileInfo(m_themeFile).absolutePath(),
                            QDir::homePath() + "/.local/state/omarchy/current",
                            QDir::homePath() + "/.config/omarchy/shell.toml", QDir::homePath() + "/.config/omarchy"})
        if (QFileInfo::exists(path) && !existing.contains(path)) m_watcher.addPath(path);
    if (m_roundingQuery.state() == QProcess::NotRunning) {
        const auto generation = ++m_roundingGeneration;
        m_roundingQuery.start("/usr/bin/hyprctl", {"-j", "getoption", "decoration:rounding"});
        QTimer::singleShot(1000, &m_roundingQuery, [this, generation] {
            if (generation == m_roundingGeneration && m_roundingQuery.state() != QProcess::NotRunning)
                m_roundingQuery.kill();
        });
    }
    emit themeChanged();
}
QString Backend::icon(const QString &name) const {
    if (!QRegularExpression("^[a-z-]{1,32}$").match(name).hasMatch()) return {};
    QFile file(":/icons/" + name + ".svg");
    if (!file.open(QIODevice::ReadOnly)) return {};
    auto svg = file.readAll();
    svg.replace("#9ece6a", m_accent.name().toUtf8());
    return "data:image/svg+xml;base64," + QString::fromLatin1(svg.toBase64());
}
