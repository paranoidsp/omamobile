// SPDX-License-Identifier: MIT
#pragma once
#include <QRegularExpression>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// A package's CHANGELOG.md as [{ version, lines }]: "## version (released or not)", then "- " lines, which may go on
// in indented ones, and plain lines. What stands before the first version is for whoever writes the file.
inline QVariantList parseChangelog(const QString &text) {
    QVariantList all;
    QString version;
    QStringList lines;
    const auto done = [&] { if (!version.isEmpty() && !lines.isEmpty()) all.append(QVariantMap{{"version", version}, {"lines", lines}}); lines.clear(); };
    for (const auto &raw : text.split('\n')) {
        const auto line = raw.trimmed();
        if (line.startsWith("## ")) { done(); version = line.mid(3).section(" (", 0, 0).trimmed(); }
        else if (line.startsWith("- ")) lines.append(QStringLiteral("\u2022 ") + line.mid(2));
        else if (!line.isEmpty() && raw[0].isSpace() && !lines.isEmpty()) lines.last() += ' ' + line;
        else if (!line.isEmpty()) lines.append(line);
    }
    done();
    return all;
}

// What a package's last update brought, from pacman's log: { from, day }. Empty if the last thing that happened to it was
// no update (put in, put back), or if it led to another version than the one that is there.
inline QVariantMap lastUpdate(const QString &log, const QString &package, const QString &installed) {
    static const QRegularExpression line("^\\[(\\d{4}-\\d\\d-\\d\\d)[^\\]]*\\] \\[ALPM\\] (upgraded|downgraded|installed) (\\S+) \\((?:(\\S+) -> )?(\\S+)\\)$");
    const auto lines = QStringView(log).split('\n');
    for (auto l = lines.crbegin(); l != lines.crend(); ++l) {
        if (!l->contains(package)) continue;
        const auto m = line.matchView(*l);
        if (!m.hasMatch() || m.captured(3) != package) continue;
        if (m.captured(2) != "upgraded" || m.captured(5) != installed) return {};
        return {{"from", m.captured(4)}, {"day", m.captured(1)}};
    }
    return {};
}

// Marks the versions after `from` up to the installed one as new; the list is newest first.
inline QVariantList markNew(QVariantList changes, const QString &from, const QString &installed) {
    qsizetype first = -1, end = -1;
    for (qsizetype i = 0; i < changes.size(); ++i) {
        const auto v = changes[i].toMap()["version"].toString();
        if (v == installed) first = i;
        if (v == from) end = i;
    }
    if (first < 0) return changes;
    if (end <= first) end = first + 1;      // the one before has no entry: only what is sure
    for (auto i = first; i < end; ++i) { auto one = changes[i].toMap(); one["fresh"] = true; changes[i] = one; }
    return changes;
}
