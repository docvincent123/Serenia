#pragma once

#include <QDir>
#include <QJsonObject>
#include <QLockFile>
#include <memory>

class ClinicalDraftStore {
public:
    ~ClinicalDraftStore();
    bool open(const QString &center, int account, QByteArray key);
    void close();
    bool ready() const { return lock_ != nullptr; }
    QJsonObject read(int appointment, int patient) const;
    QList<QJsonObject> entries() const;
    bool write(const QJsonObject &draft);
    bool remove(int appointment, int patient);

private:
    QString draftName(int appointment, int patient) const;
    QJsonObject readFile(const QString &name) const;
    QDir directory_;
    QByteArray key_;
    std::unique_ptr<QLockFile> lock_;
};
