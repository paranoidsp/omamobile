// SPDX-License-Identifier: MIT
#include "settingsstore.h"
#include "changelog.h"
#include "outlive.h"
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QHash>
#include <QSaveFile>
#include <QSet>
#include <QTimer>
#include <algorithm>
#include <csignal>
#include <cstdio>
#include <time.h>
#include <unistd.h>

namespace {
// The home page's categories, in order. A setting's schema `page` names its category; a page this list does not
// know joins System. Recent changes, Profiles and Advanced are views, not schema pages.
struct Category { const char *name, *icon, *blurb; };
const Category kCategories[] = {
    {"Display", "display", "Font size, brightness, night light, theme"},
    {"Keyboard", "keyboard", "Vibration, height, language, corrections, words"},
    {"Sound & Haptics", "sound", "Sound mode, vibration, do not disturb"},
    {"Power & Battery", "battery", "Charging, sleep and the wake heartbeat"},
    {"Connectivity", "network", "Wi-Fi, mobile data, hotspot, Bluetooth"},
    {"Calls", "call", "Call audio and routing"},
    {"Lock & Security", "lock", "Pattern, password, fingerprint, location"},
    {"Desktop mode", "desktop", "A big screen, keyboard and mouse"},
    {"System", "system", "Updates, time zone, housekeeping"},
};
const QRegularExpression kId("\\A[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+\\z");
const QRegularExpression kCommit("\\A[0-9a-f]{7,40}\\z");
constexpr int kStreamMs = 30000;   // longer than the CLI's own limits (8 s a probe, two in a row): it hung itself
}

// OMAMOBILE_SETTINGS_TIMING=1: how long each step of a start took, in ms since the process started, on stderr
void settingsTiming(const char *what) {
    static const bool on = qEnvironmentVariableIntValue("OMAMOBILE_SETTINGS_TIMING") > 0;
    if (!on) return;
    static const double started = [] {   // field 22 of /proc/self/stat: clock ticks since boot (10 ms steps)
        QFile f("/proc/self/stat");
        if (!f.open(QIODevice::ReadOnly)) return 0.0;
        const auto all = f.readAll();
        return all.mid(all.lastIndexOf(')') + 2).split(' ').value(19).toDouble() / double(sysconf(_SC_CLK_TCK));
    }();
    timespec now{};
    clock_gettime(CLOCK_BOOTTIME, &now);
    std::fprintf(stderr, "timing: %5.0f ms %s\n", (double(now.tv_sec) + double(now.tv_nsec) / 1e9 - started) * 1000, what);
}

SettingsStore::SettingsStore(QObject *parent) : QObject(parent) {
    const auto env = QProcessEnvironment::systemEnvironment();
    m_program = env.value("OMAMOBILE_SETTINGS_CLI", "/usr/bin/omamobile-set");
    m_passwordCli = env.value("OMAMOBILE_PASSWORD_CLI", "/usr/bin/omamobile-password");
    m_passwordSock = env.value("OMAMOBILE_PASSWORD_SOCK", "/run/omamobile/password.sock");
    m_patternCli = env.value("OMAMOBILE_PATTERN_CLI", "/usr/bin/omamobile-pattern");
    m_rootAction = env.value("OMAMOBILE_ROOT_ACTION", "/usr/lib/omamobile-settings/backends/root.sh");
    m_rootActions = env.value("OMAMOBILE_ROOT_ACTIONS", "/usr/share/omamobile/settings-root.d");
    m_pkexec = env.value("OMAMOBILE_PKEXEC", "/usr/bin/pkexec");
    m_shotFile = env.value("OMAMOBILE_SETTINGS_SHOT");
    m_shotRoute = env.value("OMAMOBILE_SETTINGS_SHOT_ROUTE", "home");
    // the profile switch (omamobile-fleet-agent): on PATH once packaged, else the copy the fleet installs
    m_profileTool = env.value("OMAMOBILE_PROFILE_TOOL");
    if (m_profileTool.isEmpty())
        for (const auto &c : {QStringLiteral("/usr/bin/omamobile-profile"), QStringLiteral("/var/lib/omamobile/profile/bin/omamobile-profile")})
            if (QFileInfo(c).isFile()) { m_profileTool = c; break; }
    // reload when the world changes under us: the active profile (fleet-agent writes current.json by rename, so watch
    // its directory too) and the user repo's branch heads (every set/revert/push moves one)
    const auto home = QDir::homePath();
    const auto profileFile = env.value("OMAMOBILE_PROFILE_FILE", "/var/lib/omamobile/profile/current.json");
    const auto repo = env.value("OMAMOBILE_SETTINGS_REPO", env.value("XDG_DATA_HOME", home + "/.local/share") + "/omamobile-user/repo");
    m_watchFiles = {profileFile, repo + "/.git/HEAD", repo + "/.git/packed-refs"};
    m_watchDirs = {QFileInfo(profileFile).absolutePath(), repo + "/.git/refs/heads", repo + "/.git/refs/heads/phone"};
    m_outside.setSingleShot(true);
    m_outside.setInterval(500);
    connect(&m_outside, &QTimer::timeout, this, [this] {
        if (m_busy || !m_switchingTo.isEmpty()) { m_outside.start(); return; }   // our own change is still running; it refreshes itself
        rewatch();
        refresh();
    });
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this] { m_outside.start(); });
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this] { m_outside.start(); });
    rewatch();
    m_pendingPoll.setSingleShot(true);
    connect(&m_pendingPoll, &QTimer::timeout, this, [this] { ++m_pendingPolls; fetchPending(); });
    // and when the window comes back after being away (a change made while we were in the background)
    if (auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        connect(app, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState st) {
            if (st != Qt::ApplicationActive) { m_wasInactive = true; if (m_unsaved > 0) save(); return; }
            if (!m_wasInactive) return;
            m_wasInactive = false;
            if (m_stale || m_full) return;   // still starting: the first read is on its way
            // The quick settings may have switched anything meanwhile: the page on screen is read again, and only that,
            // since this runs after every look at another app. Its rows keep the values seen last until the new ones
            // are there (under a second), without a busy sign.
            m_returned = true;
            startStream();
            if (!m_stream) return;
            m_quiet = true;
            emit busyChanged();
            // a slow command: from here on its row says it is not known, as when a page opens
            QTimer::singleShot(1000, m_stream, [this] {
                if (!m_quiet) return;
                m_quiet = false;
                emit busyChanged();
                m_verified.subtract(m_asked);
                changedNow();
            });
        });
    // before the pages hear of it: what they still save then goes through set() below
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { m_closing = true; nextChange(); });
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(env.value("OMAMOBILE_SETTINGS_SAVE_MS", "5000").toInt());
    connect(&m_saveTimer, &QTimer::timeout, this, &SettingsStore::save);
    m_flush.setSingleShot(true);
    m_flush.setInterval(40);   // answers that come together are drawn together
    connect(&m_flush, &QTimer::timeout, this, &SettingsStore::changedNow);
    m_cacheFile = env.value("OMAMOBILE_SETTINGS_STATE", env.value("XDG_STATE_HOME", home + "/.local/state") + "/omamobile-settings") + "/app-cache.json";
    QTimer::singleShot(0, this, [this] { if (!m_begun) reload(); });
    loadCache();
    QTimer::singleShot(15000, this, [this] { if (m_loading) { m_loading = false; emit changed(); } });
}

SettingsStore::~SettingsStore() {
    if (m_unsaved > 0) { m_closing = true; run({"save"}, [](int, const QByteArray &, const QByteArray &) {}); }   // after the changes still running
    Outlive::release(this);
    // let the reader stop its probes: killed outright (what QProcess does), it would leave a hung one behind
    if (m_stream) { m_stream->disconnect(this); m_stream->terminate(); m_stream->waitForFinished(500); }
}

void SettingsStore::rewatch() {
    // a path replaced by rename drops out of the watcher: add back whatever exists now
    const auto have = m_watch.files() + m_watch.directories();
    QStringList add;
    for (const auto &p : m_watchFiles + m_watchDirs)
        if (!have.contains(p) && QFileInfo::exists(p)) add << p;
    // inotify is not recursive: watch each missing directory's closest existing ancestor so creation is seen
    for (const auto &d : std::as_const(m_watchDirs)) {
        if (QFileInfo::exists(d)) continue;
        for (auto up = QFileInfo(d).path(); up.size() > QDir::homePath().size() || !up.startsWith(QDir::homePath()); up = QFileInfo(up).path()) {
            if (!QFileInfo::exists(up)) { if (up == "/") break; continue; }
            if (!have.contains(up) && !add.contains(up)) add << up;
            break;
        }
    }
    if (!add.isEmpty()) m_watch.addPaths(add);
}

void SettingsStore::run(const QStringList &args, std::function<void(int, const QByteArray &, const QByteArray &)> done,
                        const QString &program, const QByteArray &input, int timeoutMs) {
    const auto prog = program.isEmpty() ? m_program : program;
    if (!QFileInfo(prog).isExecutable() && !(prog == "/usr/bin/python3" && QFileInfo(prog).exists())) { done(127, {}, QFileInfo(prog).fileName().toUtf8() + " is not installed"); return; }
    auto *p = new QProcess(this);
    p->setProgram(prog);
    p->setArguments(args);
    if (!Outlive::asksOnly(args)) {
        QStringList before;   // closing: the last change waits for those still running, or an older value could win
        if (m_closing)
            for (auto *o : findChildren<QProcess *>(Qt::FindDirectChildrenOnly))
                if (o->property("outlive").toBool() && o->state() != QProcess::NotRunning) before << QString::number(o->processId());
        if (!before.isEmpty()) {
            p->setProgram("/bin/sh");
            p->setArguments(QStringList{"-c", "n=0; for p in $1; do while [ $n -lt 600 ] && kill -0 $p 2>/dev/null; do n=$((n + 1)); sleep 0.1; done; done; shift; exec \"$@\"",
                                        "sh", before.join(' '), prog} + args);
        }
        Outlive::prepare(p);
    }
    ++m_busy; emit busyChanged();
    auto finish = [this, p, done](int code) {
        if (p->property("done").toBool()) return;
        p->setProperty("done", true);
        const auto out = Outlive::read(p), err = Outlive::read(p, true);
        p->deleteLater();
        --m_busy; emit busyChanged();
        done(code, out, err);
    };
    QTimer::singleShot(timeoutMs, p, [p] { p->kill(); });
    connect(p, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus st) { finish(st == QProcess::NormalExit ? code : 128); });
    connect(p, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) finish(127); });
    if (!input.isEmpty())   // secrets go on stdin, never as an argument
        connect(p, &QProcess::started, p, [p, input] { p->write(input); p->closeWriteChannel(); });
    p->start();
}

void SettingsStore::reload() { refresh(); }

// Everything again: the journal's values, the live values of the page on screen, and the lists around them.
void SettingsStore::refresh() {
    m_begun = m_full = true;
    startStream();
}

void SettingsStore::show(const QString &scope) {
    if (scope.isEmpty() || scope == m_scope) return;
    m_scope = scope;
    // after this turn of the event loop: opening the app on a page shows its home first, in the same turn
    QTimer::singleShot(0, this, [this, scope] {
        if (scope != m_scope || (m_stream && m_streamScope == m_scope)) return;
        startStream();
    });
}

void SettingsStore::stopStream() {
    if (!m_stream) return;
    auto *p = m_stream;
    m_stream = nullptr;
    p->disconnect(this);
    connect(p, &QProcess::finished, p, &QObject::deleteLater);
    QTimer::singleShot(2000, p, [p] { p->kill(); });
    p->terminate();   // it stops its probes
    --m_busy; emit busyChanged();
}

// One reader at a time: a newer one makes the running one's answers old.
void SettingsStore::startStream() {
    stopStream();
    m_quiet = false;
    m_streamScope = m_scope;
    m_streamSettled = m_settled;
    m_unread.clear();
    m_asked.clear();
    QStringList args{"build", "--stream"};
    if (m_scope.startsWith("category:")) args << "--page" << m_scope.mid(9);
    else if (m_scope.startsWith("id:")) args << "--id" << m_scope.mid(3);
    else args << (m_scope == "all" ? "--all" : "--glance");
    auto *p = new QProcess(this);
    m_stream = p;
    ++m_busy; emit busyChanged();
    connect(p, &QProcess::readyReadStandardOutput, this, &SettingsStore::readStream);
    connect(p, &QProcess::finished, this, [this] { readStream(); streamEnded(); });
    connect(p, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) streamEnded(); });
    QTimer::singleShot(kStreamMs, p, [p] { p->kill(); });
    p->setStandardErrorFile(QProcess::nullDevice());
    p->start(m_program, args);
}

void SettingsStore::readStream() {
    while (m_stream && m_stream->canReadLine()) {
        const auto line = QJsonDocument::fromJson(m_stream->readLine()).object();
        const auto type = line.value("type").toString();
        if (type == "build") {
            const auto head = m_head, profile = m_profile;
            loadBuild(line);
            settingsTiming("journal values");
            if (m_full || head != m_head || profile != m_profile) { m_full = m_returned = false; afterBuild(); }
            else if (m_returned) {
                m_returned = false;
                // a row that is not being read now may have changed too: its own page reads it when it opens
                m_verified.intersect(m_asked);
                // the reader itself took longer than the quiet second: nothing was asked yet when that ended
                if (!m_quiet) { m_verified.subtract(m_asked); changedNow(); }
                // what changes without the journal's head: a change waiting to be kept, and the pattern
                if (!m_pending.isEmpty() || !QDir(QFileInfo(m_cacheFile).absolutePath() + "/pending").isEmpty()) fetchPending();
                if (m_scope == "category:Lock & Security") fetchPattern();
            }
        } else if (type == "live") {
            loadLive(line);
        } else if (type == "choices") {
            for (auto &v : m_all) {
                auto s = v.toMap();
                if (s.value("id").toString() != line.value("id").toString()) continue;
                s["choices"] = line.value("choices").toArray().toVariantList();
                v = s;
            }
            m_flush.start();
        }
    }
}

// The reader is done, or died. Whatever it was asked and did not answer is not known.
void SettingsStore::streamEnded() {
    if (!m_stream) return;
    m_stream->deleteLater();
    m_stream = nullptr;
    m_quiet = false;
    --m_busy; emit busyChanged();
    // not even the journal: what is drawn is the last run's and stays faded
    if (m_stale) say(tr("The settings on this phone could not be read."), true);
    m_unread += m_asked;
    m_asked.clear();
    changedNow();
    if (m_loading) { m_loading = false; emit changed(); }   // no answer at all (no CLI): the classic pages, not a spinner
    settingsTiming(m_unread.isEmpty() ? "page live" : "page done, some values could not be read");
    if (!m_stale && m_ready) saveCache();
}

void SettingsStore::afterBuild() {
    if (!m_profileTool.isEmpty())
        run({m_profileTool, "list"}, [this](int c, const QByteArray &o, const QByteArray &) {
            if (c != 0) return;
            QStringList names;
            for (auto line : QString::fromUtf8(o).split('\n', Qt::SkipEmptyParts)) {
                const auto n = line.remove(0, 2).trimmed();   // "* active" / "  other"
                if (!n.isEmpty()) names << n;
            }
            if (names != m_profiles || !m_profilesKnown) { m_profiles = names; m_profilesKnown = true; emit changed(); }
            for (const auto &n : names)   // each one's own title and words; a tool without them leaves the name
                run({m_profileTool, "describe", n}, [this, n](int c2, const QByteArray &o2, const QByteArray &) {
                    const auto d = QJsonDocument::fromJson(o2).object();
                    const QVariantMap text{{"title", d.value("title").toString()}, {"summary", d.value("summary").toString()}};
                    if (c2 != 0 || m_profileTexts.value(n).toMap() == text) return;
                    m_profileTexts.insert(n, text); emit changed();
                }, QStringLiteral("/usr/bin/python3"));
        }, QStringLiteral("/usr/bin/python3"));
    else if (!m_profilesKnown) { m_profilesKnown = true; emit changed(); }   // no tool: no profiles to offer
    run({"history", "--json", "-n", "200"}, [this](int c, const QByteArray &o, const QByteArray &) {
        if (c == 0) { m_history = QJsonDocument::fromJson(o).array().toVariantList(); emit historyChanged(); }
    });
    fetchPending();
    fetchPattern();
}

void SettingsStore::fetchPattern() {
    run({"state"}, [this](int c, const QByteArray &o, const QByteArray &) {
        const auto line = QString::fromUtf8(o).trimmed().section('\n', 0, 0);
        m_patternState = c == 127 ? QString() : (line.isEmpty() ? QStringLiteral("unset") : line);
        emit changed();
    }, m_patternCli);
}

// A change that waits to be kept (display scale): the phone already runs the new value, so show it and the
// keep banner as soon as the set returns, not after the slow live probe (that took longer than the 15 s
// window on the OP7: settings-scale-stale-window, 2026-12-21).
void SettingsStore::fetchPending() {
    // the deadline counts from when we asked: the CLI takes ~2 s to start on the OP7, and counting from its answer
    // made the banner say 9 s when 7 were left
    const auto asked = QDateTime::currentMSecsSinceEpoch();
    run({"pending"}, [this, asked](int c, const QByteArray &o, const QByteArray &) {
        if (c != 0) return;
        const bool hadPending = !m_pending.isEmpty();
        const auto oldPending = m_pending;
        m_pending.clear();
        // "ID OLD -> NEW, reverts in N s"
        static const QRegularExpression re(QStringLiteral("^(\\S+) (.*) -> (.*), reverts in (\\d+) s$"));
        for (const auto &line : QString::fromUtf8(o).split('\n', Qt::SkipEmptyParts)) {
            const auto m = re.match(line);
            if (!m.hasMatch()) { m_pending.append(QVariantMap{{"id", line.section(' ', 0, 0)}, {"text", line}}); continue; }
            const auto id = m.captured(1);
            const auto title = setting(id).value("title", id).toString();
            // the phone runs the new value until it is kept or goes back: show that value, marked pending
            const auto type = setting(id).value("type").toString();
            const auto deflt = setting(id).value("default");
            auto typed = [&type, &deflt](const QString &t) -> QVariant {
                if (t == "(default)") return deflt;
                if (type == "bool") return t == "on";
                if (type == "int" || type == "float") return t.toDouble();
                return t;
            };
            // the banner counts down to the deadline itself, every second
            m_pending.append(QVariantMap{{"id", id}, {"title", title}, {"value", typed(m.captured(3))}, {"now", display(typed(m.captured(3)), id)},
                {"was", display(typed(m.captured(2)), id)},
                {"deadline", asked + m.captured(4).toLongLong() * 1000},
                {"text", tr("Keep %1 at %2? It goes back to %3 in %4 s.")
                .arg(title, display(typed(m.captured(3)), id), display(typed(m.captured(2)), id), m.captured(4))}});
        }
        // gone from the list: it went back, or it was kept (here, from a shell or by an agent). Either way ask the
        // backend what the phone runs now: the quick reload keeps the last probe's live state, taken while it waited
        // (Wi-Fi showed Off, and was missing from the page summary, ~20 s after it was back on, OP7 0.2.0-18/19)
        for (const auto &o : oldPending) {
            const auto id = o.toMap().value("id").toString();
            if (id.isEmpty() || std::any_of(m_pending.cbegin(), m_pending.cend(), [&id](const QVariant &n) { return n.toMap().value("id").toString() == id; }))
                continue;
            m_justSet.remove(id);   // the journal may have nothing for it: keep the live value below
            run({"get", id, "--live", "--json"}, [this, id](int c, const QByteArray &out, const QByteArray &) {
                if (c != 0) return;
                const auto live = QJsonDocument::fromJson(out).object().value("value").toVariant();
                if (!live.isValid() || live.isNull()) return;
                for (auto &v : m_all) {
                    auto st = v.toMap();
                    if (st.value("id").toString() != id) continue;
                    st["live"] = live;
                    v = st;
                }
                m_verified.insert(id);
                m_unread.remove(id);
                changedNow();
            });
        }
        qint64 next = -1;   // ms until the earliest deadline
        for (const auto &v : std::as_const(m_pending)) {
            const auto d = v.toMap().value("deadline");
            if (d.isValid()) { const auto left = d.toLongLong() - QDateTime::currentMSecsSinceEpoch(); next = next < 0 ? left : qMin(next, left); }
        }
        if (next >= 0 && m_pendingPolls < 60) m_pendingPoll.start(int(qMax<qint64>(next + 700, 1000)));
        else if (m_pending.isEmpty()) { m_pendingPoll.stop(); m_pendingPolls = 0; }
        derive();
        ++m_revision;
        emit changed();
        if (hadPending && m_pending.isEmpty()) refresh();   // kept or gone back: show what the phone runs now
    });
}

void SettingsStore::setPattern(const QString &digits) {
    // digits 1-9, 4 to 9 of them, none twice: the verifier's own input rule
    static const QRegularExpression shape("\\A[1-9]{4,9}\\z");
    if (!shape.match(digits).hasMatch() || QSet<QChar>(digits.begin(), digits.end()).size() != digits.size()) {
        emit patternSaved(false, tr("That pattern can't be used."));
        return;
    }
    const auto user = qEnvironmentVariable("USER");
    run({m_patternCli, "set", "--user", user}, [this](int code, const QByteArray &, const QByteArray &err) {
        // 126/127: pkexec's "not authorised" / dismissed
        QString why = code == 126 || code == 127 ? tr("Not saved: the password was not confirmed.")
                                                 : QString::fromUtf8(err).trimmed().section('\n', -1);
        emit patternSaved(code == 0, code == 0 ? tr("Pattern saved. The next lock asks for your password once.") : why);
        reload();
    }, m_pkexec, digits.toUtf8() + "\n");
}

bool SettingsStore::passwordChangeable() const {
    return QFileInfo(m_passwordCli).isExecutable() && QFileInfo::exists(m_passwordSock);
}

// Only with a recorder that can do it (omamobile-battery-stats 0.5): its package declares the root action.
bool SettingsStore::historyDeletable() const {
    QFile f(m_rootActions + "/50-battery-history.conf");
    return f.open(QIODevice::ReadOnly) && f.readAll().contains("\nbattery_history_delete ");
}

// Only with a keyboard that reads them (squeekboard-omamobile 1.43.1-24 has this file)
bool SettingsStore::keyboardWords() const {
    return QFileInfo::exists(qEnvironmentVariable("OMAMOBILE_KEYBOARD_WORDS", QStringLiteral("/usr/share/omamobile/keyboard-words")));
}

// The keyboard's changelog, from its own package (squeekboard-omamobile 1.43.1-33 has this file)
QVariantList SettingsStore::keyboardChanges() const {
    QFile f(qEnvironmentVariable("OMAMOBILE_KEYBOARD_CHANGES", QStringLiteral("/usr/share/omamobile/keyboard-changelog.md")));
    if (!f.open(QIODevice::ReadOnly)) return {};
    return parseChangelog(QString::fromUtf8(f.read(1 << 20)));
}

// The one that is installed: pacman keeps a folder NAME-VERSION for each package
QString SettingsStore::keyboardVersion() const {
    const QDir db(qEnvironmentVariable("OMAMOBILE_PACMAN_LOCAL", QStringLiteral("/var/lib/pacman/local")));
    const QString name = QStringLiteral("squeekboard-omamobile-");
    for (const auto &e : db.entryList({name + "[0-9]*"}, QDir::Dirs)) return e.mid(name.size());
    return {};
}

// Not a setting: there is nothing to undo, so it leaves no entry in Recent changes.
void SettingsStore::deleteHistory() {
    run({"battery_history_delete", "yes"}, [this](int code, const QByteArray &out, const QByteArray &) {
        const auto why = QJsonDocument::fromJson(out).object().value("error").toString();
        emit historyDeleted(code == 0, code == 0 ? QString() : why.isEmpty() ? tr("It did not work.") : why);
    }, m_rootAction, {}, 60000);
}

void SettingsStore::changePassword(const QString &current, const QString &next) {
    if (current.contains(QChar(0)) || next.contains(QChar(0))) {   // it ends each password on the pipe
        emit passwordDone({{"ok", false}, {"changed", false}, {"error", tr("The new password has a character that can't be used.")}});
        return;
    }
    // Nothing here is logged or kept. The helper goes on by itself if the app is closed.
    run({"change"}, [this](int, const QByteArray &out, const QByteArray &) {
        auto r = QJsonDocument::fromJson(out).object().toVariantMap();
        if (!r.contains("ok")) r = {{"ok", false}, {"error", tr("No answer from the system. The change may or may not have worked: try the new password first.")}};
        emit passwordDone(r);
    }, m_passwordCli, current.toUtf8() + '\0' + next.toUtf8() + '\0', 240000);
}

void SettingsStore::loadBuild(const QJsonObject &doc) {
    const auto rev = doc.value("rev").toString(), profile = doc.value("profile").toString();
    // someone else moved the journal or the profile: what we had read may not be so any more
    if (!m_stale && !m_ownChange && (rev != m_head || profile != m_profile)) m_verified.clear();
    m_ownChange = false;
    m_stale = false;
    QHash<QString, QVariantMap> before;
    for (const auto &v : std::as_const(m_all)) before.insert(v.toMap().value("id").toString(), v.toMap());
    m_all.clear();
    m_asked.clear();
    for (const auto &r : doc.value("settings").toArray()) {
        auto s = r.toObject().toVariantMap();
        const auto id = s.value("id").toString();
        // what the last probe knew stays until this one answers, except the live state of the setting just changed,
        // which the journal now has
        const auto b = before.value(id);
        if (b.contains("available")) s["available"] = b.value("available");
        if (b.contains("choices") && !s.contains("choices")) s["choices"] = b.value("choices");
        if (b.contains("live") && !m_justSet.contains(id)) s["live"] = b.value("live");
        if (s.take("probing").toBool()) m_asked.insert(id);
        m_all.append(s);
    }
    std::stable_sort(m_all.begin(), m_all.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("order", 1000).toInt() < b.toMap().value("order", 1000).toInt();
    });
    m_phone = doc.value("phone").toString();
    m_profile = profile;
    m_head = rev;
    for (const auto &id : std::as_const(m_streamSettled))
        if (m_settled.remove(id) && !willSet(id)) m_saving.remove(id);   // this build has it
    m_streamSettled.clear();
    m_ready = !m_all.isEmpty();
    m_loading = false;
    derive();
    ++m_revision;
    emit changed();
}

void SettingsStore::loadLive(const QJsonObject &line) {
    const auto id = line.value("id").toString();
    if (!m_asked.remove(id)) return;
    if (m_saving.contains(id)) return;   // read before our change: the refresh after it reads again
    const auto known = line.value("available");
    const bool failed = known.isNull() || line.contains("error");
    for (auto &v : m_all) {
        auto s = v.toMap();
        if (s.value("id").toString() != id) continue;
        if (known.isBool()) s["available"] = known.toBool();
        if (line.contains("note")) s["note"] = line.value("note").toString();
        if (line.contains("live")) { s["live"] = line.value("live").toVariant(); m_justSet.remove(id); }
        v = s;
    }
    if (failed) { m_unread.insert(id); m_verified.remove(id); }
    else m_verified.insert(id);
    if (!m_flush.isActive()) m_flush.start();
}

void SettingsStore::changedNow() {
    m_flush.stop();
    const bool was = m_checking;
    if (!derive() && was == m_checking) return;   // the same rows: nothing to draw again
    ++m_revision;
    emit changed();
}

// m_all -> the rows the app draws. True if anything differs.
bool SettingsStore::derive() {
    static const QHash<QString, QString> alias{{"Lock", "Lock & Security"}, {"Security", "Lock & Security"},
        {"Power", "Power & Battery"}, {"Battery", "Power & Battery"}, {"Sound", "Sound & Haptics"}, {"Haptics", "Sound & Haptics"}};
    QSet<QString> known;
    for (const auto &c : kCategories) known.insert(c.name);
    const auto old = m_settings;
    m_settings.clear();
    for (const auto &row : std::as_const(m_all)) {
        auto s = row.toMap();
        const auto id = s.value("id").toString();
        // its hardware or command is not on this phone, or nobody has looked yet (the first start after the install)
        if (!s.value("available", !s.value("wants_check").toBool()).toBool()) continue;
        // the phone's real state where the journal has no say (nothing chosen, or a state the quick settings change).
        // Until the probe answers it is the last value seen, and without one none: never the default as if it were real
        const bool live = s.value("wants_live").toBool();
        if (live && (s.contains("live") || !m_justSet.contains(id))) s["value"] = s.value("live");
        if (live && m_unread.contains(id)) { s["unread"] = true; s["value"] = QVariant(); }
        else if (m_stale || (live && !m_verified.contains(id))) s["checking"] = true;
        // short page names from other packages' fragments ("Lock", "Power") land in their category
        if (alias.contains(s.value("page").toString())) s["page"] = alias.value(s.value("page").toString());
        if (!known.contains(s.value("page").toString())) s["page"] = "System";
        // a change waiting to be kept: the phone runs its new value, whatever the journal says yet
        for (const auto &p : std::as_const(m_pending)) {
            const auto pm = p.toMap();
            if (pm.value("id").toString() != id || !pm.contains("value")) continue;
            s["value"] = pm.value("value"); s["pending"] = true;
            s.remove("checking"); s.remove("unread");
        }
        // our own change, being saved: its new value, marked, until the backend has applied (or refused) it
        if (m_saving.contains(id)) {
            s["value"] = m_saving.value(id); s["saving"] = true;
            s.remove("checking"); s.remove("unread");
        }
        m_settings.append(s);
    }
    // a setting that does nothing while another one is off: greyed out, its value kept
    for (auto &v : m_settings) {
        auto s = v.toMap();
        const auto needs = s.value("needs").toString();
        if (needs.isEmpty()) continue;
        for (const auto &o : std::as_const(m_settings)) {
            const auto other = o.toMap();
            if (other.value("id").toString() == needs && other.value("value").typeId() == QMetaType::Bool && !other.value("value").toBool())
                s["offBecause"] = other.value("title");
        }
        v = s;
    }
    m_checking = m_stale || !m_asked.isEmpty();
    rebuildCategories();
    return old != m_settings;
}

// The rows of the last run, drawn in the first frame while the CLI starts. All of them are `checking` until it answers.
void SettingsStore::loadCache() {
    QFile f(m_cacheFile);
    if (!QFileInfo(m_program).isExecutable() || !f.open(QIODevice::ReadOnly)) return;
    const auto doc = QJsonDocument::fromJson(f.readAll()).object();
    if (doc.value("app").toString() != version() || doc.value("cli").toString() != m_program) return;
    m_all = doc.value("settings").toArray().toVariantList();
    if (m_all.isEmpty()) return;
    m_history = doc.value("history").toArray().toVariantList();
    m_phone = doc.value("phone").toString();
    m_profile = doc.value("profile").toString();
    m_head = doc.value("rev").toString();
    m_patternState = doc.value("pattern").toString();
    m_stale = m_ready = true;
    m_loading = false;
    derive();
    settingsTiming("cached rows");
}

void SettingsStore::saveCache() const {
    QJsonArray rows;
    for (const auto &v : std::as_const(m_all)) if (!v.toMap().value("secret").toBool()) rows.append(QJsonObject::fromVariantMap(v.toMap()));
    QDir().mkpath(QFileInfo(m_cacheFile).absolutePath());
    QSaveFile f(m_cacheFile);
    if (!f.open(QIODevice::WriteOnly)) return;
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(QJsonObject{{"app", version()}, {"cli", m_program}, {"phone", m_phone}, {"profile", m_profile}, {"rev", m_head},
        {"pattern", m_patternState}, {"history", QJsonArray::fromVariantList(m_history.mid(0, 20))}, {"settings", rows}}).toJson(QJsonDocument::Compact));
    f.commit();
}

void SettingsStore::rebuildCategories() {
    m_categories.clear();
    m_changedCount = 0;
    for (const auto &c : kCategories) {
        QStringList glance;
        int count = 0, changed = 0;
        bool checking = false;
        for (const auto &v : std::as_const(m_settings)) {
            const auto s = v.toMap();
            if (s.value("page").toString() != c.name) continue;
            ++count;
            if (s.value("layer").toString() != "default") ++changed;
            if (s.value("glance").toBool() && glance.size() < 3 && s.value("value").isValid() && !s.value("value").isNull())
            {
                const auto shown = display(s.value("value"), s.value("id").toString()).toLower();
                const auto name = s.value("short", s.value("title")).toString();
                glance.append(name.isEmpty() ? shown : QString("%1 %2").arg(name, shown));   // short = "" shows the value alone
                checking = checking || s.value("checking").toBool();
            }
        }
        m_changedCount += changed;
        m_categories.append(QVariantMap{{"name", c.name}, {"icon", c.icon}, {"blurb", c.blurb}, {"count", count},
                                        {"changed", changed}, {"checking", checking}, {"glance", glance.isEmpty() ? QString(c.blurb) : glance.join("  ·  ")}});
    }
}

QVariantMap SettingsStore::setting(const QString &id) const {
    for (const auto &v : m_settings) if (v.toMap().value("id").toString() == id) return v.toMap();
    return {};
}

QVariantMap SettingsStore::category(const QString &name) const {
    for (const auto &v : m_categories) if (v.toMap().value("name").toString() == name) return v.toMap();
    return {};
}

QVariantList SettingsStore::settingsIn(const QString &category) const {
    QVariantList out;
    for (const auto &v : m_settings) if (v.toMap().value("page").toString() == category) out.append(v);
    return out;
}

QVariantList SettingsStore::search(const QString &query) const {
    const auto phrase = query.simplified();
    const auto words = phrase.split(' ', Qt::SkipEmptyParts);   // every word, in any order
    if (words.isEmpty()) return {};
    const auto allIn = [&words](const QString &text) {
        return std::all_of(words.begin(), words.end(), [&text](const QString &w) { return text.contains(w, Qt::CaseInsensitive); });
    };
    QVariantList ranked[6];   // the words as typed come first; inside a rank the order stays as it was
    for (const auto &v : m_settings) {
        const auto s = v.toMap();
        const auto title = s.value("title").toString();
        const QStringList rest{s.value("summary").toString(), s.value("page").toString(), s.value("section").toString(), s.value("keywords").toString()};
        if (!allIn(QStringList{s.value("id").toString(), title, rest.join(' ')}.join(' '))) continue;
        const auto said = [&phrase](const QString &text) { return text.contains(phrase, Qt::CaseInsensitive); };
        const auto labels = s.value("labels").toMap().values();   // a choice's name counts for the order, not for what is found
        const int rank = title.startsWith(phrase, Qt::CaseInsensitive) ? 0 : said(title) ? 1 : said(s.value("short").toString()) ? 2
            : allIn(title) ? 3 : std::any_of(rest.begin(), rest.end(), said) || std::any_of(labels.begin(), labels.end(), [&said](const QVariant &l) { return said(l.toString()); }) ? 4 : 5;
        ranked[rank].append(s);
    }
    QVariantList out;
    for (const auto &list : ranked) out += list;
    return out;
}

QVariantList SettingsStore::historyOf(const QString &id) const {
    QVariantList out;
    for (const auto &v : m_history) {
        const auto t = v.toMap();
        for (const auto &c : t.value("changes").toList())
            if (c.toMap().value("id").toString() == id) { out.append(t); break; }
    }
    return out;
}

QString SettingsStore::display(const QVariant &value, const QString &id) const {
    if (!value.isValid() || value.isNull()) return QStringLiteral("—");
    const auto s = setting(id);
    QString text;
    if (value.typeId() == QMetaType::Bool) return value.toBool() ? tr("On") : tr("Off");
    if (value.typeId() == QMetaType::Double) text = QString::number(value.toDouble(), 'g', 4);
    else text = value.toString();
    const auto labels = s.value("labels").toMap();   // human words for enum values ("0x35" -> "bottom speaker off")
    if (labels.contains(text)) return labels.value(text).toString();
    if (text == "on" || text == "off") return text == "on" ? tr("On") : tr("Off");
    const auto unit = s.value("unit").toString();
    if (!unit.isEmpty()) text += (unit == "%" ? "" : " ") + unit;
    return text;
}

QString SettingsStore::when(const QString &iso) const {
    const auto t = QDateTime::fromString(iso, Qt::ISODate);
    if (!t.isValid()) return iso;
    const auto now = QDateTime::currentDateTime();
    const qint64 s = t.secsTo(now);
    if (s < 60) return tr("just now");
    if (s < 3600) return tr("%1 min ago").arg(s / 60);
    if (t.date() == now.date()) return t.toString("HH:mm");
    if (t.date().daysTo(now.date()) == 1) return tr("yesterday %1").arg(t.toString("HH:mm"));
    return t.toString("d MMM HH:mm");
}

void SettingsStore::say(const QString &text, bool error) {
    m_message = text; m_messageIsError = error;
    emit messageChanged();
}

void SettingsStore::change(const QStringList &args, const QString &okText) {
    if (args.value(0) == "set")   // a value that is still in the queue is overtaken, unless an undo stands behind it
        for (auto i = m_changes.size() - 1; i >= (m_changing ? 1 : 0) && m_changes[i].args.value(0) == "set"; --i)
            if (m_changes[i].args.value(1) == args.value(1)) { m_changes.removeAt(i); break; }
    m_changes.append({args, okText});
    nextChange();
}

bool SettingsStore::willSet(const QString &id) const {
    return std::any_of(m_changes.cbegin(), m_changes.cend(), [&](const Change &c) { return c.args.value(0) == "set" && c.args.value(1) == id; });
}

void SettingsStore::setSaveState(int state) {
    if (state == 1) ++m_saveTurn;
    else if (state == m_saveState) return;
    m_saveState = state;
    emit saveStateChanged();
}

// Everything that is applied becomes one commit.
void SettingsStore::save() {
    m_saveTimer.stop();
    if (m_changing) { m_saveTimer.start(); return; }
    const int n = m_unsaved;
    if (n > 0) change({"save"}, n == 1 ? tr("Saved. Undo it from its history or Recent changes.") : tr("%1 changes saved together.").arg(n));
}

void SettingsStore::nextChange() {
    if (m_changes.isEmpty() || (m_changing && !m_closing)) return;
    if (m_closing) {   // nobody waits for an answer any more; run() lets each wait for those before it
        for (const auto &c : std::as_const(m_changes)) if (c.args.value(0) == "set") ++m_unsaved;   // the destructor saves them
        if (m_changing) m_changes.removeFirst();
        m_changing = false;
        for (const auto &c : std::exchange(m_changes, {})) run(c.args + QStringList{"--actor", "ui"}, [](int, const QByteArray &, const QByteArray &) {});
        return;
    }
    m_changing = true;
    const auto args = m_changes.first().args;
    const auto okText = m_changes.first().okText;
    run(args + QStringList{"--actor", "ui"}, [this, args, okText](int code, const QByteArray &out, const QByteArray &err) {
        if (m_closing) return;
        m_changing = false;
        m_changes.removeFirst();
        const auto verb = args.value(0), id = args.value(1);
        if (code == 0) {
            const auto lines = out.trimmed().split('\n');
            const auto o = QJsonDocument::fromJson(lines.isEmpty() ? QByteArray() : lines.last()).object();
            const bool waiting = o.value("waiting").toBool();
            // a pending change has its own banner with a live countdown, a waiting one the ring at the top
            if (!waiting) say(o.value("pending").toBool() ? QString() : okText, false);
            m_ownChange = true;
            if (verb == "set" && !o.value("pending").toBool()) m_verified.insert(id);   // the CLI read it back
            else if (verb != "save") m_verified.clear();   // back to a value we have not seen: every row is read again
            if (o.value("pending").toBool()) fetchPending();   // its value and keep banner now, not after the probe
            if (waiting) { ++m_unsaved; m_saveTimer.start(); setSaveState(1); }
            else if (verb != "set" || o.contains("commit")) {   // it saved what waited, too
                m_unsaved = 0; m_saveTimer.stop();
                setSaveState(verb == "save" ? 2 : 0);
                if (verb == "save") QTimer::singleShot(2000, this, [this] { if (m_saveState == 2) setSaveState(0); });
            }
        } else {
            QString why = QString::fromUtf8(err).trimmed().section('\n', -1);
            why.remove(QRegularExpression("^omamobile-set: "));
            if (code == 4) why = tr("Set by the %1 profile. Switch profile to change it.").arg(m_profile);
            say(why.isEmpty() ? tr("That did not work (exit %1).").arg(code) : why, true);
            m_verified.remove(id);   // it may have got half way: look before showing it as real
            m_justSet.remove(id);
            // still applied and kept in its file: the health timer or the next change commits it
            if (verb == "save") { m_unsaved = 0; setSaveState(0); }
        }
        if (verb == "set") {
            if (code == 0) m_settled.insert(id);
            else if (!willSet(id)) { m_saving.remove(id); m_settled.remove(id); }
        }
        if (m_changes.isEmpty()) refresh();   // the journal's values at once (a failed change snaps back), the live ones after them
        else nextChange();
    });
}

void SettingsStore::preview(const QString &id, const QVariant &value) {
    const auto s = setting(id);
    QStringList argv = s.value("live_set").toStringList();
    if (argv.isEmpty()) return;
    const auto v = s.value("type") == "int" ? QString::number(qRound(value.toDouble())) : value.toString();
    argv.replaceInStrings(QStringLiteral("{value}"), v);
    if (m_preview) m_previewNext = argv;
    else runPreview(argv);
}

void SettingsStore::runPreview(const QStringList &argv) {
    m_preview = new QProcess(this);
    m_preview->setStandardOutputFile(QProcess::nullDevice());
    m_preview->setStandardErrorFile(QProcess::nullDevice());
    const auto done = [this] {
        if (!m_preview) return;
        m_preview->deleteLater();
        m_preview = nullptr;
        if (!m_previewNext.isEmpty()) runPreview(std::exchange(m_previewNext, {}));
    };
    connect(m_preview, &QProcess::finished, this, done);
    connect(m_preview, &QProcess::errorOccurred, this, [done](QProcess::ProcessError e) { if (e == QProcess::FailedToStart) done(); });
    m_preview->start(argv.first(), argv.mid(1));
}

void SettingsStore::set(const QString &id, const QVariant &value) {
    if (!kId.match(id).hasMatch()) return;
    QString v;
    if (value.typeId() == QMetaType::Bool) v = value.toBool() ? "on" : "off";
    else if (value.typeId() == QMetaType::Double && setting(id).value("type") == "int") v = QString::number(qRound(value.toDouble()));
    else v = value.toString();
    const auto now = setting(id);
    // its real state is not known (yet): a switch or a step from what is drawn could go the wrong way
    const auto widget = now.value("widget").toString();
    // (closing: what waits was tapped when it was known, and there is no later)
    if (!m_closing && (now.value("checking").toBool() || (now.value("unread").toBool() && (widget == "toggle" || widget == "stepper")))) return;
    // show the new value now, marked saving, until the backend has applied (or refused) it
    const auto type = now.value("type").toString();
    m_saving[id] = type == "bool" ? QVariant(v == "on") : (type == "int" || type == "float") ? QVariant(v.toDouble()) : QVariant(v);
    m_justSet.insert(id);
    m_settled.remove(id);
    changedNow();
    change({"set", id, v, "--later"}, tr("Saved. Undo it from its history or Recent changes."));
}
void SettingsStore::reset(const QString &id) { if (kId.match(id).hasMatch()) change({"reset", id}, tr("Back to the default.")); }
void SettingsStore::undo(const QString &id) {
    if (id.isEmpty()) change({"undo"}, tr("Undone."));
    else if (kId.match(id).hasMatch()) change({"undo", id}, tr("Undone."));
}
void SettingsStore::revert(const QString &c, const QString &id) {
    if (kCommit.match(c).hasMatch() && (id.isEmpty() || kId.match(id).hasMatch())) change(QStringList{"revert", c} + (id.isEmpty() ? QStringList() : QStringList{id}), tr("That change is undone."));
}
void SettingsStore::rollbackTo(const QString &c) { if (kCommit.match(c).hasMatch()) change({"rollback", "--to", c}, tr("Everything is back as it was then.")); }
void SettingsStore::confirm(const QString &id) { if (kId.match(id).hasMatch()) change({"confirm", id}, tr("Kept.")); }

QString SettingsStore::version() const {
    const QString id = QStringLiteral(OMAMOBILE_SETTINGS_BUILD_ID);   // "0.2.0-6+abc1234" from the PKGBUILD
    if (id.isEmpty()) return QStringLiteral("omamobile-settings %1").arg(QStringLiteral(OMAMOBILE_SETTINGS_VERSION));
    const auto ver = id.section('+', 0, 0), rev = id.section('+', 1);
    return rev.isEmpty() ? QStringLiteral("omamobile-settings %1").arg(ver) : QStringLiteral("omamobile-settings %1 (%2)").arg(ver, rev);
}

// "omamobile-profile: no profile 'lab' (have: none)" -> a sentence a person can act on.
QString SettingsStore::plainSwitchError(const QString &stderrText) {
    auto why = stderrText.trimmed().section('\n', -1).trimmed();
    if (why.startsWith("omamobile-profile:")) why = why.mid(18).trimmed();
    static const QRegularExpression missing("^no profile '([^']*)'");
    const auto m = missing.match(why);
    if (m.hasMatch())
        return tr("This phone has no profile called %1 yet. Profiles arrive with the next config sync.").arg(m.captured(1));
    if (why.isEmpty()) return tr("The switch failed without saying why.");
    why[0] = why[0].toUpper();
    return why.endsWith('.') ? why : why + ".";
}

// The profile switch: omamobile-profile switch NAME (it asks for the password itself, through pkexec, when the
// switch needs it; otherwise sudo -n). Up to 5 minutes for a password prompt.
void SettingsStore::switchProfile(const QString &name) {
    static const QRegularExpression ok("\\A[a-z][a-z0-9_-]{0,31}\\z");
    if (!ok.match(name).hasMatch() || !m_switchingTo.isEmpty() || name == m_profile) return;
    if (m_profileTool.isEmpty()) { say(tr("The profile switch (omamobile-profile) is not installed on this phone."), true); return; }
    m_switchingTo = name;
    say(tr("Switching to %1…").arg(name), false);
    emit changed();
    run({m_profileTool, "switch", name}, [this, name](int code, const QByteArray &out, const QByteArray &err) {
        m_switchingTo.clear();
        if (code == 0) say(tr("Now %1.").arg(name), false);
        else if (code == 1 && out.trimmed().startsWith('{')) {
            QStringList problems;
            for (const auto &p : QJsonDocument::fromJson(out).object().value("problems").toArray())
                problems << (p.isString() ? p.toString() : QString::fromUtf8(QJsonDocument(p.toObject()).toJson(QJsonDocument::Compact)));
            say(tr("Switched to %1, but the check found: %2").arg(name, problems.isEmpty() ? tr("a problem") : problems.join("; ")), true);
        } else if (code == 126 || code == 127 || err.contains("(rc 126)") || err.contains("(rc 127)"))
            say(tr("The password was not confirmed; nothing changed."), true);
        else {
            say(tr("Nothing changed. %1").arg(plainSwitchError(QString::fromUtf8(err))), true);
        }
        emit changed();
        reload();
    }, QStringLiteral("/usr/bin/python3"), {}, 300000);
}
