// SPDX-License-Identifier: MIT
#pragma once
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
