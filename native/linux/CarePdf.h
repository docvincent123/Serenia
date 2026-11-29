#pragma once
#include <QVariant>
#include <QStringList>
#include <QPrinter>
#include <QPrintDialog>
#include <QPrintPreviewDialog>
#include <QPainter>
#include <QPdfWriter>
#include <QSaveFile>
#include <QTextDocument>
#include <QUrl>
namespace CarePdf {
inline QString text(const QVariant&value){return value.toString().toHtmlEscaped().replace("\n","<br>");}
inline QString centerHeader(const QVariantMap &center) {
    const auto name=center.value("center_name").toString().trimmed();
    QStringList details;
    for (const auto field : {"department_name", "address", "phone", "email"}) {
        const auto value=center.value(field);
        if (!value.toString().trimmed().isEmpty()) details.append(text(value));
    }
    return "<h2>"+text(name.isEmpty() ? QStringLiteral("Lemvori Care") : name)+"</h2>"+
           (details.isEmpty() ? QString() : "<p>"+details.join("<br>")+"</p>")+"<hr>";
}
inline QString centerFooter(const QVariantMap &center) {
    const auto value=center.value("document_footer");
    return value.toString().trimmed().isEmpty() ? QString() :
           "<p style='font-size:10pt;color:#40556A'>"+text(value)+"</p>";
}
inline void print(const QString& title,const QString& html){
 QPrinter printer(QPrinter::HighResolution);
 printer.setPageSize(QPageSize(QPageSize::A4));
 printer.setDocName(title);
 QPrintDialog dialog(&printer);
 if(dialog.exec()!=QDialog::Accepted)return;
 QTextDocument document;
 document.setHtml(html);
 document.print(&printer);
}
inline void preview(const QString &title, const QString &html) {
 QPrinter printer(QPrinter::HighResolution);
 printer.setPageSize(QPageSize(QPageSize::A4));
 printer.setDocName(title);
 QTextDocument document;
 document.setHtml(html);
 QPrintPreviewDialog dialog(&printer);
 dialog.setWindowTitle(title);
 QObject::connect(&dialog, &QPrintPreviewDialog::paintRequested, &dialog,
                  [&document](QPrinter *target) { document.print(target); });
 dialog.exec();
}
inline bool save(const QUrl&url,const QString&title,const QString&html){
 if(!url.isLocalFile())return false;
 QSaveFile file(url.toLocalFile());if(!file.open(QIODevice::WriteOnly)||!file.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner))return false;
 bool success=false;
 {
  QPdfWriter writer(&file);writer.setResolution(96);writer.setPageSize(QPageSize(QPageSize::A4));writer.setPageMargins(QMarginsF(16,16,16,16));writer.setTitle(title);writer.setCreator("Lemvori Care");
  QTextDocument document;document.setHtml("<html><body style='font-family:Sans Serif;font-size:11pt;color:#11212D'>"+html+"</body></html>");document.setPageSize(QSizeF(writer.width(),writer.height()));
  QPainter painter(&writer);
  if(painter.isActive()){
   success=true;
   for(int page=0;page<document.pageCount();++page){if(page>0&&!writer.newPage()){success=false;break;}painter.save();painter.translate(0,-page*writer.height());document.drawContents(&painter,QRectF(0,page*writer.height(),writer.width(),writer.height()));painter.restore();}
   painter.end();
  }
 }
 return success&&file.commit();
}
}
