// SPDX-License-Identifier: MIT
#pragma once
#include <QProcess>
#include <QStringList>
#include <QTemporaryFile>

// A change goes on by itself when the app is closed before it is done. QProcess kills what still runs when it is
// destroyed, and a pipe nobody reads ends a program at its next line of output, so a change writes to files.
namespace Outlive {
// what only asks: nobody needs the answer once the app is gone
inline bool asksOnly(const QStringList &args) {
    static const QStringList verbs = {"get", "list", "state", "history", "pending", "preview"};
    return !args.isEmpty() && (verbs.contains(args.first()) || args.last() == "list");
}
// before start()
inline void prepare(QProcess *p) {
    auto *out = new QTemporaryFile(p), *err = new QTemporaryFile(p);
    if (!out->open() || !err->open()) { delete out; delete err; return; }   // no room: pipes, as for a question
    out->setObjectName("out");
    err->setObjectName("err");
    p->setStandardOutputFile(out->fileName());
    p->setStandardErrorFile(err->fileName());
    p->setProperty("outlive", true);
}
inline QByteArray read(QProcess *p, bool err = false) {
    if (auto *f = p->findChild<QTemporaryFile *>(err ? "err" : "out")) { f->seek(0); return f->readAll(); }
    return err ? p->readAllStandardError() : p->readAllStandardOutput();
}
// Those of an owner that is going away: they finish without it. The QProcess is left behind on purpose.
inline void release(QObject *owner) {
    for (auto *p : owner->findChildren<QProcess *>(Qt::FindDirectChildrenOnly)) {
        if (!p->property("outlive").toBool() || p->state() == QProcess::NotRunning) continue;
        p->disconnect(owner);
        p->waitForStarted(1000);
        if (p->bytesToWrite() > 0) p->waitForBytesWritten(1000);   // its stdin
        if (p->state() == QProcess::NotRunning) continue;
        qDeleteAll(p->findChildren<QTemporaryFile *>());   // the names; it has them open
        p->setParent(nullptr);
        QObject::connect(p, &QProcess::finished, p, &QObject::deleteLater);
    }
}
} // namespace Outlive
