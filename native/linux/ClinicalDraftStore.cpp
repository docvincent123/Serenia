#include "ClinicalDraftStore.h"

#include <QFile>
#include <QJsonDocument>
#include <QMessageAuthenticationCode>
#include <QSaveFile>
#include <QStandardPaths>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>

namespace {
constexpr int NonceSize = 12;
constexpr int TagSize = 16;
constexpr int MaxDraftBytes = 1024 * 1024;
const QByteArray Format("LC-DRAFT-1");

QByteArray crypt(const QByteArray &input, const QByteArray &key, const QByteArray &nonce,
                 const QByteArray &context, QByteArray &tag, bool encrypt) {
    std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)> cipher(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    const auto bytes = [](const QByteArray &data) { return reinterpret_cast<const unsigned char *>(data.constData()); };
    int size = 0;
    if (!cipher || !EVP_CipherInit_ex(cipher.get(), EVP_aes_256_gcm(), nullptr, bytes(key), bytes(nonce), encrypt) ||
        !EVP_CipherUpdate(cipher.get(), nullptr, &size, bytes(context), context.size())) return {};
    if (!encrypt && !EVP_CIPHER_CTX_ctrl(cipher.get(), EVP_CTRL_GCM_SET_TAG, TagSize, tag.data())) return {};
    QByteArray output(input.size() + 16, Qt::Uninitialized);
    auto *buffer = reinterpret_cast<unsigned char *>(output.data());
    if (!EVP_CipherUpdate(cipher.get(), buffer, &size, bytes(input), input.size())) return {};
    int tail = 0;
    if (!EVP_CipherFinal_ex(cipher.get(), buffer + size, &tail)) return {};
    if (encrypt && !EVP_CIPHER_CTX_ctrl(cipher.get(), EVP_CTRL_GCM_GET_TAG, TagSize, tag.data())) return {};
    output.resize(size + tail);
    return output;
}
}

ClinicalDraftStore::~ClinicalDraftStore() { close(); }

bool ClinicalDraftStore::open(const QString &center, int account, QByteArray key) {
    close();
    const QString base = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (key.size() != 32 || account <= 0 || center.isEmpty() || base.isEmpty()) return false;
    directory_ = QDir(base + "/clinical-drafts/" + center + '/' + QString::number(account));
    if (!QDir().mkpath(directory_.absolutePath())) return false;
    auto lock = std::make_unique<QLockFile>(directory_.filePath("workspace.lock"));
    lock->setStaleLockTime(0);
    if (!lock->tryLock(0)) return false;
    lock_ = std::move(lock);
    key_ = std::move(key);
    return true;
}

void ClinicalDraftStore::close() {
    if (!key_.isEmpty()) OPENSSL_cleanse(key_.data(), key_.size());
    key_.clear();
    lock_.reset();
}

QString ClinicalDraftStore::draftName(int appointment, int patient) const {
    const auto identity = QByteArray::number(appointment) + ':' + QByteArray::number(patient);
    return QString::fromLatin1(QMessageAuthenticationCode::hash("draft-file:" + identity, key_, QCryptographicHash::Sha256).toHex()) + ".draft";
}

QJsonObject ClinicalDraftStore::read(int appointment, int patient) const {
    return ready() && appointment > 0 && patient > 0 ? readFile(draftName(appointment, patient)) : QJsonObject{};
}

QJsonObject ClinicalDraftStore::readFile(const QString &name) const {
    QFile file(directory_.filePath(name));
    const int prefixSize = Format.size() + NonceSize + TagSize;
    if (!file.open(QIODevice::ReadOnly) || file.size() <= prefixSize || file.size() > MaxDraftBytes + prefixSize) return {};
    const QByteArray sealed = file.readAll();
    if (!sealed.startsWith(Format)) return {};
    auto tag = sealed.mid(Format.size() + NonceSize, TagSize);
    return QJsonDocument::fromJson(crypt(sealed.mid(prefixSize), key_, sealed.mid(Format.size(), NonceSize),
                                        Format + name.toUtf8(), tag, false)).object();
}

QList<QJsonObject> ClinicalDraftStore::entries() const {
    QList<QJsonObject> result;
    if (!ready()) return result;
    for (const QString &name : directory_.entryList({"*.draft"}, QDir::Files)) {
        const auto draft = readFile(name);
        if (!draft.isEmpty()) result.append(draft);
    }
    return result;
}

bool ClinicalDraftStore::write(const QJsonObject &draft) {
    if (!ready()) return false;
    const int appointment = draft.value("appointment_id").toInt();
    const int patient = draft.value("patient_id").toInt();
    const QByteArray plain = QJsonDocument(draft).toJson(QJsonDocument::Compact);
    if (appointment <= 0 || patient <= 0 || plain.size() > MaxDraftBytes) return false;
    const QString name = draftName(appointment, patient);
    if (directory_.exists(name) && readFile(name).isEmpty()) return false;
    QByteArray nonce(NonceSize, Qt::Uninitialized), tag(TagSize, Qt::Uninitialized);
    if (RAND_bytes(reinterpret_cast<unsigned char *>(nonce.data()), nonce.size()) != 1) return false;
    const QByteArray encrypted = crypt(plain, key_, nonce, Format + name.toUtf8(), tag, true);
    if (encrypted.isEmpty()) return false;
    QSaveFile file(directory_.filePath(name));
    if (!file.open(QIODevice::WriteOnly) || !file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner)) return false;
    const QByteArray sealed = Format + nonce + tag + encrypted;
    return file.write(sealed) == sealed.size() && file.commit();
}

bool ClinicalDraftStore::remove(int appointment, int patient) {
    if (!ready()) return false;
    QFile file(directory_.filePath(draftName(appointment, patient)));
    return !file.exists() || file.remove();
}
