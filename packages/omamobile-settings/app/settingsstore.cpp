// SPDX-License-Identifier: MIT
#include "settingsstore.h"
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
#include <QSet>
#include <QTimer>
#include <algorithm>

namespace {
// The home page's categories, in order. A setting's schema `page` names its category; a page this list does not
// know joins System. Recent changes, Profiles and Advanced are views, not schema pages.
struct Category { const char *name, *icon, *blurb; };
const Category kCategories[] = {
    {"Display", "display", "Brightness, night light, theme and font"},
    {"Sound & Haptics", "sound", "Sound mode, vibration, do not disturb"},
    {"Power & Battery", "battery", "Charging, sleep and the wake heartbeat"},
    {"Connectivity", "network", "Wi-Fi, mobile data, hotspot, Bluetooth"},
    {"Calls", "call", "Call audio and routing"},
    {"Lock & Security", "lock", "Pattern, password, fingerprint, location"},
    {"Desktop mode", "desktop", "A big screen, keyboard and mouse"},
    {"System", "system", "Updates, time zone, keyboard, housekeeping"},
};
const QRegularExpression kId("\\A[a-z0-9][a-z0-9_-]*(\\.[a-z0-9][a-z0-9_-]*)+\\z");
const QRegularExpression kCommit("\\A[0-9a-f]{7,40}\\z");
}

SettingsStore::SettingsStore(QObject *parent) : QObject(parent) {
    const auto env = QProcessEnvironment::systemEnvironment();
    m_program = env.value("OMAMOBILE_SETTINGS_CLI", "/usr/bin/omamobile-set");
    m_patternCli = env.value("OMAMOBILE_PATTERN_CLI", "/usr/bin/omamobile-pattern");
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
    m_watchFiles = {profileFile, repo + "/.git/HEAD"};
    m_watchDirs = {QFileInfo(profileFile).absolutePath(), repo + "/.git/refs/heads"};
    m_outside.setSingleShot(true);
    m_outside.setInterval(500);
    connect(&m_outside, &QTimer::timeout, this, [this] {
        if (m_busy || !m_switchingTo.isEmpty()) { m_outside.start(); return; }   // our own change is still running; it refreshes itself
        rewatch();
        refresh(false);
    });
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this] { m_outside.start(); });
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this] { m_outside.start(); });
    rewatch();
    m_pendingPoll.setSingleShot(true);
    connect(&m_pendingPoll, &QTimer::timeout, this, [this] { ++m_pendingPolls; fetchPending(); });
    // and when the window comes back after being away (a change made while we were in the background)
    if (auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        connect(app, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState st) {
            if (st != Qt::ApplicationActive) { m_wasInactive = true; return; }
            if (m_wasInactive) { m_wasInactive = false; m_outside.start(); }
        });
    QTimer::singleShot(0, this, &SettingsStore::reload);
    QTimer::singleShot(15000, this, [this] { if (m_loading) { m_loading = false; emit changed(); } });
}

void SettingsStore::rewatch() {
    // a path replaced by rename drops out of the watcher: add back whatever exists now
    const auto have = m_watch.files() + m_watch.directories();
    QStringList add;
    for (const auto &p : m_watchFiles + m_watchDirs)
        if (!have.contains(p) && QFileInfo::exists(p)) add << p;
    if (!add.isEmpty()) m_watch.addPaths(add);
}

void SettingsStore::run(const QStringList &args, std::function<void(int, const QByteArray &, const QByteArray &)> done,
                        const QString &program, const QByteArray &input, int timeoutMs) {
    const auto prog = program.isEmpty() ? m_program : program;
    if (!QFileInfo(prog).isExecutable() && !(prog == "/usr/bin/python3" && QFileInfo(prog).exists())) { done(127, {}, QFileInfo(prog).fileName().toUtf8() + " is not installed"); return; }
    auto *p = new QProcess(this);
    p->setProgram(prog);
    p->setArguments(args);
    ++m_busy; emit busyChanged();
    auto finish = [this, p, done](int code) {
        if (p->property("done").toBool()) return;
        p->setProperty("done", true);
        const auto out = p->readAllStandardOutput(), err = p->readAllStandardError();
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

void SettingsStore::reload() { refresh(true); }

// probe: every backend's live state (slow on a phone: one get per setting). Without it (right after a change) the
// journal's values come back in a moment and the live state of the rest is kept from the last probe.
void SettingsStore::refresh(bool probe) {
    const QStringList args = probe ? QStringList{"build", "--probe", "--out", "-"} : QStringList{"build", "--out", "-"};
    run(args, [this, probe](int code, const QByteArray &out, const QByteArray &) {
        if (code == 0 || code == 1) loadBuild(out, !probe);  // 1: problems listed in the cache, which is still usable
        if (m_loading && (m_ready || probe)) { m_loading = false; emit changed(); }
        if (!probe) { fetchPending(); refresh(true); return; }
        if (!m_profileTool.isEmpty())
            run({m_profileTool, "list"}, [this](int c, const QByteArray &o, const QByteArray &) {
                if (c != 0) return;
                QStringList names;
                for (auto line : QString::fromUtf8(o).split('\n', Qt::SkipEmptyParts)) {
                    const auto n = line.remove(0, 2).trimmed();   // "* active" / "  other"
                    if (!n.isEmpty()) names << n;
                }
                if (names != m_profiles || !m_profilesKnown) { m_profiles = names; m_profilesKnown = true; emit changed(); }
            }, QStringLiteral("/usr/bin/python3"));
        else if (!m_profilesKnown) { m_profilesKnown = true; emit changed(); }   // no tool: no profiles to offer
        run({"history", "--json", "-n", "200"}, [this](int c, const QByteArray &o, const QByteArray &) {
            if (c == 0) { m_history = QJsonDocument::fromJson(o).array().toVariantList(); emit historyChanged(); }
        });
        fetchPending();
        run({"state"}, [this](int c, const QByteArray &o, const QByteArray &) {
            const auto line = QString::fromUtf8(o).trimmed().section('\n', 0, 0);
            m_patternState = c == 127 ? QString() : (line.isEmpty() ? QStringLiteral("unset") : line);
            emit changed();
        }, m_patternCli);
    });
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
            for (auto &v : m_settings) {
                auto s = v.toMap();
                if (s.value("id").toString() != id) continue;
                s["value"] = typed(m.captured(3));
                s["pending"] = true;
                v = s;
            }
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
            if (m_justSet == id) m_justSet.clear();   // the journal may have nothing for it: keep the live value below
            run({"get", id, "--live", "--json"}, [this, id](int c, const QByteArray &out, const QByteArray &) {
                if (c != 0) return;
                const auto live = QJsonDocument::fromJson(out).object().value("value").toVariant();
                if (!live.isValid() || live.isNull()) return;
                for (auto &v : m_settings) {
                    auto st = v.toMap();
                    if (st.value("id").toString() != id) continue;
                    st["live"] = live;
                    if (st.value("enforce", true).toBool() == false || !st.value("value").isValid() || st.value("value").isNull()
                        || st.value("layer").toString() == "default")
                        st["value"] = live;
                    st.remove("pending");
                    v = st;
                }
                rebuildCategories();
                emit changed();
            });
        }
        if (!m_pending.isEmpty()) rebuildCategories();
        qint64 next = -1;   // ms until the earliest deadline
        for (const auto &v : std::as_const(m_pending)) {
            const auto d = v.toMap().value("deadline");
            if (d.isValid()) { const auto left = d.toLongLong() - QDateTime::currentMSecsSinceEpoch(); next = next < 0 ? left : qMin(next, left); }
        }
        if (next >= 0 && m_pendingPolls < 60) m_pendingPoll.start(int(qMax<qint64>(next + 700, 1000)));
        else if (m_pending.isEmpty()) { m_pendingPoll.stop(); m_pendingPolls = 0; }
        emit changed();
        if (hadPending && m_pending.isEmpty()) refresh(false);   // kept or gone back: show what the phone runs now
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

void SettingsStore::loadBuild(const QByteArray &json, bool quick) {
    const auto doc = QJsonDocument::fromJson(json).object();
    QHash<QString, QVariantMap> before;
    if (quick) for (const auto &v : std::as_const(m_settings)) before.insert(v.toMap().value("id").toString(), v.toMap());
    m_settings.clear();
    QSet<QString> known;
    for (const auto &c : kCategories) known.insert(c.name);
    for (const auto &r : doc.value("settings").toArray()) {
        auto s = r.toObject().toVariantMap();
        const auto id = s.value("id").toString();
        if (quick) {
            // no probe: keep what the last one knew (available, choices, live), except the live state of the
            // setting just changed, which the journal now has
            if (!before.contains(id)) continue;
            const auto &b = before[id];
            if (b.contains("choices") && !s.contains("choices")) s["choices"] = b.value("choices");
            if (b.contains("live") && id != m_justSet) s["live"] = b.value("live");
        }
        if (s.value("available", true).toBool() == false) continue;   // its hardware or command is not on this phone
        // the phone's real state where the journal has no say (nothing chosen, or a state the quick settings change)
        if (s.contains("live") && (s.value("layer").toString() == "default" || !s.value("value").isValid() || s.value("value").isNull()
                                    || s.value("enforce", true).toBool() == false))
            s["value"] = s.value("live");
        // short page names from other packages' fragments ("Lock", "Power") land in their category
        static const QHash<QString, QString> alias{{"Lock", "Lock & Security"}, {"Security", "Lock & Security"},
            {"Power", "Power & Battery"}, {"Battery", "Power & Battery"}, {"Sound", "Sound & Haptics"}, {"Haptics", "Sound & Haptics"}};
        if (alias.contains(s.value("page").toString())) s["page"] = alias.value(s.value("page").toString());
        if (!known.contains(s.value("page").toString())) s["page"] = "System";
        // a change waiting to be kept: the phone runs its new value, whatever the journal says yet
        for (const auto &p : std::as_const(m_pending)) {
            const auto pm = p.toMap();
            if (pm.value("id").toString() == id && pm.contains("value")) { s["value"] = pm.value("value"); s["pending"] = true; }
        }
        m_settings.append(s);
    }
    std::stable_sort(m_settings.begin(), m_settings.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("order", 1000).toInt() < b.toMap().value("order", 1000).toInt();
    });
    m_phone = doc.value("phone").toString();
    m_profile = doc.value("profile").toString();
    m_head = doc.value("rev").toString();
    rebuildCategories();
    m_ready = !m_settings.isEmpty();
    emit changed();
}

void SettingsStore::rebuildCategories() {
    m_categories.clear();
    m_changedCount = 0;
    for (const auto &c : kCategories) {
        QStringList glance;
        int count = 0, changed = 0;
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
            }
        }
        m_changedCount += changed;
        m_categories.append(QVariantMap{{"name", c.name}, {"icon", c.icon}, {"blurb", c.blurb}, {"count", count},
                                        {"changed", changed}, {"glance", glance.isEmpty() ? QString(c.blurb) : glance.join("  ·  ")}});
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
    QVariantList out;
    const auto q = query.trimmed();
    if (q.isEmpty()) return out;
    for (const auto &v : m_settings) {
        const auto s = v.toMap();
        const auto hay = QStringList{s.value("id").toString(), s.value("title").toString(), s.value("summary").toString(),
                                     s.value("page").toString(), s.value("section").toString()}.join(' ');
        if (hay.contains(q, Qt::CaseInsensitive)) out.append(s);
    }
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
    if (text == "on" || text == "off") return text == "on" ? tr("On") : tr("Off");
    const auto labels = s.value("labels").toMap();   // human words for enum values ("0x35" -> "bottom speaker off")
    if (labels.contains(text)) return labels.value(text).toString();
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
    run(args + QStringList{"--actor", "ui"}, [this, okText](int code, const QByteArray &out, const QByteArray &err) {
        if (code == 0) {
            const auto lines = out.trimmed().split('\n');
            const auto o = QJsonDocument::fromJson(lines.isEmpty() ? QByteArray() : lines.last()).object();
            // a pending change has its own banner with a live countdown
            say(o.value("pending").toBool() ? QString() : okText, false);
            if (o.value("pending").toBool()) fetchPending();   // its value and keep banner now, not after the probe
        } else {
            QString why = QString::fromUtf8(err).trimmed().section('\n', -1);
            why.remove(QRegularExpression("^omamobile-set: "));
            if (code == 4) why = tr("Set by the %1 profile. Switch profile to change it.").arg(m_profile);
            say(why.isEmpty() ? tr("That did not work (exit %1).").arg(code) : why, true);
        }
        refresh(false);   // the journal's values at once (a failed change snaps back), the live probe after it
    });
}

void SettingsStore::set(const QString &id, const QVariant &value) {
    if (!kId.match(id).hasMatch()) return;
    QString v;
    if (value.typeId() == QMetaType::Bool) v = value.toBool() ? "on" : "off";
    else if (value.typeId() == QMetaType::Double && setting(id).value("type") == "int") v = QString::number(qRound(value.toDouble()));
    else v = value.toString();
    // show the new value now, marked saving, until the backend has applied (or refused) it
    for (auto &x : m_settings) {
        auto s = x.toMap();
        if (s.value("id").toString() != id) continue;
        const auto type = s.value("type").toString();
        s["value"] = type == "bool" ? QVariant(v == "on") : (type == "int" || type == "float") ? QVariant(v.toDouble()) : QVariant(v);
        s["saving"] = true;
        x = s;
    }
    m_justSet = id;
    rebuildCategories();
    emit changed();
    change({"set", id, v}, tr("Saved. Undo it from its history or Recent changes."));
}
void SettingsStore::reset(const QString &id) { if (kId.match(id).hasMatch()) change({"reset", id}, tr("Back to the default.")); }
void SettingsStore::undo(const QString &id) {
    if (id.isEmpty()) change({"undo"}, tr("Undone."));
    else if (kId.match(id).hasMatch()) change({"undo", id}, tr("Undone."));
}
void SettingsStore::revert(const QString &c) { if (kCommit.match(c).hasMatch()) change({"revert", c}, tr("That change is undone.")); }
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
// switch leaves carry or turns the test unlock on; otherwise sudo -n). Up to 5 minutes for a password prompt.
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
