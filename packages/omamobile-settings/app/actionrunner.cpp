// SPDX-License-Identifier: MIT
#include "actionrunner.h"
#include "outlive.h"
#include <QDir>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QTimer>

namespace {
// One row per backend tool: how many arguments it takes, how much of its stdout is read, and when it is killed.
// A page that needs more output or more time adds its own row (or a verb in slowVerbs) instead of a case in run().
struct ToolLimits {
    int maxArgs = 3;
    qsizetype maxOutput = 4096;    // bytes of stdout read; the rest is dropped
    int timeoutMs = 20000;         // killed after this
    QHash<QString, int> slowVerbs; // first argument -> its own timeout in ms
    QRegularExpression word = QRegularExpression("\\A[a-z0-9]{1,16}\\z"); // what an argument may look like
};

const QHash<QString, ToolLimits> &toolLimits() {
    static const QHash<QString, ToolLimits> table = {
        {"display", {}},
        {"charge", {}},
        {"accessibility", {}},
        // the list names every app on the phone; an app's id has capitals, dots and dashes
        // state reads pacman's database, stop waits for the app to close
        // addresses and DNS as they are now; test and ids run on a tap
        {"netinfo", {1, 1 << 16, 30000, {}}},
        // the words and the report come on stdin; make asks the version and the logs of failed services
        {"report", {1, 1 << 20, 40000, {{"make", 120000}}}},
        // show NAME: what a profile holds; it asks the phone for the state of each setting a switch would set
        {"profile", {2, 1 << 18, 60000, {}, QRegularExpression("\\A[a-z0-9][a-z0-9_-]{0,31}\\z")}},
        // places, codes and names come on stdin; a cloud is slow, and each new key takes restic a second or two
        {"backup", {3, 1 << 18, 120000, {{"get", 20000}, {"setup", 300000}, {"connect", 300000}, {"share", 300000}, {"code", 300000}, {"one", 600000}}}},
        {"appmgr", {2, 4096, 60000, {}, QRegularExpression("\\A[A-Za-z0-9_][A-Za-z0-9._-]{0,127}\\z")}},
        {"apps", {3, 1 << 20, 40000, {{"remove", 120000}, {"clean", 120000}}, QRegularExpression("\\A[A-Za-z0-9_][A-Za-z0-9._-]{0,254}\\z")}},
        // note reads its text from stdin; send asks GitHub twice
        {"whatsnew", {3, 1 << 20, 20000, {{"send", 90000}}, QRegularExpression("\\A[a-z0-9-]{1,41}\\z")}},
        // the words come on stdin
        {"kbdwords", {1, 1 << 20}},
        // try plays an alarm's or a call's vibration three times, 8 s at most; hear an alarm sound for 6 s
        {"haptics", {2, 4096, 20000}},
        // the name and password come on stdin; set waits for a running hotspot to start again, twice if the first fails
        {"hotspot", {2, 4096, 20000, {{"set", 60000}}}},
        // the last argument of add and edit is the alarm's name: any text on one line
        {"alarms", {5, 1 << 18, 40000, {}, QRegularExpression("\\A[^\\x00-\\x1f\\x7f]{0,250}\\z")}},
        {"services", {3, 4096, 50000, {}}}, // eight units to ask, and a start waits for its service
    };
    return table;
}
} // namespace

ActionRunner::~ActionRunner() { Outlive::release(this); }

// finished() is always emitted from the event loop, never before run() has returned its id.
void ActionRunner::post(const QString &tool, const QVariantMap &result, int id) {
    QMetaObject::invokeMethod(this, [this, tool, result, id] { emit finished(tool, result, id); }, Qt::QueuedConnection);
}

int ActionRunner::run(const QString &tool, const QStringList &args, const QString &input) {
    const int id = ++m_next;
    auto fail = [this, &tool, id](const QString &why) { post(tool, {{"error", why}}, id); return id; };
    const auto row = toolLimits().constFind(tool);
    if (row == toolLimits().constEnd() || args.size() > row->maxArgs) return fail("unknown action");
    const ToolLimits &lim = *row;
    const int timeoutMs = args.isEmpty() ? lim.timeoutMs : lim.slowVerbs.value(args.first(), lim.timeoutMs);
    for (const auto &a : args) if (!lim.word.match(a).hasMatch()) return fail("bad argument");
    auto *p = new QProcess(this);
    // bash would run a startup file named by these
    auto env = QProcessEnvironment::systemEnvironment();
    env.remove("BASH_ENV");
    env.remove("ENV");
    p->setProcessEnvironment(env);
    p->setProgram("/usr/bin/bash");
    p->setArguments(QStringList{m_dir + "/" + tool + ".sh"} + args);
    if (!Outlive::asksOnly(args)) Outlive::prepare(p);
    const qsizetype maxOutput = lim.maxOutput;
    connect(p, &QProcess::finished, this, [this, p, tool, id, maxOutput](int code, QProcess::ExitStatus st) {
        const auto raw = Outlive::read(p).left(maxOutput);
        if (!p->property("outlive").toBool()) p->readAllStandardError();
        auto obj = QJsonDocument::fromJson(raw).object();
        if (obj.isEmpty() || st != QProcess::NormalExit)
            obj = QJsonObject{{"error", QStringLiteral("the backend failed (exit %1)").arg(code)}};
        post(tool, obj.toVariantMap(), id);
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, tool, id](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) { post(tool, {{"error", "cannot start the backend"}}, id); p->deleteLater(); }
    });
    p->start();
    if (!input.isEmpty()) p->write(input.toUtf8());
    p->closeWriteChannel();   // once it is written
    QTimer::singleShot(timeoutMs, p, [p] { if (p->state() != QProcess::NotRunning) p->kill(); });
    return id;
}
