import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'core.dart';

class ReceiptView extends StatelessWidget {
  final Job j;
  final List<Map<String, Object?>> parts;
  final bool invoice;
  const ReceiptView({super.key, required this.j, required this.parts, required this.invoice});

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 78, child: Text(k, style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(child: Text(v.isEmpty ? '-' : v)),
        ]),
      );

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(fontWeight: bold ? FontWeight.bold : null))),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final shop = S.get('shop_name');
    final phone = S.get('shop_phone');
    final addr = S.get('shop_addr');
    final terms = S.get('terms');
    return Container(
      width: 340,
      color: Colors.white,
      padding: const EdgeInsets.all(14),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.black, fontSize: 13, height: 1.35),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(shop, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          if (phone.isNotEmpty) Text('هاتف: $phone', textAlign: TextAlign.center),
          if (addr.isNotEmpty) Text(addr, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            color: Colors.black,
            child: Text(invoice ? 'فاتورة تسليم' : 'سند استلام جهاز',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          _kv('رقم الاستلام', '${j.no}'),
          _kv('التاريخ', fmtDate(j.receivedAt)),
          if (invoice) _kv('تاريخ التسليم', fmtDate(j.deliveredAt ?? DateTime.now().toIso8601String())),
          const Divider(color: Colors.black54),
          _kv('العميل', j.cname),
          if (j.cphone.isNotEmpty) _kv('الهاتف', j.cphone),
          _kv('الجهاز', j.title),
          if (j.serial.isNotEmpty) _kv('IMEI/تسلسلي', j.serial),
          _kv('العطل', j.fault),
          if (j.accessories.isNotEmpty) _kv('الملحقات', j.accessories),
          if (invoice && j.workDone.isNotEmpty) _kv('الإصلاح', j.workDone),
          const Divider(color: Colors.black54),
          if (invoice) ...[
            if (parts.isNotEmpty) ...[
              const Row(children: [
                Expanded(flex: 5, child: Text('القطعة', style: TextStyle(fontWeight: FontWeight.bold))),
                Expanded(flex: 1, child: Text('الكمية', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold))),
                Expanded(flex: 2, child: Text('المبلغ', textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.bold))),
              ]),
              for (final r in parts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Row(children: [
                    Expanded(flex: 5, child: Text(r['name'] as String)),
                    Expanded(flex: 1, child: Text('${r['qty']}', textAlign: TextAlign.center)),
                    Expanded(flex: 2, child: Text(fmt((r['qty'] as int) * (r['price'] as num)), textAlign: TextAlign.end)),
                  ]),
                ),
              const Divider(color: Colors.black54),
            ],
            _line('أجرة الصيانة', money(j.labor)),
            _line('قطع الغيار', money(j.partsPrice)),
            if (j.discount > 0) _line('الخصم', '- ${money(j.discount)}'),
            _line('الإجمالي', money(j.total), bold: true),
            _line('المدفوع', money(j.paid)),
            _line('المتبقي', money(j.remaining), bold: true),
          ] else ...[
            if (j.labor > 0) _line('الأجرة المتفق عليها', money(j.labor)),
            _line('المدفوع مقدمًا', money(j.paid)),
          ],
          const SizedBox(height: 10),
          if (terms.isNotEmpty) Text(terms, style: const TextStyle(fontSize: 10.5, color: Colors.black87)),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Column(children: [const Text('توقيع العميل'), const SizedBox(height: 22), Container(height: 1, color: Colors.black54)])),
            const SizedBox(width: 24),
            Expanded(child: Column(children: [const Text('توقيع المستلم'), const SizedBox(height: 22), Container(height: 1, color: Colors.black54)])),
          ]),
          const SizedBox(height: 6),
          const Text('شكرًا لثقتكم بنا', textAlign: TextAlign.center, style: TextStyle(fontSize: 11)),
        ]),
      ),
    );
  }
}

class _Shot {
  final Uint8List png;
  final int w, h;
  _Shot(this.png, this.w, this.h);
}

class ReceiptScreen extends StatefulWidget {
  final int jobId;
  final bool invoice;
  const ReceiptScreen({super.key, required this.jobId, required this.invoice});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  final _key = GlobalKey();
  late final Future<List<Object?>> _data =
      Future.wait<Object?>([Q.job(widget.jobId), Q.jobParts(widget.jobId)]);
  bool _busy = false;

  Future<_Shot> _capture() async {
    final b = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) throw 'تعذر تجهيز السند';
    final img = await b.toImage(pixelRatio: 4);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null) throw 'تعذر إنشاء الصورة';
    return _Shot(bd.buffer.asUint8List(), img.width, img.height);
  }

  Future<Uint8List> _pdf(_Shot s, PdfPageFormat f) async {
    final doc = pw.Document();
    final img = pw.MemoryImage(s.png);
    final aw = f.width - 32, ah = f.height - 32;
    final ratio = s.w / s.h;
    var w = aw;
    var h = w / ratio;
    if (h > ah) {
      h = ah;
      w = h * ratio;
    }
    doc.addPage(pw.Page(
      pageFormat: f,
      margin: const pw.EdgeInsets.all(16),
      build: (_) => pw.Align(
        alignment: pw.Alignment.topCenter,
        child: pw.SizedBox(width: w, height: h, child: pw.Image(img, fit: pw.BoxFit.fill)),
      ),
    ));
    return doc.save();
  }

  Future<void> _print(Job j) async {
    setState(() => _busy = true);
    try {
      final shot = await _capture();
      await Printing.layoutPdf(
        name: '${widget.invoice ? 'invoice' : 'receipt'}_${j.no}',
        format: PdfPageFormat.a5,
        onLayout: (f) => _pdf(shot, f),
      );
    } catch (e) {
      if (mounted) snack(context, 'تعذرت الطباعة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(Job j) async {
    setState(() => _busy = true);
    try {
      final shot = await _capture();
      final bytes = await _pdf(shot, PdfPageFormat.a5);
      await Printing.sharePdf(bytes: bytes, filename: '${widget.invoice ? 'invoice' : 'receipt'}_${j.no}.pdf');
    } catch (e) {
      if (mounted) snack(context, 'تعذرت المشاركة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Object?>>(
      future: _data,
      builder: (context, s) {
        final title = widget.invoice ? 'فاتورة التسليم' : 'سند الاستلام';
        if (s.hasError) return Scaffold(appBar: AppBar(title: Text(title)), body: Center(child: Text('حدث خطأ: ${s.error}')));
        if (!s.hasData) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
        final j = s.data![0] as Job?;
        if (j == null) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: Text('السجل غير موجود')));
        final parts = s.data![1] as List<Map<String, Object?>>;
        return Scaffold(
          appBar: AppBar(title: Text('$title ${j.no}')),
          backgroundColor: Colors.grey.shade300,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Center(child: RepaintBoundary(key: _key, child: ReceiptView(j: j, parts: parts, invoice: widget.invoice))),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Expanded(child: FilledButton.icon(onPressed: _busy ? null : () => _print(j), icon: const Icon(Icons.print), label: const Text('طباعة'))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : () => _share(j), icon: const Icon(Icons.picture_as_pdf), label: const Text('مشاركة PDF'))),
              ]),
            ),
          ),
        );
      },
    );
  }
}
